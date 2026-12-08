import 'dart:async';
import 'dart:convert';

import 'package:agent_core/agent_core.dart';

import 'subagent.dart';

/// Dynamic workflow (paritas Claude Code; docs/26 §P6): tool `workflow_run`
/// menjalankan DAG langkah yang didefinisikan agent — tiap langkah dieksekusi
/// subagent terisolasi, langkah bebas-dependensi berjalan paralel per level
/// topologis, dan opsional `cross_check` menambah subagent verifikator per
/// langkah agar temuan di-cross-check sebelum dikembalikan.
///
/// Kontrak:
/// - DAG divalidasi ketat: nama unik, dependensi eksis, tanpa siklus
///   (deteksi Kahn), maks [maxSteps] langkah — fail-closed sebelum eksekusi.
/// - Eksekusi per level topologis via [Future.wait]; kegagalan satu langkah
///   tidak menggagalkan level, tapi langkah turunannya dilewati (skipped).
/// - Budget per langkah memakai [SubagentBudget]; depth subagent workflow
///   dihitung dari kedalaman sesi pemanggil (tidak melebihi maxDepth).
class WorkflowRunTool implements Tool {
  WorkflowRunTool({
    required this.runner,
    this.maxSteps = 8,
    this.maxDepth = 2,
  });

  final SubagentRunner runner;
  final int maxSteps;
  final int maxDepth;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'workflow_run',
        description:
            'Jalankan workflow DAG: daftar langkah (maks 8) yang tiap '
            'langkah dieksekusi subagent terisolasi; langkah bebas-'
            'dependensi berjalan paralel. Argumen: steps [{name, prompt, '
            'depends_on}], cross_check (opsional, default false) untuk '
            'menambah verifikator per langkah.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'steps': {
              'type': 'array',
              'maxItems': 8,
              'items': {
                'type': 'object',
                'properties': {
                  'name': {'type': 'string'},
                  'prompt': {'type': 'string'},
                  'depends_on': {
                    'type': 'array',
                    'items': {'type': 'string'},
                  },
                },
                'required': ['name', 'prompt'],
              },
            },
            'cross_check': {'type': 'boolean'},
          },
          'required': ['steps'],
        },
        risk: 'medium',
        timeoutSec: 600,
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final rawSteps = args['steps'] as List? ?? const [];
    final crossCheck = args['cross_check'] == true;
    final (steps, parseError) = _parseSteps(rawSteps);
    if (parseError != null) {
      return ToolResult(callId: '', content: parseError, isError: true);
    }
    final orderError = _validateDag(steps!);
    if (orderError != null) {
      return ToolResult(callId: '', content: orderError, isError: true);
    }
    if (SpawnSubagentTool.depthOf(ctx.session) >= maxDepth) {
      return ToolResult(
        callId: '',
        content: 'Batas kedalaman subagent ($maxDepth) tercapai',
        isError: true,
      );
    }

    final results = <String, Map<String, dynamic>>{};
    final parentDepth = SpawnSubagentTool.depthOf(ctx.session);
    for (final level in _topologicalLevels(steps)) {
      final futures = <Future<void>>[];
      for (final step in level) {
        final deps = step.dependsOn;
        final failedDep = deps.any((d) => results[d]?['status'] != 'ok');
        if (failedDep) {
          results[step.name] = {
            'status': 'skipped',
            'reason': 'dependensi gagal: '
                '${deps.where((d) => results[d]?['status'] != 'ok').join(', ')}',
          };
          continue;
        }
        futures.add(() async {
          final context = [
            for (final d in deps)
              'Hasil langkah "$d": ${_clipJson(results[d]?['output'])}',
          ].join('\n\n');
          try {
            final res = await runner(
              goal: step.prompt,
              context: context,
              parent: ctx.session,
              depth: parentDepth + 1,
              budget: const SubagentBudget(
                maxTokens: 4000,
                maxTimeSeconds: 180,
                maxToolCalls: 10,
              ),
              allowedTools: const {},
            );
            results[step.name] = {
              'status': res.success ? 'ok' : 'failed',
              'output': _clip(res.output),
              if (!res.success) 'error': res.error,
            };
          } catch (e) {
            results[step.name] = {
              'status': 'failed',
              'error': '$e',
            };
          }
          if (crossCheck && results[step.name]?['status'] == 'ok') {
            try {
              final check = await runner(
                goal: 'Verifikasi klaim berikut secara kritis dan laporkan '
                    'bingkai kebenarannya.\n\n${step.prompt}\n\n'
                    'Hasil yang diverifikasi: ${_clipJson(results[step.name]?['output'])}',
                context: '',
                parent: ctx.session,
                depth: parentDepth + 1,
                budget: const SubagentBudget(
                  maxTokens: 1500,
                  maxTimeSeconds: 60,
                  maxToolCalls: 3,
                ),
                allowedTools: const {},
              );
              results[step.name]!['cross_check'] = _clip(check.output);
            } catch (e) {
              results[step.name]!['cross_check'] = 'gagal: $e';
            }
          }
        }());
      }
      await Future.wait(futures);
    }
    final okCount = results.values.where((r) => r['status'] == 'ok').length;
    return ToolResult(
      callId: '',
      content: jsonEncode({
        'success': okCount == steps.length,
        'summary': '$okCount/${steps.length} langkah ok',
        'steps': results,
      }),
    );
  }

  String _clip(String s) =>
      s.length > 2000 ? '${s.substring(0, 2000)}…' : s;

  String _clipJson(Object? v) => _clip(v == null ? '' : jsonEncode(v));

  (List<_WorkflowStep>?, String?) _parseSteps(List raw) {
    if (raw.isEmpty) return (null, 'steps wajib minimal 1 langkah');
    if (raw.length > maxSteps) {
      return (null, 'maks $maxSteps langkah workflow (diberikan ${raw.length})');
    }
    final steps = <_WorkflowStep>[];
    for (final item in raw) {
      if (item is! Map) return (null, 'tiap langkah harus objek');
      final map = Map<String, dynamic>.from(item);
      final name = '${map['name'] ?? ''}'.trim();
      final prompt = '${map['prompt'] ?? ''}'.trim();
      if (name.isEmpty || prompt.isEmpty) {
        return (null, 'name dan prompt wajib di tiap langkah');
      }
      steps.add(_WorkflowStep(
        name: name,
        prompt: prompt,
        dependsOn: [
          for (final d in (map['depends_on'] as List? ?? const [])) '$d',
        ],
      ));
    }
    return (steps, null);
  }

  /// Validasi DAG: nama unik + dependensi eksis + tanpa siklus (Kahn).
  String? _validateDag(List<_WorkflowStep> steps) {
    final names = <String>{for (final s in steps) s.name};
    if (names.length != steps.length) {
      return 'nama langkah workflow harus unik';
    }
    for (final s in steps) {
      for (final d in s.dependsOn) {
        if (!names.contains(d)) {
          return 'dependensi tidak dikenal: "$d" pada langkah "${s.name}"';
        }
      }
      if (s.dependsOn.contains(s.name)) {
        return 'langkah "${s.name}" tidak boleh bergantung pada dirinya';
      }
    }
    // Kahn cycle detection.
    final indegree = {
      for (final s in steps) s.name: s.dependsOn.length,
    };
    final dependents = <String, List<String>>{};
    for (final s in steps) {
      for (final d in s.dependsOn) {
        dependents.putIfAbsent(d, () => []).add(s.name);
      }
    }
    var queue = [
      for (final e in indegree.entries) if (e.value == 0) e.key,
    ];
    var visited = 0;
    while (queue.isNotEmpty) {
      final next = <String>[];
      for (final n in queue) {
        visited++;
        for (final dep in dependents[n] ?? const <String>[]) {
          indegree[dep] = indegree[dep]! - 1;
          if (indegree[dep] == 0) next.add(dep);
        }
      }
      queue = next;
    }
    if (visited != steps.length) {
      return 'steps mengandung siklus dependensi';
    }
    return null;
  }

  /// Level topologis: level i berisi langkah yang semua dependensinya ada
  /// di level < i — dijalankan paralel. PENTING: `levelOf` diisi HANYA
  /// setelah satu level lengkap dikumpulkan — kalau diisi di tengah pass,
  /// langkah berikutnya mengira dependensi sesama level sudah selesai
  /// (bug paritas DAG: semua langkah jatuh ke level 0).
  List<List<_WorkflowStep>> _topologicalLevels(List<_WorkflowStep> steps) {
    final byName = {for (final s in steps) s.name: s};
    final levelOf = <String, int>{};
    final levels = <List<_WorkflowStep>>[];
    var remaining = List<_WorkflowStep>.from(steps);
    while (remaining.isNotEmpty) {
      final level = <_WorkflowStep>[];
      for (final s in remaining) {
        final ready =
            s.dependsOn.every((d) => levelOf.containsKey(d));
        if (ready) {
          level.add(s);
        }
      }
      if (level.isEmpty) break; // siklus — sudah divalidasi sebelumnya
      for (final s in level) {
        levelOf[s.name] = levels.length;
      }
      levels.add(level);
      remaining = [
        for (final s in remaining) if (!level.contains(s)) s,
      ];
    }
    return [
      for (final level in levels)
        [
          for (final s in level) byName[s.name]!,
        ],
    ];
  }
}

class _WorkflowStep {
  const _WorkflowStep({
    required this.name,
    required this.prompt,
    required this.dependsOn,
  });

  final String name;
  final String prompt;
  final List<String> dependsOn;
}
