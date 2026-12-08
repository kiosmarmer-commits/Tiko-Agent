import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// F5 (docs/36) — fork sesi ↔ worktree: `forkSession` menduplikasi sesi dan,
/// bila `agent.session_fork_worktree: true` (atau argumen `withWorktree`),
/// membuat worktree git `fork-<ts>` + pemetaan di
/// `<dataDir>/session_worktrees.json`.
void main() {
  late Directory temp;
  late TikoRuntime runtime;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko-fork-worktree-');
    // Repo git minimal: worktree butuh setidaknya satu commit.
    final init = await Process.run('git', ['init', '-q'],
        workingDirectory: temp.path);
    expect(init.exitCode, 0, reason: init.stderr.toString());
    File('${temp.path}/README.md').writeAsStringSync('tiko');
    await Process.run('git', ['-C', temp.path, 'add', '.']);
    final commit = await Process.run(
      'git',
      [
        '-C',
        temp.path,
        '-c',
        'user.email=tiko@test.local',
        '-c',
        'user.name=tiko',
        'commit',
        '-q',
        '-m',
        'init',
      ],
      workingDirectory: temp.path,
    );
    expect(commit.exitCode, 0, reason: commit.stderr.toString());

    final config = File('${temp.path}/agent.yaml');
    await config.writeAsString('''
workspace: .
storage:
  data_dir: .tiko-data
agent:
  session_fork_worktree: true
''');
    runtime = await TikoRuntime.create(
      configPath: config.path,
      allowInvalidConfig: true,
    );
  });

  tearDown(() async {
    await runtime.approvals.close;
    await runtime.events.close;
    await temp.delete(recursive: true);
  });

  test('sesi sumber tidak ada → null', () async {
    expect(await runtime.forkSession('tidak-ada'), isNull);
  });

  test('fork via config membuat worktree + pemetaan durabel', () async {
    await runtime.sessions.getOrCreate(
      'sesi-asal',
      channel: 'cli',
      userKey: 'u',
    );
    final dup = await runtime.forkSession('sesi-asal');
    expect(dup, isNotNull);
    final newId = dup!['id'] as String;
    expect(newId, isNot('sesi-asal'));

    final mapFile = File('${runtime.dataDir}/session_worktrees.json');
    expect(mapFile.existsSync(), isTrue);
    final map = jsonDecode(mapFile.readAsStringSync()) as Map<String, dynamic>;
    expect(map[newId], isA<String>());
    final worktree = map[newId] as String;
    expect(Directory(worktree).existsSync(), isTrue,
        reason: 'worktree harus berupa direktori nyata: $worktree');
  });

  test('withWorktree: false menimpa config true (fork murni sesi)',
      () async {
    await runtime.sessions.getOrCreate(
      'sesi-lain',
      channel: 'cli',
      userKey: 'u',
    );
    final dup = await runtime.forkSession('sesi-lain', withWorktree: false);
    expect(dup, isNotNull);
    final mapFile = File('${runtime.dataDir}/session_worktrees.json');
    if (mapFile.existsSync()) {
      final map =
          jsonDecode(mapFile.readAsStringSync()) as Map<String, dynamic>;
      expect(map.containsKey(dup!['id']), isFalse);
    }
  });
}
