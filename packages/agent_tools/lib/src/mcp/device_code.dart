import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'oauth.dart';
import 'oauth_authcode.dart';

/// Konfigurasi grant OAuth 2.0 **device code** (RFC 8628) untuk klien MCP
/// di host headless tanpa browser lokal (server, container, SSH).
///
/// Operator memasukkan `user_code` di `verification_uri` dari perangkat
/// lain (ponsel/laptop); klien mem-poll token endpoint sampai otorisasi
/// selesai. Kredensial rahasia tetap lewat SecretRef yang sudah
/// di-resolve runtime — jangan pernah hard-coded.
class McpOAuthDeviceCodeConfig {
  McpOAuthDeviceCodeConfig({
    required this.deviceAuthUrl,
    required this.tokenUrl,
    required this.clientId,
    this.clientSecret = '',
    this.scopes = const [],
    this.authorizeTimeout = const Duration(minutes: 10),
  }) {
    _validateUrl(deviceAuthUrl, 'deviceAuthUrl');
    _validateUrl(tokenUrl, 'tokenUrl');
    if (clientId.isEmpty || clientId.length > 128) {
      throw ArgumentError.value(clientId, 'clientId', 'Expected 1-128 chars');
    }
    if (clientSecret.length > 2048) {
      throw ArgumentError.value(
        clientSecret,
        'clientSecret',
        'Expected 0-2048 chars',
      );
    }
    if (scopes.length > 32 ||
        scopes.any(
          (s) =>
              s.isEmpty ||
              s.length > 128 ||
              RegExp(r'[\x00-\x20\x7F]').hasMatch(s),
        )) {
      throw ArgumentError.value(
        scopes,
        'scopes',
        'Expected at most 32 safe scope strings',
      );
    }
    if (authorizeTimeout <= Duration.zero) {
      throw ArgumentError.value(
        authorizeTimeout,
        'authorizeTimeout',
        'Must be positive',
      );
    }
  }

  final String deviceAuthUrl;
  final String tokenUrl;
  final String clientId;
  final String clientSecret;
  final List<String> scopes;

  /// Batas waktu total menunggu otorisasi pengguna selesai.
  final Duration authorizeTimeout;

  static void _validateUrl(String url, String param) {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !const {'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        RegExp(r'[\x00-\x20\x7F]').hasMatch(url)) {
      throw ArgumentError.value(url, param, 'Expected a safe HTTP(S) URL');
    }
  }
}

/// Sumber token OAuth **device code** (RFC 8628).
///
/// Mengimplementasikan [McpOAuthTokenSource] sehingga bisa dipakai langsung
/// oleh [HttpMcpClient] (field `oauth`). Polling mengikuti spesifikasi:
/// jeda awal dari `interval` respons device endpoint, `slow_down` menambah
/// 5 detik, `authorization_pending` melanjutkan, `expired_token` dan
/// `access_denied` gagal permanen.
class McpOAuthDeviceCode
    implements McpOAuthTokenSource, McpClosableTokenSource {
  McpOAuthDeviceCode(
    this.config, {
    http.Client? client,
    DateTime Function()? clock,
    Future<void> Function(Duration delay)? delayOverride,
  })  : _ownedClient = client,
        _clock = clock ?? DateTime.now,
        _delay = delayOverride ?? ((d) => Future<void>.delayed(d)) {
    _effectiveScopes = List.of(config.scopes);
  }

  final McpOAuthDeviceCodeConfig config;
  final http.Client? _ownedClient;
  final DateTime Function() _clock;
  final Future<void> Function(Duration delay) _delay;

  String? _cachedToken;
  DateTime _expiresAt = DateTime.fromMillisecondsSinceEpoch(0);
  Future<String>? _fetchingToken;
  List<String> _effectiveScopes = const [];

  /// Diagnostik: instruksi otorisasi dari device endpoint terakhir.
  String? verificationUri;
  String? userCode;
  int fetchCount = 0;

  /// Callback opsional yang dipanggil tepat setelah device code diterima
  /// dan sebelum polling token dimulai — host CLI menampilkan instruksi
  /// otorisasi (buka verification_uri, masukkan user_code) di titik ini.
  /// Dipanggil paling banyak sekali per pemanggilan [token].
  void Function(String verificationUri, String userCode)?
      onAuthorizationRequired;

  http.Client? _fallback;
  http.Client get _client => _ownedClient ?? (_fallback ??= http.Client());

  bool get _hasFreshToken =>
      _cachedToken != null && _clock().isBefore(_expiresAt);

  @override
  Future<String> token() async {
    if (_hasFreshToken) return _cachedToken!;
    final pending = _fetchingToken;
    if (pending != null) return pending;
    final fetch = _fetchToken();
    _fetchingToken = fetch;
    try {
      return await fetch;
    } finally {
      if (identical(_fetchingToken, fetch)) _fetchingToken = null;
    }
  }

  @override
  void close() {
    _fallback?.close();
    _fallback = null;
  }

  @override
  void invalidate() {
    _cachedToken = null;
    _expiresAt = DateTime.fromMillisecondsSinceEpoch(0);
  }

  @override
  bool get supportsStepUp => true;

  @override
  Future<bool> stepUpScopes(List<String> additionalScopes) async {
    final fresh = additionalScopes
        .where((s) => s.trim().isNotEmpty && s.length <= 128)
        .where((s) => !_effectiveScopes.contains(s))
        .toList(growable: false);
    if (fresh.isEmpty) return true;
    final merged = [..._effectiveScopes, ...fresh];
    if (merged.length > 32) return false;
    _effectiveScopes = merged;
    invalidate();
    return true;
  }

  Future<String> _fetchToken() async {
    fetchCount += 1;
    final device = await _requestDeviceCode();
    verificationUri = device['verification_uri'] as String?;
    userCode = device['user_code'] as String?;
    final deviceCode = device['device_code'] as String;
    final onAuth = onAuthorizationRequired;
    final uri = verificationUri;
    final code = userCode;
    if (onAuth != null && uri != null && uri.isNotEmpty && code != null) {
      onAuth(uri, code);
    }

    var interval = const Duration(seconds: 5);
    final rawInterval = device['interval'];
    if (rawInterval is int && rawInterval > 0) {
      interval = Duration(seconds: rawInterval);
    }
    final rawExpiresIn = device['expires_in'];
    final authorizeDeadline = _clock().add(
      rawExpiresIn is int && rawExpiresIn > 0
          ? Duration(seconds: rawExpiresIn)
          : config.authorizeTimeout,
    );
    final timeoutDeadline = _clock().add(config.authorizeTimeout);
    final deadline = authorizeDeadline.isBefore(timeoutDeadline)
        ? authorizeDeadline
        : timeoutDeadline;

    while (true) {
      if (!_clock().isBefore(deadline)) {
        throw const McpOAuthFlowException(
          'device authorization timed out before user approval',
        );
      }
      await _delay(interval);
      final result = await _pollToken(deviceCode);
      switch (result) {
        case _PollGranted(:final token):
          return token;
        case _PollSlowDown():
          interval += const Duration(seconds: 5);
        case _PollPending():
          continue;
      }
    }
  }

  Future<Map<String, dynamic>> _requestDeviceCode() async {
    final response = await _client
        .post(
          Uri.parse(config.deviceAuthUrl),
          headers: {'content-type': 'application/x-www-form-urlencoded'},
          body: _form({
            'client_id': config.clientId,
            if (_effectiveScopes.isNotEmpty) 'scope': _effectiveScopes.join(' '),
          }),
        )
        .timeout(const Duration(seconds: 30));
    final decoded = _decodeBody(response);
    if (decoded['device_code'] is! String ||
        decoded['verification_uri'] is! String) {
      throw McpOAuthFlowException(
        'invalid device authorization response',
        code: decoded['error'] as String?,
      );
    }
    return decoded;
  }

  Future<_PollOutcome> _pollToken(String deviceCode) async {
    final response = await _client
        .post(
          Uri.parse(config.tokenUrl),
          headers: {'content-type': 'application/x-www-form-urlencoded'},
          body: _form({
            'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
            'device_code': deviceCode,
            'client_id': config.clientId,
            if (config.clientSecret.isNotEmpty)
              'client_secret': config.clientSecret,
          }),
        )
        .timeout(const Duration(seconds: 30));
    final decoded = _decodeBody(response);
    final accessToken = decoded['access_token'];
    if (accessToken is String && accessToken.isNotEmpty) {
      _cachedToken = accessToken;
      final expiresIn = decoded['expires_in'];
      _expiresAt = _clock().add(
        Duration(
          seconds: expiresIn is int && expiresIn > 0
              ? expiresIn - (expiresIn > 600 ? 60 : expiresIn ~/ 10)
              : 3000,
        ),
      );
      return _PollGranted(accessToken);
    }
    switch (decoded['error']) {
      case 'authorization_pending':
        return _PollPending();
      case 'slow_down':
        return _PollSlowDown();
      default:
        throw McpOAuthFlowException(
          'device authorization failed: '
          '${decoded['error'] ?? 'unknown error'}',
          code: decoded['error'] is String ? decoded['error'] as String : null,
        );
    }
  }

  Map<String, dynamic> _decodeBody(http.Response response) {
    if (response.statusCode >= 400) {
      // RFC 8628: error polling dikirim sebagai HTTP 400 dengan body JSON.
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) return decoded;
      } catch (_) {
        // fallthrough ke error generik di bawah.
      }
      throw McpOAuthFlowException(
        'device endpoint HTTP ${response.statusCode}',
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const McpOAuthFlowException('invalid device endpoint response');
    }
    return decoded;
  }
}

String _form(Map<String, String> fields) => fields.entries
    .map(
      (e) =>
          '${Uri.encodeQueryComponent(e.key)}='
          '${Uri.encodeQueryComponent(e.value)}',
    )
    .join('&');

sealed class _PollOutcome {}

class _PollGranted extends _PollOutcome {
  _PollGranted(this.token);
  final String token;
}

class _PollPending extends _PollOutcome {}

class _PollSlowDown extends _PollOutcome {}
