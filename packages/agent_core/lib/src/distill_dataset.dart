import 'dart:convert';

/// GAP-7 (docs/42, docs/88, docs/94): pemeriksa kualitas + pemecah
/// deterministik untuk dataset distilasi `harness-aware-stepwise-v1`
/// (keluaran `distillTrajectories`).
///
/// Melengkapi [harness_distill.dart] tanpa mengubahnya: dataset yang sudah
/// dihasilkan bisa divalidasi skemanya, didapatkan statistiknya, dan
/// dipecah train/val secara deterministik (hash FNV-1a atas instruction —
/// tanpa RNG, hasil sama di mesin mana pun).
class DistillDatasetIssue {
  const DistillDatasetIssue({required this.line, required this.error});

  /// Baris 0-based dalam file JSONL.
  final int line;
  final String error;

  Map<String, dynamic> toJson() => {'line': line, 'error': error};
}

class DistillSideStats {
  const DistillSideStats({
    required this.min,
    required this.median,
    required this.max,
  });

  final int min;
  final int median;
  final int max;

  Map<String, dynamic> toJson() =>
      {'min': min, 'median': median, 'max': max};
}

class DistillDatasetValidation {
  const DistillDatasetValidation({
    required this.total,
    required this.valid,
    required this.invalid,
    required this.duplicates,
    required this.perHarness,
    required this.instructionChars,
    required this.responseChars,
    required this.issues,
  });

  final int total;
  final int valid;
  final int invalid;
  final int duplicates;
  final Map<String, int> perHarness;
  final DistillSideStats instructionChars;
  final DistillSideStats responseChars;
  final List<DistillDatasetIssue> issues;

  bool get ok => invalid == 0;

  Map<String, dynamic> toJson() => {
        'total': total,
        'valid': valid,
        'invalid': invalid,
        'duplicates': duplicates,
        'per_harness': perHarness,
        'instruction_chars': instructionChars.toJson(),
        'response_chars': responseChars.toJson(),
        'issues': [for (final i in issues) i.toJson()],
        'ok': ok,
      };
}

/// Statistik panjang dari daftar panjang terurut naik; median = elemen
/// tengah (untuk jumlah genap: elemen tengah kiri — deterministik).
DistillSideStats _sideStats(List<int> sortedLengths) {
  if (sortedLengths.isEmpty) {
    return const DistillSideStats(min: 0, median: 0, max: 0);
  }
  final mid = (sortedLengths.length - 1) ~/ 2;
  return DistillSideStats(
    min: sortedLengths.first,
    median: sortedLengths[mid],
    max: sortedLengths.last,
  );
}

/// Validasi skema + statistik dataset JSONL distilasi. Fail-closed per
/// baris: baris yang tidak memenuhi skema dihitung `invalid` beserta
/// alasannya, tidak pernah melempar.
DistillDatasetValidation validateDistillDataset(
  List<String> jsonlLines,
) {
  var invalid = 0;
  var duplicates = 0;
  final issues = <DistillDatasetIssue>[];
  final perHarness = <String, int>{};
  final instructionLengths = <int>[];
  final responseLengths = <int>[];
  final seen = <String>{};
  var valid = 0;

  for (var i = 0; i < jsonlLines.length; i++) {
    final line = jsonlLines[i].trim();
    if (line.isEmpty) continue;
    final Object? decoded;
    try {
      decoded = jsonDecode(line);
    } on FormatException catch (e) {
      invalid++;
      issues.add(DistillDatasetIssue(line: i, error: 'JSON korup: $e'));
      continue;
    }
    if (decoded is! Map<String, dynamic>) {
      invalid++;
      issues.add(DistillDatasetIssue(
          line: i, error: 'baris bukan objek JSON'));
      continue;
    }
    final instruction = decoded['instruction'];
    final response = decoded['response'];
    final toolsUsed = decoded['tools_used'];
    final harness = decoded['harness'];
    final tag = decoded['distillation'];

    if (instruction is! String || instruction.trim().isEmpty) {
      invalid++;
      issues.add(DistillDatasetIssue(
          line: i, error: 'instruction kosong/tipe salah'));
      continue;
    }
    if (response is! String || response.trim().isEmpty) {
      invalid++;
      issues.add(DistillDatasetIssue(
          line: i, error: 'response kosong/tipe salah'));
      continue;
    }
    if (toolsUsed != null && toolsUsed is! List) {
      invalid++;
      issues.add(DistillDatasetIssue(
          line: i, error: 'tools_used harus berupa list'));
      continue;
    }
    if (harness is! String || harness.trim().isEmpty) {
      invalid++;
      issues.add(
          DistillDatasetIssue(line: i, error: 'harness kosong/tipe salah'));
      continue;
    }
    if (tag != 'harness-aware-stepwise-v1') {
      invalid++;
      issues.add(DistillDatasetIssue(
          line: i,
          error: "tag distillation bukan 'harness-aware-stepwise-v1'"));
      continue;
    }
    final key = '$instruction $response';
    if (!seen.add(key)) {
      duplicates++;
      continue;
    }
    valid++;
    perHarness[harness] = (perHarness[harness] ?? 0) + 1;
    instructionLengths.add(instruction.length);
    responseLengths.add(response.length);
  }

  instructionLengths.sort();
  responseLengths.sort();
  return DistillDatasetValidation(
    total: valid + invalid + duplicates,
    valid: valid,
    invalid: invalid,
    duplicates: duplicates,
    perHarness: perHarness,
    instructionChars: _sideStats(instructionLengths),
    responseChars: _sideStats(responseLengths),
    issues: issues,
  );
}

/// FNV-1a 32-bit — deterministik lintas platform (dipakai untuk split).
int fnv1a32(String s) {
  var hash = 0x811c9dc5;
  for (final code in s.codeUnits) {
    hash ^= code;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash;
}

/// Pecah dataset JSONL menjadi (train, val) secara deterministik: baris
/// dengan `fnv1a32(instruction) % 10000 < valRatio * 10000` masuk val,
/// sisanya train. Urutan baris dipertahankan; tanpa RNG.
({List<String> train, List<String> val}) splitDistillDatasetLines(
  List<String> jsonlLines, {
  double valRatio = 0.1,
}) {
  assert(valRatio >= 0.0 && valRatio <= 0.5, 'valRatio harus 0.0..0.5');
  final threshold = (valRatio * 10000).round();
  final train = <String>[];
  final val = <String>[];
  for (final line in jsonlLines) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      train.add(trimmed);
      continue;
    }
    final instruction =
        decoded is Map<String, dynamic> ? decoded['instruction'] : null;
    final key = instruction is String ? instruction : trimmed;
    if (threshold > 0 && fnv1a32(key) % 10000 < threshold) {
      val.add(trimmed);
    } else {
      train.add(trimmed);
    }
  }
  return (train: train, val: val);
}
