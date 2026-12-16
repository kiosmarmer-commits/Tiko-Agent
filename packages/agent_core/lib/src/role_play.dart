/// Role-play dua persona ala **CAMEL** (camel-ai/camel, docs/103) —
/// inception prompting: task spec diberikan ke dua persona (task-setting
/// agent dan task-executing agent) yang berdialog bergantian sampai tugas
/// selesai atau batas turn tercapai.
///
/// Deterministik dan offline: fungsi `call` per persona disuntik host
/// (modul tidak pernah memanggil LLM sendiri). Stop phrase default
/// `TASK DONE` mengikuti protokol CAMEL asli (case-insensitive).
library;

/// Peran persona dalam dialog.
class RolePlayPersona {
  const RolePlayPersona({
    required this.name,
    required this.systemPrompt,
  });

  final String name;
  final String systemPrompt;
}

/// Satu turn dialog.
class RolePlayTurn {
  const RolePlayTurn({
    required this.index,
    required this.speaker,
    required this.content,
  });

  final int index;
  final String speaker;
  final String content;

  Map<String, dynamic> toJson() => {
        'index': index,
        'speaker': speaker,
        'content': content,
      };
}

/// Hasil satu sesi role-play.
class RolePlaySessionResult {
  const RolePlaySessionResult({
    required this.task,
    required this.turns,
    required this.completed,
    required this.stopReason,
  });

  final String task;
  final List<RolePlayTurn> turns;

  /// True bila stop phrase muncul sebelum [maxTurns] habis.
  final bool completed;

  /// 'done' | 'max_turns' | 'empty'
  final String stopReason;

  Map<String, dynamic> toJson() => {
        'task': task,
        'completed': completed,
        'stop_reason': stopReason,
        'turns': [for (final t in turns) t.toJson()],
      };
}

/// Konfigurasi sesi CAMEL.
class RolePlayConfig {
  const RolePlayConfig({
    this.maxTurns = 12,
    this.stopPhrase = 'TASK DONE',
    this.initialMessage,
  });

  /// Batas turn dialog (2..30; CAMEL asli memakai batas serupa).
  final int maxTurns;

  /// Frasa stop case-insensitive — muncul di jawaban → sesi selesai.
  final String stopPhrase;

  /// Pesan pembuka task-setting agent (opsional; default = task spec).
  final String? initialMessage;
}

/// Sesi role-play dua persona (docs/103). Persona A (task-setting)
/// membuka, persona B (task-executing) menjawab, bergantian. `call` menerima
/// (persona, riwayat dialog) dan mengembalikan jawaban — host bebas memakai
/// provider apa pun; di test, stub deterministik.
class CamelRolePlaySession {
  const CamelRolePlaySession({
    required this.settingPersona,
    required this.executingPersona,
    required this.task,
    this.config = const RolePlayConfig(),
    required Future<String> Function(RolePlayPersona persona,
            List<RolePlayTurn> history)
        call,
  })  : _call = call;

  static bool _validConfig(RolePlayConfig c) =>
      c.maxTurns >= 2 && c.maxTurns <= 30;

  final RolePlayPersona settingPersona;
  final RolePlayPersona executingPersona;
  final String task;
  final RolePlayConfig config;
  final Future<String> Function(RolePlayPersona persona,
      List<RolePlayTurn> history) _call;

  static bool maxTurnsIsValid(RolePlayConfig c) =>
      c.maxTurns >= 2 && c.maxTurns <= 30;

  /// Jalankan sesi. Fail-closed: jawaban kosong → berhenti dengan
  /// stopReason `empty` (tidak berputar tanpa progres).
  Future<RolePlaySessionResult> run() async {
    assert(_validConfig(config));
    final turns = <RolePlayTurn>[];
    final stop = RegExp(
      RegExp.escape(config.stopPhrase),
      caseSensitive: false,
    );
    var next = settingPersona;
    var isFirst = true;
    while (turns.length < config.maxTurns) {
      final content = (await _call(next, List.unmodifiable(turns))).trim();
      if (content.isEmpty) {
        return RolePlaySessionResult(
          task: task,
          turns: turns,
          completed: false,
          stopReason: 'empty',
        );
      }
      turns.add(RolePlayTurn(
        index: turns.length,
        speaker: next.name,
        content: content,
      ));
      if (stop.hasMatch(content)) {
        return RolePlaySessionResult(
          task: task,
          turns: turns,
          completed: true,
          stopReason: 'done',
        );
      }
      if (isFirst) {
        // Turn kedua adalah persona eksekutor; setelah itu bergantian.
        next = executingPersona;
        isFirst = false;
      } else {
        next = next == settingPersona ? executingPersona : settingPersona;
      }
    }
    return RolePlaySessionResult(
      task: task,
      turns: turns,
      completed: false,
      stopReason: 'max_turns',
    );
  }
}
