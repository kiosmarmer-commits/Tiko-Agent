import 'dart:convert';
import 'dart:io';

import 'package:agent_security/agent_security.dart';
import 'package:path/path.dart' as p;
import 'package:tiko_runtime/tiko_runtime.dart';

/// Handler `tiko credential <sub> [...]` (R1, docs/31).
///
/// Sub-perintah: `list` (default), `show <ID|PROVIDER>`, `rotate <ID>`,
/// `revoke <ID> [--yes]`. Semua output menampilkan key dalam bentuk
/// dimasking — nilai asli tidak pernah keluar lewat CLI.
///
/// Lokasi storage default mengikuti home profil (docs/30):
/// `<home-profil>/data/credentials.json`. Tanpa `--profile`, dipakai
/// `TIKO_HOME` (default `~/.tiko-agent`). Override eksplisit via
/// `--storage PATH`.
///
/// Exit code: 0 sukses, 1 gagal, 2 usage error.
Future<int> runCredentialCommand({
  required List<String> args,
  required bool jsonOut,
  Map<String, String>? env,
  String? profile,
  String? storagePath,
  bool? interactive,
  void Function(String line)? out,
  void Function(String line)? errOut,
}) async {
  final isInteractive = interactive ?? stdin.hasTerminal;
  final environment = env ?? Platform.environment;
  final sink = out ?? stdout.writeln;
  final errSink = errOut ?? stderr.writeln;

  String resolvedStorage = storagePath ?? '';
  if (resolvedStorage.isEmpty) {
    var home = defaultAgentHome(env: environment);
    if (profile != null && profile.isNotEmpty) {
      final store = ProfileStore(
        registryPath: defaultProfileRegistryPath(env: environment),
        env: environment,
      );
      final Profile? target;
      try {
        final registry = store.load();
        Profile? found;
        for (final e in registry.profiles) {
          if (e.name == profile) {
            found = e;
            break;
          }
        }
        target = found;
      } on ProfileStoreException catch (error) {
        errSink('$error');
        return 1;
      }
      if (target == null) {
        errSink('Profil tidak dikenal: $profile. '
            'Lihat `tiko profile list`.');
        return 1;
      }
      home = target.home;
    }
    resolvedStorage = p.join(home, 'data', 'credentials.json');
  }

  final manager = CredentialManager(storagePath: resolvedStorage);
  try {
    await manager.initialize();
  } catch (error) {
    errSink('Gagal membaca storage kredensial ($resolvedStorage): '
        '$error');
    return 1;
  }

  void emitData(Object data, String text) {
    sink(jsonOut ? jsonEncode(data) : text);
  }

  final sub = args.isEmpty ? 'list' : args.first;
  final rest = args.isEmpty ? const <String>[] : args.sublist(1);

  bool hasFlag(String name) => rest.contains(name);

  switch (sub) {
    case 'list':
      final stats = manager.stats();
      if (stats.isEmpty) {
        emitData({'providers': const <dynamic>[]},
            '(tidak ada kredensial di $resolvedStorage)');
        return 0;
      }
      final rows = <Map<String, dynamic>>[];
      for (final s in stats) {
        for (final e in manager.entriesForProvider(s.provider)) {
          rows.add({'provider': s.provider, ...e.toJson()});
        }
      }
      emitData({'storage': resolvedStorage, 'credentials': rows}, () {
        final buf = StringBuffer('storage: $resolvedStorage');
        for (final s in stats) {
          buf.write('\n${s.provider} (${s.count} entri, '
              'dipakai ${s.totalUsage}x, gagal ${s.totalFailures}x)');
          for (final e in manager.entriesForProvider(s.provider)) {
            final j = e.toJson();
            buf.write('\n  ${j['id']}  ${j['name']}  ${j['masked_key']}');
          }
        }
        return buf.toString();
      }());
      return 0;

    case 'show':
      if (rest.isEmpty) {
        errSink('Pemakaian: tiko credential show <ID|PROVIDER>');
        return 2;
      }
      final key = rest.first;
      final byId = manager.findCredential(key);
      if (byId != null) {
        emitData(byId.toJson(), () {
          final j = byId.toJson();
          return 'id      : ${j['id']}\n'
              '  nama    : ${j['name']}\n'
              '  key     : ${j['masked_key']}\n'
              '  dibuat  : ${j['created_at']}\n'
              '  dipakai : ${j['usage_count']}x (gagal ${j['failures']}x)';
        }());
        return 0;
      }
      final entries = manager.entriesForProvider(key);
      if (entries.isEmpty) {
        errSink('ID/provider tidak dikenal: $key. '
            'Lihat `tiko credential list`.');
        return 1;
      }
      emitData({
        'provider': key,
        'credentials': [for (final e in entries) e.toJson()],
      }, () {
        return entries
            .map((e) => '${e.id}  ${e.name}  ${e.maskedKey}')
            .join('\n');
      }());
      return 0;

    case 'rotate':
      if (rest.isEmpty || rest.first.startsWith('-')) {
        errSink('Pemakaian: tiko credential rotate <ID>');
        return 2;
      }
      final id = rest.first;
      try {
        await manager.markRotated(id);
      } on StateError catch (error) {
        errSink('$error');
        return 1;
      }
      emitData({'ok': true, 'rotated': id},
          'Rotasi dicatat: $id\nUsia TTL disetel ulang — ganti nilai secret '
          'di penyedia sebelum mencatat rotasi di sini.');
      return 0;

    case 'revoke':
      if (rest.isEmpty || rest.first.startsWith('-')) {
        errSink('Pemakaian: tiko credential revoke <ID> [--yes]');
        return 2;
      }
      final id = rest.first;
      final yes = hasFlag('--yes');
      if (!yes) {
        if (!isInteractive) {
          errSink('revoke butuh konfirmasi: tambahkan --yes '
              '(non-interaktif) atau jalankan di terminal interaktif.');
          return 2;
        }
        stdout.write('Cabut kredensial $id? Ketik ID untuk konfirmasi: ');
        final answer = stdin.readLineSync()?.trim();
        if (answer != id) {
          errSink('Dibatalkan.');
          return 1;
        }
      }
      await manager.removeCredential(id);
      emitData({'ok': true, 'revoked': id}, 'Kredensial dicabut: $id');
      return 0;

    default:
      errSink('Sub-perintah credential tidak dikenal: $sub. '
          'Tersedia: list, show, rotate, revoke.');
      return 2;
  }
}
