// docs/87 — test lanjutan buku besar tim: persistensi lintas-run (seed +
// simpan atomik), kurasi opsional sebelum re-plan (fail-open), dan buku
// besar sebagai kandidat auto-tune. Semua knob default off — diuji eksplisit.
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

AgentSpec _member(String id, AgentRole role, String prompt) => AgentSpec(
      id: id,
      role: role,
      systemPrompt: prompt,
      toolAllowlist: const [],
      maxTurns: 3,
    );

ChatRunResult _turn(String text,
        {bool success = true, int tokens = 7, int tools = 2}) =>
    ChatRunResult(
      text: text,
      success: success,
      tokensUsed: tokens,
      toolCallCount: tools,
    );

AgentRegistry _registry() {
  final registry = AgentRegistry();
  for (final spec in [
    _member('planner', AgentRole.planner, 'Kamu planner.'),
    _member('researcher', AgentRole.researcher, 'Kamu researcher.'),
    _member('coder', AgentRole.coder, 'Kamu coder.'),
    _member('critic', AgentRole.critic, 'Kamu critic.'),
    _member('summarizer', AgentRole.summarizer, 'Kamu summarizer.'),
  ]) {
    registry.register(spec);
  }
  return registry;
}

void main() {
  group('Persistensi buku besar lintas-run (docs/87)', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('team_ledger_persist_');
    });

    tearDown(() async {
      try {
        await tmp.delete(recursive: true);
      } catch (_) {}
    });

    test('run pertama menyimpan store; run kedua di-seed dengan penanda '
        'jujur [run sebelumnya]', () async {
      final storePath = '${tmp.path}/ledger_store.json';
      final nodePromptsRun2 = <String, String>{};

      // Run 1 — node a sukses dengan fakta.
      final runner1 = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async => _turn(
            '{"tasks":[{"id":"a","prompt":"cari","agent":"researcher"}]}'),
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async =>
            _turn('API rate limit 60/menit — catat ini'),
        workspacePath: '/tmp',
        enableLedger: true,
        ledgerStorePath: storePath,
      );
      final res1 = await runner1.run(goal: 'gelombang pertama');
      expect(res1.success, isTrue);
      expect(File(storePath).existsSync(), isTrue,
          reason: 'store harus tersimpan atomik di akhir run');
      final saved =
          jsonDecode(File(storePath).readAsStringSync()) as Map<String, dynamic>;
      expect(saved['facts'], isA<List>());
      expect((saved['facts'] as List).join(' '), contains('API rate limit'));

      // Run 2 — ledger baru di-seed dari store.
      final runner2 = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async => _turn(
            '{"tasks":[{"id":"b","prompt":"lanjut","agent":"coder"}]}'),
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async {
          nodePromptsRun2[slot] = prompt;
          return _turn('ok $slot');
        },
        workspacePath: '/tmp',
        enableLedger: true,
        ledgerStorePath: storePath,
      );
      final res2 = await runner2.run(goal: 'gelombang kedua');
      expect(res2.success, isTrue);
      final b = nodePromptsRun2['b'] ?? '';
      expect(b, contains('BUKU BESAR TIM'));
      expect(b, contains('[run sebelumnya]'));
      expect(b, contains('API rate limit 60/menit'));
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('persist off (storePath null) → tidak ada file dibuat', () async {
      final runner = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async => _turn(
            '{"tasks":[{"id":"a","prompt":"cari","agent":"researcher"}]}'),
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async =>
            _turn('hasil $slot'),
        workspacePath: '/tmp',
        enableLedger: true,
        // ledgerStorePath tidak diset = persist off.
      );
      final res = await runner.run(goal: 'tanpa persist');
      expect(res.success, isTrue);
      expect(
        tmp.listSync().whereType<File>().where((f) =>
            f.path.contains('ledger') && f.path.endsWith('.json')),
        isEmpty,
      );
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('store korup → run tetap sukses (fail-open, seed kosong)', () async {
      final storePath = '${tmp.path}/ledger_store.json';
      File(storePath).writeAsStringSync('{ ini bukan json valid');
      final nodePrompts = <String, String>{};
      final runner = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async => _turn(
            '{"tasks":[{"id":"a","prompt":"cari","agent":"researcher"}]}'),
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async {
          nodePrompts[slot] = prompt;
          return _turn('hasil $slot');
        },
        workspacePath: '/tmp',
        enableLedger: true,
        ledgerStorePath: storePath,
      );
      final res = await runner.run(goal: 'store korup');
      expect(res.success, isTrue);
      final a = nodePrompts['a'] ?? '';
      expect(a, isNot(contains('BUKU BESAR TIM')),
          reason: 'seed kosong — buku besar run ini masih kosong di node a');
      // Dan store ditulis ulang dengan isi valid di akhir run.
      final saved =
          jsonDecode(File(storePath).readAsStringSync()) as Map<String, dynamic>;
      expect((saved['facts'] as List).join(' '), contains('hasil a'));
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('seed berulang tidak menumpuk penanda [run sebelumnya]', () {
      final ledger = TeamLedger();
      ledger.seedFrom({
        'facts': ['[run sebelumnya] a: fakta lama'],
        'failures': <String>[],
        'completed': ['a'],
      });
      expect(ledger.facts.single, '[run sebelumnya] a: fakta lama');
      // Re-seed dari export sendiri: penanda tidak duplikat.
      final exported = ledger.export();
      final ledger2 = TeamLedger()..seedFrom(exported);
      expect(ledger2.facts.single, '[run sebelumnya] a: fakta lama');
    });

    test('TeamLedgerStore: file absen → load kosong; save atomik → load balik',
        () {
      final store = TeamLedgerStore('${tmp.path}/sub/dir/store.json');
      expect(store.load(), isEmpty);
      expect(store.save({
        'facts': ['a: x'],
        'failures': <String>[],
        'completed': <String>['a'],
      }), isTrue);
      final loaded = store.load();
      expect(loaded['facts'], ['a: x']);
    });
  });

  group('Kurasi buku besar sebelum re-plan (docs/87)', () {
    test('kurator dipanggil; hasil terkurasi menggantikan blok mentah di '
        'prompt re-plan + event team.ledger_curated', () async {
      final replanPrompts = <String>[];
      final events = <String>[];
      final runner = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async {
          if (prompt.contains('Sebagian tugas tim GAGAL')) {
            replanPrompts.add(prompt);
            return _turn(
                '{"tasks":[{"id":"fixa","prompt":"perbaiki","agent":"coder"}]}');
          }
          return _turn(
              '{"tasks":[{"id":"a","prompt":"pecah","agent":"researcher"}]}');
        },
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async {
          if (slot == 'a') throw Exception('simulasi gagal node a');
          return _turn('ok $slot');
        },
        workspacePath: '/tmp',
        maxReplans: 1,
        enableLedger: true,
        emitEvent: (t, d) => events.add(t),
        ledgerCurator: (rendered) async => 'KURASI: hanya satu baris penting',
      );
      final res = await runner.run(goal: 'tugas tim');
      expect(res.success, isTrue);
      expect(replanPrompts, hasLength(1));
      expect(replanPrompts.first, contains('KURASI: hanya satu baris penting'));
      expect(replanPrompts.first, isNot(contains('Fakta hasil tugas selesai')),
          reason: 'blok mentah digantikan hasil kurasi');
      expect(events, contains('team.ledger_curated'));
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('kurator gagal/throw → blok mentah tetap dipakai (fail-open)',
        () async {
      final replanPrompts = <String>[];
      final runner = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async {
          if (prompt.contains('Sebagian tugas tim GAGAL')) {
            replanPrompts.add(prompt);
            return _turn(
                '{"tasks":[{"id":"fixa","prompt":"perbaiki","agent":"coder"}]}');
          }
          return _turn(
              '{"tasks":[{"id":"a","prompt":"pecah","agent":"researcher"}]}');
        },
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async {
          if (slot == 'a') throw Exception('simulasi gagal node a');
          return _turn('ok $slot');
        },
        workspacePath: '/tmp',
        maxReplans: 1,
        enableLedger: true,
        ledgerCurator: (rendered) async =>
            throw StateError('kurator down'),
      );
      final res = await runner.run(goal: 'tugas tim');
      expect(res.success, isTrue);
      expect(replanPrompts, hasLength(1));
      expect(replanPrompts.first, contains('BUKU BESAR TIM'));
      expect(replanPrompts.first,
          contains('a: Exception: simulasi gagal node a'));
    }, timeout: const Timeout(Duration(seconds: 30)));
  });

  group('Auto-tune kandidat team_ledger (docs/87)', () {
    AutoTuneSettings settings(
            {bool teamLedger = false, bool teamReplan = false}) =>
        AutoTuneSettings(
          enabled: true,
          teamReplan: teamReplan,
          teamLedger: teamLedger,
          cooldownSec: 0,
        );

    test('run sebelumnya gagal → team_ledger jadi kandidat; di-elevate bila '
        'di-whitelist operator', () {
      final t = FeatureAutoTuner(settings: settings(teamLedger: true));
      t.recordTeamRun(success: false, failedNodes: 2, nodeCount: 5);
      final eval = t.evaluateForTeamRun(goal: 'halo');
      expect(eval.grant.has(AutoFeature.teamLedger), isTrue);
      expect(eval.grant.reasons[AutoFeature.teamLedger]!,
          contains('run tim sebelumnya gagal'));
    });

    test('tidak di-whitelist → diblokir jujur (tidak di-elevate)', () {
      final t = FeatureAutoTuner(settings: settings());
      t.recordTeamRun(success: false, failedNodes: 2, nodeCount: 5);
      final eval = t.evaluateForTeamRun(goal: 'halo');
      expect(eval.grant.has(AutoFeature.teamLedger), isFalse);
      expect(eval.skippedReason ?? '', contains('team_ledger'));
    });

    test('goal multi-tahap → team_ledger kandidat (sinyal sama dengan '
        'team_replan, perilaku lama teamReplan tidak berubah)', () {
      // Sinyal multi-tahap sama untuk keduanya; keduanya harus di-whitelist
      // agar benar-benar di-elevate (sub-flag mati = diblokir jujur).
      final t = FeatureAutoTuner(
          settings: settings(teamLedger: true, teamReplan: true));
      final eval = t.evaluateForTeamRun(
          goal: 'kerjakan tahap pertama, kemudian tahap kedua');
      expect(eval.grant.has(AutoFeature.teamLedger), isTrue);
      expect(eval.grant.has(AutoFeature.teamReplan), isTrue);
      // Tanpa whitelist team_replan → hanya team_ledger yang di-elevate;
      // team_replan diblokir jujur (perilaku lama tidak berubah).
      final t2 = FeatureAutoTuner(settings: settings(teamLedger: true));
      final eval2 = t2.evaluateForTeamRun(
          goal: 'kerjakan tahap pertama, kemudian tahap kedua');
      expect(eval2.grant.has(AutoFeature.teamLedger), isTrue);
      expect(eval2.grant.has(AutoFeature.teamReplan), isFalse);
    });

    test('sudah on via config → tidak dikandidatkan (operator menang)', () {
      final t = FeatureAutoTuner(settings: settings(teamLedger: true));
      final eval = t.evaluateForTeamRun(
        goal: 'tahap pertama, kemudian tahap kedua',
        alreadyOn: {AutoFeature.teamLedger},
      );
      expect(eval.grant.has(AutoFeature.teamLedger), isFalse);
    });

    test('autoFeatureByName memahami team_ledger (wire-format)', () {
      expect(autoFeatureByName('team_ledger'), AutoFeature.teamLedger);
      expect(autoFeatureName(AutoFeature.teamLedger), 'team_ledger');
    });
  });
}
