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
}

/// MCP Streamable HTTP server transport (R — gap docs/23 §5.2).
///
/// Mengekspos [McpAgent] (tool `tiko_chat`, `tiko_cancel`, `tiko_tools`,
/// `tiko_sessions`, `tiko_status`) melalui HTTP POST JSON-RPC, sehingga AI
/// agent lain dapat mengendalikan Tiko tanpa spawn subprocess stdio.
///
/// Perilaku (MCP "Streamable HTTP", protocolVersion 2025-03-26+):
/// - `POST {path}`: satu pesan JSON-RPC (objek). Respons `application/json`.
///   Notifikasi (tanpa `id`) dijawab `202 Accepted` tanpa body.
/// - `initialize`: respons memuat header `Mcp-Session-Id`; request berikutnya
///   wajib menyertakan id sesi itu (400 bila hilang, 404 bila tidak dikenal) —
///   fail-closed.
/// - `DELETE {path}`: mengakhiri sesi → 204.
/// - `GET {path}`: server-initiated SSE stream tidak didukung → 405 (diizinkan
///   spesifikasi bila server tidak menawarkan aliran server-initiated).
/// - Batch (array JSON-RPC) pada 2025-03-26: didukung, respons array.
///
/// Bila [authToken] diisi, semua request wajib `Authorization: Bearer <token>`
/// (401 lainnya). Server default bind `127.0.0.1` — jangan diekspos publik
/// tanpa token.
class McpHttpServer {
  McpHttpServer({
    required this.agent,
    this.host = '127.0.0.1',
    this.port = 0,
    this.path = '/mcp',
    this.authToken,
    this.maxSessions = 64,
    this.sessionIdleTimeout = const Duration(minutes: 30),
    this.maxBodyBytes = 1 << 20,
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

  final Map<String, _HttpMcpSession> _sessions;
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
    _sessions.clear();
    await agent.stop();
  }

  int _activeSessions() => _sessions.length;

  void _touch(_HttpMcpSession s) => s.lastSeen = DateTime.now();

  void _reapExpired() {
    final now = DateTime.now();
    _sessions.removeWhere(
      (_, s) => now.difference(s.lastSeen) > sessionIdleTimeout,
    );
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
          // Server-initiated SSE stream tidak didukung; spesifikasi
          // Streamable HTTP mengizinkan 405 untuk kasus ini.
          req.response.statusCode = HttpStatus.methodNotAllowed;
          req.response.headers.set(HttpHeaders.allowHeader, 'POST, DELETE');
          await req.response.close();
          return;
        default:
          req.response.statusCode = HttpStatus.methodNotAllowed;
          req.response.headers.set(HttpHeaders.allowHeader, 'POST, DELETE');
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
