import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

import '../ssrf.dart';
import 'legacy_sse_client.dart';
import 'oauth.dart';
import 'transport.dart';
import 'stdio_client.dart'
    show
        McpCallResult,
        McpCapabilityParser,
        McpCapabilityServer,
        McpPromptInfo,
        McpPromptResult,
        McpResourceInfo,
        McpResourceReadResult,
        McpRoot,
        McpToolInfo;

/// MCP client over Streamable HTTP (JSON-RPC POST, optional SSE responses).
///
/// Implements the Streamable HTTP session lifecycle:
/// - captures the mcp-session-id header assigned by the server during
///   initialize and echoes it on every subsequent request;
/// - accepts single JSON, JSON batch, and text/event-stream responses;
/// - collects server notifications that arrive alongside responses;
/// - terminates the session with a best-effort DELETE on close.
/// Membatasi ukuran respons. GET dilewati karena dipakai stream SSE panjang.
class BoundedHttpClient extends http.BaseClient {
  BoundedHttpClient(this.inner, {this.maxBytes = 8 * 1024 * 1024});

  final http.Client inner;
  final int maxBytes;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await inner.send(request);
    // GET dipakai stream SSE panjang: batas berlaku per event.
    return http.StreamedResponse(
      _limit(response.stream, request.url, perEvent: request.method == 'GET'),
      response.statusCode,
      contentLength: response.contentLength,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  Stream<List<int>> _limit(
    Stream<List<int>> source,
    Uri url, {
    required bool perEvent,
  }) {
    var total = 0;
    var lineEmpty = true;
    // map (bukan async*) agar cancel langsung diteruskan ke stream SSE yang diam.
    return source.map((chunk) {
      for (final byte in chunk) {
        total++;
        if (total > maxBytes) {
          throw http.ClientException('respons melebihi $maxBytes byte', url);
        }
        if (byte == 0x0A) {
          // Baris kosong menutup satu event SSE.
          if (perEvent && lineEmpty) total = 0;
          lineEmpty = true;
        } else if (byte != 0x0D) {
          lineEmpty = false;
        }
      }
      return chunk;
    });
  }

  @override
  void close() => inner.close();
}

class HttpMcpClient implements McpTransport, McpCapabilityServer {
  HttpMcpClient({
    required this.baseUrl,
    this.headers = const {},
    this.httpClient,
    this.protocolVersion = '2025-11-25',
    this.preferredModernProtocolVersion = '2026-07-28',
    this.maxOutputChars = 100000,
    this.maxReadRetries = 2,
    this.maxEventChars = 262144,
    this.maxObservedEvents = 100,
    this.oauth,
    this.roots = const [],
    this.supportsSampling = false,
  }) {
    final endpoint = Uri.tryParse(baseUrl);
    if (endpoint == null ||
        !const {'http', 'https'}.contains(endpoint.scheme) ||
        endpoint.host.isEmpty ||
        endpoint.userInfo.isNotEmpty ||
        endpoint.hasFragment ||
        RegExp(r'[\x00-\x20\x7F]').hasMatch(baseUrl)) {
      throw ArgumentError.value(baseUrl, 'baseUrl', 'Expected a safe HTTP(S) MCP URL');
    }
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(protocolVersion)) {
      throw ArgumentError.value(protocolVersion, 'protocolVersion', 'Expected YYYY-MM-DD');
    }
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$')
        .hasMatch(preferredModernProtocolVersion)) {
      throw ArgumentError.value(
        preferredModernProtocolVersion,
        'preferredModernProtocolVersion',
        'Expected YYYY-MM-DD',
      );
    }
    if (maxOutputChars <= 0 || maxEventChars <= 0 || maxObservedEvents <= 0) {
      throw RangeError('MCP output/event/observation limits must be positive');
    }
    if (maxReadRetries < 0 || maxReadRetries > 3) {
      throw RangeError.range(maxReadRetries, 0, 3, 'maxReadRetries');
    }
    if (headers.length > 32) {
      throw RangeError.range(headers.length, 0, 32, 'headers.length');
    }
    final reservedHeaders = {
      'content-type',
      'accept',
      'mcp-session-id',
      'mcp-protocol-version',
    };
    for (final entry in headers.entries) {
      if (!RegExp(r'^[A-Za-z0-9-]{1,64}$').hasMatch(entry.key) ||
          reservedHeaders.contains(entry.key.toLowerCase()) ||
          entry.value.length > 8192 ||
          RegExp(r'[\x00-\x1F\x7F]').hasMatch(entry.value)) {
        // Reserved headers are owned by the transport and are ignored by
        // _customHeaders; reject malformed names/values at construction.
        if (reservedHeaders.contains(entry.key.toLowerCase())) continue;
        throw ArgumentError.value(entry.key, 'headers', 'Unsafe MCP HTTP header');
      }
    }
  }

  final String baseUrl;
  final Map<String, String> headers;
  final http.Client? httpClient;
  final String protocolVersion;

  /// Versi protokol terbaru yang dicoba lebih dulu saat initialize, selaras
  /// dengan stdio client. Bila server menolaknya, negosiasi jatuh kembali ke
  /// [protocolVersion] sebelum gagal total.
  final String preferredModernProtocolVersion;

  /// Optional OAuth 2.0 token source (P2-14). Bisa [McpOAuthClientCredentials]
  /// (grant client_credentials) atau [McpOAuthAuthorizationCode] (login
  /// browser + PKCE). When set, a `Authorization: Bearer` header is attached
  /// to every request and a 401 triggers exactly one token refresh + replay.
  final McpOAuthTokenSource? oauth;

  /// Batas total karakter keluaran tool sebelum ditolak.
  final int maxOutputChars;

  /// MCP roots: non-kosong → klien mendeklarasikan capability `roots` saat
  /// initialize dan menjawab `roots/list` dari server via POST response.
  final List<McpRoot> roots;

  /// Capability sampling (SEP-1577) yang dideklarasikan ke server bila
  /// transport terpasang handler `sampling/createMessage`. Default false —
  /// tanpa handler, sampling tidak diiklankan (fail-closed).
  final bool supportsSampling;

  /// Bounded retries for read-only JSON-RPC methods only. Tool calls and
  /// notifications are never retried because their effects may be repeated.
  final int maxReadRetries;

  /// Maximum size of one SSE event payload before that event is discarded.
  final int maxEventChars;

  /// Maximum number of recent notifications/requests/errors retained.
  final int maxObservedEvents;

  int _nextId = 1;
  bool _started = false;
  bool _closed = false;
  bool _protocolNegotiated = false;
  bool _recovering = false;
  bool _oauthRefreshing = false;
  bool _stepUpInProgress = false;
  final _stepUpGrantedScopes = <String>{};
  String? _authToken;
  int _eventStreamReconnectAttempts = 0;
  static const int _maxEventStreamReconnects = 3;
  static const _eventStreamRetryPolicy = RetryPolicy(
    maxRetries: _maxEventStreamReconnects,
    baseDelay: Duration(milliseconds: 200),
    maxDelay: Duration(milliseconds: 800),
  );
  late String _negotiatedProtocolVersion = protocolVersion;
  Future<void>? _starting;
  String? _sessionId;
  String? serverName;
  http.Client? _ownedClient;
  StreamSubscription<String>? _eventStreamSubscription;
  final _serverEventController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _pendingSseData = StringBuffer();
  bool _discardingSseEvent = false;

  /// Id event SSE terakhir yang diterima (C2). Dikirim ulang sebagai header
  /// `Last-Event-ID` pada (re)connect GET sehingga server dapat me-resume
  /// event yang terlewat.
  String? _lastEventId;

  String? get lastEventId => _lastEventId;

  /// URL dari katalog runtime: koneksinya dikunci ke IP yang sudah diperiksa.
  static final pinnedUrls = <String>{};

  http.Client get _client => BoundedHttpClient(
        httpClient ??
            (_ownedClient ??= pinnedUrls.contains(baseUrl)
                ? GuardedClient()
                : http.Client()),
      );

  /// Session id yang diberikan server saat initialize, bila ada.
  String? get sessionId => _sessionId;

  /// Versi protokol akhir hasil negosiasi initialize.
  String get negotiatedProtocolVersion => _negotiatedProtocolVersion;

  /// Notifikasi dari server yang diterima sejak start.
  final List<Map<String, dynamic>> notifications = [];

  /// Server-initiated JSON-RPC requests (with an `id`) observed on GET SSE.
  /// They are retained for diagnostics; live requests are also dispatched on
  /// [serverEvents] so a [McpServerRequestHandler] can answer them (P1-7).
  final List<Map<String, dynamic>> serverRequests = [];

  /// Errors from the optional GET event stream, independent of JSON-RPC calls.
  final List<Map<String, dynamic>> transportErrors = [];

  /// Live stream of notifications received from POST responses or GET SSE.
  Stream<Map<String, dynamic>> get serverEvents => _serverEventController.stream;

  /// Indikator bahwa endpoint menolak Streamable HTTP (POST initialize
  /// 404/405 tanpa session) — dipakai loader untuk mencoba fallback transport
  /// legacy HTTP+SSE (spec 2024-11-05).
  var _transportMismatch = false;

  /// True bila [error] berasal dari deteksi endpoint legacy HTTP+SSE.
  static bool isLegacyRequired(Object error) => error is McpLegacySseRequired;

  /// Mengambil nilai parameter `scope` dari header `WWW-Authenticate`
  /// (contoh: `Bearer error="insufficient_scope", scope="repo read:user"`).
  /// Mengembalikan daftar kosong bila header tidak mengandung scope.
  static List<String> parseWwwAuthenticateScopes(String? header) {
    if (header == null || header.isEmpty) return const [];
    final match = RegExp('scope\\s*=\\s*"([^"]*)"').firstMatch(header);
    final raw = match?.group(1) ??
        RegExp('scope\\s*=\\s*([^,"]+)').firstMatch(header)?.group(1);
    if (raw == null || raw.trim().isEmpty) return const [];
    return raw
        .split(RegExp(r'\s+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  @override
  Future<void> start() async {
    if (_closed) throw StateError('MCP HTTP client is closed');
    if (_started) return;
    final pending = _starting ??= _start();
    try {
      await pending;
    } catch (_) {
      _starting = null;
      rethrow;
    }
  }

  Future<void> _start() async {
    _transportMismatch = false;
    try {
      Map<String, dynamic> init;
      try {
        init = await _initializeHandshake(preferredModernProtocolVersion);
      } catch (_) {
        if (preferredModernProtocolVersion == protocolVersion) rethrow;
        _sessionId = null;
        try {
          init = await _initializeHandshake(protocolVersion);
        } catch (_) {
          if (_transportMismatch) {
            throw const McpLegacySseRequired(
              'endpoint rejected Streamable HTTP initialize (HTTP 404/405)',
            );
          }
          rethrow;
        }
      }
      _transportMismatch = false;
      final selectedVersion = init['protocolVersion'];
      if (selectedVersion != null) {
        if (selectedVersion is! String ||
            !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(selectedVersion)) {
          throw const FormatException(
            'MCP initialize returned an invalid protocolVersion',
          );
        }
        _negotiatedProtocolVersion = selectedVersion;
      }
      _protocolNegotiated = true;
      final info = init['serverInfo'];
      if (info is Map && info['name'] is String) {
        serverName = info['name'] as String;
      }
      await _sendNotification('notifications/initialized');
      _started = true;
      try {
        await _startEventStream();
      } catch (error) {
        // GET SSE is optional; a transient failure must not disable POST RPC.
        _retainObserved(transportErrors, {
          'error': error.toString(),
          'at': DateTime.now().toUtc().toIso8601String(),
        });
      }
    } catch (_) {
      _started = false;
      rethrow;
    }
  }

  /// Satu percobaan handshake initialize untuk satu versi protokol. Aman
  /// dipanggil ulang setelah kegagalan: initialize yang ditolak server tidak
  /// meninggalkan session.
  Future<Map<String, dynamic>> _initializeHandshake(String version) {
    return _send('initialize', {
      'protocolVersion': version,
      'capabilities': {
        'tools': {},
        if (roots.isNotEmpty)
          'roots': {'listChanged': true},
        if (supportsSampling) 'sampling': {'tools': {}},
      },
      'clientInfo': {'name': 'tiko', 'version': '0.1.0'},
    });
  }

  /// Opens the optional server-to-client event stream defined by Streamable
  /// HTTP. A 404/405 means the server does not offer GET SSE; POST RPC remains
  /// usable. The subscription is kept alive until [close].
  Future<void> _startEventStream() async {
    final request = http.Request('GET', Uri.parse(baseUrl));
    request.headers.addAll(_sessionHeaders(accept: 'text/event-stream'));
    if (_lastEventId != null) {
      request.headers['Last-Event-ID'] = _lastEventId!;
    }
    final response = await _client
        .send(request)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode == 404 || response.statusCode == 405) {
      await _discardResponse(response.stream);
      return;
    }
    if (response.statusCode != 200) {
      final statusCode = response.statusCode;
      await _discardResponse(response.stream);
      throw StateError('MCP GET SSE HTTP $statusCode');
    }
    final contentType = response.headers['content-type'] ?? '';
    if (!contentType.toLowerCase().contains('text/event-stream')) {
      await _discardResponse(response.stream);
      return;
    }
    _eventStreamSubscription = response.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          _consumeEventStreamLine,
          onError: (Object error, StackTrace stack) {
            // The main request path remains available if a server closes or
            // breaks its optional event stream. Reconnect with backoff (P1-9).
            _retainObserved(transportErrors, {
              'error': error.toString(),
              'at': DateTime.now().toUtc().toIso8601String(),
            });
            _scheduleEventStreamReconnect('stream error: $error');
          },
          onDone: () {
            _dispatchEventStreamData();
            _scheduleEventStreamReconnect('stream closed by server');
          },
          cancelOnError: true,
        );
  }

  /// Reconnects the optional GET event stream with bounded exponential
  /// backoff (P1-9). The counter resets after every successful connection,
  /// so only consecutive failures are bounded.
  void _scheduleEventStreamReconnect(String reason) {
    if (_closed || !_started) return;
    if (_eventStreamReconnectAttempts >= _maxEventStreamReconnects) {
      _retainObserved(transportErrors, {
        'error':
            'MCP SSE reconnect limit reached ($_maxEventStreamReconnects): $reason',
        'at': DateTime.now().toUtc().toIso8601String(),
      });
      return;
    }
    final attempt = _eventStreamReconnectAttempts++;
    _retainObserved(transportErrors, {
      'error': 'MCP SSE stream down; reconnecting ($reason)',
      'at': DateTime.now().toUtc().toIso8601String(),
    });
    unawaited(() async {
      await Future<void>.delayed(_eventStreamRetryPolicy.delayFor(attempt + 1));
      if (_closed || !_started) return;
      try {
        await _startEventStream();
        _eventStreamReconnectAttempts = 0;
      } catch (error) {
        _retainObserved(transportErrors, {
          'error': 'MCP SSE reconnect failed: $error',
          'at': DateTime.now().toUtc().toIso8601String(),
        });
        _scheduleEventStreamReconnect('reconnect failed: $error');
      }
    }());
  }

  void _consumeEventStreamLine(String line) {
    if (line.isEmpty) {
      if (_discardingSseEvent) {
        _discardingSseEvent = false;
        _pendingSseData.clear();
      } else {
        _dispatchEventStreamData();
      }
      return;
    }
    if (_discardingSseEvent || line.startsWith(':')) {
      return;
    }
    if (line.startsWith('id:')) {
      var value = line.substring(3);
      if (value.startsWith(' ')) value = value.substring(1);
      if (value.isNotEmpty) _lastEventId = value;
      return;
    }
    if (!line.startsWith('data:')) {
      return;
    }
    var value = line.substring(5);
    if (value.startsWith(' ')) value = value.substring(1);
    final separatorLength = _pendingSseData.isNotEmpty ? 1 : 0;
    if (_pendingSseData.length + separatorLength + value.length > maxEventChars) {
      _pendingSseData.clear();
      _discardingSseEvent = true;
      _retainObserved(transportErrors, {
        'error': 'MCP SSE event exceeded $maxEventChars characters',
        'at': DateTime.now().toUtc().toIso8601String(),
      });
      return;
    }
    if (_pendingSseData.isNotEmpty) _pendingSseData.write('\n');
    _pendingSseData.write(value);
  }

  void _dispatchEventStreamData() {
    if (_pendingSseData.isEmpty) return;
    final payload = _pendingSseData.toString();
    _pendingSseData.clear();
    try {
      final decoded = jsonDecode(payload);
      if (decoded is! Map<String, dynamic>) return;
      if (decoded['id'] == null) {
        _retainObserved(notifications, decoded);
        if (!_serverEventController.isClosed) {
          _serverEventController.add(decoded);
        }
      } else {
        _retainObserved(serverRequests, decoded);
        if (!_serverEventController.isClosed) {
          _serverEventController.add(decoded);
        }
        // roots/list: server meminta daftar root yang diekspos klien.
        if (decoded['method'] == 'roots/list' && roots.isNotEmpty) {
          unawaited(_sendResponse(decoded['id'], {
            'roots': [for (final r in roots) r.toJson()],
          }));
        }
      }
    } catch (_) {
      // Ignore malformed SSE events; the POST response path remains intact.
    }
  }

  @override
  Future<Map<String, dynamic>> request(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (!_started) await start();
    return _send(method, params);
  }

  @override
  Future<void> notify(String method, [Map<String, dynamic>? params]) async {
    if (!_started) await start();
    await _sendNotification(method, params);
  }

  /// List tools exposed by the server. Names and schemas are untrusted
  /// config inputs; malformed entries abort loading instead of being
  /// partially used.
  @override
  Future<List<McpToolInfo>> listTools() async {
    final res = await request('tools/list');
    final raw = res['tools'];
    if (raw is! List || raw.length > 128) {
      throw const FormatException('invalid MCP tools/list response');
    }
    return raw.map((item) {
      if (item is! Map) throw const FormatException('invalid MCP tool entry');
      final name = item['name'];
      final description = item['description'];
      final schema = item['inputSchema'];
      if (name is! String ||
          !RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$').hasMatch(name)) {
        throw const FormatException('invalid MCP tool name');
      }
      if (description != null && description is! String) {
        throw const FormatException('invalid MCP tool description');
      }
      if (schema != null && schema is! Map) {
        throw const FormatException('invalid MCP input schema');
      }
      final descriptionText = description as String? ?? '';
      final outputSchema = item['outputSchema'];
      if (outputSchema != null && outputSchema is! Map) {
        throw const FormatException('invalid MCP output schema');
      }
      return McpToolInfo(
        name: name,
        description: descriptionText.length > 2000
            ? descriptionText.substring(0, 2000)
            : descriptionText,
        inputSchema: schema is Map
            ? Map<String, dynamic>.from(schema)
            : const {'type': 'object', 'properties': <String, dynamic>{}},
        outputSchema: outputSchema is Map
            ? Map<String, dynamic>.from(outputSchema)
            : null,
      );
    }).toList(growable: false);
  }

  /// Call a server tool. Output is untrusted and always wrapped in an
  /// untrusted_data envelope with escaped inner delimiters.
  @override
  Future<String> callTool(String name, Map<String, dynamic> arguments) async {
    return (await callToolDetailed(name, arguments)).text;
  }

  /// Versi terperinci: teks + structuredContent + notifikasi progress yang
  /// tiba bersama respons (notifications/progress dengan progressToken).
  @override
  Future<McpCallResult> callToolDetailed(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final progressToken = 'tiko-progress-${DateTime.now().microsecondsSinceEpoch}';
    final res = await request('tools/call', {
      'name': name,
      'arguments': arguments,
      '_meta': {'progressToken': progressToken},
    });
    final progressLines = <String>[
      for (final n in notifications)
        if (n['method'] == 'notifications/progress')
          _progressSummary(n['params'], progressToken),
    ]..removeWhere((line) => line.isEmpty);
    final structured = res['structuredContent'];
    if (structured != null && structured is! Map) {
      throw const FormatException('invalid MCP structuredContent');
    }
    final content = res['content'];
    if (content == null) {
      return McpCallResult(
        text: jsonEncode(res),
        structured: structured is Map ? Map<String, dynamic>.from(structured) : null,
      );
    }
    if (content is! List || content.length > 128) {
      throw const FormatException('invalid MCP tool result content');
    }
    final texts = <String>[];
    var totalChars = 0;
    for (final item in content) {
      if (item is! Map) continue;
      if (item['type'] == 'text') {
        final text = item['text'];
        if (text is String) {
          totalChars += text.length;
          if (totalChars > maxOutputChars) {
            throw const FormatException('MCP output too large');
          }
          texts.add(text);
        }
      } else {
        final encoded = jsonEncode(item);
        totalChars += encoded.length;
        if (totalChars > maxOutputChars) {
          throw const FormatException('MCP output too large');
        }
        texts.add(encoded);
      }
    }
    final body = texts.join('\n');
    final progressSuffix = progressLines.isEmpty
        ? ''
        : '\n[progress] ${progressLines.join('; ')}';
    if (res['isError'] == true) {
      return McpCallResult(text: 'MCP error: $body$progressSuffix');
    }
    final safeSource =
        (serverName ?? 'server').replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    final safeBody = body
        .replaceAll('</untrusted_data', '<\\/untrusted_data')
        .replaceAll('<untrusted_data', '<\\untrusted_data');
    return McpCallResult(
      text: '<untrusted_data source="mcp-http:$safeSource">\n$safeBody\n'
          '</untrusted_data>$progressSuffix',
      structured: structured is Map ? Map<String, dynamic>.from(structured) : null,
    );
  }

  static String _progressSummary(Object? params, String token) {
    if (params is! Map || params['progressToken'] != token) return '';
    final progress = params['progress'];
    final total = params['total'];
    final message = params['message'];
    return '${total is num ? '$progress/$total' : '$progress'}'
        '${message is String && message.isNotEmpty ? ' $message' : ''}';
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final subscription = _eventStreamSubscription;
    _eventStreamSubscription = null;
    try {
      await subscription?.cancel();
    } catch (_) {} // best-effort

    final sid = _sessionId;
    _sessionId = null;
    _started = false;
    _starting = null;
    _recovering = false;
    _oauthRefreshing = false;
    _authToken = null;
    _eventStreamReconnectAttempts = 0;
    final client = _client;
    try {
      if (sid != null) {
        await client
            .delete(
              Uri.parse(baseUrl),
              headers: {
                ..._customHeaders,
                'accept': 'application/json, text/event-stream',
                'mcp-session-id': sid,
                if (_protocolNegotiated)
                  'mcp-protocol-version': _negotiatedProtocolVersion,
              },
            )
            .timeout(const Duration(seconds: 5));
      }
    } catch (_) {
      // Terminasi session bersifat best-effort.
    } finally {
      _ownedClient?.close();
      _ownedClient = null;
      notifications.clear();
      serverRequests.clear();
      transportErrors.clear();
      _pendingSseData.clear();
      _discardingSseEvent = false;
      if (!_serverEventController.isClosed) {
        await _serverEventController.close();
      }
    }
  }

  /// Kapabilitas prompts (fase prompts/resources): validasi identik dengan
  /// StdioMcpClient lewat parser bersama.
  Future<List<McpPromptInfo>> listPrompts() async {
    return McpCapabilityParser.parsePromptsList(await _send('prompts/list'));
  }

  Future<McpPromptResult> getPrompt(
    String name, {
    Map<String, String>? arguments,
  }) async {
    if (name.isEmpty || name.length > 96) {
      throw ArgumentError('invalid MCP prompt name');
    }
    return McpCapabilityParser.parsePromptGet(
      await _send('prompts/get', {
        'name': name,
        if (arguments != null && arguments.isNotEmpty) 'arguments': arguments,
      }),
    );
  }

  /// Kapabilitas resources: daftar + baca konten teks (cap parser bersama).
  Future<List<McpResourceInfo>> listResources() async {
    return McpCapabilityParser.parseResourcesList(
      await _send('resources/list'),
    );
  }

  Future<McpResourceReadResult> readResource(String uri) async {
    if (uri.isEmpty || uri.length > 2048) {
      throw ArgumentError('invalid MCP resource uri');
    }
    return McpCapabilityParser.parseResourceRead(
      await _send('resources/read', {'uri': uri}),
      uri,
    );
  }

  @override
  Future<List<McpPromptInfo>?> listPromptsSafe() async {
    try {
      return await listPrompts();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<McpPromptResult?> getPromptSafe(
    String name,
    Map<String, String> arguments,
  ) async {
    try {
      return await getPrompt(name, arguments: arguments);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<McpResourceInfo>?> listResourcesSafe() async {
    try {
      return await listResources();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<McpResourceReadResult?> readResourceSafe(String uri) async {
    try {
      return await readResource(uri);
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> _send(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final id = _nextId++;
    final body = <String, dynamic>{
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      if (params != null) 'params': params,
    };
    final messages = await _post(
      body,
      retryable: _isReadOnlyMethod(method),
    );
    Map<String, dynamic>? match;
    for (final message in messages) {
      if (message['id'] == id) match = message;
    }
    if (match == null) {
      throw StateError('MCP HTTP response missing id $id for $method');
    }
    if (match.containsKey('error')) {
      throw StateError('MCP RPC error: ${jsonEncode(match['error'])}');
    }
    final result = match['result'];
    if (result is Map<String, dynamic>) return result;
    if (result == null) return const {};
    throw const FormatException('invalid MCP result object');
  }

  /// POST response untuk request yang diinisiasi server (mis. roots/list).
  Future<void> _sendResponse(dynamic id, Map<String, dynamic> result) async {
    try {
      await _post(<String, dynamic>{
        'jsonrpc': '2.0',
        'id': id,
        'result': result,
      });
    } catch (_) {} // best-effort: stream SSE bisa saja sudah mati
  }

  Future<void> _sendNotification(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    await _post(<String, dynamic>{
      'jsonrpc': '2.0',
      'method': method,
      if (params != null) 'params': params,
    });
  }

  Future<List<Map<String, dynamic>>> _post(
    Map<String, dynamic> body, {
    bool retryable = false,
  }) async {
    if (_closed) throw StateError('MCP HTTP client is closed');
    final encodedBody = jsonEncode(body);
    if (oauth != null) {
      _authToken = await oauth!.token();
    }
    http.Response response;
    var attempt = 0;
    while (true) {
      try {
        response = await _client
            .post(
              Uri.parse(baseUrl),
              headers: _requestHeaders(),
              body: encodedBody,
            )
            .timeout(const Duration(seconds: 30));
      } on http.ClientException {
        if (!retryable || attempt >= maxReadRetries) rethrow;
        await _waitBeforeReadRetry(attempt++);
        continue;
      } on SocketException {
        if (!retryable || attempt >= maxReadRetries) rethrow;
        await _waitBeforeReadRetry(attempt++);
        continue;
      }

      if (!_isTransientStatus(response.statusCode) ||
          !retryable ||
          attempt >= maxReadRetries) {
        break;
      }
      attempt++;
      await _waitBeforeReadRetry(attempt - 1);
    }

    final sid = response.headers['mcp-session-id'];
    if (sid != null && sid.isNotEmpty) _sessionId = sid;
    if (response.statusCode == 404 &&
        _sessionId != null &&
        !_closed &&
        !_recovering) {
      // Session expired (server restart or TTL). The request never reached
      // the tool layer, so re-initializing and replaying it once is safe,
      // including for tools/call (P1-9).
      _recovering = true;
      try {
        _retainObserved(transportErrors, {
          'error': 'MCP HTTP 404 session expired; re-initializing',
          'at': DateTime.now().toUtc().toIso8601String(),
        });
        final staleEvents = _eventStreamSubscription;
        _eventStreamSubscription = null;
        try {
          await staleEvents?.cancel();
        } catch (_) {} // best-effort
        _sessionId = null;
        _protocolNegotiated = false;
        _started = false;
        _starting = null;
        await start();
        return await _post(body, retryable: retryable);
      } finally {
        _recovering = false;
      }
    }
    if (response.statusCode == 401 &&
        oauth != null &&
        !_oauthRefreshing &&
        !_closed) {
      // Access token rejected: refresh once and replay. The guard flag
      // prevents infinite 401 loops when credentials are simply wrong.
      _oauthRefreshing = true;
      try {
        oauth!.invalidate();
        _authToken = await oauth!.token();
        _retainObserved(transportErrors, {
          'error': 'MCP HTTP 401; OAuth token refreshed',
          'at': DateTime.now().toUtc().toIso8601String(),
        });
        return await _post(body, retryable: retryable);
      } finally {
        _oauthRefreshing = false;
      }
    }
    if (response.statusCode == 403 &&
        oauth != null &&
        !_stepUpInProgress &&
        !_closed) {
      // RFC 9728 §7.5: token sah tetapi scope kurang. Minta sumber token
      // menaikkan scope lalu replay sekali; guard + set scope yang sudah
      // dikabulkan mencegah loop tanpa batas.
      final required = parseWwwAuthenticateScopes(
        response.headers['www-authenticate'],
      );
      final fresh =
          required.where((s) => !_stepUpGrantedScopes.contains(s)).toList();
      if (fresh.isNotEmpty && oauth!.supportsStepUp) {
        _stepUpInProgress = true;
        try {
          final ok = await oauth!.stepUpScopes(fresh);
          if (ok) {
            _stepUpGrantedScopes.addAll(fresh);
            _authToken = await oauth!.token();
            _retainObserved(transportErrors, {
              'error': 'MCP HTTP 403; OAuth scope dinaikkan (step-up)',
              'at': DateTime.now().toUtc().toIso8601String(),
            });
            return await _post(body, retryable: retryable);
          }
        } finally {
          _stepUpInProgress = false;
        }
      }
    }
    if (response.statusCode >= 400) {
      if ((response.statusCode == 404 || response.statusCode == 405) &&
          _sessionId == null &&
          body['method'] == 'initialize') {
        // Endpoint tidak mengenali POST JSON-RPC — kandidat kuat server
        // legacy HTTP+SSE; _start mengubahnya menjadi McpLegacySseRequired.
        _transportMismatch = true;
      }
      final detail = response.body.length > 1000
          ? response.body.substring(0, 1000)
          : response.body;
      throw StateError('MCP HTTP ${response.statusCode}: $detail');
    }

    final contentType = response.headers['content-type'] ?? '';
    final text = response.body.trim();
    final List<Map<String, dynamic>> messages;
    if (contentType.toLowerCase().contains('text/event-stream') ||
        text.startsWith('data:')) {
      messages = _messagesFromSse(text);
    } else if (text.isEmpty) {
      messages = const [];
    } else {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) {
        messages = [decoded];
      } else if (decoded is List) {
        final out = <Map<String, dynamic>>[];
        for (final item in decoded) {
          if (item is! Map) {
            throw const FormatException('invalid MCP batch response');
          }
          out.add(Map<String, dynamic>.from(item));
        }
        messages = out;
      } else {
        throw const FormatException('invalid MCP HTTP response body');
      }
    }

    final withId = <Map<String, dynamic>>[];
    for (final message in messages) {
      if (message['id'] == null) {
        _retainObserved(notifications, message);
        if (!_serverEventController.isClosed) {
          _serverEventController.add(message);
        }
      } else {
        withId.add(message);
      }
    }
    return withId;
  }

  /// Sends a JSON-RPC response to a server-initiated request by POSTing it
  /// back to the MCP endpoint (Streamable HTTP allows responses on POST).
  /// Best-effort: transport failures are recorded in [transportErrors] and
  /// never propagate to the caller.
  Future<void> postServerResponse(Map<String, dynamic> response) async {
    if (_closed) return;
    try {
      final res = await _client
          .post(
            Uri.parse(baseUrl),
            headers: _requestHeaders(),
            body: jsonEncode(response),
          )
          .timeout(const Duration(seconds: 10));
      final sid = res.headers['mcp-session-id'];
      if (sid != null && sid.isNotEmpty) _sessionId = sid;
    } catch (error) {
      _retainObserved(transportErrors, {
        'error': 'MCP server response POST failed: $error',
        'at': DateTime.now().toUtc().toIso8601String(),
      });
    }
  }

  void _retainObserved(
    List<Map<String, dynamic>> target,
    Map<String, dynamic> value,
  ) {
    target.add(value);
    if (target.length > maxObservedEvents) target.removeAt(0);
  }

  static bool _isReadOnlyMethod(String method) => const {
        'ping',
        'tools/list',
        'resources/list',
        'resources/templates/list',
        'resources/read',
        'prompts/list',
        'prompts/get',
      }.contains(method);

  static bool _isTransientStatus(int statusCode) => const {
        408,
        425,
        429,
        502,
        503,
        504,
      }.contains(statusCode);

  Future<void> _waitBeforeReadRetry(int attempt) async {
    final policy = RetryPolicy(
      maxRetries: maxReadRetries,
      baseDelay: const Duration(milliseconds: 200),
      maxDelay: const Duration(milliseconds: 800),
    );
    await Future<void>.delayed(policy.delayFor(attempt + 1));
  }

  List<Map<String, dynamic>> _messagesFromSse(String text) {
    final out = <Map<String, dynamic>>[];
    for (final block in text.split(RegExp(r'\r?\n\r?\n'))) {
      final data = StringBuffer();
      for (final line in block.split(RegExp(r'\r?\n'))) {
        if (line.startsWith('data:')) {
          data.write(line.substring(5).trim());
          data.write('\n');
        }
      }
      final payload = data.toString().trim();
      if (payload.isEmpty) continue;
      try {
        final decoded = jsonDecode(payload);
        if (decoded is Map<String, dynamic>) out.add(decoded);
      } catch (_) {
        // Blok SSE rusak dilewati; respons dengan id cocok yang diutamakan.
      }
    }
    return out;
  }

  Map<String, String> get _customHeaders => {
        for (final entry in headers.entries)
          if (!const {
            'content-type',
            'accept',
            'mcp-session-id',
            'mcp-protocol-version',
          }.contains(entry.key.toLowerCase()))
            entry.key: entry.value,
      };

  Map<String, String> _sessionHeaders({
    required String accept,
    bool includeContentType = false,
  }) => {
        ..._customHeaders,
        if (includeContentType) 'content-type': 'application/json',
        'accept': accept,
        if (_sessionId != null) 'mcp-session-id': _sessionId!,
        if (_protocolNegotiated)
          'mcp-protocol-version': _negotiatedProtocolVersion,
        if (_authToken != null) 'authorization': 'Bearer ${_authToken!}',
      };

  Map<String, String> _requestHeaders() => _sessionHeaders(
        accept: 'application/json, text/event-stream',
        includeContentType: true,
      );

  Future<void> _discardResponse(Stream<List<int>> stream) async {
    final subscription = stream.listen((_) {});
    await subscription.cancel();
  }
}
