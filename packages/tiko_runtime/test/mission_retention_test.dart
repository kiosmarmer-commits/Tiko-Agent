// F19 (docs/15 §20) — mission governance: kebijakan retensi sinyal
// (anti-churn) + kontrol runtime autopilot (pause/resume).
// Unit store + integrasi scan runtime + kontrol autopilot.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

MissionSignal _sig(String kind, String source) => MissionSignal(
      kind: kind,
      source: source,
      detail: 'detail $source',
    );

MissionScanReport _scanReport() => MissionScanReport(
      ok: true,
      signalCount: 1,
      signals: const [],
      proposals: const [],
      addedCardIds: const ['c1'],
      skippedExisting: const [],
      usedFallback: false,
    );

String _retentionPath(Directory temp) =>
    p.join(temp.path, 'data', 'mission', 'retention.json');

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('mission_retention_test');
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  MissionRetentionStore store({
    bool enabled = true,
    int maxFollowupsPerSource = 3,
    int cooldownSec = 0,
  }) =>
      MissionRetentionStore(
        persistPath: _retentionPath(temp),
        policy: MissionRetentionCfg(
          enabled: enabled,
          maxFollowupsPerSource: maxFollowupsPerSource,
          cooldownSec: cooldownSec,
        ),
      );

  group('MissionRetentionStore (unit)', () {
    test('policy disabled → semua sinyal lolos', () async {
      final s = store(enabled: false);
      final gate = await s.gate([_sig('kanban_failed', 'c1')]);
      expect(gate.allowed, hasLength(1));
      expect(gate.blocked, isEmpty);
    });

    test('recordAdded menambah counter dan persist ke file', () async {
      final s = store();
      await s.recordAdded([_sig('kanban_failed', 'c1')]);
      expect(File(_retentionPath(temp)).existsSync(), isTrue);
      final raw =
          jsonDecode(File(_retentionPath(temp)).readAsStringSync()) as Map;
      final entry = raw['kanban_failed|c1'] as Map;
      expect(entry['added'], 1);
      expect(entry['last_add_ms'], greaterThan(0));
    });

    test('cap tercapai → sinyal diblokir dengan alasan jujur', () async {
      final s = store(maxFollowupsPerSource: 2);
      await s.recordAdded([_sig('kanban_failed', 'c1')]);
      await s.recordAdded([_sig('kanban_failed', 'c1')]);
      final gate = await s.gate([_sig('kanban_failed', 'c1')]);
      expect(gate.allowed, isEmpty);
      expect(gate.blocked, hasLength(1));
      expect(gate.blocked.first, contains('cap 2'));
    });

    test('cooldown aktif → diblokir; lewat → lolos', () async {
      final s = store(cooldownSec: 3600);
      await s.recordAdded([_sig('error_repeat', 'sig-x')]);
      final blocked = await s.gate([_sig('error_repeat', 'sig-x')]);
      expect(blocked.allowed, isEmpty);
      expect(blocked.blocked.first, contains('cooldown'));

      final file = File(_retentionPath(temp));
      final data = jsonDecode(file.readAsStringSync()) as Map;
      (data['error_repeat|sig-x'] as Map)['last_add_ms'] =
          DateTime.now().millisecondsSinceEpoch - 2 * 3600 * 1000;
      await file.writeAsString(jsonEncode(data));

      final fresh = store(cooldownSec: 3600);
      final gate = await fresh.gate([_sig('error_repeat', 'sig-x')]);
      expect(gate.allowed, hasLength(1));
      expect(gate.blocked, isEmpty);
    });

    test('file hilang → gate tetap jalan (never-raises)', () async {
      final gate = await store().gate([_sig('kanban_failed', 'c9')]);
      expect(gate.allowed, hasLength(1));
    });

    test('file rusak → mulai kosong, gate tetap jalan (fail-soft)', () async {
      await File(_retentionPath(temp)).parent.create(recursive: true);
      await File(_retentionPath(temp)).writeAsString('bukan json{{{');
      final gate = await store().gate([_sig('kanban_failed', 'c9')]);
      expect(gate.allowed, hasLength(1));
    });

    test('snapshot jujur: tracked sesuai state', () async {
      final s = store();
      await s.recordAdded([_sig('kanban_failed', 'c1')]);
      expect(s.snapshot()['tracked'], 1);
      expect(s.snapshot()['enabled'], isTrue);
    });

    test('F20 eskalasi: event mission.quarantined sekali per sumber', () async {
      final emitted = <Map<String, dynamic>>[];
      final bus = EventBus();
      final sub = bus.stream.listen((e) {
        if (e.type == 'mission.quarantined') emitted.add(e.data);
      });
      addTearDown(sub.cancel);
      final s = MissionRetentionStore(
        persistPath: _retentionPath(temp),
        policy: const MissionRetentionCfg(
          enabled: true,
          maxFollowupsPerSource: 1,
        ),
        events: bus,
      );
      await s.recordAdded([_sig('kanban_failed', 'c1')]);
      final g1 = await s.gate([_sig('kanban_failed', 'c1')]);
      expect(g1.allowed, isEmpty);
      expect(emitted, hasLength(1));
      expect(emitted.first['key'], 'kanban_failed|c1');

      final g2 = await s.gate([_sig('kanban_failed', 'c1')]);
      expect(g2.allowed, isEmpty);
      expect(emitted, hasLength(1));
    });

    test('F20 entries(): jujur, urutan last_add_ms menurun, flag notified',
        () async {
      final s = store(maxFollowupsPerSource: 1);
      await s.recordAdded([_sig('kanban_failed', 'c1')]);
      await s.recordAdded([_sig('error_repeat', 'sig-x')]);
      final all = await s.entries();
      expect(all, hasLength(2));
      expect(
        all.map((e) => e['key']).toSet(),
        {'kanban_failed|c1', 'error_repeat|sig-x'},
      );
      for (var i = 0; i + 1 < all.length; i++) {
        expect(all[i]['last_add_ms'] as int,
            greaterThanOrEqualTo(all[i + 1]['last_add_ms'] as int));
      }
      expect(all.first['notified'], isFalse);

      await s.gate([_sig('kanban_failed', 'c1')]);
      final after = await s.entries();
      final c1 = after.firstWhere((e) => e['key'] == 'kanban_failed|c1');
      expect(c1['notified'], isTrue);
    });

    test('F20 reset: satu kunci dan semua', () async {
      final s = store();
      await s.recordAdded([_sig('kanban_failed', 'c1')]);
      await s.recordAdded([_sig('error_repeat', 'sig-x')]);
      expect(await s.reset(key: 'kanban_failed|c1'), 1);
      expect(await s.entries(), hasLength(1));
      expect(await s.reset(), 1);
      expect(await s.entries(), isEmpty);
      expect(await s.reset(), 0);
    });

    test('F20 GC basi: entri > 14 hari dibuang saat gate', () async {
      final s = store();
      await s.recordAdded([_sig('kanban_failed', 'old-card')]);
      final file = File(_retentionPath(temp));
      final data = jsonDecode(file.readAsStringSync()) as Map;
      (data['kanban_failed|old-card'] as Map)['last_add_ms'] =
          DateTime.now().millisecondsSinceEpoch -
              (MissionRetentionStore.staleAfterMs + 3600 * 1000);
      await file.writeAsString(jsonEncode(data));

      final fresh = store();
      final gate = await fresh.gate([_sig('kanban_failed', 'old-card')]);
      expect(gate.allowed, hasLength(1));
      expect(await fresh.entries(), isEmpty);
    });
  });

  group('runMissionScan + retensi (runtime mock end-to-end)', () {
    Future<String> prepare({
      required int maxFollowups,
      required bool enabled,
    }) async {
      final configDir = Directory(p.join(temp.path, 'config'));
      await configDir.create();
      final config = File(p.join(configDir.path, 'agent.yaml'));
      await config.writeAsString('''
profile: default
workspace: ${temp.path}
storage:
  data_dir: ${p.join(temp.path, 'data')}
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
mission_retention:
  enabled: $enabled
  max_followups_per_source: $maxFollowups
  cooldown_sec: 0
''');
      return config.path;
    }

    Future<void> seedFailedCard(TikoRuntime rt, String title) async {
      final board = KanbanBoard(p.join(rt.dataDir, 'kanban.json'));
      final task = await board.add(title, createdBy: 'tester');
      final claimed = await board.claim(task.id, claimer: 'tester');
      await board.fail(claimed!.id, result: 'compile error');
    }

    test('cap=1: scan pertama menambah kartu, kedua memblokir sinyal',
        () async {
      final configPath = await prepare(maxFollowups: 1, enabled: true);
      final rt = await TikoRuntime.create(configPath: configPath);
      addTearDown(rt.close);
      await seedFailedCard(rt, 'job crash');

      final first = await rt.runMissionScan();
      expect(first.addedCardIds, isNotEmpty);
      expect(first.skippedPolicy, isEmpty);

      final second = await rt.runMissionScan();
      expect(second.addedCardIds, isEmpty);
      expect(second.skippedPolicy, hasLength(1));
      expect(second.skippedPolicy.first, contains('cap 1'));
      expect(second.signalCount, 0);
    });

    test('policy disabled: scan kedua tetap jalur dedupe lama', () async {
      final configPath = await prepare(maxFollowups: 3, enabled: false);
      final rt = await TikoRuntime.create(configPath: configPath);
      addTearDown(rt.close);
      await seedFailedCard(rt, 'job crash');

      final first = await rt.runMissionScan();
      expect(first.addedCardIds, isNotEmpty);
      final second = await rt.runMissionScan();
      expect(second.usedFallback, isTrue);
      expect(second.skippedPolicy, isEmpty);
      expect(second.addedCardIds, isEmpty);
      expect(second.skippedExisting, isNotEmpty);
    });
  });

  group('MissionAutopilotEngine pause/resume (F19)', () {
    MissionAutopilotEngine makeEngine(void Function() onExecute) =>
        MissionAutopilotEngine(
          config: const MissionAutopilotConfig(
            enabled: true,
            intervalSec: 3600,
            maxMissionsPerCycle: 1,
          ),
          events: EventBus(),
          scan: () async => _scanReport(),
          execute: ({cardId}) async {
            onExecute();
            return const MissionExecuteReport(
              ok: true,
              success: true,
              cardId: 'c1',
              title: 'Misi: x',
              summary: 'selesai',
            );
          },
        );

    test('pause → tick skip reason paused; resume → jalan lagi', () async {
      var executed = 0;
      final engine = makeEngine(() => executed++);
      engine.pause();
      final pausedTick = await engine.runTick();
      expect(pausedTick['skipped'], isTrue);
      expect(pausedTick['reason'], 'paused');
      expect(engine.snapshot()['paused'], isTrue);
      expect(executed, 0);

      engine.resume();
      final tick = await engine.runTick();
      expect(tick['skipped'], isFalse);
      expect(executed, 1);
      expect(engine.snapshot()['paused'], isFalse);
    });

    test('pause/resume runtime: engine null → jujur false', () async {
      final configDir = Directory(p.join(temp.path, 'config'));
      await configDir.create();
      final config = File(p.join(configDir.path, 'agent.yaml'));
      await config.writeAsString('''
profile: default
workspace: ${temp.path}
storage:
  data_dir: ${p.join(temp.path, 'data')}
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
''');
      final rt = await TikoRuntime.create(configPath: config.path);
      addTearDown(rt.close);
      expect(rt.missionAutopilotPause(), isFalse);
      expect(rt.missionAutopilotResume(), isFalse);
      expect(rt.missionAutopilotSnapshot()['enabled'], isFalse);
    });
  });
}
