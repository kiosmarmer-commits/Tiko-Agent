import 'package:agent_memory/agent_memory.dart';
import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  test('BM25F: term langka mengalahkan term umum', () async {
    final store = InMemoryStore();
    await store.upsertFact(const Fact(
      id: 'a',
      text: 'flume pipeline handles the event stream',
      importance: 0.5,
    ));
    await store.upsertFact(const Fact(
      id: 'b',
      text: 'the the the report about the system',
      importance: 0.5,
    ));
    await store.upsertFact(const Fact(
      id: 'c',
      text: 'the server stores the state',
      importance: 0.5,
    ));
    final hits = await store.search('flume', k: 3);
    expect(hits, isNotEmpty);
    expect(hits.first.id, 'a');
  });

  test('BM25F: tf sama, dokumen ringkas mengalahkan dokumen panjang',
      () async {
    final store = InMemoryStore();
    await store.upsertFact(const Fact(
      id: 'short',
      text: 'rollback deploy quickly',
      importance: 0.5,
    ));
    await store.upsertFact(const Fact(
      id: 'long',
      text: 'rollback plus a long tail of unrelated filler words that dilute '
          'the relative weight of every matching token inside this fact',
      importance: 0.5,
    ));
    final hits = await store.search('rollback', k: 2);
    expect(hits, hasLength(2));
    expect(hits.first.id, 'short');
  });

  test('BM25F: importance menguatkan ranking pada skor dasar setara',
      () async {
    final store = InMemoryStore();
    await store.upsertFact(const Fact(
      id: 'low',
      text: 'release checklist item alpha',
      importance: 0.1,
    ));
    await store.upsertFact(const Fact(
      id: 'high',
      text: 'release checklist item beta',
      importance: 1.0,
    ));
    final hits = await store.search('release checklist', k: 2);
    expect(hits, hasLength(2));
    expect(hits.first.id, 'high');
  });

  test('BM25F: field kind berbobot ikut diskor', () async {
    final store = InMemoryStore();
    await store.upsertFact(const Fact(
      id: 'pref',
      text: 'short answers preferred by user',
      kind: 'preference',
      importance: 0.5,
    ));
    await store.upsertFact(const Fact(
      id: 'fact',
      text: 'short answers preferred for reports',
      kind: 'fact',
      importance: 0.5,
    ));
    final hits = await store.search('preference', k: 2);
    expect(hits, hasLength(1));
    expect(hits.first.id, 'pref');
  });

  test('BM25F: skor dinormalisasi ke 1.0 pada hit terbaik', () async {
    final store = InMemoryStore();
    await store.upsertFact(const Fact(
      id: 'top',
      text: 'flume flume flume',
      importance: 1.0,
    ));
    await store.upsertFact(const Fact(
      id: 'other',
      text: 'unrelated note',
      importance: 0.5,
    ));
    final hits = await store.search('flume', k: 2);
    expect(hits, hasLength(1));
    expect(hits.first.id, 'top');
    expect(hits.first.score, closeTo(1.0, 1e-9));
  });

  test('BM25F: tie dipecah deterministik lewat id', () async {
    final store = InMemoryStore();
    await store.upsertFact(const Fact(
      id: 'zzz',
      text: 'identical body alpha',
      importance: 0.5,
    ));
    await store.upsertFact(const Fact(
      id: 'aaa',
      text: 'identical body beta',
      importance: 0.5,
    ));
    final hits = await store.search('identical body', k: 2);
    expect(hits.map((h) => h.id).toList(), ['aaa', 'zzz']);
  });
}
