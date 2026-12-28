import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../ssrf.dart';
import 'oauth.dart';

int _tmpSeq = 0;

/// Exception alur OAuth authorization-code yang gagal dengan sebab jelas.
class McpOAuthFlowException implements Exception {
  const McpOAuthFlowException(this.message, {this.code});

  /// Kode error OAuth (mis. `access_denied`, `invalid_grant`) bila ada.
  final String? code;
  final String message;

  @override
  String toString() =>
      'McpOAuthFlowException(${code ?? 'flow_error'}): $message';
}

/// Konfigurasi alur OAuth 2.0 **authorization code + PKCE** untuk server MCP
/// yang mewajibkan login pengguna lewat browser (GitHub, Notion, Google,
/// Slack, dan penyedia OAuth umum lainnya).
///
/// Kompatibilitas luas dicapai lewat:
/// - Metadata discovery (RFC 9728 -> RFC 8414) ATAU endpoint manual.
/// - Dynamic Client Registration (RFC 7591) bila `client_id` tidak disediakan.
/// - PKCE S256 (RFC 7636) untuk public client; bisa dimatikan.
/// - `auth_method` variatif: `basic`, `post`, `none`, atau `auto`.
/// - Resource Indicator (RFC 8707) dikirim sebagai parameter `resource`.
class McpOAuthAuthorizationCodeConfig {
  McpOAuthAuthorizationCodeConfig({
    required this.serverUrl,
    this.authorizationUrl,
    this.tokenUrl,
    this.registrationUrl,
    this.clientId = '',
    this.clientSecret = '',
    this.scopes = const [],
    this.redirectPort = 0,
    this.authMethod = 'auto',
    this.useDiscovery = true,
    this.usePkce = true,
    this.tokenStorePath,
    this.authorizeTimeout = const Duration(minutes: 5),
  }) {
    _validateUrl(serverUrl, 'serverUrl');
    if (authorizationUrl != null)
      _validateUrl(authorizationUrl!, 'authorizationUrl');
    if (tokenUrl != null) _validateUrl(tokenUrl!, 'tokenUrl');
    if (registrationUrl != null)
      _validateUrl(registrationUrl!, 'registrationUrl');
    if (clientId.startsWith('https://')) {
      // CIMD (draft-ietf-oauth-client-id-metadata-document): client_id adalah
      // URL dokumen metadata klien — wajib HTTPS murni, maksimal 2048.
      if (clientId.length > 2048) {
        throw ArgumentError.value(clientId, 'clientId', 'Expected ≤2048 chars');
      }
      final uri = Uri.tryParse(clientId);
      if (uri == null ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.hasFragment ||
          RegExp(r'[\x00-\x20\x7F]').hasMatch(clientId)) {
        throw ArgumentError.value(
          clientId,
          'clientId',
          'Expected a safe HTTPS URL',
        );
      }
    } else if (clientId.length > 128) {
      throw ArgumentError.value(clientId, 'clientId', 'Expected 0-128 chars');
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
    if (redirectPort < 0 || redirectPort > 65535) {
      throw ArgumentError.value(
        redirectPort,
        'redirectPort',
        'Expected 0-65535 (0 = ephemeral)',
      );
    }
    if (!const {'auto', 'basic', 'post', 'none'}.contains(authMethod)) {
      throw ArgumentError.value(
        authMethod,
        'authMethod',
        'Expected auto|basic|post|none',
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

  /// URL dasar server MCP. Dipakai sebagai titik awal discovery (RFC 9728)
  /// dan sebagai Resource Indicator (RFC 8707).
  final String serverUrl;

  /// Endpoint otorisasi manual (melewati discovery bila lengkap).
  final String? authorizationUrl;

  /// Endpoint token manual (melewati discovery bila lengkap).
  final String? tokenUrl;

  /// Endpoint registrasi dinamis manual (RFC 7591), opsional.
  final String? registrationUrl;

  /// Client ID. Kosong berarti coba registrasi dinamis (DCR).
  final String clientId;

  /// Client secret untuk confidential client. Kosong berarti public client.
  final String clientSecret;

  final List<String> scopes;

  /// Port redirect loopback. 0 = pilih port ephemeral (disarankan).
  final int redirectPort;

  /// Cara mengirim kredensial klien di token endpoint:
  /// `auto` (basic bila ada secret, selain itu none), `basic`, `post`, `none`.
  final String authMethod;

  /// Coba metadata discovery (RFC 9728 + RFC 8414) untuk melengkapi endpoint.
  final bool useDiscovery;

  /// Gunakan PKCE (RFC 7636). Default aktif; wajib untuk public client.
  final bool usePkce;

  /// Path file JSON (mode 0600) untuk menyimpan token antar proses.
  /// Null berarti token hanya hidup di memori.
  final String? tokenStorePath;

  /// Batas waktu menunggu redirect browser selesai.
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

/// Sumber token OAuth **authorization code + PKCE** (login browser).
///
/// Mengimplementasikan [McpOAuthTokenSource] sehingga bisa dipakai langsung
/// oleh [HttpMcpClient] dan [EnhancedHttpMcpClient] (field `oauth`).
///
/// Urutan resolusi token di [token]:
/// 1. Cache memori yang masih segar.
/// 2. Token tersimpan di [McpOAuthAuthorizationCodeConfig.tokenStorePath].
/// 3. Grant `refresh_token` bila refresh token tersedia.
/// 4. Alur interaktif: discovery -> (DCR) -> loopback redirect -> PKCE ->
///    tukar code -> simpan token.
///
/// Token disimpan sebagai JSON mode 0600 (pola sama dengan SecretStore),
/// ditulis atomik (tmp + rename). Untuk host yang punya penyimpanan secret
/// lebih aman, sediakan [persistOverride]/[loadOverride].
/// URL dari metadata server tidak dipercaya: wajib HTTPS, bukan IP privat.
/// Loopback hanya boleh bila server MCP-nya sendiri loopback.
bool isSafeDiscoveredUrl(String url, {required String serverUrl}) {
  bool loopback(String host) =>
      host == 'localhost' ||
      (InternetAddress.tryParse(host)?.isLoopback ?? false);
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment) {
    return false;
  }
  final localServer = loopback(Uri.parse(serverUrl).host);
  if (loopback(uri.host)) {
    return localServer && (uri.scheme == 'http' || uri.scheme == 'https');
  }
  if (uri.scheme != 'https') return false;
  final ip = InternetAddress.tryParse(uri.host);
  return ip == null || !SsrfGuard.isPrivateOrReserved(ip);
}

class McpOAuthAuthorizationCode
    implements McpOAuthTokenSource, McpClosableTokenSource {
  McpOAuthAuthorizationCode(
    this.config, {
    http.Client? client,
    DateTime Function()? clock,
    Random? random,
    void Function(Uri authorizeUrl)? onAuthorizeUrl,
    bool openBrowser = true,
    Future<void> Function(Map<String, dynamic> tokens)? persistOverride,
    Future<Map<String, dynamic>?> Function()? loadOverride,
  }) : _ownedClient = client,
       _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure(),
       _onAuthorizeUrl = onAuthorizeUrl,
       _openBrowser = openBrowser,
       _persistOverride = persistOverride,
       _loadOverride = loadOverride;

  final McpOAuthAuthorizationCodeConfig config;
  final http.Client? _ownedClient;
  final DateTime Function() _clock;
  final Random _random;
  final void Function(Uri authorizeUrl)? _onAuthorizeUrl;
  final bool _openBrowser;
  final Future<void> Function(Map<String, dynamic> tokens)? _persistOverride;
  final Future<Map<String, dynamic>?> Function()? _loadOverride;

  String? _cachedToken;
  String? _refreshToken;
  String? _tokenEndpoint;

  /// Issuer authorization server dari metadata discovery (RFC 8414) —
  /// ekspektasi validasi `iss` RFC 9207 pada authorization response.
  String? _expectedIssuer;

  /// Origin URL aman; null bila URL tidak valid (pembanding mix-up).
  static String? _safeOrigin(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
    try {
      return uri.origin;
    } on StateError {
      return null;
    }
  }

  DateTime _expiresAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _loaded = false;

  /// Scope efektif: konfigurasi + hasil step-up (RFC 9728 §7.5). Null =
  /// belum ada kenaikan scope.
  List<String>? _stepUpScopes;

  List<String> get _effectiveScopes => _stepUpScopes ?? config.scopes;

  /// Hasil CIMD (draft-ietf-oauth-client-id-metadata-document) bila
  /// `client_id` adalah URL HTTPS — diambil sekali dan divalidasi fail-closed.
  Map<String, dynamic>? clientMetadata;

  /// Hasil DCR (RFC 7591) bila registrasi dinamis dilakukan.
  Map<String, dynamic>? registration;

  /// Diagnostik: jumlah panggilan token endpoint.
  int fetchCount = 0;

  /// URL otorisasi terakhir yang dibangkitkan (untuk diagnostik/test).
  Uri? lastAuthorizeUrl;

  http.Client? _guarded;
  http.Client _newGuarded() => GuardedClient(
    followRedirects: false,
    trustedHosts: {
      for (final url in [
        config.serverUrl,
        config.authorizationUrl,
        config.tokenUrl,
        config.registrationUrl,
        config.clientId,
      ])
        if (url != null) Uri.tryParse(url)?.host ?? '',
    },
  );

  http.Client get _client => _ownedClient ?? (_guarded ??= _newGuarded());

  bool get _hasFreshToken =>
      _cachedToken != null && _clock().isBefore(_expiresAt);

  String get _effectiveClientId => config.clientId.isNotEmpty
      ? config.clientId
      : (registration?['client_id'] as String? ?? '');

  String get _effectiveClientSecret => config.clientSecret.isNotEmpty
      ? config.clientSecret
      : (registration?['client_secret'] as String? ?? '');

  // ---------------------------------------------------------------------------
  // PKCE (RFC 7636)
  // ---------------------------------------------------------------------------

  /// Menghitung challenge S256 dari verifier (base64url tanpa padding).
  static String pkceChallenge(String verifier) {
    final digest = sha256.convert(utf8.encode(verifier)).bytes;
    return base64Url.encode(digest).replaceAll('=', '');
  }

  /// Menghasilkan verifier acak 32 byte (43 karakter base64url, memenuhi
  /// syarat panjang RFC 7636 43-128 karakter).
  static String generateVerifier(Random random) {
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  String _randomState() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  // ---------------------------------------------------------------------------
  // McpOAuthTokenSource
  // ---------------------------------------------------------------------------

  @override
  Future<String> token() async {
    if (_hasFreshToken) return _cachedToken!;
    await _ensureLoaded();
    if (_hasFreshToken) return _cachedToken!;
    if (_refreshToken != null && _refreshToken!.isNotEmpty) {
      try {
        return await _refreshTokens();
      } on McpOAuthFlowException {
        // Refresh token ditolak (kedaluwarsa/dicabut) -> jatuh ke alur
        // interaktif berikutnya.
        _refreshToken = null;
      }
    }
    return _interactiveAuthorization();
  }

  @override
  void close() {
    _guarded?.close();
    _guarded = null;
  }

  @override
  void invalidate() {
    // Hanya buang access token; refresh token dipertahankan agar sesi
    // pengguna tidak hilang setelah satu 401.
    _cachedToken = null;
    _expiresAt = DateTime.fromMillisecondsSinceEpoch(0);
  }

  @override
  bool get supportsStepUp => true;

  @override
  Future<bool> stepUpScopes(List<String> additionalScopes) async {
    final fresh = additionalScopes
        .where((s) => !_effectiveScopes.contains(s))
        .toList(growable: false);
    if (fresh.isEmpty) return true;
    final merged = [..._effectiveScopes, ...fresh];
    if (merged.length > 32 ||
        merged.any((s) => s.trim().isEmpty || s.length > 128)) {
      return false;
    }
    _stepUpScopes = merged;
    invalidate();
    return true;
  }

  /// Menyuntikkan redirect otorisasi dari luar (dipakai test atau host yang
  /// punya browser/WebView sendiri). Harus dipanggil saat alur interaktif
  /// sedang menunggu; state tetap divalidasi fail-closed.
  Future<void> completeCallback(Uri redirectUri) async {
    final pending = _pendingRedirect;
    if (pending == null) {
      throw StateError('Tidak ada alur otorisasi yang menunggu redirect');
    }
    pending.complete(redirectUri);
  }

  Completer<Uri>? _pendingRedirect;

  // ---------------------------------------------------------------------------
  // Persistensi token (JSON 0600, atomik)
  // ---------------------------------------------------------------------------

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final Map<String, dynamic>? raw;
      if (_loadOverride != null) {
        raw = await _loadOverride();
      } else {
        final path = config.tokenStorePath;
        if (path == null) return;
        final file = File(path);
        if (!await file.exists()) return;
        final decoded = jsonDecode(await file.readAsString());
        raw = decoded is Map<String, dynamic> ? decoded : null;
      }
      if (raw == null) return;
      if (raw['server_url'] is String &&
          raw['server_url'] != config.serverUrl) {
        // Token milik server lain; abaikan (fail-closed).
        return;
      }
      final access = raw['access_token'];
      if (access is String && access.isNotEmpty) {
        _cachedToken = access;
        final expiresAt = raw['expires_at'];
        _expiresAt = expiresAt is int
            ? DateTime.fromMillisecondsSinceEpoch(expiresAt)
            : DateTime.fromMillisecondsSinceEpoch(0);
      }
      final refresh = raw['refresh_token'];
      if (refresh is String && refresh.isNotEmpty) _refreshToken = refresh;
      final storedEndpoint = raw['token_endpoint'];
      if (storedEndpoint is String && storedEndpoint.isNotEmpty) {
        _tokenEndpoint = storedEndpoint;
      }
      final reg = raw['registration'];
      if (reg is Map<String, dynamic>) registration = reg;
    } catch (_) {
      // best-effort: token store korup tidak boleh mematikan koneksi MCP;
      // alur interaktif akan dijalankan ulang.
    }
  }

  Future<void> _persist() async {
    final tokens = <String, dynamic>{
      'server_url': config.serverUrl,
      'access_token': _cachedToken,
      'refresh_token': _refreshToken,
      'expires_at': _expiresAt.millisecondsSinceEpoch,
      'client_id': _effectiveClientId,
      if (_tokenEndpoint != null) 'token_endpoint': _tokenEndpoint,
      if (registration != null) 'registration': registration,
    };
    if (_persistOverride != null) {
      await _persistOverride(tokens);
      return;
    }
    final path = config.tokenStorePath;
    if (path == null) return;
    final file = File(path);
    await file.parent.create(recursive: true);
    final tmp = File(
      '${file.path}.${DateTime.now().microsecondsSinceEpoch}.${_tmpSeq++}.tmp',
    );
    await tmp.create(exclusive: true);
    if (!Platform.isWindows) {
      final chmod = await Process.run('chmod', ['600', tmp.path]);
      if (chmod.exitCode != 0) {
        await tmp.delete();
        throw const McpOAuthFlowException(
          'Gagal membatasi izin file token; token tidak disimpan',
        );
      }
    }
    await tmp.writeAsString(jsonEncode(tokens), flush: true);
    await tmp.rename(file.path);
  }

  // ---------------------------------------------------------------------------
  // Discovery (RFC 9728 -> RFC 8414)
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>?> _fetchWellKnown(Uri url) async {
    try {
      final res = await _client
          .get(url, headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(
        utf8.decode(res.bodyBytes, allowMalformed: true),
      );
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null; // discovery bersifat best-effort; endpoint manual tetap jalan
    }
  }

  /// Kandidat well-known sesuai RFC 8414/9728: sisipkan path antara host dan
  /// path asli, lalu fallback root.
  List<Uri> _wellKnownCandidates(Uri base, String suffix) {
    final candidates = <Uri>[];
    final path = base.path;
    if (path.isNotEmpty && path != '/') {
      final trimmed = path.endsWith('/')
          ? path.substring(0, path.length - 1)
          : path;
      candidates.add(base.replace(path: '/.well-known/$suffix$trimmed'));
    }
    candidates.add(base.replace(path: '/.well-known/$suffix'));
    return candidates;
  }

  Future<
    ({
      String authorization,
      String token,
      String? registration,
      List<String> challengeMethods,
      String? issuer,
    })?
  >
  _discover() async {
    final server = Uri.parse(config.serverUrl);
    Map<String, dynamic>? authServerMeta;
    // 1. RFC 9728: metadata protected resource -> authorization_servers.
    for (final candidate in _wellKnownCandidates(
      server,
      'oauth-protected-resource',
    )) {
      final meta = await _fetchWellKnown(candidate);
      final servers = meta?['authorization_servers'];
      if (servers is List && servers.isNotEmpty && servers.first is String) {
        if (!isSafeDiscoveredUrl(servers.first as String,
            serverUrl: config.serverUrl)) {
          throw const McpOAuthFlowException(
            'authorization_servers dari metadata tidak aman',
          );
        }
        final authServer = Uri.parse(servers.first as String);
        for (final c in _wellKnownCandidates(
          authServer,
          'oauth-authorization-server',
        )) {
          authServerMeta = await _fetchWellKnown(c);
          if (authServerMeta != null) break;
        }
        break;
      }
    }
    // 2. Fallback langsung: server MCP juga bisa jadi authorization server.
    if (authServerMeta == null) {
      for (final c in _wellKnownCandidates(
        server,
        'oauth-authorization-server',
      )) {
        authServerMeta = await _fetchWellKnown(c);
        if (authServerMeta != null) break;
      }
    }
    if (authServerMeta == null) return null;
    final authorization = authServerMeta['authorization_endpoint'];
    final token = authServerMeta['token_endpoint'];
    if (authorization is! String || token is! String) return null;
    final registrationEndpoint = authServerMeta['registration_endpoint'];
    for (final url in [authorization, token, registrationEndpoint]) {
      if (url is String &&
          !isSafeDiscoveredUrl(url, serverUrl: config.serverUrl)) {
        throw const McpOAuthFlowException(
          'Endpoint OAuth dari metadata tidak aman',
        );
      }
    }
    final challenges = authServerMeta['code_challenge_methods_supported'];
    final issuer = authServerMeta['issuer'];
    return (
      authorization: authorization,
      token: token,
      registration: registrationEndpoint is String
          ? registrationEndpoint
          : null,
      challengeMethods: challenges is List
          ? challenges.whereType<String>().toList()
          : const <String>[],
      issuer: issuer is String ? issuer : null,
    );
  }

  // ---------------------------------------------------------------------------
  // Client ID Metadata Document (CIMD)
  // ---------------------------------------------------------------------------

  /// Bila `client_id` adalah URL HTTPS, dokumen metadata klien diambil
  /// sekali dan divalidasi fail-closed: `client_id` di dokumen harus cocok
  /// dengan URL, `redirect_uris` (bila ada) harus memuat loopback, dan
  /// ukuran dokumen dibatasi. Gagal -> alur berhenti dengan pesan jelas.
  Future<void> _ensureClientMetadata() async {
    final id = config.clientId;
    if (!id.startsWith('https://') || clientMetadata != null) return;
    fetchCount += 1;
    final http.Response res;
    try {
      res = await _client
          .get(Uri.parse(id), headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 10));
    } catch (error) {
      throw McpOAuthFlowException(
        'Client ID Metadata Document tidak dapat diambil: $error',
        code: 'cimd_failed',
      );
    }
    if (res.statusCode != 200) {
      throw McpOAuthFlowException(
        'Client ID Metadata Document HTTP ${res.statusCode}',
        code: 'cimd_failed',
      );
    }
    final body = utf8.decode(res.bodyBytes, allowMalformed: true);
    if (body.length > 131072) {
      throw const McpOAuthFlowException(
        'Client ID Metadata Document melebihi 128 KiB',
        code: 'cimd_failed',
      );
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const McpOAuthFlowException(
        'Client ID Metadata Document bukan objek JSON',
        code: 'cimd_failed',
      );
    }
    if (decoded['client_id'] != id) {
      throw const McpOAuthFlowException(
        'client_id di Metadata Document tidak cocok dengan URL client_id',
        code: 'cimd_failed',
      );
    }
    final redirectUris = decoded['redirect_uris'];
    if (redirectUris != null) {
      if (redirectUris is! List || redirectUris.any((u) => u is! String)) {
        throw const McpOAuthFlowException(
          'redirect_uris di Metadata Document tidak valid',
          code: 'cimd_failed',
        );
      }
      final hasLoopback = redirectUris.whereType<String>().any((u) {
        final parsed = Uri.tryParse(u);
        return parsed != null &&
            parsed.scheme == 'http' &&
            const {'127.0.0.1', 'localhost'}.contains(parsed.host);
      });
      if (!hasLoopback) {
        throw const McpOAuthFlowException(
          'redirect_uris di Metadata Document tidak memuat loopback — '
          'redirect loopback Tiko akan ditolak authorization server',
          code: 'cimd_failed',
        );
      }
    }
    clientMetadata = decoded;
  }

  /// Metode autentikasi klien efektif: `auto` memperhitungkan
  /// `token_endpoint_auth_method` dari Metadata Document (CIMD).
  String get _resolvedAuthMethod {
    if (config.authMethod != 'auto') return config.authMethod;
    final docMethod = clientMetadata?['token_endpoint_auth_method'];
    if (docMethod == 'client_secret_post') return 'post';
    if (docMethod == 'client_secret_basic') {
      return config.clientSecret.isNotEmpty ? 'basic' : 'none';
    }
    if (docMethod == 'none') return 'none';
    return config.clientSecret.isNotEmpty ? 'basic' : 'none';
  }

  // ---------------------------------------------------------------------------
  // Dynamic Client Registration (RFC 7591)
  // ---------------------------------------------------------------------------

  Future<void> _registerClient(
    String registrationEndpoint,
    String redirectUri,
  ) async {
    fetchCount += 1;
    final res = await _client
        .post(
          Uri.parse(registrationEndpoint),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'client_name': 'Tiko-Agent MCP',
            'redirect_uris': [redirectUri],
            'grant_types': ['authorization_code', 'refresh_token'],
            'response_types': ['code'],
            'token_endpoint_auth_method': 'none',
            if (_effectiveScopes.isNotEmpty)
              'scope': _effectiveScopes.join(' '),
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200 && res.statusCode != 201) {
      throw McpOAuthFlowException(
        'Dynamic client registration gagal (HTTP ${res.statusCode})',
        code: 'dcr_failed',
      );
    }
    final decoded = jsonDecode(
      utf8.decode(res.bodyBytes, allowMalformed: true),
    );
    if (decoded is! Map<String, dynamic> ||
        decoded['client_id'] is! String ||
        (decoded['client_id'] as String).isEmpty) {
      throw const McpOAuthFlowException(
        'Respons DCR tidak memuat client_id',
        code: 'dcr_failed',
      );
    }
    registration = decoded;
  }

  // ---------------------------------------------------------------------------
  // Alur interaktif
  // ---------------------------------------------------------------------------

  Future<String> _interactiveAuthorization() async {
    // 1. Resolusi endpoint: manual menang, discovery melengkapi sisanya.
    var authorizationEndpoint = config.authorizationUrl;
    var tokenEndpoint = config.tokenUrl ?? _tokenEndpoint;
    var registrationEndpoint = config.registrationUrl;
    var challengeMethods = const <String>[];
    final needDiscovery =
        config.useDiscovery &&
        (authorizationEndpoint == null || tokenEndpoint == null);
    if (needDiscovery) {
      final meta = await _discover();
      if (meta != null) {
        authorizationEndpoint ??= meta.authorization;
        tokenEndpoint ??= meta.token;
        registrationEndpoint ??= meta.registration;
        challengeMethods = meta.challengeMethods;
        _expectedIssuer = meta.issuer;
      }
    }
    if (authorizationEndpoint == null || tokenEndpoint == null) {
      throw const McpOAuthFlowException(
        'Endpoint otorisasi/token tidak ditemukan: isi authorization_url + '
        'token_url atau aktifkan discovery yang valid',
        code: 'no_endpoints',
      );
    }
    _tokenEndpoint = tokenEndpoint;
    await _ensureClientMetadata();

    // 2. Redirect loopback. Mode injected (host/test menyuntik redirect lewat
    // [completeCallback]) dipakai bila callback otorisasi disediakan atau
    // browser nonaktif; tanpa itu, server loopback dipakai.
    final useInjectedCallback = _onAuthorizeUrl != null || !_openBrowser;
    HttpServer? redirectServer;
    Completer<Uri>? redirectCompleter;
    String redirectUri;
    if (useInjectedCallback) {
      redirectUri = 'http://127.0.0.1:${config.redirectPort}/callback';
      redirectCompleter = Completer<Uri>();
    } else {
      redirectServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        config.redirectPort,
      );
      redirectUri = 'http://127.0.0.1:${redirectServer.port}/callback';
      redirectCompleter = Completer<Uri>();
      final completer = redirectCompleter;
      redirectServer.listen((req) async {
        try {
          req.response.statusCode = 200;
          req.response.headers.contentType = ContentType.html;
          req.response.write(
            '<html><body><h2>Otorisasi Tiko selesai.</h2>'
            '<p>Silakan kembali ke aplikasi.</p></body></html>',
          );
          // Respons di-flush dulu agar browser menerima halaman selesai
          // sebelum alur dilanjutkan dan server ditutup.
          await req.response.close();
          if (!completer.isCompleted) completer.complete(req.uri);
        } catch (_) {
          // best-effort: browser sudah menutup koneksi
        }
      });
    }
    _pendingRedirect = redirectCompleter;

    try {
      // 3. Client ID: konfigurasi -> DCR.
      if (_effectiveClientId.isEmpty) {
        if (registrationEndpoint == null) {
          throw const McpOAuthFlowException(
            'client_id tidak tersedia dan registration_endpoint tidak ditemukan '
            '(isi client_id atau aktifkan discovery dengan DCR)',
            code: 'no_client_id',
          );
        }
        await _registerClient(registrationEndpoint, redirectUri);
      }
      final clientId = _effectiveClientId;
      final clientSecret = _effectiveClientSecret;

      // 4. PKCE.
      final useS256 =
          config.usePkce &&
          (challengeMethods.isEmpty || challengeMethods.contains('S256'));
      final usePlain = config.usePkce && !useS256;
      final verifier = config.usePkce ? generateVerifier(_random) : null;

      // 5. Bangun URL otorisasi.
      final state = _randomState();
      final authorize = Uri.parse(authorizationEndpoint).replace(
        queryParameters: {
          'response_type': 'code',
          'client_id': clientId,
          'redirect_uri': redirectUri,
          'state': state,
          if (_effectiveScopes.isNotEmpty) 'scope': _effectiveScopes.join(' '),
          'resource': config.serverUrl,
          if (useS256 && verifier != null)
            'code_challenge': pkceChallenge(verifier),
          if (useS256) 'code_challenge_method': 'S256',
          if (usePlain && verifier != null) 'code_challenge': verifier,
          if (usePlain) 'code_challenge_method': 'plain',
        },
      );
      lastAuthorizeUrl = authorize;

      // 6. Buka browser / beri tahu host.
      if (_onAuthorizeUrl != null) {
        _onAuthorizeUrl(authorize);
      } else if (_openBrowser) {
        await _openBrowserBestEffort(authorize);
      }

      // 7. Tunggu redirect (loopback atau completeCallback) dengan batas waktu.
      final redirect = await redirectCompleter.future.timeout(
        config.authorizeTimeout,
      );

      // 8. Validasi fail-closed.
      final error = redirect.queryParameters['error'];
      if (error != null) {
        throw McpOAuthFlowException(
          'Server otorisasi menolak: $error'
          '${redirect.queryParameters['error_description'] != null ? ' (${redirect.queryParameters['error_description']})' : ''}',
          code: error,
        );
      }
      if (redirect.queryParameters['state'] != state) {
        throw const McpOAuthFlowException(
          'State otorisasi tidak cocok (kemungkinan CSRF); alur dibatalkan',
          code: 'state_mismatch',
        );
      }
      // RFC 9207: `iss` pada authorization response divalidasi terhadap
      // issuer yang diharapkan (mix-up defense). Tanpa issuer dari
      // metadata, origin endpoint otorisasi dipakai sebagai ekspektasi.
      final iss = redirect.queryParameters['iss'];
      if (iss != null && iss.isNotEmpty) {
        final expected = _expectedIssuer ?? authorizationEndpoint;
        final expectedOrigin = _safeOrigin(expected);
        final issOrigin = _safeOrigin(iss);
        if (expectedOrigin == null ||
            issOrigin == null ||
            issOrigin != expectedOrigin) {
          throw McpOAuthFlowException(
            'iss RFC 9207 tidak cocok dengan issuer yang diharapkan '
            '($iss vs $expected) — alur dibatalkan',
            code: 'iss_mismatch',
          );
        }
      }
      final code = redirect.queryParameters['code'];
      if (code == null || code.isEmpty) {
        throw const McpOAuthFlowException(
          'Redirect tidak memuat authorization code',
          code: 'no_code',
        );
      }

      // 9. Tukar code menjadi token.
      final tokens = await _exchangeCode(
        tokenEndpoint: tokenEndpoint,
        code: code,
        redirectUri: redirectUri,
        verifier: verifier,
        clientId: clientId,
        clientSecret: clientSecret,
      );
      return tokens;
    } finally {
      _pendingRedirect = null;
      try {
        await redirectServer?.close(force: true);
      } catch (_) {
        // best-effort
      }
    }
  }

  Future<void> _openBrowserBestEffort(Uri url) async {
    const candidates = ['xdg-open', 'open'];
    for (final cmd in candidates) {
      try {
        final res = await Process.run(cmd, [url.toString()]);
        if (res.exitCode == 0) return;
      } catch (_) {
        // best-effort: coba kandidat berikutnya
      }
    }
    // Tidak ada browser tersedia -> pengguna tetap bisa membuka URL manual;
    // alur akan timeout bila redirect tak pernah datang.
  }

  Map<String, String> _clientAuth({
    required String clientId,
    required String clientSecret,
  }) {
    final method = _resolvedAuthMethod;
    switch (method) {
      case 'basic':
        final basic = base64Encode(utf8.encode('$clientId:$clientSecret'));
        return {'authorization': 'Basic $basic'};
      case 'post':
      case 'none':
      default:
        return const {};
    }
  }

  Map<String, String> _clientAuthBody({
    required String clientId,
    required String clientSecret,
  }) {
    final method = _resolvedAuthMethod;
    switch (method) {
      case 'post':
        return {'client_id': clientId, 'client_secret': clientSecret};
      case 'none':
        return {'client_id': clientId};
      case 'basic':
      default:
        return const {};
    }
  }

  Future<String> _exchangeCode({
    required String tokenEndpoint,
    required String code,
    required String redirectUri,
    required String? verifier,
    required String clientId,
    required String clientSecret,
  }) async {
    fetchCount += 1;
    final form = <String, String>{
      'grant_type': 'authorization_code',
      'code': code,
      'redirect_uri': redirectUri,
      'resource': config.serverUrl,
      ..._clientAuthBody(clientId: clientId, clientSecret: clientSecret),
      if (verifier != null) 'code_verifier': verifier,
    };
    final res = await _client
        .post(
          Uri.parse(tokenEndpoint),
          headers: {
            'Content-Type': 'application/x-www-form-urlencoded',
            ..._clientAuth(clientId: clientId, clientSecret: clientSecret),
          },
          body: form,
        )
        .timeout(const Duration(seconds: 15));
    return _parseTokenResponse(res, 'authorization_code');
  }

  Future<String> _refreshTokens() async {
    final endpoint = config.tokenUrl ?? _tokenEndpoint;
    if (endpoint == null) {
      throw const McpOAuthFlowException(
        'token endpoint tidak diketahui; jalankan otorisasi ulang',
        code: 'no_token_endpoint',
      );
    }
    final clientId = _effectiveClientId;
    final clientSecret = _effectiveClientSecret;
    fetchCount += 1;
    final form = <String, String>{
      'grant_type': 'refresh_token',
      'refresh_token': _refreshToken!,
      if (_effectiveScopes.isNotEmpty) 'scope': _effectiveScopes.join(' '),
      ..._clientAuthBody(clientId: clientId, clientSecret: clientSecret),
    };
    final res = await _client
        .post(
          Uri.parse(endpoint),
          headers: {
            'Content-Type': 'application/x-www-form-urlencoded',
            ..._clientAuth(clientId: clientId, clientSecret: clientSecret),
          },
          body: form,
        )
        .timeout(const Duration(seconds: 15));
    return _parseTokenResponse(res, 'refresh_token');
  }

  Future<String> _parseTokenResponse(http.Response res, String grant) async {
    if (res.statusCode != 200) {
      String? oauthError;
      try {
        final decoded = jsonDecode(
          utf8.decode(res.bodyBytes, allowMalformed: true),
        );
        if (decoded is Map<String, dynamic> && decoded['error'] is String) {
          oauthError = decoded['error'] as String;
        }
      } catch (_) {
        // best-effort: respons bukan JSON
      }
      throw McpOAuthFlowException(
        'Token endpoint HTTP ${res.statusCode} (grant $grant)',
        code: oauthError ?? 'http_${res.statusCode}',
      );
    }
    final decoded = jsonDecode(
      utf8.decode(res.bodyBytes, allowMalformed: true),
    );
    if (decoded is! Map<String, dynamic> ||
        decoded['access_token'] is! String ||
        (decoded['access_token'] as String).isEmpty) {
      throw McpOAuthFlowException(
        'Respons token tidak memuat access_token (grant $grant)',
        code: 'no_access_token',
      );
    }
    _cachedToken = decoded['access_token'] as String;
    final refresh = decoded['refresh_token'];
    if (refresh is String && refresh.isNotEmpty) _refreshToken = refresh;
    final expiresIn = decoded['expires_in'];
    final seconds = expiresIn is int && expiresIn > 0
              ? expiresIn - (expiresIn > 600 ? 60 : expiresIn ~/ 10)
              : 240;
    _expiresAt = _clock().add(Duration(seconds: seconds));
    await _persist();
    return _cachedToken!;
  }
}
