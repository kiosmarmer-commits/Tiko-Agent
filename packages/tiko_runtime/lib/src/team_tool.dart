import 'dart:convert';

import 'package:agent_core/agent_core.dart';

/// Runs one prompt as a specific team member and returns the final text.
/// The host injects this so the tool stays decoupled from TikoRuntime.
/// [systemPrompt] is the agent's system instruction, [userPrompt] is the task.
typedef TeamTurnRunner = Future<String> Function(
  String systemPrompt,
  String userPrompt,
  AgentSpec agent,
);

/// Multi-agent team execution tool (Hermes v0.6-style orchestration).
///
/// Input is a DAG of tasks; independent tasks run in parallel waves with
/// results shared through a [Blackboard], then everything is synthesized
/// into a single answer.
class AgentTeamTool implements Tool {
  AgentTeamTool({required this.runner, this.maxTasks = 8});

  final TeamTurnRunner runner;
  final int maxTasks;

  /// Default role-specialized members, addressable by id via `agent`.
  static final AgentRegistry defaultRegistry = AgentRegistry()
    ..register(const AgentSpec(
      id: 'planner',
      role: AgentRole.planner,
      systemPrompt:
          'Kamu planner. Pecah tujuan menjadi langkah konkret dan berurutan.',
      maxTurns: 4,
    ))
    ..register(const AgentSpec(
      id: 'researcher',
      role: AgentRole.researcher,
      systemPrompt:
          'Kamu researcher. Kumpulkan fakta relevan dan sitasi sumbernya.',
      maxTurns: 6,
    ))
    ..register(const AgentSpec(
      id: 'coder',
      role: AgentRole.coder,
      systemPrompt: 'Kamu coder. Tulis kode yang benar, lengkap, dan siap uji.',
      maxTurns: 6,
    ))
    ..register(const AgentSpec(
      id: 'critic',
      role: AgentRole.critic,
      systemPrompt:
          'Kamu critic. Temukan cacat, risiko, dan langkah yang belum terverifikasi.',
      maxTurns: 4,
    ))
    ..register(const AgentSpec(
      id: 'summarizer',
      role: AgentRole.summarizer,
      systemPrompt: 'Kamu summarizer. Rangkum temuan menjadi jawaban akhir ringkas.',
      maxTurns: 4,
    ));

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'agent_team',
        description:
            'Jalankan tim multi-agent pada DAG tugas; tugas independen '
            'berjalan paralel dan hasilnya disintesis. Input: goal + tasks.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'goal': {'type': 'string'},
            'tasks': {
              'type': 'array',
              'description':
                  'Daftar tugas: {id, prompt, agent?, depends_on?: [id]}',
              'items': {
                'type': 'object',
                'properties': {
                  'id': {'type': 'string'},
                  'prompt': {'type': 'string'},
                  'agent': {
                    'type': 'string',
                    'description':
                        'Id anggota tim: planner|researcher|coder|critic|summarizer',
                  },
                  'depends_on': {
                    'type': 'array',
                    'items': {'type': 'string'},
                  },
                },
                'required': ['id', 'prompt'],
              },
            },
          },
          'required': ['goal', 'tasks'],
        },
        risk: 'medium',
        timeoutSec: 600,
        maxOutputChars: 40000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final goal = (args['goal'] as String?)?.trim() ?? '';
    final rawTasks = args['tasks'];
    if (rawTasks is! List || rawTasks.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'tasks wajib berupa daftar tidak kosong',
        isError: true,
      );
    }
    if (rawTasks.length > maxTasks) {
      return ToolResult(
        callId: '',
        content: 'terlalu banyak tugas (maks $maxTasks)',
        isError: true,
      );
    }
    final graph = TaskGraph();
    try {
      for (final raw in rawTasks) {
        if (raw is! Map) {
          return const ToolResult(
            callId: '',
            content: 'setiap task harus berupa objek',
            isError: true,
          );
        }
        final map = Map<String, dynamic>.from(raw);
        if (map['agent'] != null && map['agent_id'] == null) {
          map['agent_id'] = map.remove('agent');
        }
        final node = TaskNode.fromJson(map);
        if (node.id.isEmpty || node.prompt.trim().isEmpty) {
          return const ToolResult(
            callId: '',
            content: 'setiap task butuh id dan prompt',
            isError: true,
          );
        }
        graph.add(node);
      }
    } on ArgumentError catch (e) {
      return ToolResult(callId: '', content: e.message ?? '$e', isError: true);
    } on StateError catch (e) {
      return ToolResult(callId: '', content: e.message, isError: true);
    }

    final orchestrator = TeamOrchestrator(
      executor: (agent, node, blackboard) async {
        return runner(agent.systemPrompt, node.prompt, agent);
      },
      registry: defaultRegistry,
    );

    try {
      final result = await orchestrator.run(graph, goal: goal);
      final failed = result.results.where((r) => !r.success).toList();
      final buffer = StringBuffer();
      if (result.synthesis.isNotEmpty) {
        buffer
          ..writeln(result.synthesis)
          ..writeln();
      }
      buffer.writeln('--- status tugas ---');
      for (final r in result.results) {
        buffer.writeln(
          '${r.success ? "OK" : "GAGAL"}\t${r.taskId}\t'
          '${r.agentId}\t${r.durationMs}ms',
        );
      }
      return ToolResult(
        callId: '',
        content: buffer.toString().trim(),
        isError: failed.length == result.results.length &&
            result.results.isNotEmpty,
      );
    } on StateError catch (e) {
      return ToolResult(callId: '', content: e.message, isError: true);
    }
  }
}

/// Fase C — starter dipakai [BotTeamTool] menjalankan orkestra tim penuh;
/// host menyuntikkan ke `TikoRuntime.runBotTeam`.
typedef BotTeamStarter = Future<Map<String, dynamic>> Function({
  required String goal,
  String? teamId,
  String? verifyCommand,
  int? maxConcurrency,
});

/// Orkestra bot team tingkat tinggi (Fase C): beda dengan [AgentTeamTool]
/// yang minta DAG eksplisit dari model — tool ini otomatis mendekomposisi
/// tujuan (planner), mengeksekusi DAG paralel, menyintesis, mereview, dan
/// (opsional) menggate keluaran dengan verifikasi objektif Fase B.
class BotTeamTool implements Tool {
  BotTeamTool({required this.starter});

  final BotTeamStarter starter;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'bot_team',
        description:
            'Jalankan tim bot pada satu tujuan: dekomposisi otomatis '
            '(planner) -> DAG tugas paralel anggota terspesialisasi -> '
            'sintesis -> review critic. Input: goal wajib; team_id tim '
            'tersimpan (opsional); verify_command gate objektif (opsional).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'goal': {'type': 'string'},
            'team_id': {
              'type': 'string',
              'description': 'Id tim tersimpan; kosong = tim bawaan.',
            },
            'verify_command': {
              'type': 'string',
              'description':
                  'Perintah verifikasi objektif (exit 0 = sukses) yang '
                  'dijalankan setelah eksekusi.',
            },
            'max_concurrency': {'type': 'integer'},
          },
          'required': ['goal'],
        },
        risk: 'medium',
        timeoutSec: 1200,
        maxOutputChars: 60000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final goal = (args['goal'] as String?)?.trim() ?? '';
    if (goal.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'goal wajib: tujuan utama yang didelegasikan ke tim.',
        isError: true,
      );
    }
    final concurrencyRaw = args['max_concurrency'];
    final concurrency = concurrencyRaw is int ? concurrencyRaw : null;
    try {
      final result = await starter(
        goal: goal,
        teamId: (args['team_id'] as String?)?.trim(),
        verifyCommand: (args['verify_command'] as String?)?.trim(),
        maxConcurrency: concurrency,
      );
      return ToolResult(
        callId: '',
        content: const JsonEncoder.withIndent('  ').convert(result),
        isError: result['success'] != true,
      );
    } catch (e) {
      return ToolResult(
        callId: '',
        content: 'orkestra tim gagal dijalankan: $e',
        isError: true,
      );
    }
  }
}

/// Token-efficiency (docs/51): tool baca-potongan blackboard tim. Terikat ke
/// [Blackboard] run yang sedang berjalan (host menyuntikkan instance per-run
/// ke turn anggota via `extraTools`). Read-only dan fail-closed: slot tidak
/// ada atau argumen tidak valid → hasil error, bukan exception.
class TeamSlotReadTool implements Tool {
  TeamSlotReadTool({required this.blackboard});

  final Blackboard blackboard;

  /// Batas karakter hasil per panggilan (payload terkendali meski pemanggil
  /// minta potongan besar).
  static const int maxSliceChars = 20000;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'team_slot_read',
        description:
            'Baca potongan output lengkap dari blackboard tim (slot hasil '
            'node: "result:<id>" atau input dependensi "dep:<id>") yang di '
            'digest terpotong. Args: slot wajib; start (default 0); length '
            '(default sampai akhir). Read-only.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'slot': {
              'type': 'string',
              'description': 'Nama slot: result:<task_id> atau dep:<task_id>',
            },
            'start': {
              'type': 'integer',
              'description': 'Offset karakter awal (default 0)',
            },
            'length': {
              'type': 'integer',
              'description': 'Panjang karakter (default sampai akhir)',
            },
          },
          'required': ['slot'],
        },
        risk: 'low',
        timeoutSec: 5,
        maxOutputChars: maxSliceChars + 200,
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final slot = (args['slot'] as String?)?.trim() ?? '';
    if (slot.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'slot wajib diisi (mis. "result:t1")',
        isError: true,
      );
    }
    final startRaw = args['start'];
    if (startRaw != null && startRaw is! int) {
      return ToolResult(
        callId: '',
        content: 'start harus integer (dapat: ${startRaw.runtimeType})',
        isError: true,
      );
    }
    final lengthRaw = args['length'];
    if (lengthRaw != null && lengthRaw is! int) {
      return ToolResult(
        callId: '',
        content: 'length harus integer (dapat: ${lengthRaw.runtimeType})',
        isError: true,
      );
    }
    try {
      final slice = blackboard.readSlice(
        slot,
        start: startRaw as int? ?? 0,
        length: lengthRaw as int?,
      );
      final total = blackboard.readFull(slot)?.length;
      final header = total == null
          ? '[${slot.replaceFirst('\n', ' ')}]'
          : '[$slot | potongan ${startRaw as int? ?? 0}'
              '..${(startRaw as int? ?? 0) + slice.length} dari $total char]';
      final payload = slice.length > maxSliceChars
          ? '${slice.substring(0, maxSliceChars)}\n…[hasil dipotong ke '
              '$maxSliceChars char; lanjutkan dengan start berikutnya]'
          : slice;
      return ToolResult(
        callId: '',
        content: '$header\n$payload',
        isError: false,
      );
    } on StateError catch (e) {
      return ToolResult(callId: '', content: e.message, isError: true);
    }
  }
}
