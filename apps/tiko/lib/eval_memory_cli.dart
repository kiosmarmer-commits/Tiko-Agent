import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

/// Helper GAP-6 (docs/88, docs/95): menanam fakta-fakta yang diketahui ke
/// memori runtime sebelum `tiko eval memory` dijalankan, sehingga subset
/// LongMemEval-style jadi **mandiri dan dapat direproduksi** — skor
/// mengukur retrieval + jawaban atas fakta yang pasti ada, bukan bergantung
/// pada isi memori produksi yang selalu berubah.
///
/// Format fakta JSONL: `{"text": "...", "kind": "fact|preference|episode",
/// "importance": 0.0..1.0}` (kind/importance opsional). Semua fakta di-scope
/// ke ownerKey yang sama dengan pemanggilan `runLongMemEval` default
/// (`longmemeval`).
///
/// Fail-open per baris tapi jujur: baris korup/kosong dihitung `corrupt`,
/// kegagalan upsert dihitung `failed` — CLI pemanggil wajib gagal-closed
/// (exit 3) bila `seeded == 0` sementara file berisi fakta, karena eval
/// tanpa seed tidak bermakna.
class LongMemEvalSeedReport {
  const LongMemEvalSeedReport({
    required this.seeded,
    required this.corrupt,
    required this.failed,
  });

  final int seeded;
  final int corrupt;
  final int failed;

  Map<String, dynamic> toJson() => {
        'seeded': seeded,
        'corrupt': corrupt,
        'failed': failed,
      };
}

Future<LongMemEvalSeedReport> seedLongMemEvalFacts({
  required MemoryStore memory,
  required String factsPath,
  String ownerKey = 'longmemeval',
}) async {
  var seeded = 0;
  var corrupt = 0;
  var failed = 0;
  var n = 0;
  for (final line in File(factsPath).readAsLinesSync()) {
    final t = line.trim();
    if (t.isEmpty) continue;
    final Object? decoded;
    try {
      decoded = jsonDecode(t);
    } on FormatException {
      corrupt++;
      continue;
    }
    if (decoded is! Map<String, dynamic>) {
      corrupt++;
      continue;
    }
    final text = decoded['text']?.toString() ?? '';
    if (text.trim().isEmpty) {
      corrupt++;
      continue;
    }
    final importance = (decoded['importance'] as num?)?.toDouble() ?? 0.9;
    try {
      await memory.upsertFact(Fact(
        id: 'longmemeval-seed-${++n}',
        text: text,
        kind: decoded['kind']?.toString() ?? 'fact',
        importance: importance.clamp(0.0, 1.0),
        ownerKey: ownerKey,
        createdAt: DateTime.now().toUtc(),
      ));
      seeded++;
    } catch (_) {
      failed++; // best-effort per fakta, dihitung jujur di laporan
    }
  }
  return LongMemEvalSeedReport(
      seeded: seeded, corrupt: corrupt, failed: failed);
}
