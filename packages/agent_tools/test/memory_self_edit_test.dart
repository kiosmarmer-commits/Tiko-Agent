import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

class _DeleterStore implements MemoryStore, OwnerScopedMemoryStore, MemoryFactDeleter {
  final facts = <String, Fact>{};

  @override
  Future<void> addMessage(Message m) async {}

  @override
  Future<void> afterTurn(Session session) async {}

  @override
  Future<List<MemoryHit>> search(String query, {int k = 8}) async {
    final q = query.toLowerCase();
    return [
      for (final f in facts.values)
        if (f.text.toLowerCase().contains(q))
          MemoryHit(
            id: f.id,
            text: f.text,
            score: 0.9,
            provenance: f.provenance,
            ownerKey: f.ownerKey,
          ),
    ];
  }

  @override
  Future<List<MemoryHit>> searchForOwner(
    String query, {
    required String ownerKey,
    int k = 8,
  }) async =>
      [
        for (final h in await search(query, k: k))
          if (h.ownerKey == ownerKey) h,
      ];

  @override
  Future<void> upsertFact(Fact f) async {
    facts[f.id] = f;
  }

  @override
  Future<Fact?> factById(String id) async => facts[id];

  @override
  Future<void> deleteFact(String id) async {
    facts.remove(id);
  }
}

class _PlainStore implements MemoryStore {
  @override
  Future<void> addMessage(Message m) async {}

  @override
  Future<void> afterTurn(Session session) async {}

  @override
  Future<List<MemoryHit>> search(String query, {int k = 8}) async => const [];

  @override
  Future<void> upsertFact(Fact f) async {}
}

/// Simulasi store dengan dedup tekstual ala InMemoryStore: upsert selalu
/// tercatat ke fakta lain — memverifikasi peringatan retarget di
/// memory_update.
class _DedupStore implements MemoryStore, MemoryFactDeleter {
  final facts = <String, Fact>{
    'f1': const Fact(id: 'f1', text: 'lama', ownerKey: 'u1'),
    'f2': const Fact(id: 'f2', text: 'lama mirip', ownerKey: 'u1'),
  };

  @override
  Future<void> addMessage(Message m) async {}

  @override
  Future<void> afterTurn(Session session) async {}

  @override
  Future<List<MemoryHit>> search(String query, {int k = 8}) async => const [];

  @override
  Future<void> upsertFact(Fact f) async {
    facts['f2'] = Fact(
      id: 'f2',
      text: f.text,
      ownerKey: f.ownerKey,
    );
  }

  @override
  Future<Fact?> factById(String id) async => facts[id];

  @override
  Future<void> deleteFact(String id) async {
    facts.remove(id);
  }
}

void main() {
  final session = Session(id: 's1', channel: 'cli', userKey: 'u1');
  final ctx = ToolContext(session: session, workspacePath: '.');

  test('memory_search exposes fact id for self-editing flows', () async {
    final store = _DeleterStore()
      ..facts['f1'] = const Fact(
        id: 'f1',
        text: 'User suka kopi',
        provenance: Provenance.user,
        ownerKey: 'u1',
      );
    final result = await MemorySearchTool(store).run({'query': 'kopi'}, ctx);
    expect(result.content, contains('f1'));
  });

  test('memory_update rewrites fact as pending agent candidate', () async {
    final store = _DeleterStore()
      ..facts['f1'] = const Fact(
        id: 'f1',
        text: 'User suka kopi',
        provenance: Provenance.user,
        state: 'active',
        ownerKey: 'u1',
      );
    final result = await MemoryUpdateTool(store).run({
      'id': 'f1',
      'text': 'User suka teh',
    }, ctx);
    expect(result.isError, isFalse);
    expect(store.facts['f1']!.text, 'User suka teh');
    expect(store.facts['f1']!.provenance, Provenance.agent);
    expect(store.facts['f1']!.state, 'pending');
  });

  test('memory_update warns when store dedups to another fact', () async {
    final result = await MemoryUpdateTool(_DedupStore()).run({
      'id': 'f1',
      'text': 'baru',
    }, ctx);
    expect(result.isError, isFalse);
    expect(result.content, contains('TIDAK berubah'));
  });

  test('memory_update validates text length', () async {
    final result = await MemoryUpdateTool(_DeleterStore()).run({
      'id': 'f1',
      'text': 'x' * 301,
    }, ctx);
    expect(result.isError, isTrue);
  });

  test('memory_forget deletes matching fact for the owner', () async {
    final store = _DeleterStore()
      ..facts['f1'] = const Fact(
        id: 'f1',
        text: 'User suka kopi',
        provenance: Provenance.user,
        ownerKey: 'u1',
      );
    final result = await MemoryForgetTool(store).run({
      'id': 'f1',
      'text': 'User suka kopi',
    }, ctx);
    expect(result.isError, isFalse);
    expect(store.facts.containsKey('f1'), isFalse);
  });

  test('memory_forget refuses mismatched text', () async {
    final store = _DeleterStore()
      ..facts['f1'] = const Fact(
        id: 'f1',
        text: 'User suka kopi',
        ownerKey: 'u1',
      );
    final result = await MemoryForgetTool(store).run({
      'id': 'f1',
      'text': 'teks lain',
    }, ctx);
    expect(result.isError, isTrue);
    expect(store.facts.containsKey('f1'), isTrue);
  });

  test('memory_forget refuses foreign-owner fact', () async {
    final store = _DeleterStore()
      ..facts['f2'] = const Fact(
        id: 'f2',
        text: 'Rahasia orang lain',
        ownerKey: 'u2',
      );
    final result = await MemoryForgetTool(store).run({
      'id': 'f2',
      'text': 'Rahasia orang lain',
    }, ctx);
    expect(result.isError, isTrue);
    expect(store.facts.containsKey('f2'), isTrue);
  });

  test('memory_forget fails closed on store without deletion', () async {
    final result = await MemoryForgetTool(_PlainStore()).run({
      'id': 'f1',
      'text': 'apa saja',
    }, ctx);
    expect(result.isError, isTrue);
    expect(result.content, contains('tidak mendukung penghapusan'));
  });
}
