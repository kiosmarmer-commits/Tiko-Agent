import 'package:agent_core/agent_core.dart';
import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

void main() {
  test('R8 HyDE: dokumen hipotetis jadi variant dan menaikkan recall',
      () async {
    final fts = FtsIndex('/tmp/hyde_test_fts.json');
    final rag = RagPipeline(
      dense: BruteForceVectorIndex(),
      lexical: fts,
      hypothesizer: (q) async =>
          'orchestrator retries transient network failures with exponential '
              'backoff and circuit breaker around the flume sink',
    );
    await rag.ingest('d1', 'The flume sink applies a circuit breaker when '
        'the orchestrator observes transient network failures during retries.');
    final r = await rag.retrieve('mekanisme retry ketika jaringan putus', k: 3);
    expect(r.hits, isNotEmpty);
    expect(r.context, contains('circuit breaker'));
  });

  test('R8 HyDE: hypothesizer gagal/throw tetap retriev normal', () async {
    final fts = FtsIndex('/tmp/hyde_fail_test_fts.json');
    final rag = RagPipeline(
      dense: BruteForceVectorIndex(),
      lexical: fts,
      hypothesizer: (q) async => throw Exception('provider down'),
    );
    await rag.ingest('d1', 'flume pipeline streaming event');
    final r = await rag.retrieve('flume', k: 3);
    expect(r.hits, isNotEmpty);
  });

  test('R3 linkFacts (off default): fakta terkait tidak muncul', () async {
    final store = InMemoryStore();
    await store.upsertFact(const Fact(
      id: 'main',
      text: 'kafka consumer group rebalancing_strategy configured nightly',
      importance: 0.5,
    ));
    await store.upsertFact(const Fact(
      id: 'linked',
      text: 'rebalancing_strategy uses cooperative sticky assignment',
      importance: 0.5,
    ));
    await store.upsertFact(const Fact(
      id: 'unrelated',
      text: 'garden watering schedule every morning',
      importance: 0.5,
    ));
    final hits = await store.search('kafka consumer rebalancing', k: 3);
    expect(hits.map((h) => h.id), ['main']);
  });

  test('R3 linkFacts on: fakta terhubung via entitas ikut kandidat',
      () async {
    final store = InMemoryStore(linkFacts: true);
    await store.upsertFact(const Fact(
      id: 'main',
      text: 'kafka consumer group rebalancing_strategy configured nightly',
      importance: 0.5,
    ));
    await store.upsertFact(const Fact(
      id: 'linked',
      text: 'rebalancing_strategy uses cooperative sticky assignment',
      importance: 0.5,
    ));
    await store.upsertFact(const Fact(
      id: 'unrelated',
      text: 'garden watering schedule every morning',
      importance: 0.5,
    ));
    final hits = await store.search('kafka consumer rebalancing', k: 3);
    final ids = hits.map((h) => h.id).toList();
    expect(ids, contains('main'));
    expect(ids, contains('linked'));
    expect(ids, isNot(contains('unrelated')));
    final main = hits.firstWhere((h) => h.id == 'main');
    final linked = hits.firstWhere((h) => h.id == 'linked');
    expect(linked.score, lessThan(main.score));
  });
}
