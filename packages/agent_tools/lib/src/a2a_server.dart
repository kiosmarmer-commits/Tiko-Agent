import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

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
/// - `POST /` JSON-RPC `tasks/get` — status task yang pernah disajikan.
/// - **Belum** didukung: `message/stream` (SSE), push notifications,
///   multi-turn artifacts, authentication schemes selain bearer token statis.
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
  });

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
      'streaming': false,
      'pushNotifications': false,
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

    String output;
    try {
      output = await handler(text, taskId: taskId).timeout(requestTimeout);
    } on TimeoutException {
      _storeTask(taskId, 'failed', 'timeout setelah ${requestTimeout.inSeconds}s');
      await _respondTask(request, id, taskId, 'failed', 'timeout setelah ${requestTimeout.inSeconds}s');
      return;
    } catch (e) {
      _storeTask(taskId, 'failed', 'handler gagal: $e');
      await _respondTask(request, id, taskId, 'failed', 'handler gagal: $e');
      return;
    }

    _storeTask(taskId, 'completed', output);
    await _respondTask(request, id, taskId, 'completed', output);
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
