import 'dart:convert';

import 'package:agent_providers/src/bedrock_eventstream.dart';
import 'package:agent_providers/src/bedrock_provider.dart';
import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

class _StreamFakeClient extends http.BaseClient {
  _StreamFakeClient(this.chunks);
  final List<int> chunks;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(
      Stream.value(chunks),
      200,
      headers: {'content-type': 'application/vnd.amazon.eventstream'},
    );
  }
}

/// Frame `chunk` invoke: payload JSON `{"bytes": "<base64>"}` seperti wire
/// asli `invoke-with-response-stream`.
List<int> _invokeChunk(Map<String, dynamic> payloadJson) {
  final b64 = base64Encode(utf8.encode(jsonEncode(payloadJson)));
  return encodeBedrockEventStreamFrame(
    headers: {':message-type': 'event', ':event-type': 'chunk'},
    payload: {'bytes': b64},
  );
}

BedrockProvider _provider(http.BaseClient client) => BedrockProvider(
      id: 'bedrock',
      region: 'us-east-1',
      model: 'anthropic.claude-v2:1',
      accessKeyId: 'AKIA-test',
      secretAccessKey: 'secret-test',
      httpClient: client,
    );

void main() {
  group('Encoder eventstream (round-trip)', () {
    test('frame encoder lolos verifikasi decoder', () async {
      final frame = encodeBedrockEventStreamFrame(
        headers: {':event-type': 'chunk', ':message-type': 'event'},
        payload: {'bytes': 'aG8='},
      );
      final decoded =
          await decodeBedrockEventStream(Stream.value(frame)).toList();
      expect(decoded, hasLength(1));
      expect(decoded.single[':event-type'], 'chunk');
      expect(decoded.single[':message-type'], 'event');
      expect((decoded.single['payload'] as Map)['bytes'], 'aG8=');
    });

    test('tipe header: bool, int, string', () async {
      final frame = encodeBedrockEventStreamFrame(
        headers: {'b': true, 'c': false, 'n': 42, 's': 'teks'},
        payload: null,
      );
      final decoded =
          await decodeBedrockEventStream(Stream.value(frame)).toList();
      expect(decoded.single['b'], true);
      expect(decoded.single['c'], false);
      expect(decoded.single['n'], 42);
      expect(decoded.single['s'], 'teks');
    });

    test('payload string dikirim tanpa JSON-encode ganda', () async {
      final frame = encodeBedrockEventStreamFrame(
        headers: {':event-type': 'x'},
        payload: 'raw teks',
      );
      final decoded =
          await decodeBedrockEventStream(Stream.value(frame)).toList();
      expect((decoded.single['payload'] as Map)['raw'], 'raw teks');
    });

    test('frame tanpa payload tetap valid', () async {
      final frame =
          encodeBedrockEventStreamFrame(headers: {':event-type': 'empty'});
      final decoded =
          await decodeBedrockEventStream(Stream.value(frame)).toList();
      expect(decoded, hasLength(1));
      expect((decoded.single['payload'] as Map), isEmpty);
    });
  });

  group('Bedrock invoke-with-response-stream', () {
    test('chunk base64 → delta teks per bentuk model family + usage metrics',
        () async {
      final chunks = <int>[
        ..._invokeChunk({'completion': 'halo '}),
        ..._invokeChunk({'completion': 'dunia'}),
        ...encodeBedrockEventStreamFrame(
          headers: {':message-type': 'event', ':event-type': 'chunk'},
          payload: {
            'bytes': base64Encode(utf8.encode(jsonEncode({}))),
            'amazon-bedrock-invocationMetrics': {
              'inputTokenCount': 7,
              'outputTokenCount': 3,
            },
          },
        ),
        // Bentuk Titan: delta.text
        ..._invokeChunk({'delta': {'text': ' titan'}}),
        // Bentuk Nova: output.text
        ..._invokeChunk({'output': {'text': ' nova'}}),
        // Bentuk Titan lama: outputs[i].text
        ..._invokeChunk({'outputs': [{'text': ' lama'}]}),
      ];
      final p = _provider(_StreamFakeClient(chunks));
      final events = await p.invokeStream({'inputText': 'hai'}).toList();

      final text = events
          .whereType<LlmTextDelta>()
          .map((e) => e.delta)
          .join();
      expect(text, 'halo dunia titan nova lama');
      final usage = events.whereType<LlmUsage>().single.usage;
      expect(usage.prompt, 7);
      expect(usage.completion, 3);
      expect(usage.total, 10);
      final done = events.whereType<LlmDone>().single;
      expect(done.finishReason, 'stop');
    });

    test('exception frame → LlmError tanpa delta', () async {
      final chunks = <int>[
        ...encodeBedrockEventStreamFrame(
          headers: {
            ':message-type': 'exception',
            ':exception-type': 'ThrottlingException',
          },
          payload: {'message': 'rate exceeded'},
        ),
      ];
      final p = _provider(_StreamFakeClient(chunks));
      final events = await p.invokeStream({'inputText': 'hai'}).toList();
      expect(events, hasLength(1));
      expect((events.single as LlmError).message, contains('ThrottlingException'));
      expect((events.single as LlmError).message, contains('rate exceeded'));
    });

    test('payload chunk bukan base64 JSON → LlmError (fail-closed)', () async {
      final chunks = <int>[
        ...encodeBedrockEventStreamFrame(
          headers: {':event-type': 'chunk'},
          payload: {'bytes': '!!!bukan-base64!!!'},
        ),
      ];
      final p = _provider(_StreamFakeClient(chunks));
      final events = await p.invokeStream({}).toList();
      expect(events, hasLength(1));
      expect(events.single, isA<LlmError>());
    });
  });

  group('SigV4 presigned query', () {
    test('struktur param presigned lengkap dan deterministik', () {
      final base = Uri.parse(
          'wss://bedrock-runtime.us-east-1.amazonaws.com/model/m1/invoke-with-bidirectional-stream');
      final query = awsSigV4PresignedQuery(
        uri: base,
        accessKeyId: 'AKIA-test',
        secretAccessKey: 'secret-test',
        sessionToken: 'TOKEN',
        region: 'us-east-1',
        service: 'bedrock',
        amzDate: '20261209T000000Z',
        expiresSeconds: 300,
      );
      expect(query['X-Amz-Algorithm'], 'AWS4-HMAC-SHA256');
      expect(
        query['X-Amz-Credential'],
        'AKIA-test/20261209/us-east-1/bedrock/aws4_request',
      );
      expect(query['X-Amz-Date'], '20261209T000000Z');
      expect(query['X-Amz-Expires'], '300');
      expect(query['X-Amz-SignedHeaders'], 'host');
      expect(query['X-Amz-Security-Token'], 'TOKEN');
      expect(query['X-Amz-Signature'], hasLength(64));

      final again = awsSigV4PresignedQuery(
        uri: base,
        accessKeyId: 'AKIA-test',
        secretAccessKey: 'secret-test',
        sessionToken: 'TOKEN',
        region: 'us-east-1',
        service: 'bedrock',
        amzDate: '20261209T000000Z',
        expiresSeconds: 300,
      );
      expect(again, query);

      final other = awsSigV4PresignedQuery(
        uri: base,
        accessKeyId: 'AKIA-test',
        secretAccessKey: 'secret-LAIN',
        sessionToken: 'TOKEN',
        region: 'us-east-1',
        service: 'bedrock',
        amzDate: '20261209T000000Z',
        expiresSeconds: 300,
      );
      expect(other['X-Amz-Signature'], isNot(query['X-Amz-Signature']));
    });
  });
}
