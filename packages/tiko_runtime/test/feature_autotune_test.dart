import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

void main() {
  Session session() => Session(id: 's-test', channel: 'cli', userKey: 'tester');
  ToolContext ctx() => ToolContext(session: session(), workspacePath: '/tmp');

  AutoTuneSettings settings({
    bool enabled = true,
    bool teamReplan = false,
    bool teamMailbox = false,
    bool teamNested = false,
    bool teamVerifyConcurrent = false,
    bool planExecute = false,
    int maxActivationsPerSession = 8,
    int cooldownSec = 0,
    int teamReplanMaxElevated = 1,
  }) =>
      AutoTuneSettings(
        enabled: enabled,
        teamReplan: teamReplan,
        teamMailbox: teamMailbox,
        teamNested: teamNested,
        teamVerifyConcurrent: teamVerifyConcurrent,
        planExecute: planExecute,
        maxActivationsPerSession: maxActivationsPerSession,
        cooldownSec: cooldownSec,
        teamReplanMaxElevated: teamReplanMaxElevated,
      );

  group('FeatureAutoTuner — default off dua lapis', () {
    test('master off → tidak ada elevasi apapun meski goal penuh sinyal',
        () {
      final t = FeatureAutoTuner(settings: const AutoTuneSettings());
      final eval = t.evaluateForTeamRun(
        goal: 'buat modul besar, lalu tahap kedua, kemudian diskusikan',
      );
      expect(eval.grant.isEmpty, isTrue);
      expect(eval.skippedReason, isNull);
      expect(t.wantsPlanExecute, isFalse);
      expect(t.requestFeature(feature: 'team_replan'), startsWith('gagal'));
    });

    test('master on tapi sub-flag off → skip jujur "tidak di-whitelist"', () {
      final t = FeatureAutoTuner(settings: settings());
      final eval = t.evaluateForTeamRun(
        goal: 'kerjakan modul besar dengan banyak modul',
      );
      expect(eval.grant.isEmpty, isTrue);
      expect(eval.skippedReason, isNotNull);
      expect(eval.skippedReason!, contains('tidak di-whitelist'));
      expect(eval.candidates, contains('team_nested'));
    });
  });

  group('FeatureAutoTuner — heuristik teks', () {
    test('goal multi-tahap → kandidat team_replan, elevasi sesuai whitelist',
        () {
      final t = FeatureAutoTuner(
        settings: settings(teamReplan: true, teamReplanMaxElevated: 2),
      );
      final eval = t.evaluateForTeamRun(
        goal: 'buat modul a lalu modul b, kemudian uji semuanya',
      );
      expect(eval.grant.has(AutoFeature.teamReplan), isTrue);
      expect(eval.grant.teamReplanMax, 2);
      expect(eval.grant.reasons[AutoFeature.teamReplan],
          contains('multi-tahap'));
      // Knob efektif: operator 0 → nilai elevate; operator menang bila > 0.
      expect(
        effectiveTeamReplanMax(configured: 0, grant: eval.grant),
        2,
      );
      expect(
        effectiveTeamReplanMax(configured: 3, grant: eval.grant),
        3,
      );
    });

    test('sinyal kolaborasi → team_mailbox; sinyal nested → team_nested', () {
      final t = FeatureAutoTuner(
        settings: settings(teamMailbox: true, teamNested: true),
      );
      final eval1 = t.evaluateForTeamRun(
          goal: 'desain API ini dan diskusikan dengan rekan tim');
      expect(eval1.grant.has(AutoFeature.teamMailbox), isTrue);
      expect(
        effectiveTeamFlag(
          configured: false,
          grant: eval1.grant,
          feature: AutoFeature.teamMailbox,
        ),
        isTrue,
      );
      final eval2 =
          t.evaluateForTeamRun(goal: 'pecah menjadi subtim per komponen');
      expect(eval2.grant.has(AutoFeature.teamNested), isTrue);
    });

    test('goal tanpa sinyal → tanpa grant dan tanpa alasan skip', () {
      final t = FeatureAutoTuner(
        settings: settings(teamReplan: true, teamMailbox: true),
      );
      final eval = t.evaluateForTeamRun(goal: 'halo');
      expect(eval.grant.isEmpty, isTrue);
      expect(eval.skippedReason, isNull);
      expect(eval.candidates, isEmpty);
    });
  });

  group('FeatureAutoTuner — riwayat run + budget + cooldown', () {
    test('run gagal → kandidat team_replan dengan alasan jujur', () {
      final t = FeatureAutoTuner(settings: settings(teamReplan: true));
      t.recordTeamRun(success: false, failedNodes: 2, nodeCount: 5);
      final eval = t.evaluateForTeamRun(goal: 'halo');
      expect(eval.grant.has(AutoFeature.teamReplan), isTrue);
      expect(
        eval.grant.reasons[AutoFeature.teamReplan],
        contains('2/5 node'),
      );
      // Run sukses menghapus sinyal.
      t.recordTeamRun(success: true, failedNodes: 0, nodeCount: 5);
      final eval2 = t.evaluateForTeamRun(goal: 'halo');
      expect(eval2.grant.isEmpty, isTrue);
    });

    test('budget sesi habis → skip jujur', () {
      final t = FeatureAutoTuner(
        settings: settings(teamReplan: true, maxActivationsPerSession: 1),
      );
      final e1 = t.evaluateForTeamRun(goal: 'langkah a lalu langkah b');
      expect(e1.grant.isEmpty, isFalse);
      final e2 = t.evaluateForTeamRun(goal: 'langkah c lalu langkah d');
      expect(e2.grant.isEmpty, isTrue);
      expect(e2.skippedReason, contains('budget sesi habis'));
    });

    test('cooldown per fitur; fitur lain tetap boleh', () {
      final t = FeatureAutoTuner(
        settings: settings(
          teamReplan: true,
          teamMailbox: true,
          cooldownSec: 3600,
        ),
      );
      final e1 =
          t.evaluateForTeamRun(goal: 'langkah a lalu langkah b, diskusikan');
      expect(e1.grant.has(AutoFeature.teamReplan), isTrue);
      expect(e1.grant.has(AutoFeature.teamMailbox), isTrue);
      final e2 = t.evaluateForTeamRun(goal: 'langkah c lalu langkah d');
      expect(e2.grant.has(AutoFeature.teamReplan), isFalse);
      expect(e2.skippedReason, contains('cooldown'));
      // team_mailbox tidak lagi jadi kandidat (tanpa sinyal baru) — grant
      // tetap boleh memuat fitur lain yang belum cooldown.
      t.recordTeamRun(success: true, failedNodes: 0, nodeCount: 3);
      final e3 = t.evaluateForTeamRun(goal: 'tolong diskusikan arsitektur');
      expect(e3.grant.has(AutoFeature.teamMailbox), isFalse);
      expect(e3.skippedReason, contains('cooldown'));
    });

    test('fitur sudah on via operator → tidak dikandidatkan (hemat budget)',
        () {
      final t = FeatureAutoTuner(
        settings: settings(teamReplan: true, maxActivationsPerSession: 1),
      );
      final eval = t.evaluateForTeamRun(
        goal: 'langkah a lalu langkah b',
        alreadyOn: {AutoFeature.teamReplan},
      );
      expect(eval.grant.isEmpty, isTrue);
      // Budget tidak terpakai.
      final eval2 = t.evaluateForTeamRun(goal: 'langkah c lalu langkah d');
      expect(eval2.grant.has(AutoFeature.teamReplan), isTrue);
    });
  });

  group('FeatureAutoTuner — request LLM via tool', () {
    test('request valid → ok; whitelist plan_execute = auto per turn',
        () {
      final t = FeatureAutoTuner(
        settings: settings(planExecute: true),
      );
      // Whitelist operator `plan_execute: true` = elevasi otomatis per turn
      // (docs/59); request LLM hanya konfirmasi eksplisit yang juga ok.
      expect(t.wantsPlanExecute, isTrue);
      expect(t.requestFeature(feature: 'plan_execute', reason: 'task kompleks'),
          startsWith('ok'));
      expect(t.wantsPlanExecute, isTrue);
      // Tanpa whitelist → ditolak jujur.
      final t2 = FeatureAutoTuner(settings: settings());
      expect(t2.requestFeature(feature: 'team_replan'), startsWith('gagal'));
      // Nama tidak dikenal → ditolak jujur.
      expect(t2.requestFeature(feature: 'sandbox_allow_host_exec'),
          startsWith('gagal'));
      // Master off → ditolak jujur.
      final t3 = FeatureAutoTuner(settings: const AutoTuneSettings());
      expect(t3.requestFeature(feature: 'team_replan'), startsWith('gagal'));
    });

    test('request fitur tim menjadi kandidat tanpa sinyal teks', () {
      final t = FeatureAutoTuner(settings: settings(teamNested: true));
      expect(t.requestFeature(feature: 'team_nested'), startsWith('ok'));
      final eval = t.evaluateForTeamRun(goal: 'halo');
      expect(eval.grant.has(AutoFeature.teamNested), isTrue);
      expect(
        eval.grant.reasons[AutoFeature.teamNested],
        contains('tool autotune'),
      );
    });
  });

  group('AutoTuneTool', () {
    test('status → JSON stats yang jujur', () async {
      final t = FeatureAutoTuner(settings: settings(teamReplan: true));
      final tool = AutoTuneTool(t);
      expect(tool.spec.name, 'autotune');
      expect(tool.spec.risk, 'low');
      final res = await tool.run({'action': 'status'}, ctx());
      expect(res.isError, isFalse);
      final decoded = jsonDecode(res.content) as Map<String, dynamic>;
      expect(decoded['enabled'], isTrue);
      expect(decoded['whitelist'], contains('team_replan'));
      expect(decoded['activations_used'], 0);
    });

    test('request via tool → ok / gagal sesuai whitelist', () async {
      final tool = AutoTuneTool(FeatureAutoTuner(settings: settings()));
      final bad = await tool.run({'action': 'request'}, ctx());
      expect(bad.isError, isTrue);
      final denied = await tool
          .run({'action': 'request', 'feature': 'team_replan'}, ctx());
      expect(denied.isError, isFalse);
      expect(denied.content, startsWith('gagal'));
      final okTool = AutoTuneTool(
        FeatureAutoTuner(settings: settings(teamVerifyConcurrent: true)),
      );
      final ok = await okTool.run(
        {'action': 'request', 'feature': 'team_verify_concurrent'},
        ctx(),
      );
      expect(ok.content, startsWith('ok'));
      // default action = status
      final st = await AutoTuneTool(FeatureAutoTuner(settings: settings()))
          .run({}, ctx());
      expect(st.isError, isFalse);
    });
  });
}
