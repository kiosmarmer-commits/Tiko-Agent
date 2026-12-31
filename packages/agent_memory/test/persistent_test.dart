import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late PersistentMemoryStore store;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('agent_mem_');
    store = PersistentMemoryStore(dataDir: tmp.path);
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  test('persist fact and reload', () async {
    await store.upsertFact(
      const Fact(
        id: '1',
        text: 'Nama pengguna adalah Budi',
        kind: 'preference',
        importance: 0.9,
      ),
    );
    final hits = await store.search('Budi');
    expect(hits, isNotEmpty);

    final store2 = PersistentMemoryStore(dataDir: tmp.path);
    final hits2 = await store2.search('Budi');
    expect(hits2, isNotEmpty);
    expect(hits2.first.text, contains('Budi'));
  });

  test('deleting a fact removes it from JSON persistence and FTS', () async {
    await store.upsertFact(const Fact(
      id: 'delete-me',
      text: 'Temporary preference about blue color',
      provenance: Provenance.user,
      state: 'active',
    ));
    expect(await store.deleteFact('delete-me'), isTrue);
    expect(await store.deleteFact('delete-me'), isFalse);
    final reloaded = PersistentMemoryStore(dataDir: tmp.path);
    expect(await reloaded.search('blue color'), isEmpty);
  });

  test('messages append', () async {
    await store.addMessage(
      Message(sessionId: 's1', role: 'user', content: 'halo'),
    );
    await store.addMessage(
      Message(sessionId: 's1', role: 'assistant', content: 'hai'),
    );
    final msgs = await store.loadMessages('s1');
    expect(msgs, hasLength(2));
  });

  test('provenance, confidence, TTL and state survive JSON reload', () async {
    await store.upsertFact(const Fact(
      id: 'trust-record',
      text: 'Prefer Indonesian language',
      provenance: Provenance.user,
      confidence: 0.93,
      ttlDays: 90,
      state: 'active',
    ));
    final reloaded = PersistentMemoryStore(dataDir: tmp.path);
    final hit = (await reloaded.search('Indonesian language')).single;
    expect(hit.provenance, Provenance.user);
    expect(hit.confidence, 0.93);
    expect(hit.ttlDays, 90);
    expect(hit.state, 'active');
  });

  test('colliding legacy session filenames never mix message histories', () async {
    // Both IDs map to "team_alice.jsonl" under the legacy filename sanitizer.
    const firstSession = 'team/alice';
    const secondSession = 'team_alice';

    await store.addMessage(
      Message(
        sessionId: firstSession,
        role: 'user',
        content: 'private note for slash session',
      ),
    );
    await store.addMessage(
      Message(
        sessionId: secondSession,
        role: 'user',
        content: 'private note for underscored session',
      ),
    );

    final reloaded = PersistentMemoryStore(dataDir: tmp.path);
    final first = await reloaded.loadMessages(firstSession);
    final second = await reloaded.loadMessages(secondSession);

    expect(first.map((m) => m.content), ['private note for slash session']);
    expect(second.map((m) => m.content), ['private note for underscored session']);
    expect(first.every((m) => m.sessionId == firstSession), isTrue);
    expect(second.every((m) => m.sessionId == secondSession), isTrue);
  });

  test('legacy message rows without a session id are not attributed', () async {
    final file = File('${tmp.path}/messages/team_alice.jsonl');
    await file.writeAsString(
      '${jsonEncode({'role': 'user', 'content': 'unattributed legacy row'})}\\n',
      mode: FileMode.append,
    );

    final reloaded = PersistentMemoryStore(dataDir: tmp.path);
    expect(await reloaded.loadMessages('team_alice'), isEmpty);
  });

  test('review persists state and provenance without losing fact data', () async {
    await store.upsertFact(const Fact(
      id: 'review-me',
      text: 'Candidate fact with valid-from metadata',
      provenance: Provenance.agent,
      state: 'pending',
      ttlDays: 14,
    ));

    expect(await store.reviewFact(
      'review-me',
      state: 'active',
      provenance: Provenance.user,
    ), isTrue);
    final reloaded = PersistentMemoryStore(dataDir: tmp.path);
    final reviewed = await reloaded.factById('review-me');
    expect(reviewed?.state, 'active');
    expect(reviewed?.provenance, Provenance.user);
    expect(reviewed?.ttlDays, 14);
    expect(reviewed?.text, contains('valid-from'));
  });

  test('JSON backend accepts ordinary password mention but rejects credentials', () async {
    await store.upsertFact(const Fact(
      id: 'wifi-note',
      text: 'saya lupa password wifi rumah',
    ));
    expect((await store.factById('wifi-note'))?.text, contains('password'));
    await expectLater(
      store.upsertFact(const Fact(
        id: 'credential-note',
        text: 'password: hunter2',
      )),
      throwsArgumentError,
    );
  });

}
