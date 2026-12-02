// F18 (docs/15 §19) — mission autopilot: loop otonom scan→execute.
// Unit engine dengan callback palsu + wiring runtime end-to-end.
import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

MissionScanReport _scanReport({List<String> added = const []}) =>
    MissionScanReport(
      ok: true,
      signalCount: added.length,
      signals: const [],
      proposals: const [],
      addedCardIds: added,
      skippedExisting: const [],
      usedFallback: false,
    );

MissionAutopilotEngine _engine({
  required MissionScanReport Function() scan,
  required MissionExecuteReport Function() execute,
  MissionAutopilotConfig config = const MissionAutopilotConfig(enabled: true),
  bool paused = false,
}) =>
    MissionAutopilotEngine(
      config: config,
      events: EventBus(),
      scan: () async => scan(),
      execute: ({String? cardId}) async => execute(),
      pausedOf: () => paused,
    );

void main() {
  test('disabled → tick no-op tanpa scan/execute', () async {
    var calls = 0;
    final engine = _engine(
      config: const MissionAutopilotConfig(enabled: false),
      scan: () {
        calls++;
        return _scanReport();
      },
      execute: () {
        calls++;
        return const MissionExecuteReport(ok: true, success: true);
      },
    );
    final result = await engine.runTick();
    expect(result['skipped'], isTrue);
    expect(calls, 0);
    expect(engine.snapshot()['enabled'], isFalse);
  });

  test('ESTOP engaged → tick di-skip, tak ada scan/execute', () async {
    var calls = 0;
    final engine = _engine(
      scan: () {
        calls++;
        return _scanReport();
      },
      execute: () {
        calls++;
        return const MissionExecuteReport(ok: true, success: true);
      },
      paused: true,
    );
    final result = await engine.runTick();
    expect(result['skipped'], isTrue);
    expect(result['reason'], 'estop_engaged');
    expect(calls, 0);
    expect(engine.skipped, 1);
  });

  test('siklus penuh: scan → eksekusi sesuai cap, counter jujur', () async {
    var scans = 0;
    var executes = 0;
    final engine = _engine(
      config: const MissionAutopilotConfig(
        enabled: true,
        maxMissionsPerCycle: 3,
      ),
      scan: () {
        scans++;
        return _scanReport(added: ['c1', 'c2']);
      },
      execute: () {
        executes++;
        return MissionExecuteReport(
          ok: true,
          success: executes <= 2,
          cardId: 'c$executes',
        );
      },
    );
    final result = await engine.runTick();
    expect(result['skipped'], isFalse);
    expect(result['executed'], 2);
    expect(result['failed'], 1);
    expect(scans, 1);
    expect(executes, 3);
    final snap = engine.snapshot();
    expect(snap['scans'], 1);
    expect(snap['proposed'], 2);
    expect(snap['executed'], 2);
    expect(snap['failed'], 1);
  });

  test('report.ok false (tak ada kartu) → berhenti lebih awal', () async {
    var executes = 0;
    final engine = _engine(
      config: const MissionAutopilotConfig(
        enabled: true,
        maxMissionsPerCycle: 5,
      ),
      scan: () => _scanReport(),
      execute: () {
        executes++;
        return const MissionExecuteReport(
          ok: false,
          success: false,
          error: 'tidak ada kartu misi di backlog',
        );
      },
    );
    final result = await engine.runTick();
    expect(result['executed'], 0);
    expect(executes, 1); // cap 5, tapi berhenti pada percobaan pertama
    expect(engine.failed, 0); // bukan kegagalan eksekusi
  });

  test('scan melempar → tick tetap lanjut eksekusi (never-raises)', () async {
    var executes = 0;
    final engine = _engine(
      scan: () => throw StateError('scan bermasalah'),
      execute: () {
        executes++;
        return const MissionExecuteReport(ok: true, success: true, cardId: 'c1');
      },
    );
    final result = await engine.runTick();
    expect(result['executed'], 1);
    expect(executes, 1);
  });

  test('single-flight: tick tumpang tindih di-skip', () async {
    final completes = Completer<void>();
    var executes = 0;
    final engine = MissionAutopilotEngine(
      config: const MissionAutopilotConfig(enabled: true),
      events: EventBus(),
      scan: () async => _scanReport(),
      execute: ({String? cardId}) async {
        executes++;
        await completes.future;
        return const MissionExecuteReport(ok: true, success: true, cardId: 'c1');
      },
    );
    final first = engine.runTick();
    final second = await engine.runTick();
    expect(second['skipped'], isTrue);
    completes.complete();
    await first;
    expect(executes, 1);
    expect(engine.skipped, 1);
  });

  test('wiring runtime: enabled + provider mock → engine terpasang & start', () async {
    final temp = await Directory.systemTemp.createTemp('mission-ap-wiring');
    addTearDown(() => temp.deleteSync(recursive: true));
    final config = File(p.join(temp.path, 'agent.yaml'));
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
mission_autopilot:
  enabled: true
  interval_sec: 3600
''');
    final rt = await TikoRuntime.create(configPath: config.path);
    addTearDown(rt.close);
    expect(rt.missionAutopilot, isNotNull);
    final snap = rt.missionAutopilotSnapshot();
    expect(snap['enabled'], isTrue);
    expect(snap['interval_sec'], 3600);
    expect(snap['ticks'], 0);
  });

  test('wiring runtime: disabled → engine null (fail-closed)', () async {
    final temp = await Directory.systemTemp.createTemp('mission-ap-off');
    addTearDown(() => temp.deleteSync(recursive: true));
    final config = File(p.join(temp.path, 'agent.yaml'));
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
    expect(rt.missionAutopilot, isNull);
    expect(rt.missionAutopilotSnapshot(), {'enabled': false});
  });

  test('parser config: nilai invalid memakai default (non-fatal)', () {
    final (cfg, issues) = TikoConfig.parse('''
mission_autopilot:
  enabled: true
  interval_sec: "bukan angka"
  max_missions_per_cycle: 99
''');
    expect(cfg.missionAutopilot.enabled, isTrue);
    expect(cfg.missionAutopilot.intervalSec, 1800);
    expect(cfg.missionAutopilot.maxMissionsPerCycle, 99);
  });
}
