import 'dart:convert';
import 'dart:io';

import 'package:agent_memory/agent_memory.dart';
import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

MemoryRecord rec(
  String id,
  String text, {
  String? ownerKey,
  List<String> tags = const [],
}) =>
    MemoryRecord(
      id: id,
      text: text,
      score: 0.0,
      ownerKey: ownerKey,
      tags: tags,
      createdAt: DateTime.utc(2026, 12, 1),
    );

void main() {
  group('HolographicMemoryProvider', () {
    late Directory dir;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('holo_test');
    });
    tearDown(() {
      dir.deleteSync(recursive: true);
    });

    test('search memberi peringkat rekaman dengan token paling cocok',
        () async {
      final p = HolographicMemoryProvider(
          path: '${dir.path}/holo.json', dimensions: 4096);
      await p.upsert(rec('1', 'deploy aplikasi flutter ke server produksi'));
      await p.upsert(rec('2', 'resep kue cokelat dengan mentega'));
      await p.upsert(rec('3', 'deploy pipeline staging otomatis'));

      final res = await p.search('deploy aplikasi', k: 3);
      expect(res, isNotEmpty);
      expect(res.first.id, anyOf('1', '3'));
      expect(res.any((r) => r.id == '2'), isFalse);
    });

    test('query tanpa token relevan tidak mengembalikan apa pun', () async {
      final p = HolographicMemoryProvider(
          path: '${dir.path}/holo.json', dimensions: 4096);
      await p.upsert(rec('1', 'resep kue cokelat'));
      expect(await p.search('blockchain quantum', k: 5), isEmpty);
    });

    test('state persisten: muat ulang dari disk tetap bisa dicari',
        () async {
      final path = '${dir.path}/holo.json';
      final p = HolographicMemoryProvider(path: path, dimensions: 128);
      await p.upsert(rec('a', 'password vault dinonaktifkan sementara'));
      await p.forget('a');

      final p2 = HolographicMemoryProvider(path: path, dimensions: 128);
      await p2.upsert(rec('b', 'backup database mingguan berjalan'));
      final res = await p2.search('backup database');
      expect(res.map((r) => r.id), contains('b'));
      expect(res.map((r) => r.id), isNot(contains('a')));
    });

    test('ownerKey memfilter hasil', () async {
      final p = HolographicMemoryProvider(
          path: '${dir.path}/holo.json', dimensions: 128);
      await p.upsert(rec('x', 'rahasia tim merah', ownerKey: 'merah'));
      await p.upsert(rec('y', 'rahasia tim biru', ownerKey: 'biru'));
      final res = await p.search('rahasia tim', ownerKey: 'merah');
      expect(res.map((r) => r.id), everyElement('x'));
    });
  });

  group('Memex8MemoryProvider', () {
    late Directory dir;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('memex8_test');
    });
    tearDown(() {
      dir.deleteSync(recursive: true);
    });

    test('working memory evict LRU: slot ke-9 menggusur yang terlama',
        () async {
      final p = Memex8MemoryProvider(path: '${dir.path}/m8.json');
      for (var i = 1; i <= 9; i++) {
        await p.upsert(rec('$i', 'fakta nomor $i tentang tiko'));
      }
      expect(p.slotIds, hasLength(8));
      expect(p.slotIds, isNot(contains('1')));
      expect(p.slotIds, contains('9'));
      expect(p.archiveLength, 9);
    });

    test('arsip episodic tetap ter-search meski sudah di-evict', () async {
      final p = Memex8MemoryProvider(path: '${dir.path}/m8.json');
      await p.upsert(rec('lama', 'keputusan arsitektur ganti ke sqlite'));
      for (var i = 1; i <= 12; i++) {
        await p.upsert(rec('n$i', 'noise filler item $i'));
      }
      expect(p.slotIds, isNot(contains('lama')));
      final res = await p.search('keputusan arsitektur ganti ke sqlite');
      expect(res.map((r) => r.id), contains('lama'));
    });

    test('decay recency stabil untuk usia besar (regresi Taylor negatif)',
        () async {
      // Regresi docs/57: implementasi Taylor terpotong dari 2^x menghasilkan
      // nilai NEGATIF untuk usia >= ~10.54 half-life, sehingga rekaman lama
      // hilang dari hasil search. Test ini menginjeksi now() 40 hari setelah
      // createdAt sehingga GAGAL deterministik pada kode lama dan LULUS pada
      // exp stabil (2^-40 ~ 9e-13 > 0).
      final base = DateTime.utc(2026, 12, 1);
      final p = Memex8MemoryProvider(
        path: '${dir.path}/m8-stable.json',
        now: () => base.add(const Duration(days: 40)),
      );
      await p.upsert(rec('lama', 'keputusan arsitektur ganti ke sqlite'));
      for (var i = 1; i <= 12; i++) {
        await p.upsert(rec('n$i', 'noise filler item $i'));
      }
      expect(p.slotIds, isNot(contains('lama')));
      final res = await p.search('keputusan arsitektur ganti ke sqlite');
      expect(res.map((r) => r.id), contains('lama'));
      expect(res.first.score, greaterThan(0.0));
    });

    test('query tidak cocok tetap kosong', () async {
      final p = Memex8MemoryProvider(path: '${dir.path}/m8.json');
      await p.upsert(rec('1', 'jadwal sprint tiap rabu'));
      expect(await p.search('seluruhnya tidak berhubungan xyz'), isEmpty);
    });

    test('persistensi LRU dan arsip', () async {
      final path = '${dir.path}/m8.json';
      final p = Memex8MemoryProvider(path: path);
      for (var i = 1; i <= 9; i++) {
        await p.upsert(rec('$i', 'item $i unik'));
      }
      final p2 = Memex8MemoryProvider(path: path);
      expect(p2.slotIds, hasLength(8));
      expect(p2.slotIds, isNot(contains('1')));
      expect(p2.archiveLength, 9);
    });

    test('ownerKey memfilter hasil arsip', () async {
      final p = Memex8MemoryProvider(path: '${dir.path}/m8.json');
      await p.upsert(rec('a', 'catatan admin khusus', ownerKey: 'admin'));
      await p.upsert(rec('b', 'catatan user biasa', ownerKey: 'user'));
      final res = await p.search('catatan', ownerKey: 'user');
      expect(res.map((r) => r.id), everyElement('b'));
    });
  });

  group('NexusMemoryProvider', () {
    late Directory dir;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('nexus_test');
    });
    tearDown(() {
      dir.deleteSync(recursive: true);
    });

    test('parseTriple menerima format panah dan menolak teks biasa',
        () {
      final ok = NexusMemoryProvider.parseTriple('Alice -> bekerja_di -> Acme');
      expect(ok, isNotNull);
      expect(ok!.subject, 'Alice');
      expect(ok.relation, 'bekerja_di');
      expect(ok.object, 'Acme');
      expect(NexusMemoryProvider.parseTriple('kalimat biasa tanpa panah'),
          isNull);
      expect(
          NexusMemoryProvider.parseTriple('a -> b'), isNull);
    });

    test('search BFS: fakta dua hop ditemukan dari entitas query',
        () async {
      final p = NexusMemoryProvider(path: '${dir.path}/nexus.json');
      await p.upsert(rec('f1', 'Alice -> bekerja_di -> Acme'));
      await p.upsert(rec('f2', 'Acme -> berkantor_di -> Jakarta'));
      await p.upsert(rec('f3', 'Bob -> bekerja_di -> Globex'));
      final res = await p.search('Alice', k: 5);
      final ids = res.map((r) => r.id).toSet();
      expect(ids, contains('f1'));
      expect(ids, contains('f2'));
      expect(ids, isNot(contains('f3')));
    });

    test('teks non-triple diabaikan saat upsert', () async {
      final p = NexusMemoryProvider(path: '${dir.path}/nexus.json');
      await p.upsert(rec('plain', 'catatan biasa tanpa struktur'));
      expect(await p.search('catatan biasa'), isEmpty);
    });

    test('forget menghapus fakta dan membuatnya tak ter-search lagi',
        () async {
      final p = NexusMemoryProvider(path: '${dir.path}/nexus.json');
      await p.upsert(rec('f1', 'Alice -> bekerja_di -> Acme'));
      final before = await p.search('Alice');
      expect(before, isNotEmpty);
      await p.forget('f1');
      final after = await p.search('Alice');
      expect(after.map((r) => r.id), isNot(contains('f1')));
    });

    test('persistensi graph', () async {
      final path = '${dir.path}/nexus.json';
      final p = NexusMemoryProvider(path: path);
      await p.upsert(rec('f1', 'Alice -> bekerja_di -> Acme'));
      final p2 = NexusMemoryProvider(path: path);
      final res = await p2.search('Alice');
      expect(res.map((r) => r.id), contains('f1'));
    });

    test('ownerKey memfilter traversal', () async {
      final p = NexusMemoryProvider(path: '${dir.path}/nexus.json');
      await p.upsert(rec('f1', 'Alice -> bekerja_di -> Acme',
          ownerKey: 'tim-a'));
      await p.upsert(rec('f2', 'Alice -> menikahi -> Bob', ownerKey: 'tim-b'));
      final res = await p.search('Alice', ownerKey: 'tim-b');
      expect(res.map((r) => r.id), everyElement('f2'));
    });
  });

  group('MemobaseMemoryProvider', () {
    test('fail-closed tanpa API key', () {
      expect(
        () => MemobaseMemoryProvider(
            apiKey: '', httpClient: MockClient((_) async => http.Response('{}', 200))),
        throwsStateError,
      );
    });

    test('upsert POST ke /v1/memories dengan shape benar', () async {
      final requests = <http.Request>[];
      final client = MockClient((req) async {
        requests.add(req);
        return http.Response('{"ok":true}', 200);
      });
      final p = MemobaseMemoryProvider(
          apiKey: 'k-test', httpClient: client, baseUrl: 'https://x.test');
      await p.upsert(rec('id1', 'isi catatan', ownerKey: 'o1'));
      expect(requests, hasLength(1));
      final req = requests.single;
      expect(req.method, 'POST');
      expect(req.url.toString(), 'https://x.test/v1/memories');
      expect(req.headers['Authorization'], 'Bearer k-test');
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['project_id'], 'default');
      expect(body['id'], 'id1');
      expect(body['text'], 'isi catatan');
      expect(body['owner_key'], 'o1');
    });

    test('search POST /v1/memories/search dan parse hasil', () async {
      final requests = <http.Request>[];
      final client = MockClient((req) async {
        requests.add(req);
        return http.Response(
            jsonEncode({
              'results': [
                {
                  'id': 'r1',
                  'text': 'hasil pencarian',
                  'score': 0.9,
                  'owner_key': 'o1',
                  'tags': ['t'],
                  'created_at': '2026-12-01T00:00:00Z',
                },
              ],
            }),
            200);
      });
      final p = MemobaseMemoryProvider(
          apiKey: 'k-test', httpClient: client, baseUrl: 'https://x.test');
      final res = await p.search('cari', k: 3, ownerKey: 'o1');
      expect(requests.single.url.toString(),
          'https://x.test/v1/memories/search');
      final body =
          jsonDecode(requests.single.body) as Map<String, dynamic>;
      expect(body['query'], 'cari');
      expect(body['limit'], 3);
      expect(body['owner_key'], 'o1');
      expect(res, hasLength(1));
      expect(res.single.id, 'r1');
      expect(res.single.score, closeTo(0.9, 1e-9));
    });

    test('forget DELETE dan HTTP >= 400 fail-closed', () async {
      var deleted = '';
      final client = MockClient((req) async {
        if (req.method == 'DELETE') {
          deleted = req.url.toString();
          return http.Response('{}', 204);
        }
        return http.Response('{}', 500);
      });
      final p = MemobaseMemoryProvider(
          apiKey: 'k-test', httpClient: client, baseUrl: 'https://x.test');
      await p.forget('abc');
      expect(deleted, 'https://x.test/v1/memories/abc');
      await expectLater(p.search('x'), throwsStateError);
    });
  });

  test('file state holographic valid JSON dan bisa dibaca ulang', () async {
    final dir = Directory.systemTemp.createTempSync('holo_json');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/holo.json';
    final p = HolographicMemoryProvider(path: path, dimensions: 64);
    await p.upsert(rec('z', 'vektor holografik deterministik'));
    final raw = jsonDecode(File(path).readAsStringSync())
        as Map<String, dynamic>;
    expect((raw['records'] as Map<String, dynamic>).keys, contains('z'));
    expect(File('$path.tmp').existsSync(), isFalse);
  });
}
