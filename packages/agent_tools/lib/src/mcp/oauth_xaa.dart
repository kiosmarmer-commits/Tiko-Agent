/// XAA — Cross App Access (draft-ietf-oauth-cross-app-access) untuk MCP
/// HTTP server yang berada di balik enterprise IdP. Dua leg:
///
/// **Leg 1 (IdP)**: ID-JAG (Identity Assertion Authorization Grant —
/// JWT singkat, umumnya ~5 menit) diterbitkan IdP enterprise ke klien.
/// Tiko TIDAK meminta kredensial IdP mentah: ID-JAG disediakan operator
/// via SecretRef (`env:VAR`) atau diperoleh di luar Tiko.
///
/// **Leg 2 (resource AS)**: ID-JAG ditukar menjadi access token di
/// authorization server milik resource: `grant_type =
/// urn:ietf:params:oauth:grant-type:id-jag` + `assertion` + `client_id`
/// + `resource` (RFC 8707). Access token di-cache sampai kadaluarsa.
///
/// Fail-closed: tanpa ID-JAG / token_url / klien id → error jelas; error
/// OAuth (RFC 6749 §5.2) diteruskan dengan kode dan deskripsinya.

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'oauth.dart';

/// Konfigurasi leg-2 XAA. Semua URL wajib HTTPS. `idJag` adalah nilai
/// assertion yang sudah di-resolve runtime dari SecretRef — tidak boleh
/// kosong saat dipakai (fail-closed).
class McpOAuthXaaConfig {
  McpOAuthXaaConfig({
    required this.tokenUrl,
    required this.clientId,
    required this.resource,
    required this.idJag,
    this.scopes = const [],
    this.authMethod = 'none',
    this.clientSecret = '',
  }) {
    _validateHttps(tokenUrl, 'tokenUrl');
    _validateHttps(resource, 'resource');
    if (clientId.isEmpty) {
      throw ArgumentError.value(clientId, 'clientId', 'must not be empty');
    }
    if (!const {'none', 'post', 'basic'}.contains(authMethod)) {
      throw ArgumentError.value(
          authMethod, 'authMethod', 'must be none|post|basic');
    }
    if (authMethod != 'none' && clientSecret.isEmpty) {
      throw ArgumentError.value(
          clientSecret, 'clientSecret', 'required for $authMethod');
    }
  }

  /// Token endpoint authorization server resource (leg 2).
  final String tokenUrl;

  /// client_id klien di authorization server resource.
  final String clientId;

  /// Resource indicator (RFC 8707) — URL MCP server.
  final String resource;

  /// ID-JAG dari IdP enterprise (SecretRef ter-resolve).
  final String idJag;

  final List<String> scopes;

  /// none | post | basic — autentikasi klien di resource AS.
  final String authMethod;
  final String clientSecret;

  static void _validateHttps(String raw, String field) {
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        !uri.hasScheme ||
        uri.scheme != 'https' ||
        uri.host.isEmpty) {
      throw ArgumentError.value(raw, field, 'must be a valid https:// URL');
    }
  }
}

/// Sumber token leg-2 XAA — implementasi [McpOAuthTokenSource] sehingga
/// bisa dipakai sebagai pengganti langsung client_credentials /
/// authorization_code di konfigurasi server MCP.
class McpOAuthXaa
    implements McpOAuthTokenSource, McpClosableTokenSource {
  McpOAuthXaa(this.config, {http.Client? client, DateTime Function()? clock})
      : _client = client,
        _clock = clock;

  final McpOAuthXaaConfig config;
  final http.Client? _client;
  http.Client? _fallback;
  final DateTime Function()? _clock;

  String? _cachedToken;
  DateTime? _expiresAt;

  @override
  Future<String> token() async {
    final cached = _cachedToken;
    final now = (_clock ?? DateTime.now)();
    if (cached != null &&
        (_expiresAt == null || _expiresAt!.isAfter(now))) {
      return cached;
    }
    if (config.idJag.isEmpty) {
      throw McpOAuthXaaException(
        'ID-JAG tidak tersedia — set oauth.id_jag via SecretRef (env:VAR) '
        'dari IdP enterprise (fail-closed)',
        code: 'no_id_jag',
      );
    }
    final res = await (_client ?? (_fallback ??= http.Client()))
        .post(
          Uri.parse(config.tokenUrl),
          headers: {
            'Content-Type': 'application/x-www-form-urlencoded',
            'Accept': 'application/json',
            if (config.authMethod == 'basic')
              'Authorization': 'Basic ${_basicAuth(
                config.clientId,
                config.clientSecret,
              )}',
          },
          body: _form({
            'grant_type': 'urn:ietf:params:oauth:grant-type:id-jag',
            'assertion': config.idJag,
            'client_id': config.clientId,
            if (config.authMethod == 'post')
              'client_secret': config.clientSecret,
            if (config.scopes.isNotEmpty) 'scope': config.scopes.join(' '),
            'resource': config.resource,
          }),
        )
        .timeout(const Duration(seconds: 30));
    final decoded = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
    if (res.statusCode != 200 || decoded is! Map<String, dynamic>) {
      final err = decoded is Map<String, dynamic>
          ? decoded['error']
          : null;
      final desc = decoded is Map<String, dynamic>
          ? decoded['error_description']
          : null;
      throw McpOAuthXaaException(
        'XAA token exchange gagal (HTTP ${res.statusCode})'
        '${err != null ? ': $err' : ''}'
        '${desc != null ? ' — $desc' : ''}',
        code: err is String ? err : 'token_exchange_failed',
      );
    }
    final accessToken = decoded['access_token'];
    if (accessToken is! String || accessToken.isEmpty) {
      throw const McpOAuthXaaException(
        'Respons XAA tanpa access_token',
        code: 'no_access_token',
      );
    }
    final expiresIn = decoded['expires_in'];
    _cachedToken = accessToken;
    _expiresAt = expiresIn is num
        ? now.add(Duration(seconds: expiresIn.toInt()))
        : null;
    return accessToken;
  }

  @override
  void close() {
    _fallback?.close();
    _fallback = null;
  }

  @override
  void invalidate() {
    _cachedToken = null;
    _expiresAt = null;
  }

  @override
  bool get supportsStepUp => false;

  @override
  Future<bool> stepUpScopes(List<String> additionalScopes) async => false;

  String _basicAuth(String id, String secret) =>
      base64Encode(utf8.encode('$id:$secret'));

  String _form(Map<String, String> fields) => fields.entries
      .map((e) =>
          '${Uri.encodeQueryComponent(e.key)}='
          '${Uri.encodeQueryComponent(e.value)}')
      .join('&');
}

/// Error alur XAA dengan kode OAuth bila tersedia.
class McpOAuthXaaException implements Exception {
  const McpOAuthXaaException(this.message, {this.code});
  final String message;
  final String? code;
  @override
  String toString() => message;
}
