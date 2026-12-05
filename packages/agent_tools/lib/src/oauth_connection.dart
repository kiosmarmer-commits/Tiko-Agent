import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:agent_core/agent_core.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// Konfigurasi satu koneksi OAuth generik (R7, docs/31) — diambil dari
/// YAML `oauth.connections.<name>`; `client_id` wajib referensi `env:VAR`
/// agar nilai tidak pernah berada di file config.
class OAuthConnectionConfig {
  const OAuthConnectionConfig({
    required this.name,
    required this.authorizeUrl,
    required this.tokenUrl,
    required this.clientIdRef,
    this.clientSecretRef,
    this.scopes = const [],
    this.redirectPort = 0,
    this.usePkce = true,
  });

  final String name;
  final String authorizeUrl;
  final String tokenUrl;

  /// Referensi `env:VAR` berisi client_id.
  final String clientIdRef;

  /// Referensi `env:VAR` berisi client_secret (opsional; public client
  /// PKCE tidak butuh).
  final String? clientSecretRef;
  final List<String> scopes;

  /// Port loopback redirect (0 = ephemeral; penyedia umumnya mewajibkan
  /// port tetap yang terdaftar).
  final int redirectPort;
  final bool usePkce;

  /// Validasi ketat; melempar [ArgumentError] bila tidak memenuhi syarat
  /// keamanan (HTTPS, ref env, URL dikenal).
  factory OAuthConnectionConfig.fromMap(String name, Map<String, dynamic> map) {
    final authorizeUrl = '${map['authorize_url'] ?? ''}'.trim();
    final tokenUrl = '${map['token_url'] ?? ''}'.trim();
    final clientIdRef = '${map['client_id'] ?? ''}'.trim();
    if (!authorizeUrl.startsWith('https://')) {
      throw ArgumentError('oauth.connections.$name.authorize_url wajib HTTPS');
    }
    if (!tokenUrl.startsWith('https://')) {
      throw ArgumentError('oauth.connections.$name.token_url wajib HTTPS');
    }
    if (!clientIdRef.startsWith('env:') || clientIdRef.length < 5) {
      throw ArgumentError(
          'oauth.connections.$name.client_id wajib referensi env:VAR');
    }
    final secretRef = '${map['client_secret'] ?? ''}'.trim();
    if (secretRef.isNotEmpty &&
        !(secretRef.startsWith('env:') && secretRef.length > 4)) {
      throw ArgumentError(
          'oauth.connections.$name.client_secret wajib referensi env:VAR');
    }
    final portRaw = map['redirect_port'];
    final scopesRaw = map['scopes'];
    return OAuthConnectionConfig(
      name: name,
      authorizeUrl: authorizeUrl,
      tokenUrl: tokenUrl,
      clientIdRef: clientIdRef,
      clientSecretRef: secretRef.isEmpty ? null : secretRef,
      scopes: scopesRaw is List
          ? scopesRaw.map((s) => s.toString()).toList()
          : const [],
      redirectPort: portRaw is int && portRaw >= 0 && portRaw <= 65535
          ? portRaw
          : 0,
      usePkce: map['pkce'] is! bool || (map['pkce'] as bool),
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'authorize_url': authorizeUrl,
        'token_url': tokenUrl,
        'scopes': scopes,
        'redirect_port': redirectPort,
        'pkce': usePkce,
      };
}

/// Sink token hasil login — runtime memetakan ke CredentialManager
/// (provider `oauth:<name>`), sehingga token ikut tersegel bila
/// TIKO_SECRET_PASSPHRASE disetel.
typedef OAuthTokenSink = Future<void> Function(
  String connection,
  String accessToken,
  String? refreshToken,
  DateTime? expiresAt,
);

/// Status token satu koneksi (tanpa nilai token).
typedef OAuthTokenStatus = Map<String, dynamic> Function(String connection);

/// Transport token exchange; injectable untuk test deterministik.
typedef OAuthHttpTransport = Future<http.Response> Function(
  String method,
  Uri url,
  Map<String, String> headers,
  String body,
);

/// oauth_connect (R7, docs/31): alur OAuth 2.0 authorization-code + PKCE
/// generik untuk layanan web apa pun yang dikonfigurasi di YAML
/// `oauth.connections`. Loopback redirect di 127.0.0.1, token diserahkan ke
/// [onToken] (CredentialManager) — tidak pernah dikembalikan ke model.
/// Tanpa konfigurasi/sink -> fail-closed.
class OauthConnectTool implements Tool {
  OauthConnectTool({
    required this.connections,
    this.env,
    this.onToken,
    this.onAuthorizeUrl,
    OAuthHttpTransport? transport,
  }) : _transport = transport;

  final Map<String, OAuthConnectionConfig> connections;

  /// Sumber env untuk ref client_id/secret; default env proses.
  final Map<String, String>? env;

  final OAuthTokenSink? onToken;

  /// Notifikasi URL login (GUI membuka browser; test mengambil state).
  final void Function(String url)? onAuthorizeUrl;
  final OAuthHttpTransport? _transport;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'oauth_connect',
        description:
            'Jalankan login OAuth 2.0 (authorization code + PKCE) untuk '
            'koneksi yang dikonfigurasi di oauth.connections. Token '
            'disimpan ke credential store, tidak pernah tampil di chat.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'connection': {
              'type': 'string',
              'description': 'Nama koneksi di oauth.connections.',
            },
          },
          'required': ['connection'],
        },
        risk: 'high',
        timeoutSec: 300,
        maxOutputChars: 2000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final name = (args['connection'] as String? ?? '').trim();
    if (name.isEmpty) return _err('connection wajib');
    final config = connections[name];
    if (config == null) {
      return _err('koneksi tidak dikonfigurasi: $name (fail-closed). '
          'Terdaftar: ${connections.keys.join(', ')}');
    }
    final sink = onToken;
    if (sink == null) {
      return _err('token store tidak dikonfigurasi (fail-closed)');
    }
    final source = env ?? Platform.environment;
    final clientId = source[config.clientIdRef.substring(4)] ?? '';
    if (clientId.isEmpty) {
      return _err('env ${config.clientIdRef} tidak tersedia (fail-closed)');
    }
    final clientSecret = config.clientSecretRef == null
        ? ''
        : (source[config.clientSecretRef!.substring(4)] ?? '');

    final state = _randomUrlSafe(32);
    final verifier = _randomUrlSafe(64);
    final challenge = config.usePkce
        ? base64Url
            .encode(sha256.convert(ascii.encode(verifier)).bytes)
            .replaceAll('=', '')
        : null;

    HttpServer? server;
    try {
      server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        config.redirectPort,
      );
      final redirectUri = 'http://127.0.0.1:${server.port}/callback';
      final authorizeUrl = Uri.parse(config.authorizeUrl).replace(
        queryParameters: {
          'response_type': 'code',
          'client_id': clientId,
          'redirect_uri': redirectUri,
          'state': state,
          if (config.scopes.isNotEmpty) 'scope': config.scopes.join(' '),
          if (challenge != null)
            'code_challenge': challenge,
          if (challenge != null) 'code_challenge_method': 'S256',
        },
      );

      final url = authorizeUrl.toString();
      onAuthorizeUrl?.call(url);
      final codeFuture = _waitForCallback(server, state);
      // URL login dikembalikan ke pengguna (bukan ke model) melalui pesan
      // sukses; model hanya melihat instruksi membuka URL tersebut.
      final code = await codeFuture.timeout(const Duration(minutes: 5));

      final tokenResp = await (_transport ?? _defaultTransport)(
        'POST',
        Uri.parse(config.tokenUrl),
        {
          'Content-Type': 'application/x-www-form-urlencoded',
          'Accept': 'application/json',
        },
        _form({
          'grant_type': 'authorization_code',
          'code': code,
          'redirect_uri': redirectUri,
          'client_id': clientId,
          if (clientSecret.isNotEmpty) 'client_secret': clientSecret,
          if (config.usePkce) 'code_verifier': verifier,
        }),
      );
      if (tokenResp.statusCode < 200 || tokenResp.statusCode >= 300) {
        return _err('token exchange gagal (${tokenResp.statusCode})');
      }
      final data = jsonDecode(tokenResp.body) as Map<String, dynamic>;
      final accessToken = '${data['access_token'] ?? ''}';
      if (accessToken.isEmpty) return _err('respons token tanpa access_token');
      final expiresIn = data['expires_in'];
      final expiresAt = expiresIn is num
          ? DateTime.now().toUtc().add(Duration(seconds: expiresIn.toInt()))
          : null;
      await sink(name, accessToken,
          data['refresh_token'] as String?, expiresAt);
      return ToolResult(
        callId: '',
        content: 'ok: koneksi "$name" terautentikasi; token disimpan ke '
            'credential store (provider oauth:$name)',
      );
    } on TimeoutException {
      return _err('timeout menunggu callback login (5 menit)');
    } catch (e) {
      return _err('oauth_connect error: $e');
    } finally {
      await server?.close(force: true);
    }
  }

  Future<String> _waitForCallback(HttpServer server, String state) {
    final completer = Completer<String>();
    late final StreamSubscription<HttpRequest> sub;
    sub = server.listen((req) async {
      final q = req.uri.queryParameters;
      req.response.statusCode = 200;
      req.response.headers.contentType = ContentType.html;
      req.response.writeln(
          '<html><body><h3>Tiko Agent</h3><p>Login diterima — silakan '
          'kembali ke aplikasi.</p></body></html>');
      await req.response.close();
      if (completer.isCompleted) return;
      if (q['state'] != state) {
        completer.completeError(StateError('state tidak cocok (CSRF?)'));
      } else if (q['error'] != null) {
        completer.completeError(StateError('penyedia menolak: ${q['error']}'));
      } else if (q['code'] == null || q['code']!.isEmpty) {
        completer.completeError(StateError('callback tanpa code'));
      } else {
        completer.complete(q['code']!);
      }
      await sub.cancel();
    });
    return completer.future;
  }

  Future<http.Response> _defaultTransport(
    String method,
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    final request = http.Request(method, url)
      ..headers.addAll(headers)
      ..body = body;
    return http.Response.fromStream(await request.send());
  }

  String _form(Map<String, String> fields) => fields.entries
      .map((e) =>
          '${Uri.encodeQueryComponent(e.key)}='
          '${Uri.encodeQueryComponent(e.value)}')
      .join('&');

  String _randomUrlSafe(int bytes) {
    final random = Random.secure();
    final data = List<int>.generate(bytes, (_) => random.nextInt(256));
    return base64Url.encode(data).replaceAll('=', '');
  }

  ToolResult _err(String message) => ToolResult(
        callId: '',
        content: 'error: $message',
        isError: true,
      );
}

/// oauth_status (R7, docs/31): daftar koneksi OAuth terkonfigurasi + status
/// token tersimpan (ada/kadaluarsa) — tanpa nilai token.
class OauthStatusTool implements Tool {
  const OauthStatusTool({
    required this.connections,
    this.tokenStatus,
  });

  final Map<String, OAuthConnectionConfig> connections;
  final OAuthTokenStatus? tokenStatus;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'oauth_status',
        description:
            'Status koneksi OAuth (terkonfigurasi, token tersimpan, '
            'kadaluarsa) — tanpa nilai token.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'connection': {
              'type': 'string',
              'description': 'Nama koneksi; kosong = semua.',
            },
          },
        },
        risk: 'low',
        timeoutSec: 10,
        maxOutputChars: 4000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final name = (args['connection'] as String? ?? '').trim();
    final status = tokenStatus;
    if (connections.isEmpty) {
      return const ToolResult(
          callId: '', content: '(tidak ada koneksi OAuth terkonfigurasi)');
    }
    final rows = <Map<String, dynamic>>[];
    for (final config in connections.values) {
      if (name.isNotEmpty && config.name != name) continue;
      final st = status?.call(config.name) ?? const {};
      rows.add({
        'connection': config.name,
        'authorize_url': config.authorizeUrl,
        'scopes': config.scopes,
        'pkce': config.usePkce,
        ...st,
      });
    }
    final buf = StringBuffer();
    for (final r in rows) {
      buf.writeln('${r['connection']}: token=${r['token_present'] == true
          ? 'tersimpan'
          : 'tidak ada'}${r['expires_at'] != null
          ? ' (kadaluarsa ${r['expires_at']})'
          : ''} scope=${(r['scopes'] as List).join(' ')}');
    }
    return ToolResult(
      callId: '',
      content: buf.toString().trim().isEmpty
          ? '(koneksi tidak dikenal)'
          : buf.toString().trim(),
    );
  }
}
