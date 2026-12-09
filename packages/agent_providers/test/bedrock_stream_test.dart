import 'dart:convert';
import 'dart:typed_data';

import 'package:agent_providers/src/bedrock_eventstream.dart';
import 'package:agent_providers/src/bedrock_provider.dart';
import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

/// Encoder eventstream untuk pengujian: prelude + headers + payload + crc.
/// Membalik decoder — frame yang dihasilkan WAJIB lolos verifikasi crc32.
List<int> _frame({
  required Map<String, String> headers,
  required Map<String, dynamic> payload,
}) {
  final headerBytes = <int>[];
  for (final e in headers.entries) {
    final name = utf8.encode(e.key);
    final value = utf8.encode(e.value);
    headerBytes
      ..add(name.length)
      ..addAll(name)
      ..add(7) // value type: string
      ..add((value.length >> 8) & 0xFF)
      ..add(value.length & 0xFF)
      ..addAll(value);
  }
  final payloadBytes = utf8.encode(jsonEncode(payload));
  final totalLen = 12 + headerBytes.length + payloadBytes.length + 4;
  final prelude = ByteData(12)
    ..setUint32(0, totalLen)
    ..setUint32(4, headerBytes.length);
  final frame = <int>[...prelude.buffer.asUint8List()];
  final preludeCrc = crc32(frame.sublist(0, 8));
  final pc = ByteData(4)..setUint32(0, preludeCrc);
  frame
    ..addAll(pc.buffer.asUint8List())
    ..addAll(headerBytes)
    ..addAll(payloadBytes);
  final messageCrc = crc32(frame);
  final crc = ByteData(4)..setUint32(0, messageCrc);
  frame.addAll(crc.buffer.asUint8List());
  return frame;
}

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

ChatRequest _req({bool stream = true, List<ToolSpec> tools = const []}) =>
    ChatRequest(
      messages: [ChatMessage(role: 'user', content: 'hai')],
      stream: stream,
      tools: tools,
    );

void main() {
  group('Bedrock eventstream', () {
    test('crc32 standalone vektor dikenal', () {
      expect(crc32(utf8.encode('123456789')), 0xCBF43926);
    });

    test('DIAG: frame langsung encoder->decoder tanpa HTTP', () async {
      final f = _frame(
        headers: {
          ':message-type': 'exception',
          ':exception-type': 'throttlingException',
        },
        payload: {'message': 'Rate exceeded'},
      );
      // ignore: avoid_print
      print('DIAG frameLen=${f.length} '
          'preludeCrc=0x${crc32(f.sublist(0, 8)).toRadixString(16)} '
          'bytes8to11=${f.sublist(8, 12).map((b) => b.toRadixString(16).padLeft(2, '0')).join()} '
          'declaredTotalLen=${ByteData.sublistView(Uint8List.fromList(f)).getUint32(0)}');
      final evs =
          await decodeBedrockEventStream(Stream<List<int>>.value([f])).toList();
      // ignore: avoid_print
      print('DIAG decoded=$evs');
      expect(evs, isNotEmpty);
    });

    test('stream teks: delta diteruskan, usage + stop reason dipetakan',
        () async {
      final chunks = <int>[
        ..._frame(headers: {':event-type': 'messageStart'}, payload: {}),
        ..._frame(
          headers: {':event-type': 'contentBlockDelta'},
          payload: {
            'contentBlockIndex': 0,
            'delta': {'text': 'halo '},
          },
        ),
        ..._frame(
          headers: {':event-type': 'contentBlockDelta'},
          payload: {
            'contentBlockIndex': 0,
            'delta': {'text': 'dunia'},
          },
        ),
        ..._frame(
          headers: {':event-type': 'messageDelta'},
          payload: {
            'delta': {'stopReason': 'end_turn'},
            'usage': {'inputTokens': 3, 'outputTokens': 2, 'totalTokens': 5},
          },
        ),
        ..._frame(
          headers: {':event-type': 'messageStop'},
          payload: {},
        ),
      ];
      final p = BedrockProvider(
        id: 'bedrock',
        region: 'us-east-1',
        model: 'anthropic.claude-sonnet-4-20250514-v1:0',
        accessKeyId: 'AKIA-test',
        secretAccessKey: 'secret-test',
        httpClient: _StreamFakeClient(chunks),
      );
      final events = await p.chat(_req()).toList();
      final text = events
          .whereType<LlmTextDelta>()
          .map((e) => e.delta)
          .join();
      expect(text, 'halo dunia');
      expect(events.whereType<LlmUsage>().single.usage.total, 5);
      expect(events.whereType<LlmDone>().single.finishReason, 'end_turn');
    });

    test('stream toolUse: input JSON fragmen digabung, tool call utuh',
        () async {
      final chunks = <int>[
        ..._frame(
          headers: {':event-type': 'contentBlockStart'},
          payload: {
            'contentBlockIndex': 1,
            'start': {
              'toolUse': {'toolUseId': 'tu-1', 'name': 'get_weather'},
            },
          },
        ),
        ..._frame(
          headers: {':event-type': 'contentBlockDelta'},
          payload: {
            'contentBlockIndex': 1,
            'delta': {
              'toolUse': {'input': '{"kota": "Jaka'},
            },
          },
        ),
        ..._frame(
          headers: {':event-type': 'contentBlockDelta'},
          payload: {
            'contentBlockIndex': 1,
            'delta': {
              'toolUse': {'input': 'rta"}'},
            },
          },
        ),
        ..._frame(
          headers: {':event-type': 'contentBlockStop'},
          payload: {'contentBlockIndex': 1},
        ),
        ..._frame(
          headers: {':event-type': 'messageDelta'},
          payload: {
            'delta': {'stopReason': 'tool_use'},
          },
        ),
        ..._frame(
          headers: {':event-type': 'messageStop'},
          payload: {},
        ),
      ];
      final p = BedrockProvider(
        id: 'bedrock',
        region: 'us-east-1',
        model: 'anthropic.claude-sonnet-4-20250514-v1:0',
        accessKeyId: 'AKIA-test',
        secretAccessKey: 'secret-test',
        httpClient: _StreamFakeClient(chunks),
      );
      final events = await p.chat(_req()).toList();
      final call = events.whereType<LlmToolCall>().single.call;
      expect(call.id, 'tu-1');
      expect(call.name, 'get_weather');
      expect(call.args, {'kota': 'Jakarta'});
      expect(events.whereType<LlmDone>().single.finishReason, 'tool_use');
    });

    test('stream exception event → LlmError fail-closed', () async {
      final chunks = <int>[
        ..._frame(
          headers: {
            ':message-type': 'exception',
            ':exception-type': 'throttlingException',
          },
          payload: {'message': 'Rate exceeded'},
        ),
      ];
      final p = BedrockProvider(
        id: 'bedrock',
        region: 'us-east-1',
        model: 'anthropic.claude-sonnet-4-20250514-v1:0',
        accessKeyId: 'AKIA-test',
        secretAccessKey: 'secret-test',
        httpClient: _StreamFakeClient(chunks),
      );
      final events = await p.chat(_req()).toList();
      expect(events.whereType<LlmError>().single.message,
          contains('throttlingException'));
    });

    test('frame korup (crc salah) → LlmError, bukan delta diam-diam',
        () async {
      final good = _frame(
        headers: {':event-type': 'contentBlockDelta'},
        payload: {
          'delta': {'text': 'x'},
        },
      );
      final corrupted = <int>[...good];
      corrupted[corrupted.length - 1] ^= 0xFF;
      final p = BedrockProvider(
        id: 'bedrock',
        region: 'us-east-1',
        model: 'anthropic.claude-sonnet-4-20250514-v1:0',
        accessKeyId: 'AKIA-test',
        secretAccessKey: 'secret-test',
        httpClient: _StreamFakeClient(corrupted),
      );
      final events = await p.chat(_req()).toList();
      expect(events.whereType<LlmError>(), isNotEmpty);
      expect(events.whereType<LlmTextDelta>(), isEmpty);
    });

    test('stream:false tetap jalur non-stream JSON', () async {
      final p = BedrockProvider(
        id: 'bedrock',
        region: 'us-east-1',
        model: 'anthropic.claude-sonnet-4-20250514-v1:0',
        accessKeyId: 'AKIA-test',
        secretAccessKey: 'secret-test',
        httpClient: _StreamFakeClient(
          utf8.encode(jsonEncode({
            'output': {
              'message': {
                'content': [
                  {'text': 'ok'},
                ],
              },
            },
            'stopReason': 'end_turn',
          })),
        ),
      );
      final events = await p.chat(_req(stream: false)).toList();
      expect(
        events.whereType<LlmTextDelta>().map((e) => e.delta).join(),
        'ok',
      );
      expect(p.capabilities.streaming, isTrue);
    });
  });
}
