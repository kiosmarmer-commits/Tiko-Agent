import 'dart:convert';

/// Kesalahan API Tiko-Agent: respons non-2xx dari agentd.
///
/// Fail-closed: setiap respons non-2xx dilempar sebagai [ApiException]
/// dengan [statusCode], [code], dan [message] yang diekstrak dari body
/// JSON error agentd (`{"error": {"code", "message"}}` atau
/// `{"code", "message"}`).
class ApiException implements Exception {
  const ApiException({
    required this.statusCode,
    required this.code,
    required this.message,
    this.body,
  });

  /// Kode status HTTP (401, 404, 429, 500, ...).
  final int statusCode;

  /// Kode error mesin (mis. `unauthorized`, `invalid_request`, `not_found`).
  final String code;

  /// Pesan error yang bisa ditampilkan ke pengembang.
  final String message;

  /// Body mentah respons (bila ada) untuk debugging.
  final String? body;

  /// Bangun dari respons HTTP non-2xx. Body diabaikan bila bukan JSON.
  factory ApiException.fromResponse(
    int statusCode,
    String body,
  ) {
    var code = 'http_$statusCode';
    var message = 'HTTP $statusCode';
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final err = decoded['error'];
        if (err is Map) {
          code = (err['code'] as String?) ?? code;
          message = (err['message'] as String?) ?? message;
        } else {
          code = (decoded['code'] as String?) ?? code;
          message = (decoded['message'] as String?) ?? message;
        }
      }
    } on FormatException {
      // best-effort: body bukan JSON, pakai default di atas.
    }
    return ApiException(
      statusCode: statusCode,
      code: code,
      message: message,
      body: body.isEmpty ? null : body,
    );
  }

  /// 401/403: kredensial salah atau peran API key tidak diizinkan (RBAC).
  bool get isAuthError => statusCode == 401 || statusCode == 403;

  /// 429: kena rate limit — aman untuk dicoba ulang setelah [retryAfter].
  bool get isRateLimited => statusCode == 429;

  /// 5xx: kesalahan sisi server.
  bool get isServerError => statusCode >= 500;

  @override
  String toString() => 'ApiException($statusCode, $code): $message';
}
