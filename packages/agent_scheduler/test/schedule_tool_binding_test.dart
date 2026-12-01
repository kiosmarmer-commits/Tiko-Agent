import 'dart:io';

import 'package:agent_scheduler/agent_scheduler.dart';
import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

ToolContext _ctx() => ToolContext(
      session: Session(id: 's1', channel: 'cli', userKey: 'u1'),
      workspacePath: '.',
    );

void main() {
  late JobStore store;

  setUp(() {
    store = JobStore(
      persistPath:
          '${Directory.systemTemp.createTempSync().path}/jobs_binding.json',
    );
  });

  test('SCHEDULETOOL-BIND-1: create dengan bot dan team (valid)', () async {
    final viaBot = await ScheduleJobTool(store).run({
      'cron': '*/5 * * * *',
      'prompt': 'p',
      'bot': 'night-shift',
    }, _ctx());
    expect(viaBot.isError, isFalse);
    expect(store.all.first.bot, 'night-shift');

    final viaTeam = await ScheduleJobTool(store).run({
      'cron': '*/5 * * * *',
      'prompt': 'p',
      'team': 'release-crew',
    }, _ctx());
    expect(viaTeam.isError, isFalse);
    expect(store.all.last.team, 'release-crew');
  });

  test('SCHEDULETOOL-BIND-2: create bot/team invalid -> isError, tidak tersimpan',
      () async {
    final badBot = await ScheduleJobTool(store).run({
      'cron': '*/5 * * * *',
      'prompt': 'p',
      'bot': 'BAD BOT',
    }, _ctx());
    expect(badBot.isError, isTrue);

    final badTeam = await ScheduleJobTool(store).run({
      'cron': '*/5 * * * *',
      'prompt': 'p',
      'team': 'BAD TEAM',
    }, _ctx());
    expect(badTeam.isError, isTrue);

    expect(store.all, isEmpty);
  });

  test('SCHEDULETOOL-BIND-3: update_job ikat/ganti/lepas team', () async {
    final created = await ScheduleJobTool(store).run({
      'cron': '*/5 * * * *',
      'prompt': 'p',
    }, _ctx());
    expect(created.isError, isFalse);
    final id = store.all.single.id;

    final bind = await UpdateJobTool(store).run(
      {'id': id, 'team': 'release-crew'},
      _ctx(),
    );
    expect(bind.isError, isFalse);
    expect(store.get(id)!.team, 'release-crew');

    final replace = await UpdateJobTool(store).run(
      {'id': id, 'team': 'ops-crew'},
      _ctx(),
    );
    expect(replace.isError, isFalse);
    expect(store.get(id)!.team, 'ops-crew');

    final clear = await UpdateJobTool(store).run(
      {'id': id, 'clear_team': true},
      _ctx(),
    );
    expect(clear.isError, isFalse);
    expect(store.get(id)!.team, isNull);
  });
}
