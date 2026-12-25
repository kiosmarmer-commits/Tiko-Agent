import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;

  ToolContext ctx() => ToolContext(
    session: Session(id: 's', channel: 'cli', userKey: 'u'),
    workspacePath: tmp.path,
  );

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('tiko-s03a');
  });

  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  test('copy tidak mengikuti symlink ke luar workspace', () async {
    final outside = await Directory.systemTemp.createTemp('tiko-outside');
    addTearDown(() => outside.delete(recursive: true));
    File('${outside.path}/rahasia.txt').writeAsStringSync('rahasia');
    Directory('${tmp.path}/proj').createSync();
    File('${tmp.path}/proj/ok.txt').writeAsStringSync('ok');
    Link('${tmp.path}/proj/ln-file').createSync('${outside.path}/rahasia.txt');
    Link('${tmp.path}/proj/ln-dir').createSync(outside.path);

    final res = await MoveCopyTool(workspaceRoot: tmp.path).run({
      'src': 'proj',
      'dest': 'salinan',
      'mode': 'copy',
    }, ctx());

    expect(res.isError, isFalse, reason: res.content);
    expect(File('${tmp.path}/salinan/ok.txt').existsSync(), isTrue);
    expect(File('${tmp.path}/salinan/ln-file').existsSync(), isFalse);
    expect(Directory('${tmp.path}/salinan/ln-dir').existsSync(), isFalse);
    expect(res.content, contains('dilewati'));
  }, skip: Platform.isWindows);

  group('ssh_transfer', () {
    final calls = <List<String>>[];
    final stdins = <String?>[];

    SshTransferTool tool() => SshTransferTool(
      env: const {'TIKO_SSH_TRANSFER_HOSTS': 'server1'},
      runner: (argv, {String? stdin}) async {
        calls.add(argv);
        stdins.add(stdin);
        return (exitCode: 0, stdout: '', stderr: '');
      },
    );

    setUp(() {
      calls.clear();
      stdins.clear();
    });

    Future<ToolResult> run(Map<String, Object?> o) {
      File('${tmp.path}/a.txt').writeAsStringSync('x');
      return tool().run({
        'mode': 'upload',
        'host': 'server1',
        'remote_path': '/tmp/f',
        'path': 'a.txt',
        ...o,
      }, ctx());
    }

    test('host berawalan "-" ditolak sebelum proses dijalankan', () async {
      final res = await run({'host': '-oProxyCommand=x@server1'});
      expect(res.isError, isTrue);
      expect(calls, isEmpty);
    });

    test('CR/LF pada remote_path ditolak', () async {
      final res = await run({
        'remote_path': '/tmp/f\nrm -rf x',
        'protocol': 'sftp',
      });
      expect(res.isError, isTrue);
      expect(calls, isEmpty);
    });

    test('scp menolak metakarakter shell', () async {
      final res = await run({'remote_path': '/tmp/\$(id)'});
      expect(res.isError, isTrue);
      expect(calls, isEmpty);
    });

    test('sftp meng-escape tanda kutip dan backslash', () async {
      final res = await run({
        'remote_path': '/tmp/a"b\\c',
        'protocol': 'sftp',
      });
      expect(res.isError, isFalse, reason: res.content);
      expect(stdins.single, contains(r'"/tmp/a\"b\\c"'));
    });
  });

  test('ftp menolak CR/LF pada remote_path sebelum koneksi', () async {
    final tool = FtpTransferTool(
      connectControl: (h, p, s) => throw StateError('tidak boleh konek'),
    );
    final res = await tool.run({
      'operation': 'download',
      'host': 'ftp.contoh.test',
      'remote_path': '/f\r\nDELE x',
      'path': 'f',
    }, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('remote_path'));
  });
}
