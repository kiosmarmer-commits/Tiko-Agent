import 'dart:io';

import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late String registryPath;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('profile_store_test');
    registryPath = '${tmp.path}/profiles.json';
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  ProfileStore store() => ProfileStore(registryPath: registryPath);

  Profile profile(String name, {String? home, String description = ''}) =>
      Profile(
        name: name,
        home: home ?? '${tmp.path}/profiles/$name',
        description: description,
        createdAt: '2026-12-05T00:00:00.000Z',
      );

  test('load tanpa registry mengembalikan registry kosong', () {
    final registry = store().load();
    expect(registry.profiles, isEmpty);
    expect(registry.active, isNull);
  });

  test('upsert + load roundtrip, disimpan terurut nama', () async {
    final s = store();
    await s.upsert(profile('kerja'));
    await s.upsert(profile('pribadi'));
    await s.upsert(profile('anje'));
    final registry = s.load();
    expect(registry.profiles.map((e) => e.name).toList(),
        ['anje', 'kerja', 'pribadi']);
    expect(registry.active, isNull);
  });

  test('setActive + resolve prioritas flag > env > active', () async {
    final s = store();
    await s.upsert(profile('kerja'));
    await s.upsert(profile('pribadi'));
    await s.setActive('kerja');

    final viaActive =
        await s.resolve(env: const {'TIKO_PROFILE': ''});
    expect(viaActive!.profile.name, 'kerja');

    final viaEnv = await s.resolve(env: const {'TIKO_PROFILE': 'pribadi'});
    expect(viaEnv!.profile.name, 'pribadi');

    final viaFlag = await s.resolve(
        flag: 'kerja', env: const {'TIKO_PROFILE': 'pribadi'});
    expect(viaFlag!.profile.name, 'kerja');

    expect(await s.resolve(env: const {}), isNotNull,
        reason: 'registry active tetap dipakai tanpa flag/env');
  });

  test('resolve tanpa registry/active/env/flag mengembalikan null', () async {
    final s = store();
    await s.upsert(profile('kerja'));
    expect(await s.resolve(env: const {}), isNull);
  });

  test('configPath resolusi = <home>/config/agent.yaml', () async {
    final s = store();
    await s.upsert(profile('kerja'));
    final resolved = await s.resolve(flag: 'kerja');
    expect(resolved!.configPath, endsWith('/config/agent.yaml'));
    expect(resolved.configPath,
        contains('${tmp.path}/profiles/kerja'));
  });

  test('resolve profil tidak dikenal fail-closed + daftar tersedia',
      () async {
    final s = store();
    await s.upsert(profile('kerja'));
    expect(
      () => s.resolve(flag: 'tidak-ada'),
      throwsA(predicate((e) =>
          e is ProfileStoreException &&
          e.toString().contains('kerja'))),
    );
  });

  test('resolve menandai envConflict bila TIKO_HOME/TIKO_CONFIG disetel',
      () async {
    final s = store();
    await s.upsert(profile('kerja'));
    final conflict = await s.resolve(
        flag: 'kerja',
        env: const {'TIKO_HOME': '/tmp/legacy', 'TIKO_CONFIG': '/x.yaml'});
    expect(conflict!.envConflict, isTrue);
    final bersih = await s.resolve(flag: 'kerja', env: const {});
    expect(bersih!.envConflict, isFalse);
  });

  test('nama profil tidak valid ditolak (traversal, huruf besar, spasi)',
      () async {
    final s = store();
    for (final name in ['../esc', 'Kerja', 'ada spasi', '', 'a/b', '.']) {
      await expectLater(
        s.upsert(profile(name)),
        throwsA(isA<ProfileStoreException>()),
        reason: 'nama "$name" harus ditolak',
      );
    }
  });

  test('home nested antar-profil ditolak dua arah', () async {
    final s = store();
    await s.upsert(profile('kerja', home: '${tmp.path}/root/kerja'));
    await expectLater(
      s.upsert(profile('nested', home: '${tmp.path}/root/kerja/sub')),
      throwsA(isA<ProfileStoreException>()),
    );
    await expectLater(
      s.upsert(profile('induk', home: '${tmp.path}/root')),
      throwsA(isA<ProfileStoreException>()),
    );
    await expectLater(
      s.upsert(profile('duplikat', home: '${tmp.path}/root/kerja')),
      throwsA(isA<ProfileStoreException>()),
    );
  });

  test('home default ditolak sebagai home profil', () async {
    final env = {'TIKO_HOME': '${tmp.path}/default-home'};
    final s = ProfileStore(
        registryPath: defaultProfileRegistryPath(env: env), env: env);
    await expectLater(
      s.upsert(Profile(
        name: 'sama',
        home: '${tmp.path}/default-home',
        createdAt: 'x',
      )),
      throwsA(isA<ProfileStoreException>()),
    );
  });

  test('registry korup (JSON rusak) fail-closed, tidak ditimpa otomatis',
      () async {
    File(registryPath).writeAsStringSync('{ bukan json');
    final s = store();
    expect(() => s.load(), throwsA(isA<ProfileStoreException>()));
    await expectLater(
      s.upsert(profile('baru')),
      throwsA(isA<ProfileStoreException>()),
    );
    expect(File(registryPath).readAsStringSync(), '{ bukan json',
        reason: 'registry korup tidak boleh ditimpa diam-diam');
  });

  test('registry korup (active tidak ada di daftar) fail-closed', () async {
    File(registryPath).writeAsStringSync(
        '{"version":1,"active":"hilang","profiles":[]}');
    expect(() => store().load(), throwsA(isA<ProfileStoreException>()));
  });

  test('remove menghapus profil dan mengosongkan active bila sama',
      () async {
    final s = store();
    await s.upsert(profile('kerja'));
    await s.upsert(profile('pribadi'));
    await s.setActive('kerja');
    await s.remove('kerja');
    final registry = s.load();
    expect(registry.profiles.map((e) => e.name), ['pribadi']);
    expect(registry.active, isNull);
    await expectLater(
      s.remove('kerja'),
      throwsA(isA<ProfileStoreException>()),
    );
  });

  test('defaultAgentHome memakai TIKO_HOME lalu ~/.tiko-agent', () {
    expect(
      defaultAgentHome(env: {'TIKO_HOME': '/tmp/override'}),
      '/tmp/override',
    );
    final fallback = defaultAgentHome(env: {});
    expect(fallback, endsWith('.tiko-agent'));
  });

  test('penulisan registry atomik (tidak meninggalkan file .tmp)', () async {
    final s = store();
    await s.upsert(profile('kerja'));
    await s.setActive('kerja');
    expect(File('$registryPath.tmp').existsSync(), isFalse);
    final registry = s.load();
    expect(registry.active, 'kerja');
  });
}
