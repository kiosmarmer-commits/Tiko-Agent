import 'dart:io';

import 'package:agent_scheduler/agent_scheduler.dart';
import 'package:test/test.dart';

void main() {
  late Directory temp;
  late String path;
  late JobStore store;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('job_team_binding_');
    path = '${temp.path}/jobs.json';
    store = JobStore(persistPath: path);
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  Job addJob({String? team}) => store.add(
        cron: '*/10 * * * *',
        prompt: 'orkestra rutin',
        channel: 'http',
        userKey: 'u1',
        team: team,
      );

  test('JOBTEAM-1: add + persist + reload mempertahankan binding team', () async {
    final job = addJob(team: 'night-crew');
    expect(job.team, 'night-crew');

    await store.save();
    final reloaded = JobStore(persistPath: path);
    await reloaded.load();
    expect(reloaded.get(job.id)!.team, 'night-crew');
  });

  test('JOBTEAM-2: validasi id team fail-closed', () {
    expect(() => addJob(team: 'Bad Team'), throwsArgumentError);
    expect(() => addJob(team: 'OK_Team-1'), throwsArgumentError);
    expect(() => addJob(team: 'ok_team-1'), returnsNormally);
    final empty = addJob(team: '  ');
    expect(empty.team, isNull);
  });

  test('JOBTEAM-3: update mengikat, mengganti, dan melepas binding', () {
    final job = addJob();
    expect(job.team, isNull);

    final bound = store.update(job.id, team: 'release-crew');
    expect(bound!.team, 'release-crew');

    final replaced = store.update(job.id, team: ' ops-crew ');
    expect(replaced!.team, 'ops-crew');

    final clearedByEmpty = store.update(job.id, team: '');
    expect(clearedByEmpty!.team, isNull);

    expect(() => store.update(job.id, team: 'INVALID'), throwsArgumentError);

    final rebound = store.update(job.id, team: 'ops-crew');
    final clearedByNull = store.update(rebound!.id, clearTeam: true);
    expect(clearedByNull!.team, isNull);
  });

  test('JOBTEAM-4: team tidak valid pada persisten JSON ditolak saat load',
      () async {
    final job = addJob(team: 'ops-crew');
    await store.save();
    final raw = File(path).readAsStringSync();
    File(path)
        .writeAsStringSync(raw.replaceFirst('"team": "ops-crew"', '"team": "BAD"'));

    final reloaded = JobStore(persistPath: path);
    await reloaded.load();
    expect(reloaded.loadError, isNotNull);
    expect(reloaded.get(job.id), isNull);
  });
}
