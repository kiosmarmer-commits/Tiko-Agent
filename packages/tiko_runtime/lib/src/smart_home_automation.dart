import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_scheduler/agent_scheduler.dart' show CronExpression;
import 'package:uuid/uuid.dart';

import 'event_bus.dart';

/// Callback eksekusi aksi automasi. Host menyediakannya agar messaging dan AI
/// tetap menggunakan adapter production yang sama dengan surface lainnya.
typedef SmartHomeAutomationAction =
    Future<void> Function(
      SmartHomeAutomationRule rule,
      Map<String, dynamic> event,
    );

/// Pengirim pesan host; idempotency key berasal dari rule + event/run.
typedef SmartHomeMessageSender =
    Future<void> Function(
      String channel,
      String sessionKey,
      String text,
      String idempotencyKey,
    );

/// Satu aturan automasi smart-home yang tersimpan durabel.
class SmartHomeAutomationRule {
  const SmartHomeAutomationRule({
    required this.id,
    required this.name,
    required this.trigger,
    required this.action,
    this.enabled = true,
    this.provider = '',
    this.deviceId = '',
    this.condition = const {},
    this.config = const {},
    this.cron,
    this.timezone = 'UTC',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String trigger;
  final String action;
  final bool enabled;
  final String provider;
  final String deviceId;
  final Map<String, Object?> condition;
  final Map<String, Object?> config;
  final String? cron;
  final String timezone;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory SmartHomeAutomationRule.fromJson(Map<String, dynamic> json) {
    final enabled = json['enabled'];
    if (enabled != null && enabled is! bool) {
      throw const FormatException('enabled must be a boolean');
    }
    return SmartHomeAutomationRule(
      id: _string(json['id']),
      name: _string(json['name']),
      trigger: _string(json['trigger'], fallback: 'device_changed'),
      action: _string(json['action']),
      enabled: enabled as bool? ?? true,
      provider: _string(json['provider']),
      deviceId: _string(json['device_id']),
      condition: _map(json['condition']),
      config: _map(json['config']),
      cron: json['cron'] == null ? null : _string(json['cron']),
      timezone: _string(json['timezone'], fallback: 'UTC'),
      createdAt: _date(json['created_at']),
      updatedAt: _date(json['updated_at']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'trigger': trigger,
    'action': action,
    'enabled': enabled,
    'provider': provider,
    'device_id': deviceId,
    'condition': condition,
    'config': config,
    'cron': cron,
    'timezone': timezone,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  /// Menolak schema ambigu sebelum rule dapat disimpan atau dijalankan.
  void validate() {
    if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,127}$').hasMatch(id)) {
      throw const FormatException('invalid automation id');
    }
    if (name.trim().isEmpty || name.length > 128) {
      throw const FormatException('name must contain 1..128 characters');
    }
    if (trigger != 'device_changed' && trigger != 'schedule') {
      throw const FormatException('invalid automation trigger');
    }
    if (action != 'notify' && action != 'ai' && action != 'device_command') {
      throw const FormatException('invalid automation action');
    }
    if (provider.isEmpty != deviceId.isEmpty) {
      throw const FormatException(
        'provider and device_id must be set together',
      );
    }
    for (final value in [provider, deviceId]) {
      if (value.length > 256 || RegExp(r'[\x00-\x1f]').hasMatch(value)) {
        throw const FormatException('invalid provider or device_id');
      }
    }
    if (trigger == 'device_changed' && (provider.isEmpty || deviceId.isEmpty)) {
      throw const FormatException(
        'device_changed requires provider and device_id',
      );
    }
    if (trigger == 'device_changed' && (cron?.isNotEmpty ?? false)) {
      throw const FormatException('device_changed rule cannot use cron');
    }
    if (trigger == 'schedule') {
      if (cron == null || cron!.trim().isEmpty) {
        throw const FormatException('schedule rule requires cron');
      }
      if (action == 'device_command' &&
          (provider.isEmpty || deviceId.isEmpty)) {
        throw const FormatException(
          'device command requires provider and device_id',
        );
      }
      if (condition.isNotEmpty) {
        throw const FormatException(
          'schedule rule cannot use device condition',
        );
      }
      CronExpression.parse(
        cron!,
      ).nextAfter(DateTime.now().toUtc(), timezone: timezone);
    }
    if (condition.keys.any((key) => key != 'field' && key != 'equals')) {
      throw const FormatException('unknown condition key');
    }
    final field = condition['field'];
    if (field != null && (field is! String || field.trim().isEmpty)) {
      throw const FormatException('condition.field must be a non-empty string');
    }
    if (condition.containsKey('equals') && field == null) {
      throw const FormatException('condition.equals requires condition.field');
    }
    _validateConfig();
  }

  void _validateConfig() {
    final allowed = switch (action) {
      'notify' => {'channel', 'session_key', 'message'},
      'ai' => {'channel', 'session_key', 'prompt'},
      'device_command' => {'command'},
      _ => throw const FormatException('invalid automation action'),
    };
    if (config.keys.any((key) => !allowed.contains(key))) {
      throw FormatException('unknown config key for $action');
    }
    void text(String key, {required int max, bool required = true}) {
      final value = config[key];
      if (value == null) {
        if (required) throw FormatException('$action requires $key');
        return;
      }
      if (value is! String) throw FormatException('invalid $key');
      if (value.trim().isEmpty) {
        if (required) throw FormatException('invalid $key');
        return;
      }
      if (value.length > max) throw FormatException('invalid $key');
    }

    switch (action) {
      case 'notify':
        text('channel', max: 64);
        text('session_key', max: 256, required: false);
        text('message', max: 4000);
        break;
      case 'ai':
        text('prompt', max: 10000);
        text('channel', max: 64, required: false);
        text('session_key', max: 256, required: false);
        break;
      case 'device_command':
        final command = config['command'];
        if (command is! Map || command.isEmpty) {
          throw const FormatException('device_command requires command object');
        }
        if (jsonEncode(command).length > 65536) {
          throw const FormatException('device command exceeds 64 KiB');
        }
        break;
    }
    if (action == 'ai' && (config['prompt'] as String).trim().startsWith('/')) {
      throw const FormatException('AI prompt cannot be an internal command');
    }
    if (jsonEncode(config).length > 65536) {
      throw const FormatException('automation config exceeds 64 KiB');
    }
  }
}

String _string(Object? value, {String? fallback}) {
  if (value == null) return fallback ?? '';
  if (value is! String) throw const FormatException('expected string');
  return value;
}

Map<String, Object?> _map(Object? value) {
  if (value == null) return const {};
  if (value is! Map) throw const FormatException('expected object');
  return {for (final entry in value.entries) '${entry.key}': entry.value};
}

DateTime _date(Object? value) {
  if (value == null) return DateTime.now().toUtc();
  final parsed = DateTime.tryParse('$value');
  if (parsed == null) throw const FormatException('invalid timestamp');
  return parsed.toUtc();
}

/// Penyimpanan JSON atomik untuk rule automasi.
class SmartHomeAutomationStore {
  SmartHomeAutomationStore({this.persistPath});

  final String? persistPath;
  final _rules = <String, SmartHomeAutomationRule>{};
  final _uuid = const Uuid();
  var _loaded = false;
  Future<void> _saveTail = Future<void>.value();
  String? loadError;

  List<SmartHomeAutomationRule> get all =>
      [..._rules.values]..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  SmartHomeAutomationRule? get(String id) => _rules[id];

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final path = persistPath;
    if (path == null) return;
    final file = File(path);
    if (!await file.exists()) return;
    try {
      if (await file.length() > 4 * 1024 * 1024) {
        throw const FormatException('automation file exceeds 4 MiB');
      }
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List || decoded.length > 1000) {
        throw const FormatException('automation root must be a bounded list');
      }
      final loaded = <String, SmartHomeAutomationRule>{};
      final rejected = <String>[];
      for (var index = 0; index < decoded.length; index++) {
        try {
          final raw = decoded[index];
          if (raw is! Map) throw const FormatException('rule must be object');
          final rule = SmartHomeAutomationRule.fromJson(
            Map<String, dynamic>.from(raw),
          );
          rule.validate();
          if (loaded.containsKey(rule.id)) {
            throw FormatException('duplicate rule id: ${rule.id}');
          }
          loaded[rule.id] = rule;
        } catch (error) {
          rejected.add('entry[$index]: $error');
        }
      }
      _rules
        ..clear()
        ..addAll(loaded);
      loadError = rejected.isEmpty ? null : rejected.join(' | ');
    } catch (error) {
      loadError = '$error';
    }
  }

  Future<void> save() {
    final operation = _saveTail.catchError((_) {}).then((_) async {
      if (loadError != null) {
        throw StateError('automation store contains invalid entries');
      }
      final path = persistPath;
      if (path == null) return;
      final file = File(path);
      await file.parent.create(recursive: true);
      final temp = File('${file.path}.${_uuid.v4()}.tmp');
      final body = const JsonEncoder.withIndent(
        '  ',
      ).convert([for (final rule in all) rule.toJson()]);
      await temp.writeAsString(body, flush: true);
      try {
        await temp.rename(path);
      } on FileSystemException {
        // best-effort — fallback untuk filesystem yang tidak mengganti target.
        if (await file.exists()) await file.delete();
        await temp.rename(path);
      }
    });
    _saveTail = operation;
    return operation;
  }

  Future<void> add(SmartHomeAutomationRule rule) async {
    rule.validate();
    if (_rules.containsKey(rule.id)) {
      throw StateError('duplicate automation id: ${rule.id}');
    }
    _rules[rule.id] = rule;
    try {
      await save();
    } catch (_) {
      _rules.remove(rule.id);
      rethrow;
    }
  }

  Future<void> replace(SmartHomeAutomationRule rule) async {
    rule.validate();
    final previous = _rules[rule.id];
    if (previous == null) throw StateError('unknown automation id: ${rule.id}');
    _rules[rule.id] = rule;
    try {
      await save();
    } catch (_) {
      _rules[rule.id] = previous;
      rethrow;
    }
  }

  Future<bool> remove(String id) async {
    final previous = _rules.remove(id);
    if (previous == null) return false;
    try {
      await save();
      return true;
    } catch (_) {
      _rules[id] = previous;
      rethrow;
    }
  }
}

/// Engine event-driven dan cron untuk rule smart-home.
class SmartHomeAutomationEngine {
  SmartHomeAutomationEngine({
    required this.events,
    required this.store,
    required this.onAction,
    this.tickInterval = const Duration(seconds: 20),
    DateTime Function()? clock,
  }) : _clock = clock ?? (() => DateTime.now().toUtc());

  final EventBus events;
  final SmartHomeAutomationStore store;
  final SmartHomeAutomationAction onAction;
  final Duration tickInterval;
  final DateTime Function() _clock;

  final _nextRuns = <String, DateTime>{};
  final _lastSignature = <String, String>{};
  final _lastSignatureAt = <String, DateTime>{};
  final _active = <String, bool>{};
  final _runs = <Map<String, dynamic>>[];
  StreamSubscription<TikoEvent>? _subscription;
  Timer? _timer;
  var _started = false;
  var _sequence = 0;

  List<SmartHomeAutomationRule> get rules => store.all;

  List<Map<String, dynamic>> get runs => List.unmodifiable(_runs);

  Future<void> start() async {
    if (_started) return;
    await store.load();
    _started = true;
    _subscription = events.stream.listen(_onEvent);
    _resetSchedules();
    if (store.loadError != null) {
      events.emit('smart_home.automation.load_error', {
        'error': 'invalid_rules',
      });
    }
    _timer = Timer.periodic(tickInterval, (_) => unawaited(tick()));
  }

  List<Map<String, dynamic>> snapshot() => [
    for (final rule in store.all)
      {
        ...rule.toJson(),
        if (rule.trigger == 'schedule')
          'next_run': _nextRuns[rule.id]?.toIso8601String(),
      },
  ];

  Future<Map<String, dynamic>> add(Map<String, dynamic> body) async {
    final now = _clock();
    final rule = SmartHomeAutomationRule.fromJson({
      ...body,
      'id': body['id']?.toString() ?? const Uuid().v4(),
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    });
    await store.add(rule);
    _resetSchedules();
    events.emit('smart_home.automation.created', {'rule_id': rule.id});
    return rule.toJson();
  }

  Future<Map<String, dynamic>?> update(
    String id,
    Map<String, dynamic> body,
  ) async {
    final current = store.get(id);
    if (current == null) return null;
    final now = _clock();
    final rule = SmartHomeAutomationRule.fromJson({
      ...current.toJson(),
      ...body,
      'id': id,
      'created_at': current.createdAt.toIso8601String(),
      'updated_at': now.toIso8601String(),
    });
    await store.replace(rule);
    _resetSchedules();
    events.emit('smart_home.automation.updated', {'rule_id': id});
    return rule.toJson();
  }

  Future<bool> remove(String id) async {
    final removed = await store.remove(id);
    if (removed) {
      _nextRuns.remove(id);
      events.emit('smart_home.automation.deleted', {'rule_id': id});
    }
    return removed;
  }

  /// Menjalankan satu rule secara manual melalui API/GUI.
  Future<bool> run(String id) async {
    final rule = store.get(id);
    if (rule == null) return false;
    final event = {
      'event_id': 'manual_${_sequence++}',
      'manual': true,
      'provider': rule.provider,
      'device_id': rule.deviceId,
      'state': <String, Object?>{},
    };
    await _executeRule(rule, event, background: false);
    return true;
  }

  /// Evaluasi cron secara eksplisit; juga dipakai timer dan test deterministik.
  Future<void> tick() async {
    final now = _clock();
    for (final rule in store.all) {
      if (!rule.enabled || rule.trigger != 'schedule') continue;
      final next = _nextRuns[rule.id];
      if (next == null) {
        _nextRuns[rule.id] = _nextAfter(rule, now);
        continue;
      }
      if (next.isAfter(now)) continue;
      try {
        _nextRuns[rule.id] = _nextAfter(rule, now);
      } catch (_) {
        // best-effort — schedule error diobservasi tanpa crash timer.
        events.emit('smart_home.automation.schedule_error', {
          'rule_id': rule.id,
        });
        continue;
      }
      await _executeRule(rule, {
        'event_id': 'schedule_${rule.id}_${next.toIso8601String()}',
        'scheduled': true,
        'scheduled_for': next.toIso8601String(),
        'provider': rule.provider,
        'device_id': rule.deviceId,
        'state': <String, Object?>{},
      }, background: true);
    }
  }

  void _onEvent(TikoEvent event) {
    if (event.type != 'smart_home.device_changed') return;
    for (final rule in store.all) {
      if (!rule.enabled || rule.trigger != 'device_changed') continue;
      if (!_matches(rule, event.data)) continue;
      _schedule(rule, event.data);
    }
  }

  bool _matches(SmartHomeAutomationRule rule, Map<String, dynamic> event) {
    if (rule.provider.isNotEmpty && rule.provider != event['provider']) {
      return false;
    }
    if (rule.deviceId.isNotEmpty && rule.deviceId != event['device_id']) {
      return false;
    }
    final field = rule.condition['field'];
    if (field == null) return true;
    final state = event['state'];
    if (state is! Map || !state.containsKey(field)) return false;
    if (rule.condition.containsKey('equals')) {
      return _canonical(state[field]) == _canonical(rule.condition['equals']);
    }
    return true;
  }

  void _schedule(SmartHomeAutomationRule rule, Map<String, dynamic> event) {
    if (_active[rule.id] == true) return;
    final now = _clock();
    final signature = _canonical({
      'state': event['state'],
      'online': event['online'],
    });
    final previousAt = _lastSignatureAt[rule.id];
    if (_lastSignature[rule.id] == signature &&
        previousAt != null &&
        now.difference(previousAt) < const Duration(seconds: 2)) {
      return;
    }
    _lastSignature[rule.id] = signature;
    _lastSignatureAt[rule.id] = now;
    unawaited(_executeRule(rule, event, background: true));
  }

  Future<void> _executeRule(
    SmartHomeAutomationRule rule,
    Map<String, dynamic> event, {
    required bool background,
  }) async {
    if (_active[rule.id] == true) {
      if (background) return;
      throw StateError('automation rule is already running: ${rule.id}');
    }
    _active[rule.id] = true;
    final runId = 'sar_${_clock().microsecondsSinceEpoch}_${_sequence++}';
    final actionEvent = {...event, 'automation_run_id': runId};
    _recordRun(rule, runId, event, 'started');
    events.emit('smart_home.automation.started', {
      'run_id': runId,
      'rule_id': rule.id,
      'action': rule.action,
      'event_id': event['event_id'],
    });
    try {
      await onAction(rule, actionEvent);
      _recordRun(rule, runId, event, 'completed');
      events.emit('smart_home.automation.completed', {
        'run_id': runId,
        'rule_id': rule.id,
        'action': rule.action,
      });
    } catch (_) {
      _recordRun(rule, runId, event, 'failed');
      events.emit('smart_home.automation.failed', {
        'run_id': runId,
        'rule_id': rule.id,
        'action': rule.action,
      });
      if (!background) rethrow;
    } finally {
      _active[rule.id] = false;
    }
  }

  void _recordRun(
    SmartHomeAutomationRule rule,
    String runId,
    Map<String, dynamic> event,
    String status,
  ) {
    _runs.insert(0, {
      'run_id': runId,
      'rule_id': rule.id,
      'rule_name': rule.name,
      'action': rule.action,
      'status': status,
      'event_id': event['event_id'],
      'at': _clock().toIso8601String(),
    });
    while (_runs.length > 100) {
      _runs.removeLast();
    }
  }

  void _resetSchedules() {
    _nextRuns.clear();
    final now = _clock();
    for (final rule in store.all) {
      if (!rule.enabled || rule.trigger != 'schedule') continue;
      try {
        _nextRuns[rule.id] = _nextAfter(rule, now);
      } catch (_) {
        // best-effort — rule tetap terlihat tetapi tidak dijadwalkan.
        events.emit('smart_home.automation.schedule_error', {
          'rule_id': rule.id,
        });
      }
    }
  }

  DateTime _nextAfter(SmartHomeAutomationRule rule, DateTime now) =>
      CronExpression.parse(rule.cron!).nextAfter(now, timezone: rule.timezone);

  String _canonical(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((key) => '$key').toList()..sort();
      return '{${keys.map((key) => '${jsonEncode(key)}:${_canonical(value[key])}').join(',')}}';
    }
    if (value is List) return '[${value.map(_canonical).join(',')}]';
    return jsonEncode(value);
  }

  Future<void> close() async {
    _started = false;
    await _subscription?.cancel();
    _subscription = null;
    _timer?.cancel();
    _timer = null;
  }
}

/// Render placeholder aman untuk pesan notifikasi.
String renderSmartHomeAutomationTemplate(
  String template,
  SmartHomeAutomationRule rule,
  Map<String, dynamic> event,
) {
  final state = event['state'];
  final stateValue = state is Map
      ? state['state']?.toString() ?? jsonEncode(state)
      : '';
  final values = <String, String>{
    'rule_name': rule.name,
    'provider': '${event['provider'] ?? rule.provider}',
    'device_id': '${event['device_id'] ?? rule.deviceId}',
    'online': '${event['online']}',
    'state': stateValue,
    'event': jsonEncode(event),
  };
  var result = template;
  for (final entry in values.entries) {
    result = result.replaceAll('{{${entry.key}}}', entry.value);
  }
  return result;
}
