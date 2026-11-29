import 'package:agent_memory/agent_memory.dart';
import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  test('R11: half-life aktif — fakta baru mengalahkan fakta identik lama',
      () async {
    final store = InMemoryStore(recencyHalfLifeDays: 7);
    await store.upsertFact(Fact(
      id: 'old',
      text: 'deploy checklist alpha',
      importance: 0.5,
      createdAt: DateTime.now().toUtc().subtract(const Duration(days: 70)),
    ));
    await store.upsertFact(Fact(
      id: 'new',
      text: 'deploy checklist beta',
      importance: 0.5,
      createdAt: DateTime.now().toUtc(),
    ));
    final hits = await store.search('deploy checklist', k: 2);
    expect(hits, hasLength(2));
    expect(hits.first.id, 'new');
    expect(hits.first.score, greaterThan(hits.last.score));
  });

  test('R11: tanpa half-life (default) urutan tetap deterministik per id',
      () async {
    final store = InMemoryStore();
    await store.upsertFact(Fact(
      id: 'old',
      text: 'deploy checklist alpha',
      importance: 0.5,
      createdAt: DateTime.now().toUtc().subtract(const Duration(days: 70)),
    ));
    await store.upsertFact(Fact(
      id: 'new',
      text: 'deploy checklist beta',
      importance: 0.5,
      createdAt: DateTime.now().toUtc(),
    ));
    final hits = await store.search('deploy checklist', k: 2);
    expect(hits, hasLength(2));
    expect(hits.map((h) => h.id).toList(), ['new', 'old']);
    expect(hits.first.score, closeTo(hits.last.score, 1e-9));
  });

  test('R11: fakta tanpa createdAt tetap muncul (tanpa peluruhan)', () async {
    final store = InMemoryStore(recencyHalfLifeDays: 7);
    await store.upsertFact(const Fact(
      id: 'legacy',
      text: 'deploy checklist gamma',
      importance: 0.5,
    ));
    final hits = await store.search('deploy', k: 1);
    expect(hits, hasLength(1));
    expect(hits.first.id, 'legacy');
  });
}
