// social_oauth (docs/69): preset OAuth 2.0 resmi per platform social di
// atas layer generik `OAuthConnectionConfig` (docs/31). Operator hanya
// menulis `oauth.social.<platform>: {client_id: env:VAR, ...}` di YAML —
// URL authorize/token dan scope resmi diambil dari preset di sini.
// Tidak ada kelas Tool baru (kontrak wiring aman): murni helper konfigurasi
// yang dipakai tiko_runtime saat menyusun peta koneksi OAuth.

import 'oauth_connection.dart';

/// Preset endpoint + scope resmi satu platform.
class SocialOAuthPreset {
  const SocialOAuthPreset({
    required this.authorizeUrl,
    required this.tokenUrl,
    required this.scopes,
    this.usePkce = true,
    this.redirectPort = 0,
    this.note = '',
  });

  final String authorizeUrl;
  final String tokenUrl;
  final List<String> scopes;
  final bool usePkce;

  /// Port loopback tetap bila provider mewajibkan redirect terdaftar
  /// (0 = ephemeral).
  final int redirectPort;

  /// Catatan review aplikasi (jujur: banyak provider butuh app review
  /// sebelum scope posting tersedia).
  final String note;
}

/// Preset resmi per platform (URL endpoint sesuai dokumentasi provider
/// Desember 2026; scope minimal untuk posting/inbox/analytics).
const Map<String, SocialOAuthPreset> socialOAuthPresets = {
  'x': SocialOAuthPreset(
    authorizeUrl: 'https://twitter.com/i/oauth2/authorize',
    tokenUrl: 'https://api.twitter.com/2/oauth2/token',
    scopes: ['tweet.read', 'tweet.write', 'users.read', 'offline.access'],
    note: 'OAuth 2.0 user context; butuh developer app (Basic tier '
        'cukup untuk posting rate rendah).',
  ),
  'linkedin': SocialOAuthPreset(
    authorizeUrl: 'https://www.linkedin.com/oauth/v2/authorization',
    tokenUrl: 'https://www.linkedin.com/oauth/v2/accessToken',
    scopes: ['openid', 'profile', 'w_member_social'],
    redirectPort: 0,
    note: 'w_member_social butuh app review LinkedIn sebelum produksi.',
  ),
  'youtube': SocialOAuthPreset(
    authorizeUrl: 'https://accounts.google.com/o/oauth2/v2/auth',
    tokenUrl: 'https://oauth2.googleapis.com/token',
    scopes: [
      'https://www.googleapis.com/auth/youtube.upload',
      'https://www.googleapis.com/auth/youtube.force-ssl',
    ],
    note: 'Google Cloud OAuth client; redirect port tetap wajib didaftarkan '
        '(http://127.0.0.1:<port>/callback).',
  ),
  'pinterest': SocialOAuthPreset(
    authorizeUrl: 'https://www.pinterest.com/oauth/',
    tokenUrl: 'https://api.pinterest.com/v5/oauth/token',
    scopes: ['boards:read', 'pins:read', 'pins:write'],
    note: 'Scope pins:write butuh app review Pinterest.',
  ),
  'instagram': SocialOAuthPreset(
    authorizeUrl: 'https://www.facebook.com/v21.0/dialog/oauth',
    tokenUrl: 'https://graph.facebook.com/v21.0/oauth/access_token',
    scopes: [
      'instagram_basic',
      'instagram_content_publish',
      'instagram_manage_comments',
      'pages_show_list',
      'pages_read_engagement',
    ],
    note: 'Instagram Graph API via Facebook Page (Business/Creator); app '
        'review Meta wajib untuk scope content_publish.',
  ),
  'facebook_pages': SocialOAuthPreset(
    authorizeUrl: 'https://www.facebook.com/v21.0/dialog/oauth',
    tokenUrl: 'https://graph.facebook.com/v21.0/oauth/access_token',
    scopes: [
      'pages_manage_posts',
      'pages_read_engagement',
      'pages_manage_engagement',
      'pages_show_list',
    ],
    note: 'Token Page didapat via /me/accounts setelah login user.',
  ),
  'tiktok': SocialOAuthPreset(
    authorizeUrl: 'https://www.tiktok.com/v2/auth/authorize/',
    tokenUrl: 'https://open.tiktokapis.com/v2/oauth/token/',
    scopes: ['user.info.basic', 'video.publish', 'video.upload'],
    note: 'Content Posting API terbatas untuk client belum audited '
        '(unevaluated); posting privat/audience-restricted.',
  ),
  // Blogger memakai endpoint Google yang sama dengan YouTube, scope blog.
  'blogger': SocialOAuthPreset(
    authorizeUrl: 'https://accounts.google.com/o/oauth2/v2/auth',
    tokenUrl: 'https://oauth2.googleapis.com/token',
    scopes: ['https://www.googleapis.com/auth/blogger'],
  ),
  // WordPress: tanpa preset OAuth — jalur resmi termudah adalah REST API +
  // Application Password (token statis env:VAR, auth_scheme: basic).
  // wordpress.com OAuth tersedia bila dibutuhkan; lihat docs/69 §2.
};

/// Bangun [OAuthConnectionConfig] untuk platform social dari raw YAML
/// `oauth.social.<platform>`:
/// `{client_id: env:VAR, client_secret?: env:VAR, redirect_port?: int,
///   scopes?: [tambahan]}`.
/// Nama koneksi yang dihasilkan: `social-<platform>` (unik, tidak bisa
/// menabrak koneksi generik operator kecuali sengaja diberi nama sama —
/// benturan dilempar ArgumentError).
OAuthConnectionConfig socialOAuthConnectionFromYaml(
  String platform,
  dynamic raw,
) {
  final preset = socialOAuthPresets[platform];
  if (preset == null) {
    throw ArgumentError(
      'oauth.social.$platform: platform tidak punya preset OAuth '
      '(didukung: ${socialOAuthPresets.keys.join(', ')})',
    );
  }
  if (raw is! Map) {
    throw ArgumentError('oauth.social.$platform harus berupa map');
  }
  final clientId = '${raw['client_id'] ?? ''}'.trim();
  if (!clientId.startsWith('env:')) {
    throw ArgumentError(
      'oauth.social.$platform.client_id wajib referensi env:VAR',
    );
  }
  final clientSecret = '${raw['client_secret'] ?? ''}'.trim();
  if (clientSecret.isNotEmpty && !clientSecret.startsWith('env:')) {
    throw ArgumentError(
      'oauth.social.$platform.client_secret wajib referensi env:VAR',
    );
  }
  final extraScopes = (raw['scopes'] as List?)
      ?.map((s) => '$s'.trim())
      .where((s) => s.isNotEmpty)
      .toList() ?? const <String>[];
  final scopes = <String>{
    ...preset.scopes,
    ...extraScopes,
  }.toList();
  final name = 'social-$platform';
  return OAuthConnectionConfig(
    name: name,
    authorizeUrl: preset.authorizeUrl,
    tokenUrl: preset.tokenUrl,
    clientIdRef: clientId,
    clientSecretRef: clientSecret.isEmpty ? null : clientSecret,
    scopes: scopes,
    redirectPort: raw['redirect_port'] is int
        ? raw['redirect_port'] as int
        : preset.redirectPort,
    usePkce: preset.usePkce,
  );
}
