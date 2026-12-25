import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'api_exception.dart';
import 'resources.dart';
import 'tiko_stream.dart';

/// Klien SDK publik Tiko-Agent untuk REST API agentd.
///
/// - Autentikasi: header `Authorization: Bearer <apiKey>` (API key sama
///   dengan yang dipakai GUI/webhook; peran RBAC ditentukan di server).
/// - Retry: hanya untuk metode idempoten (GET/HEAD/DELETE) atau POST yang
///   menyertakan `idempotencyKey`, pada 429/5xx, dengan backoff eksponensial
///   dan menghormati header `Retry-After`.
/// - Fail-closed: setiap respons non-2xx melempar [ApiException].
///
/// Zero-dependency: hanya `dart:io`/`dart:convert`/`dart:async`, sehingga
/// tidak menimbulkan konflik versi dengan paket lain di aplikasi host.
class TikoClient {
  TikoClient({
    required this.baseUrl,
    required this.apiKey,
    this.timeout = const Duration(seconds: 60),
    this.maxRetries = 2,
    this.maxOutputBytes = 32 * 1024 * 1024,
    HttpClient? httpClient,
    Random? random,
  })  : _http = httpClient ?? HttpClient(),
        _random = random ?? Random();

  /// Basis URL agentd, mis. `Uri.parse('http://127.0.0.1:7333')`.
  final Uri baseUrl;

  /// API key / token utama Tiko (`TIKO_AGENTD_TOKEN` di sisi server).
  final String apiKey;

  /// Batas waktu per permintaan (timeout koneksi + respons).
  final Duration timeout;

  /// Jumlah percobaan ulang tambahan untuk permintaan idempoten.
  final int maxRetries;

  /// Batas ukuran body respons untuk mencegah kehabisan memori.
  final int maxOutputBytes;

  final HttpClient _http;
  final Random _random;
  bool _closed = false;

  /// Endpoint sistem: health, status, capabilities, doctor.
  late final TikoSystem system = TikoSystem(this);

  /// Manajemen sesi: daftar, cari, detail, ubah, hapus.
  late final TikoSessions sessions = TikoSessions(this);

  /// Kirim pesan chat ke sesi (jalur utama interaksi agent).
  late final TikoMessages messages = TikoMessages(this);

  /// Endpoint kompatibel OpenAI (`POST /v1/chat/completions`).
  late final TikoChat chat = TikoChat(this);

  /// Memori jangka panjang (RAG): daftar dan hapus entri.
  late final TikoMemories memories = TikoMemories(this);

  /// Skill: daftar, detail, riwayat, metrik, umpan balik, approval.
  late final TikoSkills skills = TikoSkills(this);

  /// Approval gate: daftar permintaan dan putuskan (approve/reject).
  late final TikoApprovals approvals = TikoApprovals(this);

  /// Plan gate (P2): daftar rencana dan putuskan.
  late final TikoPlans plans = TikoPlans(this);

  /// Tim multi-agent: jalankan, pantau, batalkan run.
  late final TikoTeams teams = TikoTeams(this);

  /// Misi/autopilot: execute, scan, pause/resume, retention.
  late final TikoMission mission = TikoMission(this);

  /// Log operasional: daftar dan detail.
  late final TikoLogs logs = TikoLogs(this);

  /// A2UI surfaces: daftar, katalog, dan aksi UI.
  late final TikoSurfaces surfaces = TikoSurfaces(this);

  /// Provider model: daftar, preset, uji, konfigurasi.
  late final TikoProviders providers = TikoProviders(this);

  /// Voice (TTS).
  late final TikoVoice voice = TikoVoice(this);

  /// MCP config + marketplace registry.
  late final TikoMcp mcp = TikoMcp(this);

  /// Bot/connector terdaftar.
  late final TikoBots bots = TikoBots(this);

  /// Buka koneksi event stream WebSocket (`/v1/stream`).
  ///
  /// Autentikasi WS memakai tiket satu-pakai dari `POST /v1/auth/ticket`
  /// (beberapa klien WS tidak bisa mengirim header Authorization saat
  /// handshake, sehingga SDK menukar Bearer dengan tiket lebih dulu).
  Future<TikoStream> connectStream({String? sessionKey}) =>
      TikoStream.connect(this, sessionKey: sessionKey);

  /// Permintaan GET yang mengembalikan objek JSON.
  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, String>? query,
  }) async =>
      await _sendJson('GET', path, query: query) as Map<String, dynamic>;

  /// Permintaan DELETE yang mengembalikan objek JSON.
  Future<Map<String, dynamic>> delete(String path) async =>
      await _sendJson('DELETE', path) as Map<String, dynamic>;

  /// Permintaan PATCH yang mengembalikan objek JSON.
  Future<Map<String, dynamic>> patch(
    String path,
    Map<String, dynamic> body, {
    String? idempotencyKey,
  }) async =>
      await _sendJson(
        'PATCH',
        path,
        body: body,
        idempotencyKey: idempotencyKey,
      ) as Map<String, dynamic>;

  /// Permintaan POST yang mengembalikan objek JSON.
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    String? idempotencyKey,
  }) async =>
      await _sendJson(
        'POST',
        path,
        body: body,
        idempotencyKey: idempotencyKey,
      ) as Map<String, dynamic>;

  /// POST body mentah (untuk payload kompatibel OpenAI yang boleh
  /// memuat field `stream`, `tools`, dsb. apa adanya).
  Future<Map<String, dynamic>> postRaw(
    String path,
    Object? body, {
    String? idempotencyKey,
  }) async =>
      await _sendJson(
        'POST',
        path,
        rawBody: body,
        idempotencyKey: idempotencyKey,
      ) as Map<String, dynamic>;

  /// Inti permintaan: kirim, terapkan retry, dan dekode JSON.
  ///
  /// Mengembalikan `Map<String, dynamic>` atau `List<dynamic>` tergantung
  /// bentuk respons; pemanggil melakukan cast yang aman.
  Future<Object?> _sendJson(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Object? rawBody,
    Map<String, String>? query,
    String? idempotencyKey,
  }) async {
    _ensureOpen();
    final uri = _resolve(path, query);
    final retryable =
        idempotencyKey != null && idempotencyKey.trim().isNotEmpty ||
            method == 'GET' ||
            method == 'HEAD' ||
            method == 'DELETE';
    var attempt = 0;
    while (true) {
      attempt++;
      final result = await _attempt(
        method,
        uri,
        body: body ?? rawBody,
        idempotencyKey: idempotencyKey,
      );
      final status = result.status;
      if (status >= 200 && status < 300) {
        return result.decoded;
      }
      final transient = status == 429 || status >= 500;
      if (retryable && transient && attempt <= maxRetries) {
        await _backoff(status, result.retryAfter, attempt);
        continue;
      }
      throw ApiException.fromResponse(status, result.raw);
    }
  }

  Uri _resolve(String path, Map<String, String>? query) {
    final base = baseUrl.toString();
    final normalized = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    return Uri.parse('$normalized$path').replace(queryParameters: query);
  }

  void _ensureOpen() {
    if (_closed) {
      throw StateError('TikoClient sudah ditutup');
    }
  }

  Future<_Attempt> _attempt(
    String method,
    Uri uri, {
    Object? body,
    String? idempotencyKey,
  }) async {
    final req = await _http.openUrl(method, uri).timeout(timeout);
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (idempotencyKey != null && idempotencyKey.trim().isNotEmpty) {
      req.headers.set('Idempotency-Key', idempotencyKey.trim());
    }
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final res = await req.close().timeout(timeout);
    final raw = await _readBody(res);
    int? retryAfter;
    final ra = res.headers.value(HttpHeaders.retryAfterHeader);
    if (ra != null) {
      retryAfter = int.tryParse(ra.trim());
    }
    return _Attempt(
      status: res.statusCode,
      raw: raw,
      retryAfter: retryAfter,
    );
  }

  Future<String> _readBody(HttpClientResponse res) async {
    final builder = BytesBuilder(copy: false);
    final iterator = StreamIterator<List<int>>(res);
    final stopwatch = Stopwatch()..start();
    var total = 0;
    try {
      while (true) {
        final remaining = timeout - stopwatch.elapsed;
        if (remaining <= Duration.zero) {
          throw TimeoutException(
            'Waktu baca body respons TikoClient melebihi $timeout',
            timeout,
          );
        }
        final hasChunk = await iterator.moveNext().timeout(remaining);
        if (!hasChunk) break;

        final chunk = iterator.current;
        if (chunk.length > maxOutputBytes - total) {
          throw ApiException(
            statusCode: res.statusCode,
            code: 'response_too_large',
            message: 'Body respons melebihi batas $maxOutputBytes byte',
          );
        }
        total += chunk.length;
        builder.add(chunk);
      }
      return utf8.decode(builder.takeBytes(), allowMalformed: true);
    } finally {
      // Cancel rather than drain: a rejected response may be arbitrarily
      // large or never finish. Cancellation also runs on timeout.
      await iterator.cancel();
    }
  }

  Future<void> _backoff(int status, int? retryAfter, int attempt) {
    if (retryAfter != null && retryAfter > 0) {
      return Future<void>.delayed(Duration(seconds: min(retryAfter, 30)));
    }
    final base = 250 * (1 << min(attempt - 1, 4));
    final jitter = _random.nextInt(base ~/ 2 + 1);
    return Future<void>.delayed(Duration(milliseconds: base + jitter));
  }

  /// Tutup klien dan koneksi HTTP yang dipinjam. Klien tidak bisa dipakai
  /// lagi setelah ini (fail-closed, bukan reconnect diam-diam).
  void close() {
    if (_closed) return;
    _closed = true;
    _http.close(force: true);
  }
}

class _Attempt {
  const _Attempt({
    required this.status,
    required this.raw,
    required this.retryAfter,
  });

  final int status;
  final String raw;
  final int? retryAfter;

  Object? get decoded {
    if (raw.isEmpty) return const <String, dynamic>{};
    try {
      return jsonDecode(raw);
    } on FormatException {
      throw ApiException(
        statusCode: status,
        code: 'invalid_response',
        message: 'Respons bukan JSON valid',
        body: raw,
      );
    }
  }
}
