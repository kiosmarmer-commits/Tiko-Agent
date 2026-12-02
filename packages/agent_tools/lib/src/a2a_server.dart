import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' as io;

import 'ssrf.dart';

/// A2A (Agent-to-Agent) **incoming** HTTP server — sisi yang sebelumnya
/// belum ada di Tiko (audit gap #2): Tiko kini bisa **menerima** delegasi
/// task dari agen lain yang kompatibel A2A, bukan hanya mengirim
/// (`a2a_send_task`).
///
/// Cakupan jujur terhadap spesifikasi A2A v1.0 (a2a-protocol.org):
/// - `GET /.well-known/agent-card.json` — Agent Card (discovery).
/// - `POST /` JSON-RPC `message/send` — delegasi satu task (non-streaming);
///   hasil dikembalikan sebagai A2A Task dengan state `completed`/`failed`
///   dan satu artifact berisi teks.
/// - `POST /` JSON-RPC `message/stream` — versi streaming `message/send`
///   via Server-Sent Events: wajib header `Accept: text/event-stream`
///   (fail-closed), memancarkan event berurutan `submitted` → `working` →
///   `artifact-update` (hasil final) → `completed`/`failed`. Catatan jujur:
///   granularitas kasar (satu turn utuh, bukan token-demi-token).
/// - Push notifications: bila params membawa `configuration.pushNotification`
///   (fallback `metadata.pushNotificationConfig`, bentuk `{url, token?}`),
///   server POST JSON `{taskId, state, text}` ke callback URL tersebut
///   (best-effort, SSRF-guarded, timeout 10s; kegagalan dicatat di task
///   `push`, tidak pernah menggagalkan hasil).
/// - `POST /` JSON-RPC `tasks/get` — status task yang pernah disajikan.
/// - **Belum** didukung: multi-turn artifacts, authentication schemes
///   selain bearer token statis.
///
/// Fail-closed:
/// - Default bind `127.0.0.1` — jangan diekspos publik tanpa token.
/// - Bila [authToken] diisi, semua request wajib
///   `Authorization: Bearer <token>` (401 lainnya).
/// - Body dibatasi [maxBodyBytes]; payload non-JSON → `-32700`; method tak
///   dikenal → `-32601`; handler gagal → task state `failed` (bukan crash).
class A2aHttpServer {
  A2aHttpServer({
    required this.handler,
    this.agentName = 'tiko-agent',
    this.agentDescription = 'Tiko-Agent — autonomous agent (A2A-compatible)',
    this.host = '127.0.0.1',
    this.port = 0,
    this.authToken,
    this.maxBodyBytes = 1 << 20,
    this.requestTimeout = const Duration(seconds: 120),
    this.maxStoredTasks = 256,
    SsrfGuard? ssrf,
    http.Client? pushClient,
  })  : _ssrf = ssrf ?? SsrfGuard(),
        _pushClient = pushClient ?? io.IOClient();

  /// Menjalankan satu task: teks masuk → jawaban teks final.
  final Future<String> Function(String text, {String? taskId}) handler;

  final String agentName;
  final String agentDescription;
  final String host;
  final int port;
  final String? authToken;
  final int maxBodyBytes;
  final Duration requestTimeout;
  final int maxStoredTasks;

  final SsrfGuard _ssrf;
  final http.Client _pushClient;

  HttpServer? _server;
  final Map<String, Map<String, dynamic>> _tasks = {};
  final Random _random = Random.secure();

  int? get boundPort => _server?.port;
  bool get isServing => _server != null;

  /// Agent Card A2A (discovery via `/.well-known/agent-card.json`).
  Map<String, dynamic> agentCard(String boundHost) => {
    'name': agentName,
    'description': agentDescription,
    'protocolVersion': '1.0',
    'url': 'http://$boundHost:${_server?.port ?? port}/',
    'version': '1.0.0',
    'capabilities': {
      'streaming': true,
      'pushNotifications': true,
    },
    'defaultInputModes': ['text/plain'],
    'defaultOutputModes': ['text/plain'],
    'provider': {'organization': 'Tiko-Agent', 'url': 'https://github.com/kiosmarmer-commits/Tiko-Agent'},
  };

  Future<void> serve() async {
    final server = await HttpServer.bind(host, port);
    _server = server;
    server.listen(
      (request) => unawaited(_handle(request)),
      onError: (Object _) {}, // best-effort: klien putus koneksi tidak boleh menjatuhkan server
    );
  }

  Future<void> close() async {
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    try {
      if (authToken != null && authToken!.isNotEmpty) {
        final auth = request.headers.value('authorization') ?? '';
        if (auth != 'Bearer $authToken') {
          await _respond(request, HttpStatus.unauthorized, {'error': 'unauthorized'});
          return;
        }
      }

      if (request.method == 'GET' &&
          (request.uri.path == '/.well-known/agent-card.json' ||
              request.uri.path == '/.well-known/agent.json')) {
        await _respond(request, HttpStatus.ok, agentCard(request.headers.host ?? host));
        return;
      }

      if (request.method != 'POST') {
        await _respond(request, HttpStatus.methodNotAllowed, {'error': 'method not allowed'});
        return;
      }

      final body = await _readBody(request);
      if (body == null) {
        await _respond(request, HttpStatus.requestEntityTooLarge, {'error': 'body terlalu besar'});
        return;
      }

      Map<String, dynamic>? decoded;
      try {
        final value = jsonDecode(body);
        if (value is Map<String, dynamic>) decoded = value;
      } catch (_) {
        decoded = null;
      }
      if (decoded == null) {
        await _respondJsonRpc(request, null,
            _rpcError(-32700, 'Parse error: body bukan JSON valid'));
        return;
      }

      final method = decoded['method']?.toString() ?? '';
      final id = decoded['id'];
      switch (method) {
        case 'message/send':
          await _messageSend(request, id, decoded);
          return;
        case 'message/stream':
          await _messageStream(request, id, decoded);
          return;
        case 'tasks/get':
          await _tasksGet(request, id, decoded);
          return;
        default:
          await _respondJsonRpc(request, id, _rpcError(-32601, 'Method tidak dikenal: $method'));
      }
    } catch (_) {
      // best-effort: satu request bermasalah tidak boleh menjatuhkan server
      try {
        await _respond(request, HttpStatus.internalServerError, {'error': 'internal error'});
      } catch (_) {} // best-effort: klien mungkin sudah putus
    }
  }

  Future<void> _messageSend(
    HttpRequest request,
    Object? id,
    Map<String, dynamic> decoded,
  ) async {
    final params = decoded['params'];
    if (params is! Map) {
      await _respondJsonRpc(request, id, _rpcError(-32602, 'params wajib objek'));
      return;
    }
    final message = Map<String, dynamic>.from(params['message'] as Map? ?? {});
    final parts = message['parts'];
    final text = parts is List
        ? parts
            .whereType<Map>()
            .where((part) => part['kind'] == 'text')
            .map((part) => part['text']?.toString() ?? '')
            .join('\n')
            .trim()
        : '';
    if (text.isEmpty) {
      await _respondJsonRpc(request, id,
          _rpcError(-32602, 'message.parts wajib memuat kind:text non-kosong'));
      return;
    }
    final taskId = (message['taskId']?.toString().isNotEmpty ?? false)
        ? message['taskId'].toString()
        : _newId('task');
    final push = _extractPushConfig(params);

    String output;
    try {
      output = await handler(text, taskId: taskId).timeout(requestTimeout);
    } on TimeoutException {
      _storeTask(taskId, 'failed', 'timeout setelah ${requestTimeout.inSeconds}s');
      await _firePush(push, taskId, 'failed',
          'timeout setelah ${requestTimeout.inSeconds}s');
      await _respondTask(request, id, taskId, 'failed', 'timeout setelah ${requestTimeout.inSeconds}s');
      return;
    } catch (e) {
      _storeTask(taskId, 'failed', 'handler gagal: $e');
      await _firePush(push, taskId, 'failed', 'handler gagal: $e');
      await _respondTask(request, id, taskId, 'failed', 'handler gagal: $e');
      return;
    }

    _storeTask(taskId, 'completed', output);
    await _firePush(push, taskId, 'completed', output);
    await _respondTask(request, id, taskId, 'completed', output);
  }

  /// `message/stream` — versi streaming `message/send` via SSE (A2A v1.0).
  ///
  /// Keterbukaan: granularitas kasar — handler Tiko berjalan satu turn utuh,
  /// jadi event yang dikirim adalah status submitted → working → artifact
  /// (hasil final) → completed/failed, bukan token-demi-token. Framing
  /// protokolnya benar (JSON-RPC response per event `data:`); wajib header
  /// `Accept: text/event-stream` (fail-closed, sesuai spec).
  Future<void> _messageStream(
    HttpRequest request,
    Object? id,
    Map<String, dynamic> decoded,
  ) async {
    final acceptsSse =
        (request.headers.value('accept') ?? '').contains('text/event-stream');
    if (!acceptsSse) {
      await _respondJsonRpc(request, id, _rpcError(-32602,
          "message/stream wajib header Accept: text/event-stream"));
      return;
    }
    final params = decoded['params'];
    if (params is! Map) {
      await _respondJsonRpc(request, id, _rpcError(-32602, 'params wajib objek'));
      return;
    }
    final message = Map<String, dynamic>.from(params['message'] as Map? ?? {});
    final parts = message['parts'];
    final text = parts is List
        ? parts
            .whereType<Map>()
            .where((part) => part['kind'] == 'text')
            .map((part) => part['text']?.toString() ?? '')
            .join('\n')
            .trim()
        : '';
    if (text.isEmpty) {
      await _respondJsonRpc(request, id,
          _rpcError(-32602, 'message.parts wajib memuat kind:text non-kosong'));
      return;
    }
    final taskId = (message['taskId']?.toString().isNotEmpty ?? false)
        ? message['taskId'].toString()
        : _newId('task');
    final push = _extractPushConfig(params);

    final response = request.response;
    try {
      response.statusCode = HttpStatus.ok;
      response.headers.contentType = ContentType('text', 'event-stream');
      response.bufferOutput = false;

      Future<void> emit(Map<String, dynamic> result) async {
        response.write('data: ${jsonEncode({
          'jsonrpc': '2.0',
          if (id != null) 'id': id,
          'result': result,
        })}\n\n');
        await response.flush();
      }

      await emit({
        'taskId': taskId,
        'kind': 'status-update',
        'status': {'state': 'submitted'},
        'final': false,
      });
      await emit({
        'taskId': taskId,
        'kind': 'status-update',
        'status': {'state': 'working'},
        'final': false,
      });

      String output;
      var failed = false;
      try {
        output = await handler(text, taskId: taskId).timeout(requestTimeout);
      } on TimeoutException {
        failed = true;
        output = 'timeout setelah ${requestTimeout.inSeconds}s';
      } catch (e) {
        failed = true;
        output = 'handler gagal: $e';
      }

      if (!failed) {
        await emit({
          'taskId': taskId,
          'kind': 'artifact-update',
          'artifact': {
            'artifactId': _newId('artifact'),
            'name': 'response',
            'parts': [
              {'kind': 'text', 'text': output},
            ],
          },
          'final': false,
        });
      }
      await emit({
        'taskId': taskId,
        'kind': 'status-update',
        'status': {'state': failed ? 'failed' : 'completed'},
        'final': true,
      });
      await response.close();

      _storeTask(taskId, failed ? 'failed' : 'completed', output);
      await _firePush(push, taskId, failed ? 'failed' : 'completed', output);
    } catch (_) {
      try {
        await response.close();
      } catch (_) {} // best-effort: klien bisa saja sudah putus
    }
  }

  /// Ambil konfigurasi push notification dari params: prioritas
  /// `configuration.pushNotification`, fallback `metadata.pushNotificationConfig`
  /// (dua bentuk yang dikenal di ekosistem A2A). Bentuk: `{url, token?}`.
  ({String url, String? token})? _extractPushConfig(Object? params) {
    if (params is! Map) return null;
    final p = Map<String, dynamic>.from(params);
    Map? config;
    final configuration = p['configuration'];
    if (configuration is Map) {
      config = Map<String, dynamic>.from(configuration)['pushNotification']
          as Map?;
    }
    config ??= () {
      final metadata = p['metadata'];
      if (metadata is Map) {
        return Map<String, dynamic>.from(metadata)['pushNotificationConfig']
            as Map?;
      }
      return null;
    }();
    if (config == null) return null;
    final c = Map<String, dynamic>.from(config);
    final url = c['url']?.toString() ?? '';
    if (url.isEmpty) return null;
    final token = c['token']?.toString();
    return (url: url, token: (token?.isEmpty ?? true) ? null : token);
  }

  /// Kirim push notification ke callback URL (best-effort): POST JSON
  /// `{taskId, state, text}`. SSRF-guarded, tanpa redirect, timeout 10s;
  /// kegagalan dicatat di task, tidak pernah menggagalkan hasil.
  Future<void> _firePush(
    ({String url, String? token})? push,
    String taskId,
    String state,
    String text,
  ) async {
    if (push == null) return;
    final ssrfError = await _ssrf.checkUrl(push.url);
    if (ssrfError != null) {
      _tasks[taskId]?['push'] = 'blocked: $ssrfError';
      return;
    }
    try {
      final request = http.Request('POST', Uri.parse(push.url))
        ..followRedirects = false
        ..maxRedirects = 0
        ..headers['content-type'] = 'application/json'
        ..headers['accept'] = 'application/json'
        ..body = jsonEncode({
          'taskId': taskId,
          'state': state,
          'text': text.length > 20000 ? text.substring(0, 20000) : text,
        });
      if (push.token != null) {
        request.headers['authorization'] = 'Bearer ${push.token}';
      }
      final response = await http.Response.fromStream(
        await _pushClient.send(request).timeout(const Duration(seconds: 10)),
      );
      _tasks[taskId]?['push'] =
          (response.statusCode >= 200 && response.statusCode < 300)
              ? 'sent'
              : 'failed: HTTP ${response.statusCode}';
    } catch (e) {
      _tasks[taskId]?['push'] = 'failed: $e';
    }
  }

  Future<void> _tasksGet(
    HttpRequest request,
    Object? id,
    Map<String, dynamic> decoded,
  ) async {
    final params = decoded['params'];
    if (params is! Map) {
      await _respondJsonRpc(request, id, _rpcError(-32602, 'params wajib objek'));
      return;
    }
    final taskId = params['id']?.toString() ?? params['taskId']?.toString() ?? '';
    final task = _tasks[taskId];
    if (task == null) {
      await _respondJsonRpc(request, id, _rpcError(-32001, 'Task tidak dikenal: $taskId'));
      return;
    }
    await _respondJsonRpc(request, id, {'result': task});
  }

  void _storeTask(String taskId, String state, String text) {
    _tasks[taskId] = {
      'id': taskId,
      'kind': 'task',
      'status': {'state': state},
      'artifacts': [
        {
          'artifactId': _newId('artifact'),
          'name': 'response',
          'parts': [
            {'kind': 'text', 'text': text},
          ],
        },
      ],
    };
    while (_tasks.length > maxStoredTasks) {
      _tasks.remove(_tasks.keys.first);
    }
  }

  Future<void> _respondTask(
    HttpRequest request,
    Object? id,
    String taskId,
    String state,
    String text,
  ) async {
    await _respondJsonRpc(request, id, {
      'result': {
        'id': taskId,
        'kind': 'task',
        'status': {'state': state},
        'artifacts': [
          {
            'artifactId': _newId('artifact'),
            'name': 'response',
            'parts': [
              {'kind': 'text', 'text': text},
            ],
          },
        ],
      },
    });
  }

  Future<String?> _readBody(HttpRequest request) async {
    final buffer = BytesBuilder();
    await for (final chunk in request) {
      buffer.add(chunk);
      if (buffer.length > maxBodyBytes) return null;
    }
    return utf8.decode(buffer.takeBytes(), allowMalformed: false);
  }

  Map<String, dynamic> _rpcError(int code, String message) => {
    'error': {'code': code, 'message': message},
  };

  Future<void> _respondJsonRpc(
    HttpRequest request,
    Object? id,
    Map<String, dynamic> payload,
  ) async {
    await _respond(request, HttpStatus.ok, {
      'jsonrpc': '2.0',
      if (id != null) 'id': id,
      ...payload,
    });
  }

  Future<void> _respond(HttpRequest request, int status, Object? payload) async {
    final response = request.response;
    try {
      response.statusCode = status;
      response.headers.contentType = ContentType.json;
      response.write(payload == null ? '' : jsonEncode(payload));
      await response.close();
    } catch (_) {} // best-effort: klien bisa saja sudah putus
  }

  String _newId(String prefix) => '$prefix-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${_random.nextInt(0x10000).toRadixString(36)}';
}
