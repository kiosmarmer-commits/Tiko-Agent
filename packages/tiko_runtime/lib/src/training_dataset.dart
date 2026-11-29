part of 'tiko_runtime.dart';

/// docs/20 §6 item 3 — skor kualitas deterministik 0..100 untuk satu entri
/// trayektori (tanpa LLM, tanpa API key; LLM-judge opsional disetujukan T1).
/// Komposisi skor (total maksimum 100):
/// - +40 trayektori sukses (`success == true`);
/// - +20 input ≥ 10 char DAN output ≥ 20 char (pasangan bermakna, gaya
///   Deita [15]);
/// - +15 output tidak terpotong (tidak berakhiran `…` — konten utuh);
/// - +10 memakai tool (sinyal kapabilitas agentic, AgentOhana [2]);
/// - +15 latency_ms tersedia dan < 30000 (respons normal, bukan hang).
int trainingQualityScore(Map<String, dynamic> entry) {
  var score = 0;
  final input = entry['input']?.toString() ?? '';
  final output = entry['output']?.toString() ?? '';
  if (entry['success'] == true) score += 40;
  if (input.trim().length >= 10 && output.trim().length >= 20) score += 20;
  if (output.isNotEmpty && !output.endsWith('…')) score += 15;
  if ((entry['tools'] as List?)?.isNotEmpty ?? false) score += 10;
  final latency = entry['latency_ms'];
  if (latency is int && latency >= 0 && latency < 30000) score += 15;
  return score;
}

String _trainingCap(String s, int max) =>
    s.length <= max ? s : '${s.substring(0, max)}…';

String _trainingDedupeKey(String input, String output) =>
    sha256.convert(utf8.encode('${input.trim()}\u0000${output.trim()}'))
        .toString();

/// Hasil satu kali build dataset training.
class TrainingDatasetResult {
  const TrainingDatasetResult({
    required this.outPath,
    required this.manifestPath,
    required this.format,
    required this.counts,
    required this.sha256,
    required this.previousSha256,
  });

  final String outPath;
  final String manifestPath;
  final String format;

  /// Hitungan tiap tahap filter: `read` (baris terparse), `consented`
  /// (setelah exclude session), `afterFailureFilter`, `afterQuality`,
  /// `written` (baris dataset; untuk dpo = jumlah pasangan).
  final Map<String, int> counts;

  /// sha256 heksadesimal isi file dataset yang baru ditulis.
  final String sha256;

  /// sha256 dataset sebelumnya (dari manifest lama) — jejak unlearning.
  final String previousSha256;

  Map<String, dynamic> toJson() => {
        'ok': true,
        'out': outPath,
        'manifest': manifestPath,
        'format': format,
        'counts': counts,
        'sha256': sha256,
        'previous_sha256': previousSha256,
      };
}

/// docs/20 §6 items 2–5 — builder dataset training dari trayektori agent.
///
/// Kontrak fail-closed (docs/20 §3 tahap 0): [build] melempar [ArgumentError]
/// bila fitur `training_data.enabled` tidak aktif ATAU consent scope `chat`
/// belum diberikan. Redaksi secret memakai `redactSecretText` yang sama dengan
/// `TrajectoryLogger.exportForTraining` — tidak ada duplikasi aturan redaksi.
class TrainingDatasetBuilder {
  TrainingDatasetBuilder({
    required this.trajectoryDir,
    required this.outPath,
    required this.consent,
    this.configEnabled = false,
    this.format = 'messages',
    this.minQuality = 55,
    this.includeFailures = false,
    this.excludeSessions = const {},
    this.maxFieldChars = 2000,
    this.redactSecrets = true,
  })  : assert(format == 'messages' || format == 'sharegpt' || format == 'dpo'),
        assert(minQuality >= 0 && minQuality <= 100),
        assert(maxFieldChars >= 100);

  final String trajectoryDir;
  final String outPath;
  final TrainingConsentLedger consent;

  /// Harus diisi dari `TikoConfig.trainingData.enabled`.
  final bool configEnabled;
  final String format;
  final int minQuality;

  /// Untuk format `dpo` parameter ini diabaikan: pasangan preferensi butuh
  /// contoh gagal sebagai sisi `rejected` (docs/20 §6 item 4).
  final bool includeFailures;
  final Set<String> excludeSessions;
  final int maxFieldChars;
  final bool redactSecrets;

  static const String manifestSuffix = '.manifest.json';

  Future<TrainingDatasetResult> build() async {
    if (!configEnabled) {
      throw ArgumentError(
        'training_data.enabled=false — aktifkan eksplisit di config sebelum '
        'membangun dataset training',
      );
    }
    if (!consent.isAllowed('chat')) {
      throw ArgumentError(
        'consent scope "chat" belum diberikan — jalankan '
        '`tiko training consent grant chat` terlebih dahulu',
      );
    }

    final entries = await _readConsentedTrajectories();
    final counts = <String, int>{
      'read': entries.length,
      'consented': entries.length,
    };

    final keepFailures = format == 'dpo' || includeFailures;
    final filtered = keepFailures
        ? entries
        : entries.where((e) => e['success'] == true).toList();
    counts['afterFailureFilter'] = filtered.length;

    final rows = <String>[];
    var previousSha256 = '';
    final manifestPath = '$outPath$manifestSuffix';
    final manifestFile = File(manifestPath);
    if (manifestFile.existsSync()) {
      try {
        final old =
            jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;
        previousSha256 = old['sha256']?.toString() ?? '';
      } on FormatException {
        previousSha256 = '';
      }
    }

    if (format == 'dpo') {
      final pairs = _buildDpoPairs(filtered);
      counts['afterQuality'] = pairs.length;
      counts['written'] = pairs.length;
      for (final pair in pairs) {
        rows.add(jsonEncode(pair));
      }
    } else {
      final scored = filtered
          .map((e) => (entry: e, quality: trainingQualityScore(e)))
          .where((x) => x.quality >= minQuality)
          .toList();
      counts['afterQuality'] = scored.length;
      final seen = <String>{};
      var written = 0;
      for (final (entry: e, quality: q) in scored) {
        final input = e['input']?.toString() ?? '';
        final output = e['output']?.toString() ?? '';
        final key = _trainingDedupeKey(input, output);
        if (!seen.add(key)) continue;
        rows.add(jsonEncode(_formatRow(e, q, key)));
        written++;
      }
      counts['written'] = written;
    }

    await Directory(p.dirname(outPath)).create(recursive: true);
    final datasetFile = File(outPath);
    final tmp = File('$outPath.tmp');
    await tmp.writeAsString(
      rows.isEmpty ? '' : '${rows.join('\n')}\n',
    );
    await tmp.rename(datasetFile.path);
    final sha256Value =
        sha256.convert(await datasetFile.readAsBytes()).toString();

    final manifest = {
      'generated_at': DateTime.now().toUtc().toIso8601String(),
      'out': outPath,
      'format': format,
      'config': {
        'min_quality': minQuality,
        'include_failures': format == 'dpo' || includeFailures,
        'max_field_chars': maxFieldChars,
        'redact_secrets': redactSecrets,
        'exclude_sessions': excludeSessions.toList()..sort(),
      },
      'counts': counts,
      'sha256': sha256Value,
      'previous_sha256': previousSha256,
      'consent_scopes': consent.scopes,
    };
    final tmpManifest = File('$manifestPath.tmp');
    await tmpManifest.writeAsString(
      const JsonEncoder.withIndent('  ').convert(manifest),
    );
    await tmpManifest.rename(manifestFile.path);

    return TrainingDatasetResult(
      outPath: outPath,
      manifestPath: manifestPath,
      format: format,
      counts: counts,
      sha256: sha256Value,
      previousSha256: previousSha256,
    );
  }

  /// Baca seluruh trayektori ter-consent, urut kronologis, dengan redaksi
  /// secret + cap field yang identik dengan `exportForTraining`. Baris
  /// korup dilewati (fail-soft).
  Future<List<Map<String, dynamic>>> _readConsentedTrajectories() async {
    final dir = Directory(trajectoryDir);
    if (!dir.existsSync()) return const [];
    final raw = <(String, Map<String, dynamic>)>[];
    await for (final entity in dir.list()) {
      if (entity is! File || !entity.path.endsWith('.jsonl')) continue;
      await for (final line in entity
          .openRead()
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        Map<String, dynamic> entry;
        try {
          entry = jsonDecode(trimmed) as Map<String, dynamic>;
        } on FormatException {
          continue;
        }
        final session = entry['session']?.toString() ?? '';
        if (excludeSessions.contains(session)) continue;
        raw.add((entry['ts']?.toString() ?? '', entry));
      }
    }
    raw.sort((a, b) {
      final ta = DateTime.tryParse(a.$1);
      final tb = DateTime.tryParse(b.$1);
      return (ta != null && tb != null)
          ? ta.compareTo(tb)
          : a.$1.compareTo(b.$1);
    });
    return [
      for (final (ts, entry) in raw)
        {
          'ts': ts,
          'session': entry['session']?.toString() ?? '',
          'input': redactSecrets
              ? redactSecretText(
                  _trainingCap(entry['input']?.toString() ?? '', maxFieldChars))
              : _trainingCap(entry['input']?.toString() ?? '', maxFieldChars),
          'output': redactSecrets
              ? redactSecretText(_trainingCap(
                  entry['output']?.toString() ?? '', maxFieldChars))
              : _trainingCap(entry['output']?.toString() ?? '', maxFieldChars),
          'tools': (entry['tools'] as List?)
                  ?.map((t) => t.toString())
                  .take(16)
                  .toList() ??
              const <String>[],
          'latency_ms': entry['latency_ms'] is int ? entry['latency_ms'] : null,
          'success': entry['success'] == true,
        },
    ];
  }

  Map<String, dynamic> _formatRow(
    Map<String, dynamic> entry,
    int quality,
    String key,
  ) {
    final input = entry['input']?.toString() ?? '';
    final output = entry['output']?.toString() ?? '';
    if (format == 'sharegpt') {
      return {
        'conversations': [
          {'from': 'human', 'value': input},
          {'from': 'gpt', 'value': output},
        ],
        'tools': entry['tools'],
        'success': entry['success'],
        'quality': quality,
      };
    }
    return {
      'id': 'tr-${key.substring(0, 12)}',
      'source': 'trajectory',
      'messages': [
        {'role': 'user', 'content': input},
        {'role': 'assistant', 'content': output},
      ],
      'tools': entry['tools'],
      'success': entry['success'],
      'quality': quality,
      'ts': entry['ts'],
    };
  }

  /// docs/20 §6 item 4 — pasangan preferensi DPO [23]: input yang identik
  /// (setelah redaksi+cap) dengan output sukses dan gagal → pasangan
  /// chosen/rejected. Pasangan tanpa lawan dilewati.
  List<Map<String, dynamic>> _buildDpoPairs(
    List<Map<String, dynamic>> entries,
  ) {
    final byInput = <String, List<Map<String, dynamic>>>{};
    for (final e in entries) {
      final input = e['input']?.toString() ?? '';
      byInput.putIfAbsent(input, () => []).add(e);
    }
    final pairs = <Map<String, dynamic>>[];
    final orderedInputs = byInput.keys.toList()..sort();
    for (final input in orderedInputs) {
      final group = byInput[input]!;
      // minQuality hanya untuk sisi chosen; sisi rejected memang sengaja
      // berupa contoh berkualitas rendah (preferensi negatif).
      Map<String, dynamic>? bestOf(bool success) {
        Map<String, dynamic>? best;
        for (final e in group) {
          if (e['success'] != success) continue;
          final score = trainingQualityScore(e);
          if (success && score < minQuality) continue;
          if (best == null || score > trainingQualityScore(best)) {
            best = e;
          }
        }
        return best;
      }

      final chosen = bestOf(true);
      final rejected = bestOf(false);
      if (chosen == null || rejected == null) continue;
      final chosenOut = chosen['output']?.toString() ?? '';
      final rejectedOut = rejected['output']?.toString() ?? '';
      if (chosenOut.trim() == rejectedOut.trim()) continue;
      final key = _trainingDedupeKey(input, chosenOut + rejectedOut);
      pairs.add({
        'id': 'dpo-${key.substring(0, 12)}',
        'prompt': input,
        'chosen': chosenOut,
        'rejected': rejectedOut,
        'quality': trainingQualityScore(chosen),
      });
    }
    return pairs;
  }
}

/// docs/20 §6 item 5 — unlearning saat consent ditarik (TOFU [27]: retrain
/// dari awal satu-satunya unlearning yang terbukti; karena dataset Tiko lokal
/// dan kecil, menghapus data turunan + retrain adapter eksternal feasible).
///
/// Di T0 dataset hanya bersumber dari trayektori chat, sehingga:
/// - scope `chat` → seluruh dataset + manifest dihapus (jejak `previous_sha256`
///   dicatat ke `<dir>/training_unlearn.log`);
/// - scope `memory`/`files` → cukup revoke + audit (belum ada data sumber
///   tersebut di dataset; panen sumber ini disetujukan T1).
class TrainingUnlearning {
  static Future<Map<String, dynamic>> unlearn({
    required TrainingConsentLedger ledger,
    required String datasetPath,
    required String scope,
    String actor = 'user',
  }) async {
    ledger._checkScope(scope);
    final manifestPath = '$datasetPath${TrainingDatasetBuilder.manifestSuffix}';
    var previousSha256 = '';
    final manifestFile = File(manifestPath);
    if (manifestFile.existsSync()) {
      try {
        final old =
            jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;
        previousSha256 = old['sha256']?.toString() ?? '';
      } on FormatException {
        previousSha256 = '';
      }
    }

    await ledger.revoke(scope, actor: actor);

    var action = 'consent_revoked';
    String note = 'dataset tidak bersumber dari scope ini di T0';
    var filesDeleted = 0;
    if (scope == 'chat') {
      action = 'dataset_deleted';
      note = 'seluruh dataset (turunan trayektori chat) dihapus';
      final dataFile = File(datasetPath);
      if (dataFile.existsSync()) {
        dataFile.deleteSync();
        filesDeleted++;
      }
      if (manifestFile.existsSync()) {
        manifestFile.deleteSync();
        filesDeleted++;
      }
    }

    final record = {
      'ts': DateTime.now().toUtc().toIso8601String(),
      'scope': scope,
      'action': action,
      'previous_sha256': previousSha256,
      'actor': actor,
    };
    final logFile = File(
      p.join(p.dirname(datasetPath), 'training_unlearn.log'),
    );
    await logFile.parent.create(recursive: true);
    await logFile.writeAsString(
      '${jsonEncode(record)}\n',
      mode: FileMode.append,
    );

    return {
      'ok': true,
      'scope': scope,
      'action': action,
      'note': note,
      'files_deleted': filesDeleted,
      'previous_sha256': previousSha256,
      'audit_log': logFile.path,
    };
  }
}
