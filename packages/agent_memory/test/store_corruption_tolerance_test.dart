import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

/// Rekaman upsert terakhir untuk assert meta yang ditulis ke vector index.
class _RecordingVectorIndex implements VectorIndex {
  String? lastId;
  List<double>? lastVector;
  Map<String, Object?>? lastMeta;

  @override
  Future<void> upsert(
    String id,
    List<double> v,
    Map<String, Object?> meta,
  ) async {
    lastId = id;
    lastVector = v;
    lastMeta = Map<String, Object?>.from(meta);
  }

  @override
  Future<List<VectorHit>> topK(List<double> q, int k) async => const [];
}

void main() {
  group('PersistentMemoryStore toleransi korup', () {
    late Directory tmp;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('agent_mem_tol_');
    });

    tearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    test(
      'satu entri fakta korup tidak menguarantina seluruh facts.json',
      () async {
        final good = jsonEncode({
          'id': 'f1',
          'text': 'Nama pengguna adalah Budi',
          'kind': 'preference',
          'importance': 0.9,
        });
        final bad = jsonEncode({'id': 'f2', 'importance': 0.5});
        File('${tmp.path}/facts.json').writeAsStringSync('[$good,\n$bad]');

        final store = PersistentMemoryStore(dataDir: tmp.path);
        await store.factById('f1');
        expect(
          store.facts.containsKey('f1'),
          isTrue,
          reason: 'fakta valid harus tetap dimuat',
        );
        expect(
          store.facts.containsKey('f2'),
          isFalse,
          reason: 'entri korup dilewati',
        );
        expect(
          File('${tmp.path}/facts.json.corrupt').existsSync(),
          isFalse,
          reason: 'file tidak boleh dikuarantina karena satu entri buruk',
        );
      },
    );

    test(
      'file facts.json yang tidak bisa di-decode tetap dikuarantina',
      () async {
        File('${tmp.path}/facts.json').writeAsStringSync('{bukan json');
        final store = PersistentMemoryStore(dataDir: tmp.path);
        await store.factById('x');
        expect(store.facts, isEmpty);
        expect(File('${tmp.path}/facts.json.corrupt').existsSync(), isTrue);
      },
    );
  });

  group('InMemoryStore konsistensi vektor konflik', () {
    test('vector index di-update dengan teks pemenang konflik', () async {
      final idx = _RecordingVectorIndex();
      Future<List<double>> embedder(String text) async => switch (text) {
        "ingat bahwa alamat kantor pusat kiosmarmer berada di jakarta selatan dekat stasiun manggarai depan gedung biru lantai tiga andi" =>
          [1.0, 0.0],
        _ => [0.0, 1.0],
      };
      final store = InMemoryStore(vectorIndex: idx, embedder: embedder);

      await store.upsertFact(
        const Fact(
          id: 'a',
          text:
              'ingat bahwa alamat kantor pusat kiosmarmer berada di jakarta selatan dekat stasiun manggarai depan gedung biru lantai tiga andi',
          provenance: Provenance.user,
        ),
      );
      // Fakta baru berasal web (tidak dipercaya) → pemenang konflik = lama.
      await store.upsertFact(
        const Fact(
          id: 'b',
          text:
              'ingat bahwa alamat kantor pusat kiosmarmer berada di jakarta selatan dekat stasiun manggarai depan gedung biru lantai tiga budi',
          provenance: Provenance.web,
        ),
      );

      expect(
        store.facts['a']?.text,
        'ingat bahwa alamat kantor pusat kiosmarmer berada di jakarta selatan dekat stasiun manggarai depan gedung biru lantai tiga andi',
      );
      expect(idx.lastId, 'a');
      expect(
        idx.lastMeta?['text'],
        'ingat bahwa alamat kantor pusat kiosmarmer berada di jakarta selatan dekat stasiun manggarai depan gedung biru lantai tiga andi',
        reason:
            'meta teks di vector index harus teks pemenang, bukan teks '
            'fakta baru yang kalah konflik',
      );
      expect(idx.lastMeta?['owner_key'], isNull);
    });
  });

  group('FileSessionStore toleransi korup', () {
    late Directory tmp;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('agent_fs_tol_');
    });

    tearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    test(
      'satu entri sesi korup tidak menguarantina seluruh sessions.json',
      () async {
        final f = File('${tmp.path}/sessions.json');
        await f.writeAsString(
          jsonEncode({
            'version': 1,
            'sessions': {
              's-ok': {
                'channel': 'telegram',
                'user': 'u1',
                'turns': 1,
                'messages': [
                  {'role': 'user', 'content': 'halo'},
                ],
              },
              's-bad': {
                'channel': 'telegram',
                'user': 'u1',
                'turns': 1,
                'messages': [
                  {'content': 'tanpa role'},
                ],
              },
            },
          }),
        );

        final store = FileSessionStore(path: f.path);
        final ok = await store.get('s-ok');
        expect(ok, isNotNull, reason: 'sesi valid harus tetap dimuat');
        final bad = await store.get('s-bad');
        expect(bad, isNull, reason: 'entri sesi korup dilewati');
        expect(
          Directory(tmp.path).listSync().whereType<File>().any(
            (e) => e.path.contains('.corrupt'),
          ),
          isFalse,
          reason: 'file tidak boleh dikuarantina',
        );
      },
    );
  });
}
