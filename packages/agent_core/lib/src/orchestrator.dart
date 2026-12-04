import 'dart:convert';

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
  ///
  /// Durable execution: bila [resumeState] diberikan, eksekusi dilanjutkan
  /// dari [PlanExecuteState.nextStep] (tanpa plan ulang); bila [onStateChange]
  /// diisi, dipanggil setiap kali state berubah (setelah plan dibuat dan
  /// setelah tiap langkah selesai) — pemanggil yang menyimpan ke disk.
  /// Tanpa kedua parameter, perilaku persis seperti sebelumnya.
  Future<String> run({
    required String goal,
    required Session session,
    required ReplyFn reply,
    PlanExecuteState? resumeState,
    void Function(PlanExecuteState state)? onStateChange,
  }) async {
    List<String> steps;
    List<String> priorOutcomes;
    int startIndex;
    if (resumeState != null) {
      steps = List<String>.of(resumeState.steps);
      priorOutcomes = List<String>.of(resumeState.completedOutcomes);
      startIndex = resumeState.nextStep.clamp(0, steps.length);
      if (startIndex >= steps.length) {
        return priorOutcomes.join('\n');
      }
      final resumePlanText = steps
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
        'Melanjutkan plan (langkah ${startIndex + 1} dari ${steps.length} '
        'tersisa):\n$resumePlanText\n\nMenjalankan langkah…',
      );
    } else {
      priorOutcomes = <String>[];
      final planner = PlanExecute(llm);
      steps = await planner.plan(goal, maxSteps: maxSteps);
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
      startIndex = 0;
    }
    var state = PlanExecuteState(
      goal: goal,
      steps: steps,
      nextStep: startIndex,
      completedOutcomes: List<String>.of(priorOutcomes),
    );
    onStateChange?.call(state);

    final outcomes = List<String>.of(priorOutcomes);
    for (var i = startIndex; i < steps.length; i++) {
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
      state = PlanExecuteState(
        goal: goal,
        steps: steps,
        nextStep: i + 1,
        completedOutcomes: List<String>.of(outcomes),
      );
      onStateChange?.call(state);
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

/// Snapshot state plan-execute untuk durable execution: disimpan pemanggil
/// (mis. CLI ke `<data>/plan_state.json`) setiap kali state berubah, dan
/// dimuat kembali untuk `--resume` (lanjut dari [nextStep] tanpa plan ulang).
class PlanExecuteState {
  PlanExecuteState({
    required this.goal,
    required this.steps,
    required this.nextStep,
    required this.completedOutcomes,
  });

  factory PlanExecuteState.fromJson(Map<String, dynamic> json) {
    final stepsRaw = json['steps'];
    final outcomesRaw = json['completedOutcomes'];
    return PlanExecuteState(
      goal: json['goal'] as String? ?? '',
      steps: stepsRaw is List
          ? [for (final s in stepsRaw) s.toString()]
          : <String>[],
      nextStep: (json['nextStep'] as num?)?.toInt() ?? 0,
      completedOutcomes: outcomesRaw is List
          ? [for (final s in outcomesRaw) s.toString()]
          : <String>[],
    );
  }

  final String goal;
  final List<String> steps;

  /// Index langkah berikutnya yang harus dijalankan (0-based); == steps.length
  /// berarti semua langkah selesai.
  final int nextStep;
  final List<String> completedOutcomes;

  bool get isComplete => nextStep >= steps.length;

  Map<String, dynamic> toJson() => {
        'goal': goal,
        'steps': steps,
        'nextStep': nextStep,
        'completedOutcomes': completedOutcomes,
      };

  String encode() => jsonEncode(toJson());

  static PlanExecuteState? tryDecode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return PlanExecuteState.fromJson(decoded);
      }
    } catch (_) {} // best-effort: state korup → resume ditolak pemanggil
    return null;
  }
}
