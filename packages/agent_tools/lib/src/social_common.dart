// Fondasi bersama paket social-commerce (docs/69): konfigurasi platform,
// transport HTTP injectable, resolver token, dan guard. Konvensi repo:
// additive-only, default-off (semua tool social mati tanpa config
// `social.enabled` + `social.platforms.<name>.enabled`), fail-closed
// (tanpa kredensial → error jelas, tanpa fallback diam-diam), kredensial
// hanya env-ref (`env:VAR`) atau credential store (provider
// `oauth:<connection>`) — token tidak pernah ditampilkan ke model.
// Tanpa dependensi baru; HTTP di atas package:http yang sudah ada.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Transport HTTP social (injectable untuk test deterministik):
/// kembalikan (status, body-string). Body request berupa String atau
/// byte list `List<int>` (upload media biner).
typedef SocialHttp = Future<(int, String)> Function(
  String method,
  Uri uri,
  Map<String, String> headers,
  Object body,
);

/// Variasi transport yang juga mengembalikan header respons (dipakai
/// adapter yang butuh header, mis. id post di header respons).
typedef SocialHttpFull = Future<({int status, String body, String location})>
    Function(String method, Uri uri, Map<String, String> headers, Object body);

/// Default di atas package:http; body String atau byte list `List<int>`.
Future<({int status, String body, String location})> defaultSocialHttpFull(
  String method,
  Uri uri,
  Map<String, String> headers,
  Object body,
) async {
  final request = http.Request(method, uri)..headers.addAll(headers);
  if (body is List<int>) {
    request.bodyBytes = body;
  } else {
    request.body = body.toString();
  }
  final response = await http.Response.fromStream(await request.send());
  return (
    status: response.statusCode,
    body: utf8.decode(response.bodyBytes, allowMalformed: true),
    location: response.headers['location'] ?? '',
  );
}

Future<(int, String)> defaultSocialHttp(
  String method,
  Uri uri,
  Map<String, String> headers,
  Object body,
) async {
  final r = await defaultSocialHttpFull(method, uri, headers, body);
  return (r.status, r.body);
}

/// Batas unduh media (byte): di atas ini adapter menolak dengan pesan jujur
/// (mencegah OOM di host kecil, mis. Android).
const int maxSocialMediaBytes = 64 << 20;

/// Pengunduh media byte (injectable untuk test): URL → byte unduhan.
typedef SocialMediaFetcher = Future<Uint8List> Function(String url);

/// Default di atas package:http dengan guard batas ukuran.
Future<Uint8List> defaultSocialMediaFetcher(String url) async {
  final response = await http.get(Uri.parse(url)).timeout(
        const Duration(seconds: 60),
      );
  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw SocialError(
      'unduh media gagal (HTTP ${response.statusCode}) dari $url',
    );
  }
  if (response.bodyBytes.isEmpty) throw SocialError('media kosong: $url');
  if (response.bodyBytes.length > maxSocialMediaBytes) {
    throw SocialError(
      'media ${response.bodyBytes.length} byte melebihi batas '
      '$maxSocialMediaBytes byte',
    );
  }
  return response.bodyBytes;
}

/// Unduh media dari URL (dipakai adapter yang butuh byte lokal); maksimal
/// [maxSocialMediaBytes] — melebihi → error jelas.
Future<Uint8List> socialDownloadMedia(SocialMediaFetcher fetcher, String url) =>
    fetcher(url);

/// Error social dengan pesan operator-ready (selalu diteruskan ke hasil
/// tool, tidak pernah ditelan).
class SocialError implements Exception {
  SocialError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Konfigurasi satu platform social dari YAML `social.platforms.<name>`.
/// Semua kredensial wajib referensi (env-ref / nama koneksi OAuth) — nilai
/// token literal di file config ditolak.
class SocialPlatformConfig {
  const SocialPlatformConfig({
    required this.platform,
    this.enabled = false,
    this.connection = '',
    this.tokenRef = '',
    this.accountId = '',
    this.apiBase = '',
    this.authScheme = 'bearer',
    this.dryRun = false,
  });

  /// Nama platform kanonik: wordpress | blogger | linkedin | x | pinterest |
  /// youtube | instagram | facebook_pages | tiktok.
  final String platform;

  /// Opt-in per platform (default off). Master `social.enabled` juga wajib.
  final bool enabled;

  /// Nama koneksi OAuth di `oauth.connections` (provider `oauth:<name>`).
  final String connection;

  /// Referensi `env:VAR` berisi token statis (bearer token, atau
  /// `user:app_password` bila authScheme=basic).
  final String tokenRef;

  /// Identitas akun platform: page_id (facebook_pages), ig_user_id
  /// (instagram), blog_id (blogger), board_id default (pinterest),
  /// channel/nama situs (wordpress), dsb.
  final String accountId;

  /// Override base URL API (mis. WordPress self-host:
  /// `https://blog.example.com`). Harus https.
  final String apiBase;

  /// bearer | basic — bearer (default) memakai token apa adunya; basic
  /// meng-encode nilai `user:app_password` (WordPress Application Password).
  final String authScheme;

  /// `social.platforms.<name>.dry_run` — true = request disusun tapi TIDAK
  /// dikirim (hasil memuat preview); default false.
  final bool dryRun;

  /// Parse dari raw YAML map; ArgumentError bila tidak valid (dilaporkan
  /// sebagai ConfigIssue non-fatal oleh runtime, pola docs/31).
  factory SocialPlatformConfig.fromMap(String platform, dynamic raw) {
    if (raw == null) {
      return SocialPlatformConfig(platform: platform);
    }
    if (raw is! Map) {
      throw ArgumentError('social.platforms.$platform harus berupa map');
    }
    final cfg = SocialPlatformConfig(
      platform: platform,
      enabled: raw['enabled'] == true,
      connection: '${raw['connection'] ?? ''}'.trim(),
      tokenRef: '${raw['token'] ?? ''}'.trim(),
      accountId: '${raw['account_id'] ?? ''}'.trim(),
      apiBase: '${raw['api_base'] ?? ''}'.trim(),
      authScheme: '${raw['auth_scheme'] ?? 'bearer'}'.trim(),
      dryRun: raw['dry_run'] == true,
    );
    if (cfg.tokenRef.isNotEmpty &&
        !cfg.tokenRef.startsWith('env:')) {
      throw ArgumentError(
        'social.platforms.$platform.token wajib referensi env:VAR — '
        'nilai literal tidak diperbolehkan',
      );
    }
    if (cfg.apiBase.isNotEmpty &&
        !cfg.apiBase.startsWith('https://')) {
      throw ArgumentError(
        'social.platforms.$platform.api_base wajib https://',
      );
    }
    if (cfg.connection.isEmpty && cfg.tokenRef.isEmpty) {
      throw ArgumentError(
        'social.platforms.$platform butuh `connection` (OAuth) atau '
        '`token` (env:VAR) — tanpa keduanya platform tidak pernah bisa '
        'menyampaikan kredensial',
      );
    }
    return cfg;
  }

  Map<String, dynamic> toStatusMap() => {
        'platform': platform,
        'enabled': enabled,
        'auth': connection.isNotEmpty ? 'oauth:$connection' : 'env-token',
        if (accountId.isNotEmpty) 'account_id': accountId,
        'dry_run': dryRun,
      };
}

/// Resolver token: [connection] → token dari credential store; token statis
/// dari env. Mengembalikan null bila tidak ada (fail-closed diputuskan
/// pemanggil). Token tidak pernah di-log.
typedef SocialTokenResolver = Future<String?> Function(String connection);

/// Resolusi kredensial satu platform: koneksi OAuth lebih dulu, lalu
/// env-ref. Lempar [SocialError] bila tidak ketemu (fail-closed, pesan
/// jelas tanpa nilai token).
Future<String> socialResolveToken(
  SocialPlatformConfig cfg,
  SocialTokenResolver? resolver,
  Map<String, String> env,
) async {
  if (cfg.connection.isNotEmpty) {
    final token = await resolver?.call(cfg.connection);
    if (token != null && token.isNotEmpty) return token;
    throw SocialError(
      'token untuk koneksi "${cfg.connection}" tidak ada di credential '
      'store — jalankan oauth_connect dahulu (fail-closed)',
    );
  }
  final ref = cfg.tokenRef;
  if (ref.startsWith('env:')) {
    final value = env[ref.substring(4)] ?? '';
    if (value.isNotEmpty) return value;
    throw SocialError(
      'env ${ref.substring(4)} tidak tersedia (fail-closed)',
    );
  }
  throw SocialError(
    'platform ${cfg.platform} tanpa kredensial yang valid (fail-closed)',
  );
}

/// Header Authorization sesuai authScheme.
Map<String, String> socialAuthHeader(SocialPlatformConfig cfg, String token) {
  if (cfg.authScheme == 'basic') {
    return {
      'Authorization': 'Basic ${base64Encode(utf8.encode(token))}',
    };
  }
  return {'Authorization': 'Bearer $token'};
}

/// Bangun hasil sukses standar (JSON string) untuk tool social.
String socialResultOk(
  String platform,
  Map<String, dynamic> data,
) {
  return jsonEncode({
    'ok': true,
    'platform': platform,
    ...data,
  });
}

/// Bangun hasil gagal standar (JSON string, isError diputuskan pemanggil).
String socialResultErr(String message) =>
    jsonEncode({'ok': false, 'error': message});

/// Kirim request JSON/form via [http]; non-2xx → [SocialError] dengan
/// potongan body (di-truncate); 2xx body kosong → map kosong.
Future<Map<String, dynamic>> socialSendJson(
  String method,
  Uri uri,
  Map<String, String> headers,
  Object body,
  SocialHttp http,
) async {
  final (status, respBody) = await http(method, uri, headers, body);
  if (status < 200 || status >= 300) {
    throw SocialError(
      'API $uri menolak (HTTP $status): ${socialClip(respBody, 300)}',
    );
  }
  if (respBody.trim().isEmpty) return const {};
  final decoded = jsonDecode(respBody);
  if (decoded is Map<String, dynamic>) return decoded;
  return {'raw': decoded};
}

/// Encode form-urlencoded dari map string.
String socialForm(Map<String, String> fields) => fields.entries
    .map((e) =>
        '${Uri.encodeQueryComponent(e.key)}='
        '${Uri.encodeQueryComponent(e.value)}')
    .join('&');

/// Potong teks dengan ellipsis (pembatas panjang deterministik).
String socialClip(String s, int max) {
  s = s.trim();
  if (s.length <= max) return s;
  return '${s.substring(0, max)}…';
}

/// Validasi batas teks per platform; kembalikan null bila lolos, pesan
/// error bila melebihi (jujur sebelum kirim, bukan setelah ditolak API).
String? socialCheckTextLimit(String platform, String text) {
  const limits = <String, int>{
    'x': 280,
    'instagram': 2200,
    'tiktok': 2200,
    'facebook_pages': 5000,
    'linkedin': 3000,
    'pinterest': 500,
    'youtube': 5000,
    'blogger': 1000000,
    'wordpress': 1000000,
  };
  final limit = limits[platform];
  if (limit == null) return 'platform tidak dikenal: $platform';
  if (text.length > limit) {
    return 'teks ${text.length} karakter melebihi batas $platform '
        '($limit karakter)';
  }
  return null;
}

/// Baca file media lokal di dalam workspace; lempar [SocialError] bila
/// di luar workspace / tidak ada / terlalu besar. (Pola path-safety
/// feed_watcher: normalisasi + wajib di dalam root.)
Future<Uint8List> socialReadLocalMedia(
  String workspacePath,
  String rawPath,
) async {
  final canonical = _resolveInsideWorkspace(workspacePath, rawPath);
  if (canonical == null) {
    throw SocialError('path media di luar workspace ditolak: $rawPath');
  }
  final file = File(canonical);
  if (!file.existsSync()) {
    throw SocialError('file media tidak ada: $rawPath');
  }
  final bytes = await file.readAsBytes();
  if (bytes.length > maxSocialMediaBytes) {
    throw SocialError(
      'media ${bytes.length} byte melebihi batas $maxSocialMediaBytes byte',
    );
  }
  return bytes;
}

String? _resolveInsideWorkspace(String workspacePath, String raw) {
  // Import path package tidak bisa (hindari dependensi tambahan di file
  // ini) — pakai Uri/normalisasi manual konsisten feed_watcher.
  final base = Directory(workspacePath).absolute.path;
  String candidate;
  if (raw.startsWith('/')) {
    candidate = raw;
  } else {
    candidate = base.endsWith('/')
        ? '$base$raw'
        : '$base/$raw';
  }
  final parts = <String>[];
  for (final seg in candidate.split('/')) {
    if (seg.isEmpty || seg == '.') continue;
    if (seg == '..') {
      if (parts.isEmpty) return null;
      parts.removeLast();
      continue;
    }
    parts.add(seg);
  }
  final normalized = '/${parts.join('/')}';
  final rootNorm = base.endsWith('/') && base.length > 1
      ? base.substring(0, base.length - 1)
      : base;
  if (normalized != rootNorm &&
      !normalized.startsWith('$rootNorm/')) {
    return null;
  }
  return normalized;
}

/// Guess content-type dari ekstensi file (cukup untuk upload media umum).
String socialGuessContentType(String path) {
  final lower = path.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.gif')) return 'image/gif';
  if (lower.endsWith('.mp4')) return 'video/mp4';
  if (lower.endsWith('.mov')) return 'video/quicktime';
  return 'image/jpeg';
}
