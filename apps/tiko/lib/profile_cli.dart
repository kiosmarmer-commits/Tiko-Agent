import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tiko_runtime/tiko_runtime.dart';

/// Konfigurasi minimal untuk home profil baru — sama isinya dengan
/// bootstrap desktop (`DesktopDaemon.bootstrapConfig`) agar profil langsung
/// bisa dipakai `tiko chat` dengan provider mock sebelum disetel sungguhan.
const profileBootstrapConfig = '''
# Tiko Agent — konfigurasi profil minimal (di-generate `tiko profile create`).
# Ganti provider di bawah dengan provider sungguhan (lihat docs konfigurasi).
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
''';

/// Handler `tiko profile <sub> [...]` (M2 docs/30).
///
/// Sub-perintah: `list` (default), `show [NAME]`, `create NAME [--home PATH]
/// [--description TEKS]`, `use NAME`, `delete NAME [--purge] [--yes]`.
/// Mengembalikan exit code: 0 sukses, 1 gagal, 2 usage error.
///
/// Registry dibaca dari [registryPath] (default `<defaultHome>/profiles.json`).
/// Semua operasi fail-closed: registry korup / nama tidak valid / profil tidak
/// dikenal → pesan jelas + exit code, tanpa pernah menimpa registry korup.
Future<int> runProfileCommand({
  required List<String> args,
  required bool jsonOut,
  Map<String, String>? env,
  String? registryPath,
  bool? interactive,
}) async {
  final isInteractive = interactive ?? stdin.hasTerminal;
  final environment = env ?? Platform.environment;
  final store = ProfileStore(
    registryPath: registryPath ??
        defaultProfileRegistryPath(env: environment),
    env: environment,
  );

  void emitData(Object data, String text) {
    stdout.writeln(jsonOut ? jsonEncode(data) : text);
  }

  final sub = args.isEmpty ? 'list' : args.first;
  final rest = args.isEmpty ? const <String>[] : args.sublist(1);

  bool hasFlag(String name) => rest.contains(name);

  String? flagValue(String name) {
    final i = rest.indexOf(name);
    if (i == -1 || i + 1 >= rest.length) return null;
    return rest[i + 1];
  }

  switch (sub) {
    case 'list':
      ProfileRegistry registry;
      try {
        registry = store.load();
      } on ProfileStoreException catch (error) {
        stderr.writeln('$error');
        return 1;
      }
      final rows = registry.profiles
          .map((e) => {
                'name': e.name,
                'home': e.home,
                'description': e.description,
                'active': e.name == registry.active,
              })
          .toList();
      emitData({'active': registry.active, 'profiles': rows}, () {
        if (registry.profiles.isEmpty) return '(belum ada profil)';
        return registry.profiles.map((e) {
          final marker = e.name == registry.active ? '*' : ' ';
          final desc = e.description.isEmpty ? '' : '  ${e.description}';
          return '$marker ${e.name.padRight(16)} ${e.home}$desc';
        }).join('\n');
      }());
      return 0;

    case 'show':
      ProfileRegistry registry;
      try {
        registry = store.load();
      } on ProfileStoreException catch (error) {
        stderr.writeln('$error');
        return 1;
      }
      final name = rest.isNotEmpty ? rest.first : (registry.active ?? '');
      if (name.isEmpty) {
        stderr.writeln('Tidak ada profil aktif. '
            'Pakai `tiko profile show NAME` atau `tiko profile use NAME`.');
        return 2;
      }
      for (final e in registry.profiles) {
        if (e.name == name) {
          emitData({
            'profile': {
              ...e.toJson(),
              'active': e.name == registry.active,
              'configPath': p.join(e.home, 'config', 'agent.yaml'),
            },
          }, () {
            final desc = e.description.isEmpty ? '' : '\n  deskripsi : ${e.description}';
            return 'profil    : ${e.name}${e.name == registry.active ? ' (aktif)' : ''}\n'
                '  home      : ${e.home}\n'
                '  config    : ${p.join(e.home, "config", "agent.yaml")}'
                '$desc';
          }());
          return 0;
        }
      }
      stderr.writeln('Profil tidak dikenal: $name. '
          'Lihat `tiko profile list`.');
      return 1;

    case 'create':
      if (rest.isEmpty || rest.first.startsWith('-')) {
        stderr.writeln('Pemakaian: tiko profile create NAME '
            '[--home PATH] [--description TEKS]');
        return 2;
      }
      final name = rest.first;
      final homeArg = flagValue('--home');
      final description = flagValue('--description') ?? flagValue('--desc');
      final home = homeArg != null && homeArg.isNotEmpty
          ? p.normalize(p.absolute(homeArg))
          : p.normalize(p.absolute(p.join(
              defaultAgentHome(env: environment), 'profiles', name)));
      try {
        await store.upsert(Profile(
          name: name,
          home: home,
          description: description ?? '',
          createdAt: DateTime.now().toUtc().toIso8601String(),
        ));
      } on ProfileStoreException catch (error) {
        stderr.writeln('$error');
        return 1;
      }
      final configPath = p.join(home, 'config', 'agent.yaml');
      final configDir = Directory(p.dirname(configPath));
      if (!configDir.existsSync()) configDir.createSync(recursive: true);
      final configFile = File(configPath);
      if (!configFile.existsSync()) {
        configFile.writeAsStringSync(profileBootstrapConfig);
      }
      final dataDir = Directory(p.join(home, 'data'));
      if (!dataDir.existsSync()) dataDir.createSync(recursive: true);
      emitData({'ok': true, 'profile': {'name': name, 'home': home}},
          'Profil dibuat: $name\n'
          '  home  : $home\n'
          '  config: $configPath\n'
          'Aktifkan sesi berikutnya: TIKO_PROFILE=$name atau tiko profile use $name');
      return 0;

    case 'use':
      if (rest.isEmpty) {
        stderr.writeln('Pemakaian: tiko profile use NAME');
        return 2;
      }
      try {
        await store.setActive(rest.first);
      } on ProfileStoreException catch (error) {
        stderr.writeln('$error');
        return 1;
      }
      emitData({'ok': true, 'active': rest.first},
          'Profil aktif (berlaku untuk perintah baru): ${rest.first}\n'
          'Daemon yang sedang jalan perlu `tiko daemon restart` agar memakai '
          'profil baru.');
      return 0;

    case 'delete':
      if (rest.isEmpty || rest.first.startsWith('-')) {
        stderr.writeln('Pemakaian: tiko profile delete NAME [--purge] [--yes]');
        return 2;
      }
      final name = rest.first;
      final purge = hasFlag('--purge');
      final yes = hasFlag('--yes');
      try {
        final registry = store.load();
        Profile? target;
        for (final e in registry.profiles) {
          if (e.name == name) {
            target = e;
            break;
          }
        }
        if (target == null) {
          stderr.writeln('Profil tidak dikenal: $name. '
              'Lihat `tiko profile list`.');
          return 1;
        }
        if (purge) {
          final home = p.normalize(p.absolute(target.home));
          final registryFile =
              p.normalize(p.absolute(store.registryPath));
          if (home == registryFile || p.isWithin(home, registryFile)) {
            stderr.writeln('Ditolak: --purge tidak boleh menghapus lokasi '
                'registry profil ($registryFile).');
            return 1;
          }
          if (!yes) {
            if (!isInteractive) {
              stderr.writeln('--purge butuh konfirmasi: tambahkan --yes '
                  '(non-interaktif) atau jalankan di terminal interaktif.');
              return 2;
            }
            stdout.write('Hapus SELURUH isi home profil "$name" '
                '(${target.home})? Ketik nama profil untuk konfirmasi: ');
            final answer = stdin.readLineSync()?.trim();
            if (answer != name) {
              stderr.writeln('Dibatalkan.');
              return 1;
            }
          }
          final dir = Directory(home);
          if (dir.existsSync()) {
            await dir.delete(recursive: true);
          }
        }
        await store.remove(name);
      } on ProfileStoreException catch (error) {
        stderr.writeln('$error');
        return 1;
      }
      emitData({'ok': true, 'deleted': name, 'purged': purge},
          purge ? 'Profil dihapus beserta home-nya: $name'
              : 'Profil di-unregister (home tidak disentuh): $name');
      return 0;

    default:
      stderr.writeln('Sub-perintah profil tidak dikenal: $sub. '
          'Tersedia: list, show, create, use, delete.');
      return 2;
  }
}

/// Resolusi profil aktif untuk run CLI non-`profile` (docs/30 §2.2).
/// Melempar [ProfileStoreException] bila registry korup / profil tidak
/// dikenal — pemanggil wajib fail-closed.
Future<ResolvedProfile> resolveRunProfile({
  required String flagProfile,
  Map<String, String>? env,
  String? registryPath,
}) async {
  final environment = env ?? Platform.environment;
  final store = ProfileStore(
    registryPath:
        registryPath ?? defaultProfileRegistryPath(env: environment),
    env: environment,
  );
  final resolved = await store.resolve(flag: flagProfile);
  if (resolved == null) {
    throw ProfileStoreException('Profil tidak ditemukan: $flagProfile');
  }
  return resolved;
}
