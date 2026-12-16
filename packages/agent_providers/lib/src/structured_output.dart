import 'dart:convert';

/// Port pola **instructor** (567-labs/instructor, MIT — riset #7 docs/90,
/// kategori B): structured output dengan siklus perbaikan. Attempt pertama
/// normal; bila parse/validasi gagal, LLM dipanggil ulang dengan repair
/// hint berisi error eksak. Fail-closed: setelah [StructuredOutput.requestJson]
/// kehabisan attempt, error menggabungkan semua kegagalan — tidak ada
/// jawaban samar yang lolos.
abstract final class StructuredOutput {
  /// Ekstraksi objek JSON dari teks LLM: strip code fence, ambil objek
  /// seimbang pertama (sadar string-escape), buang teks di luar objek.
  /// Return null bila tidak ada objek valid — bukan throw.
  static Map<String, dynamic>? extractJson(String text) {
    var t = text.trim();
    if (t.startsWith('```')) {
      t = t.replaceFirst(RegExp(r'^```(?:json)?\s*'), '');
      t = t.replaceFirst(RegExp(r'\s*```$'), '');
    }
    final start = t.indexOf('{');
    if (start < 0) return null;
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var i = start; i < t.length; i++) {
      final ch = t[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == r'\') {
          escaped = true;
        } else if (ch == '"') {
          inString = false;
        }
        continue;
      }
      if (ch == '"') {
        inString = true;
      } else if (ch == '{') {
        depth++;
      } else if (ch == '}') {
        depth--;
        if (depth == 0) {
          final candidate = t.substring(start, i + 1);
          try {
            final decoded = jsonDecode(candidate);
            return decoded is Map<String, dynamic> ? decoded : null;
          } on FormatException {
            return null;
          }
        }
      }
    }
    return null;
  }

  /// Siklus structured output. [call] menerima repair hint (null pada
  /// attempt pertama) dan mengembalikan teks LLM. [validate] return null
  /// bila JSON valid, atau pesan error eksak untuk dikirim balik ke model.
  /// Throw [StateError] bila semua attempt gagal (pesan memuat tiap error).
  static Future<StructuredOutputResult> requestJson({
    required Future<String> Function(String? repairHint) call,
    required String? Function(Map<String, dynamic> json) validate,
    int maxAttempts = 2,
  }) async {
    final errors = <String>[];
    var repairHint = '';
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      final text = await call(attempt > 1 ? repairHint : null);
      final json = extractJson(text);
      if (json == null) {
        errors.add(
          'attempt $attempt: tidak ada objek JSON valid dalam respons',
        );
        repairHint =
            'Respons sebelumnya tidak mengandung objek JSON valid. '
            'Balas HANYA satu objek JSON tanpa teks lain.';
        continue;
      }
      final violation = validate(json);
      if (violation != null) {
        errors.add('attempt $attempt: $violation');
        repairHint =
            'JSON sebelumnya ditolak validasi: $violation\n'
            'Perbaiki dan balas HANYA objek JSON lengkap.';
        continue;
      }
      return StructuredOutputResult(
        json,
        StructuredOutputReport(
          attempts: attempt,
          errors: List.unmodifiable(errors),
          usedRepair: attempt > 1,
        ),
      );
    }
    throw StateError(
      'structured output gagal setelah $maxAttempts attempt: '
      '${errors.join(' | ')}',
    );
  }
}

class StructuredOutputReport {
  const StructuredOutputReport({
    required this.attempts,
    required this.errors,
    required this.usedRepair,
  });

  final int attempts;
  final List<String> errors;
  final bool usedRepair;
}

class StructuredOutputResult {
  const StructuredOutputResult(this.json, this.report);
  final Map<String, dynamic> json;
  final StructuredOutputReport report;
}
