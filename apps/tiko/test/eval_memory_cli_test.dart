import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';
import 'package:tiko/eval_memory_cli.dart';

class _FakeMemoryStore implements MemoryStore {
  final facts = <Fact>[];
  int failuresLeft = 0;

  @override
  Future<void> addMessage(Message m) async {}

  @override
  Future<List<MemoryHit>> search(String query, {int k = 8}) async =>
      const [];

  @override
  Future<void> upsertFact(Fact f) async {
    if (failuresLeft > 0) {
      failuresLeft--;
      throw StateError('simulasi gagal simpan');
    }
    facts.add(f);
  }

  @override
  Future<void> afterTurn(Session session) async {}
}

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('eval_memory_seed_');
  });

  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  test('seed mandiri: fakta valid ter-upsert dengan ownerKey longmemeval',
      () async {
    final f = File('${tmp.path}/facts.jsonl');
    f.writeAsStringSync([
      jsonEncode({'text': 'Proyek Alpha dipimpin Rina.'}),
      jsonEncode({
        'text': 'Budget tim data 50 juta.',
        'kind': 'preference',
        'importance': 0.8,
      }),
    ].join('\n'));
    final store = _FakeMemoryStore();
    final report =
        await seedLongMemEvalFacts(memory: store, factsPath: f.path);
    expect(report.seeded, 2);
    expect(report.corrupt, 0);
    expect(report.failed, 0);
    expect(store.facts, hasLength(2));
    expect(store.facts.first.ownerKey, 'longmemeval');
    expect(store.facts.first.id, 'longmemeval-seed-1');
    expect(store.facts.last.kind, 'preference');
    expect(store.facts.last.importance, 0.8);
  });

  test('baris korup/kosong dihitung corrupt, tidak melempar', () async {
    final f = File('${tmp.path}/facts.jsonl');
    f.writeAsStringSync([
      '{ korup',
      jsonEncode({'text': '   '}),
      '[1,2]',
      jsonEncode({'text': 'fakta valid tetap masuk.'}),
      '',
    ].join('\n'));
    final store = _FakeMemoryStore();
    final report =
        await seedLongMemEvalFacts(memory: store, factsPath: f.path);
    expect(report.seeded, 1);
    expect(report.corrupt, 3);
    expect(report.failed, 0);
  });

  test('kegagalan upsert dihitung failed (best-effort per fakta)', () async {
    final f = File('${tmp.path}/facts.jsonl');
    f.writeAsStringSync([
      jsonEncode({'text': 'fakta satu.'}),
      jsonEncode({'text': 'fakta dua.'}),
      jsonEncode({'text': 'fakta tiga.'}),
    ].join('\n'));
    final store = _FakeMemoryStore()..failuresLeft = 2;
    final report =
        await seedLongMemEvalFacts(memory: store, factsPath: f.path);
    expect(report.seeded, 1);
    expect(report.failed, 2);
  });

  test('custom ownerKey diteruskan ke fakta', () async {
    final f = File('${tmp.path}/facts.jsonl');
    f.writeAsStringSync(jsonEncode({'text': 'fakta scope lain.'}));
    final store = _FakeMemoryStore();
    await seedLongMemEvalFacts(
        memory: store, factsPath: f.path, ownerKey: 'operator-a');
    expect(store.facts.single.ownerKey, 'operator-a');
  });

  test('fixtures repo: 10 fakta dan 10 pertanyaan smoke konsisten', () {
    final facts = File('../../eval/fixtures/longmemeval-smoke-facts.jsonl')
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .map((l) => jsonDecode(l) as Map<String, dynamic>)
        .toList();
    final questions = File('../../eval/fixtures/longmemeval-smoke.jsonl')
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .map((l) => jsonDecode(l) as Map<String, dynamic>)
        .toList();
    expect(facts, hasLength(10));
    expect(questions, hasLength(10));
    for (final q in questions) {
      expect(q.keys, containsAll(['id', 'question', 'answer']));
      expect((q['answer'] as String).trim(), isNotEmpty);
    }
    for (final fact in facts) {
      expect((fact['text'] as String).trim(), isNotEmpty);
    }
  });
}
