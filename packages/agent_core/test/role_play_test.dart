import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  group('CamelRolePlaySession (docs/103)', () {
    test('sesi selesai via stop phrase TASK DONE', () async {
      final session = CamelRolePlaySession(
        settingPersona: const RolePlayPersona(
          name: 'planner',
          systemPrompt: 'kamu perencana',
        ),
        executingPersona: const RolePlayPersona(
          name: 'coder',
          systemPrompt: 'kamu pelaksana',
        ),
        task: 'tulis modul login',
        call: (persona, history) async =>
            persona.name == 'coder' ? 'Selesai. TASK DONE' : 'Langkah 1?',
      );
      final result = await session.run();
      expect(result.completed, isTrue);
      expect(result.stopReason, 'done');
      expect(result.turns, isNotEmpty);
      expect(result.turns.first.speaker, 'planner');
      expect(result.turns.last.speaker, 'coder');
      expect(result.turns.last.content, contains('TASK DONE'));
    });

    test('berhenti di max_turns bila stop phrase tidak muncul', () async {
      final session = CamelRolePlaySession(
        settingPersona: const RolePlayPersona(name: 'a', systemPrompt: 'a'),
        executingPersona: const RolePlayPersona(name: 'b', systemPrompt: 'b'),
        task: 'tugas panjang',
        config: const RolePlayConfig(maxTurns: 4),
        call: (persona, history) async => 'lanjut diskusi tanpa berhenti',
      );
      final result = await session.run();
      expect(result.completed, isFalse);
      expect(result.stopReason, 'max_turns');
      expect(result.turns.length, 4);
    });

    test('fail-closed: jawaban kosong → stopReason empty', () async {
      final session = CamelRolePlaySession(
        settingPersona: const RolePlayPersona(name: 'a', systemPrompt: 'a'),
        executingPersona: const RolePlayPersona(name: 'b', systemPrompt: 'b'),
        task: 'tugas',
        call: (persona, history) async => '   ',
      );
      final result = await session.run();
      expect(result.completed, isFalse);
      expect(result.stopReason, 'empty');
      expect(result.turns, isEmpty);
    });

    test('speaker bergantian sesuai urutan persona', () async {
      final session = CamelRolePlaySession(
        settingPersona: const RolePlayPersona(name: 'setting', systemPrompt: 'a'),
        executingPersona: const RolePlayPersona(name: 'exec', systemPrompt: 'b'),
        task: 'tugas',
        config: const RolePlayConfig(maxTurns: 6),
        call: (persona, history) async => 'balasan ${persona.name}',
      );
      final result = await session.run();
      final speakers = result.turns.map((t) => t.speaker).toList();
      expect(speakers, ['setting', 'exec', 'setting', 'exec', 'setting', 'exec']);
    });

    test('konfigurasi maxTurns di luar 2..30 ditolak', () {
      expect(
        CamelRolePlaySession.maxTurnsIsValid(const RolePlayConfig(maxTurns: 1)),
        isFalse,
      );
      expect(
        CamelRolePlaySession.maxTurnsIsValid(
          const RolePlayConfig(maxTurns: 31),
        ),
        isFalse,
      );
      expect(
        CamelRolePlaySession.maxTurnsIsValid(
          const RolePlayConfig(maxTurns: 12),
        ),
        isTrue,
      );
    });

    test('riwayat diteruskan ke call secara imutable', () async {
      var lastLen = -1;
      final session = CamelRolePlaySession(
        settingPersona: const RolePlayPersona(name: 'a', systemPrompt: 'a'),
        executingPersona: const RolePlayPersona(name: 'b', systemPrompt: 'b'),
        task: 'tugas',
        config: const RolePlayConfig(maxTurns: 3),
        call: (persona, history) async {
          lastLen = history.length;
          return 'ok';
        },
      );
      await session.run();
      expect(lastLen, 2);
    });
  });
}
