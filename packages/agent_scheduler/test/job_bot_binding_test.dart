import 'dart:io';

import 'package:agent_scheduler/agent_scheduler.dart';
import 'package:test/test.dart';

void main() {
  late Directory temp;
  late String path;
  late JobStore store;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('job_bot_binding_');
    path = '${temp.path}/jobs.json';
    store = JobStore(persistPath: path);
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  Job addJob({String? bot}) => store.add(
        cron: '*/5 * * * *',
        prompt: 'kerja rutin',
        channel: 'http',
        userKey: 'u1',
        bot: bot,
      );

  test('JOBBOT-1: add + persist + reload mempertahankan binding bot', () async {
    final job = addJob(bot: 'night-shift');
    expect(job.bot, 'night-shift');

    await store.save();
    final reloaded = JobStore(persistPath: path);
    await reloaded.load();
    expect(reloaded.get(job.id)!.bot, 'night-shift');
  });

  test('JOBBOT-2: validasi id bot fail-closed', () {
    expect(() => addJob(bot: 'Bad Bot'), throwsArgumentError);
    expect(() => addJob(bot: 'OK_Bot-1'), throwsArgumentError);
    expect(() => addJob(bot: 'ok_bot-1'), returnsNormally);
    final empty = addJob(bot: '  ');
    expect(empty.bot, isNull);
  });

  test('JOBBOT-3: update mengikat, mengganti, dan melepas binding', () {
    final job = addJob();
    expect(job.bot, isNull);

    final bound = store.update(job.id, bot: 'research-bot');
    expect(bound!.bot, 'research-bot');

    final replaced = store.update(job.id, bot: ' ops-bot ');
    expect(replaced!.bot, 'ops-bot');

    final clearedByEmpty = store.update(job.id, bot: '');
    expect(clearedByEmpty!.bot, isNull);

    expect(() => store.update(job.id, bot: 'INVALID'), throwsArgumentError);

    final rebound = store.update(job.id, bot: 'ops-bot');
    final clearedByNull = store.update(rebound!.id, clearBot: true);
    expect(clearedByNull!.bot, isNull);
  });

  test('JOBBOT-4: bot tidak valid pada persisten JSON ditolak saat load', () async {
    final job = addJob(bot: 'ops-bot');
    await store.save();
    final raw = File(path).readAsStringSync();
    File(path)
        .writeAsStringSync(raw.replaceFirst('"bot": "ops-bot"', '"bot": "BAD ID"'));

    final reloaded = JobStore(persistPath: path);
    await reloaded.load();
    expect(reloaded.loadError, isNotNull);
    expect(reloaded.get(job.id), isNull);
  });
}
