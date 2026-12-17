import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Trace satu tool call yang dilaporkan frame `chat.tool` SSE.
class RemoteToolTrace {
  RemoteToolTrace({
    required this.callId,
    required this.name,
    required this.isError,
    required this.durationMs,
    this.outputTail,
  });

  final String callId;
  final String name;
  final bool isError;
  final int durationMs;

  /// docs/115: ekor output tersanitasi dari frame `chat.tool`; null bila
  /// daemon lama tidak mengirimnya (fail-open).
  final String? outputTail;
}

/// Hasil satu turn chat streaming (UI-UX-01): jawaban final + ringkasan
/// tool + usage token bila daemon melaporkannya.
class RemoteChatResult {
  RemoteChatResult({
    required this.text,
    this.tokensUsed = 0,
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.toolTraces = const [],
  });

  final String text;
  final int tokensUsed;
  final int promptTokens;
  final int completionTokens;
  final List<RemoteToolTrace> toolTraces;
}

/// Minimal HTTP client to talk to running agentd (mode daemon/auto).
class TikoRemoteClient {
  TikoRemoteClient({
    required this.baseUrl,
    required this.token,
  });

  final String baseUrl;
  final String token;

  /// Helper HTTP JSON bersama (remote cloud agent, docs/49): HttpClient baru
  /// per panggilan, Bearer token, force close di finally — pola sama dengan
  /// metode-metode di atas. Return null bila [allowNotFound] dan 404.
  Future<Map<String, dynamic>?> _requestJson(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 8),
    bool allowNotFound = false,
  }) async {
    final client = HttpClient();
    try {
      final request = method == 'POST'
          ? await client.postUrl(Uri.parse('$baseUrl$path'))
          : await client.getUrl(Uri.parse('$baseUrl$path'));
      request.headers.set('Authorization', 'Bearer $token');
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final res = await request.close().timeout(timeout);
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode == 404 && allowNotFound) return null;
      if (res.statusCode >= 400) {
        throw HttpException('HTTP ${res.statusCode}: $text');
      }
      return Map<String, dynamic>.from(jsonDecode(text) as Map);
    } finally {
      client.close(force: true);
    }
  }

  Future<List<Map<String, dynamic>>> _requestList(
    String path, {
    String key = 'items',
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final json = await _requestJson('GET', path, timeout: timeout);
    final items = (json?[key] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    return items;
  }

  /// Remote cloud agent (docs/49): status daemon `GET /v1/status`.
  /// Null bila 404 / daemon tidak melaporkan status.
  Future<Map<String, dynamic>?> status() =>
      _requestJson('GET', '/v1/status', allowNotFound: true);

  /// Snapshot pemeriksaan kesehatan daemon `GET /v1/doctor`. Kosong bila
  /// 404 (daemon lama tanpa endpoint doctor) — paritas `/doctor` TUI lokal.
  Future<List<Map<String, dynamic>>> doctor() async {
    final json = await _requestJson('GET', '/v1/doctor', allowNotFound: true);
    return [
      for (final check in (json?['checks'] as List<dynamic>? ?? const []))
        Map<String, dynamic>.from(check as Map),
    ];
  }

  /// Daftar sesi `GET /v1/sessions`.
  Future<List<Map<String, dynamic>>> sessions() =>
      _requestList('/v1/sessions', key: 'sessions');

  /// Laporan insight pemakaian `GET /v1/insights?days=` (docs/76, paritas
  /// `/insights [hari]` TUI lokal). Melempar HttpException bila daemon
  /// lama tidak punya endpoint — pemanggil menampilkan pesan error.
  Future<Map<String, dynamic>> insights({int days = 30}) async {
    final json = await _requestJson('GET', '/v1/insights?days=$days');
    return json ?? const <String, dynamic>{};
  }

  /// Daftar fakta memori `GET /v1/memories` (docs/76, paritas `/memory`).
  Future<List<Map<String, dynamic>>> memories() =>
      _requestList('/v1/memories', key: 'memories');

  /// Pesan terakhir satu sesi `GET /v1/sessions/<id>/messages` (docs/76,
  /// paritas `/history [n]`). Urutan oldest-first dari daemon.
  Future<List<Map<String, dynamic>>> sessionMessages(
    String sessionId, {
    int limit = 20,
  }) async {
    final json = await _requestJson(
      'GET',
      '/v1/sessions/${Uri.encodeComponent(sessionId)}/messages?limit=$limit',
    );
    return [
      for (final m in (json?['messages'] as List<dynamic>? ?? const []))
        Map<String, dynamic>.from(m as Map),
    ];
  }

  /// Daftar skill `GET /v1/skills` (docs/76, paritas `/skills` TUI).
  Future<List<Map<String, dynamic>>> skills() =>
      _requestList('/v1/skills', key: 'skills');

  /// Daftar lesson refleksi `GET /v1/lessons` (docs/77, paritas `/lessons`
  /// TUI lokal). Melempar HttpException bila daemon lama tidak punya
  /// endpoint — pemanggil menampilkan pesan error.
  Future<List<Map<String, dynamic>>> lessons() =>
      _requestList('/v1/lessons', key: 'lessons');

  /// Distilasi lesson refleksi menjadi draft skill `POST
  /// /v1/lessons/distill` (docs/77, paritas `/lessons distill` TUI lokal).
  Future<Map<String, dynamic>> distillLessons({int? minReinforce}) async {
    final json = await _requestJson(
      'POST',
      '/v1/lessons/distill',
      body: {if (minReinforce != null) 'min_reinforce': minReinforce},
    );
    return json ?? const <String, dynamic>{};
  }

  /// ESTOP runtime `POST /v1/estop` (docs/76, paritas `/pause`/`/resume`):
  /// engage wajib menyertakan [reason]; release tanpa reason.
  Future<Map<String, dynamic>> estop(bool engaged, {String? reason}) async {
    final json = await _requestJson(
      'POST',
      '/v1/estop',
      body: {'engaged': engaged, if (reason != null) 'reason': reason},
    );
    return json ?? const <String, dynamic>{};
  }

  /// Snapshot swarm `GET /v1/swarm/snapshot`; null bila belum ada run.
  Future<Map<String, dynamic>?> swarmSnapshot() =>
      _requestJson('GET', '/v1/swarm/snapshot', allowNotFound: true);

  /// Daftar bot team `GET /v1/teams`.
  Future<List<Map<String, dynamic>>> teams() =>
      _requestList('/v1/teams', key: 'teams');

  /// Mulai run team `POST /v1/teams/run` (body: goal, team?, max_concurrency?).
  Future<Map<String, dynamic>> teamRun(Map<String, dynamic> body) async {
    final json = await _requestJson('POST', '/v1/teams/run', body: body);
    return json ?? const <String, dynamic>{};
  }

  /// Batalkan run team `POST /v1/teams/runs/cancel` (body: run_id).
  Future<Map<String, dynamic>> cancelTeamRun(Map<String, dynamic> body) async {
    final json =
        await _requestJson('POST', '/v1/teams/runs/cancel', body: body);
    return json ?? const <String, dynamic>{};
  }

  /// Log/event terbaru `GET /v1/events?limit=N`.
  Future<List<Map<String, dynamic>>> events({int? limit}) async {
    final q = limit == null ? '' : '?limit=$limit';
    return _requestList('/v1/events$q', key: 'events');
  }

  Future<bool> health() async {
    final client = HttpClient();
    try {
      final req = await client
          .getUrl(Uri.parse('$baseUrl/health'))
          .timeout(const Duration(seconds: 3));
      final res = await req.close().timeout(const Duration(seconds: 3));
      await res.drain<void>();
      return res.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }


  Future<List<Map<String, dynamic>>> approvals({bool includeHistory = false}) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse('$baseUrl/v1/approvals'));
      req.headers.set('Authorization', 'Bearer $token');
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode >= 400) {
        throw HttpException('HTTP ${res.statusCode}: $body');
      }
      final json = jsonDecode(body) as Map<String, dynamic>;
      final items = (json['approvals'] as List<dynamic>? ?? [])
          .map((item) => Map<String, dynamic>.from(item as Map));
      return items
          .where((item) => includeHistory || item['state'] == 'pending')
          .toList();
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> decideApproval(String id, {required bool approve}) async {
    final client = HttpClient();
    try {
      final safeId = Uri.encodeComponent(id);
      final req = await client.postUrl(
        Uri.parse('$baseUrl/v1/approvals/$safeId'),
      );
      req.headers.set('Authorization', 'Bearer $token');
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({'approve': approve}));
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode >= 400) {
        throw HttpException('HTTP ${res.statusCode}: $body');
      }
      final json = jsonDecode(body) as Map<String, dynamic>;
      return json['ok'] == true;
    } finally {
      client.close(force: true);
    }
  }

  /// Plan gate (P2, docs/26 §P2): daftar rencana + keputusan approve/reject.
  /// Menutup gap wiring: sebelumnya permukaan user-nya hanya HTTP manual.
  Future<List<Map<String, dynamic>>> plans({String? sessionId}) async {
    final client = HttpClient();
    try {
      final q = sessionId == null || sessionId.isEmpty
          ? ''
          : '?session_id=${Uri.encodeQueryComponent(sessionId)}';
      final req = await client.getUrl(Uri.parse('$baseUrl/v1/plans$q'));
      req.headers.set('Authorization', 'Bearer $token');
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode >= 400) {
        throw HttpException('HTTP ${res.statusCode}: $body');
      }
      final json = jsonDecode(body) as Map<String, dynamic>;
      return [
        for (final item in (json['plans'] as List<dynamic>? ?? const []))
          Map<String, dynamic>.from(item as Map),
      ];
    } finally {
      client.close(force: true);
    }
  }

  /// Keputusan plan gate: kembalikan record ter-update, atau `null` bila
  /// rencana tidak ditemukan (404) — fail-closed, jangan pernah klaim sukses.
  Future<Map<String, dynamic>?> decidePlan(
    String id, {
    required bool approve,
    String? reason,
  }) async {
    final client = HttpClient();
    try {
      final safeId = Uri.encodeComponent(id);
      final req = await client.postUrl(
        Uri.parse('$baseUrl/v1/plans/$safeId'),
      );
      req.headers.set('Authorization', 'Bearer $token');
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'approve': approve,
        if (reason != null && reason.isNotEmpty) 'reason': reason,
      }));
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 404) return null;
      if (res.statusCode >= 400) {
        throw HttpException('HTTP ${res.statusCode}: $body');
      }
      return Map<String, dynamic>.from(jsonDecode(body) as Map);
    } finally {
      client.close(force: true);
    }
  }

  /// A2UI surfaces (Fase E3): daftar snapshot surface per sesi.
  Future<List<Map<String, dynamic>>> surfaces({String? sessionKey}) async {
    final client = HttpClient();
    try {
      final q = sessionKey == null || sessionKey.isEmpty
          ? ''
          : '?session_key=${Uri.encodeQueryComponent(sessionKey)}';
      final req = await client.getUrl(Uri.parse('$baseUrl/v1/surfaces$q'));
      req.headers.set('Authorization', 'Bearer $token');
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode >= 400) {
        throw HttpException('HTTP ${res.statusCode}: $body');
      }
      final json = jsonDecode(body) as Map<String, dynamic>;
      final items = (json['surfaces'] as List<dynamic>? ?? [])
          .map((item) => Map<String, dynamic>.from(item as Map));
      return items.toList();
    } finally {
      client.close(force: true);
    }
  }

  /// Detail surface (dengan body komponen + data model); null bila 404.
  Future<Map<String, dynamic>?> surface(String surfaceId) async {
    final client = HttpClient();
    try {
      final safeId = Uri.encodeComponent(surfaceId);
      final req = await client.getUrl(Uri.parse('$baseUrl/v1/surfaces/$safeId'));
      req.headers.set('Authorization', 'Bearer $token');
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 404) return null;
      if (res.statusCode >= 400) {
        throw HttpException('HTTP ${res.statusCode}: $body');
      }
      return Map<String, dynamic>.from(jsonDecode(body) as Map);
    } finally {
      client.close(force: true);
    }
  }

  /// Katalog komponen/katalog A2UI yang di-whitelist oleh validator.
  Future<Map<String, dynamic>> surfaceCatalogs() async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse('$baseUrl/v1/surfaces/catalogs'));
      req.headers.set('Authorization', 'Bearer $token');
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode >= 400) {
        throw HttpException('HTTP ${res.statusCode}: $body');
      }
      return Map<String, dynamic>.from(jsonDecode(body) as Map);
    } finally {
      client.close(force: true);
    }
  }

  /// Hapus surface; false bila 404 / gagal HTTP >= 400.
  Future<bool> deleteSurface(String surfaceId) async {
    final client = HttpClient();
    try {
      final safeId = Uri.encodeComponent(surfaceId);
      final req =
          await client.deleteUrl(Uri.parse('$baseUrl/v1/surfaces/$safeId'));
      req.headers.set('Authorization', 'Bearer $token');
      final res = await req.close().timeout(const Duration(seconds: 8));
      await res.drain<void>();
      if (res.statusCode == 404) return false;
      if (res.statusCode >= 400) {
        throw HttpException('HTTP ${res.statusCode}');
      }
      return true;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> shutdown() async {
    final client = HttpClient();
    try {
      final req = await client.postUrl(Uri.parse('$baseUrl/v1/shutdown'));
      req.headers.set('Authorization', 'Bearer $token');
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode >= 400) {
        throw HttpException('HTTP ${res.statusCode}: $body');
      }
      final json = jsonDecode(body) as Map<String, dynamic>;
      return json['ok'] == true;
    } finally {
      client.close(force: true);
    }
  }

  /// UI-UX-01 (paritas chat TUI daemon): satu turn chat via SSE
  /// `POST /v1/messages` (`stream: true`). Frame `chat.delta`,
  /// `chat.toolStart`, `chat.tool`, `chat.usage`, `chat.status` direlay ke
  /// callback saat turn berjalan; jawaban final dari frame `text`.
  /// Melempar [HttpException] bila HTTP >= 400 atau frame `error`, dan bila
  /// daemon tidak mengirim frame apa pun selama [frameTimeout] (idle timeout
  /// antar-frame; timeout ter-reset setiap frame masuk) — REPL tidak boleh
  /// menggantung tanpa batas saat daemon mati di tengah turn.
  Future<RemoteChatResult> chatStream(
    String text, {
    String sessionKey = 'cli:remote',
    String userKey = 'cli',
    void Function(String delta)? onTextDelta,
    void Function(String toolName)? onToolStart,
    void Function(RemoteToolTrace trace)? onToolTrace,
    void Function(String state)? onStatus,
    Duration frameTimeout = const Duration(seconds: 120),
  }) async {
    final client = HttpClient();
    try {
      final req = await client.postUrl(Uri.parse('$baseUrl/v1/messages'));
      req.headers.set('Authorization', 'Bearer $token');
      req.headers.contentType = ContentType.json;
      req.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
      req.write(jsonEncode({
        'text': text,
        'session_key': sessionKey,
        'user_key': userKey,
        'stream': true,
      }));
      final res = await req.close();
      if (res.statusCode >= 400) {
        final body = await res.transform(utf8.decoder).join();
        throw HttpException('HTTP ${res.statusCode}: $body');
      }
      final traces = <RemoteToolTrace>[];
      var answer = '';
      var tokensUsed = 0;
      var promptTokens = 0;
      var completionTokens = 0;
      var done = false;
      var sseData = '';
      await for (final line in res
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(frameTimeout, onTimeout: (sink) {
        sink.addError(HttpException(
            'idle timeout: daemon tidak mengirim frame dalam '
            '${frameTimeout.inSeconds} detik'));
      })) {
        // SSE: frame dipisah baris kosong; satu event boleh multibaris data.
        if (line.isEmpty) {
          if (sseData.isEmpty) continue;
          final payload = sseData;
          sseData = '';
          Map<String, dynamic> frame;
          try {
            frame = jsonDecode(payload) as Map<String, dynamic>;
          } on FormatException {
            continue;
          }
          final type = frame['type'] as String? ?? '';
          switch (type) {
            case 'chat.delta':
              final d = frame['text'] as String? ?? '';
              if (d.isNotEmpty) onTextDelta?.call(d);
            case 'chat.toolStart':
              onToolStart?.call(frame['name'] as String? ?? '');
            case 'chat.tool':
              final trace = RemoteToolTrace(
                callId: frame['call_id'] as String? ?? '',
                name: frame['name'] as String? ?? '',
                isError: frame['is_error'] == true,
                durationMs:
                    (frame['duration_ms'] as num?)?.toInt() ?? 0,
                // docs/115: fail-open bila daemon lama tidak mengirim tail.
                outputTail: frame['output_tail'] as String?,
              );
              traces.add(trace);
              onToolTrace?.call(trace);
            case 'chat.usage':
              tokensUsed = (frame['tokens'] as num?)?.toInt() ?? 0;
              promptTokens = (frame['prompt'] as num?)?.toInt() ?? 0;
              completionTokens =
                  (frame['completion'] as num?)?.toInt() ?? 0;
            case 'chat.status':
              onStatus?.call(frame['state'] as String? ?? '');
            case 'text':
              answer = frame['text'] as String? ?? '';
            case 'error':
              throw HttpException(
                frame['message'] as String? ?? 'daemon error',
              );
            case 'done':
              done = true;
          }
          if (done) break;
        } else if (line.startsWith('data:')) {
          final chunk = line.substring(5);
          sseData = sseData.isEmpty
              ? (chunk.startsWith(' ') ? chunk.substring(1) : chunk)
              : '$sseData\n$chunk';
        }
      }
      if (!done && answer.isEmpty) {
        throw const HttpException('stream ditutup tanpa frame final');
      }
      return RemoteChatResult(
        text: answer,
        tokensUsed: tokensUsed,
        promptTokens: promptTokens,
        completionTokens: completionTokens,
        toolTraces: List.unmodifiable(traces),
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Mint WebSocket ticket 30 detik sekali-pakai (B-08) — dipakai
  /// [cancelTurn] karena `WebSocket.connect` tidak bisa mengirim header.
  Future<String> mintTicket() async {
    final client = HttpClient();
    try {
      final req = await client.postUrl(Uri.parse('$baseUrl/v1/auth/ticket'));
      req.headers.set('Authorization', 'Bearer $token');
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode >= 400) {
        throw HttpException('HTTP ${res.statusCode}: $body');
      }
      final json = jsonDecode(body) as Map<String, dynamic>;
      return json['ticket'] as String? ?? '';
    } finally {
      client.close(force: true);
    }
  }

  /// UI-UX-01: minta daemon menghentikan turn pada [sessionKey] via WS
  /// `{type: cancel}` (sama dengan tombol Stop GUI). Return `ok` dari
  /// frame `cancel_ack`; false bila daemon tidak bisa menghentikan.
  Future<bool> cancelTurn(String sessionKey) async {
    try {
      final ticket = await mintTicket();
      if (ticket.isEmpty) return false;
      final wsUrl = baseUrl
          .replaceFirst('http://', 'ws://')
          .replaceFirst('https://', 'wss://');
      final ws = await WebSocket.connect('$wsUrl/v1/stream?ticket=$ticket')
          .timeout(const Duration(seconds: 8));
      try {
        ws.add(jsonEncode({
          'type': 'cancel',
          'session_key': sessionKey,
        }));
        final ack = await ws.first.timeout(const Duration(seconds: 8));
        final frame = jsonDecode(ack as String) as Map<String, dynamic>;
        return frame['type'] == 'cancel_ack' && frame['ok'] == true;
      } finally {
        await ws.close().catchError((_) {});
      }
    } catch (_) {
      return false;
    }
  }

  Future<String> chat(String text, {String sessionKey = 'cli:remote'}) async {
    final client = HttpClient();
    try {
      final req = await client.postUrl(Uri.parse('$baseUrl/v1/messages'));
      req.headers.set('Authorization', 'Bearer $token');
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'text': text,
        'session_key': sessionKey,
        'user_key': 'cli',
      }));
      final res = await req.close().timeout(const Duration(seconds: 180));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode >= 400) {
        throw HttpException('HTTP ${res.statusCode}: $body');
      }
      final json = jsonDecode(body) as Map<String, dynamic>;
      return json['text'] as String? ?? body;
    } finally {
      client.close(force: true);
    }
  }
}
