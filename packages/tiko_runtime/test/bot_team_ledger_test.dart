// docs/85 — test buku besar tim (pola task/progress ledger Magentic-One,
// arXiv:2407.01478): fakta hasil node sukses + kegagalan dicatat
// deterministik, disuntikkan ke prompt node berikutnya dan prompt re-plan.
// Default off; knob eksplisit di test.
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
  group('Buku besar tim (docs/85)', () {
    test('ledger off (default) → prompt node tanpa blok buku besar, '
        'hasil tanpa ledger_stats', () async {
      final prompts = <String>[];
      final runner = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async => _turn(
            '{"tasks":[{"id":"a","prompt":"cari","agent":"researcher"},'
            '{"id":"b","prompt":"bangun","agent":"coder","depends_on":["a"]}]}'),
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async {
          prompts.add(prompt);
          return _turn('hasil $slot');
        },
        workspacePath: '/tmp',
      );
      final res = await runner.run(goal: 'tugas');
      expect(res.success, isTrue);
      // memberTurn juga melayani turn sintesis & review, jadi jangan asersi
      // jumlah prompt persis 2 — cukup pastikan TIDAK ADA prompt yang
      // menyuntikkan blok buku besar ketika ledger off.
      expect(prompts, isNotEmpty);
      for (final p in prompts) {
        expect(p, isNot(contains('BUKU BESAR TIM')));
      }
      expect(res.ledgerStats, isEmpty);
      expect(res.toJson().containsKey('ledger_stats'), isFalse);
    });

    test('ledger on → fakta node sukses disuntik ke node hilir; kegagalan '
        'tercatat; ledger_stats di hasil', () async {
      final nodePrompts = <String, String>{};
      final events = <MapEntry<String, Map<String, dynamic>>>[];
      final runner = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async => _turn(
            '{"tasks":[{"id":"a","prompt":"cari fakta","agent":"researcher"},'
            '{"id":"b","prompt":"bangun","agent":"coder","depends_on":["a"]}]}'),
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async {
          if (slot == 'a') {
            return _turn('API rate limit 60/menit — catat ini');
          }
          nodePrompts[slot] = prompt;
          return _turn('ok $slot');
        },
        workspacePath: '/tmp',
        emitEvent: (t, d) => events.add(MapEntry(t, d)),
        enableLedger: true,
      );
      final res = await runner.run(goal: 'tugas tim');
      expect(res.success, isTrue);
      final b = nodePrompts['b'] ?? '';
      expect(b, contains('BUKU BESAR TIM'));
      expect(b, contains('Fakta hasil tugas selesai'));
      expect(b, contains('a: API rate limit 60/menit'));
      expect(b, contains('akhir buku besar'));
      expect(res.ledgerStats, isNotEmpty);
      expect(res.ledgerStats['facts'], 2); // node a + node b sukses
      expect(res.ledgerStats['failures'], 0);
      expect(res.ledgerStats['completed'], 2);
      expect(res.toJson()['ledger_stats'], isA<Map>());
      expect(events.map((e) => e.key), contains('team.ledger_updated'));
    });

    test('ledger on + node gagal → kegagalan masuk blok buku besar '
        '(jangan ulang persis) dan prompt re-plan', () async {
      final nodePrompts = <String, String>{};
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
              '{"tasks":[{"id":"a","prompt":"pecah","agent":"researcher"},'
              '{"id":"b","prompt":"pakai hasil a","agent":"coder","depends_on":["a"]}]}');
        },
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async {
          if (slot == 'a') throw Exception('simulasi gagal node a');
          nodePrompts[slot] = prompt;
          return _turn('ok $slot');
        },
        workspacePath: '/tmp',
        maxReplans: 1,
        enableLedger: true,
      );
      final res = await runner.run(goal: 'tugas tim');
      expect(res.success, isTrue);
      // Node b (hilir dari a yang gagal di-skip) tetap dapat blok buku besar
      // berisi kegagalan a bila dieksekusi — dan prompt replan pasti memuat.
      expect(replanPrompts, hasLength(1));
      expect(replanPrompts.first, contains('BUKU BESAR TIM'));
      expect(replanPrompts.first, contains('a: Exception: simulasi gagal node a'));
      expect(res.ledgerStats['failures'], greaterThanOrEqualTo(1));
    });

    test('subteam on + ledger on → sintesis nested run tercatat sebagai '
        'fakta buku besar', () async {
      final nodePrompts = <String, String>{};
      final runner = BotTeamRunner(
        members: _registry(),
        plannerTurn: (prompt) async => _turn(
            '{"tasks":[{"id":"a","prompt":"kerja tim","agent":"coder",'
            '"metadata":{"subteam":true}},'
            '{"id":"b","prompt":"rangkum","agent":"summarizer","depends_on":["a"]}]}'),
        memberTurn: (agent, slot, prompt, {extraTools = const []}) async {
          nodePrompts[slot] = prompt;
          return _turn('ok $slot');
        },
        workspacePath: '/tmp',
        allowSubteams: true,
        enableLedger: true,
      );
      final res = await runner.run(goal: 'tugas nested');
      expect(res.success, isTrue);
      final b = nodePrompts['b'] ?? '';
      expect(b, contains('BUKU BESAR TIM'));
      expect(b, contains('a:'));
    });
  });

  group('TeamLedger unit (docs/85)', () {
    test('cap fakta & kegagalan: terbaru menang, lama tergeser', () {
      final ledger = TeamLedger(maxFacts: 3, maxFailures: 2);
      for (var i = 1; i <= 5; i++) {
        ledger.recordSuccess('n$i', 'fakta $i');
      }
      expect(ledger.facts, hasLength(3));
      expect(ledger.facts.first, contains('n3'));
      expect(ledger.facts.last, contains('n5'));
      for (var i = 1; i <= 4; i++) {
        ledger.recordFailure('f$i', Exception('err $i'));
      }
      expect(ledger.failures, hasLength(2));
      expect(ledger.failures.first, contains('f3'));
      expect(ledger.completed, containsAll(['n1', 'f4']));
      final rendered = ledger.render();
      expect(rendered, contains('BUKU BESAR TIM'));
      expect(rendered, isNot(contains('fakta 1')));
    });

    test('snippet ter-cap 200 karakter + output kosong tidak jadi fakta', () {
      final ledger = TeamLedger();
      ledger.recordSuccess('a', 'x' * 500);
      expect(ledger.facts.single.length, lessThan(220));
      expect(ledger.facts.single.endsWith('…'), isTrue);
      ledger.recordSuccess('b', '   ');
      expect(ledger.facts, hasLength(1));
      expect(ledger.completed, contains('b'));
      expect(ledger.render(), isNotEmpty);
    });

    test('ledger kosong → render kosong (tanpa injeksi)', () {
      final ledger = TeamLedger();
      expect(ledger.isEmpty, isTrue);
      expect(ledger.render(), isEmpty);
      expect(ledger.stats(), {'facts': 0, 'failures': 0, 'completed': 0});
    });
  });
}
