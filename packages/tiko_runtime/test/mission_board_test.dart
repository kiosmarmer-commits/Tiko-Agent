// V3 otonomi (docs/15 §12) — papan misi: sinyal deterministik, parser
// fail-closed, fallback deterministik, dedupe kartu Kanban, tool terpasang.
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_scheduler/agent_scheduler.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

Job _job({
  required String id,
  int failureStreak = 0,
  String prompt = 'kerjakan laporan',
  String? lastStatus,
}) =>
    Job(
      id: id,
      cron: '0 8 * * *',
      prompt: prompt,
      channel: 'cli',
      userKey: 'tester',
      nextRun: DateTime.now().toUtc().add(const Duration(hours: 1)),
      failureStreak: failureStreak,
      lastStatus: lastStatus,
    );

/// Seed satu kartu kanban state `failed` (fail hanya sah dari doing).
Future<void> _seedFailedCard(KanbanBoard board, String title) async {
  final task = await board.add(title, createdBy: 'tester');
  final claimed = await board.claim(task.id, claimer: 'tester');
  await board.fail(claimed!.id, result: 'compile error');
}

Future<String> _prepare(Directory temp) async {
  final configDir = await Directory(p.join(temp.path, 'config')).create();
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
agent:
  max_iterations: 4
''');
  return config.path;
}

void main() {
  group('collectMissionSignals', () {
    test('job dengan failureStreak >= ambang jadi sinyal', () async {
      final signals = await collectMissionSignals(jobs: [
        _job(id: 'j1', failureStreak: 3, lastStatus: 'failed'),
        _job(id: 'j2', failureStreak: 1),
      ]);
      expect(signals, hasLength(1));
      expect(signals.single.kind, 'job_failure_streak');
      expect(signals.single.source, 'j1');
      expect(signals.single.detail, contains('3x'));
    });

    test('kartu kanban failed jadi sinyal; state lain tidak', () async {
      final now = DateTime.now().toUtc();
      final signals = await collectMissionSignals(kanban: [
        KanbanTask(
          id: 'kb-1',
          title: 'Misi: perbaiki build',
          state: KanbanState.failed,
          createdBy: 'tester',
          updatedAt: now,
          result: 'compile error',
        ),
        KanbanTask(
          id: 'kb-2',
          title: 'tugas biasa',
          state: KanbanState.backlog,
          createdBy: 'tester',
          updatedAt: now,
        ),
      ]);
      expect(signals, hasLength(1));
      expect(signals.single.kind, 'kanban_failed');
      expect(signals.single.source, 'kb-1');
      expect(signals.single.detail, contains('compile error'));
    });

    test('error memory hits >= ambang, urut hits menurun, cap 3', () async {
      final signals = await collectMissionSignals(errors: [
        ErrorMemoryEntry(signature: 'sig-rendah', cause: 'c', fix: 'f', hits: 2),
        ErrorMemoryEntry(signature: 'sig-3', cause: 'c3', fix: 'f', hits: 3),
        ErrorMemoryEntry(signature: 'sig-9', cause: 'c9', fix: 'f', hits: 9),
        ErrorMemoryEntry(signature: 'sig-5', cause: 'c5', fix: 'f', hits: 5),
        ErrorMemoryEntry(signature: 'sig-7', cause: 'c7', fix: 'f', hits: 7),
      ]);
      expect(signals, hasLength(3));
      expect(
        signals.map((s) => s.source).toList(),
        ['sig-9', 'sig-7', 'sig-5'],
      );
      for (final s in signals) {
        expect(s.kind, 'error_repeat');
      }
    });

    test('tanpa sinyal → kosong', () async {
      final signals = await collectMissionSignals(
        jobs: [_job(id: 'j1', failureStreak: 0)],
        kanban: [],
        errors: [ErrorMemoryEntry(signature: 's', cause: 'c', fix: 'f', hits: 1)],
      );
      expect(signals, isEmpty);
    });
  });

  group('parseMissionProposals', () {
    test('array JSON valid → proposal tervalidasi', () {
      final out = parseMissionProposals(
        '[{"title": "Perbaiki pipeline riset", "reason": "gagal 3x", '
        '"priority": "high"}, '
        '{"title": "Tanpa prioritas", "reason": "r"}]',
      );
      expect(out, hasLength(2));
      expect(out.first.priority, 'high');
      expect(out.last.priority, 'medium');
    });

    test('code fence dan teks stray dibersihkan', () {
      final out = parseMissionProposals(
        '```json\nBerikut usulannya:\n[{"title": "Audit konfigurasi cron", '
        '"reason": "anomali"}]\n```',
      );
      expect(out, hasLength(1));
      expect(out.single.title, 'Audit konfigurasi cron');
    });

    test('JSON rusak → kosong (fail-closed)', () {
      expect(parseMissionProposals('[{"title": '), isEmpty);
      expect(parseMissionProposals('tidak ada json'), isEmpty);
      expect(parseMissionProposals('{"title": "bukan array"}'), isEmpty);
    });

    test('entri invalid dilewati: title pendek/panjang, reason > 500', () {
      final longTitle = 'x' * 121;
      final longReason = 'y' * 501;
      final out = parseMissionProposals(
        '[{"title": "ab", "reason": "r"},'
        '{"title": "$longTitle", "reason": "r"},'
        '{"title": "Judul valid ini", "reason": "$longReason"},'
        '{"title": "Judul valid itu", "reason": "ok"}]',
      );
      expect(out, hasLength(1));
      expect(out.single.title, 'Judul valid itu');
    });

    test('dedupe title (case-insensitive) dan cap maxProposals', () {
      final out = parseMissionProposals(
        '[{"title": "Misi sama", "reason": "a"},'
        '{"title": "misi SAMA", "reason": "b"},'
        '{"title": "Misi lain", "reason": "c"}]',
        maxProposals: 1,
      );
      expect(out, hasLength(1));
      expect(out.single.title, 'Misi sama');
    });
  });

  group('fallbackMissionProposals', () {
    test('judul per jenis sinyal + prioritas job streak high', () {
      final out = fallbackMissionProposals([
        const MissionSignal(
          kind: 'job_failure_streak',
          source: 'j-abc',
          detail: 'job gagal 4x berturut-turut',
        ),
        const MissionSignal(
          kind: 'kanban_failed',
          source: 'kb-1',
          detail: 'kartu gagal',
        ),
        const MissionSignal(
          kind: 'error_repeat',
          source: 'sig-x',
          detail: 'error berulang 5x',
        ),
      ]);
      expect(out, hasLength(3));
      expect(out[0].title, contains('j-abc'));
      expect(out[0].priority, 'high');
      expect(out[1].title, startsWith('Tindak lanjuti kartu kanban gagal'));
      expect(out[2].title, startsWith('Perbaiki error berulang'));
    });
  });

  group('runMissionScan (runtime mock end-to-end)', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTempSync('mission-board-test');
    });

    tearDown(() {
      temp.deleteSync(recursive: true);
    });

    test('tanpa sinyal: ok, tanpa turn LLM, tanpa kartu', () async {
      final configPath = await _prepare(temp);
      final rt = await TikoRuntime.create(configPath: configPath);
      addTearDown(rt.close);
      final report = await rt.runMissionScan();
      expect(report.ok, isTrue);
      expect(report.signalCount, 0);
      expect(report.proposals, isEmpty);
      expect(report.addedCardIds, isEmpty);
      expect(report.usedFallback, isFalse);
    });

    test('sinyal kanban failed: fallback + kartu Misi: ditambahkan', () async {
      final configPath = await _prepare(temp);
      await _seedFailedCard(
        KanbanBoard(p.join(temp.path, 'data', 'kanban.json')),
        'build gagal terus',
      );

      final rt = await TikoRuntime.create(configPath: configPath);
      addTearDown(rt.close);
      final report = await rt.runMissionScan();
      expect(report.ok, isTrue);
      expect(report.signalCount, 1);
      expect(report.signals.single.kind, 'kanban_failed');
      expect(report.usedFallback, isTrue);
      expect(report.proposals, isNotEmpty);
      expect(report.addedCardIds, hasLength(report.proposals.length));
      final missionCards = await rt.listMissionCards();
      expect(missionCards, hasLength(1));
      expect(
        missionCards.single.title,
        startsWith(missionCardPrefix),
      );
      expect(missionCards.single.createdBy, 'mission-scan');
      expect(missionCards.single.state, KanbanState.backlog);
    });

    test('scan kedua dedupe: kartu existing dilompati', () async {
      final configPath = await _prepare(temp);
      await _seedFailedCard(
        KanbanBoard(p.join(temp.path, 'data', 'kanban.json')),
        'job crash',
      );

      final rt = await TikoRuntime.create(configPath: configPath);
      addTearDown(rt.close);
      final first = await rt.runMissionScan();
      expect(first.addedCardIds, hasLength(first.proposals.length));
      final second = await rt.runMissionScan();
      expect(second.usedFallback, isTrue);
      expect(second.proposals, isNotEmpty);
      expect(second.addedCardIds, isEmpty);
      expect(second.skippedExisting, hasLength(second.proposals.length));
      final missionCards = await rt.listMissionCards();
      expect(missionCards, hasLength(first.proposals.length));
    });

    test('tool mission_board terpasang dan bisa memicu scan', () async {
      final configPath = await _prepare(temp);
      final rt = await TikoRuntime.create(configPath: configPath);
      addTearDown(rt.close);
      final tool = rt.registry.get('mission_board');
      expect(tool, isNotNull);
      await _seedFailedCard(
        KanbanBoard(p.join(temp.path, 'data', 'kanban.json')),
        'sesuatu gagal',
      );
      final result = await tool!.run(
        {'action': 'scan'},
        ToolContext(
          session: Session(id: 't', channel: 'test', userKey: 'tester'),
          workspacePath: temp.path,
        ),
      );
      expect(result.isError, isFalse);
      expect(result.content, contains('"ok": true'));
      expect(result.content, contains('"signal_count": 1'));
    });

    test('aksi tool tidak dikenal → error jujur', () async {
      final configPath = await _prepare(temp);
      final rt = await TikoRuntime.create(configPath: configPath);
      addTearDown(rt.close);
      final tool = rt.registry.get('mission_board')!;
      final result = await tool.run(
        {'action': 'nukesatunya'},
        ToolContext(
          session: Session(id: 't', channel: 'test', userKey: 'tester'),
          workspacePath: temp.path,
        ),
      );
      expect(result.isError, isTrue);
      expect(result.content, contains('aksi tidak dikenal'));
    });
  });
}
