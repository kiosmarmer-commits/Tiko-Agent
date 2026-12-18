import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' as io;

import 'ssrf.dart';
import 'a2a_card_signing.dart';

/// Satu extension A2A yang didukung server (A2A v1.0 kolom `extensions` di
/// Agent Card). Extension dengan `required: true` ditagih fail-closed:
/// klien wajib mendeklarasikannya via header `A2A-Extensions`.
class A2aExtension {
  const A2aExtension({
    required this.uri,
    this.description = '',
    this.required = false,
  });

  final String uri;
  final String description;
  final bool required;

  Map<String, dynamic> toJson() => {
    'uri': uri,
    if (description.isNotEmpty) 'description': description,
    if (required) 'required': true,
  };
}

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
///   [`status-update` progres fine-grained bila [A2aHttpServer
///   .fineGrainedHandler] dipakai] → `artifact-update` (hasil final) →
///   `completed`/`failed`.
/// - Push notifications: bila params membawa `configuration.pushNotification`
///   (fallback `metadata.pushNotificationConfig`, bentuk `{url, token?}`),
///   server POST JSON `{taskId, state, text}` ke callback URL tersebut
///   (best-effort, SSRF-guarded, timeout 10s; kegagalan dicatat di task
///   `push`, tidak pernah menggagalkan hasil).
/// - `POST /` JSON-RPC `tasks/get` — status task (termasuk state `working`
///   saat handler masih berjalan).
/// - `POST /` JSON-RPC `tasks/list` (spec §3.1.4) — daftar task tersimpan,
///   terurut `status.timestamp` terbaru dulu; filter `contextId`/`status`,
///   paginasi cursor `pageToken` + `pageSize` (1-100, default 50); respons
///   wajib memuat `nextPageToken` (string kosong saat habis), `pageSize`,
///   dan `totalSize`; artifacts dihilangkan kecuali `includeArtifacts: true`.
/// - `POST /` JSON-RPC `tasks/cancel` (spec §3.1.5) — batalkan task
///   in-flight (state `canceled`); task terminal → `-32002`
///   TaskNotCancelable; task tak dikenal → `-32001` TaskNotFound.
///   Catatan jujur: handler yang kalah race pembatalan tetap berjalan di
///   background sampai selesai/timeout; hasilnya dibuang (tidak tersimpan).
/// - `POST /` JSON-RPC `tasks/resubscribe` (spec §3.1.6) — sambung ulang ke
///   aliran SSE task yang sedang berjalan; event pertama wajib berupa
///   objek Task (state terkini), lalu event status sampai state terminal.
///   Hanya untuk task yang dibuat via `message/stream`; task non-streaming
///   atau terminal → `-32004` UnsupportedOperation.
/// - Header `A2A-Version`: tidak ada/kosong → permissif (asumsi klien 0.3
///   per spec); diisi dengan major ≠ 1 → `-32600` (JSON-RPC) atau `400
///   FAILED_PRECONDITION` / `VERSION_NOT_SUPPORTED` (REST).
/// - Binding HTTP+JSON/REST (A2A v1.0, routes tanpa prefix `/v1`):
///   `POST /message:send`, `POST /message:stream` (SSE), `GET /tasks`
///   (query: `contextId`, `status`, `pageSize`, `pageToken`,
///   `statusTimestampAfter`, `includeArtifacts`), `GET /tasks/{id}`,
///   `POST /tasks/{id}:cancel`, `POST /tasks/{id}:subscribe` (SSE), dan
///   CRUD push notification config (`POST|GET
///   /tasks/{taskId}/pushNotificationConfigs`, `GET|DELETE
///   /tasks/{taskId}/pushNotificationConfigs/{id}`). Content-Type request
///   `application/a2a+json` (menerima `application/json`); respons REST
///   `application/a2a+json`; error REST berbentuk google.rpc.Status
///   (`{error: {code, status, message, details: [ErrorInfo]}}`). Push
///   notification config yang didaftar via CRUD ikut dibakar saat task
///   berubah state. Catatan jujur: tenant prefix `/{tenant}/...` belum
///   didukung.
/// - Extensions (A2A v1.0): kolom `extensions` di Agent Card dari
///   [A2aHttpServer.supportedExtensions]; extension `required: true`
///   ditagih fail-closed — klien wajib mendeklarasikannya via header
///   `A2A-Extensions`, jika tidak → `-32008` ExtensionSupportRequired
///   (JSON-RPC) / `400 FAILED_PRECONDITION` (REST). URI yang di-request
///   tapi tidak didukung diabaikan (spec-compliant). Kartu juga
///   mendeklarasikan `supportedInterfaces` (JSONRPC + HTTP+JSON).
/// - **Belum** didukung: multi-turn artifacts, authentication schemes
///   selain bearer token statis, binding gRPC, tenant prefix REST.
///
/// Fail-closed:
/// - Default bind `127.0.0.1` — jangan diekspos publik tanpa token.
/// - Bila [authToken] diisi, semua request wajib
///   `Authorization: Bearer <token>` (401 lainnya).
/// - Body dibatasi [maxBodyBytes]; payload non-JSON → `-32700`; method tak
///   dikenal → `-32601`; handler gagal → task state `failed` (bukan crash).

typedef A2aProgressEmit = void Function(Map<String, dynamic> data);

/// Sink progres fine-grained untuk satu task A2A.
///
/// Handler fine-grained memanggil [toolStart]/[textDelta]/[phase] kapan pun
/// selama turn berjalan; server memancarkan event SSE `status-update` state
/// `working` dengan message parts `kind: data`. Delta teks di-buffer (≥120
/// karakter atau saat flush) supaya kecil kemungkinan membanjiri klien;
/// event tool/fase dikirim seketika. Tulis bersifat sinkron FIFO tanpa
/// await flush — kegagalan jaringan tidak pernah menggagalkan handler.
class A2aProgressSink {
  A2aProgressSink({required A2aProgressEmit emit}) : _emit = emit;

  final A2aProgressEmit _emit;
  final StringBuffer _textBuffer = StringBuffer();
  int _buffered = 0;
  static const int _flushThreshold = 120;

  void toolStart(String toolName) =>
      _emit({'progress': 'tool_start', 'tool': toolName});

  void phase(String label) => _emit({'progress': 'phase', 'label': label});

  void textDelta(String delta) {
    _textBuffer.write(delta);
    _buffered += delta.length;
    if (_buffered >= _flushThreshold) flush();
  }

  /// Kirim sisa delta teks yang belum melewati ambang buffer. Dipanggil
  /// server sebelum event terminal/artifact supaya teks tidak hilang.
  void flush() {
    if (_buffered == 0) return;
    final text = _textBuffer.toString();
    _textBuffer.clear();
    _buffered = 0;
    _emit({'progress': 'text', 'text': text});
  }
}

class A2aHttpServer {
  A2aHttpServer({
    this.handler,
    this.fineGrainedHandler,
    this.agentName = 'tiko-agent',
    this.agentDescription = 'Tiko-Agent — autonomous agent (A2A-compatible)',
    this.host = '127.0.0.1',
    this.port = 0,
    this.authToken,
    this.cardSigningKey,
    this.maxBodyBytes = 1 << 20,
    this.requestTimeout = const Duration(seconds: 120),
    this.maxStoredTasks = 256,
    this.supportedExtensions = const <A2aExtension>[],
    SsrfGuard? ssrf,
    http.Client? pushClient,
  }) : assert(
         handler != null || fineGrainedHandler != null,
         'handler atau fineGrainedHandler wajib diisi',
       ),
       _ssrf = ssrf ?? SsrfGuard(),
       _pushClient = pushClient ?? io.IOClient();

  /// Menjalankan satu task: teks masuk → jawaban teks final.
  ///
  /// Bila [fineGrainedHandler] diisi, field ini diabaikan.
  final Future<String> Function(String text, {String? taskId})? handler;

  /// Handler fine-grained (opsional): menerima [A2aProgressSink] untuk
  /// memancarkan progres real-time selama turn berjalan (tool start, delta
  /// teks, fase). Event dikirim via SSE `message/stream` sebagai
  /// `status-update` state `working` dengan message parts `kind: data`, dan
  /// terekam di replay `tasks/resubscribe`. Path non-streaming menerima
  /// sink null → handler wajib toleran terhadap progres yang tak terkirim.
  final Future<String> Function(
    String text, {
    String? taskId,
    A2aProgressSink? progress,
  })?
  fineGrainedHandler;

  final String agentName;
  final String agentDescription;
  final String host;
  final int port;
  final String? authToken;

  /// Kunci HMAC untuk signing Agent Card (JWS HS256). Disuplai dari env
  /// `TIKO_A2A_CARD_KEY`; kosong/null → kartu tanpa signature (fail-closed:
  /// sidecar `.jws` menjawab 404, tidak ada signature tertanam).
  final String? cardSigningKey;
  final int maxBodyBytes;
  final Duration requestTimeout;
  final int maxStoredTasks;

  /// Extension A2A yang didukung server (A2A v1.0 `extensions` di Agent
  /// Card). Extension `required: true` ditagih fail-closed via header
  /// `A2A-Extensions` (lihat doc class).
  final List<A2aExtension> supportedExtensions;

  final SsrfGuard _ssrf;
  final http.Client _pushClient;

  HttpServer? _server;
  final Map<String, Map<String, dynamic>> _tasks = {};

  /// Push notification config yang didaftar via CRUD REST:
  /// `{taskId: {configId: config}}`.
  final Map<String, Map<String, Map<String, dynamic>>> _pushConfigs = {};
  final Map<String, Completer<void>> _activeCancels = {};
  final Map<String, StreamController<Map<String, dynamic>>> _inflightEvents =
      {};
  final Random _random = Random.secure();

  static const int _errTaskNotFound = -32001;
  static const int _errTaskNotCancelable = -32002;
  static const int _errUnsupportedOperation = -32004;
  static const int _errExtensionSupportRequired = -32008;
  static const String _canceledSentinel = 'a2a-cancel';
  static const Set<String> _terminalStates = {
    'completed',
    'failed',
    'canceled',
    'rejected',
  };

  int? get boundPort => _server?.port;
  bool get isServing => _server != null;

  /// Agent Card A2A (discovery via `/.well-known/agent-card.json`). Bila
  /// [cardSigningKey] diisi, kartu memuat kolom `signatures` (JWS HS256
  /// detached: payload = kartu tanpa kolom `signatures`).
  Map<String, dynamic> agentCard(String boundHost) {
    final base = 'http://$boundHost:${_server?.port ?? port}/';
    final card = <String, dynamic>{
      'name': agentName,
      'description': agentDescription,
      'protocolVersion': '1.0',
      'preferredTransport': 'JSONRPC',
      'url': base,
      'supportedInterfaces': [
        {'protocolBinding': 'JSONRPC', 'url': base},
        {'protocolBinding': 'HTTP+JSON', 'url': base},
      ],
      if (supportedExtensions.isNotEmpty)
        'extensions': [for (final e in supportedExtensions) e.toJson()],
      'version': '1.0.0',
      'capabilities': {'streaming': true, 'pushNotifications': true},
      'defaultInputModes': ['text/plain'],
      'defaultOutputModes': ['text/plain'],
      'provider': {
        'organization': 'Tiko-Agent',
        'url': 'https://github.com/kiosmarmer-commits/Tiko-Agent',
      },
    };
    final key = cardSigningKey;
    if (key == null || key.isEmpty) return card;
    final protected = base64Url
        .encode(utf8.encode(a2aCardJwsHeader))
        .replaceAll('=', '');
    final signature = base64Url
        .encode(
          hmacSha256(utf8.encode(agentCardSigningInput(card, protected)), key),
        )
        .replaceAll('=', '');
    card['signatures'] = [
      {'protected': protected, 'signature': signature},
    ];
    return card;
  }

  Future<void> serve() async {
    final server = await HttpServer.bind(host, port);
    _server = server;
    server.listen(
      (request) => unawaited(_handle(request)),
      onError:
          (
            Object _,
          ) {}, // best-effort: klien putus koneksi tidak boleh menjatuhkan server
    );
  }

  Future<void> close() async {
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  /// Perbandingan token constant-time (pola B-03 api_server): length check
  /// + XOR per code unit, supaya timing tidak membocorkan token.
  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<void> _handle(HttpRequest request) async {
    try {
      if (authToken != null && authToken!.isNotEmpty) {
        final auth = request.headers.value('authorization') ?? '';
        if (!_constantTimeEquals(auth, 'Bearer $authToken')) {
          await _respond(request, HttpStatus.unauthorized, {
            'error': 'unauthorized',
          });
          return;
        }
      }

      final versionError = _a2aVersionError(request);
      if (versionError != null) {
        if (_isRestPath(request.uri.path)) {
          await _respondRestError(
            request,
            HttpStatus.badRequest,
            'FAILED_PRECONDITION',
            'VERSION_NOT_SUPPORTED',
            'A2A-Version tidak didukung: '
                '${request.headers.value('a2a-version')?.trim() ?? ''} '
                '(server: 1.0)',
          );
        } else {
          await _respond(request, HttpStatus.badRequest, versionError);
        }
        return;
      }

      // Extension wajib ditagih fail-closed di semua operasi (A2A v1.0):
      // klien wajib mendeklarasikannya via header `A2A-Extensions`.
      final extError = _extensionEnforcementError(request);
      if (extError != null) {
        if (_isRestPath(request.uri.path)) {
          await _respondRestError(
            request,
            HttpStatus.badRequest,
            'FAILED_PRECONDITION',
            'EXTENSION_SUPPORT_REQUIRED',
            extError,
          );
        } else {
          await _respondJsonRpc(
            request,
            null,
            _rpcError(_errExtensionSupportRequired, extError),
          );
        }
        return;
      }

      if (request.method == 'GET' &&
          (request.uri.path == '/.well-known/agent-card.json' ||
              request.uri.path == '/.well-known/agent.json')) {
        await _respond(
          request,
          HttpStatus.ok,
          agentCard(request.headers.host ?? host),
        );
        return;
      }

      if (request.method == 'GET' &&
          request.uri.path == '/.well-known/agent-card.jws') {
        final key = cardSigningKey;
        if (key == null || key.isEmpty) {
          await _respond(request, HttpStatus.notFound, {
            'error': 'card signing tidak dikonfigurasi (TIKO_A2A_CARD_KEY)',
          });
          return;
        }
        final jws = signAgentCardJws(
          agentCard(request.headers.host ?? host),
          key,
        );
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.set(
          HttpHeaders.contentTypeHeader,
          'application/jose; charset=utf-8',
        );
        request.response.write(jws);
        await request.response.close();
        return;
      }

      // Binding HTTP+JSON/REST (A2A v1.0): routes tanpa prefix `/v1` —
      // lihat doc class.
      if (_isRestPath(request.uri.path)) {
        await _handleRest(request);
        return;
      }

      if (request.method != 'POST') {
        await _respond(request, HttpStatus.methodNotAllowed, {
          'error': 'method not allowed',
        });
        return;
      }

      final body = await _readBody(request);
      if (body == null) {
        await _respond(request, HttpStatus.requestEntityTooLarge, {
          'error': 'body terlalu besar',
        });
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
        await _respondJsonRpc(
          request,
          null,
          _rpcError(-32700, 'Parse error: body bukan JSON valid'),
        );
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
        case 'tasks/list':
          await _tasksList(request, id, decoded);
          return;
        case 'tasks/cancel':
          await _tasksCancel(request, id, decoded);
          return;
        case 'tasks/resubscribe':
          await _tasksResubscribe(request, id, decoded);
          return;
        default:
          await _respondJsonRpc(
            request,
            id,
            _rpcError(-32601, 'Method tidak dikenal: $method'),
          );
      }
    } catch (_) {
      // best-effort: satu request bermasalah tidak boleh menjatuhkan server
      try {
        await _respond(request, HttpStatus.internalServerError, {
          'error': 'internal error',
        });
      } catch (_) {} // best-effort: klien mungkin sudah putus
    }
  }

  /// Parse request `message/send` (JSON-RPC `params` maupun REST body):
  /// gabung teks dari `message.parts` kind:text, ambil/isi `taskId`,
  /// `contextId`, dan konfigurasi push. Return null bila tidak valid.
  ({
    String text,
    String taskId,
    String? contextId,
    ({String url, String? token})? push,
  })?
  _parseSendMessage(Object? params) {
    if (params is! Map) return null;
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
    if (text.isEmpty) return null;
    final taskId = (message['taskId']?.toString().isNotEmpty ?? false)
        ? message['taskId'].toString()
        : _newId('task');
    return (
      text: text,
      taskId: taskId,
      contextId: message['contextId']?.toString(),
      push: _extractPushConfig(params),
    );
  }

  /// Core eksekusi `message/send` yang dipakai binding JSON-RPC maupun
  /// REST: simpan task `working`, jalankan handler sambil racing
  /// pembatalan, simpan state final, dan bakar push notification.
  Future<({String state, String output})> _runSendJob({
    required String text,
    required String taskId,
    required String? contextId,
    required ({String url, String? token})? push,
  }) async {
    _storeWorkingTask(taskId, contextId);
    final cancel = Completer<void>();
    _activeCancels[taskId] = cancel;

    String output;
    try {
      final result = await _runWithCancel(text, taskId, cancel);
      if (result == null) {
        const note = 'dibatalkan via tasks/cancel';
        _storeTask(taskId, 'canceled', note, contextId: contextId);
        await _firePush(push, taskId, 'canceled', note);
        return (state: 'canceled', output: note);
      }
      output = result;
    } on TimeoutException {
      final note = 'timeout setelah ${requestTimeout.inSeconds}s';
      _storeTask(taskId, 'failed', note);
      await _firePush(push, taskId, 'failed', note);
      return (state: 'failed', output: note);
    } catch (e) {
      final note = 'handler gagal: $e';
      _storeTask(taskId, 'failed', note);
      await _firePush(push, taskId, 'failed', note);
      return (state: 'failed', output: note);
    }

    _storeTask(taskId, 'completed', output);
    await _firePush(push, taskId, 'completed', output);
    return (state: 'completed', output: output);
  }

  Future<void> _messageSend(
    HttpRequest request,
    Object? id,
    Map<String, dynamic> decoded,
  ) async {
    final params = decoded['params'];
    if (params is! Map) {
      await _respondJsonRpc(
        request,
        id,
        _rpcError(-32602, 'params wajib objek'),
      );
      return;
    }
    final parsed = _parseSendMessage(params);
    if (parsed == null) {
      await _respondJsonRpc(
        request,
        id,
        _rpcError(-32602, 'message.parts wajib memuat kind:text non-kosong'),
      );
      return;
    }
    final job = await _runSendJob(
      text: parsed.text,
      taskId: parsed.taskId,
      contextId: parsed.contextId,
      push: parsed.push,
    );
    await _respondTask(request, id, parsed.taskId, job.state, job.output);
  }

  /// `message/stream` — versi streaming `message/send` via SSE (A2A v1.0).
  ///
  /// Granularitas: event status submitted → working → (progres fine-grained
  /// dari [A2aProgressSink] bila [fineGrainedHandler] dipakai: tool_start,
  /// delta teks ter-buffer, fase) → artifact (hasil final) → completed/
  /// failed. Framing protokol benar (JSON-RPC response per event `data:`);
  /// wajib header `Accept: text/event-stream` (fail-closed, sesuai spec).
  Future<void> _messageStream(
    HttpRequest request,
    Object? id,
    Map<String, dynamic> decoded,
  ) async {
    final acceptsSse = (request.headers.value('accept') ?? '').contains(
      'text/event-stream',
    );
    if (!acceptsSse) {
      await _respondJsonRpc(
        request,
        id,
        _rpcError(
          -32602,
          "message/stream wajib header Accept: text/event-stream",
        ),
      );
      return;
    }
    final params = decoded['params'];
    if (params is! Map) {
      await _respondJsonRpc(
        request,
        id,
        _rpcError(-32602, 'params wajib objek'),
      );
      return;
    }
    final parsed = _parseSendMessage(params);
    if (parsed == null) {
      await _respondJsonRpc(
        request,
        id,
        _rpcError(-32602, 'message.parts wajib memuat kind:text non-kosong'),
      );
      return;
    }
    await _streamTask(
      request,
      jsonRpc: true,
      id: id,
      text: parsed.text,
      taskId: parsed.taskId,
      contextId: parsed.contextId,
      push: parsed.push,
    );
  }

  /// Core streaming yang dipakai binding JSON-RPC (`message/stream`) maupun
  /// REST (`message:stream`): sama-sama SSE, beda hanya framing — JSON-RPC
  /// membungkus setiap StreamResponse dalam envelope response, REST mengirim
  /// objek StreamResponse mentah per `data:`.
  Future<void> _streamTask(
    HttpRequest request, {
    required bool jsonRpc,
    Object? id,
    required String text,
    required String taskId,
    required String? contextId,
    required ({String url, String? token})? push,
  }) async {
    _storeWorkingTask(taskId, contextId);
    final cancel = Completer<void>();
    _activeCancels[taskId] = cancel;
    final events = StreamController<Map<String, dynamic>>();
    _inflightEvents[taskId] = events;

    final response = request.response;
    try {
      response.statusCode = HttpStatus.ok;
      response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      response.bufferOutput = false;

      Future<void> emit(Map<String, dynamic> result) async {
        if (!events.isClosed) events.add(result);
        final payload = jsonRpc
            ? {'jsonrpc': '2.0', if (id != null) 'id': id, 'result': result}
            : result;
        response.write('data: ${jsonEncode(payload)}\n\n');
        await response.flush();
      }

      // Progres fine-grained: tulis sinkron FIFO TANPA await flush sendiri
      // (flush konkuren pada HttpResponse yang sama bisa menggantung; yang
      // men-flag data keluar adalah `await emit(...)` alur utama, dan
      // bufferOutput=false langsung mengalirkan tiap tulisan).
      void emitProgress(Map<String, dynamic> data) {
        if (events.isClosed) return;
        final result = {
          'taskId': taskId,
          'kind': 'status-update',
          'status': {
            'state': 'working',
            'timestamp': DateTime.now().toUtc().toIso8601String(),
            'message': {
              'role': 'agent',
              'parts': [
                {'kind': 'data', 'data': data},
              ],
            },
          },
        };
        if (!events.isClosed) events.add(result);
        final payload = jsonRpc
            ? {'jsonrpc': '2.0', if (id != null) 'id': id, 'result': result}
            : result;
        try {
          response.write('data: ${jsonEncode(payload)}\n\n');
        } catch (_) {
          // best-effort: klien bisa saja sudah putus
        }
      }

      final progress = A2aProgressSink(emit: emitProgress);

      await emit({
        'taskId': taskId,
        'kind': 'status-update',
        'status': {'state': 'submitted'},
      });
      await emit({
        'taskId': taskId,
        'kind': 'status-update',
        'status': {'state': 'working'},
      });

      String output;
      var failed = false;
      var canceled = false;
      try {
        final result = await _runWithCancel(
          text,
          taskId,
          cancel,
          progress: progress,
        );
        if (result == null) {
          canceled = true;
          output = 'dibatalkan via tasks/cancel';
        } else {
          output = result;
        }
      } on TimeoutException {
        failed = true;
        output = 'timeout setelah ${requestTimeout.inSeconds}s';
      } catch (e) {
        failed = true;
        output = 'handler gagal: $e';
      }

      progress.flush();

      if (!failed && !canceled) {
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
        });
      }
      final terminalState = failed
          ? 'failed'
          : (canceled ? 'canceled' : 'completed');
      await emit({
        'taskId': taskId,
        'kind': 'status-update',
        'status': {'state': terminalState},
      });
      await response.close();

      _storeTask(taskId, terminalState, output, contextId: contextId);
      await events.close();
      _inflightEvents.remove(taskId);
      await _firePush(push, taskId, terminalState, output);
    } catch (_) {
      try {
        await response.close();
      } catch (_) {} // best-effort: klien bisa saja sudah putus
      if (!events.isClosed) {
        _storeTask(
          taskId,
          'failed',
          'koneksi klien terputus',
          contextId: contextId,
        );
        await events.close();
      }
      _inflightEvents.remove(taskId);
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
      config =
          Map<String, dynamic>.from(configuration)['pushNotification'] as Map?;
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

  /// Kirim push notification (best-effort): ke config inline dari params
  /// DAN semua config yang didaftar via CRUD REST
  /// (`/tasks/{taskId}/pushNotificationConfigs`). POST JSON
  /// `{taskId, state, text}`. SSRF-guarded, tanpa redirect, timeout 10s;
  /// kegagalan dicatat di task, tidak pernah menggagalkan hasil.
  Future<void> _firePush(
    ({String url, String? token})? push,
    String taskId,
    String state,
    String text,
  ) async {
    if (push != null) {
      _tasks[taskId]?['push'] = await _postPush(
        push.url,
        push.token,
        taskId,
        state,
        text,
      );
    }
    final stored = _pushConfigs[taskId];
    if (stored == null) return;
    for (final config in stored.values) {
      final url = config['url']?.toString() ?? '';
      if (url.isEmpty) continue;
      final token = config['token']?.toString();
      await _postPush(
        url,
        (token?.isEmpty ?? true) ? null : token,
        taskId,
        state,
        text,
      );
    }
  }

  /// POST satu push notification; return status singkat untuk record task.
  Future<String> _postPush(
    String url,
    String? token,
    String taskId,
    String state,
    String text,
  ) async {
    final ssrfError = await _ssrf.checkUrl(url);
    if (ssrfError != null) return 'blocked: $ssrfError';
    try {
      final request = http.Request('POST', Uri.parse(url))
        ..followRedirects = false
        ..maxRedirects = 0
        ..headers['content-type'] = 'application/json'
        ..headers['accept'] = 'application/json'
        ..body = jsonEncode({
          'taskId': taskId,
          'state': state,
          'text': text.length > 20000 ? text.substring(0, 20000) : text,
        });
      if (token != null) {
        request.headers['authorization'] = 'Bearer $token';
      }
      final response = await http.Response.fromStream(
        await _pushClient.send(request).timeout(const Duration(seconds: 10)),
      );
      return (response.statusCode >= 200 && response.statusCode < 300)
          ? 'sent'
          : 'failed: HTTP ${response.statusCode}';
    } catch (e) {
      return 'failed: $e';
    }
  }

  /// Validasi header `A2A-Version` (A2A v1.0): tidak ada/kosong → permissif
  /// (asumsi klien 0.3 per spec); ada dan major ≠ 1 → error -32600.
  Map<String, dynamic>? _a2aVersionError(HttpRequest request) {
    final raw = request.headers.value('a2a-version')?.trim() ?? '';
    if (raw.isEmpty) return null;
    final match = RegExp(r'^(\d+)(?:\.(\d+))?$').firstMatch(raw);
    if (match == null || match.group(1) != '1') {
      return _rpcError(
        -32600,
        'A2A-Version tidak didukung: $raw (server: 1.0)',
      );
    }
    return null;
  }

  /// Jalankan [handler] sambil racing dengan completer pembatalan.
  /// Return `null` = dibatalkan via `tasks/cancel`; handler yang kalah race
  /// tetap berjalan di background dan hasilnya dibuang (jujur: tidak ada
  /// pemutaran paksa isolate di Dart tanpa biaya tambahan).
  Future<String?> _runWithCancel(
    String text,
    String taskId,
    Completer<void> cancel, {
    A2aProgressSink? progress,
  }) async {
    final fine = fineGrainedHandler;
    final work = () async {
      try {
        if (fine != null) {
          return await fine(
            text,
            taskId: taskId,
            progress: progress,
          ).timeout(requestTimeout);
        }
        return await handler!(text, taskId: taskId).timeout(requestTimeout);
      } finally {
        _activeCancels.remove(taskId);
      }
    }();
    final winner = await Future.any<Object>([
      work.then<Object>((result) => result),
      cancel.future.then<Object>((_) => _canceledSentinel),
    ]);
    if (identical(winner, _canceledSentinel)) {
      // best-effort: handler yang kalah race dibuang hasilnya
      unawaited(work.then<void>((_) {}, onError: (Object _) {}));
      return null;
    }
    return winner as String;
  }

  /// `tasks/list` (A2A v1.0 §3.1.4) — daftar task tersimpan, terurut
  /// `status.timestamp` terbaru dulu (tie-break id desc), filter
  /// `contextId`/`status`, paginasi cursor `pageToken` + `pageSize` (1-100,
  /// default 50). Respons wajib memuat `nextPageToken` (string kosong saat
  /// habis), `pageSize`, dan `totalSize`; artifacts dihilangkan kecuali
  /// `includeArtifacts: true`.
  Future<void> _tasksList(
    HttpRequest request,
    Object? id,
    Map<String, dynamic> decoded,
  ) async {
    final params = decoded['params'];
    if (params != null && params is! Map) {
      await _respondJsonRpc(
        request,
        id,
        _rpcError(-32602, 'params wajib objek'),
      );
      return;
    }
    final p = Map<String, dynamic>.from(params as Map? ?? {});

    var pageSize = 50;
    if (p['pageSize'] is int) pageSize = (p['pageSize'] as int).clamp(1, 100);

    final pageToken = p['pageToken']?.toString() ?? '';
    final page = _computeTaskPage(
      contextId: p['contextId']?.toString(),
      status: p['status']?.toString(),
      includeArtifacts: p['includeArtifacts'] == true,
      pageSize: pageSize,
      pageToken: pageToken,
    );
    if (page == null) {
      await _respondJsonRpc(
        request,
        id,
        _rpcError(-32602, 'pageToken tidak valid: $pageToken'),
      );
      return;
    }
    await _respondJsonRpc(request, id, {'result': page});
  }

  /// Hitung satu halaman `tasks/list` — dipakai binding JSON-RPC maupun
  /// REST (query `GET /tasks`). Return null bila `pageToken` atau
  /// `statusTimestampAfter` tidak valid.
  Map<String, dynamic>? _computeTaskPage({
    String? contextId,
    String? status,
    required bool includeArtifacts,
    required int pageSize,
    required String pageToken,
    String? statusTimestampAfter,
  }) {
    var offset = 0;
    if (pageToken.isNotEmpty) {
      final parsed = int.tryParse(pageToken);
      if (parsed == null || parsed < 0) return null;
      offset = parsed;
    }
    DateTime? after;
    final afterRaw = statusTimestampAfter;
    if (afterRaw != null && afterRaw.isNotEmpty) {
      after = DateTime.tryParse(afterRaw);
      if (after == null) return null;
    }

    final all =
        _tasks.values
            .where(
              (t) =>
                  contextId == null || t['contextId']?.toString() == contextId,
            )
            .where(
              (t) =>
                  status == null ||
                  ((t['status'] as Map?)?['state']?.toString() == status),
            )
            .where((t) {
              if (after == null) return true;
              final ts = DateTime.tryParse(_taskTimestamp(t));
              return ts != null && ts.isAfter(after);
            })
            .toList()
          ..sort((a, b) {
            final byTime = _taskTimestamp(b).compareTo(_taskTimestamp(a));
            if (byTime != 0) return byTime;
            return (b['id']?.toString() ?? '').compareTo(
              a['id']?.toString() ?? '',
            );
          });

    if (offset > all.length) offset = all.length;
    final end = (offset + pageSize).clamp(offset, all.length);
    final page = all.sublist(offset, end).map((t) {
      final copy = Map<String, dynamic>.from(t);
      if (!includeArtifacts) copy.remove('artifacts');
      return copy;
    }).toList();

    return {
      'tasks': page,
      'nextPageToken': end < all.length ? end.toString() : '',
      'pageSize': pageSize,
      'totalSize': all.length,
    };
  }

  /// `tasks/cancel` (A2A v1.0 §3.1.5) — batalkan task in-flight via
  /// completer pembatalan; task terminal → -32002 TaskNotCancelable;
  /// task tak dikenal → -32001 TaskNotFound. State final `canceled` ditulis
  /// oleh jalur eksekusi setelah handler menyerah.
  Future<void> _tasksCancel(
    HttpRequest request,
    Object? id,
    Map<String, dynamic> decoded,
  ) async {
    final params = decoded['params'];
    if (params is! Map) {
      await _respondJsonRpc(
        request,
        id,
        _rpcError(-32602, 'params wajib objek'),
      );
      return;
    }
    final taskId =
        params['id']?.toString() ?? params['taskId']?.toString() ?? '';
    final cancel = _activeCancels.remove(taskId);
    if (cancel != null && !cancel.isCompleted) {
      cancel.complete();
      final task = _tasks[taskId];
      await _respondJsonRpc(request, id, {
        'result': {
          'id': taskId,
          'kind': 'task',
          'contextId': task?['contextId'],
          'status': {'state': 'canceled', 'timestamp': _isoNow()},
        },
      });
      return;
    }
    final task = _tasks[taskId];
    if (task == null) {
      await _respondJsonRpc(
        request,
        id,
        _rpcError(_errTaskNotFound, 'Task tidak dikenal: $taskId'),
      );
      return;
    }
    final state = (task['status'] as Map?)?['state']?.toString() ?? '';
    await _respondJsonRpc(
      request,
      id,
      _rpcError(_errTaskNotCancelable, 'Task sudah terminal: $state'),
    );
  }

  /// `tasks/resubscribe` (A2A v1.0 §3.1.6) — sambung ulang ke aliran SSE
  /// task yang sedang berjalan: event pertama wajib berupa objek Task
  /// (state terkini), lalu event status sampai state terminal. Hanya untuk
  /// task yang dibuat via `message/stream` (satu langganan aktif); task
  /// non-streaming atau terminal → -32004 UnsupportedOperation.
  Future<void> _tasksResubscribe(
    HttpRequest request,
    Object? id,
    Map<String, dynamic> decoded,
  ) async {
    final acceptsSse = (request.headers.value('accept') ?? '').contains(
      'text/event-stream',
    );
    if (!acceptsSse) {
      await _respondJsonRpc(
        request,
        id,
        _rpcError(
          -32602,
          "tasks/resubscribe wajib header Accept: text/event-stream",
        ),
      );
      return;
    }
    final params = decoded['params'];
    if (params is! Map) {
      await _respondJsonRpc(
        request,
        id,
        _rpcError(-32602, 'params wajib objek'),
      );
      return;
    }
    final taskId =
        params['id']?.toString() ?? params['taskId']?.toString() ?? '';
    if (!_tasks.containsKey(taskId)) {
      await _respondJsonRpc(
        request,
        id,
        _rpcError(_errTaskNotFound, 'Task tidak dikenal: $taskId'),
      );
      return;
    }
    final controller = _inflightEvents[taskId];
    if (controller == null || controller.isClosed || controller.hasListener) {
      final state =
          ((_tasks[taskId]?['status']) as Map?)?['state']?.toString() ??
          'tidak dikenal';
      await _respondJsonRpc(
        request,
        id,
        _rpcError(
          _errUnsupportedOperation,
          'Task tidak sedang berjalan (state: $state); gunakan tasks/get',
        ),
      );
      return;
    }
    final response = request.response;
    try {
      response.statusCode = HttpStatus.ok;
      response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      response.bufferOutput = false;

      Future<void> emit(Map<String, dynamic> result) async {
        response.write(
          'data: ${jsonEncode({'jsonrpc': '2.0', if (id != null) 'id': id, 'result': result})}\n\n',
        );
        await response.flush();
      }

      final task = _tasks[taskId];
      if (task != null) await emit(task);

      await for (final ev in controller.stream) {
        await emit(ev);
        final evState = (ev['status'] as Map?)?['state']?.toString() ?? '';
        if (_terminalStates.contains(evState)) break;
      }
      await response.close();
    } catch (_) {
      try {
        await response.close();
      } catch (_) {} // best-effort: klien bisa saja sudah putus
    }
  }

  /// `tasks/get` — status task yang pernah disajikan (termasuk `working`
  /// saat handler masih berjalan).
  Future<void> _tasksGet(
    HttpRequest request,
    Object? id,
    Map<String, dynamic> decoded,
  ) async {
    final params = decoded['params'];
    if (params is! Map) {
      await _respondJsonRpc(
        request,
        id,
        _rpcError(-32602, 'params wajib objek'),
      );
      return;
    }
    final taskId =
        params['id']?.toString() ?? params['taskId']?.toString() ?? '';
    final task = _tasks[taskId];
    if (task == null) {
      await _respondJsonRpc(
        request,
        id,
        _rpcError(-32001, 'Task tidak dikenal: $taskId'),
      );
      return;
    }
    await _respondJsonRpc(request, id, {'result': task});
  }

  /// Simpan record task state `working` saat eksekusi mulai, agar
  /// `tasks/get`/`tasks/list` melihat task in-flight.
  void _storeWorkingTask(String taskId, String? contextId) {
    _tasks[taskId] = {
      'id': taskId,
      'kind': 'task',
      'contextId': contextId ?? _newId('ctx'),
      'status': {'state': 'working', 'timestamp': _isoNow()},
    };
    _evictTasks();
  }

  void _storeTask(
    String taskId,
    String state,
    String text, {
    String? contextId,
  }) {
    final existing = _tasks[taskId];
    _tasks[taskId] = {
      'id': taskId,
      'kind': 'task',
      'contextId': contextId ?? existing?['contextId'] ?? taskId,
      'status': {'state': state, 'timestamp': _isoNow()},
      if (existing != null && existing['push'] != null)
        'push': existing['push'],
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
    _evictTasks();
  }

  void _evictTasks() {
    while (_tasks.length > maxStoredTasks) {
      _tasks.remove(_tasks.keys.first);
    }
  }

  String _taskTimestamp(Map<String, dynamic> task) =>
      ((task['status'] as Map?)?['timestamp'])?.toString() ?? '';

  String _isoNow() => DateTime.now().toUtc().toIso8601String();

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

  // --- Binding HTTP+JSON/REST (A2A v1.0) -------------------------------

  static final RegExp _restMessagePath = RegExp(r'^/message:(send|stream)$');
  static final RegExp _restTasksRoot = RegExp(r'^/tasks$');
  static final RegExp _restTaskItem = RegExp(r'^/tasks/([^/:]+)$');
  static final RegExp _restTaskAction = RegExp(
    r'^/tasks/([^/:]+):(cancel|subscribe)$',
  );
  static final RegExp _restPushCollection = RegExp(
    r'^/tasks/([^/:]+)/pushNotificationConfigs$',
  );
  static final RegExp _restPushItem = RegExp(
    r'^/tasks/([^/:]+)/pushNotificationConfigs/([^/:]+)$',
  );

  /// Path milik binding REST (bukan JSON-RPC `/`).
  bool _isRestPath(String path) {
    return _restMessagePath.hasMatch(path) ||
        _restTasksRoot.hasMatch(path) ||
        _restTaskItem.hasMatch(path) ||
        _restTaskAction.hasMatch(path) ||
        _restPushCollection.hasMatch(path) ||
        _restPushItem.hasMatch(path);
  }

  /// URI extension yang di-request klien via header `A2A-Extensions`
  /// (dipisah koma dan/atau spasi).
  List<String> _requestedExtensions(HttpRequest request) {
    final raw = request.headers.value('a2a-extensions') ?? '';
    return raw
        .split(',')
        .expand((part) => part.split(' '))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  /// Fail-closed per spec: extension `required: true` yang tidak di-request
  /// klien → pesan ExtensionSupportRequired. URI yang di-request tapi tidak
  /// didukung diabaikan (spec-compliant).
  String? _extensionEnforcementError(HttpRequest request) {
    final requested = _requestedExtensions(request).toSet();
    for (final ext in supportedExtensions) {
      if (ext.required && !requested.contains(ext.uri)) {
        return 'Extension wajib "${ext.uri}" tidak dideklarasikan klien '
            'via header A2A-Extensions';
      }
    }
    return null;
  }

  bool _restContentTypeOk(HttpRequest request) {
    final raw = request.headers.value(HttpHeaders.contentTypeHeader) ?? '';
    final media = raw.split(';').first.trim().toLowerCase();
    return media == 'application/a2a+json' || media == 'application/json';
  }

  /// Router REST: routes tanpa prefix `/v1` (lihat doc class).
  Future<void> _handleRest(HttpRequest request) async {
    final path = request.uri.path;
    final method = request.method;

    if (method == 'POST' && path == '/message:send') {
      await _restMessageSend(request);
      return;
    }
    if (method == 'POST' && path == '/message:stream') {
      await _restMessageStream(request);
      return;
    }
    if (method == 'GET' && path == '/tasks') {
      await _restListTasks(request);
      return;
    }
    final action = _restTaskAction.firstMatch(path);
    if (action != null) {
      final taskId = action.group(1)!;
      if (method == 'POST' && action.group(2) == 'cancel') {
        await _restCancelTask(request, taskId);
        return;
      }
      if (method == 'POST' && action.group(2) == 'subscribe') {
        await _restSubscribeTask(request, taskId);
        return;
      }
    }
    final pushCollection = _restPushCollection.firstMatch(path);
    if (pushCollection != null) {
      final taskId = pushCollection.group(1)!;
      if (method == 'POST') {
        await _restCreatePushConfig(request, taskId);
        return;
      }
      if (method == 'GET') {
        await _restListPushConfigs(request, taskId);
        return;
      }
    }
    final pushItem = _restPushItem.firstMatch(path);
    if (pushItem != null) {
      final taskId = pushItem.group(1)!;
      final configId = pushItem.group(2)!;
      if (method == 'GET') {
        await _restGetPushConfig(request, taskId, configId);
        return;
      }
      if (method == 'DELETE') {
        await _restDeletePushConfig(request, taskId, configId);
        return;
      }
    }
    final taskItem = _restTaskItem.firstMatch(path);
    if (taskItem != null && method == 'GET') {
      await _restGetTask(request, taskItem.group(1)!);
      return;
    }
    await _respondRestError(
      request,
      HttpStatus.notFound,
      'NOT_FOUND',
      'NOT_FOUND',
      'Route REST tidak dikenal: $method $path',
    );
  }

  Future<Map<String, dynamic>?> _readRestJson(HttpRequest request) async {
    final body = await _readBody(request);
    if (body == null) return null;
    try {
      final value = jsonDecode(body);
      if (value is Map<String, dynamic>) return value;
    } catch (_) {} // best-effort: body tidak valid ditangani pemanggil
    return null;
  }

  Future<void> _restMessageSend(HttpRequest request) async {
    if (!_restContentTypeOk(request)) {
      await _respondRestError(
        request,
        HttpStatus.badRequest,
        'INVALID_ARGUMENT',
        'CONTENT_TYPE_NOT_SUPPORTED',
        'Content-Type wajib application/a2a+json atau application/json',
      );
      return;
    }
    final decoded = await _readRestJson(request);
    if (decoded == null) {
      await _respondRestError(
        request,
        HttpStatus.badRequest,
        'INVALID_ARGUMENT',
        'INVALID_ARGUMENT',
        'Body bukan JSON valid',
      );
      return;
    }
    final parsed = _parseSendMessage(decoded);
    if (parsed == null) {
      await _respondRestError(
        request,
        HttpStatus.badRequest,
        'INVALID_ARGUMENT',
        'INVALID_ARGUMENT',
        'message.parts wajib memuat kind:text non-kosong',
      );
      return;
    }
    final job = await _runSendJob(
      text: parsed.text,
      taskId: parsed.taskId,
      contextId: parsed.contextId,
      push: parsed.push,
    );
    final task =
        _tasks[parsed.taskId] ??
        {
          'id': parsed.taskId,
          'kind': 'task',
          'status': {'state': job.state},
        };
    await _respondRest(request, HttpStatus.ok, task);
  }

  Future<void> _restMessageStream(HttpRequest request) async {
    final acceptsSse = (request.headers.value('accept') ?? '').contains(
      'text/event-stream',
    );
    if (!acceptsSse) {
      await _respondRestError(
        request,
        HttpStatus.badRequest,
        'INVALID_ARGUMENT',
        'INVALID_ARGUMENT',
        'message:stream wajib header Accept: text/event-stream',
      );
      return;
    }
    if (!_restContentTypeOk(request)) {
      await _respondRestError(
        request,
        HttpStatus.badRequest,
        'INVALID_ARGUMENT',
        'CONTENT_TYPE_NOT_SUPPORTED',
        'Content-Type wajib application/a2a+json atau application/json',
      );
      return;
    }
    final decoded = await _readRestJson(request);
    if (decoded == null) {
      await _respondRestError(
        request,
        HttpStatus.badRequest,
        'INVALID_ARGUMENT',
        'INVALID_ARGUMENT',
        'Body bukan JSON valid',
      );
      return;
    }
    final parsed = _parseSendMessage(decoded);
    if (parsed == null) {
      await _respondRestError(
        request,
        HttpStatus.badRequest,
        'INVALID_ARGUMENT',
        'INVALID_ARGUMENT',
        'message.parts wajib memuat kind:text non-kosong',
      );
      return;
    }
    await _streamTask(
      request,
      jsonRpc: false,
      text: parsed.text,
      taskId: parsed.taskId,
      contextId: parsed.contextId,
      push: parsed.push,
    );
  }

  Future<void> _restListTasks(HttpRequest request) async {
    final q = request.uri.queryParameters;
    final pageSizeRaw = int.tryParse(q['pageSize'] ?? '');
    final page = _computeTaskPage(
      contextId: q['contextId'],
      status: q['status'],
      includeArtifacts: q['includeArtifacts'] == 'true',
      pageSize: pageSizeRaw == null ? 50 : pageSizeRaw.clamp(1, 100),
      pageToken: q['pageToken'] ?? '',
      statusTimestampAfter: q['statusTimestampAfter'],
    );
    if (page == null) {
      await _respondRestError(
        request,
        HttpStatus.badRequest,
        'INVALID_ARGUMENT',
        'INVALID_ARGUMENT',
        'pageToken/statusTimestampAfter tidak valid',
      );
      return;
    }
    await _respondRest(request, HttpStatus.ok, page);
  }

  Future<void> _restGetTask(HttpRequest request, String taskId) async {
    final task = _tasks[taskId];
    if (task == null) {
      await _respondRestError(
        request,
        HttpStatus.notFound,
        'NOT_FOUND',
        'TASK_NOT_FOUND',
        'Task tidak dikenal: $taskId',
      );
      return;
    }
    await _respondRest(request, HttpStatus.ok, task);
  }

  Future<void> _restCancelTask(HttpRequest request, String taskId) async {
    final cancel = _activeCancels.remove(taskId);
    if (cancel != null && !cancel.isCompleted) {
      cancel.complete();
      final task = _tasks[taskId];
      await _respondRest(request, HttpStatus.ok, {
        'id': taskId,
        'kind': 'task',
        'contextId': task?['contextId'],
        'status': {'state': 'canceled', 'timestamp': _isoNow()},
      });
      return;
    }
    final task = _tasks[taskId];
    if (task == null) {
      await _respondRestError(
        request,
        HttpStatus.notFound,
        'NOT_FOUND',
        'TASK_NOT_FOUND',
        'Task tidak dikenal: $taskId',
      );
      return;
    }
    final state = (task['status'] as Map?)?['state']?.toString() ?? '';
    await _respondRestError(
      request,
      HttpStatus.badRequest,
      'FAILED_PRECONDITION',
      'TASK_NOT_CANCELABLE',
      'Task sudah terminal: $state',
    );
  }

  /// `POST /tasks/{id}:subscribe` — SSE dengan StreamResponse mentah:
  /// event pertama objek Task (state terkini), lalu event status sampai
  /// terminal. Task tidak in-flight → 400 UNSUPPORTED_OPERATION.
  Future<void> _restSubscribeTask(HttpRequest request, String taskId) async {
    final acceptsSse = (request.headers.value('accept') ?? '').contains(
      'text/event-stream',
    );
    if (!acceptsSse) {
      await _respondRestError(
        request,
        HttpStatus.badRequest,
        'INVALID_ARGUMENT',
        'INVALID_ARGUMENT',
        'tasks/{id}:subscribe wajib header Accept: text/event-stream',
      );
      return;
    }
    if (!_tasks.containsKey(taskId)) {
      await _respondRestError(
        request,
        HttpStatus.notFound,
        'NOT_FOUND',
        'TASK_NOT_FOUND',
        'Task tidak dikenal: $taskId',
      );
      return;
    }
    final controller = _inflightEvents[taskId];
    if (controller == null || controller.isClosed || controller.hasListener) {
      final state =
          ((_tasks[taskId]?['status']) as Map?)?['state']?.toString() ??
          'tidak dikenal';
      await _respondRestError(
        request,
        HttpStatus.badRequest,
        'FAILED_PRECONDITION',
        'UNSUPPORTED_OPERATION',
        'Task tidak sedang berjalan (state: $state); gunakan GET /tasks/{id}',
      );
      return;
    }
    final response = request.response;
    try {
      response.statusCode = HttpStatus.ok;
      response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      response.bufferOutput = false;

      Future<void> emit(Map<String, dynamic> result) async {
        response.write('data: ${jsonEncode(result)}\n\n');
        await response.flush();
      }

      final task = _tasks[taskId];
      if (task != null) await emit(task);
      await for (final ev in controller.stream) {
        await emit(ev);
        final evState = (ev['status'] as Map?)?['state']?.toString() ?? '';
        if (_terminalStates.contains(evState)) break;
      }
      await response.close();
    } catch (_) {
      try {
        await response.close();
      } catch (_) {} // best-effort: klien bisa saja sudah putus
    }
  }

  // --- CRUD push notification config (REST) ----------------------------

  Future<void> _restCreatePushConfig(HttpRequest request, String taskId) async {
    if (!_tasks.containsKey(taskId)) {
      await _respondRestError(
        request,
        HttpStatus.notFound,
        'NOT_FOUND',
        'TASK_NOT_FOUND',
        'Task tidak dikenal: $taskId',
      );
      return;
    }
    if (!_restContentTypeOk(request)) {
      await _respondRestError(
        request,
        HttpStatus.badRequest,
        'INVALID_ARGUMENT',
        'CONTENT_TYPE_NOT_SUPPORTED',
        'Content-Type wajib application/a2a+json atau application/json',
      );
      return;
    }
    final body = await _readRestJson(request);
    if (body == null) {
      await _respondRestError(
        request,
        HttpStatus.badRequest,
        'INVALID_ARGUMENT',
        'INVALID_ARGUMENT',
        'Body bukan JSON valid',
      );
      return;
    }
    final url = body['url']?.toString() ?? '';
    if (url.isEmpty) {
      await _respondRestError(
        request,
        HttpStatus.badRequest,
        'INVALID_ARGUMENT',
        'INVALID_ARGUMENT',
        'Push notification config wajib memuat "url"',
      );
      return;
    }
    final config = Map<String, dynamic>.of(body);
    final configId = _newId('pnc');
    config['id'] = configId;
    _pushConfigs.putIfAbsent(taskId, () => {})[configId] = config;
    await _respondRest(request, HttpStatus.ok, config);
  }

  Future<void> _restListPushConfigs(HttpRequest request, String taskId) async {
    if (!_tasks.containsKey(taskId)) {
      await _respondRestError(
        request,
        HttpStatus.notFound,
        'NOT_FOUND',
        'TASK_NOT_FOUND',
        'Task tidak dikenal: $taskId',
      );
      return;
    }
    final configs =
        _pushConfigs[taskId]?.values.toList() ?? const <Map<String, dynamic>>[];
    await _respondRest(request, HttpStatus.ok, {
      'configs': configs,
      'nextPageToken': '',
    });
  }

  Future<void> _restGetPushConfig(
    HttpRequest request,
    String taskId,
    String configId,
  ) async {
    final config = _pushConfigs[taskId]?[configId];
    if (config == null) {
      await _respondRestError(
        request,
        HttpStatus.notFound,
        'NOT_FOUND',
        'PUSH_NOTIFICATION_CONFIG_NOT_FOUND',
        'Push config tidak dikenal: $configId',
      );
      return;
    }
    await _respondRest(request, HttpStatus.ok, config);
  }

  Future<void> _restDeletePushConfig(
    HttpRequest request,
    String taskId,
    String configId,
  ) async {
    _pushConfigs[taskId]?.remove(configId);
    final response = request.response;
    try {
      response.statusCode = HttpStatus.noContent;
      await response.close();
    } catch (_) {} // best-effort: klien bisa saja sudah putus
  }

  /// Respons REST `application/a2a+json`.
  Future<void> _respondRest(
    HttpRequest request,
    int status,
    Object? payload,
  ) async {
    final response = request.response;
    try {
      response.statusCode = status;
      response.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/a2a+json',
      );
      response.write(payload == null ? '' : jsonEncode(payload));
      await response.close();
    } catch (_) {} // best-effort: klien bisa saja sudah putus
  }

  /// Error REST berbentuk google.rpc.Status (A2A HTTP+JSON binding):
  /// `{error: {code, status, message, details: [ErrorInfo]}}`.
  Future<void> _respondRestError(
    HttpRequest request,
    int httpStatus,
    String grpcStatus,
    String reason,
    String message, [
    Map<String, dynamic>? metadata,
  ]) async {
    await _respondRest(request, httpStatus, {
      'error': {
        'code': httpStatus,
        'status': grpcStatus,
        'message': message,
        'details': [
          {
            '@type': 'type.googleapis.com/google.rpc.ErrorInfo',
            'reason': reason,
            'domain': 'a2a-protocol.org',
            if (metadata != null) 'metadata': metadata,
          },
        ],
      },
    });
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

  Future<void> _respond(
    HttpRequest request,
    int status,
    Object? payload,
  ) async {
    final response = request.response;
    try {
      response.statusCode = status;
      response.headers.contentType = ContentType.json;
      response.write(payload == null ? '' : jsonEncode(payload));
      await response.close();
    } catch (_) {} // best-effort: klien bisa saja sudah putus
  }

  String _newId(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${_random.nextInt(0x10000).toRadixString(36)}';
}
