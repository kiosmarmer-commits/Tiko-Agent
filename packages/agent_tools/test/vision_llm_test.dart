import 'dart:typed_data';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

class _FakeLlm implements LlmProvider {
  _FakeLlm(this.id, {required this.capabilities});

  @override
  final String id;
  @override
  final Capabilities capabilities;
  ChatRequest? request;
  int calls = 0;

  @override
  Future<List<double>> embed(String text) async => const [];

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    calls++;
    request = req;
    yield const LlmTextDelta('deskripsi gambar');
    yield const LlmDone();
  }
}

void main() {
  test('LlmVisionProvider memakai ChatImage dan model provider', () async {
    final llm = _FakeLlm(
      'fake-vision',
      capabilities: const Capabilities(vision: true),
    );
    final provider = LlmVisionProvider(llm, model: 'vision-model');
    final bytes = Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 0, 0, 0, 0]);

    final result = await provider.analyzeImage(
      imageBytes: bytes,
      prompt: 'Apa isi gambar?',
    );

    expect(result.success, isTrue, reason: result.error);
    expect(result.description, 'deskripsi gambar');
    expect(result.provider, 'fake-vision');
    expect(result.model, 'vision-model');
    final message = llm.request!.messages.single;
    expect(message.images?.single.mime, 'image/png');
    expect(llm.request!.model, 'vision-model');
    expect(llm.request!.stream, isFalse);
  });

  test('provider tanpa capability vision ditolak sebelum chat', () async {
    final llm = _FakeLlm(
      'text-only',
      capabilities: const Capabilities(vision: false),
    );
    final provider = LlmVisionProvider(llm);

    final result = await provider.analyzeImage(
      imageBytes: Uint8List.fromList([1, 2, 3]),
    );

    expect(result.success, isFalse);
    expect(result.error, contains('capability vision'));
    expect(llm.calls, 0);
  });
}
