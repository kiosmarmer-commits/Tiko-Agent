import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

/// CLI `tiko eval distill` (GAP-7, docs/88 & docs/94): membangun dataset
/// distilasi dari trajectory produksi via [distillTrajectories] — filter
/// turn gagal/kosong, buang duplikat, clip sisi panjang, encode JSONL
/// deterministik (`harness-aware-stepwise-v1`).
///
/// Mode (docs/94):
/// - **Bangun**: `--trajectory <file.jsonl>` ATAU `--dir <folder>`
///   (semua `*.jsonl` terurut path, format TrajectoryLogger/ekspor
///   `exportForTraining` kompatibel `DistillTurn.fromJson`), plus gerbang
///   kualitas opsional `--min-pairs N` (fail-closed: tidak menulis file
///   bila pasangan diterima < N) dan split deterministik `--val-ratio R`
///   + `--val-out <file.jsonl>`.
/// - **Validasi**: `--validate <d.jsonl>` — cek skema + statistik dataset
///   jadi tanpa menulis apa pun (exit 1 bila ada baris invalid).
///
/// Fail-closed terhadap input: file/folder trajectory yang tidak ada
/// melempar [FileSystemException] alami dari dart:io; baris JSON korup
/// dilewati (dihitung `corrupt`, tidak pernah menggagalkan seluruh
/// dataset).
class EvalDistillReport {
  const EvalDistillReport({
    required this.accepted,
    required this.skipped,
    required this.corrupt,
    required this.outPath,
    this.wrote = false,
    this.sources = 1,
    this.minPairs,
    this.gatePassed,
    this.trainLines,
    this.valLines,
    this.valOutPath,
  });

  final int accepted;
  final int skipped;
  final int corrupt;
  final String outPath;
  final bool wrote;

  /// Jumlah file JSONL sumber yang dibaca (1 untuk `--trajectory`).
  final int sources;

  /// Gerbang kualitas opsional: pasangan minimum yang wajib diterima.
  final int? minPairs;

  /// Null bila gerbang tidak diaktifkan; false → tidak ada file ditulis.
  final bool? gatePassed;

  /// Split deterministik opsional (docs/94 §2.3).
  final int? trainLines;
  final int? valLines;
  final String? valOutPath;

  Map<String, dynamic> toJson() => {
        'accepted': accepted,
        'skipped': skipped,
        'corrupt': corrupt,
        'out': outPath,
        'wrote': wrote,
        'sources': sources,
        if (minPairs != null) 'min_pairs': minPairs,
        if (gatePassed != null) 'gate_passed': gatePassed,
        if (trainLines != null) 'train_lines': trainLines,
        if (valLines != null) 'val_lines': valLines,
        if (valOutPath != null) 'val_out': valOutPath,
      };
}

Future<EvalDistillReport> runEvalDistill({
  String? trajectoryPath,
  String? directoryPath,
  required String outPath,
  int maxCharsPerSide = 8000,
  int? minPairs,
  double valRatio = 0.0,
  String? valOutPath,
}) async {
  final turns = <DistillTurn>[];
  var corrupt = 0;
  var sources = 0;

  void readLines(List<String> lines) {
    for (final line in lines) {
      final t = line.trim();
      if (t.isEmpty) continue;
      try {
        turns.add(DistillTurn.fromJson(jsonDecode(t) as Map<String, dynamic>));
      } on FormatException {
        corrupt++;
      }
    }
  }

  if (trajectoryPath != null && trajectoryPath.trim().isNotEmpty) {
    sources = 1;
    readLines(File(trajectoryPath).readAsLinesSync());
  } else {
    final dir = Directory(directoryPath!);
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.jsonl'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    sources = files.length;
    for (final f in files) {
      readLines(f.readAsLinesSync());
    }
  }

  final report = distillTrajectories(turns, maxCharsPerSide: maxCharsPerSide);
  final gatePassed = minPairs == null ? null : report.accepted >= minPairs;
  final lines = report.jsonl.isEmpty
      ? const <String>[]
      : report.jsonl.split('\n');

  final train = <String>[];
  final val = <String>[];
  if (valOutPath != null && valRatio > 0 && lines.isNotEmpty) {
    final split = splitDistillDatasetLines(lines, valRatio: valRatio);
    train
      ..clear()
      ..addAll(split.train);
    val.addAll(split.val);
  }

  var wrote = false;
  if (gatePassed != false && report.jsonl.isNotEmpty) {
    void ensureParent(File f) {
      if (!f.parent.existsSync()) f.parent.createSync(recursive: true);
    }

    final outFile = File(outPath);
    ensureParent(outFile);
    // Saat split aktif, file utama = train saja; val terpisah di
    // [valOutPath]. Tanpa split, file utama = seluruh dataset.
    final useSplit = valOutPath != null && valRatio > 0;
    if (useSplit) {
      outFile.writeAsStringSync(
          train.isEmpty ? '' : '${train.join('\n')}\n');
      final valFile = File(valOutPath);
      ensureParent(valFile);
      valFile.writeAsStringSync(val.isEmpty ? '' : '${val.join('\n')}\n');
    } else {
      outFile.writeAsStringSync('${report.jsonl}\n');
    }
    wrote = true;
  }
  return EvalDistillReport(
    accepted: report.accepted,
    skipped: report.skipped,
    corrupt: corrupt,
    outPath: outPath,
    wrote: wrote,
    sources: sources,
    minPairs: minPairs,
    gatePassed: gatePassed,
    trainLines: train.isEmpty ? null : train.length,
    valLines: valOutPath == null || valRatio <= 0 ? null : val.length,
    valOutPath: valOutPath,
  );
}

/// Mode `--validate <d.jsonl>`: validasi skema + statistik dataset jadi.
/// Tidak menulis file apa pun; laporan JSON untuk CLI.
Future<DatasetValidateReport> runEvalDistillValidate({
  required String datasetPath,
}) async {
  final lines = File(datasetPath).readAsLinesSync();
  final validation = validateDistillDataset(lines);
  return DatasetValidateReport(
    datasetPath: datasetPath,
    validation: validation,
  );
}

class DatasetValidateReport {
  const DatasetValidateReport({
    required this.datasetPath,
    required this.validation,
  });

  final String datasetPath;
  final DistillDatasetValidation validation;

  bool get ok => validation.ok;

  Map<String, dynamic> toJson() => {
        'dataset': datasetPath,
        ...validation.toJson(),
      };
}
