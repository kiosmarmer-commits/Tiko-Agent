import 'dart:async';
import 'dart:convert';
import 'package:agent_core/agent_core.dart';

typedef SubagentRunner = Future<SubagentResult> Function({
  required String goal,
  required String context,
  required Session parent,
  required int depth,
  required SubagentBudget budget,
  required Set<String> allowedTools,
});

/// Budget constraints for a subagent (P1-09).
class SubagentBudget {
  const SubagentBudget({
    this.maxTokens = 4000,
    this.maxTimeSeconds = 120,
    this.maxToolCalls = 10,
    this.maxCost = 0.5,
  });

  final int maxTokens;
  final int maxTimeSeconds;
  final int maxToolCalls;
  final double maxCost;

  Map<String, dynamic> toJson() => {
    'max_tokens': maxTokens,
    'max_time_seconds': maxTimeSeconds,
    'max_tool_calls': maxToolCalls,
    'max_cost': maxCost,
  };
}

/// Structured result from a subagent execution (P1-09).
class SubagentResult {
  const SubagentResult({
    required this.success,
    required this.output,
    this.error,
    this.tokenCount = 0,
    this.timeSeconds = 0.0,
    this.toolCallCount = 0,
    this.cost = 0.0,
    this.subagentId,
    this.parentId,
    this.startedAt,
    this.completedAt,
  });

  final bool success;
  final String output;
  final String? error;
  final int tokenCount;
  final double timeSeconds;
  final int toolCallCount;
  final double cost;
  final String? subagentId;
  final String? parentId;
  final DateTime? startedAt;
  final DateTime? completedAt;

  Map<String, dynamic> toJson() => {
    'success': success,
    'output': output,
    'error': error,
    'token_count': tokenCount,
    'time_seconds': timeSeconds,
    'tool_call_count': toolCallCount,
    'cost': cost,
    'subagent_id': subagentId,
    'parent_id': parentId,
    'started_at': startedAt?.toIso8601String(),
    'completed_at': completedAt?.toIso8601String(),
  };

  String toSummary() =>
      'Subagent ${success ? 'sukses' : 'gagal'}: ${output.length > 100 ? '${output.substring(0, 100)}...' : output}';
}

/// spawn_subagent — parallel research with separate token budget (ALG-04, P1-09).
class SpawnSubagentTool implements Tool {
  SpawnSubagentTool({
    this.maxDepth = 2,
    this.runner,
    this.maxSubagents = 4,
    this.defaultBudget = const SubagentBudget(),
    this.defaultAllowedTools = const {},
    this.skillRegistry,
  });

  final int maxDepth;
  final SubagentRunner? runner;
  final int maxSubagents;
  final SubagentBudget defaultBudget;
  final Set<String> defaultAllowedTools;

  /// P3 metadata skill (docs/26): registry opsional untuk preload skill
  /// ke konteks subagent via argumen `skills` (slug + rantai preload
  /// metadata `preload:` di frontmatter SKILL.md).
  final SkillRegistry? skillRegistry;

  static final _depth = <String, int>{};
  static final _activeSubagents = <String, DateTime>{};

  static int depthOf(Session s) => _depth[s.id] ?? 0;
  static void setDepth(Session s, int d) => _depth[s.id] = d;

  /// Track active subagents to enforce maxSubagents limit (P1-09).
  static bool registerSubagent(String id, {int limit = 4}) {
    if (_activeSubagents.length >= limit) return false;
    _activeSubagents[id] = DateTime.now();
    return true;
  }

  static void unregisterSubagent(String id) {
    _activeSubagents.remove(id);
  }

  static int activeSubagentCount() => _activeSubagents.length;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'spawn_subagent',
    description:
        'Bagi tugas independen ke subagent (kedalaman maks 2, subagent aktif dibatasi jumlah). Argumen: goal, context opsional, budget opsional, allowed_tools opsional.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'goal': {'type': 'string'},
        'context': {'type': 'string'},
        'budget': {
          'type': 'object',
          'properties': {
            'max_tokens': {'type': 'integer', 'minimum': 100, 'maximum': 100000},
            'max_time_seconds': {'type': 'integer', 'minimum': 1, 'maximum': 1800},
            'max_tool_calls': {'type': 'integer', 'minimum': 1, 'maximum': 100},
            'max_cost': {'type': 'number', 'minimum': 0.0, 'maximum': 10.0},
          },
        },
        'allowed_tools': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'skills': {
          'type': 'array',
          'items': {'type': 'string'},
          'description':
              'Slug skill yang dimuat penuh ke konteks subagent (ikut '
              'rantai preload skill-nya).',
        },
      },
      'required': ['goal'],
    },
    risk: 'medium',
    timeoutSec: 120,
    parallelSafe: true,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final goal = (args['goal'] as String?)?.trim() ?? '';
    if (goal.isEmpty) {
      return const ToolResult(callId: '', content: 'goal wajib', isError: true);
    }

    final depth = depthOf(ctx.session);
    if (depth >= maxDepth) {
      return ToolResult(
        callId: '',
        content: 'Batas kedalaman subagent ($maxDepth) tercapai',
        isError: true,
      );
    }

    // Check max concurrent subagents limit (P1-09)
    if (activeSubagentCount() >= maxSubagents) {
      return ToolResult(
        callId: '',
        content: 'Batas jumlah subagent aktif ($maxSubagents) tercapai',
        isError: true,
      );
    }

    var context = args['context'] as String? ?? '';
    final budget = _parseBudget(args['budget'] as Map<String, dynamic>?);
    final allowedTools = _parseAllowedTools(args['allowed_tools']);
    final skillError = _resolveSkillContext(
      requested: [
        for (final s in (args['skills'] as List? ?? const [])) '$s',
      ],
      apply: (extra) => context = '$context$extra',
    );
    if (skillError != null) {
      return ToolResult(callId: '', content: skillError, isError: true);
    }

    if (runner != null) {
      final subagentId = '${ctx.session.id}/sub/${depth + 1}/${DateTime.now().microsecondsSinceEpoch}';
      
      try {
        // Register subagent before execution
        if (!registerSubagent(subagentId, limit: maxSubagents)) {
          return const ToolResult(
            callId: '',
            content: 'Tidak dapat mendaftarkan subagent',
            isError: true,
          );
        }

        final startTime = DateTime.now();
        final result = await runner!(
          goal: goal,
          context: context,
          parent: ctx.session,
          depth: depth + 1,
          budget: budget,
          allowedTools: allowedTools,
        );
        final endTime = DateTime.now();

        // Calculate duration
        final duration = endTime.difference(startTime);
        final timeSeconds = duration.inMilliseconds / 1000.0;

        // Check budget limits
        if (result.tokenCount > budget.maxTokens) {
          unregisterSubagent(subagentId);
          return ToolResult(
            callId: '',
            content: 'Subagent melebihi batas token: ${result.tokenCount} > ${budget.maxTokens}',
            isError: true,
          );
        }
        final reportedTime = timeSeconds > result.timeSeconds
            ? timeSeconds
            : result.timeSeconds;
        if (reportedTime > budget.maxTimeSeconds) {
          unregisterSubagent(subagentId);
          return ToolResult(
            callId: '',
            content: 'Subagent melebihi batas waktu: ${reportedTime.toStringAsFixed(2)}s > ${budget.maxTimeSeconds}s',
            isError: true,
          );
        }
        if (result.toolCallCount > budget.maxToolCalls) {
          unregisterSubagent(subagentId);
          return ToolResult(
            callId: '',
            content: 'Subagent melebihi batas tool calls: ${result.toolCallCount} > ${budget.maxToolCalls}',
            isError: true,
          );
        }
        if (result.cost > budget.maxCost) {
          unregisterSubagent(subagentId);
          return ToolResult(
            callId: '',
            content: 'Subagent melebihi batas biaya: ${result.cost} > ${budget.maxCost}',
            isError: true,
          );
        }

        // Unregister subagent after successful completion
        unregisterSubagent(subagentId);

        final payload = result.toJson();
        final content =
            '${result.toSummary()}\n\n<subagent_result>${jsonEncode(payload)}</subagent_result>';
        return ToolResult(
          callId: '',
          content: content,
          isError: !result.success,
        );
      } catch (e) {
        unregisterSubagent(subagentId);
        return ToolResult(
          callId: '',
          content: 'subagent error: $e',
          isError: true,
        );
      }
    }

    return ToolResult(
      callId: '',
      content:
          'SUBAGENT_REQUEST depth=${depth + 1}\ngoal: $goal\ncontext: $context\n'
          '(Host belum memasang runner subagent.)',
    );
  }

  /// P3: resolusi preload skill — untuk tiap slug yang diminta, muat body
  /// penuh + rantai `preload:` (dengan guard siklus dan kedalaman). Slug
  /// tidak dikenal gagal fail-closed (pesan eksplisit, bukan diam-diam).
  String? _resolveSkillContext({
    required List<String> requested,
    required void Function(String extra) apply,
  }) {
    final registry = skillRegistry;
    if (requested.isEmpty) return null;
    if (registry == null) {
      return 'skill registry tidak tersedia — argumen skills tidak dapat '
          'diproses';
    }
    final buf = StringBuffer();
    final loaded = <String>{};
    String? load(String slug, int depth) {
      if (loaded.contains(slug)) return null;
      loaded.add(slug);
      if (depth > 4) {
        return 'rantai preload skill terlalu dalam (>4) di "$slug"';
      }
      final skill = registry.get(slug);
      if (skill == null) {
        return 'skill tidak dikenal: "$slug"';
      }
      for (final dep in skill.preload) {
        final err = load(dep, depth + 1);
        if (err != null) return err;
      }
      buf
        ..writeln()
        ..writeln('[Skill:$slug]')
        ..writeln(skill.body);
      registry.recordUse(slug, success: true);
      return null;
    }

    for (final slug in requested) {
      final err = load(slug.trim(), 0);
      if (err != null) return err;
    }
    if (buf.length > 1) apply(buf.toString());
    return null;
  }

  SubagentBudget _parseBudget(Map<String, dynamic>? input) {
    if (input == null) return defaultBudget;
    return SubagentBudget(
      maxTokens: input['max_tokens'] as int? ?? defaultBudget.maxTokens,
      maxTimeSeconds: input['max_time_seconds'] as int? ?? defaultBudget.maxTimeSeconds,
      maxToolCalls: input['max_tool_calls'] as int? ?? defaultBudget.maxToolCalls,
      maxCost: input['max_cost'] as double? ?? defaultBudget.maxCost,
    );
  }

  Set<String> _parseAllowedTools(dynamic input) {
    if (input is List) {
      return input.map((e) => e.toString()).toSet();
    }
    return defaultAllowedTools;
  }
}
/// Penyimpanan task subagent latar belakang. Pola "background subagents"
/// 2026 (OpenAI Agents API / Codex): spawn tanpa memblokir turn, hasil
/// dikumpulkan belakangan lewat `subagent_collect`. Fail-closed: hanya
/// proses yang sama yang melihat store (in-memory, tidak persist).
class SubagentBackgroundStore {
  SubagentBackgroundStore._();

  static final Map<String, BackgroundTask> _tasks = {};

  /// Batas jumlah task latar belakang yang disimpan (tertua dibuang).
  static const int maxTasks = 32;

  static bool register(String id, {required String parent}) {
    if (_tasks.length >= maxTasks) {
      final oldest = _tasks.keys.first;
      if (_tasks[oldest]!.result == null) return false;
      _tasks.remove(oldest);
    }
    _tasks[id] = BackgroundTask(id: id, parent: parent);
    return true;
  }

  static BackgroundTask? get(String id) => _tasks[id];

  static void complete(String id, SubagentResult result) {
    _tasks[id]?.result = result;
  }

  static void fail(String id, Object error) {
    _tasks[id]?.error = error;
  }

  static bool remove(String id) => _tasks.remove(id) != null;

  static List<Map<String, dynamic>> snapshot() => [
    for (final task in _tasks.values)
      {
        'subagent_id': task.id,
        'parent': task.parent,
        'state': task.result != null
            ? (task.result!.success ? 'completed' : 'failed')
            : (task.error != null ? 'failed' : 'running'),
      },
  ];

  /// Dipakai test untuk reset antar kasus.
  static void clear() => _tasks.clear();
}

class BackgroundTask {
  BackgroundTask({required this.id, required this.parent});

  final String id;
  final String parent;
  SubagentResult? result;
  Object? error;
}

/// `subagent_bg` — spawn subagent TANPA memblokir turn saat ini. Mengembalikan
/// `subagent_id` segera; hasil diambil belakangan via `subagent_collect`.
/// Budget, kedalaman, dan izin tool diwarisi mekanisme spawn_subagent (P1-09).
class SubagentBackgroundSpawnTool implements Tool {
  SubagentBackgroundSpawnTool({
    this.maxDepth = 2,
    this.runner,
    this.maxSubagents = 4,
    this.defaultBudget = const SubagentBudget(),
    this.defaultAllowedTools = const {},
  });

  final int maxDepth;
  final SubagentRunner? runner;
  final int maxSubagents;
  final SubagentBudget defaultBudget;
  final Set<String> defaultAllowedTools;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'subagent_bg',
    description:
        'Spawn subagent di LATAR BELAKANG (tidak memblokir turn). Kembalikan '
        'subagent_id, lalu ambil hasilnya via subagent_collect. Cocok untuk '
        'riset paralel yang lama; budget & izin tool sama dengan '
        'spawn_subagent.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'goal': {'type': 'string'},
        'context': {'type': 'string'},
        'budget': {
          'type': 'object',
          'properties': {
            'max_tokens': {'type': 'integer', 'minimum': 100, 'maximum': 100000},
            'max_time_seconds': {'type': 'integer', 'minimum': 1, 'maximum': 1800},
            'max_tool_calls': {'type': 'integer', 'minimum': 1, 'maximum': 100},
            'max_cost': {'type': 'number', 'minimum': 0.0, 'maximum': 10.0},
          },
        },
        'allowed_tools': {
          'type': 'array',
          'items': {'type': 'string'},
        },
      },
      'required': ['goal'],
    },
    risk: 'medium',
    timeoutSec: 15,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final goal = (args['goal'] as String?)?.trim() ?? '';
    if (goal.isEmpty) {
      return const ToolResult(callId: '', content: 'goal wajib', isError: true);
    }
    if (runner == null) {
      return const ToolResult(
        callId: '',
        content: 'Host belum memasang runner subagent.',
        isError: true,
      );
    }
    final depth = SpawnSubagentTool.depthOf(ctx.session);
    if (depth >= maxDepth) {
      return ToolResult(
        callId: '',
        content: 'Batas kedalaman subagent ($maxDepth) tercapai',
        isError: true,
      );
    }
    if (SpawnSubagentTool.activeSubagentCount() >= maxSubagents) {
      return ToolResult(
        callId: '',
        content: 'Batas jumlah subagent aktif ($maxSubagents) tercapai',
        isError: true,
      );
    }

    final subagentId =
        '${ctx.session.id}/bg/${depth + 1}/${DateTime.now().microsecondsSinceEpoch}';
    if (!SubagentBackgroundStore.register(subagentId, parent: ctx.session.id)) {
      return const ToolResult(
        callId: '',
        content: 'Batas task subagent latar belakang tercapai',
        isError: true,
      );
    }
    if (!SpawnSubagentTool.registerSubagent(subagentId, limit: maxSubagents)) {
      SubagentBackgroundStore.remove(subagentId);
      return const ToolResult(
        callId: '',
        content: 'Tidak dapat mendaftarkan subagent',
        isError: true,
      );
    }

    final budget = _parseBudget(args['budget'] as Map<String, dynamic>?);
    final allowedTools = _parseAllowedTools(args['allowed_tools']);
    final context = args['context'] as String? ?? '';

    unawaited(() async {
      try {
        final result = await runner!(
          goal: goal,
          context: context,
          parent: ctx.session,
          depth: depth + 1,
          budget: budget,
          allowedTools: allowedTools,
        );
        SubagentBackgroundStore.complete(subagentId, result);
      } catch (e) {
        SubagentBackgroundStore.fail(subagentId, e);
      } finally {
        SpawnSubagentTool.unregisterSubagent(subagentId);
      }
    }());

    return ToolResult(
      callId: '',
      content: jsonEncode({
        'subagent_id': subagentId,
        'state': 'running',
        'note': 'Ambil hasil via subagent_collect {subagent_id}.',
      }),
    );
  }

  SubagentBudget _parseBudget(Map<String, dynamic>? input) {
    if (input == null) return defaultBudget;
    return SubagentBudget(
      maxTokens: input['max_tokens'] as int? ?? defaultBudget.maxTokens,
      maxTimeSeconds:
          input['max_time_seconds'] as int? ?? defaultBudget.maxTimeSeconds,
      maxToolCalls: input['max_tool_calls'] as int? ?? defaultBudget.maxToolCalls,
      maxCost: input['max_cost'] as double? ?? defaultBudget.maxCost,
    );
  }

  Set<String> _parseAllowedTools(dynamic input) {
    if (input is List) return input.map((e) => e.toString()).toSet();
    return defaultAllowedTools;
  }
}

/// `subagent_collect` — status/hasil task subagent latar belakang.
/// Tanpa `subagent_id`: daftar semua task. Dengan id: tunggu hingga
/// `wait_sec` (0-60) bila masih berjalan, lalu kembalikan hasilnya.
class SubagentCollectTool implements Tool {
  const SubagentCollectTool();

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'subagent_collect',
    description: 'Cek status atau ambil hasil subagent latar belakang. '
        'Tanpa subagent_id: daftar semua task. Dengan subagent_id: tunggu '
        'sampai wait_sec (0-60, default 5) bila masih berjalan.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'subagent_id': {'type': 'string'},
        'wait_sec': {
          'type': 'integer',
          'description': 'Tunggu hasil maksimal N detik (0-60, default 5).',
        },
      },
    },
    risk: 'low',
    timeoutSec: 70,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final id = (args['subagent_id'] as String?)?.trim() ?? '';
    if (id.isEmpty) {
      return ToolResult(
        callId: '',
        content: jsonEncode({'tasks': SubagentBackgroundStore.snapshot()}),
      );
    }
    final task = SubagentBackgroundStore.get(id);
    if (task == null) {
      return ToolResult(
        callId: '',
        content: 'Task subagent tidak dikenal: $id',
        isError: true,
      );
    }

    final waitSec = ((args['wait_sec'] as num?)?.toInt() ?? 5).clamp(0, 60);
    final deadline = DateTime.now().add(Duration(seconds: waitSec));
    while (task.result == null && task.error == null && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }

    if (task.error != null) {
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'subagent_id': id,
          'state': 'failed',
          'error': task.error.toString(),
        }),
        isError: true,
      );
    }
    if (task.result == null) {
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'subagent_id': id,
          'state': 'running',
          'note': 'Masih berjalan — coba lagi dengan wait_sec lebih besar.',
        }),
      );
    }
    SubagentBackgroundStore.remove(id);
    return ToolResult(
      callId: '',
      content: jsonEncode({'subagent_id': id, 'state': 'done', 'result': task.result!.toJson()}),
      isError: !task.result!.success,
    );
  }
}
