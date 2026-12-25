import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../a2a_card_signing.dart';
import 'agent_server.dart';
import 'trace_context.dart';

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

  /// SEP-2663: bila status `input_required`, server menunggu jawaban klien
  /// via `tasks/update`; completer menyelesaikan ulang eksekusi di background.
  Map<String, dynamic>? inputRequests;
  Completer<Map<String, dynamic>>? inputCompleter;

  Map<String, dynamic> toJson() => {
        'taskId': taskId,
        'status': status,
        'createdAt': createdAt.toIso8601String(),
        if (inputRequests != null) 'inputRequests': inputRequests,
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
/// MRTR (Multi-Request Tool Result, SEP-2322 / MCP 2026-07-28): pada
/// `tools/call`/`prompts/get`/`resources/read`, server boleh menjawab
/// `resultType: "input_required"` berisi `inputRequests` (mis. elicitation
/// untuk argumen wajib tool yang belum diisi) + `requestState` opaque.
/// `requestState` ditandatangani HMAC-SHA256 ([mrtrSigningKey], default
/// kunci acak per-proses — fail-closed lintas restart; env
/// `TIKO_MCP_MRTR_KEY` untuk multi-replica) dan memuat method, digest
/// parameter salient, principal, dan expiry TTL ([mrtrTtl]). Klien
/// mengulang request asli dengan `params.inputResponses` + echo
/// `params.requestState`; server memverifikasi integritas state
/// (constant-time), menerapkan jawaban, lalu mengulang request atau
/// men-dispatch normal. State tampered/expired/mismatch → -32602.
///
/// SEP-414 (trace propagation): `traceparent`/`tracestate`/`baggage` W3C
/// yang valid di `params._meta` di-echo ke `_meta` hasil (stateless dan
/// legacy); nilai invalid diabaikan (fail-soft).
///
/// Bila [authToken] diisi, semua request wajib `Authorization: Bearer <token>`
/// (401 lainnya). Server default bind `127.0.0.1` — jangan diekspos publik
/// tanpa token.
/// Pembangun `inputRequests` MRTR (SEP-2322): dipanggil dengan method JSON-
/// RPC, params request, dan capabilities klien; hasilnya peta
/// `serverAssignedKey -> {method, params}`.
typedef MrtrInputRequestsBuilder = Future<Map<String, Map<String, dynamic>>?>
    Function(
  String method,
  Map<String, dynamic> params,
  Map<String, dynamic> clientCapabilities,
);

class McpHttpServer {
  static const statelessProtocolVersion = '2026-07-28';

  /// Extension Tasks resmi (MCP 2026-07-28).
  static const tasksExtensionUri = 'io.modelcontextprotocol/tasks';

  static const _maxStatelessTasks = 128;

  /// Partisi JSON-RPC server-error range (changelog 2026-07-28):
  /// `-32000..-32019` implementation-defined (grandfathered SDK),
  /// `-32020..-32099` reserved untuk spec MCP. Semua error custom Tiko
  /// wajib berada di rentang implementation-defined.
  static const int errImplementationDefinedStart = -32000;
  static const int errImplementationDefinedEnd = -32019;
  static const int errSpecReservedStart = -32020;
  static const int errSpecReservedEnd = -32099;

  /// Tipe result MRTR (SEP-2322).
  static const inputRequiredResultType = 'input_required';

  /// Satu-satunya method yang boleh menjawab `input_required` (MUST NOT di
  /// method lain per spec MRTR).
  static const Set<String> _mrtrMethods = {
    'tools/call',
    'prompts/get',
    'resources/read',
  };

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
    this.mrtrSigningKey,
    this.mrtrTtl = const Duration(minutes: 5),
    this.mrtrInputRequests,
    this.mrtrApplyResponses,
  })  : _sessions = <String, _HttpMcpSession>{},
        _seq = Random.secure() {
    final key = mrtrSigningKey;
    _effectiveMrtrKey = (key == null || key.isEmpty)
        ? List<int>.generate(32, (_) => _seq.nextInt(256))
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join()
        : key;
  }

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

  /// Kunci signing requestState MRTR (SEP-2322). Kosong → kunci acak
  /// 32-byte per-proses (fail-closed lintas restart; state yang ditandai
  /// proses lain ditolak). Set env `TIKO_MCP_MRTR_KEY` untuk multi-replica.
  final String? mrtrSigningKey;

  /// Umur maksimum requestState MRTR sebelum kedaluwarsa.
  final Duration mrtrTtl;

  /// Hook kustom pembangun `inputRequests` MRTR. Menerima method, params,
  /// dan deklarasi capabilities klien; return null/empty = tidak ada input
  /// yang ditunggu (request diteruskan normal). Bila null, default server:
  /// elicitation argumen wajib tool yang belum diisi (hanya `tools/call`,
  /// gated capability `elicitation` klien).
  final MrtrInputRequestsBuilder? mrtrInputRequests;

  /// Hook kustom penerapan `inputResponses` MRTR ke params request asli.
  /// Bila null, default server: isi `params['arguments'][key]` dari
  /// `ElicitResult.content[key]` (hanya `tools/call`).
  final void Function(
    String method,
    Map<String, dynamic> params,
    Map<dynamic, dynamic> inputResponses,
  )? mrtrApplyResponses;

  late final String _effectiveMrtrKey;

  final Map<String, _HttpMcpSession> _sessions;
  final Map<String, _StatelessTask> _statelessTasks = {};
  final Random _seq;
  HttpServer? _server;

  /// Port efektif (berguna saat [port] = 0 / ephemeral).
  int? get boundPort => _server?.port;

  bool get isServing => _server != null;

  Future<void> serve() async {
    if (isServing) return;
    if (!_isLoopbackHost(host) && !_hasAcceptableTokenLength) {
      throw StateError(
        'Bind non-loopback ($host) wajib memakai authToken dengan panjang '
        'minimal 32 karakter ASCII printable tanpa spasi',
      );
    }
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

  /// Ambang panjang/karakter minimum; ini tidak mengukur entropi token.
  bool get _hasAcceptableTokenLength {
    final token = authToken;
    return token != null && RegExp(r'^[!-~]{32,}$').hasMatch(token);
  }

  bool get _hasToken => authToken != null && authToken!.isNotEmpty;

  static bool _isLoopbackHost(String value) =>
      value == 'localhost' ||
      (InternetAddress.tryParse(value)?.isLoopback ?? false);

  /// Tanpa token, Origin browser non-loopback ditolak (DNS rebinding).
  bool _originAllowed(HttpRequest req) {
    final origin = req.headers.value('origin');
    if (_hasAcceptableTokenLength || origin == null) return true;
    return _isLoopbackHost(Uri.tryParse(origin)?.host ?? '');
  }

  Future<void> _handle(HttpRequest req) async {
    try {
      if (req.uri.path != path) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }
      if (!_originAllowed(req)) {
        req.response.statusCode = HttpStatus.forbidden;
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
    // Batas dihitung dalam byte, saat diterima (juga untuk chunked).
    final bytes = <int>[];
    await for (final chunk in req) {
      if (bytes.length + chunk.length > maxBodyBytes) {
        req.response.statusCode = HttpStatus.requestEntityTooLarge;
        await req.response.close();
        return;
      }
      bytes.addAll(chunk);
    }
    final body = utf8.decode(bytes);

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
      final trace = _extractMessageTrace(m);
      final resp = await agent.handleMessage(m);
      if (resp != null) {
        if (trace.isNotEmpty) _attachTraceToResponse(resp, trace);
        responses.add(resp);
      }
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
      final trace = _extractMessageTrace(m);
      final resp = await _dispatchStateless(m, headerName);
      if (resp != null) {
        if (trace.isNotEmpty) _attachTraceToResponse(resp, trace);
        responses.add(resp);
      }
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
    if (method == 'tasks/update') {
      return _handleStatelessTaskUpdate(id, params);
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
    // SEP-2663: task handle unsolicited — tools/call TANPA `params.task`
    // tetap boleh dijawab `resultType: "task"` asalkan klien mendeklarasikan
    // extension Tasks di `params._meta` (tanpa per-request opt-in tambahan).
    if (method == 'tools/call' &&
        headerName.isNotEmpty &&
        _clientDeclaresTasksExtension(params)) {
      return _startStatelessTask(id, params);
    }
    // MRTR (SEP-2322): hanya method yang diizinkan spec yang boleh
    // menjawab `input_required`.
    if (method is String && _mrtrMethods.contains(method)) {
      final mrtrResp = await _handleMrtr(m, params, method);
      if (mrtrResp != null) return mrtrResp;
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
          'completions': {},
          'logging': {},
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
        var resp = await agent.handleMessage(callMessage);
        var result = resp?['result'];
        // SEP-2663: handler minta input tambahan -> status input_required,
        // tunggu jawaban klien via tasks/update (bounded oleh mrtrTtl).
        if (resp != null &&
            resp['error'] == null &&
            result is Map &&
            result['resultType'] == 'input_required' &&
            result['inputRequests'] is Map) {
          final inputRequests = Map<String, dynamic>.from(
            result['inputRequests'] as Map,
          );
          task.inputRequests = inputRequests;
          task.status = 'input_required';
          final completer = Completer<Map<String, dynamic>>();
          task.inputCompleter = completer;
          Map<String, dynamic> answers;
          try {
            answers = await completer.future.timeout(mrtrTtl);
          } on TimeoutException {
            task.inputRequests = null;
            task.inputCompleter = null;
            task.status = 'failed';
            task.result = {
              'content': [
                {
                  'type': 'text',
                  'text': 'Task gagal: tidak ada tasks/update dalam TTL',
                },
              ],
              'isError': true,
            };
            return;
          }
          task.inputRequests = null;
          task.inputCompleter = null;
          task.status = 'working';
          final retryParams = Map<String, dynamic>.of(params)
            ..remove('task')
            ..['inputResponses'] = answers
            ..['arguments'] = {
              ...(params['arguments'] is Map
                  ? params['arguments'] as Map
                  : const {}),
              'inputResponses': answers,
            };
          resp = await agent.handleMessage(<String, dynamic>{
            'jsonrpc': '2.0',
            'id': 'task-${task.taskId}',
            'method': 'tools/call',
            'params': retryParams,
          });
          result = resp?['result'];
        }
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

  /// SEP-2663: `tasks/update` — klien mengirim input (mis. jawaban
  /// `inputRequests`) untuk task yang berstatus `input_required`. Bukan
  /// polling pengganti `tasks/get`; bukan `tasks/list` (dihapus spec).
  Map<String, dynamic> _handleStatelessTaskUpdate(
    dynamic id,
    Map<String, dynamic> params,
  ) {
    final taskId = params['taskId'];
    final task = taskId is String ? _statelessTasks[taskId] : null;
    if (task == null) {
      return _statelessError(id, -32602, 'Task tidak dikenal: $taskId');
    }
    final input = params['inputResponses'] ?? params['input'];
    if (task.inputCompleter == null || task.inputCompleter!.isCompleted) {
      return _statelessError(
        id,
        -32602,
        'Task tidak sedang menunggu input (state: ${task.status})',
      );
    }
    if (input is! Map) {
      return _statelessError(id, -32602, 'inputResponses wajib objek');
    }
    task.inputCompleter!.complete(Map<String, dynamic>.from(input));
    return _statelessOk(id, {'task': task.toJson()});
  }

  /// Apakah klien mendeklarasikan extension Tasks di `params._meta`
  /// (negosiasi per-request sesuai framework extension 2026-07-28)?
  bool _clientDeclaresTasksExtension(Map<String, dynamic> params) {
    final meta = params['_meta'];
    if (meta is! Map) return false;
    return meta.containsKey(tasksExtensionUri) ||
        meta.containsKey('io.modelcontextprotocol/tasks');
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

  // --- MRTR (SEP-2322) -------------------------------------------------

  /// Intersepsi MRTR untuk `tools/call`/`prompts/get`/`resources/read`:
  /// - request pertama (tanpa `inputResponses`) yang masih punya input
  ///   yang ditunggu → `resultType: "input_required"` + `inputRequests`
  ///   + `requestState` (HMAC, TTL);
  /// - retry (dengan `inputResponses` + echo `requestState`) → verifikasi
  ///   integritas state (constant-time, fail-closed), terapkan jawaban,
  ///   lalu recompute: masih ada input → state baru; habis → dispatch
  ///   normal;
  /// - state tampered/expired/mismatch → -32602.
  /// Return null = tidak ada yang diintersepsi, lanjut dispatch normal.
  Future<Map<String, dynamic>?> _handleMrtr(
    Map<String, dynamic> m,
    Map<String, dynamic> params,
    String method,
  ) async {
    final clientCaps = _mrtrClientCapabilities(params);
    final state = params['requestState'];
    final hasState = state is String && state.isNotEmpty;
    if (hasState) {
      final unsealed = _unsealMrtrState(state, method, params);
      if (unsealed == null) {
        return _statelessError(
          m['id'],
          -32602,
          'requestState MRTR tidak valid, kedaluwarsa, atau tidak cocok '
              'dengan request asli',
        );
      }
      final responses = params['inputResponses'];
      if (responses is Map && responses.isNotEmpty) {
        _applyMrtrResponses(method, params, responses);
      }
    }
    final inputRequests = await _buildMrtrInputRequests(
      method,
      params,
      clientCaps,
    );
    if (inputRequests == null || inputRequests.isEmpty) return null;
    return _statelessOk(m['id'], {
      'resultType': inputRequiredResultType,
      'inputRequests': inputRequests,
      'requestState': _sealMrtrState(method, params),
    });
  }

  Map<String, dynamic> _mrtrClientCapabilities(Map<String, dynamic> params) {
    final meta = params['_meta'];
    if (meta is! Map) return const <String, dynamic>{};
    final caps = meta['io.modelcontextprotocol/clientCapabilities'];
    if (caps is Map) return Map<String, dynamic>.from(caps);
    return const <String, dynamic>{};
  }

  /// Pembangun `inputRequests`: hook kustom menang; bila null, default
  /// elicitation argumen wajib tool yang belum diisi — hanya `tools/call`,
  /// gated pada capability `elicitation` klien (spec: inputRequests hanya
  /// boleh meminta tipe yang dideklarasi klien).
  Future<Map<String, Map<String, dynamic>>?> _buildMrtrInputRequests(
    String method,
    Map<String, dynamic> params,
    Map<String, dynamic> clientCaps,
  ) async {
    final hook = mrtrInputRequests;
    if (hook != null) return hook(method, params, clientCaps);
    if (method != 'tools/call') return null;
    if (!clientCaps.containsKey('elicitation')) return null;
    return _defaultMrtrElicitations(params);
  }

  Map<String, Map<String, dynamic>>? _defaultMrtrElicitations(
    Map<String, dynamic> params,
  ) {
    final name = params['name'];
    final arguments = params['arguments'];
    if (name is! String || arguments is! Map) return null;
    final tool = _findTool(name);
    if (tool == null) return null;
    final schema = tool.inputSchema;
    final required = schema['required'];
    final properties = schema['properties'];
    if (required is! List || properties is! Map) return null;
    final requests = <String, Map<String, dynamic>>{};
    var index = 0;
    for (final key in required.whereType<String>()) {
      if (arguments.containsKey(key)) continue;
      final prop = properties[key];
      final propSchema = prop is Map
          ? Map<String, dynamic>.from(prop)
          : <String, dynamic>{'type': 'string'};
      requests['arg-$key'] = {
        'method': 'elicitation/create',
        'params': {
          'mode': 'form',
          'message': 'Argumen "$key" wajib untuk tool "$name"',
          'requestedSchema': {
            'type': 'object',
            'properties': {key: propSchema},
            'required': [key],
          },
        },
      };
      index++;
      if (index >= 16) break;
    }
    return requests.isEmpty ? null : requests;
  }

  McpAgentTool? _findTool(String name) {
    for (final tool in agent.tools) {
      if (tool.name == name) return tool;
    }
    return null;
  }

  /// Terapkan `inputResponses` (ElicitResult dll.) ke params request asli.
  /// Hook kustom menang; bila null, default hanya `tools/call`:
  /// `params['arguments'][key]` dari `ElicitResult.content[key]`, atau dari
  /// `content.values.first` bila content tunggal-tunggal.
  void _applyMrtrResponses(
    String method,
    Map<String, dynamic> params,
    Map<dynamic, dynamic> inputResponses,
  ) {
    final custom = mrtrApplyResponses;
    if (custom != null) {
      custom(method, params, inputResponses);
      return;
    }
    if (method != 'tools/call') return;
    final arguments = params['arguments'];
    if (arguments is! Map) return;
    inputResponses.forEach((key, value) {
      if (key is! String || value is! Map) return;
      final content = value['content'];
      if (content is! Map) return;
      // Kunci isi ElicitResult memakai nama properti requestedSchema (mis.
      // `name`), bukan serverAssignedKey (mis. `arg-name`).
      final target = content.containsKey(key)
          ? key
          : (content.length == 1 ? content.keys.first : null);
      if (target != null) arguments[target] = content[target];
    });
  }

  /// Tandai state MRTR: payload base64url `{v,m,h,e,p}` + signature
  /// HMAC-SHA256 (dipisah `.`). `h` = digest parameter salient (tanpa
  /// requestState/inputResponses) sehingga retry wajib echo request asli.
  String _sealMrtrState(String method, Map<String, dynamic> params) {
    final payload = {
      'v': 1,
      'm': method,
      'h': _mrtrParamsDigest(params),
      'e': DateTime.now().toUtc().add(mrtrTtl).millisecondsSinceEpoch,
      'p': _mrtrPrincipal(),
    };
    final body = base64Url
        .encode(utf8.encode(jsonEncode(payload)))
        .replaceAll('=', '');
    final sig = base64Url
        .encode(hmacSha256(utf8.encode(body), _effectiveMrtrKey))
        .replaceAll('=', '');
    return '$body.$sig';
  }

  /// Verifikasi state MRTR (constant-time, fail-closed): signature, method,
  /// expiry, digest params, dan principal semuanya wajib cocok.
  Map<String, dynamic>? _unsealMrtrState(
    String state,
    String method,
    Map<String, dynamic> params,
  ) {
    final parts = state.split('.');
    if (parts.length != 2 || parts[0].isEmpty || parts[1].isEmpty) return null;
    final expected = base64Url
        .encode(hmacSha256(utf8.encode(parts[0]), _effectiveMrtrKey))
        .replaceAll('=', '');
    if (!constantTimeBytesEquals(
      utf8.encode(expected),
      utf8.encode(parts[1]),
    )) {
      // best-effort: signature tidak valid = state ditolak senyap agar
      // kegagalan HMAC tidak bocor ke stdout/log produksi.
      return null;
    }
    final dynamic payload;
    try {
      final padded = base64Url.decode(_padBase64Url(parts[0]));
      payload = jsonDecode(utf8.decode(padded));
    } catch (_) {
      return null; // best-effort: payload tidak decode-able = state invalid
    }
    if (payload is! Map) return null;
    if (payload['m'] != method) return null;
    final exp = payload['e'];
    if (exp is! int ||
        DateTime.fromMillisecondsSinceEpoch(exp, isUtc: true)
            .isBefore(DateTime.now().toUtc())) {
      return null;
    }
    if (payload['h'] != _mrtrParamsDigest(params)) return null;
    if (payload['p'] != _mrtrPrincipal()) return null;
    return Map<String, dynamic>.from(payload);
  }

  /// Tambahkan kembali padding `=` yang dibuang saat seal (decoder Dart
  /// menuntut panjang kelipatan empat).
  static String _padBase64Url(String s) => s + ('=' * ((4 - s.length % 4) % 4));

  /// Digest parameter salient: JSON kanonik dari params tanpa
  /// `requestState`/`inputResponses` (yang dua itu memang yang berubah
  /// antar putaran).
  String _mrtrParamsDigest(Map<String, dynamic> params) {
    final stripped = Map.of(params)
      ..remove('requestState')
      ..remove('inputResponses');
    return sha256
        .convert(utf8.encode(canonicalJsonForDigest(stripped)))
        .toString();
  }

  /// Principal pengikat state: sha256 token auth, atau `'anon'` bila server
  /// tanpa token (state tidak boleh dipakai ulang lintas principal).
  String _mrtrPrincipal() {
    final token = authToken;
    if (token == null || token.isEmpty) return 'anon';
    return sha256.convert(utf8.encode(token)).toString();
  }

  // --- SEP-414 trace propagation ---------------------------------------

  Map<String, String> _extractMessageTrace(Map<String, dynamic> m) {
    final params = m['params'];
    if (params is! Map) return const {};
    final meta = params['_meta'];
    return mcpExtractTraceContext(meta is Map ? meta : null);
  }

  void _attachTraceToResponse(
    Map<String, dynamic> resp,
    Map<String, String> trace,
  ) {
    final result = resp['result'];
    if (result is! Map) return;
    final map = result is Map<String, dynamic>
        ? result
        : Map<String, dynamic>.from(result);
    attachTraceContext(map, trace);
    resp['result'] = map;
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
