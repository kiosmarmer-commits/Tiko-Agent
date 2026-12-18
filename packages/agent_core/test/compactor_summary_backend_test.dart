import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

AgentContext _ctx() => AgentContext(
  messages: [
    for (var i = 0; i < 8; i++)
      ChatMessage(
        role: i.isEven ? 'user' : 'assistant',
        content: 'pesan-$i ${'x' * 300}',
      ),
  ],
  tools: const [],
  session: Session(id: 's', channel: 'cli', userKey: 'u'),
);

void main() {
  test('summaryBackend dipakai untuk kompresi rekursif', () async {
    var calls = 0;
    final compactor = Compactor(
      maxSoftTokens: 100,
      thresholdRatio: 0.5,
      keepLastN: 2,
      summaryBackend: (transcript) async {
        calls++;
        expect(transcript, contains('pesan-0'));
        return 'RINGKASAN-REKURSIF';
      },
    );
    final out = await compactor.maybeCompact(_ctx());
    expect(calls, 1);
    expect(out.session.summary, 'RINGKASAN-REKURSIF');
    expect(compactor.lastCompaction!.summaryMethod, 'recursive');
    expect(compactor.lastCompaction!.usedLlm, isFalse);
  });

  test('summaryBackend error fallback ke naive tanpa error', () async {
    final compactor = Compactor(
      maxSoftTokens: 100,
      thresholdRatio: 0.5,
      keepLastN: 2,
      summaryBackend: (transcript) async => throw StateError('backend down'),
    );
    final out = await compactor.maybeCompact(_ctx());
    expect(out.session.summary, contains('User: pesan-'));
    expect(compactor.lastCompaction!.summaryMethod, 'recursive');
  });
}
