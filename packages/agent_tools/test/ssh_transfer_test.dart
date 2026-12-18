import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// ssh_transfer: allowlist host, jail path, fail-closed tanpa konfigurasi,
/// dan bentuk argv scp/sftp. Eksekusi proses di-inject agar deterministik
/// (tanpa sshd/biner SSH di lingkungan test).
void main() {
  late Directory tmp;

  ToolContext ctx() => ToolContext(
    session: Session(id: 's', channel: 'cli', userKey: 'u'),
    workspacePath: tmp.path,
  );

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('tiko-ssh-transfer-test');
  });

  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  test('tanpa TIKO_SSH_TRANSFER_HOSTS ditolak (fail-closed)', () async {
    final res = await SshTransferTool(env: const {}).run({
      'mode': 'download',
      'host': 'server1',
      'remote_path': '/tmp/f',
      'path': 'f',
    }, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('TIKO_SSH_TRANSFER_HOSTS'));
  });

  test('host di luar allowlist ditolak', () async {
    final res =
        await SshTransferTool(
          env: const {'TIKO_SSH_TRANSFER_HOSTS': 'server1, deploy@server2'},
        ).run({
          'mode': 'download',
          'host': 'server3',
          'remote_path': '/tmp/f',
          'path': 'f',
        }, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('tidak ada di TIKO_SSH_TRANSFER_HOSTS'));
  });

  test('host dengan user tetap dicocokkan ke allowlist host', () async {
    File('${tmp.path}/app.tar').writeAsStringSync('payload');
    final argvs = <List<String>>[];
    final res =
        await SshTransferTool(
          env: const {'TIKO_SSH_TRANSFER_HOSTS': 'deploy@server2'},
          runner: (argv, {stdin}) async {
            argvs.add(argv);
            return (exitCode: 0, stdout: '', stderr: '');
          },
        ).run({
          'mode': 'upload',
          'host': 'deploy@server2',
          'remote_path': '/srv/app.tar',
          'path': 'app.tar',
        }, ctx());
    expect(res.isError, isFalse, reason: res.content);
    expect(res.content, contains('upload sukses'));
    expect(argvs.single.first, 'scp');
    expect(argvs.single.last, 'deploy@server2:/srv/app.tar');
    expect(argvs.single.where((a) => a.endsWith('app.tar')).length, 2);
  });

  test('path di luar workspace ditolak', () async {
    final res =
        await SshTransferTool(
          env: const {'TIKO_SSH_TRANSFER_HOSTS': 'server1'},
        ).run({
          'mode': 'download',
          'host': 'server1',
          'remote_path': '/etc/passwd',
          'path': '../../keluar',
        }, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('di luar workspace'));
  });

  test('upload tanpa file lokal ditolak', () async {
    final res =
        await SshTransferTool(
          env: const {'TIKO_SSH_TRANSFER_HOSTS': 'server1'},
        ).run({
          'mode': 'upload',
          'host': 'server1',
          'remote_path': '/tmp/f',
          'path': 'tidak-ada.txt',
        }, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('tidak ada'));
  });

  test('download ke file yang sudah ada ditolak (fail-closed)', () async {
    File('${tmp.path}/f').writeAsStringSync('lama');
    final res =
        await SshTransferTool(
          env: const {'TIKO_SSH_TRANSFER_HOSTS': 'server1'},
        ).run({
          'mode': 'download',
          'host': 'server1',
          'remote_path': '/tmp/f',
          'path': 'f',
        }, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('sudah ada'));
  });

  test('argv sftp memakai -P port dan batch dari stdin', () async {
    final argvs = <List<String>>[];
    final stdins = <String>[];
    File('${tmp.path}/lokal.txt').writeAsStringSync('isi');
    final res =
        await SshTransferTool(
          env: const {'TIKO_SSH_TRANSFER_HOSTS': 'server1'},
          runner: (argv, {stdin}) async {
            argvs.add(argv);
            stdins.add(stdin ?? '');
            return (exitCode: 0, stdout: '', stderr: '');
          },
        ).run({
          'mode': 'upload',
          'host': 'server1',
          'port': 2222,
          'remote_path': 'upload/lokal.txt',
          'path': 'lokal.txt',
          'protocol': 'sftp',
        }, ctx());
    expect(res.isError, isFalse, reason: res.content);
    final argv = argvs.single;
    expect(argv.first, 'sftp');
    final pIndex = argv.indexOf('-P');
    expect(argv[pIndex + 1], '2222');
    expect(argv.contains('-b'), isTrue);
    expect(stdins.single, contains('put "'));
    expect(stdins.single, contains('lokal.txt" "upload/lokal.txt"'));
  });

  test('kegagalan exit code dilaporkan dengan stderr terpotong', () async {
    final res =
        await SshTransferTool(
          env: const {'TIKO_SSH_TRANSFER_HOSTS': 'server1'},
          runner: (argv, {stdin}) async {
            return (
              exitCode: 255,
              stdout: '',
              stderr: 'Permission denied (publickey)\n',
            );
          },
        ).run({
          'mode': 'download',
          'host': 'server1',
          'remote_path': '/tmp/f',
          'path': 'f',
        }, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('255'));
    expect(res.content, contains('Permission denied'));
  });

  test(
    'kunci privat dari env dikirim via -i tanpa bocor ke argv teks',
    () async {
      final argvs = <List<String>>[];
      await SshTransferTool(
        env: const {
          'TIKO_SSH_TRANSFER_HOSTS': 'server1',
          'TIKO_SSH_KEY': '/home/u/.ssh/id_ed25519',
        },
        runner: (argv, {stdin}) async {
          argvs.add(argv);
          return (exitCode: 0, stdout: '', stderr: '');
        },
      ).run({
        'mode': 'download',
        'host': 'server1',
        'remote_path': '/tmp/f',
        'path': 'f',
      }, ctx());
      final argv = argvs.single;
      final i = argv.indexOf('-i');
      expect(i, greaterThanOrEqualTo(0));
      expect(argv[i + 1], '/home/u/.ssh/id_ed25519');
      expect(argv.contains('IdentitiesOnly=yes'), isTrue);
    },
  );
}
