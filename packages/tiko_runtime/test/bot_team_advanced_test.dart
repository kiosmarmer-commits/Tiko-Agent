// docs/58 — test fitur lanjutan orkestra tim: re-plan otomatis, mailbox
// antar-peer, team of teams (nested run), dan verifikasi paralel + digest
// bukti kegagalan. Semua fail-closed dan default-off; knob eksplisit di test.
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

ToolContext _ctx() => ToolContext(
      session: Session(id: 's-test', channel: 'cli', userKey: 'tester'),
      workspacePath: '/tmp',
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
  group('Re-plan otomatis (docs/58)', () {
    test('node gagal + maxReplans=1 → planner dipanggil ulang, DAG lanjutan '
        'dieksekusi, replanCount=1', () async {
      final replanPrompts = <String>[];
      final events = <String>[];
      final runner = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async {
          if (prompt.contains('Sebagian tugas tim GAGAL')) {
            replanPrompts.add(prompt);
            return _turn('{"tasks":[{"id":"fixa",'
                '"prompt":"lanjutkan sisa pekerjaan","agent":"coder"}]}');
          }
          return _turn('{"tasks":[{"id":"a","prompt":"pecah masalah",'
              '"agent":"researcher"}]}');
        },
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async {
          if (slot == 'a') throw Exception('simulasi kegagalan node a');
          return _turn('ok:$slot');
        },
        workspacePath: '/tmp',
        emitEvent: (t, d) => events.add(t),
        maxReplans: 1,
      );
      final res = await runner.run(goal: 'bangun fitur');
      expect(res.replanCount, 1);
      expect(res.success, isTrue,
          reason: 'DAG lanjutan sukses → state akhir sukses');
      expect(
          res.nodeRecords.map((n) => n.nodeId), containsAll(['a', 'r1_fixa']));
      expect(res.nodeRecords.firstWhere((n) => n.nodeId == 'a').ok, isFalse,
          reason: 'riwayat node gagal tetap jujur di laporan');
      expect(res.nodeRecords.firstWhere((n) => n.nodeId == 'r1_fixa').ok,
          isTrue);
      expect(events, contains('team.replanned'));
      // Prompt replan memuat konteks kegagalan + larangan mengulang.
      expect(replanPrompts, isNotEmpty);
      expect(replanPrompts.first, contains('Tugas GAGAL'));
      expect(replanPrompts.first, contains('a (researcher)'));
      expect(replanPrompts.first, contains('SUDAH SELESAI'));
      expect(replanPrompts.first, contains('jangan ulang'));
    });

    test('replan off (default) → node gagal tetap gagal, tanpa pemanggilan '
        'ulang planner', () async {
      var plannerCalls = 0;
      final runner = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async {
          plannerCalls++;
          return _turn(
              '{"tasks":[{"id":"a","prompt":"x","agent":"researcher"}]}');
        },
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async =>
            throw Exception('gagal'),
        workspacePath: '/tmp',
      );
      final res = await runner.run(goal: 'tugas');
      expect(res.success, isFalse);
      expect(res.replanCount, 0);
      expect(plannerCalls, 1);
    });

    test('planner replan menghasilkan sampah → berhenti jujur, hasil parsial '
        'dilaporkan, replanCount=0', () async {
      final runner = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async => _turn(
            prompt.contains('Sebagian tugas tim GAGAL')
                ? 'bukan json sama sekali'
                : '{"tasks":[{"id":"a","prompt":"x","agent":"researcher"}]}'),
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async =>
            throw Exception('gagal'),
        workspacePath: '/tmp',
        maxReplans: 1,
      );
      final res = await runner.run(goal: 'tugas');
      expect(res.replanCount, 0);
      expect(res.success, isFalse);
      expect(res.nodeRecords.map((n) => n.nodeId), contains('a'));
    });
  });

  group('Mailbox antar-peer (docs/58)', () {
    test('pesan dari node a tersampaikan ke prompt node b + mailStats jujur',
        () async {
      final runner = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async => _turn('{"tasks":['
            '{"id":"a","prompt":"kerjakan a","agent":"researcher"},'
            '{"id":"b","prompt":"kerjakan b","agent":"coder",'
            '"depends_on":["a"]}]}'),
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async {
          if (slot == 'a') {
            final mail = extraTools.whereType<TeamMailSendTool>().single;
            final ok = await mail.run(
                {'to': 'b', 'text': 'perhatikan skema warna biru'}, _ctx());
            expect(ok.isError, isFalse);
            // Kirim ke node tak dikenal → ditolak jujur.
            final bad = await mail.run({'to': 'hantu', 'text': 'x'}, _ctx());
            expect(bad.isError, isTrue);
            expect(bad.content, contains('tidak ada di rencana'));
          }
          if (slot == 'b') {
            expect(prompt, contains('PESAN DARI REKAN TIM'));
            expect(prompt, contains('perhatikan skema warna biru'));
          }
          return _turn('ok:$slot');
        },
        workspacePath: '/tmp',
        enableMailbox: true,
      );
      final res = await runner.run(goal: 'tugas kolaboratif');
      expect(res.success, isTrue);
      expect(res.mailStats['sent'], 1);
      expect(res.mailStats['rejected'], 1);
    });

    test('mailbox off (default) → tanpa tool team_mail_send, tanpa suntikan',
        () async {
      final runner = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async => _turn('{"tasks":['
            '{"id":"a","prompt":"a","agent":"researcher"},'
            '{"id":"b","prompt":"b","agent":"coder","depends_on":["a"]}]}'),
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async {
          expect(extraTools.whereType<TeamMailSendTool>(), isEmpty);
          expect(prompt, isNot(contains('PESAN DARI REKAN TIM')));
          return _turn('ok:$slot');
        },
        workspacePath: '/tmp',
      );
      final res = await runner.run(goal: 'tugas');
      expect(res.success, isTrue);
      expect(res.mailStats, isEmpty);
    });

    test('mailbox: pesan tak valid ditolak jujur (selesai/diri/tidak dikenal/'
        'kosong/terlalu panjang)', () async {
      final mailbox = TeamMailbox(nodeIds: ['a', 'b']);
      mailbox.markFinished('a');
      expect(mailbox.send(from: 'b', to: 'a', text: 'telat'),
          startsWith('gagal'));
      expect(mailbox.send(from: 'b', to: 'b', text: 'diri sendiri'),
          startsWith('gagal'));
      expect(mailbox.send(from: 'b', to: 'unknown', text: 'x'),
          startsWith('gagal'));
      expect(mailbox.send(from: 'b', to: 'a', text: ' '), startsWith('gagal'));
      expect(
          mailbox.send(from: 'b', to: 'a', text: 'x' * 5000), startsWith('gagal'));
      expect(mailbox.stats()['rejected'], 5);
      expect(mailbox.drain('b'), isEmpty);
      // Kirim valid → stats sent naik; drain mengembalikan pesan.
      expect(
          mailbox.send(from: 'a', to: 'b', text: 'salam'), startsWith('ok'));
      expect(mailbox.drain('b').single.text, 'salam');
      // Node selesai tidak menerima pesan baru.
      mailbox.markFinished('b');
      expect(mailbox.send(from: 'a', to: 'b', text: 'telat lagi'),
          startsWith('gagal'));
    });
  });

  group('Team of teams (docs/58)', () {
    test('node subteam dieksekusi sebagai nested run → output = sintesis '
        'nested, event started/finished', () async {
      final events = <String>[];
      var outerPlanSent = false;
      final runner = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async {
          if (!outerPlanSent) {
            outerPlanSent = true;
            return _turn('{"tasks":[{"id":"big","prompt":"modul besar",'
                '"agent":"coder","metadata":{"subteam":true}}]}');
          }
          // Planner nested.
          return _turn('{"tasks":[{"id":"sub1","prompt":"potongan 1",'
              '"agent":"coder"}]}');
        },
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async =>
            _turn('hasil $slot'),
        workspacePath: '/tmp',
        emitEvent: (t, d) => events.add(t),
        allowSubteams: true,
      );
      final res = await runner.run(goal: 'aplikasi');
      expect(res.success, isTrue);
      expect(res.nodeRecords.single.nodeId, 'big');
      expect(res.nodeRecords.single.ok, isTrue);
      expect(res.synthesis, isNotEmpty);
      expect(events, contains('team.subteam_started'));
      expect(events, contains('team.subteam_finished'));
      // Nested run membuka planner turn-nya sendiri.
      expect(outerPlanSent, isTrue);
    });

    test('subteam off (default) → node dijalankan biasa + event skipped jujur',
        () async {
      final events = <String>[];
      final runner = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async => _turn('{"tasks":[{"id":"big",'
            '"prompt":"modul","agent":"coder","metadata":{"subteam":true}}]}'),
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async {
          expect(slot, 'big', reason: 'node tetap dieksekusi sebagai biasa');
          return _turn('biasa');
        },
        workspacePath: '/tmp',
        emitEvent: (t, d) => events.add(t),
      );
      final res = await runner.run(goal: 'tugas');
      expect(res.success, isTrue);
      expect(events, contains('team.subteam_skipped'));
    });

    test('nested run gagal → node gagal jujur dengan alasan eksplisit',
        () async {
      var outerPlanSent = false;
      final runner = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async {
          if (!outerPlanSent) {
            outerPlanSent = true;
            return _turn('{"tasks":[{"id":"big","prompt":"modul",'
                '"agent":"coder","metadata":{"subteam":true}}]}');
          }
          return _turn(
              '{"tasks":[{"id":"sub1","prompt":"p","agent":"coder"}]}');
        },
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async {
          if (slot == 'sub1') throw Exception('nested meledak');
          return _turn('ok');
        },
        workspacePath: '/tmp',
        allowSubteams: true,
      );
      final res = await runner.run(goal: 'tugas');
      expect(res.success, isFalse);
      expect(res.nodeRecords.single.ok, isFalse);
      expect(res.nodeRecords.single.error, contains('subteam run'));
    });
  });

  group('Verifikasi paralel + digest bukti (docs/58)', () {
    test('tikoVerifyFailureDigest menarik garis kegagalan, bounded 40 baris',
        () {
      final big = [
        for (var i = 0; i < 2000; i++) 'baris normal $i',
        for (var i = 0; i < 60; i++) 'ERROR: test $i gagal total',
      ].join('\n');
      final digest = tikoVerifyFailureDigest(big);
      final lines = digest.split('\n');
      expect(lines.length, 40);
      expect(lines.first, contains('ERROR'));
      // Output tanpa kegagalan → penanda jujur.
      expect(tikoVerifyFailureDigest('semua aman\nbaik semua'),
          contains('tidak ada baris kegagalan'));
    });

    test('verifyConcurrent: review + verify jalan bersamaan, hasil tetap '
        'benar', () async {
      final slots = <String>[];
      final runner = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async =>
            _turn('{"tasks":[{"id":"a","prompt":"x","agent":"researcher"}]}'),
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async {
          slots.add(slot);
          return _turn('ok');
        },
        workspacePath: '/tmp',
        verifyConcurrent: true,
      );
      final res = await runner.run(goal: 'tugas', unsandboxedFallback: true,
        verifyCommand: 'true');
      expect(res.success, isTrue);
      expect(res.verifyOk, isTrue);
      expect(res.verifyExitCode, 0);
      expect(res.review, isNotNull, reason: 'critic tetap menjalankan review');
      expect(slots, containsAll(['a', '__review', '__synthesis']));
    });

    test('verify gagal + repair: prompt repair memuat bukti kegagalan',
        () async {
      final repairPrompts = <String>[];
      final runner = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async =>
            _turn('{"tasks":[{"id":"a","prompt":"x","agent":"researcher"}]}'),
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async {
          if (slot.startsWith('__repair')) repairPrompts.add(prompt);
          return _turn('sudah diperbaiki');
        },
        workspacePath: '/tmp',
      );
      final res = await runner.run(
        goal: 'tugas',
        unsandboxedFallback: true,
        verifyCommand: 'false',
        repairIterations: 1,
      );
      expect(res.success, isFalse, reason: 'verify false tetap exit 1');
      expect(res.verifyOk, isFalse);
      expect(repairPrompts, isNotEmpty);
      expect(repairPrompts.first, contains('bukti kegagalan'));
      expect(repairPrompts.first, contains('false'));
    });
  });
}
