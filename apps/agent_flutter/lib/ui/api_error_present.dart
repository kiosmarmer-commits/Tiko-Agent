import '../data/api_error.dart';
import '../l10n/generated/app_localizations.dart';

/// docs/116: terjemahkan [ApiError] menjadi pesan yang bisa
/// ditindaklanjuti per kode — menggantikan `e.toString()` teknis
/// (`ApiError(network: ...)`) di banner/snackbar. Hint + detail teknis
/// disertakan agar tidak ada informasi hilang; kode `invalidRequest`,
/// `conflict`, dan `unknown` sudah membawa pesan server yang spesifik
/// sehingga diteruskan apa adanya.
String describeApiError(AppLocalizations? loc, Object error) {
  if (error is! ApiError) return error.toString();
  final detail = error.message;
  final String hint;
  switch (error.code) {
    case ApiErrorCode.network:
      hint = loc?.errorNetwork ??
          'Tidak bisa terhubung ke daemon — pastikan daemon berjalan';
    case ApiErrorCode.timeout:
      hint = loc?.errorTimeout ??
          'Waktu tunggu habis — daemon mungkin sibuk; coba lagi';
    case ApiErrorCode.unauthorized:
      hint = loc?.errorUnauthorized ?? 'Token daemon tidak valid atau kadaluarsa';
    case ApiErrorCode.forbidden:
      hint = loc?.errorForbidden ?? 'Akses ditolak daemon';
    case ApiErrorCode.notFound:
      hint = loc?.errorNotFound ??
          'Endpoint tidak ditemukan — versi daemon mungkin lebih lama';
    case ApiErrorCode.notImplemented:
      hint = loc?.errorNotImplemented ?? 'Fitur belum tersedia di versi daemon ini';
    case ApiErrorCode.rateLimited:
      hint = loc?.errorRateLimited ?? 'Dibatasi daemon — tunggu sebentar lalu coba lagi';
    case ApiErrorCode.server:
      hint = loc?.errorServer ?? 'Kesalahan internal daemon';
    case ApiErrorCode.conflict:
    case ApiErrorCode.invalidRequest:
      return detail;
    case ApiErrorCode.unknown:
      return detail.isEmpty ? error.toString() : detail;
  }
  return '$hint — $detail';
}

/// True bila kegagalan layak ditawari tombol retry — dari [ApiError.retryable]
/// (network/timeout/5xx/429). Error non-[ApiError] dianggap tidak retryable
/// (fail-closed): UI tidak menjanjikan pemulihan yang tidak pasti.
bool apiErrorRetryable(Object error) => error is ApiError && error.retryable;
