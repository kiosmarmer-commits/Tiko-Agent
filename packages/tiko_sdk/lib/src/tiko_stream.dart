import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'tiko_client.dart';

/// Klien event stream WebSocket agentd (`/v1/stream`).
///
/// Autentikasi WS memakai tiket satu-pakai: SDK memanggil
/// `POST /v1/auth/ticket` memakai Bearer, lalu membuka
/// `ws(s)://host/v1/stream?ticket=...`. Ini mengikuti pola GUI web
/// yang tidak bisa mengirim header Authorization saat handshake WS.
///
/// Event dikirim agentd sebagai frame teks JSON; SDK mengubahnya menjadi
/// `Map<String, dynamic>` dan mengekspos sebagai [events]. Frame JSON yang
/// tidak valid tidak menghentikan stream (dilempar sebagai error di [errors]
/// agar pemanggil yang memutuskan — fail-closed, bukan diam-diam).
class TikoStream {
  TikoStream._(this._socket);

  final WebSocket _socket;

  /// Multi-listener (broadcast + replay): setiap listener mendapat seluruh
  /// event yang tiba sejak koneksi dibuka (di-buffer, dibatasi
  /// [_replayLimit] terakhir), lalu event live. Listener kedua tidak lagi
  /// melempar "Stream has already been listened to".
  final _events = StreamController<Map<String, dynamic>>.broadcast();
  final _errors = StreamController<Object>.broadcast();
  final _replay = <Map<String, dynamic>>[];
  static const int _replayLimit = 1000;

  /// Event JSON dari agentd. Multi-listener (event sejak connect di-replay
  /// per listener, dibatasi [_replayLimit] terakhir).
  Stream<Map<String, dynamic>> get events {
    late StreamController<Map<String, dynamic>> local;
    late StreamSubscription<Map<String, dynamic>> sub;
    local = StreamController<Map<String, dynamic>>(
      onListen: () {
        for (final e in List.of(_replay)) {
          local.add(e);
        }
        sub = _events.stream.listen(
          local.add,
          onError: local.addError,
          onDone: local.close,
          cancelOnError: false,
        );
      },
      onPause: () => sub.pause(),
      onResume: () => sub.resume(),
      onCancel: () => sub.cancel(),
    );
    return local.stream;
  }

  /// Kesalahan protokol/frame yang tidak bisa didekode (multi-listener).
  Stream<Object> get errors => _errors.stream;

  /// Buka stream: tukar Bearer dengan tiket, lalu upgrade WS.
  ///
  /// [sessionKey] diteruskan sebagai query `session_key` untuk filter
  /// event per sesi bila server mendukungnya.
  static Future<TikoStream> connect(
    TikoClient client, {
    String? sessionKey,
  }) async {
    final ticketRes = await client.post('/v1/auth/ticket', const {});
    final ticket = ticketRes['ticket'];
    if (ticket is! String || ticket.isEmpty) {
      throw StateError('agentd tidak mengembalikan ticket WS yang valid');
    }
    final base = client.baseUrl;
    final scheme = base.scheme == 'https' ? 'wss' : 'ws';
    final port = base.hasPort ? base.port : (scheme == 'wss' ? 443 : 80);
    final uri = Uri(
      scheme: scheme,
      host: base.host,
      port: port,
      path: '/v1/stream',
      queryParameters: {
        'ticket': ticket,
        if (sessionKey != null) 'session_key': sessionKey,
      },
    );
    final socket = await WebSocket.connect(uri.toString())
        .timeout(client.timeout);
    final stream = TikoStream._(socket);
    stream._startPump();
    return stream;
  }

  /// Kirim payload JSON ke agentd lewat stream yang sama.
  void send(Map<String, dynamic> payload) {
    _socket.add(jsonEncode(payload));
  }

  /// Subskripsi event yang otomatis selesai saat stream ditutup.
  StreamSubscription<Map<String, dynamic>> listen(
    void Function(Map<String, dynamic> event) onData,
  ) =>
      events.listen(
        onData,
        onError: (Object e) {
          if (!_errors.isClosed) _errors.add(e);
        },
        cancelOnError: false,
      );

  void _startPump() {
    _socket.listen(
      (data) {
        if (data is! String) return;
        try {
          final decoded = jsonDecode(data);
          if (decoded is Map) {
            final event = Map<String, dynamic>.from(decoded);
            _replay.add(event);
            if (_replay.length > _replayLimit) _replay.removeAt(0);
            _events.add(event);
          }
        } on FormatException catch (e) {
          _errors.add(e);
        }
      },
      onError: (Object e) {
        if (!_errors.isClosed) _errors.add(e);
      },
      onDone: () {
        _events.close();
        _errors.close();
      },
      cancelOnError: true,
    );
  }

  /// Tutup koneksi stream dengan kode normal.
  ///
  /// Close handshake dibatasi 5 detik; bila peer tidak menjawab, lanjutkan
  /// tanpa menunggu (fail-closed, tidak menggantung pemanggil). Controller
  /// event ditutup tanpa meng-await done-future-nya: controller yang tidak
  /// pernah punya listener tidak pernah menyelesaikannya.
  Future<void> close() async {
    try {
      await _socket.close().timeout(const Duration(seconds: 5));
    } on TimeoutException {
      // best-effort: peer tidak menjawab close handshake — lanjutkan.
    }
    unawaited(_events.close());
    unawaited(_errors.close());
  }
}
