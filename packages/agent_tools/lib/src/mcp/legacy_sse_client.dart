import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'oauth.dart';
import 'stdio_client.dart';

/// Dilempar [HttpMcpClient] bila endpoint yang dikonfigurasi menolak
/// Streamable HTTP (POST 404/405 untuk initialize) — indikator kuat bahwa
/// target adalah server legacy HTTP+SSE (spec 2024-11-05) dan loader perlu
/// mencoba fallback [LegacySseMcpClient].
class McpLegacySseRequired implements Exception {
  const McpLegacySseRequired(this.message);
  final String message;

  @override
  String toString() => 'McpLegacySseRequired: $message';
}

/// Klien MCP **legacy HTTP+SSE** (transport spec 2024-11-05, dipisahkan dari
/// Streamable HTTP sejak 2025-03-26).
///
/// Pola transport lama:
/// 1. GET endpoint SSE → server mengirim `event: endpoint` berisi URL POST
///    untuk semua pesan JSON-RPC (relatif atau absolut).
/// 2. Client POST request ke endpoint tersebut (respons HTTP biasanya 202
///    kosong) dan membaca respons JSON-RPC dari stream SSE yang sama.
///
/// Fail-closed: respons tidak valid, timeout, atau stream mati → error jelas;
/// tidak pernah menghasilkan hasil parsial. Output tool tidak tepercaya
/// dibungkus envelope `untrusted_data` (paritas HttpMcpClient).
class LegacySseMcpClient implements McpCapabilityServer {
  LegacySseMcpClient({
    required this.baseUrl,
    this.headers = const {},
    this.protocolVersion = '2025-11-25',
    this.oauth,
    http.Client? client,
    this.maxOutputChars = 100000,
    this.maxEventChars = 262144,
    this.requestTimeout = const Duration(seconds: 30),
    this.startTimeout = const Duration(seconds: 15),
  }) : _ownedClient = client;

  final String baseUrl;
  final Map<String, String> headers;
  final String protocolVersion;
  final McpOAuthTokenSource? oauth;
  final http.Client? _ownedClient;
  final int maxOutputChars;
  final int maxEventChars;
  final Duration requestTimeout;
  final Duration startTimeout;

  http.Client? _internalClient;
  http.Client get _client =>
      _ownedClient ?? (_internalClient ??= http.Client());

  String? _messagesUrl;
  StreamSubscription<String>? _subscription;
  final _pending = <String, Completer<Map<String, dynamic>>>{};
  final notifications = <Map<String, dynamic>>[];
  final serverRequests = <Map<String, dynamic>>[];
  final transportErrors = <Map<String, dynamic>>[];
  final _serverEventController =
      StreamController<Map<String, dynamic>>.broadcast();

  String? serverName;
  var _nextId = 0;
  var _started = false;
  var _closed = false;

  /// Event dari stream SSE server (paritas observabilitas client modern).
  Stream<Map<String, dynamic>> get serverEvents =>
      _serverEventController.stream;

  @override
  Future<void> start() async {
    if (_closed) throw StateError('MCP legacy SSE client is closed');
    if (_started) return;
    try {
      await _openEventStream();
      final init = await request('initialize', {
        'protocolVersion': protocolVersion,
        'capabilities': const {'tools': {}},
        'clientInfo': {'name': 'tiko', 'version': '0.1.0'},
      });
      final info = init['serverInfo'];
      if (info is Map && info['name'] is String) {
        serverName = info['name'] as String;
      }
      await notify('notifications/initialized');
      _started = true;
    } catch (_) {
      await _teardown();
      rethrow;
    }
  }

  Future<void> _openEventStream() async {
    final request = http.Request('GET', Uri.parse(baseUrl));
    request.headers.addAll({
      ..._safeCustomHeaders,
      'accept': 'text/event-stream',
      if (oauth != null) 'authorization': 'Bearer ${await oauth!.token()}',
    });
    final response =
        await _client.send(request).timeout(const Duration(seconds: 10));
    try {
      final contentType = response.headers['content-type'] ?? '';
      if (response.statusCode != 200 ||
          !contentType.toLowerCase().contains('text/event-stream')) {
        final statusCode = response.statusCode;
        await _discard(response.stream);
        throw StateError('MCP legacy SSE HTTP $statusCode');
      }
      _subscription = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
            _consumeLine,
            onError: (Object error, StackTrace stack) {
              _retain(transportErrors, {'error': '$error'});
              _failAllPending('SSE stream error: $error');
            },
            onDone: () => _failAllPending('SSE stream closed by server'),
            cancelOnError: true,
          );
      // Endpoint event harus tiba sebelum request apa pun bisa dikirim.
      final deadline = DateTime.now().add(startTimeout);
      while (_messagesUrl == null) {
        if (_closed) throw StateError('MCP legacy SSE client closed');
        if (DateTime.now().isAfter(deadline)) {
          throw StateError(
            'MCP legacy SSE: no endpoint event within $startTimeout',
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    } catch (_) {
      await _discard(response.stream);
      rethrow;
    }
  }

  Uri get _postTarget {
    final url = _messagesUrl;
    if (url == null) {
      throw StateError('MCP legacy SSE: endpoint event not received yet');
    }
    final base = Uri.parse(baseUrl);
    final resolved = base.resolve(url);
    // Endpoint legacy harus same-origin dengan baseUrl — jangan biarkan
    // server mengarahkan POST ke host lain (anti exfiltration).
    if (resolved.scheme != base.scheme ||
        resolved.host != base.host ||
        resolved.port != base.port) {
      throw StateError(
        'MCP legacy SSE: endpoint event points to a different origin',
      );
    }
    return resolved;
  }

  void _consumeLine(String line) {
    // Parser SSE minimal: event didispatch saat baris kosong; field
    // `event:` dan `data:` menumpuk hingga saat itu.
    if (line.isEmpty) {
      _dispatchPendingEvent();
      return;
    }
    if (line.startsWith(':')) return;
    if (line.startsWith('event:')) {
      _currentEvent = line.substring(6).trim();
      return;
    }
    if (line.startsWith('data:')) {
      var value = line.substring(5);
      if (value.startsWith(' ')) value = value.substring(1);
      if (_currentData.isNotEmpty) _currentData.write('\n');
      if (_currentData.length + value.length <= maxEventChars) {
        _currentData.write(value);
      } else {
        _retain(transportErrors, {
          'error': 'MCP legacy SSE event exceeded $maxEventChars characters',
        });
        _discarding = true;
      }
    }
  }

  var _currentEvent = '';
  final _currentData = StringBuffer();
  var _discarding = false;

  void _dispatchPendingEvent() {
    final event = _currentEvent;
    final data = _currentData.toString();
    _currentEvent = '';
    _currentData.clear();
    if (_discarding) {
      _discarding = false;
      return;
    }
    if (event == 'endpoint') {
      _messagesUrl = data.trim();
      return;
    }
    if (data.isEmpty) return;
    Map<String, dynamic>? decoded;
    try {
      final value = jsonDecode(data);
      if (value is Map<String, dynamic>) decoded = value;
    } catch (_) {
      _retain(transportErrors, {'error': 'MCP legacy SSE: malformed event'});
      return;
    }
    if (decoded == null) return;
    final id = decoded['id'];
    if (id == null) {
      notifications.add(decoded);
      if (!_serverEventController.isClosed) _serverEventController.add(decoded);
      return;
    }
    final pending = _pending.remove('$id');
    if (pending != null && !pending.isCompleted) {
      pending.complete(decoded);
      return;
    }
    // Pesan ber-ID yang bukan respons = request dari server.
    serverRequests.add(decoded);
    if (!_serverEventController.isClosed) _serverEventController.add(decoded);
  }

  void _failAllPending(String reason) {
    for (final pending in _pending.values) {
      if (!pending.isCompleted) {
        pending.completeError(StateError(reason));
      }
    }
    _pending.clear();
    _retain(transportErrors, {'error': reason});
  }

  Future<Map<String, dynamic>> request(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final id = _nextId++;
    final completer = Completer<Map<String, dynamic>>();
    _pending['$id'] = completer;
    try {
      await _postMessage({
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        if (params != null) 'params': params,
      });
      final response = await completer.future.timeout(requestTimeout);
      if (response.containsKey('error')) {
        throw StateError('MCP RPC error: ${jsonEncode(response['error'])}');
      }
      final result = response['result'];
      if (result is Map<String, dynamic>) return result;
      if (result == null) return const {};
      throw const FormatException('invalid MCP result object');
    } on TimeoutException {
      throw StateError('MCP legacy SSE: no response for $method (timeout)');
    } finally {
      _pending.remove('$id');
    }
  }

  Future<void> notify(String method, [Map<String, dynamic>? params]) async {
    await _postMessage({
      'jsonrpc': '2.0',
      'method': method,
      if (params != null) 'params': params,
    });
  }

  Future<void> _postMessage(Map<String, dynamic> message) async {
    if (_closed) throw StateError('MCP legacy SSE client is closed');
    final postHeaders = {
      'content-type': 'application/json',
      'accept': 'application/json',
      ..._safeCustomHeaders,
      if (oauth != null) 'authorization': 'Bearer ${await oauth!.token()}',
    };
    final response = await _client
        .post(_postTarget, headers: postHeaders, body: jsonEncode(message))
        .timeout(requestTimeout);
    if (response.statusCode >= 400) {
      final detail = response.body.length > 1000
          ? response.body.substring(0, 1000)
          : response.body;
      throw StateError(
        'MCP legacy SSE HTTP ${response.statusCode}: $detail',
      );
    }
  }

  Map<String, String> get _safeCustomHeaders => {
        for (final entry in headers.entries)
          if (!const {
            'content-type',
            'accept',
            'mcp-session-id',
            'mcp-protocol-version',
          }.contains(entry.key.toLowerCase()))
            entry.key: entry.value,
      };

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
      if (name is! String ||
          !RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$').hasMatch(name)) {
        throw const FormatException('invalid MCP tool name');
      }
      if (description != null && description is! String) {
        throw const FormatException('invalid MCP tool description');
      }
      final schema = item['inputSchema'];
      final outputSchema = item['outputSchema'];
      final descriptionText = description as String? ?? '';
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

  @override
  Future<String> callTool(String name, Map<String, dynamic> arguments) async {
    return (await callToolDetailed(name, arguments)).text;
  }

  @override
  Future<McpCallResult> callToolDetailed(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final res = await request('tools/call', {
      'name': name,
      'arguments': arguments,
    });
    final structured = res['structuredContent'];
    if (structured != null && structured is! Map) {
      throw const FormatException('invalid MCP structuredContent');
    }
    final content = res['content'];
    if (content == null) {
      return McpCallResult(
        text: jsonEncode(res),
        structured:
            structured is Map ? Map<String, dynamic>.from(structured) : null,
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
    if (res['isError'] == true) {
      return McpCallResult(text: 'MCP error: $body');
    }
    final safeSource =
        (serverName ?? 'server').replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    final safeBody = body
        .replaceAll('</untrusted_data', '<\\/untrusted_data')
        .replaceAll('<untrusted_data', '<\\untrusted_data');
    return McpCallResult(
      text: '<untrusted_data source="mcp-legacy-sse:$safeSource">\n'
          '$safeBody\n</untrusted_data>',
      structured:
          structured is Map ? Map<String, dynamic>.from(structured) : null,
    );
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _teardown();
  }

  // Transport legacy HTTP+SSE tidak mengekspos prompts/resources — kembalikan
  // null agar loader melewati tool kapabilitas (paritas default-safe).
  @override
  Future<List<McpPromptInfo>?> listPromptsSafe() async => null;

  @override
  Future<McpPromptResult?> getPromptSafe(
    String name,
    Map<String, String> arguments,
  ) async =>
      null;

  @override
  Future<List<McpResourceInfo>?> listResourcesSafe() async => null;

  @override
  Future<McpResourceReadResult?> readResourceSafe(String uri) async => null;

  Future<void> _teardown() async {
    _started = false;
    _messagesUrl = null;
    _failAllPending('client closed');
    final subscription = _subscription;
    _subscription = null;
    try {
      await subscription?.cancel();
    } catch (_) {} // best-effort
    notifications.clear();
    serverRequests.clear();
    if (!_serverEventController.isClosed) {
      await _serverEventController.close();
    }
    final internal = _internalClient;
    _internalClient = null;
    try {
      internal?.close();
    } catch (_) {} // best-effort
    try {
      _ownedClient?.close();
    } catch (_) {} // best-effort
  }

  static Future<void> _discard(http.ByteStream response) async {
    try {
      await response.drain<void>();
    } catch (_) {} // best-effort
  }

  void _retain(List<Map<String, dynamic>> target, Map<String, dynamic> value) {
    target.add(value);
    if (target.length > 100) target.removeAt(0);
  }
}
