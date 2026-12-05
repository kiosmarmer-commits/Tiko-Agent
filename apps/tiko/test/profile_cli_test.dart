import 'dart:convert';
import 'dart:io';

import 'package:tiko/profile_cli.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late String defaultHome;
  late String registryPath;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('profile_cli_test');
    defaultHome = '${tmp.path}/home';
    Directory(defaultHome).createSync(recursive: true);
    registryPath = '$defaultHome/profiles.json';
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  Map<String, String> env() => {'TIKO_HOME': defaultHome};

  Future<int> run(List<String> args, {bool jsonOut = false}) =>
      runProfileCommand(
        args: args,
        jsonOut: jsonOut,
        env: env(),
        registryPath: registryPath,
        interactive: false,
      );

  test('create membuat profil + bootstrap config/data terisolasi', () async {
    final code = await run(['create', 'kerja', '--description', 'Akun kantor']);
    expect(code, 0);
    final config = File('$defaultHome/profiles/kerja/config/agent.yaml');
    expect(config.existsSync(), isTrue);
    expect(config.readAsStringSync(), contains('default_chat: mock'));
    expect(Directory('$defaultHome/profiles/kerja/data').existsSync(), isTrue);

    final registry =
        ProfileStore(registryPath: registryPath, env: env()).load();
    expect(registry.profiles.single.name, 'kerja');
    expect(registry.profiles.single.description, 'Akun kantor');
  });

  test('create dua kali dengan nama sama idempoten (home sama)', () async {
    await run(['create', 'kerja']);
    final code = await run(['create', 'kerja']);
    expect(code, 0);
    final registry =
        ProfileStore(registryPath: registryPath, env: env()).load();
    expect(registry.profiles, hasLength(1));
  });

  test('list menampilkan profil + penanda aktif (text dan --json)', () async {
    await run(['create', 'kerja']);
    await run(['use', 'kerja']);
    final code = await run(['list']);
    expect(code, 0);

    final jsonCode = await run(['list'], jsonOut: true);
    expect(jsonCode, 0);
  });

  test('use menandai aktif; show default menampilkan profil aktif',
      () async {
    await run(['create', 'kerja']);
    final code = await run(['use', 'kerja']);
    expect(code, 0);

    final registry =
        ProfileStore(registryPath: registryPath, env: env()).load();
    expect(registry.active, 'kerja');

    final showCode = await run(['show']);
    expect(showCode, 0);
  });

  test('show tanpa profil aktif → usage error', () async {
    await run(['create', 'kerja']);
    expect(await run(['show']), 2);
  });

  test('delete default hanya unregister (home tidak disentuh)', () async {
    await run(['create', 'kerja']);
    final config = File('$defaultHome/profiles/kerja/config/agent.yaml');
    expect(config.existsSync(), isTrue);

    final code = await run(['delete', 'kerja']);
    expect(code, 0);
    expect(config.existsSync(), isTrue,
        reason: 'tanpa --purge home harus tetap ada');
    final registry =
        ProfileStore(registryPath: registryPath, env: env()).load();
    expect(registry.profiles, isEmpty);
  });

  test('delete --purge tanpa --yes di non-TTY ditolak (fail-closed)',
      () async {
    await run(['create', 'kerja']);
    final code = await run(['delete', 'kerja', '--purge']);
    expect(code, 2);
    expect(Directory('$defaultHome/profiles/kerja').existsSync(), isTrue);
  });

  test('delete --purge --yes menghapus home + unregister', () async {
    await run(['create', 'kerja']);
    final code = await run(['delete', 'kerja', '--purge', '--yes']);
    expect(code, 0);
    expect(Directory('$defaultHome/profiles/kerja').existsSync(), isFalse);
    final registry =
        ProfileStore(registryPath: registryPath, env: env()).load();
    expect(registry.profiles, isEmpty);
  });

  test('--purge menolak home yang memuat file registry (defensif)',
      () async {
    File(registryPath).writeAsStringSync(jsonEncode({
      'version': 1,
      'active': null,
      'profiles': [
        {
          'name': 'nakal',
          'home': tmp.path,
          'description': '',
          'createdAt': '2026-12-05T00:00:00.000Z',
        }
      ],
    }));
    final code = await run(['delete', 'nakal', '--purge', '--yes']);
    expect(code, 1, reason: 'registry wajib selamat dari --purge');
    expect(File(registryPath).existsSync(), isTrue);
    expect(
        ProfileStore(registryPath: registryPath, env: env())
            .load()
            .profiles
            .map((e) => e.name),
        contains('nakal'));
  });

  test('sub-perintah tidak dikenal → exit 2', () async {
    expect(await run(['salah']), 2);
  });

  test('registry korup → semua sub-perintah fail-closed', () async {
    File(registryPath).writeAsStringSync('{ korup');
    expect(await run(['list']), 1);
    expect(await run(['create', 'baru']), 1);
    expect(await run(['use', 'baru']), 1);
  });

  test('resolusi run: flag profil mengarahkan configPath ke home profil',
      () async {
    await run(['create', 'kerja']);
    final resolved = await resolveRunProfile(
      flagProfile: 'kerja',
      env: env(),
    );
    expect(
      resolved.configPath,
      '$defaultHome/profiles/kerja/config/agent.yaml',
    );
    expect(resolved.envConflict, isFalse,
        reason: 'TIKO_HOME adalah lokasi registry normal, bukan konflik');

    final konflik = await resolveRunProfile(
      flagProfile: 'kerja',
      registryPath: registryPath,
      env: {
        ...env(),
        'TIKO_CONFIG': '/legacy/agent.yaml',
      },
    );
    expect(konflik.envConflict, isTrue,
        reason: 'TIKO_CONFIG ikut disetel → peringatan wajib');
    expect(konflik.configPath,
        '$defaultHome/profiles/kerja/config/agent.yaml',
        reason: 'profil menang atas env legacy');
  });

  test('resolusi run: profil tidak dikenal fail-closed', () async {
    await expectLater(
      resolveRunProfile(flagProfile: 'tidak-ada', env: env()),
      throwsA(isA<ProfileStoreException>()),
    );
  });
}
