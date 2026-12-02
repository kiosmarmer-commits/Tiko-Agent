import 'interfaces.dart';
import 'models.dart';
import 'plan_execute.dart';
import 'agent_loop.dart';

/// Orchestrates plan → sequential step execution (ALG-02).
///
/// P1.2 (audit 2026-11-29): **EXPERIMENTAL / library-only** — tidak di-wire
/// ke jalur runtime utama (wiring level-channel butuh loopFactory yang
/// mengembalikan balasan riil; wiring level-tool tidak aman karena
/// SessionLock tidak re-entrant).
///
/// P1.2 lanjutan (round-4): output riil per langkah KINI ditangkap —
/// handler dari [loopFactory] mengembalikan balasan langkah (`Future<String>`)
/// dan outcomes memuat potongan balasan itu (bukan lagi placeholder
/// `(selesai)`). Klaim penuh plan-execute masih menunggu: dependency
/// antar-step sebagai konteks terstruktur, acceptance criteria + retry/skip
/// per langkah, dan validasi hasil akhir terhadap goal.
class PlanExecuteOrchestrator {
  PlanExecuteOrchestrator({
    required this.llm,
    required this.loopFactory,
    this.maxSteps = 6,
    this.maxOutcomeChars = 400,
  });

  final LlmProvider llm;

  /// Handler factory; handler menjalankan satu langkah dan mengembalikan
  /// balasan riilnya (teks) — bukan void.
  final Future<String> Function(InboundMessage m, Session session) Function()
      loopFactory;
  final int maxSteps;

  /// Potongan balasan per langkah di summary (guard output).
  final int maxOutcomeChars;

  /// Returns final combined answer.
  Future<String> run({
    required String goal,
    required Session session,
    required ReplyFn reply,
  }) async {
    final planner = PlanExecute(llm);
    final steps = await planner.plan(goal, maxSteps: maxSteps);
    if (steps.isEmpty) {
      await reply(
        InboundMessage(
          channel: session.channel,
          userKey: session.userKey,
          sessionKey: session.id,
          text: goal,
        ),
        'Tidak dapat membuat rencana.',
      );
      return '';
    }

    final planText = steps
        .asMap()
        .entries
        .map((e) => '${e.key + 1}. ${e.value}')
        .join('\n');
    await reply(
      InboundMessage(
        channel: session.channel,
        userKey: session.userKey,
        sessionKey: session.id,
        text: goal,
      ),
      'Rencana:\n$planText\n\nMenjalankan langkah…',
    );

    final outcomes = <String>[];
    for (var i = 0; i < steps.length; i++) {
      final step = steps[i];
      final stepSession = Session(
        id: '${session.id}/plan/${i + 1}',
        channel: session.channel,
        userKey: session.userKey,
      );
      final handle = loopFactory();
      String stepReply;
      try {
        stepReply = await handle(
          InboundMessage(
            channel: 'plan',
            userKey: session.userKey,
            sessionKey: stepSession.id,
            text:
                'Langkah ${i + 1}/${steps.length}: $step\n\nKonteks tujuan: $goal',
          ),
          stepSession,
        );
      } catch (e) {
        stepReply = '(langkah gagal: $e)';
      }
      final clipped = stepReply.trim().length > maxOutcomeChars
          ? '${stepReply.trim().substring(0, maxOutcomeChars)}…'
          : stepReply.trim();
      outcomes.add('Langkah ${i + 1}: $step → ${clipped.isEmpty ? '(kosong)' : clipped}');
    }

    final summary = StringBuffer()
      ..writeln('Selesai ${steps.length} langkah.')
      ..writeln(outcomes.join('\n'));
    await reply(
      InboundMessage(
        channel: session.channel,
        userKey: session.userKey,
        sessionKey: session.id,
        text: goal,
      ),
      summary.toString(),
    );
    return summary.toString();
  }
}
