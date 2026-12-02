// V4 otonomi (docs/15 §12) — self-dev loop: status/branch/commit, gerbang
// regresi fail-closed sebelum push, PR + CI via GitHub REST (fake http).
import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

class _FakeGit {
  String branch = 'main';
  bool dirty = false;
  String remoteUrl = 'https://github.com/acme/tiko.git';
  String sha = 'abc1234def5678';
  final executed = <List<String>>[];
  bool failPush = false;
  bool failCheckout = false;

  SelfDevProcOut _run(List<String> argv) {
    executed.add(argv);
    final rest = argv.contains('-C') && argv.length > 2
        ? argv.sublist(argv.indexOf('-C') + 2)
        : (argv.length > 1 ? argv.sublist(1) : <String>[]);
    if (rest.isEmpty) return const SelfDevProcOut(exitCode: 0, stdout: '', stderr: '');
    switch (rest.first) {
      case 'status':
        final withBranchLine = rest.contains('-b');
        final buf = StringBuffer();
        if (withBranchLine) buf.writeln('## $branch...origin/$branch');
        if (dirty) buf.writeln(' M lib/src/ubah.dart');
        return SelfDevProcOut(exitCode: 0, stdout: buf.toString().trim(), stderr: '');
      case 'rev-parse':
        return SelfDevProcOut(
          exitCode: 0,
          stdout: rest.contains('--abbrev-ref') ? branch : sha,
          stderr: '',
        );
      case 'remote':
        return SelfDevProcOut(exitCode: 0, stdout: remoteUrl, stderr: '');
      case 'checkout':
        if (failCheckout) {
          return const SelfDevProcOut(exitCode: 1, stdout: '', stderr: 'fatal: Branch sudah ada');
        }
        final nameIdx = rest.indexOf('-b');
        branch = rest[nameIdx + 1];
        dirty = false;
        return SelfDevProcOut(exitCode: 0, stdout: "Switched to a new branch '$branch'", stderr: '');
      case 'add':
        dirty = false;
        return const SelfDevProcOut(exitCode: 0, stdout: '', stderr: '');
      case 'commit':
        dirty = false;
        return const SelfDevProcOut(exitCode: 0, stdout: '[dev 1a2b3c4] ok', stderr: '');
      case 'push':
        if (failPush) {
          return const SelfDevProcOut(exitCode: 128, stdout: '', stderr: 'remote: protected branch');
        }
        return SelfDevProcOut(exitCode: 0, stdout: "* [new branch]      ${argv.last} -> ${argv.last}", stderr: '');
      default:
        return const SelfDevProcOut(exitCode: 0, stdout: '', stderr: '');
    }
  }

  SelfDevProcRunner runner() => (exe, argv, {timeout}) async {
        if (exe != 'git') {
          throw StateError('executable tak terduga: $exe');
        }
        return _run(argv);
      };
}

ToolContext _ctx() => ToolContext(
      session: Session(id: 't', channel: 'test', userKey: 'tester'),
      workspacePath: '/tmp',
    );

Map<String, dynamic> _jsonOf(ToolResult r) =>
    jsonDecode(r.content) as Map<String, dynamic>;

void main() {
  late _FakeGit git;
  late SelfDevTool tool;

  setUp(() {
    git = _FakeGit();
    tool = SelfDevTool(
      repoRoot: '/repo',
      procRunner: git.runner(),
      tokenProvider: () => null,
    );
  });

  group('aksi lokal', () {
    test('status: branch, dirty, ahead/behind terparse', () async {
      git.dirty = true;
      final r = await tool.run({'action': 'status'}, _ctx());
      expect(r.isError, isFalse);
      final j = _jsonOf(r);
      expect(j['branch'], 'main');
      expect(j['dirty'], isTrue);
      expect(j['changed'], 1);
      expect(j['ahead'], 0);
    });

    test('branch: nama tidak valid ditolak tanpa menyentuh git', () async {
      final r = await tool.run({'action': 'branch', 'name': '-evil'}, _ctx());
      expect(r.isError, isTrue);
      expect(git.executed, isEmpty);
    });

    test('branch: working tree kotor ditolak (fail-closed)', () async {
      git.dirty = true;
      final r = await tool.run({'action': 'branch', 'name': 'dev/fitur'}, _ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('kotor'));
      expect(git.executed.where((a) => a.contains('checkout')), isEmpty);
    });

    test('branch: sukses pindah branch', () async {
      final r = await tool.run({'action': 'branch', 'name': 'dev/fitur'}, _ctx());
      expect(r.isError, isFalse);
      expect(_jsonOf(r)['branch'], 'dev/fitur');
      expect(git.branch, 'dev/fitur');
    });

    test('commit: di main ditolak', () async {
      final r = await tool.run(
          {'action': 'commit', 'message': 'ubah sesuatu'}, _ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('ditolak'));
    });

    test('commit: tanpa perubahan jujur ditolak', () async {
      git.branch = 'dev/x';
      final r = await tool.run(
          {'action': 'commit', 'message': 'ubah sesuatu'}, _ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('tidak ada perubahan'));
    });

    test('commit: sukses di branch dev, pesan disanitasi satu baris', () async {
      git.branch = 'dev/x';
      git.dirty = true;
      final r = await tool.run(
          {'action': 'commit', 'message': 'perbaiki\nbug\tkritikal'}, _ctx());
      expect(r.isError, isFalse);
      final j = _jsonOf(r);
      expect(j['message'], 'perbaiki bug kritikal');
      expect(j['sha'], 'abc1234def5678');
    });
  });

  group('gerbang regresi + push', () {
    test('push: tanpa gateRunner dan tanpa allow_ungated ditolak', () async {
      git.branch = 'dev/x';
      git.dirty = false;
      final r = await tool.run({'action': 'push'}, _ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('fail-closed'));
      expect(git.executed.where((a) => a.contains('push')), isEmpty);
    });

    test('push: gerbang gagal → push diblokir', () async {
      git.branch = 'dev/x';
      final gated = SelfDevTool(
        repoRoot: '/repo',
        procRunner: git.runner(),
        gateRunner: ({trajectoryDir, baselinePath, requireTools}) async => {
          'gate_passed': false,
          'comparison': {
            'gate_passed': false,
            'regressed': ['eval-1'],
          },
        },
      );
      final r = await gated.run({'action': 'push'}, _ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('ditolak'));
      expect(r.content, contains('eval-1'));
      expect(git.executed.where((a) => a.contains('push')), isEmpty);
    });

    test('push: gerbang lulus → push jalan', () async {
      git.branch = 'dev/x';
      var gateCalls = 0;
      final gated = SelfDevTool(
        repoRoot: '/repo',
        procRunner: git.runner(),
        gateRunner: ({trajectoryDir, baselinePath, requireTools}) async {
          gateCalls++;
          return {'gate_passed': true};
        },
      );
      final r = await gated.run(
          {'action': 'push', 'baseline_path': '/tmp/baseline.json'}, _ctx());
      expect(r.isError, isFalse);
      expect(gateCalls, 1);
      expect(_jsonOf(r)['gate_passed'], isTrue);
      expect(git.executed.where((a) => a.contains('push')), isNotEmpty);
    });

    test('push: allow_ungated eksplisit melewati gerbang', () async {
      git.branch = 'dev/x';
      var gateCalls = 0;
      final gated = SelfDevTool(
        repoRoot: '/repo',
        procRunner: git.runner(),
        gateRunner: ({trajectoryDir, baselinePath, requireTools}) async {
          gateCalls++;
          return {'gate_passed': false};
        },
      );
      final r = await gated.run(
          {'action': 'push', 'allow_ungated': true}, _ctx());
      expect(r.isError, isFalse);
      expect(gateCalls, 0);
    });

    test('push: di main ditolak', () async {
      final gated = SelfDevTool(
        repoRoot: '/repo',
        procRunner: git.runner(),
        gateRunner: ({trajectoryDir, baselinePath, requireTools}) async =>
            {'gate_passed': true},
      );
      final r = await gated.run({'action': 'push'}, _ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('ditolak'));
    });

    test('gate: gateRunner null → error jujur', () async {
      final r = await tool.run({'action': 'gate'}, _ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('tidak terpasang'));
    });
  });

  group('aksi remote (GitHub REST, fake http)', () {
    test('token hilang → pr dan ci ditolak fail-closed', () async {
      final r = await tool.run(
          {'action': 'pr', 'title': 'x'}, _ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('token'));
      final rc = await tool.run({'action': 'ci'}, _ctx());
      expect(rc.isError, isTrue);
      expect(rc.content, contains('token'));
    });

    test('pr: 201 → url kembali', () async {
      git.branch = 'dev/x';
      Uri? calledUri;
      final withHttp = SelfDevTool(
        repoRoot: '/repo',
        procRunner: git.runner(),
        tokenProvider: () => 'tok',
        http: (method, uri, headers, body) async {
          calledUri = uri;
          expect(method, 'POST');
          expect(headers['Authorization'], 'Bearer tok');
          final sent = jsonDecode(body!) as Map<String, dynamic>;
          expect(sent['head'], 'dev/x');
          expect(sent['base'], 'main');
          expect(sent['draft'], isTrue);
          return SelfDevHttpResponse(
            status: 201,
            body: jsonEncode({'html_url': 'https://github.com/acme/tiko/pull/9', 'number': 9}),
          );
        },
      );
      final r = await withHttp.run(
          {'action': 'pr', 'title': 'Perbaikan', 'body': 'deskripsi'}, _ctx());
      expect(r.isError, isFalse);
      final j = _jsonOf(r);
      expect(j['pr_number'], 9);
      expect(calledUri!.path, '/repos/acme/tiko/pulls');
    });

    test('pr: 422 → error jujur dengan pesan GitHub', () async {
      git.branch = 'dev/x';
      final withHttp = SelfDevTool(
        repoRoot: '/repo',
        procRunner: git.runner(),
        tokenProvider: () => 'tok',
        http: (method, uri, headers, body) async => SelfDevHttpResponse(
          status: 422,
          body: jsonEncode({'message': 'Validation Failed'}),
        ),
      );
      final r = await withHttp.run({'action': 'pr', 'title': 'x'}, _ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('Validation Failed'));
    });

    test('ci: combined status + check-runs diagregasi', () async {
      final withHttp = SelfDevTool(
        repoRoot: '/repo',
        procRunner: git.runner(),
        tokenProvider: () => 'tok',
        http: (method, uri, headers, body) async {
          if (uri.path.endsWith('/status')) {
            return SelfDevHttpResponse(
              status: 200,
              body: jsonEncode({
                'state': 'failure',
                'statuses': [
                  {'context': 'ci/dart', 'state': 'failure'},
                ],
              }),
            );
          }
          if (uri.path.endsWith('/check-runs')) {
            return SelfDevHttpResponse(
              status: 200,
              body: jsonEncode({
                'check_runs': [
                  {'name': 'analyze', 'status': 'completed', 'conclusion': 'success'},
                  {'name': 'test', 'status': 'completed', 'conclusion': 'failure'},
                ],
              }),
            );
          }
          return const SelfDevHttpResponse(status: 404, body: '{}');
        },
      );
      final r = await withHttp.run({'action': 'ci', 'ref': 'abc123'}, _ctx());
      expect(r.isError, isFalse);
      final j = _jsonOf(r);
      expect(j['state'], 'failure');
      expect((j['check_runs'] as List), hasLength(2));
      expect(j['sha'], 'abc123');
    });

    test('remote non-GitHub → error jujur', () async {
      git.branch = 'dev/x';
      git.remoteUrl = 'https://gitlab.com/acme/tiko.git';
      final withHttp = SelfDevTool(
        repoRoot: '/repo',
        procRunner: git.runner(),
        tokenProvider: () => 'tok',
      );
      final r = await withHttp.run({'action': 'pr', 'title': 'x'}, _ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('bukan GitHub'));
    });
  });

  test('aksi tidak dikenal → error jujur', () async {
    final r = await tool.run({'action': 'force-master'}, _ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains('aksi tidak dikenal'));
  });
}
