import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'bedrock_eventstream.dart';
import 'bedrock_provider.dart' show awsSigV4PresignedQuery;

export 'bedrock_provider.dart' show awsSigV4PresignedQuery;

/// Satu event dari stream bidirectional Bedrock (dua arah, framing AWS
/// eventstream yang sama). [error] tidak null bila frame korup / exception
/// — sesi lalu ditutup (fail-closed).
class BedrockBidirectionalEvent {
  BedrockBidirectionalEvent({
    required this.eventType,
    required this.messageType,
    required this.payload,
    this.error,
  });

  final String eventType;
  final String messageType;
  final Map<String, dynamic> payload;
  final String? error;

  bool get isError => error != null || messageType == 'exception';
}

/// Abstraksi socket dua arah supaya pengujian loopback tanpa jaringan
/// (WebSocket loopback 127.0.0.1) dan tanpa kredensial nyata.
abstract class BedrockSocket {
  Stream<List<int>> get bytes;
  void send(List<int> frame);
  Future<void> close();
}

typedef BedrockSocketFactory = Future<BedrockSocket> Function(Uri uri);

/// Implementasi default di atas `dart:io` WebSocket.
class IoBedrockSocket implements BedrockSocket {
  IoBedrockSocket(this._ws);

  final WebSocket _ws;

  @override
  Stream<List<int>> get bytes => _ws.map((data) {
        if (data is List<int>) return data;
        if (data is String) return utf8.encode(data);
        throw StateError('frame WebSocket tidak didukung: ${data.runtimeType}');
      });

  @override
  void send(List<int> frame) => _ws.add(frame);

  @override
  Future<void> close() async {
    try {
      await _ws.close();
    } catch (_) {
      // best-effort: socket sudah tutup dari sisi lain
    }
  }
}

/// URI `wss://…/model/{id}/invoke-with-bidirectional-stream` + query SigV4
/// presigned (koneksi WebSocket tidak bisa membawa header Authorization).
/// [amzDate] eksplisit agar bisa diuji deterministik.
Uri buildBidirectionalUri({
  required String region,
  required String model,
  required String accessKeyId,
  required String secretAccessKey,
  String? sessionToken,
  String? endpoint,
  required String amzDate,
  int expiresSeconds = 300,
}) {
  final host = endpoint ?? 'bedrock-runtime.$region.amazonaws.com';
  final encoded = Uri.encodeComponent(model);
  final base = Uri.parse(
      'wss://$host/model/$encoded/invoke-with-bidirectional-stream');
  final query = awsSigV4PresignedQuery(
    uri: base,
    accessKeyId: accessKeyId,
    secretAccessKey: secretAccessKey,
    sessionToken: sessionToken,
    region: region,
    service: 'bedrock',
    amzDate: amzDate,
    expiresSeconds: expiresSeconds,
  );
  return base.replace(queryParameters: query);
}

/// Sesi streaming dua arah ke Bedrock (`invoke-with-bidirectional-stream`).
/// Event dikirim sebagai frame eventstream (`:message-type: event`,
/// `:event-type: <tipe>`, payload JSON); respons di-decode frame-per-frame
/// dengan CRC32 diverifikasi. Frame korup atau exception menutup sesi
/// (fail-closed) dan dilaporkan sebagai event error.
class BedrockBidirectionalSession {
  BedrockBidirectionalSession({
    required this.uri,
    required this.socketFactory,
  });

  final Uri uri;
  final BedrockSocketFactory socketFactory;

  BedrockSocket? _socket;
  bool _closed = false;

  Future<void> connect() async {
    if (_socket != null) return;
    _socket = await socketFactory(uri);
  }

  /// Kirim satu event (frame di-encode + CRC32). Sesi harus sudah connect.
  void send({
    required String eventType,
    Map<String, dynamic> payload = const {},
  }) {
    final socket = _socket;
    if (socket == null) {
      throw StateError('sesi belum connect()');
    }
    if (_closed) {
      throw StateError('sesi sudah ditutup');
    }
    socket.send(encodeBedrockEventStreamFrame(
      headers: {
        ':message-type': 'event',
        ':event-type': eventType,
      },
      payload: payload,
    ));
  }

  /// Stream event masuk, frame eventstream di-decode frame-per-frame.
  /// Error frame CRC / exception → event `isError` + sesi ditutup.
  Stream<BedrockBidirectionalEvent> get events async* {
    final socket = _socket;
    if (socket == null) {
      throw StateError('sesi belum connect()');
    }
    await for (final ev in decodeBedrockEventStream(socket.bytes)) {
      final crcError = ev['error'] as String?;
      if (crcError != null) {
        yield BedrockBidirectionalEvent(
          eventType: '',
          messageType: 'error',
          payload: const {},
          error: crcError,
        );
        // Tanpa await: close() menunggu stream sumber selesai, sementara
        // await-for generator ini sedang pause — await di sini deadlock.
        unawaited(close());
        return;
      }
      final type = ev[':event-type'] as String? ?? '';
      final messageType = ev[':message-type'] as String? ?? 'event';
      final payload = ev['payload'] as Map<String, dynamic>;
      yield BedrockBidirectionalEvent(
        eventType: type,
        messageType: messageType,
        payload: payload,
      );
      if (messageType == 'exception') {
        unawaited(close());
        return;
      }
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _socket?.close();
  }
}
