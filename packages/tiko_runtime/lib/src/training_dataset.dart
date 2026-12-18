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
    this.evolutionLedgerPath,
    this.memoryFactsPath,
    this.includeMemory = false,
    this.filePaths = const [],
    this.fileChunkChars = 800,
    this.sensitive = false,
    this.judgePair,
  })  : assert(
            format == 'messages' ||
                format == 'sharegpt' ||
                format == 'dpo' ||
                format == 'text'),
        assert(minQuality >= 0 && minQuality <= 100),
        assert(maxFieldChars >= 100),
        assert(fileChunkChars >= 100 && fileChunkChars <= 8000);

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

  /// T1 — ledger self-evolution (`data/evolution/ledger.jsonl`): sumber
  /// feedback 👍/👎 eksplisit user (C1/LEARN-01) untuk pasangan DPO. Opsional;
  /// dipakai hanya format `dpo`. Ranking sisi chosen/rejected memakai
  /// `reward` ledger — sudah membaurkan skor LLM-judge B4 bila ada.
  final String? evolutionLedgerPath;

  /// T1 — sumber memori (`data/facts.json`, format `PersistentMemoryStore`):
  /// baris teks untuk continued-pretraining, hanya format `text`, hanya
  /// bila [includeMemory] dan consent scope `memory` diberikan.
  final String? memoryFactsPath;
  final bool includeMemory;

  /// T1 — file dokumen user untuk chunking, hanya format `text`, wajib
  /// consent scope `files`.
  final List<String> filePaths;
  final int fileChunkChars;

  /// T4 — penanda dataset sensitif (berisi data pribadi/rahasia yang tidak
  /// bisa dihapus sepenuhnya oleh redaksi pola). Dataset ber-flag ini
  /// sebaiknya hanya ditraining dengan proteksi DP-SGD [25]; dicatat di
  /// manifest agar keputusan training teraudit.
  final bool sensitive;

  /// T1 (opsional, default **off**) — LLM-judge khusus panen: menilai
  /// setiap pasangan DPO (chosen vs rejected) dengan skor 0–100 yang
  /// dicatat sebagai `judge_score` pada baris pasangan. Callback null =
  /// off (perilaku T1 sebelumnya). Fail-open: error judge / output tak
  /// terparsing → pasangan tetap ditulis tanpa `judge_score`. Dibatasi
  /// [maxJudgePairs] pasangan pertama agar biaya LLM terbatas.
  final Future<int?> Function({
    required String prompt,
    required String chosen,
    required String rejected,
  })? judgePair;

  /// Batas jumlah pasangan yang dijuri per build (biaya LLM bounded).
  static const int maxJudgePairs = 200;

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
    if (includeMemory && !consent.isAllowed('memory')) {
      throw ArgumentError(
        '--include-memory butuh consent scope "memory" — jalankan '
        '`tiko training consent grant memory` terlebih dahulu',
      );
    }
    if (filePaths.isNotEmpty && !consent.isAllowed('files')) {
      throw ArgumentError(
        '--file butuh consent scope "files" — jalankan '
        '`tiko training consent grant files` terlebih dahulu',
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
      // Pasangan dari feedback eksplisit user diprioritaskan; pasangan
      // turunan sukses/gagal trayektori yang identik kontennya dibuang
      // (dedupe lintas sumber berdasarkan prompt+chosen+rejected).
      final feedbackPairs = _buildFeedbackPairs(filtered);
      final seenPairKeys = <String>{
        for (final p in feedbackPairs)
          '${p['prompt']}\u0000${p['chosen']}\u0000${p['rejected']}',
      };
      final trajectoryPairs = _buildDpoPairs(filtered)
          .where((p) =>
              seenPairKeys.add('${p['prompt']}\u0000${p['chosen']}\u0000${p['rejected']}'))
          .toList();
      counts['afterQuality'] = feedbackPairs.length + trajectoryPairs.length;
      counts['feedback_pairs'] = feedbackPairs.length;
      final pairs = [...feedbackPairs, ...trajectoryPairs];
      final judged = await _applyJudge(pairs);
      if (judged >= 0) counts['judged_pairs'] = judged;
      for (final pair in pairs) {
        rows.add(jsonEncode(pair));
      }
      counts['written'] = rows.length;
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
      counts['written_trajectory'] = written;
      if (format == 'text') {
        if (includeMemory) {
          final memoryRows = _memoryTextRows();
          counts['memory_facts'] = memoryRows.length;
          rows.addAll(memoryRows);
        }
        if (filePaths.isNotEmpty) {
          final fileRows = _fileTextRows();
          counts['file_chunks'] = fileRows.length;
          rows.addAll(fileRows);
        }
      }
      counts['written'] = rows.length;
    }

    await Directory(p.dirname(outPath)).create(recursive: true);
    final datasetFile = File(outPath);
    final tmp = File('$outPath.${DateTime.now().microsecondsSinceEpoch}.${_runtimeTmpSeq++}.tmp');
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
      'schema': 'tiko-training-manifest/1',
      'config': {
        'min_quality': minQuality,
        'include_failures': format == 'dpo' || includeFailures,
        'max_field_chars': maxFieldChars,
        'redact_secrets': redactSecrets,
        'exclude_sessions': excludeSessions.toList()..sort(),
        'feedback_ledger': evolutionLedgerPath,
        'include_memory': includeMemory,
        'files': [
          for (final f in filePaths) p.basename(f),
        ],
        'file_chunk_chars': fileChunkChars,
        'sensitive': sensitive,
        'judge_enabled': judgePair != null,
      },
      'counts': counts,
      'sha256': sha256Value,
      'previous_sha256': previousSha256,
      'consent_scopes': consent.scopes,
    };
    final tmpManifest = File('$manifestPath.${DateTime.now().microsecondsSinceEpoch}.${_runtimeTmpSeq++}.tmp');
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

  /// T1 (opsional) — jalankan judge untuk maksimal [maxJudgePairs] pasangan
  /// pertama; skor disimpan di `judge_score` (0–100). Fail-open: pasangan
  /// tanpa verdict tetap ditulis tanpa skor. Return -1 bila judge off
  /// (field `judged_pairs` tidak ditulis ke manifest).
  Future<int> _applyJudge(List<Map<String, dynamic>> pairs) async {
    final judgeFn = judgePair;
    if (judgeFn == null) return -1;
    var judged = 0;
    for (final pair in pairs) {
      if (judged >= maxJudgePairs) break;
      try {
        final score = await judgeFn(
          prompt: pair['prompt']?.toString() ?? '',
          chosen: pair['chosen']?.toString() ?? '',
          rejected: pair['rejected']?.toString() ?? '',
        );
        if (score != null) {
          pair['judge_score'] = score.clamp(0, 100);
          judged++;
        }
      } catch (_) {
        // Judge gagal → pasangan tetap masuk dataset tanpa skor (fail-open);
        // kualitas pasangan tetap dijaga gate minQuality di sisi chosen.
      }
    }
    return judged;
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
    if (format == 'text') {
      return {
        'id': 'txt-${key.substring(0, 12)}',
        'source': 'trajectory',
        'text': 'User: $input\nAssistant: $output',
        'quality': quality,
        'ts': entry['ts'],
      };
    }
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
        'source': 'trajectory',
        'prompt': input,
        'chosen': chosenOut,
        'rejected': rejectedOut,
        'quality': trainingQualityScore(chosen),
      });
    }
    return pairs;
  }

  /// T1 — pasangan preferensi dari feedback eksplisit user (LEARN-01/C1):
  /// ledger self-evolution mencatat 👍/👎 per turn (`feedback`) bersama awal
  /// 200 char permintaan (`task`). Entri trayektori di sesi terkait yang
  /// input-nya berawalan `task` dipasangkan: feedback `true` → sisi chosen,
  /// `false` → sisi rejected. Sisi chosen tetap wajib lulus ambang
  /// [minQuality]; ranking memakai `reward` ledger (sudah membaurkan skor
  /// LLM-judge B4 bila ada). Test: TR-7.
  List<Map<String, dynamic>> _buildFeedbackPairs(
    List<Map<String, dynamic>> entries,
  ) {
    final ledgerPath = evolutionLedgerPath;
    if (ledgerPath == null || ledgerPath.trim().isEmpty) return const [];
    final ledgerFile = File(ledgerPath);
    if (!ledgerFile.existsSync()) return const [];
    final upLists = <String, List<(Map<String, dynamic>, double)>>{};
    final downLists = <String, List<(Map<String, dynamic>, double)>>{};
    try {
      for (final line in ledgerFile.readAsLinesSync()) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        Map<String, dynamic> raw;
        try {
          raw = jsonDecode(trimmed) as Map<String, dynamic>;
        } on FormatException {
          continue;
        }
        final feedback = raw['feedback'];
        if (feedback is! bool) continue;
        final task = raw['task']?.toString() ?? '';
        if (task.trim().isEmpty) continue;
        final det = (raw['det'] as num?)?.toDouble();
        final judge = (raw['judge'] as num?)?.toDouble();
        final reward = (judge != null && det != null)
            ? 0.5 * det + 0.5 * judge
            : (det ?? judge ?? 0.0);
        for (final entry in entries) {
          final input = entry['input']?.toString() ?? '';
          if (!input.startsWith(task)) continue;
          if (feedback) {
            upLists.putIfAbsent(input, () => []).add((entry, reward));
          } else {
            downLists.putIfAbsent(input, () => []).add((entry, reward));
          }
        }
      }
    } catch (_) {
      return const [];
    }
    final pairs = <Map<String, dynamic>>[];
    final orderedKeys =
        upLists.keys.where(downLists.containsKey).toList()..sort();
    for (final input in orderedKeys) {
      Map<String, dynamic>? bestOf(
        List<(Map<String, dynamic>, double)> list,
        Set<String> taken,
      ) {
        final sorted = list.toList()
          ..sort((a, b) => b.$2.compareTo(a.$2));
        for (final (entry, _) in sorted) {
          if (taken.add(entry['ts']?.toString() ?? '')) return entry;
        }
        return null;
      }

      final taken = <String>{};
      final chosen = bestOf(upLists[input]!, taken);
      final rejected = bestOf(downLists[input]!, taken);
      if (chosen == null || rejected == null) continue;
      final chosenOut = chosen['output']?.toString() ?? '';
      final rejectedOut = rejected['output']?.toString() ?? '';
      if (chosenOut.trim() == rejectedOut.trim()) continue;
      if (trainingQualityScore(chosen) < minQuality) continue;
      final key = _trainingDedupeKey(input, chosenOut + rejectedOut);
      pairs.add({
        'id': 'dpo-f-${key.substring(0, 12)}',
        'source': 'feedback',
        'prompt': input,
        'chosen': chosenOut,
        'rejected': rejectedOut,
        'quality': trainingQualityScore(chosen),
      });
    }
    return pairs;
  }

  /// T1 — baris teks dari fakta memori (`data/facts.json`, format
  /// `PersistentMemoryStore`). Hanya fakta `state == 'active'` dengan
  /// importance ≥ 0.4 (ambang arsip `MemoryArchiver`), direduksi + di-cap,
  /// dedupe per teks. Fail-soft: file hilang/korup → kosong. Format
  /// continued-pretraining, bukan pasangan chat — fakta bukan Q/A.
  List<String> _memoryTextRows() {
    final path = memoryFactsPath;
    if (path == null || path.trim().isEmpty) return const [];
    final file = File(path);
    if (!file.existsSync()) return const [];
    List<dynamic> raw;
    try {
      raw = jsonDecode(file.readAsStringSync()) as List<dynamic>;
    } catch (_) {
      return const [];
    }
    final rows = <String>[];
    final seen = <String>{};
    for (final item in raw) {
      if (item is! Map<String, dynamic>) continue;
      if (item['state'] != null && item['state'] != 'active') continue;
      final importance = (item['importance'] as num?)?.toDouble() ?? 0.5;
      if (importance < 0.4) continue;
      var text = item['text']?.toString() ?? '';
      if (text.trim().isEmpty) continue;
      text = redactSecrets
          ? redactSecretText(_trainingCap(text, maxFieldChars))
          : _trainingCap(text, maxFieldChars);
      final key = _trainingDedupeKey(text, '');
      if (!seen.add(key)) continue;
      rows.add(jsonEncode({
        'id': 'mem-${key.substring(0, 12)}',
        'source': 'memory',
        'text': text,
        'kind': item['kind']?.toString() ?? 'fact',
        'importance': importance,
        'confidence': (item['confidence'] as num?)?.toDouble() ?? 0.7,
      }));
    }
    return rows;
  }

  /// T1 — chunk dokumen file user (consent `files`) untuk format `text`:
  /// potongan ±[fileChunkChars] char pada batas spasi/baris, direduksi +
  /// dedupe. Fail-soft per file: file tak terbaca dilewati.
  List<String> _fileTextRows() {
    final rows = <String>[];
    final seen = <String>{};
    for (final path in filePaths) {
      final file = File(path);
      if (!file.existsSync()) continue;
      String content;
      try {
        content = file.readAsStringSync();
      } catch (_) {
        continue;
      }
      if (redactSecrets) content = redactSecretText(content);
      final chunkSize = fileChunkChars;
      if (content.isEmpty) continue;
      for (var start = 0; start < content.length; start += chunkSize) {
        var end = start + chunkSize;
        if (end > content.length) end = content.length;
        if (end < content.length) {
          final cut = content.lastIndexOf(' ', end);
          final nl = content.lastIndexOf('\n', end);
          final boundary = cut > nl ? cut : nl;
          if (boundary > start + chunkSize ~/ 2) end = boundary;
        }
        final chunk = content.substring(start, end).trim();
        if (chunk.length < 40) continue;
        final key = _trainingDedupeKey(chunk, path);
        if (!seen.add(key)) continue;
        rows.add(jsonEncode({
          'id': 'file-${key.substring(0, 12)}',
          'source': 'files',
          'path': p.basename(path),
          'text': chunk,
        }));
      }
    }
    return rows;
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

/// Validasi dataset training terhadap ekspektasi trainer eksternal (T2
/// dogfood): JSONL parseable per baris, skema per format (messages /
/// sharegpt / dpo / text), field wajib tak kosong, chosen != rejected,
/// dedupe id, dan konsistensi manifest (schema v1 + sha256 + counts).
/// Tanpa jaringan, tanpa API key — laporan JSON deterministik; `ok=false`
/// bila ada error (gate CLI exit 1).
class TrainingDatasetValidator {
  TrainingDatasetValidator({
    required this.datasetPath,
    this.manifestPath,
    this.format,
  });

  final String datasetPath;
  final String? manifestPath;

  /// Auto-detect dari manifest bila null.
  final String? format;

  static const Set<String> knownFormats = {
    'messages',
    'sharegpt',
    'dpo',
    'text',
  };

  Future<Map<String, dynamic>> validate() async {
    final errors = <String>[];
    final warnings = <String>[];
    final file = File(datasetPath);
    if (!file.existsSync()) {
      return {
        'ok': false,
        'dataset': datasetPath,
        'format': format ?? '',
        'lines': 0,
        'invalid_lines': 0,
        'duplicates': 0,
        'errors': ['dataset tidak ditemukan: $datasetPath'],
        'warnings': warnings,
        'stats': const {},
        'manifest': const {},
      };
    }

    var fmt = format ?? '';
    Map<String, dynamic> manifest = const {};
    final manifestFile = manifestPath == null
        ? File('$datasetPath${TrainingDatasetBuilder.manifestSuffix}')
        : File(manifestPath!);
    if (manifestFile.existsSync()) {
      try {
        manifest = jsonDecode(manifestFile.readAsStringSync())
            as Map<String, dynamic>;
      } on FormatException catch (e) {
        errors.add('manifest tidak valid (JSON): ${e.message}');
      }
    } else {
      warnings.add('manifest tidak ditemukan: ${manifestFile.path}');
    }
    fmt = fmt.trim().isEmpty
        ? manifest['format']?.toString() ?? 'messages'
        : fmt;
    if (!knownFormats.contains(fmt)) {
      errors.add(
          'format tidak dikenal: "$fmt" (valid: ${knownFormats.join(', ')})');
      fmt = 'messages';
    }

    var lines = 0;
    var badLines = 0;
    final ids = <String>{};
    var duplicates = 0;
    final charLens = <int>[];
    final seenContent = <String>{};

    await for (final line in file
        .openRead()
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      lines++;
      Map<String, dynamic> row;
      try {
        row = jsonDecode(trimmed) as Map<String, dynamic>;
      } on FormatException catch (e) {
        badLines++;
        if (errors.length < 20) {
          errors.add('baris $lines bukan objek JSON valid: ${e.message}');
        }
        continue;
      }
      String? problem;
      switch (fmt) {
        case 'messages':
          final msgs = row['messages'];
          if (msgs is! List || msgs.isEmpty) {
            problem = 'field "messages" wajib list non-kosong';
            break;
          }
          for (final m in msgs) {
            if (m is! Map<String, dynamic>) {
              problem = 'pesan bukan objek';
              break;
            }
            final role = m['role']?.toString() ?? '';
            final content = m['content']?.toString() ?? '';
            if (!const {'user', 'assistant', 'system'}.contains(role)) {
              problem = 'role tidak dikenal: "$role"';
              break;
            }
            if (content.trim().isEmpty) {
              problem = 'pesan role "$role" kosong';
              break;
            }
          }
          break;
        case 'sharegpt':
          final convs = row['conversations'];
          if (convs is! List || convs.isEmpty) {
            problem = 'field "conversations" wajib list non-kosong';
            break;
          }
          for (final c in convs) {
            if (c is! Map<String, dynamic>) {
              problem = 'pesan bukan objek';
              break;
            }
            final from = c['from']?.toString() ?? '';
            final value = c['value']?.toString() ?? '';
            if (!const {'human', 'gpt', 'system'}.contains(from)) {
              problem = '"from" tidak dikenal: "$from"';
              break;
            }
            if (value.trim().isEmpty) {
              problem = 'pesan dari "$from" kosong';
              break;
            }
          }
          break;
        case 'dpo':
          final prompt = row['prompt']?.toString() ?? '';
          final chosen = row['chosen']?.toString() ?? '';
          final rejected = row['rejected']?.toString() ?? '';
          if (prompt.trim().isEmpty) {
            problem = '"prompt" kosong';
          } else if (chosen.trim().isEmpty) {
            problem = '"chosen" kosong';
          } else if (rejected.trim().isEmpty) {
            problem = '"rejected" kosong';
          } else if (chosen.trim() == rejected.trim()) {
            problem = '"chosen" identik dengan "rejected"';
          }
          break;
        case 'text':
          final text = row['text']?.toString() ?? '';
          if (text.trim().isEmpty) problem = '"text" kosong';
          break;
      }
      if (problem != null) {
        badLines++;
        if (errors.length < 20) errors.add('baris $lines: $problem');
        continue;
      }
      final id = row['id']?.toString() ?? '';
      if (id.isNotEmpty && !ids.add(id)) {
        duplicates++;
        warnings.add('baris $lines: id duplikat "$id"');
      }
      final contentKey = switch (fmt) {
        'text' => row['text']?.toString() ?? '',
        'dpo' => '${row['prompt']} ${row['chosen']} ${row['rejected']}',
        _ => jsonEncode(row['messages'] ?? row['conversations'] ?? ''),
      };
      if (!seenContent.add(contentKey)) {
        duplicates++;
      }
      charLens.add(contentKey.length);
    }

    if (badLines > 0) {
      errors.add('total baris tidak valid: $badLines dari $lines');
    }
    if (lines == 0) {
      errors.add('dataset kosong — tidak ada baris untuk training');
    }

    final manifestChecks = <String, dynamic>{};
    if (manifest.isNotEmpty) {
      final schema = manifest['schema']?.toString() ?? '';
      manifestChecks['schema'] = schema;
      if (schema != 'tiko-training-manifest/1') {
        errors.add('schema manifest tidak didukung trainer: "$schema"');
      }
      final declaredSha = manifest['sha256']?.toString() ?? '';
      final actualSha = sha256.convert(await file.readAsBytes()).toString();
      manifestChecks['sha256_match'] = declaredSha == actualSha;
      if (declaredSha != actualSha) {
        errors.add(
            'sha256 manifest tidak cocok dengan isi dataset (dataset berubah setelah build?)');
      }
      final written = (manifest['counts'] as Map<String, dynamic>?)?['written'];
      if (written is int && written != lines) {
        errors
            .add('counts.written manifest ($written) != baris dataset ($lines)');
      }
      manifestChecks['counts'] = manifest['counts'];
      manifestChecks['consent_scopes'] = manifest['consent_scopes'];
    }

    charLens.sort();
    return {
      'ok': errors.isEmpty,
      'dataset': datasetPath,
      'format': fmt,
      'lines': lines,
      'invalid_lines': badLines,
      'duplicates': duplicates,
      'errors': errors,
      'warnings': warnings,
      'stats': {
        'min_chars': charLens.isEmpty ? 0 : charLens.first,
        'max_chars': charLens.isEmpty ? 0 : charLens.last,
        'avg_chars': charLens.isEmpty
            ? 0.0
            : double.parse(
                (charLens.reduce((a, b) => a + b) / charLens.length)
                    .toStringAsFixed(1),
              ),
      },
      'manifest': manifestChecks,
    };
  }
}
