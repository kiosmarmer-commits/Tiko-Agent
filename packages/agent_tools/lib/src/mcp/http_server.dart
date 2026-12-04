import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'agent_server.dart';

/// Sesi MCP aktif di transport Streamable HTTP.
class _HttpMcpSession {
  _HttpMcpSession(this.id) : lastSeen = DateTime.now();

  final String id;
  DateTime lastSeen;

  /// Stream SSE server-initiated yang terbuka untuk sesi ini (via GET).
  final List<_SseStream> getStreams = [];
}

/// Satu task asinkron extension Tasks (MCP 2026-07-28, stateless).
class _StatelessTask {
  _StatelessTask(this.taskId) : createdAt = DateTime.now().toUtc();

  final String taskId;
  final DateTime createdAt;
  String status = 'working';
  Map<String, dynamic>? result;

  Map<String, dynamic> toJson() => {
        'taskId': taskId,
        'status': status,
        'createdAt': createdAt.toIso8601String(),
      };
}

/// Satu koneksi SSE GET yang terbuka + timer keep-alive-nya.
class _SseStream {
  _SseStream(this.request, this.keepAlive);

  final HttpRequest request;
  final Timer keepAlive;
  bool closed = false;

  Future<void> close() async {
    if (closed) return;
    closed = true;
    keepAlive.cancel();
    try {
      await request.response.close();
    } catch (_) {} // best-effort: klien bisa saja sudah putus
  }
}

/// MCP Streamable HTTP server transport (R — gap docs/23 §5.2).
///
/// Mengekspos [McpAgent] (tool `tiko_chat`, `tiko_cancel`, `tiko_tools`,
/// `tiko_sessions`, `tiko_status`) melalui HTTP POST JSON-RPC, sehingga AI
/// agent lain dapat mengendalikan Tiko tanpa spawn subprocess stdio.
///
/// Perilaku (MCP "Streamable HTTP", protocolVersion 2025-03-26+):
/// - `POST {path}`: satu pesan JSON-RPC (objek). Bila `Accept` memuat
///   `text/event-stream`, respons dikirim sebagai aliran SSE
///   (`event: message` + `data:` per pesan JSON-RPC); selain itu
///   `application/json`. Notifikasi (tanpa `id`) dijawab `202 Accepted`
///   tanpa body.
/// - `initialize`: respons memuat header `Mcp-Session-Id`; request berikutnya
///   wajib menyertakan id sesi itu (400 bila hilang, 404 bila tidak dikenal) —
///   fail-closed.
/// - `DELETE {path}`: mengakhiri sesi (termasuk menutup stream SSE GET yang
///   terbuka) → 204.
/// - `GET {path}`: membuka stream SSE server-initiated per sesi (wajib
///   `Mcp-Session-Id` valid — fail-closed); komentar `: keepalive` berkala
///   menjaga koneksi, dan stream ditutup saat sesi dihapus, kedaluwarsa,
///   atau server berhenti. Belum ada notifikasi server-initiated yang
///   dipancarkan (McpAgent belum punya sumber notifikasi).
/// - Batch (array JSON-RPC) pada 2025-03-26: didukung, respons array.
///
/// Mode stateless MCP 2026-07-28: bila klien mendeklarasikan protokol
/// `2026-07-28` (header `Mcp-Protocol-Version` atau `_meta` params), seluruh
/// logika sesi dilewati — tanpa handshake, tanpa `Mcp-Session-Id`. Server
/// menegakkan header routing `Mcp-Method`/`Mcp-Name` (mismatch antara header
/// dan body ditolak -32602), menambahkan `resultType: "complete"` pada setiap
/// result sukses, `ttlMs`/`cacheScope` pada hasil list cacheable, melayani
/// `server/discover`, dan extension Tasks `io.modelcontextprotocol/tasks`
/// (tools/call dengan `params.task` → task asinkron; poll via `tasks/get`;
/// batalkan via `tasks/cancel`; peta task in-memory berkapasitas
/// [_maxStatelessTasks]).
///
/// Bila [authToken] diisi, semua request wajib `Authorization: Bearer <token>`
/// (401 lainnya). Server default bind `127.0.0.1` — jangan diekspos publik
/// tanpa token.
class McpHttpServer {
  static const statelessProtocolVersion = '2026-07-28';

  /// Extension Tasks resmi (MCP 2026-07-28).
  static const tasksExtensionUri = 'io.modelcontextprotocol/tasks';

  static const _maxStatelessTasks = 128;
  McpHttpServer({
    required this.agent,
    this.host = '127.0.0.1',
    this.port = 0,
    this.path = '/mcp',
    this.authToken,
    this.maxSessions = 64,
    this.sessionIdleTimeout = const Duration(minutes: 30),
    this.maxBodyBytes = 1 << 20,
    this.keepAliveInterval = const Duration(seconds: 15),
  })  : _sessions = <String, _HttpMcpSession>{},
        _seq = Random.secure();

  final McpAgent agent;
  final String host;
  final int port;
  final String path;
  final String? authToken;
  final int maxSessions;
  final Duration sessionIdleTimeout;
  final int maxBodyBytes;

  /// Interval komentar `: keepalive` pada stream SSE GET.
  final Duration keepAliveInterval;

  final Map<String, _HttpMcpSession> _sessions;
  final Map<String, _StatelessTask> _statelessTasks = {};
  final Random _seq;
  HttpServer? _server;

  /// Port efektif (berguna saat [port] = 0 / ephemeral).
  int? get boundPort => _server?.port;

  bool get isServing => _server != null;

  Future<void> serve() async {
    if (isServing) return;
    final server = await HttpServer.bind(host, port);
    _server = server;
    server.listen(
      (req) => unawaited(_handle(req)),
      onError: (Object _) {},
      cancelOnError: false,
    );
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    for (final session in _sessions.values) {
      for (final stream in List<_SseStream>.of(session.getStreams)) {
        await stream.close();
      }
      session.getStreams.clear();
    }
    _sessions.clear();
    _statelessTasks.clear();
    await agent.stop();
  }

  int _activeSessions() => _sessions.length;

  void _touch(_HttpMcpSession s) => s.lastSeen = DateTime.now();

  void _reapExpired() {
    final now = DateTime.now();
    final expired = <String>[
      for (final e in _sessions.entries)
        if (now.difference(e.value.lastSeen) > sessionIdleTimeout) e.key,
    ];
    for (final id in expired) {
      final session = _sessions.remove(id);
      if (session == null) continue;
      for (final stream in List<_SseStream>.of(session.getStreams)) {
        unawaited(stream.close());
      }
      session.getStreams.clear();
    }
  }

  String _newSessionId() {
    final bytes = List<int>.generate(16, (_) => _seq.nextInt(256));
    return 'mcp-${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
  }

  Future<void> _handle(HttpRequest req) async {
    try {
      if (req.uri.path != path) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }
      if (authToken != null && authToken!.isNotEmpty) {
        final auth = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
        if (auth != 'Bearer $authToken') {
          req.response.statusCode = HttpStatus.unauthorized;
          req.response.headers.set('WWW-Authenticate', 'Bearer');
          await req.response.close();
          return;
        }
      }
      switch (req.method) {
        case 'POST':
          await _handlePost(req);
          return;
        case 'DELETE':
          await _handleDelete(req);
          return;
        case 'GET':
          await _handleGetSse(req);
          return;
        default:
          req.response.statusCode = HttpStatus.methodNotAllowed;
          req.response.headers.set(HttpHeaders.allowHeader, 'POST, GET, DELETE');
          await req.response.close();
          return;
      }
    } catch (_) {
      try {
        req.response.statusCode = HttpStatus.internalServerError;
        await req.response.close();
      } catch (_) {} // best-effort
    }
  }

  Future<void> _handlePost(HttpRequest req) async {
    final contentType =
        req.headers.value(HttpHeaders.contentTypeHeader) ?? '';
    if (!contentType.toLowerCase().startsWith('application/json')) {
      req.response.statusCode = HttpStatus.unsupportedMediaType;
      await req.response.close();
      return;
    }
    final declared = req.contentLength;
    if (declared > maxBodyBytes) {
      req.response.statusCode = HttpStatus.requestEntityTooLarge;
      await req.response.close();
      return;
    }
    final body = await utf8.decoder
        .bind(req)
        .fold<StringBuffer>(StringBuffer(), (b, c) => b..write(c));
    if (body.length > maxBodyBytes) {
      req.response.statusCode = HttpStatus.requestEntityTooLarge;
      await req.response.close();
      return;
    }

    _reapExpired();

    final decoded = _tryDecode(body.toString());
    if (decoded == null) {
      req.response.statusCode = HttpStatus.badRequest;
      await _writeJson(req, _jsonRpcError(null, -32700, 'Parse error'));
      return;
    }

    final batch = decoded is List;
    final messages = batch
        ? decoded.whereType<Map<String, dynamic>>().toList()
        : [decoded as Map<String, dynamic>];
    if (messages.isEmpty) {
      req.response.statusCode = HttpStatus.badRequest;
      await _writeJson(req, _jsonRpcError(null, -32600, 'Invalid Request'));
      return;
    }

    // Jalur stateless MCP 2026-07-28: tanpa sesi, header routing wajib,
    // resultType + Tasks extension (lihat doc class).
    if (_isStateless(req, messages)) {
      await _handleStatelessPost(req, messages, batch);
      return;
    }

    final sessionKey = req.headers.value('mcp-session-id');
    final isInitialize =
        messages.any((m) => m['method'] == 'initialize' && m['id'] != null);
    _HttpMcpSession? session;
    if (isInitialize) {
      if (_activeSessions() >= maxSessions) {
        req.response.statusCode = HttpStatus.serviceUnavailable;
        await _writeJson(req, _jsonRpcError(null, -32000, 'Session limit'));
        return;
      }
      session = _HttpMcpSession(_newSessionId());
      _sessions[session.id] = session;
    } else {
      if (sessionKey == null || sessionKey.isEmpty) {
        req.response.statusCode = HttpStatus.badRequest;
        await _writeJson(
          req,
          _jsonRpcError(null, -32000, 'Missing Mcp-Session-Id header'),
        );
        return;
      }
      session = _sessions[sessionKey];
      if (session == null) {
        req.response.statusCode = HttpStatus.notFound;
        await _writeJson(
          req,
          _jsonRpcError(null, -32001, 'Unknown Mcp-Session-Id'),
        );
        return;
      }
      _touch(session);
    }

    final responses = <Map<String, dynamic>>[];
    for (final m in messages) {
      final resp = await agent.handleMessage(m);
      if (resp != null) responses.add(resp);
    }

    if (responses.isEmpty) {
      // Semua notifikasi: 202 tanpa body (spesifikasi Streamable HTTP).
      req.response.statusCode = HttpStatus.accepted;
      await req.response.close();
      return;
    }
    req.response.statusCode = HttpStatus.ok;
    if (isInitialize) {
      req.response.headers.set('Mcp-Session-Id', session.id);
    }
    if (_acceptsSse(req)) {
      await _writeSseResponses(req, responses);
      return;
    }
    req.response.headers.set(
      HttpHeaders.contentTypeHeader,
      'application/json; charset=utf-8',
    );
    if (batch && responses.length > 1) {
      req.response.write(jsonEncode(responses));
    } else {
      req.response.write(jsonEncode(responses.first));
    }
    await req.response.close();
  }

  /// Deteksi mode stateless 2026-07-28: header `Mcp-Protocol-Version`
  /// eksplisit, atau deklarasi protokol di `_meta` params pesan pertama.
  bool _isStateless(HttpRequest req, List<Map<String, dynamic>> messages) {
    final header = req.headers.value('mcp-protocol-version')?.trim();
    if (header == statelessProtocolVersion) return true;
    for (final m in messages) {
      final params = m['params'];
      if (params is! Map) continue;
      final meta = params['_meta'];
      if (meta is Map &&
          meta['io.modelcontextprotocol/protocolVersion'] ==
              statelessProtocolVersion) {
        return true;
      }
    }
    return false;
  }

  /// Pemroses POST stateless 2026-07-28: validasi header routing
  /// (`Mcp-Method` wajib; `Mcp-Name` wajib untuk method ber-parameter nama),
  /// dispatch tanpa sesi, lalu post-process respons (resultType, cacheable
  /// list). Mismatch header/body → JSON-RPC -32602 (fail-closed).
  Future<void> _handleStatelessPost(
    HttpRequest req,
    List<Map<String, dynamic>> messages,
    bool batch,
  ) async {
    final headerMethod = req.headers.value('mcp-method')?.trim() ?? '';
    final headerName = req.headers.value('mcp-name')?.trim() ?? '';
    if (headerMethod.isEmpty) {
      await _writeJson(
        req,
        _jsonRpcError(null, -32602, 'Missing required header: Mcp-Method'),
      );
      return;
    }
    for (final m in messages) {
      final method = m['method'];
      if (method is String && method != headerMethod) {
        await _writeJson(
          req,
          _jsonRpcError(
            m['id'],
            -32602,
            'Mcp-Method header "$headerMethod" tidak cocok dengan body "$method"',
          ),
        );
        return;
      }
      if (headerName.isNotEmpty) {
        final params = m['params'];
        final name = params is Map ? params['name'] : null;
        if (name is String && name != headerName) {
          await _writeJson(
            req,
            _jsonRpcError(
              m['id'],
              -32602,
              'Mcp-Name header "$headerName" tidak cocok dengan body "$name"',
            ),
          );
          return;
        }
      }
    }

    _reapStatelessTasks();

    final responses = <Map<String, dynamic>>[];
    for (final m in messages) {
      final resp = await _dispatchStateless(m, headerName);
      if (resp != null) responses.add(resp);
    }
    if (responses.isEmpty) {
      req.response.statusCode = HttpStatus.accepted;
      await req.response.close();
      return;
    }
    req.response.statusCode = HttpStatus.ok;
    if (_acceptsSse(req)) {
      await _writeSseResponses(req, responses);
      return;
    }
    req.response.headers.set(
      HttpHeaders.contentTypeHeader,
      'application/json; charset=utf-8',
    );
    if (batch && responses.length > 1) {
      req.response.write(jsonEncode(responses));
    } else {
      req.response.write(jsonEncode(responses.first));
    }
    await req.response.close();
  }

  /// Dispatch satu pesan stateless: intercept method level-server
  /// (`server/discover`, `tasks/get`, `tasks/cancel`, tools/call dengan
  /// `params.task`), sisanya didelegasikan ke [McpAgent] lalu di-post-process.
  Future<Map<String, dynamic>?> _dispatchStateless(
    Map<String, dynamic> m,
    String headerName,
  ) async {
    final method = m['method'];
    final id = m['id'];
    if (id == null) return null;
    if (method == 'server/discover') {
      return _statelessOk(id, _serverDiscover());
    }
    final params = m['params'] is Map<String, dynamic>
        ? m['params'] as Map<String, dynamic>
        : const <String, dynamic>{};
    if (method == 'tasks/get') {
      final taskId = params['taskId'];
      final task = taskId is String ? _statelessTasks[taskId] : null;
      if (task == null) {
        return _statelessError(id, -32602, 'Task tidak dikenal: $taskId');
      }
      return _statelessOk(id, {
        'task': task.toJson(),
        if (task.result != null) 'result': task.result,
      });
    }
    if (method == 'tasks/cancel') {
      final taskId = params['taskId'];
      final task = taskId is String ? _statelessTasks[taskId] : null;
      if (task == null) {
        return _statelessError(id, -32602, 'Task tidak dikenal: $taskId');
      }
      task.status = 'cancelled';
      return _statelessOk(id, {'task': task.toJson()});
    }
    if (method == 'tools/call' && params['task'] != null) {
      if (headerName.isEmpty) {
        return _statelessError(
          id,
          -32602,
          'Missing required header: Mcp-Name (wajib untuk tools/call)',
        );
      }
      return _startStatelessTask(id, params);
    }
    final resp = await agent.handleMessage(m);
    if (resp == null) return null;
    return _postProcessStatelessResponse(resp, method is String ? method : '');
  }

  /// `server/discover` — pengganti stateless handshake (MCP 2026-07-28):
  /// informasi server + capabilities + extension yang didukung.
  Map<String, dynamic> _serverDiscover() => {
        'resultType': 'complete',
        'protocolVersion': statelessProtocolVersion,
        'serverInfo': {
          'name': agent.serverName,
          'version': agent.serverVersion,
        },
        'capabilities': {
          'tools': {'listChanged': false},
          if (agent.prompts.isNotEmpty) 'prompts': {'listChanged': false},
        },
        'extensions': {
          tasksExtensionUri: {'version': '1.0'},
        },
      };

  /// Mulai task asinkron untuk `tools/call` dengan `params.task`: respons
  /// langsung `resultType: "task"` berisi handle; eksekusi berjalan di
  /// background dan hasilnya dapat di-poll via `tasks/get`.
  Map<String, dynamic> _startStatelessTask(
    dynamic id,
    Map<String, dynamic> params,
  ) {
    if (_statelessTasks.length >= _maxStatelessTasks) {
      return _statelessError(id, -32000, 'Terlalu banyak task aktif');
    }
    final task = _StatelessTask(_newStatelessTaskId());
    _statelessTasks[task.taskId] = task;
    final callMessage = <String, dynamic>{
      'jsonrpc': '2.0',
      'id': 'task-${task.taskId}',
      'method': 'tools/call',
      'params': Map<String, dynamic>.of(params)..remove('task'),
    };
    unawaited(() async {
      try {
        final resp = await agent.handleMessage(callMessage);
        final result = resp?['result'];
        if (resp != null && resp['error'] == null && result is Map) {
          task.result = Map<String, dynamic>.from(result);
          task.status = 'completed';
        } else {
          task.status = 'failed';
          task.result = {
            'content': [
              {
                'type': 'text',
                'text': 'Task gagal: ${jsonEncode(resp?['error'] ?? 'unknown')}',
              },
            ],
            'isError': true,
          };
        }
      } catch (e) {
        task.status = 'failed';
        task.result = {
          'content': [
            {'type': 'text', 'text': 'Task gagal: $e'},
          ],
          'isError': true,
        };
      }
    }());
    return _statelessOk(id, {'resultType': 'task', 'task': task.toJson()});
  }

  String _newStatelessTaskId() {
    final bytes = List<int>.generate(12, (_) => _seq.nextInt(256));
    return 'task-${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
  }

  /// Buang task tertua bila kapasitas penuh (bounded memory).
  void _reapStatelessTasks() {
    while (_statelessTasks.length >= _maxStatelessTasks) {
      String? oldest;
      DateTime? oldestAt;
      _statelessTasks.forEach((key, value) {
        if (oldestAt == null || value.createdAt.isBefore(oldestAt!)) {
          oldest = key;
          oldestAt = value.createdAt;
        }
      });
      if (oldest == null) break;
      _statelessTasks.remove(oldest);
    }
  }

  /// Post-process respons sukses stateless: `resultType: "complete"` pada
  /// setiap result, `ttlMs`+`cacheScope` pada hasil list cacheable.
  Map<String, dynamic> _postProcessStatelessResponse(
    Map<String, dynamic> resp,
    String method,
  ) {
    final result = resp['result'];
    if (result is Map) {
      final map = Map<String, dynamic>.from(result);
      map.putIfAbsent('resultType', () => 'complete');
      if (_cacheableMethods.contains(method) && !map.containsKey('ttlMs')) {
        map['ttlMs'] = 60000;
        map['cacheScope'] = 'server';
      }
      resp['result'] = map;
    }
    return resp;
  }

  static const _cacheableMethods = {
    'tools/list',
    'prompts/list',
  };

  Map<String, dynamic> _statelessOk(dynamic id, Map<String, dynamic> result) =>
      {
        'jsonrpc': '2.0',
        'id': id,
        'result': result,
      };

  Map<String, dynamic> _statelessError(dynamic id, int code, String message) =>
      {
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': code, 'message': message},
      };

  /// Stream SSE server-initiated per sesi: validasi sesi fail-closed,
  /// komentar keep-alive berkala sampai klien putus / sesi dihapus /
  /// kedaluwarsa / server berhenti. Belum memancarkan notifikasi
  /// (McpAgent belum punya sumber notifikasi).
  Future<void> _handleGetSse(HttpRequest req) async {
    final sessionKey = req.headers.value('mcp-session-id');
    if (sessionKey == null || sessionKey.isEmpty) {
      req.response.statusCode = HttpStatus.badRequest;
      await _writeJson(
        req,
        _jsonRpcError(null, -32000, 'Missing Mcp-Session-Id header'),
      );
      return;
    }
    final session = _sessions[sessionKey];
    if (session == null) {
      req.response.statusCode = HttpStatus.notFound;
      await _writeJson(
        req,
        _jsonRpcError(null, -32001, 'Unknown Mcp-Session-Id'),
      );
      return;
    }
    _touch(session);

    req.response.statusCode = HttpStatus.ok;
    // Penting: tanpa ini write+flush SSE tertahan di buffer output dart:io
    // sampai response ditutup — klien tidak melihat keep-alive apa pun.
    req.response.bufferOutput = false;
    req.response.headers.set(
      HttpHeaders.contentTypeHeader,
      'text/event-stream',
    );
    req.response.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
    req.response.headers.set('Mcp-Session-Id', session.id);
    // Komentar keep-alive: menjaga koneksi & peranti antara tetap tahu
    // stream hidup tanpa mengirim pesan JSON-RPC apa pun.
    req.response.write(': keepalive\n\n');
    await req.response.flush();

    final stream = _SseStream(
      req,
      Timer.periodic(
        keepAliveInterval,
        (_) => unawaited(_keepAlive(session, req)),
      ),
    );
    session.getStreams.add(stream);
    try {
      await req.response.done;
    } catch (_) {} // best-effort: klien bisa putus mendadak
    session.getStreams.remove(stream);
    await stream.close();
  }

  Future<void> _keepAlive(_HttpMcpSession session, HttpRequest req) async {
    try {
      req.response.write(': keepalive\n\n');
      await req.response.flush();
      _touch(session);
    } catch (_) {} // best-effort: stream mati ditangani pemilik stream
  }

  bool _acceptsSse(HttpRequest req) {
    final accept = req.headers.value(HttpHeaders.acceptHeader) ?? '';
    return accept.toLowerCase().split(',').any(
          (part) => part.trim().toLowerCase().startsWith('text/event-stream'),
        );
  }

  Future<void> _writeSseResponses(
    HttpRequest req,
    List<Map<String, dynamic>> responses,
  ) async {
    req.response.bufferOutput = false;
    req.response.headers.set(HttpHeaders.contentTypeHeader, 'text/event-stream');
    req.response.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
    final buf = StringBuffer();
    for (final r in responses) {
      buf.write('event: message\ndata: ${jsonEncode(r)}\n\n');
    }
    req.response.write(buf.toString());
    await req.response.flush();
    await req.response.close();
  }

  Future<void> _handleDelete(HttpRequest req) async {
    final sessionKey = req.headers.value('mcp-session-id');
    if (sessionKey == null || sessionKey.isEmpty) {
      req.response.statusCode = HttpStatus.badRequest;
      await req.response.close();
      return;
    }
    final removed = _sessions.remove(sessionKey);
    if (removed == null) {
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }
    // Tutup semua stream SSE GET yang masih terbuka untuk sesi ini.
    for (final stream in List<_SseStream>.of(removed.getStreams)) {
      unawaited(stream.close());
    }
    removed.getStreams.clear();
    req.response.statusCode = HttpStatus.noContent;
    await req.response.close();
  }

  dynamic _tryDecode(String raw) {
    try {
      return jsonDecode(raw);
    } catch (_) {} // best-effort
    return null;
  }

  Map<String, dynamic> _jsonRpcError(dynamic id, int code, String message) => {
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': code, 'message': message},
      };

  Future<void> _writeJson(HttpRequest req, Map<String, dynamic> body) async {
    req.response.headers.set(
      HttpHeaders.contentTypeHeader,
      'application/json; charset=utf-8',
    );
    req.response.write(jsonEncode(body));
    await req.response.close();
  }
}
