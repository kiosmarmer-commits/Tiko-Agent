part of 'tiko_runtime.dart';

// F30 — Meta Agent Search (arXiv 2408.08435): loop penemuan varian agent
// yang ditulis otomatis dan diuji terhadap baseline dengan bukti empiris.
//
// Di Tiko, "program agent" adalah **spesifikasi deklaratif** yang aman
// dieksekusi host — bukan kode arbitrer: [AgentProgram] memuat system
// prompt, filter tool, dan parameter loop ([EvalTaskSpec] standar dari eval
// gate F7 dipakai sebagai task emas). Meta-search memutasi program juara
// dengan strategi deterministik (tanpa LLM), mengevaluasi setiap varian
// lewat [ProgramTaskRunner] yang diinjeksi host, dan menyimpan arsip varian
// dengan metrik empirisnya — pola archive ala DGM (F26).
//
// Kontrak fail-closed:
// - Champion hanya direkomendasikan dengan bukti: sampel >= [minSamples]
//   dan meanPassRate > baseline + [minImprovement]; tanpa bukti → null.
// - Arsip persist atomik best-effort; korup → kosong, tidak pernah melempar.
// - Eksekusi nyata tetap milik host; kelas ini hanya mengukur dan memilih.

typedef ProgramTaskRunner = Future<ProgramTurnResult> Function(
  AgentProgram program,
  EvalTaskSpec task,
);

/// Hasil eksekusi satu task untuk satu program (dari host).
class ProgramTurnResult {
  const ProgramTurnResult({
    required this.success,
    required this.output,
    this.toolCalls = 0,
    this.tokensUsed = 0,
  });

  final bool success;
  final String output;
  final int toolCalls;
  final int tokensUsed;
}

/// Spesifikasi deklaratif varian agent + metrik empiris akumulatif.
class AgentProgram {
  AgentProgram({
    required this.id,
    required this.name,
    required this.systemPrompt,
    DateTime? createdAt,
    this.toolFilter = const [],
    this.maxIterations = 8,
    this.maxToolCalls = 16,
    this.maxTokensPerTask = 200000,
    this.parentId,
    this.reason = 'baseline',
    this.note,
    this.runs = 0,
    this.executions = 0,
    this.passes = 0,
    this.tokensTotal = 0,
    this.lastPassRate = 0,
  }) : createdAt = createdAt ?? DateTime.now().toUtc();

  factory AgentProgram.fromJson(Map<String, dynamic> json) => AgentProgram(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        systemPrompt: json['system_prompt'] as String? ?? '',
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? '')
                ?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        toolFilter: [
          for (final t in (json['tool_filter'] as List? ?? const []))
            if (t != null) t.toString(),
        ],
        maxIterations: json['max_iterations'] is int
            ? json['max_iterations'] as int
            : 8,
        maxToolCalls:
            json['max_tool_calls'] is int ? json['max_tool_calls'] as int : 16,
        maxTokensPerTask: json['max_tokens_per_task'] is int
            ? json['max_tokens_per_task'] as int
            : 200000,
        parentId: json['parent_id'] as String?,
        reason: json['reason'] as String? ?? 'baseline',
        note: json['note'] as String?,
        runs: json['runs'] is int ? json['runs'] as int : 0,
        executions:
            json['executions'] is int ? json['executions'] as int : 0,
        passes: json['passes'] is int ? json['passes'] as int : 0,
        tokensTotal:
            json['tokens_total'] is int ? json['tokens_total'] as int : 0,
        lastPassRate: (json['last_pass_rate'] as num?)?.toDouble() ?? 0,
      );

  final String id;
  final String name;
  final String systemPrompt;
  final List<String> toolFilter;
  final int maxIterations;
  final int maxToolCalls;
  final int maxTokensPerTask;
  final String? parentId;

  /// 'baseline' | 'mutated'.
  final String reason;
  final String? note;
  final DateTime createdAt;

  int runs;

  /// Total task yang dieksekusi (runs × jumlah task per evaluasi).
  int executions;
  int passes;
  int tokensTotal;
  double lastPassRate;

  double get meanPassRate => executions == 0 ? 0 : passes / executions;
  int get meanTokens => runs == 0 ? 0 : tokensTotal ~/ runs;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'system_prompt': systemPrompt,
        'tool_filter': toolFilter,
        'max_iterations': maxIterations,
        'max_tool_calls': maxToolCalls,
        'max_tokens_per_task': maxTokensPerTask,
        'parent_id': parentId,
        'reason': reason,
        'note': note,
        'created_at': createdAt.toUtc().toIso8601String(),
        'runs': runs,
        'executions': executions,
        'passes': passes,
        'tokens_total': tokensTotal,
        'last_pass_rate': lastPassRate,
      };
}

/// Arsip program ala DGM (F26): append-only, persist atomik, korup → kosong.
class AgentProgramArchive {
  AgentProgramArchive({required this.path, this.maxPrograms = 128});

  final String path;
  final int maxPrograms;

  final List<AgentProgram> _programs = [];
  bool _loaded = false;

  List<AgentProgram> get programs => List.unmodifiable(_programs);

  AgentProgram? get(String id) {
    for (final p in _programs) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Muat dari disk (sekali). Korup/format salah → kosong, tidak melempar.
  void load() {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = File(path);
      if (!f.existsSync()) return;
      final json = jsonDecode(f.readAsStringSync());
      if (json is! Map<String, dynamic>) return;
      final list = json['programs'];
      if (list is! List) return;
      for (final raw in list) {
        if (raw is! Map<String, dynamic>) continue;
        final p = AgentProgram.fromJson(raw);
        if (p.id.isEmpty || p.name.isEmpty) continue;
        _programs.add(p);
      }
    } catch (_) {
      _programs.clear();
    }
  }

  /// Persist atomik (tmp + rename), best-effort — gagal disk tidak melempar.
  void save() {
    try {
      final f = File(path);
      if (!f.parent.existsSync()) f.parent.createSync(recursive: true);
      final tmp = File('${f.path}.${DateTime.now().microsecondsSinceEpoch}.${_runtimeTmpSeq++}.tmp');
      tmp.writeAsStringSync(const JsonEncoder.withIndent('  ').convert({
        'schema': 'tiko-agent-program-archive/1',
        'programs': [for (final p in _programs) p.toJson()],
      }));
      tmp.renameSync(f.path);
    } catch (_) {
      // Arsip sekunder; kegagalan persist diabaikan.
    }
  }

  String _nextId() {
    var maxId = 0;
    for (final p in _programs) {
      final m = RegExp(r'^p(\d+)$').firstMatch(p.id);
      final n = m == null ? null : int.tryParse(m.group(1)!);
      if (n != null && n > maxId) maxId = n;
    }
    var next = maxId + 1;
    final ids = _programs.map((p) => p.id).toSet();
    while (ids.contains('p$next')) {
      next++;
    }
    return 'p$next';
  }

  /// Tambah program baru (id monotonik, cap FIFO). Return program tersimpan.
  AgentProgram record(AgentProgram program) {
    load();
    final withId = program.id.isEmpty
        ? AgentProgram(
            id: _nextId(),
            name: program.name,
            systemPrompt: program.systemPrompt,
            toolFilter: program.toolFilter,
            maxIterations: program.maxIterations,
            maxToolCalls: program.maxToolCalls,
            maxTokensPerTask: program.maxTokensPerTask,
            parentId: program.parentId,
            reason: program.reason,
            note: program.note,
            createdAt: program.createdAt,
          )
        : program;
    _programs.add(withId);
    while (_programs.length > maxPrograms) {
      _programs.removeAt(0);
    }
    save();
    return withId;
  }

  /// Perbarui metrik program yang sudah ada (by id). Return false bila tak
  /// dikenal.
  bool updateMetrics(String id, {required AgentProgram updated}) {
    for (var i = 0; i < _programs.length; i++) {
      if (_programs[i].id == id) {
        _programs[i] = updated;
        save();
        return true;
      }
    }
    return false;
  }
}

/// Evaluasi satu hasil turn terhadap ekspektasi task eval (aturan sama
/// dengan eval gate F7 — dipakai ulang agar satu bahasa penilaian).
bool agentProgramTaskPassed(
  EvalTaskSpec task, {
  required bool success,
  required String output,
  required int toolCalls,
  required int tokensUsed,
}) {
  if (success != task.expectSuccess) return false;
  if (tokensUsed > task.maxTokens) return false;
  if (toolCalls < task.minToolCalls) return false;
  for (final needle in task.expectContains) {
    if (!output.contains(needle)) return false;
  }
  for (final needle in task.expectNotContains) {
    if (output.contains(needle)) return false;
  }
  return true;
}

/// Loop Meta Agent Search: seed baseline → mutasi deterministik → evaluasi
/// empiris → arsip → pilih juara (fail-closed terhadap bukti).
class MetaAgentSearch {
  MetaAgentSearch({
    required this.path,
    required this.baseline,
    required this.runner,
    this.tasks = const [],
    this.minSamples = 3,
    this.minImprovement = 0.0,
    this.maxPrograms = 128,
    this.emitEvent,
  });

  final String path;
  final AgentProgram baseline;
  final ProgramTaskRunner runner;
  final List<EvalTaskSpec> tasks;
  final int minSamples;
  final double minImprovement;
  final int maxPrograms;
  final void Function(String type, Map<String, dynamic> data)? emitEvent;

  late final AgentProgramArchive archive =
      AgentProgramArchive(path: path, maxPrograms: maxPrograms);
  int _round = 0;
  bool _seeded = false;

  /// Seed baseline sekali (id p1) — dipanggil otomatis oleh generasi.
  AgentProgram seed() {
    archive.load();
    if (_seeded) return archive.get('p1') ?? baseline;
    _seeded = true;
    final existing = archive.get('p1');
    if (existing != null) return existing;
    return archive.record(baseline);
  }

  /// Evaluasi satu program terhadap seluruh task (urutan deterministik).
  /// Gagal satu task tidak menghentikan yang lain; error runner dihitung
  /// gagal. Metrik akumulatif di arsip.
  Future<AgentProgram?> evaluate(AgentProgram program) async {
    archive.load();
    final stored = archive.get(program.id);
    if (stored == null) return null;
    var passes = 0;
    var tokens = 0;
    for (final task in tasks) {
      try {
        final turn = await runner(stored, task);
        final passed = agentProgramTaskPassed(
          task,
          success: turn.success,
          output: turn.output,
          toolCalls: turn.toolCalls,
          tokensUsed: turn.tokensUsed,
        );
        if (passed) passes++;
        tokens += turn.tokensUsed;
      } catch (_) {
        tokens += 0;
      }
    }
    final rate = tasks.isEmpty ? 0.0 : passes / tasks.length;
    final updated = AgentProgram(
      id: stored.id,
      name: stored.name,
      systemPrompt: stored.systemPrompt,
      toolFilter: stored.toolFilter,
      maxIterations: stored.maxIterations,
      maxToolCalls: stored.maxToolCalls,
      maxTokensPerTask: stored.maxTokensPerTask,
      parentId: stored.parentId,
      reason: stored.reason,
      note: stored.note,
      createdAt: stored.createdAt,
      runs: stored.runs + 1,
      executions: stored.executions + tasks.length,
      passes: stored.passes + passes,
      tokensTotal: stored.tokensTotal + tokens,
      lastPassRate: rate,
    );
    archive.updateMetrics(stored.id, updated: updated);
    emitEvent?.call('agent_search.program_evaluated', {
      'id': updated.id,
      'pass_rate': rate,
      'runs': updated.runs,
      'mean_tokens': updated.meanTokens,
    });
    return updated;
  }

  /// Strategi mutasi deterministik — diputar bergilir per generasi agar
  /// eksplorasi merata tanpa LLM.
  static const List<String> mutationStrategies = [
    'narrow_tools',
    'raise_iterations',
    'lower_tokens',
    'prompt_guard',
    'widen_tools',
  ];

  /// Usulkan varian dari [parent]: [count] strategi berikutnya dalam rotasi
  /// (jendela bergeser [count] per generasi — semua strategi tersentuh).
  /// Strategi yang tidak relevan (mis. narrow saat toolFilter 1 tool)
  /// dilewati dan digantikan strategi berikutnya.
  List<AgentProgram> mutate(AgentProgram parent, {int count = 2}) {
    final out = <AgentProgram>[];
    for (var i = 0;
        i < mutationStrategies.length && out.length < count;
        i++) {
      final strategy =
          mutationStrategies[(_round * count + i) % mutationStrategies.length];
      final variant = _applyStrategy(parent, strategy);
      if (variant != null) out.add(variant);
    }
    return out;
  }

  AgentProgram? _applyStrategy(AgentProgram parent, String strategy) {
    switch (strategy) {
      case 'narrow_tools':
        final sorted = [...parent.toolFilter]..sort();
        if (sorted.length < 2) return null;
        final narrowed = sorted.sublist(0, sorted.length - 1);
        return _child(parent, 'narrow_tools',
            toolFilter: narrowed);
      case 'widen_tools':
        final extra = allTools.where((t) => !parent.toolFilter.contains(t));
        if (extra.isEmpty) return null;
        final widened = [...parent.toolFilter, extra.first];
        return _child(parent, 'widen_tools', toolFilter: widened);
      case 'raise_iterations':
        if (parent.maxIterations >= 16) return null;
        return _child(parent, 'raise_iterations',
            maxIterations: parent.maxIterations + 2);
      case 'lower_tokens':
        if (parent.maxTokensPerTask <= 4000) return null;
        return _child(parent, 'lower_tokens',
            maxTokensPerTask: (parent.maxTokensPerTask * 3 / 4).floor());
      case 'prompt_guard':
        if (parent.systemPrompt.contains('Jawab hanya sesuai bukti tool')) {
          return null;
        }
        return _child(
          parent,
          'prompt_guard',
          systemPrompt:
              '${parent.systemPrompt}\nJawab hanya sesuai bukti tool; '
              'jika tidak yakin, katakan tidak tahu.',
        );
      default:
        return null;
    }
  }

  /// Kumpulan tool yang diketahui mutator untuk strategi widen (opsional).
  List<String> allTools = const [];

  AgentProgram _child(
    AgentProgram parent,
    String strategy, {
    List<String>? toolFilter,
    int? maxIterations,
    int? maxTokensPerTask,
    String? systemPrompt,
  }) {
    return AgentProgram(
      id: '',
      name: '${parent.name}+$strategy',
      systemPrompt: systemPrompt ?? parent.systemPrompt,
      toolFilter: toolFilter ?? parent.toolFilter,
      maxIterations: maxIterations ?? parent.maxIterations,
      maxToolCalls: parent.maxToolCalls,
      maxTokensPerTask: maxTokensPerTask ?? parent.maxTokensPerTask,
      parentId: parent.id,
      reason: 'mutated',
      note: strategy,
      createdAt: DateTime.now().toUtc(),
    );
  }

  /// Satu generasi: pastikan baseline ter-seed (dievaluasi sekali di
  /// generasi pertama agar ada bukti pembanding), pilih induk (juara arsip
  /// dengan bukti, fallback baseline), mutasi, evaluasi semua varian.
  /// Return varian yang dievaluasi (urutan deterministik).
  Future<List<AgentProgram>> runGeneration({int variants = 2}) async {
    var base = seed();
    if (base.runs == 0 && tasks.isNotEmpty) {
      final evaluatedBase = await evaluate(base);
      if (evaluatedBase != null) base = evaluatedBase;
    }
    final parent = champion(minSamples: 1) ?? base;
    final children = mutate(parent, count: variants);
    final evaluated = <AgentProgram>[];
    for (final child in children) {
      final stored = archive.record(child);
      final updated = await evaluate(stored);
      if (updated != null) evaluated.add(updated);
    }
    _round++;
    emitEvent?.call('agent_search.generation', {
      'round': _round,
      'parent': parent.id,
      'variants': [for (final e in evaluated) e.id],
    });
    return evaluated;
  }

  /// Juara arsip: program dengan bukti (runs >= minSamples) yang
  /// meanPassRate-nya mengungguli baseline + minImprovement; tie-break
  /// token rata-rata lebih rendah. Null bila tidak ada bukti (fail-closed).
  AgentProgram? champion({int? minSamples, double? minImprovement}) {
    archive.load();
    final base = archive.get('p1');
    if (base == null || base.runs == 0) return null;
    final minS = minSamples ?? this.minSamples;
    final minI = minImprovement ?? this.minImprovement;
    AgentProgram? best;
    for (final p in archive.programs) {
      if (p.id == base.id) continue;
      if (p.runs < minS) continue;
      if (p.meanPassRate <= base.meanPassRate + minI) continue;
      if (best == null ||
          p.meanPassRate > best.meanPassRate ||
          (p.meanPassRate == best.meanPassRate &&
              p.meanTokens < best.meanTokens)) {
        best = p;
      }
    }
    return best;
  }

  /// Ringkasan untuk laporan/eval gate.
  Map<String, dynamic> report() {
    archive.load();
    final champ = champion();
    return {
      'total_programs': archive.programs.length,
      'baseline': archive.get('p1')?.toJson(),
      'champion': champ?.toJson(),
      'round': _round,
    };
  }
}
