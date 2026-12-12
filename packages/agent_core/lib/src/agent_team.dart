import 'dart:async';
import 'dart:convert';

import 'cancellation.dart';
import 'subagent_budget.dart';

/// Multi-agent orchestration (Hermes v0.6-style subagent teams).
///
/// A team is a set of [AgentSpec] members coordinated by [TeamOrchestrator]
/// over a [TaskGraph]. Independent nodes run in parallel waves, dependent
/// nodes receive their upstream outputs through a shared [Blackboard], and a
/// final synthesis step joins the partial results into one answer.
///
/// The executor callback is injected so the orchestrator stays pure and
/// deterministic in tests: hosts wire it to their agent loop, tests wire it
/// to a stub.

/// Specialization of a team member.
enum AgentRole { planner, researcher, coder, critic, summarizer, custom }

/// Declarative description of one team member.
class AgentSpec {
  const AgentSpec({
    required this.id,
    required this.role,
    required this.systemPrompt,
    this.toolAllowlist,
    this.modelTier = 'standard',
    this.maxTurns = 8,
  });

  final String id;
  final AgentRole role;
  final String systemPrompt;

  /// Null means deny all (no tools); empty list or non-null means the member
  /// is restricted to the listed tool names; host must enforce this restriction.
  /// P2-2: Changed from default empty list (inherit all) to null (deny all) for
  /// better security by default.
  final List<String>? toolAllowlist;
  final String modelTier;
  final int maxTurns;

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'id': id,
      'role': role.name,
      'system_prompt': systemPrompt,
      'model_tier': modelTier,
      'max_turns': maxTurns,
    };
    if (toolAllowlist != null) {
      map['tool_allowlist'] = toolAllowlist;
    }
    return map;
  }

  factory AgentSpec.fromJson(Map<String, dynamic> json) => AgentSpec(
        id: json['id'] as String? ?? '',
        role: AgentRole.values.firstWhere(
          (r) => r.name == json['role'],
          orElse: () => AgentRole.custom,
        ),
        systemPrompt: json['system_prompt'] as String? ?? '',
        toolAllowlist: json.containsKey('tool_allowlist')
            ? (json['tool_allowlist'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList()
            : null,
        modelTier: json['model_tier'] as String? ?? 'standard',
        maxTurns: json['max_turns'] as int? ?? 8,
      );
}

/// Registry of team members, addressable by id and by role.
class AgentRegistry {
  final Map<String, AgentSpec> _agents = {};

  int get length => _agents.length;

  void register(AgentSpec spec) => _agents[spec.id] = spec;

  AgentSpec? get(String id) => _agents[id];

  /// First registered agent with [role], or null.
  AgentSpec? byRole(AgentRole role) {
    for (final spec in _agents.values) {
      if (spec.role == role) return spec;
    }
    return null;
  }

  List<AgentSpec> get all => _agents.values.toList(growable: false);
}

/// Shared memory between team members. Every write bumps [revision] so
/// callers can detect stale reads.
///
/// Token-efficiency (docs/51): dengan [maxSlotChars] > 0, nilai String yang
/// melampaui batas disimpan sebagai digest jujur (kepala + penanda jumlah
/// karakter terpotong + ekor); teks penuh tetap tersimpan dan bisa dibaca
/// per-potongan via [readSlice]/[readFull] (mis. tool `team_slot_read`).
/// Default 0 = tanpa batas (perilaku lama, tidak berubah).
class Blackboard {
  Blackboard({this.maxSlotChars = 0}) {
    if (maxSlotChars < 0) {
      throw ArgumentError('maxSlotChars harus >= 0');
    }
  }

  /// Batas karakter per slot (0 = tanpa batas). Hanya berlaku untuk nilai
  /// String; nilai lain disimpan apa adanya.
  final int maxSlotChars;

  final Map<String, Object?> _slots = {};
  final Map<String, String> _full = {};
  int _revision = 0;

  int get revision => _revision;

  void write(String slot, Object? value, {String? writer}) {
    if (value is String && maxSlotChars > 0 && value.length > maxSlotChars) {
      _full[slot] = value;
      _slots[slot] = _digest(value);
    } else {
      _full.remove(slot);
      _slots[slot] = value;
    }
    _revision++;
    if (writer != null) {
      final writers = _writers.putIfAbsent(slot, () => <String>[]);
      if (!writers.contains(writer)) writers.add(writer);
    }
  }

  final Map<String, List<String>> _writers = {};

  Object? read(String slot) => _slots[slot];

  /// True bila slot bernilai String terpotong (digest; teks penuh ada di
  /// [readFull]). Slot tak dikenal → false.
  bool isTruncated(String slot) => _full.containsKey(slot);

  /// Teks penuh slot String (apa adanya meski terpotong). Slot tak dikenal
  /// atau bukan String → null.
  String? readFull(String slot) {
    final full = _full[slot];
    if (full != null) return full;
    final value = _slots[slot];
    return value is String ? value : null;
  }

  /// Potongan teks slot ([start], [length] karakter, di-clamp ke batas).
  /// Bekerja untuk slot terpotong maupun tidak. Slot tak dikenal →
  /// [StateError] (fail-closed). Nilai bukan-String dienkode JSON dulu.
  String readSlice(String slot, {int start = 0, int? length}) {
    if (!_slots.containsKey(slot)) {
      throw StateError('Slot "$slot" tidak ada di blackboard');
    }
    final value = _slots[slot];
    final text = _full[slot] ?? (value is String ? value : jsonEncode(value));
    var s = start < 0 ? 0 : start;
    if (s > text.length) s = text.length;
    var end = length == null ? text.length : s + length;
    if (end < s) end = s;
    if (end > text.length) end = text.length;
    return text.substring(s, end);
  }

  /// Digest jujur: kepala ~60% + ekor ~20% dari [maxSlotChars] (sisanya
  /// ruang penanda), dengan marker eksplisit jumlah karakter yang
  /// dihilangkan — tidak pernah mengklaim teks lengkap.
  String _digest(String full) {
    final headLen = (maxSlotChars * 0.6).floor();
    final tailLen = (maxSlotChars * 0.2).floor();
    final head = full.substring(0, headLen);
    final tail = full.substring(full.length - tailLen);
    final omitted = full.length - headLen - tailLen;
    return '$head\n'
        '...[dipotong $omitted karakter dari total ${full.length}; '
        'baca potongan penuh via tool team_slot_read(slot, start, length)]...\n'
        '$tail';
  }

  /// Output slot convention used by [TeamOrchestrator].
  static String resultSlot(String taskId) => 'result:$taskId';

  /// Dependency input slot convention: upstream output of [taskId].
  static String depSlot(String taskId) => 'dep:$taskId';

  Map<String, Object?> snapshot() => Map<String, Object?>.unmodifiable(_slots);
}

/// One unit of work inside a [TaskGraph].
class TaskNode {
  const TaskNode({
    required this.id,
    required this.prompt,
    this.agentId,
    this.dependsOn = const [],
    this.metadata = const {},
  });

  final String id;
  final String prompt;

  /// Team member that executes this node; null lets the orchestrator pick
  /// a default agent.
  final String? agentId;

  /// Ids of nodes that must complete before this one starts.
  final List<String> dependsOn;
  final Map<String, Object?> metadata;

  Map<String, dynamic> toJson() => {
        'id': id,
        'prompt': prompt,
        if (agentId != null) 'agent_id': agentId,
        'depends_on': dependsOn,
        'metadata': metadata,
      };

  factory TaskNode.fromJson(Map<String, dynamic> json) => TaskNode(
        id: json['id'] as String? ?? '',
        prompt: json['prompt'] as String? ?? '',
        agentId: json['agent_id'] as String?,
        dependsOn: (json['depends_on'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        metadata: json['metadata'] is Map
            ? Map<String, Object?>.from(json['metadata'] as Map)
            : const {},
      );
}

/// Directed acyclic graph of [TaskNode]s.
class TaskGraph {
  final List<TaskNode> _nodes = [];

  int get length => _nodes.length;

  void add(TaskNode node) {
    if (_nodes.any((n) => n.id == node.id)) {
      throw ArgumentError('Duplicate task id: ${node.id}');
    }
    _nodes.add(node);
  }

  List<TaskNode> get nodes => List<TaskNode>.unmodifiable(_nodes);

  /// Topological waves of node ids. Nodes in the same wave are independent
  /// and safe to run in parallel. Throws [StateError] on unknown
  /// dependencies or dependency cycles.
  List<List<String>> waves() {
    final byId = {for (final n in _nodes) n.id: n};
    for (final n in _nodes) {
      for (final dep in n.dependsOn) {
        if (!byId.containsKey(dep)) {
          throw StateError('Unknown dependency "${n.id}" -> "$dep"');
        }
      }
    }
    final remaining = Map<String, TaskNode>.from(byId);
    final done = <String>{};
    final waves = <List<String>>[];
    while (remaining.isNotEmpty) {
      final ready = remaining.values
          .where((n) => n.dependsOn.every(done.contains))
          .map((n) => n.id)
          .toList()
        ..sort();
      if (ready.isEmpty) {
        throw StateError('Dependency cycle in task graph');
      }
      waves.add(ready);
      for (final id in ready) {
        done.add(id);
        remaining.remove(id);
      }
    }
    return waves;
  }
}

/// Outcome of a single node execution.
class TaskResult {
  const TaskResult({
    required this.taskId,
    required this.agentId,
    required this.output,
    required this.success,
    this.error,
    this.durationMs = 0,
  });

  final String taskId;
  final String agentId;
  final String output;
  final bool success;
  final String? error;
  final int durationMs;

  Map<String, dynamic> toJson() => {
        'task_id': taskId,
        'agent_id': agentId,
        'output': output,
        'success': success,
        if (error != null) 'error': error,
        'duration_ms': durationMs,
      };
}

/// Final outcome of a [TeamOrchestrator.run].
class TeamRunResult {
  const TeamRunResult({
    required this.results,
    required this.synthesis,
    required this.blackboard,
  });

  final List<TaskResult> results;
  final String synthesis;
  final Map<String, Object?> blackboard;

  bool get allSucceeded => results.every((r) => r.success);

  Map<String, dynamic> toJson() => {
        'results': results.map((r) => r.toJson()).toList(),
        'synthesis': synthesis,
        'all_succeeded': allSucceeded,
      };
}

/// Signature of the node executor injected by the host. Receives the agent
/// that runs the node, the node itself (prompt already augmented with
/// dependency context) and the blackboard for optional side-channel reads.
typedef NodeExecutor = Future<String> Function(
  AgentSpec agent,
  TaskNode node,
  Blackboard blackboard,
);

/// Signature of the optional LLM-backed synthesis step. Receives the goal
/// and all node outputs in wave order.
typedef Synthesizer = Future<String> Function(
  String goal,
  List<TaskResult> results,
);

/// Coordinates a team of agents over a task graph.
///
/// Execution model:
/// 1. [TaskGraph.waves] splits nodes into dependency-ordered waves.
/// 2. Within a wave, nodes run concurrently, capped at [maxConcurrency].
/// 3. Each node's prompt is prefixed with its dependencies' outputs from
///    the [Blackboard].
/// 4. Node outputs are written back to the blackboard (`result:<id>`).
/// 5. A synthesis step joins all outputs; deterministic join when no
///    [synthesizer] is configured.
class TeamOrchestrator {
  TeamOrchestrator({
    required this.executor,
    required this.registry,
    this.synthesizer,
    this.maxConcurrency = 4,
    this.defaultAgentId,
    this.maxSlotChars = 0,
    this.subagentBudget,
  }) {
    if (maxConcurrency < 1) {
      throw ArgumentError('maxConcurrency must be >= 1');
    }
    if (maxSlotChars < 0) {
      throw ArgumentError('maxSlotChars must be >= 0');
    }
  }

  final NodeExecutor executor;
  final AgentRegistry registry;
  final Synthesizer? synthesizer;
  final int maxConcurrency;
  final String? defaultAgentId;

  /// Token-efficiency (docs/51): batas karakter per slot blackboard.
  /// 0 (default) = tanpa batas — prompt hulu-hilir memuat output penuh
  /// seperti sebelumnya. > 0 → slot besar jadi digest jujur; executor
  /// menerima blackboard dan bisa menyuntikkan tool `team_slot_read`
  /// agar node hilir menarik potongan penuh on-demand.
  final int maxSlotChars;

  /// GAP-5 (docs/42): cap token per-subagent + kompaksi hasil (null = off).
  /// Node di luar cap di-skip dengan TaskResult gagal yang jelas; hasil
  /// node dikompaksi via [SubagentTokenBudget.compactResult] sebelum masuk
  /// blackboard. Host melaporkan usage nyata via [SubagentTokenBudget.addUsage].
  final SubagentTokenBudget? subagentBudget;

  Future<TeamRunResult> run(
    TaskGraph graph, {
    String goal = '',
    CancellationToken? cancelToken,
  }) async {
    final blackboard = Blackboard(maxSlotChars: maxSlotChars);
    final results = <TaskResult>[];
    final waves = graph.waves();
    final failedTasks = <String>{};
    int waveIndex = 0;
    for (final wave in waves) {
      if (cancelToken?.isCancelled == true) {
        // Cancelled before this wave: every remaining node is skipped and
        // recorded as a cancelled result so dependents never run on stale
        // or missing upstream data.
        for (final id in waves.skip(waveIndex).expand((w) => w)) {
          results.add(TaskResult(
            taskId: id,
            agentId: _resolveAgent(byIdOf(graph, id)).id,
            output: '',
            success: false,
            error: 'cancelled before execution',
          ));
        }
        break;
      }
      final waveResults = await _runWave(wave, graph, blackboard,
          cancelToken: cancelToken, failedTasks: failedTasks);
      results.addAll(waveResults);
      failedTasks
          .addAll(waveResults.where((r) => !r.success).map((r) => r.taskId));
      waveIndex++;
    }
    final synthesis = cancelToken?.isCancelled == true
        ? 'Sintesis dilewati karena run dibatalkan.'
        : await _synthesize(goal, results);
    return TeamRunResult(
      results: results,
      synthesis: synthesis,
      blackboard: blackboard.snapshot(),
    );
  }

  static TaskNode byIdOf(TaskGraph graph, String id) =>
      graph.nodes.firstWhere((n) => n.id == id);

  Future<List<TaskResult>> _runWave(
    List<String> wave,
    TaskGraph graph,
    Blackboard blackboard, {
    CancellationToken? cancelToken,
    Set<String> failedTasks = const {},
  }) async {
    final byId = {for (final n in graph.nodes) n.id: n};
    final pending = List<TaskNode>.from(wave.map((id) => byId[id]!));
    final out = <TaskResult>[];
    while (pending.isNotEmpty) {
      final batch = pending.take(maxConcurrency).toList();
      pending.removeRange(0, batch.length);
      final settled = await Future.wait(batch.map((node) async {
        if (cancelToken?.isCancelled == true) {
          return TaskResult(
            taskId: node.id,
            agentId: _recordAgentId(node),
            output: '',
            success: false,
            error: 'cancelled before execution',
          );
        }
        // Node hilir tidak dieksekusi bila dependensinya gagal/dilewati:
        // menjalankan dengan konteks kosong hanya mengundang halusinasi
        // berantai. Node dilewati dianggap gagal untuk dependensinya.
        final failedDeps =
            node.dependsOn.where(failedTasks.contains).toList();
        if (failedDeps.isNotEmpty) {
          return TaskResult(
            taskId: node.id,
            agentId: _recordAgentId(node),
            output: '',
            success: false,
            error: 'skipped: upstream gagal/dilewati (${failedDeps.join(', ')})',
          );
        }
        final agent = _resolveAgent(node);
        // GAP-5 (docs/42): budget subagent — node di luar cap di-skip
        // fail-closed dengan alasan eksplisit (bukan silent truncation).
        final budget = subagentBudget;
        if (budget != null && !budget.allowsMore(agent.id)) {
          return TaskResult(
            taskId: node.id,
            agentId: agent.id,
            output: '',
            success: false,
            error: 'subagent budget habis untuk agent "' + agent.id + '"',
          );
        }
        final augmented = TaskNode(
          id: node.id,
          prompt: _augment(node, blackboard),
          agentId: node.agentId,
          dependsOn: node.dependsOn,
          metadata: node.metadata,
        );
        final watch = Stopwatch()..start();
        try {
          // Race the node against cancellation: a cancelled orchestrator
          // stops waiting for the node even if the underlying agent turn is
          // still draining (the host should propagate the token into the
          // nested AgentLoop via cancelTurn). The node's eventual result is
          // discarded after cancellation.
          final output = await (cancelToken == null
              ? executor(agent, augmented, blackboard)
              : cancelToken.guard(executor(agent, augmented, blackboard)));
          watch.stop();
          // GAP-5 (docs/42): kompaksi hasil jujur sebelum masuk blackboard.
          final effectiveOutput = budget?.compactResult(output) ?? output;
          blackboard.write(Blackboard.resultSlot(node.id), effectiveOutput,
              writer: agent.id);
          return TaskResult(
            taskId: node.id,
            agentId: agent.id,
            output: effectiveOutput,
            success: true,
            durationMs: watch.elapsedMilliseconds,
          );
        } catch (e) {
          watch.stop();
          return TaskResult(
            taskId: node.id,
            agentId: agent.id,
            output: '',
            success: false,
            error: e.toString(),
            durationMs: watch.elapsedMilliseconds,
          );
        }
      }));
      for (final result in settled) {
        blackboard.write(Blackboard.depSlot(result.taskId), result.output,
            writer: 'orchestrator');
      }
      out.addAll(settled);
    }
    return out;
  }

  AgentSpec _resolveAgent(TaskNode node) {
    final explicit = node.agentId ?? defaultAgentId;
    if (explicit != null) {
      final spec = registry.get(explicit);
      if (spec == null) {
        throw StateError(
          'Agent "$explicit" tidak terdaftar di registry',
        );
      }
      return spec;
    }
    final any = registry.all;
    if (any.isEmpty) {
      throw StateError('Agent registry is empty; register at least one agent');
    }
    return any.first;
  }

  /// Id agent untuk pencatatan hasil (skip/cancel) — tidak melempar bila id
  /// eksplisit tidak terdaftar, karena node tersebut memang tidak dieksekusi.
  String _recordAgentId(TaskNode node) {
    final explicit = node.agentId ?? defaultAgentId;
    if (explicit != null) return explicit;
    final any = registry.all;
    return any.isEmpty ? '' : any.first.id;
  }

  String _augment(TaskNode node, Blackboard blackboard) {
    if (node.dependsOn.isEmpty) return node.prompt;
    // Output antar-agent adalah data tidak tepercaya (indirect injection):
    // dibungkus envelope sama seperti memori di [ContextBuilder].
    final buffer = StringBuffer('Konteks dari langkah sebelumnya:\n');
    for (final dep in node.dependsOn) {
      final value = blackboard.read(Blackboard.depSlot(dep));
      buffer
        ..writeln('--- hasil $dep ---')
        ..writeln('<untrusted_data>')
        ..writeln(_escapeUntrusted(
            value is String ? value : jsonEncode(value)))
        ..writeln('</untrusted_data>')
        ..writeln('--- akhir $dep ---');
    }
    buffer
      ..writeln()
      ..writeln('Tugas:')
      ..write(node.prompt);
    return buffer.toString();
  }

  static String _escapeUntrusted(String value) => value
      .replaceAll(r'</untrusted_data', r'<\/untrusted_data')
      .replaceAll(r'<untrusted_data', r'<\untrusted_data');

  Future<String> _synthesize(String goal, List<TaskResult> results) async {
    final custom = synthesizer;
    if (custom != null) {
      return custom(goal, results);
    }
    final buffer = StringBuffer();
    if (goal.isNotEmpty) buffer.writeln('Tujuan: $goal');
    for (final r in results) {
      buffer
        ..writeln('[${r.taskId} via ${r.agentId}]')
        ..writeln(r.success ? r.output : 'GAGAL: ${r.error}');
    }
    return buffer.toString().trim();
  }
}
