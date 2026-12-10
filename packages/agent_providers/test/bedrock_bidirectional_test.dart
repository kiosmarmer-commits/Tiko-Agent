import 'dart:async';
import 'dart:io';

import 'package:agent_providers/agent_providers.dart';
import 'package:agent_providers/src/bedrock_eventstream.dart';
import 'package:test/test.dart';

/// Socket palsu untuk uji fail-closed tanpa jaringan: frame dikontrol test.
class _FakeSocket implements BedrockSocket {
  final controller = StreamController<List<int>>();
  final sent = <List<int>>[];
  var closed = false;

  @override
  Stream<List<int>> get bytes => controller.stream;

  @override
  void send(List<int> frame) => sent.add(frame);

  @override
  Future<void> close() async {
    closed = true;
    // Tanpa await: future close() controller tanpa listener tak pernah
    // selesai — cukup tandai closed dan tutup stream fire-and-forget.
    unawaited(controller.close());
  }
}

void main() {
  group('buildBidirectionalUri', () {
    test('host, path, dan query presigned sesuai', () {
      final uri = buildBidirectionalUri(
        region: 'us-east-1',
        model: 'nova.sonic.v1',
        accessKeyId: 'AKIA-test',
        secretAccessKey: 'secret-test',
        endpoint: '127.0.0.1:1',
        amzDate: '20261209T000000Z',
      );
      expect(uri.scheme, 'wss');
      expect(
        uri.path,
        '/model/nova.sonic.v1/invoke-with-bidirectional-stream',
      );
      expect(uri.queryParameters['X-Amz-Algorithm'], 'AWS4-HMAC-SHA256');
      expect(uri.queryParameters['X-Amz-Signature'], hasLength(64));
    });
  });

  group('BedrockBidirectionalSession', () {
    test('send meng-encode frame event; echo server loopback diterima',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final clientDone = Completer<List<BedrockBidirectionalEvent>>();
      server.listen((req) async {
        final ws = await WebSocketTransformer.upgrade(req);
        ws.listen((data) async {
          final frames = await decodeBedrockEventStream(
            Stream.value(data as List<int>),
          ).toList();
          for (final f in frames) {
            ws.add(encodeBedrockEventStreamFrame(
              headers: {
                ':message-type': 'event',
                ':event-type': 'response',
              },
              payload: {
                'echo': f[':event-type'],
                'text': (f['payload'] as Map)['text'],
              },
            ));
          }
        });
      });

      final session = BedrockBidirectionalSession(
        uri: Uri.parse('ws://127.0.0.1:${server.port}/model/m/invoke'),
        socketFactory: (uri) async =>
            IoBedrockSocket(await WebSocket.connect(uri.toString())),
      );
      await session.connect();
      final collected = <BedrockBidirectionalEvent>[];
      session.events.listen(collected.add, onDone: () {
        clientDone.complete(collected);
      });
      session.send(eventType: 'promptStarted', payload: {'text': 'halo'});
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await session.close();
      final events = await clientDone.future;
      expect(events, hasLength(1));
      expect(events.single.eventType, 'response');
      expect(events.single.payload['echo'], 'promptStarted');
      expect(events.single.payload['text'], 'halo');
      expect(events.single.isError, isFalse);
      await server.close(force: true);
    });

    test('frame CRC korup → event error dan sesi ditutup (fail-closed)',
        () async {
      final socket = _FakeSocket();
      final session = BedrockBidirectionalSession(
        uri: Uri.parse('wss://bedrock.example.invalid/model/m/invoke'),
        socketFactory: (_) async => socket,
      );
      await session.connect();
      final collected = <BedrockBidirectionalEvent>[];
      final done = Completer<void>();
      session.events.listen(collected.add, onDone: done.complete);
      // Frame korup: total len 16, prelude crc 0 (salah) → mismatch.
      socket.controller.add(<int>[
        0, 0, 0, 16, // total len
        0, 0, 0, 0, // headers len
        0, 0, 0, 0, // prelude crc (salah)
        0, 0, 0, 0, // message crc (salah)
      ]);
      await done.future.timeout(const Duration(seconds: 5));
      expect(collected, hasLength(1));
      expect(collected.single.isError, isTrue);
      expect(collected.single.error, contains('prelude crc mismatch'));
      expect(socket.closed, isTrue);
    });

    test('exception frame menutup sesi', () async {
      final socket = _FakeSocket();
      final session = BedrockBidirectionalSession(
        uri: Uri.parse('wss://bedrock.example.invalid/model/m/invoke'),
        socketFactory: (_) async => socket,
      );
      await session.connect();
      final collected = <BedrockBidirectionalEvent>[];
      final done = Completer<void>();
      session.events.listen(collected.add, onDone: done.complete);
      socket.controller.add(encodeBedrockEventStreamFrame(
        headers: {
          ':message-type': 'exception',
          ':exception-type': 'ModelStreamErrorException',
        },
        payload: {'message': 'model error'},
      ));
      await done.future.timeout(const Duration(seconds: 5));
      expect(collected, hasLength(1));
      expect(collected.single.messageType, 'exception');
      expect(collected.single.isError, isTrue);
      expect(socket.closed, isTrue);
    });

    test('send sebelum connect / setelah close → StateError', () async {
      final socket = _FakeSocket();
      final session = BedrockBidirectionalSession(
        uri: Uri.parse('wss://bedrock.example.invalid/model/m/invoke'),
        socketFactory: (_) async => socket,
      );
      expect(
        () => session.send(eventType: 'x'),
        throwsA(isA<StateError>()),
      );
      await session.connect();
      session.send(eventType: 'ok', payload: {'a': 1});
      final decodedFrame = await decodeBedrockEventStream(
        Stream.value(socket.sent.single),
      ).toList();
      expect(decodedFrame.single[':event-type'], 'ok');
      expect((decodedFrame.single['payload'] as Map)['a'], 1);
      await session.close();
      expect(
        () => session.send(eventType: 'x'),
        throwsA(isA<StateError>()),
      );
    });
  });
}
