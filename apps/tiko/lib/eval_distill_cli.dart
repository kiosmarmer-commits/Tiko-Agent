import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

/// CLI `tiko eval distill --trajectory <file.jsonl> --out <file.jsonl>`
/// (GAP-7, docs/88): membangun dataset distilasi pertama dari trajectory
/// produksi via [distillTrajectories] — filter turn gagal/kosong, buang
/// duplikat, clip sisi panjang, encode JSONL deterministik
/// (`harness-aware-stepwise-v1`).
///
/// Fail-closed terhadap input: file trajectory yang tidak ada melempar
/// [FileSystemException] alami dari dart:io; baris JSON korup dilewati
/// (dihitung `corrupt`, tidak pernah menggagalkan seluruh dataset).
class EvalDistillReport {
  const EvalDistillReport({
    required this.accepted,
    required this.skipped,
    required this.corrupt,
    required this.outPath,
    this.wrote = false,
  });

  final int accepted;
  final int skipped;
  final int corrupt;
  final String outPath;
  final bool wrote;

  Map<String, dynamic> toJson() => {
        'accepted': accepted,
        'skipped': skipped,
        'corrupt': corrupt,
        'out': outPath,
        'wrote': wrote,
      };
}

Future<EvalDistillReport> runEvalDistill({
  required String trajectoryPath,
  required String outPath,
  int maxCharsPerSide = 8000,
}) async {
  final turns = <DistillTurn>[];
  var corrupt = 0;
  for (final line in File(trajectoryPath).readAsLinesSync()) {
    final t = line.trim();
    if (t.isEmpty) continue;
    try {
      turns.add(DistillTurn.fromJson(jsonDecode(t) as Map<String, dynamic>));
    } on FormatException {
      corrupt++;
    }
  }
  final report = distillTrajectories(turns, maxCharsPerSide: maxCharsPerSide);
  var wrote = false;
  if (report.jsonl.isNotEmpty) {
    final outFile = File(outPath);
    if (!outFile.parent.existsSync()) {
      outFile.parent.createSync(recursive: true);
    }
    outFile.writeAsStringSync('${report.jsonl}\n');
    wrote = true;
  }
  return EvalDistillReport(
    accepted: report.accepted,
    skipped: report.skipped,
    corrupt: corrupt,
    outPath: outPath,
    wrote: wrote,
  );
}
