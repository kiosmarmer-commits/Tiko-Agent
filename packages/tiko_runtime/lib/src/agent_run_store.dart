import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:uuid/uuid.dart';

class AgentRunStore {
  AgentRunStore({
    required this.persistPath,
    this.maxRuns = 200,
    this.maxTracesPerRun = 100,
    this.maxGuardrails = 500,
    this.maxEvaluations = 100,
  }) : assert(maxRuns > 0),
       assert(maxTracesPerRun > 0),
       assert(maxGuardrails > 0),
       assert(maxEvaluations > 0);

  final String persistPath;
  final int maxRuns;
  final int maxTracesPerRun;
  final int maxGuardrails;
  final int maxEvaluations;

  final _runs = <String, Map<String, dynamic>>{};
  final _guardrails = <Map<String, dynamic>>[];
  final _evaluations = <Map<String, dynamic>>[];
  final _uuid = const Uuid();
  var _loaded = false;
  var _saveTail = Future<void>.value();
  String? loadError;
  String? persistenceError;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final file = File(persistPath);
    if (!await file.exists()) return;
    try {
      if (await file.length() > 4 * 1024 * 1024) {
        throw const FormatException('agent run store exceeds 4 MiB');
      }
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) {
        throw const FormatException('agent run store root must be an object');
      }
      final runs = decoded['runs'];
      if (runs is! List || runs.length > maxRuns) {
        throw const FormatException('invalid runs collection');
      }
      final loadedRuns = <String, Map<String, dynamic>>{};
      for (final raw in runs) {
        if (raw is! Map) continue;
        final run = Map<String, dynamic>.from(raw);
        final id = run['id']?.toString() ?? '';
        if (id.isEmpty || loadedRuns.containsKey(id)) continue;
        loadedRuns[id] = run;
      }
      _runs
        ..clear()
        ..addAll(loadedRuns);
      final guardrails = decoded['guardrails'];
      if (guardrails is List) {
        _guardrails
          ..clear()
          ..addAll([
            for (final item in guardrails.take(maxGuardrails))
              if (item is Map) Map<String, dynamic>.from(item),
          ]);
      }
      final evaluations = decoded['evaluations'];
      if (evaluations is List) {
        _evaluations
          ..clear()
          ..addAll([
            for (final item in evaluations.take(maxEvaluations))
              if (item is Map) Map<String, dynamic>.from(item),
          ]);
      }
    } catch (error) {
      loadError = '$error';
      persistenceError = loadError;
    }
  }

  List<Map<String, dynamic>> all() {
    final runs = _runs.values.map(_copy).toList()
      ..sort((a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
    return runs;
  }

  Map<String, dynamic>? get(String id) {
    final run = _runs[id];
    return run == null ? null : _copy(run);
  }

  Future<Map<String, dynamic>> create({
    String? id,
    required String sessionId,
    required String channel,
    required String input,
    String userKey = 'local',
    String kind = 'chat',
    String? replayOf,
    Map<String, dynamic>? checkpoint,
  }) async {
    _ensureLoadable();
    final runId =
        id ??
        'ar_${DateTime.now().microsecondsSinceEpoch}_${_uuid.v4().substring(0, 8)}';
    if (_runs.containsKey(runId)) {
      throw StateError('duplicate agent run id: $runId');
    }
    final now = DateTime.now().toUtc().toIso8601String();
    final run = <String, dynamic>{
      'id': runId,
      'session_id': sessionId,
      'channel': channel,
      'user_key': userKey,
      'input': _text(input, 4000),
      'kind': kind,
      'status': 'running',
      'created_at': now,
      'updated_at': now,
      'answer': '',
      'error': null,
      'tokens_used': 0,
      'tool_calls': 0,
      'next_step': 0,
      'steps': <Map<String, dynamic>>[],
      'traces': <Map<String, dynamic>>[],
      'guardrails': <Map<String, dynamic>>[],
      'checkpoint': checkpoint == null ? null : _copy(checkpoint),
      if (replayOf != null) 'replay_of': replayOf,
    };
    _runs[runId] = run;
    _trimRuns();
    try {
      await _save();
    } catch (_) {
      _runs.remove(runId);
      rethrow;
    }
    return _copy(run);
  }

  Future<void> update(String id, Map<String, dynamic> patch) async {
    _ensureLoadable();
    final run = _runs[id];
    if (run == null) throw StateError('agent run not found: $id');
    run.addAll(patch);
    run['updated_at'] = DateTime.now().toUtc().toIso8601String();
    await _save();
  }

  Future<void> setCheckpoint(String id, Map<String, dynamic> checkpoint) =>
      update(id, {'checkpoint': _copy(checkpoint)});

  Future<void> addTrace(String id, Map<String, dynamic> trace) async {
    _ensureLoadable();
    final run = _runs[id];
    if (run == null) return;
    final traces = run['traces'];
    if (traces is! List) return;
    traces.add(_copy(trace));
    while (traces.length > maxTracesPerRun) {
      traces.removeAt(0);
    }
    run['tool_calls'] = traces.length;
    run['updated_at'] = DateTime.now().toUtc().toIso8601String();
    await _save();
  }

  Future<void> addGuardrail(
    String? runId,
    Map<String, dynamic> decision,
  ) async {
    _ensureLoadable();
    final entry = _copy(decision);
    entry['at'] ??= DateTime.now().toUtc().toIso8601String();
    if (runId != null) entry['run_id'] = runId;
    _guardrails.insert(0, entry);
    while (_guardrails.length > maxGuardrails) {
      _guardrails.removeLast();
    }
    final run = runId == null ? null : _runs[runId];
    if (run != null) {
      final guardrails = run['guardrails'];
      if (guardrails is List) {
        guardrails.insert(0, _copy(entry));
        while (guardrails.length > 100) {
          guardrails.removeLast();
        }
      }
    }
    await _save();
  }

  Future<void> addEvaluation(String suite, Map<String, dynamic> report) async {
    _ensureLoadable();
    final entry = _copy(report);
    entry['suite'] = suite;
    entry['at'] ??= DateTime.now().toUtc().toIso8601String();
    _evaluations.insert(0, entry);
    while (_evaluations.length > maxEvaluations) {
      _evaluations.removeLast();
    }
    await _save();
  }

  Future<void> finish(
    String id, {
    required bool success,
    required int tokensUsed,
    required int toolCalls,
    String? answer,
  }) => update(id, {
    'status': success ? 'completed' : 'failed',
    'success': success,
    'tokens_used': tokensUsed,
    'tool_calls': toolCalls,
    if (answer != null) 'answer': _text(answer, 4000),
    'ended_at': DateTime.now().toUtc().toIso8601String(),
  });

  Future<void> fail(String id, {required String error}) => update(id, {
    'status': 'failed',
    'success': false,
    'error': _text(error, 1000),
    'ended_at': DateTime.now().toUtc().toIso8601String(),
  });

  Future<void> markResumed(String id) => update(id, {
    'status': 'running',
    'resumed_at': DateTime.now().toUtc().toIso8601String(),
    'ended_at': null,
    'error': null,
  });

  Map<String, dynamic> snapshot({int limit = 50}) {
    final runs = all();
    final cap = limit.clamp(1, 200);
    return {
      'runs': runs.take(cap).toList(),
      'active': runs
          .where((run) => run['status'] == 'running')
          .take(cap)
          .toList(),
      'recent': runs
          .where((run) => run['status'] != 'running')
          .take(cap)
          .toList(),
      'guardrails': _guardrails.take(cap).map(_copy).toList(),
      'evaluations': _evaluations.take(cap).map(_copy).toList(),
      'truncated': runs.length >= maxRuns,
      if (loadError != null) 'load_error': loadError,
      if (persistenceError != null) 'persistence_error': persistenceError,
    };
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    'runs': all(),
    'guardrails': _guardrails.map(_copy).toList(),
    'evaluations': _evaluations.map(_copy).toList(),
  };

  void _ensureLoadable() {
    final error = loadError;
    if (error != null) {
      throw StateError('agent run store tidak dapat digunakan: $error');
    }
  }

  Future<void> _save() {
    final operation = _saveTail.catchError((_) {}).then((_) async {
      _ensureLoadable();
      try {
        final file = File(persistPath);
        await file.parent.create(recursive: true);
        final temp = File('${file.path}.${_uuid.v4()}.tmp');
        final body = const JsonEncoder.withIndent('  ').convert(toJson());
        await temp.writeAsString(body, flush: true);
        try {
          await temp.rename(file.path);
        } on FileSystemException {
          if (await file.exists()) await file.delete();
          await temp.rename(file.path);
        }
        persistenceError = null;
      } catch (error) {
        persistenceError = '$error';
        rethrow;
      }
    });
    _saveTail = operation;
    return operation;
  }

  void _trimRuns() {
    while (_runs.length > maxRuns) {
      _runs.remove(_runs.keys.first);
    }
  }

  static String _text(String value, int max) =>
      value.length <= max ? value : '${value.substring(0, max)}…';

  static Map<String, dynamic> _copy(Map<String, dynamic> value) =>
      jsonDecode(jsonEncode(value)) as Map<String, dynamic>;
}
