part of 'tiko_runtime.dart';

/// T5 (docs/21 §5) — induksi workflow dari trayektori sukses (Agent Workflow
/// Memory [7] / Voyager [8]-style, deterministik tanpa LLM): cari urutan
/// tool-call berulang pada trayektori multi-tool yang sukses, lalu hasilkan
/// **kandidat** workflow untuk direview user. Tidak pernah mendaftarkan/menjal
///-kan apa pun otomatis: output hanya file kandidat (dan draft SKILL.md
/// berstatus `draft` bila diminta) — aktivasi tetap lewat alur approval skill
/// existing (`tiko skills approve`, docs/06).
///
/// Berbeda dari sintesis skill P1-8 (`SelfLearningEngine`, ber-LLM per turn):
/// induksi ini offline, batch, dan hanya memakai nama tool yang sudah ada di
/// ledger trayektori — tanpa argumen (data minimization: nilai argumen tidak
/// pernah masuk kandidat).
class WorkflowInducer {
  WorkflowInducer({
    required this.trajectoryDir,
    required this.consent,
    this.configEnabled = false,
    this.minOccurrences = 3,
    this.maxCandidates = 20,
    this.minSequenceLength = 2,
    this.maxSequenceLength = 5,
  })  : assert(minOccurrences >= 2),
        assert(maxCandidates >= 1 && maxCandidates <= 100),
        assert(minSequenceLength >= 2 && minSequenceLength <= 8),
        assert(maxSequenceLength >= minSequenceLength &&
            maxSequenceLength <= 8);

  final String trajectoryDir;
  final TrainingConsentLedger consent;
  final bool configEnabled;
  final int minOccurrences;
  final int maxCandidates;
  final int minSequenceLength;
  final int maxSequenceLength;

  /// Jalankan induksi. [build] fail-closed sama dengan
  /// [TrainingDatasetBuilder.build].
  Future<Map<String, dynamic>> induce() async {
    if (!configEnabled) {
      throw ArgumentError(
        'training_data.enabled=false — aktifkan eksplisit di config sebelum '
        'menginduksi workflow',
      );
    }
    if (!consent.isAllowed('chat')) {
      throw ArgumentError(
        'consent scope "chat" belum diberikan — jalankan '
        '`tiko training consent grant chat` terlebih dahulu',
      );
    }

    final sequences = <String, List<String>>{};
    final sessions = <String, Set<String>>{};
    final quality = <String, List<int>>{};
    var entriesRead = 0;
    var entriesMined = 0;

    final dir = Directory(trajectoryDir);
    if (dir.existsSync()) {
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
          entriesRead++;
          if (entry['success'] != true) continue;
          final tools = [
            for (final t in (entry['tools'] as List? ?? const []))
              t.toString(),
          ];
          if (tools.length < 2) continue;
          entriesMined++;
          final session = entry['session']?.toString() ?? '';
          for (var len = minSequenceLength;
              len <= maxSequenceLength && len <= tools.length;
              len++) {
            for (var start = 0; start + len <= tools.length; start++) {
              final gram = tools.sublist(start, start + len);
              final key = gram.join('\u001f');
              sequences[key] ??= gram;
              sessions.putIfAbsent(key, () => {}).add(session);
              quality
                  .putIfAbsent(key, () => [])
                  .add(trainingQualityScore(entry));
            }
          }
        }
      }
    }

    final ranked = sequences.entries
        .map((e) => (
              key: e.key,
              gram: e.value,
              occurrences: quality[e.key]!.length,
              sessions: sessions[e.key]!.length,
              avgQuality: quality[e.key]!.reduce((a, b) => a + b) /
                  quality[e.key]!.length,
            ))
        .where((x) => x.occurrences >= minOccurrences)
        .toList()
      ..sort((a, b) {
        final byCount = b.occurrences.compareTo(a.occurrences);
        if (byCount != 0) return byCount;
        final byLen = b.gram.length.compareTo(a.gram.length);
        if (byLen != 0) return byLen;
        return a.key.compareTo(b.key);
      });

    // Subsumsi: n-gram lebih panjang dipertahankan lebih dulu (sudah urut);
    // n-gram yang muncul berurutan di dalam kandidat yang sudah dipilih
    // dibuang agar daftar tidak penuh varian tumpang tindih.
    final kept = <(String, List<String>, int, int, double)>[];
    for (final x in ranked) {
      final subsumed = kept.any((k) => _contains(k.$2, x.gram));
      if (subsumed) continue;
      kept.add((x.key, x.gram, x.occurrences, x.sessions, x.avgQuality));
      if (kept.length >= maxCandidates) break;
    }

    final candidates = [
      for (final (key, gram, occ, sess, avgQ) in kept)
        {
          'id': 'wf-${sha256.convert(utf8.encode(key)).toString().substring(0, 12)}',
          'source': 'trajectory',
          'sequence': gram,
          'occurrences': occ,
          'sessions': sess,
          'avg_quality': double.parse(avgQ.toStringAsFixed(1)),
          'suggested_name': 'workflow-${gram.take(3).join('-')}',
        },
    ];

    return {
      'entries_read': entriesRead,
      'entries_mined': entriesMined,
      'candidates': candidates,
      'min_occurrences': minOccurrences,
    };
  }

  /// `needle` muncul sebagai suburutan berurutan di `haystack`.
  bool _contains(List<String> haystack, List<String> needle) {
    if (needle.length >= haystack.length) return false;
    for (var i = 0; i + needle.length <= haystack.length; i++) {
      var match = true;
      for (var j = 0; j < needle.length; j++) {
        if (haystack[i + j] != needle[j]) {
          match = false;
          break;
        }
      }
      if (match) return true;
    }
    return false;
  }

  /// Tulis kandidat sebagai draft SKILL.md (status `draft`, frontmatter gaya
  /// `SkillParser`) ke `<dir>/<suggested_name>/SKILL.md`. Kandidat tetap
  /// butuh approval user (`tiko skills approve`) sebelum aktif.
  int emitSkillDrafts(String dir, List<dynamic> candidates) {
    var written = 0;
    for (final raw in candidates) {
      if (raw is! Map<String, dynamic>) continue;
      final name = raw['suggested_name']?.toString() ?? 'workflow';
      final slug = name
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
          .replaceAll(RegExp(r'^-|-$'), '');
      final sequence = [
        for (final t in (raw['sequence'] as List? ?? const [])) t.toString(),
      ];
      final steps = [
        for (var i = 0; i < sequence.length; i++)
          '${i + 1}. Panggil tool `${sequence[i]}`.',
      ];
      final content = '''---
name: $name
description: Kandidat workflow terinduksi dari ${raw['occurrences']} trayektori sukses (urutan tool berulang). Review sebelum approval.
triggers: [${sequence.first}]
tools: [${sequence.join(', ')}]
version: 1
status: draft
---

# Workflow terinduksi (kandidat — belum disetujui)

Sumber: induksi deterministik dari trayektori sukses
(docs/21 §2.9). Terjadi ${raw['occurrences']}x di ${raw['sessions']} sesi.

Langkah urutan tool:

${steps.join('\n')}

Verifikasi setiap langkah sebelum mengikuti urutan ini; kandidat hanya
pola statistik, bukan resep terverifikasi.
''';
      final target = File(
        p.join(dir, slug, 'SKILL.md'),
      );
      target.parent.createSync(recursive: true);
      target.writeAsStringSync(content);
      written++;
    }
    return written;
  }
}
