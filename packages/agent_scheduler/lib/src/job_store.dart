import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:uuid/uuid.dart';

import 'cron.dart';
import 'watch_probe.dart';

enum MissedPolicy { skip, runOnce, catchUp }

/// Nilai sah untuk [Job.deliveryState].
const _deliveryStates = <String>{'none', 'pending', 'delivered', 'failed'};

class Job {
  Job({
    required this.id,
    required this.cron,
    required this.prompt,
    required this.channel,
    required this.userKey,
    required this.nextRun,
    this.lastRun,
    this.enabled = true,
    this.missedPolicy = MissedPolicy.runOnce,
    this.timezone = 'UTC',
    this.pendingRunAt,
    this.scheduledAt,
    this.deliveryRunId,
    this.deliveryText,
    this.deliveryAttempts = 0,
    this.deliveryNextAt,
    this.lastDeliveryAt,
    this.deliveryError,
    this.deliveryState = 'none',
    this.deadLetterRunId,
    this.deadLetterText,
    this.deadLetterAt,
    this.deadLetterError,
    this.paused = false,
    this.skill,
    this.bot,
    this.team,
    this.lastStatus,
    this.lastError,
    this.failureStreak = 0,
    this.contextFrom = const [],
    this.watchProbe,
    this.watchState,
    this.watchProbeAt,
  });

  final String id;

  /// Pola id bot yang sah untuk [Job.bot] — sama dengan [BotProfile].
  static final RegExp botIdPattern = RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$');

  /// Pola id team yang sah untuk [Job.team] — sama dengan id team REST.
  static final RegExp teamIdPattern = RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$');

  String cron;
  String prompt;
  String channel;
  String userKey;
  DateTime nextRun;
  DateTime? lastRun;
  bool enabled;
  MissedPolicy missedPolicy;
  String timezone;

  /// Durable at-least-once claim. Cleared only after handler success.
  DateTime? pendingRunAt;

  /// Runtime copy of the scheduled instant that the current claim represents.
  DateTime? scheduledAt;

  /// Durable outbound-delivery tracking. `deliveryRunId != null` marks an
  /// agent output that is queued and waiting for the target gateway to
  /// acknowledge delivery; the scheduled run stays claimed until then.
  String? deliveryRunId;
  String? deliveryText;
  int deliveryAttempts = 0;
  DateTime? deliveryNextAt;
  DateTime? lastDeliveryAt;
  String? deliveryError;
  String deliveryState = 'none'; // none | pending | delivered | failed

  /// docs/128 — dead-letter queue (DLQ) untuk output yang gagal dikirim
  /// permanen (retry habis atau duplicate_policy=review). Payload + runId
  /// dipertahankan durabel agar operator bisa inspeksi, replay dengan
  /// runId/idempotency key yang SAMA (sink dengan dedup menolak duplikat),
  /// atau discard manual. Null = tidak ada dead letter.
  String? deadLetterRunId;
  String? deadLetterText;
  DateTime? deadLetterAt;
  String? deadLetterError;

  /// Hermes-parity P2: `pause/resume` eksplisit terpisah dari [enabled] —
  /// job berhenti dijadwalkan, tapi status enabled asli tetap terjaga.
  bool paused;

  /// Slug skill opsional yang dilampirkan ke tiap run (dievaluasi fail-
  /// closed oleh handler runtime: skill hilang/belum diapprove = run gagal).
  String? skill;

  /// Autonomi bot (F15): id bot opsional yang menjalankan job ini. Handler
  /// runtime mengikat sesi job ke persona bot (persona, model, allowlist,
  /// budget) sebelum turn; bot hilang/paused = run gagal fail-closed.
  String? bot;

  /// Autonomi tim (F16): id team opsional yang menjalankan job ini sebagai
  /// orkestra swarm DAG (planner → node paralel → sintesis). Team hilang =
  /// run gagal fail-closed; bersifat eksklusif dengan [bot].
  String? team;

  /// Hasil run terakhir: `ok` | `failed`. Run sebelum run pertama: null.
  String? lastStatus;

  /// Error run/delivery terakhir (sudah disanitasi oleh penelepon).
  String? lastError;

  /// Streak kegagalan beruntun; reset ke 0 saat run sukses.
  int failureStreak;

  /// F5 — chaining antar-job: output terakhir job-jobs ini (durabel via
  /// JobOutputStore di host) disuntik sebagai konteks ke prompt tiap run.
  /// Maks 5 id, fail-soft: id tidak dikenal dilompati.
  List<String> contextFrom;

  /// F5 — probe watcher (badan `url` GET read-only). Null = job biasa.
  /// Turn agen hanya dipicu bila [watchState] berubah.
  WatchProbe? watchProbe;

  /// F5 — fingerprint probe terakhir yang SUDAH memicu/tercatat normal;
  /// null = belum ada baseline (run pertama selalu dijalankan).
  String? watchState;

  /// F5 — kapan probe terakhir diperiksa.
  DateTime? watchProbeAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'cron': cron,
    'prompt': prompt,
    'channel': channel,
    'user_key': userKey,
    'next_run': nextRun.toUtc().toIso8601String(),
    'last_run': lastRun?.toUtc().toIso8601String(),
    'enabled': enabled,
    'missed_policy': missedPolicy.name,
    'timezone': timezone,
    'pending_run_at': pendingRunAt?.toUtc().toIso8601String(),
    'delivery_run_id': deliveryRunId,
    'delivery_text': deliveryText,
    'delivery_attempts': deliveryAttempts,
    'delivery_next_at': deliveryNextAt?.toUtc().toIso8601String(),
    'last_delivery_at': lastDeliveryAt?.toUtc().toIso8601String(),
    'delivery_error': deliveryError,
    'delivery_state': deliveryState,
    'dead_letter_run_id': deadLetterRunId,
    'dead_letter_text': deadLetterText,
    'dead_letter_at': deadLetterAt?.toUtc().toIso8601String(),
    'dead_letter_error': deadLetterError,
    'paused': paused,
    'skill': skill,
    if (bot != null) 'bot': bot,
    if (team != null) 'team': team,
    'last_status': lastStatus,
    'last_error': lastError,
    'failure_streak': failureStreak,
    if (contextFrom.isNotEmpty) 'context_from': contextFrom,
    if (watchProbe != null) 'watch': watchProbe!.toJson(),
    if (watchState != null) 'watch_state': watchState,
    if (watchProbeAt != null)
      'watch_probe_at': watchProbeAt!.toUtc().toIso8601String(),
  };

  factory Job.fromJson(Map<String, dynamic> m) {
    final policyName = m['missed_policy'] as String? ?? 'runOnce';
    MissedPolicy? policy;
    for (final candidate in MissedPolicy.values) {
      if (candidate.name == policyName ||
          candidate.name == policyName.replaceAll('_', '')) {
        policy = candidate;
        break;
      }
    }
    if (policy == null) {
      throw FormatException('invalid missed_policy: $policyName');
    }
    final rawPending = m['pending_run_at'];
    final parsedPending = rawPending == null
        ? null
        : rawPending is String
        ? DateTime.tryParse(rawPending)?.toUtc()
        : null;
    if (rawPending != null && parsedPending == null) {
      throw const FormatException('invalid pending_run_at');
    }
    final rawDeliveryNext = m['delivery_next_at'];
    final parsedDeliveryNext = rawDeliveryNext == null
        ? null
        : rawDeliveryNext is String
        ? DateTime.tryParse(rawDeliveryNext)?.toUtc()
        : null;
    if (rawDeliveryNext != null && parsedDeliveryNext == null) {
      throw const FormatException('invalid delivery_next_at');
    }
    final rawLastDelivery = m['last_delivery_at'];
    final parsedLastDelivery = rawLastDelivery == null
        ? null
        : rawLastDelivery is String
        ? DateTime.tryParse(rawLastDelivery)?.toUtc()
        : null;
    if (rawLastDelivery != null && parsedLastDelivery == null) {
      throw const FormatException('invalid last_delivery_at');
    }
    final rawDeliveryAttempts = m['delivery_attempts'];
    if (rawDeliveryAttempts != null && rawDeliveryAttempts is! int) {
      throw const FormatException('invalid delivery_attempts');
    }
    final rawDeliveryText = m['delivery_text'];
    if (rawDeliveryText != null && rawDeliveryText is! String) {
      throw const FormatException('invalid delivery_text');
    }
    final rawDeliveryError = m['delivery_error'];
    if (rawDeliveryError != null && rawDeliveryError is! String) {
      throw const FormatException('invalid delivery_error');
    }
    final deliveryState = m['delivery_state'] as String? ?? 'none';
    if (!_deliveryStates.contains(deliveryState)) {
      throw FormatException('invalid delivery_state: $deliveryState');
    }
    final rawDeliveryRunId = m['delivery_run_id'] as String?;
    if (deliveryState == 'pending' &&
        (rawDeliveryRunId == null || rawDeliveryRunId.isEmpty)) {
      throw const FormatException('pending delivery requires delivery_run_id');
    }
    final rawDeadLetterAt = m['dead_letter_at'];
    final parsedDeadLetterAt = rawDeadLetterAt == null
        ? null
        : rawDeadLetterAt is String
            ? DateTime.tryParse(rawDeadLetterAt)?.toUtc()
            : null;
    if (rawDeadLetterAt != null && parsedDeadLetterAt == null) {
      throw const FormatException('invalid dead_letter_at');
    }
    final rawDeadLetterText = m['dead_letter_text'];
    if (rawDeadLetterText != null && rawDeadLetterText is! String) {
      throw const FormatException('invalid dead_letter_text');
    }
    final rawDeadLetterError = m['dead_letter_error'];
    if (rawDeadLetterError != null && rawDeadLetterError is! String) {
      throw const FormatException('invalid dead_letter_error');
    }
    final deadLetterRunId = m['dead_letter_run_id'] as String?;
    if (deadLetterRunId != null &&
        (deadLetterRunId.isEmpty || rawDeadLetterText == null)) {
      throw const FormatException('dead letter requires run_id + text');
    }
    final paused = m['paused'];
    if (paused != null && paused is! bool) {
      throw const FormatException('invalid paused');
    }
    final rawSkill = m['skill'];
    String? skill;
    if (rawSkill != null) {
      if (rawSkill is! String ||
          rawSkill.trim().isEmpty ||
          rawSkill.length > 64) {
        throw const FormatException('invalid skill');
      }
      skill = rawSkill.trim();
    }
    final rawBot = m['bot'];
    String? bot;
    if (rawBot != null) {
      if (rawBot is! String || !Job.botIdPattern.hasMatch(rawBot.trim())) {
        throw const FormatException('invalid bot id');
      }
      bot = rawBot.trim();
    }
    final rawTeam = m['team'];
    String? team;
    if (rawTeam != null) {
      if (rawTeam is! String || !Job.teamIdPattern.hasMatch(rawTeam.trim())) {
        throw const FormatException('invalid team id');
      }
      team = rawTeam.trim();
    }
    final rawLastStatus = m['last_status'];
    String? lastStatus;
    if (rawLastStatus != null) {
      if (rawLastStatus is! String ||
          !(rawLastStatus == 'ok' || rawLastStatus == 'failed')) {
        throw const FormatException('invalid last_status');
      }
      lastStatus = rawLastStatus;
    }
    final rawLastError = m['last_error'];
    if (rawLastError != null && rawLastError is! String) {
      throw const FormatException('invalid last_error');
    }
    final rawStreak = m['failure_streak'];
    if (rawStreak != null && (rawStreak is! int || rawStreak < 0)) {
      throw const FormatException('invalid failure_streak');
    }
    final rawContextFrom = m['context_from'];
    List<String> contextFrom = const [];
    if (rawContextFrom != null) {
      if (rawContextFrom is! List ||
          rawContextFrom.length > 5 ||
          rawContextFrom.any(
            (e) => e is! String || e.trim().isEmpty || e.length > 64,
          )) {
        throw const FormatException(
          'invalid context_from (maks 5 id 1..64 char)',
        );
      }
      contextFrom = [for (final e in rawContextFrom) e.trim()];
    }
    final watch = WatchProbe.tryFromJson(m['watch']);
    final rawWatchState = m['watch_state'];
    if (rawWatchState != null && rawWatchState is! String) {
      throw const FormatException('invalid watch_state');
    }
    final rawWatchProbeAt = m['watch_probe_at'];
    final parsedWatchProbeAt = rawWatchProbeAt == null
        ? null
        : rawWatchProbeAt is String
        ? DateTime.tryParse(rawWatchProbeAt)?.toUtc()
        : null;
    if (rawWatchProbeAt != null && parsedWatchProbeAt == null) {
      throw const FormatException('invalid watch_probe_at');
    }
    return Job(
      id: m['id'] as String,
      cron: m['cron'] as String,
      prompt: m['prompt'] as String,
      channel: m['channel'] as String? ?? 'cli',
      userKey: m['user_key'] as String? ?? 'local',
      nextRun: DateTime.parse(m['next_run'] as String).toUtc(),
      lastRun: m['last_run'] != null
          ? DateTime.parse(m['last_run'] as String).toUtc()
          : null,
      enabled: m['enabled'] as bool? ?? true,
      missedPolicy: policy,
      timezone: m['timezone'] as String? ?? 'UTC',
      pendingRunAt: parsedPending,
      deliveryRunId: rawDeliveryRunId,
      deliveryText: rawDeliveryText as String?,
      deliveryAttempts: rawDeliveryAttempts as int? ?? 0,
      deliveryNextAt: parsedDeliveryNext,
      lastDeliveryAt: parsedLastDelivery,
      deliveryError: rawDeliveryError as String?,
      deliveryState: deliveryState,
      deadLetterRunId: deadLetterRunId,
      deadLetterText: rawDeadLetterText as String?,
      deadLetterAt: parsedDeadLetterAt,
      deadLetterError: rawDeadLetterError as String?,
      paused: paused ?? false,
      skill: skill,
      bot: bot,
      team: team,
      lastStatus: lastStatus,
      lastError: rawLastError as String?,
      failureStreak: rawStreak as int? ?? 0,
      contextFrom: contextFrom,
      watchProbe: watch,
      watchState: rawWatchState as String?,
      watchProbeAt: parsedWatchProbeAt,
    );
  }
}

/// Job store with atomic JSON persistence and restart-safe execution claims.
class JobStore {
  JobStore({this.persistPath});

  /// Cap untuk teks delivery yang diantre agar satu output tidak
  /// mendominasi jobs.json.
  static const maxDeliveryTextLength = 20000;

  final String? persistPath;
  final Map<String, Job> _jobs = {};
  final _uuid = const Uuid();
  Future<void> _saveTail = Future<void>.value();
  String? loadError;

  List<Job> get all => _jobs.values.toList();
  Job? get(String id) => _jobs[id];

  Future<void> load() async {
    if (persistPath == null) return;
    final f = File(persistPath!);
    if (!await f.exists()) return;
    try {
      if (await f.length() > 4 * 1024 * 1024) {
        throw const FormatException('jobs file exceeds 4 MiB');
      }
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is! List || decoded.length > 1000) {
        throw const FormatException(
          'jobs root must be a list of at most 1000 entries',
        );
      }
      final loaded = <String, Job>{};
      final rejected = <String>[];
      for (var index = 0; index < decoded.length; index++) {
        final raw = decoded[index];
        try {
          if (raw is! Map)
            throw const FormatException('job entry must be an object');
          final job = Job.fromJson(Map<String, dynamic>.from(raw));
          final cron = CronExpression.parse(job.cron);
          // Validate timezone and next-run calculation before exposing the job.
          cron.nextAfter(DateTime.now().toUtc(), timezone: job.timezone);
          if (job.id.trim().isEmpty || job.prompt.trim().isEmpty) {
            throw const FormatException('job id/prompt cannot be empty');
          }
          if (loaded.containsKey(job.id)) {
            throw FormatException('duplicate job id: ${job.id}');
          }
          loaded[job.id] = job;
        } catch (error) {
          rejected.add('entry[$index]: $error');
        }
      }
      _jobs
        ..clear()
        ..addAll(loaded);
      loadError = rejected.isEmpty ? null : rejected.join(' | ');
    } catch (error) {
      loadError = '$error';
      // Keep the invalid file intact for diagnosis. Do not silently overwrite.
    }
  }

  Future<void> save() async {
    final previous = _saveTail;
    final gate = Completer<void>();
    _saveTail = gate.future;
    try {
      // A previous failed write must not permanently poison the save queue.
      try {
        await previous;
      } catch (_) {} // best-effort
      if (persistPath != null) {
        final file = File(persistPath!);
        await file.parent.create(recursive: true);
        final temp = File('${file.path}.${_uuid.v4()}.tmp');
        final body = const JsonEncoder.withIndent(
          '  ',
        ).convert(_jobs.values.map((job) => job.toJson()).toList());
        await temp.writeAsString(body, flush: true);
        try {
          await temp.rename(file.path);
        } on FileSystemException {
          final backup = File('${file.path}.bak');
          var movedOld = false;
          try {
            if (await file.exists()) {
              if (await backup.exists()) await backup.delete();
              await file.rename(backup.path);
              movedOld = true;
            }
            await temp.rename(file.path);
            if (movedOld && await backup.exists()) await backup.delete();
          } catch (_) {
            if (movedOld && !await file.exists() && await backup.exists()) {
              await backup.rename(file.path);
            }
            rethrow;
          }
        }
      }
    } finally {
      // The queue gate never completes with an error; individual callers still
      // receive write errors through the Future returned by this method.
      gate.complete();
    }
  }

  Job add({
    required String cron,
    required String prompt,
    required String channel,
    required String userKey,
    MissedPolicy missedPolicy = MissedPolicy.runOnce,
    String timezone = 'UTC',
    String? id,
    String? skill,
    String? bot,
    String? team,
    List<String>? contextFrom,
    WatchProbe? watchProbe,
  }) {
    final normalizedCron = normalizeCronInput(cron);
    final expr = CronExpression.parse(normalizedCron);
    if (prompt.trim().isEmpty || prompt.length > 10000) {
      throw ArgumentError.value(
        prompt,
        'prompt',
        'must contain 1..10000 characters',
      );
    }
    if (skill != null) {
      final trimmed = skill.trim();
      if (trimmed.isEmpty || trimmed.length > 64 || trimmed.contains(' ')) {
        throw ArgumentError.value(skill, 'skill', 'must be a slug 1..64 chars');
      }
      skill = trimmed;
    }
    if (bot != null) {
      final trimmed = bot.trim();
      if (trimmed.isNotEmpty && !Job.botIdPattern.hasMatch(trimmed)) {
        throw ArgumentError.value(
          bot,
          'bot',
          'must match [a-z0-9][a-z0-9_-]{0,63}',
        );
      }
      bot = trimmed.isEmpty ? null : trimmed;
    }
    if (team != null) {
      final trimmed = team.trim();
      if (trimmed.isNotEmpty && !Job.teamIdPattern.hasMatch(trimmed)) {
        throw ArgumentError.value(
          team,
          'team',
          'must match [a-z0-9][a-z0-9_-]{0,63}',
        );
      }
      team = trimmed.isEmpty ? null : trimmed;
    }
    // Bot dan team eksklusif (F15/F16): kombinasi keduanya ambigu dan
    // selalu gagal di runner — tolak sejak dibuat, bukan saat run.
    if (bot != null && team != null) {
      throw ArgumentError('bot dan team eksklusif — pilih salah satu');
    }
    final ctxFrom = <String>[...?contextFrom];
    if (ctxFrom.length > 5) {
      throw ArgumentError.value(
        contextFrom,
        'context_from',
        'maks 5 id job sumber',
      );
    }
    for (var i = 0; i < ctxFrom.length; i++) {
      ctxFrom[i] = ctxFrom[i].trim();
      if (ctxFrom[i].isEmpty || ctxFrom[i].length > 64) {
        throw ArgumentError.value(
          ctxFrom[i],
          'context_from',
          'id harus 1..64 karakter',
        );
      }
      if (ctxFrom.indexOf(ctxFrom[i]) != i) {
        ctxFrom.removeAt(i--); // duplikat dibuang
      }
    }
    if (channel.trim().isEmpty ||
        channel.length > 64 ||
        userKey.trim().isEmpty ||
        userKey.length > 256) {
      throw ArgumentError('invalid channel or userKey');
    }
    final now = DateTime.now().toUtc();
    final jobId = id ?? _uuid.v4();
    if (_jobs.containsKey(jobId)) throw StateError('duplicate job id: $jobId');
    final job = Job(
      id: jobId,
      cron: normalizedCron,
      prompt: prompt.trim(),
      channel: channel,
      userKey: userKey,
      nextRun: expr.nextAfter(now, timezone: timezone),
      missedPolicy: missedPolicy,
      timezone: timezone,
      skill: skill,
      bot: bot,
      team: team,
      contextFrom: ctxFrom,
      watchProbe: watchProbe,
    );
    _jobs[job.id] = job;
    unawaitedSave();
    return job;
  }

  Future<Job> addAndSave({
    required String cron,
    required String prompt,
    required String channel,
    required String userKey,
    MissedPolicy missedPolicy = MissedPolicy.runOnce,
    String timezone = 'UTC',
    String? id,
    String? skill,
    String? bot,
    String? team,
    List<String>? contextFrom,
    WatchProbe? watchProbe,
  }) async {
    final job = add(
      cron: cron,
      prompt: prompt,
      channel: channel,
      userKey: userKey,
      missedPolicy: missedPolicy,
      timezone: timezone,
      id: id,
      skill: skill,
      bot: bot,
      team: team,
      contextFrom: contextFrom,
      watchProbe: watchProbe,
    );
    try {
      await save();
      return job;
    } catch (_) {
      _jobs.remove(job.id);
      rethrow;
    }
  }

  void unawaitedSave() {
    // ignore: discarded_futures
    save().catchError((Object error) {
      loadError = 'save failed: $error';
    });
  }

  /// Mutasi parsial job (Automation CRUD, GUI-P1-09). Field `cron`/`timezone`
  /// yang berubah menghitung ulang [Job.nextRun] dengan [CronExpression];
  /// `missedPolicy` dinormalisasi seperti ScheduleJobTool (`run_once` →
  /// `runOnce`). Mengembalikan null bila id tidak dikenal.
  Job? update(
    String id, {
    String? cron,
    String? prompt,
    String? channel,
    String? userKey,
    bool? enabled,
    String? missedPolicy,
    String? timezone,
    bool? paused,
    String? skill,
    String? bot,
    bool clearBot = false,
    String? team,
    bool clearTeam = false,
    List<String>? contextFrom,
    WatchProbe? watchProbe,
    bool clearWatch = false,
  }) {
    final job = _jobs[id];
    if (job == null) return null;
    final newCron = cron == null ? null : normalizeCronInput(cron);
    if (newCron != null && newCron.isNotEmpty) {
      CronExpression.parse(newCron); // throws ArgumentError bila invalid
      job.cron = newCron;
    }
    if (prompt != null) {
      if (prompt.trim().isEmpty || prompt.length > 10000) {
        throw ArgumentError.value(
          prompt,
          'prompt',
          'must contain 1..10000 characters',
        );
      }
      job.prompt = prompt.trim();
    }
    if (channel != null) {
      if (channel.trim().isEmpty || channel.length > 64) {
        throw ArgumentError('invalid channel');
      }
      job.channel = channel.trim();
    }
    if (userKey != null) {
      if (userKey.trim().isEmpty || userKey.length > 256) {
        throw ArgumentError('invalid userKey');
      }
      job.userKey = userKey.trim();
    }
    if (enabled != null) job.enabled = enabled;
    if (paused != null) {
      final wasPaused = job.paused;
      job.paused = paused;
      // Resume eksplisit = mulai bersih: streak gagal direset agar circuit
      // breaker tidak langsung mem-pause ulang pada satu run berikutnya.
      if (wasPaused && !paused) job.failureStreak = 0;
    }
    if (skill != null) {
      final trimmed = skill.trim();
      if (trimmed == 'all') {
        job.skill = null;
      } else {
        if (trimmed.isEmpty || trimmed.length > 64 || trimmed.contains(' ')) {
          throw ArgumentError.value(
            skill,
            'skill',
            'must be a slug 1..64 chars',
          );
        }
        job.skill = trimmed;
      }
    }
    if (clearBot) {
      job.bot = null;
    } else if (bot != null) {
      final trimmed = bot.trim();
      if (trimmed.isEmpty) {
        job.bot = null;
      } else {
        if (!Job.botIdPattern.hasMatch(trimmed)) {
          throw ArgumentError.value(
            bot,
            'bot',
            'must match [a-z0-9][a-z0-9_-]{0,63}',
          );
        }
        job.bot = trimmed;
      }
    }
    if (clearTeam) {
      job.team = null;
    } else if (team != null) {
      final trimmed = team.trim();
      if (trimmed.isEmpty) {
        job.team = null;
      } else {
        if (!Job.teamIdPattern.hasMatch(trimmed)) {
          throw ArgumentError.value(
            team,
            'team',
            'must match [a-z0-9][a-z0-9_-]{0,63}',
          );
        }
        job.team = trimmed;
      }
    }
    // Bot dan team eksklusif (F15/F16) — lihat [JobStore.add].
    final effBot = clearBot ? null : (bot ?? job.bot);
    final effTeam = clearTeam ? null : (team ?? job.team);
    if (effBot != null && effTeam != null) {
      throw ArgumentError('bot dan team eksklusif — pilih salah satu');
    }
    if (contextFrom != null) {
      final ctxFrom = [for (final e in contextFrom) e.trim()]
        ..removeWhere((e) => e.isEmpty);
      if (ctxFrom.length > 5 || ctxFrom.any((e) => e.length > 64)) {
        throw ArgumentError.value(
          contextFrom,
          'context_from',
          'maks 5 id 1..64 karakter',
        );
      }
      job.contextFrom = ctxFrom;
    }
    if (watchProbe != null) job.watchProbe = watchProbe;
    if (clearWatch) {
      job
        ..watchProbe = null
        ..watchState = null
        ..watchProbeAt = null;
    }
    if (missedPolicy != null) {
      MissedPolicy? policy;
      final normalized = missedPolicy.replaceAll('_', '').toLowerCase();
      for (final candidate in MissedPolicy.values) {
        if (candidate.name.toLowerCase() == normalized) {
          policy = candidate;
          break;
        }
      }
      if (policy == null) {
        throw ArgumentError('invalid missed_policy: $missedPolicy');
      }
      job.missedPolicy = policy;
    }
    final newTimezone = timezone?.trim();
    final scheduleChanged =
        (newCron != null && newCron.isNotEmpty) ||
        (newTimezone != null && newTimezone != job.timezone);
    if (newTimezone != null && newTimezone.isNotEmpty)
      job.timezone = newTimezone;
    if (scheduleChanged) {
      job.nextRun = CronExpression.parse(
        job.cron,
      ).nextAfter(DateTime.now().toUtc(), timezone: job.timezone);
      job.pendingRunAt = null;
      job.scheduledAt = null;
    }
    unawaitedSave();
    return job;
  }

  /// Run now (GUI-P1): majukan [Job.nextRun] ke sekarang sehingga tick
  /// scheduler berikutnya mengklaim job (durasi ≤ [Scheduler.tickInterval]).
  /// Null bila id tidak dikenal atau job sedang delivery-pending.
  Job? runNow(String id) {
    final job = _jobs[id];
    if (job == null) return null;
    if (job.deliveryRunId != null || job.pendingRunAt != null) return null;
    job.nextRun = DateTime.now().toUtc();
    unawaitedSave();
    return job;
  }

  bool remove(String id) {
    final ok = _jobs.remove(id) != null;
    if (ok) unawaitedSave();
    return ok;
  }

  /// F5 — catat hasil probe watcher (fingerprint + waktu), disimpan durabel.
  /// Null bila id tidak dikenal.
  Job? recordWatch(String id, {required String state}) {
    final job = _jobs[id];
    if (job == null) return null;
    job
      ..watchState = state
      ..watchProbeAt = DateTime.now().toUtc();
    unawaitedSave();
    return job;
  }

  /// Pause/resume eksplisit (Hermes-parity P2): job paused tidak pernah
  /// diklaim scheduler; run/delivery yang sudah berjalan dibiarkan selesai
  /// (at-least-once). Mengembalikan null bila id tidak dikenal.
  Job? setPaused(String id, bool value) {
    final job = _jobs[id];
    if (job == null) return null;
    final wasPaused = job.paused;
    job.paused = value;
    // Resume eksplisit = mulai bersih (paritas dengan [update]).
    if (wasPaused && !value) job.failureStreak = 0;
    unawaitedSave();
    return job;
  }

  /// Catat hasil run sukses: `last_status = ok`, streak direset.
  bool recordSuccess(String id) {
    final job = _jobs[id];
    if (job == null) return false;
    job
      ..lastStatus = 'ok'
      ..lastError = null
      ..failureStreak = 0;
    unawaitedSave();
    return true;
  }

  /// Catat kegagalan run/delivery dengan penanda eksplisit Hermes
  /// ([CRON_FAILURE]): `last_status = failed`, streak bertambah.
  bool recordFailure(String id, Object error) {
    final job = _jobs[id];
    if (job == null) return false;
    var message = '$error';
    if (message.length > 500) message = '${message.substring(0, 500)}…';
    job
      ..lastStatus = 'failed'
      ..lastError = '[CRON_FAILURE] $message'
      ..failureStreak += 1;
    unawaitedSave();
    return true;
  }

  /// Synchronous compatibility API for unit tests and in-memory use.
  List<Job> claimDue(DateTime now) {
    final due = <Job>[];
    _claim(now.toUtc(), due);
    if (due.isNotEmpty) unawaitedSave();
    return due;
  }

  /// Persist the claim before returning jobs to the scheduler. A crash after
  /// claim but before successful completion leaves pending_run_at to replay.
  Future<List<Job>> claimDuePersisted(DateTime now) async {
    final due = <Job>[];
    final changed = _claim(now.toUtc(), due);
    if (changed) await save();
    return due;
  }

  bool _claim(DateTime now, List<Job> due) {
    var changed = false;
    for (final job in _jobs.values) {
      if (!job.enabled || job.paused) continue;
      if (job.pendingRunAt != null) {
        job.scheduledAt = job.pendingRunAt;
        due.add(job);
        continue;
      }
      if (job.nextRun.isAfter(now)) continue;

      final expr = CronExpression.parse(job.cron);
      final scheduled = job.nextRun.toUtc();
      job.scheduledAt = scheduled;
      switch (job.missedPolicy) {
        case MissedPolicy.skip:
          job.nextRun = expr.nextAfter(now, timezone: job.timezone);
          job.lastRun = scheduled;
          changed = true;
          continue;
        case MissedPolicy.runOnce:
          job.nextRun = expr.nextAfter(now, timezone: job.timezone);
          break;
        case MissedPolicy.catchUp:
          job.nextRun = expr.nextAfter(scheduled, timezone: job.timezone);
          break;
      }
      job.pendingRunAt = scheduled;
      due.add(job);
      changed = true;
    }
    return changed;
  }

  Future<void> completeRun(String id, DateTime scheduledAt) async {
    final job = _jobs[id];
    if (job == null) return;
    if (job.pendingRunAt != null &&
        job.pendingRunAt!.toUtc() != scheduledAt.toUtc()) {
      throw StateError('scheduled run mismatch for job $id');
    }
    job.lastRun = scheduledAt.toUtc();
    job.pendingRunAt = null;
    job.scheduledAt = null;
    await save();
  }

  Future<void> releaseRun(String id) async {
    // Keep pendingRunAt so the same scheduled job is retried after a failure
    // or process restart. This is at-least-once; handlers should be idempotent.
    final job = _jobs[id];
    if (job == null) return;
    job.scheduledAt = job.pendingRunAt;
    await save();
  }

  /// Antre output agent untuk dikirim ke gateway. Run terjadwal tetap
  /// diklaim (pending_run_at) sampai delivery di-ack, sehingga crash antara
  /// generate dan kirim me-replay delivery, bukan kehilangan output.
  Future<void> awaitDelivery(String id, String runId, String text) async {
    final job = _jobs[id];
    if (job == null) throw StateError('unknown job $id');
    if (runId.isEmpty) {
      throw ArgumentError.value(runId, 'runId', 'must not be empty');
    }
    if (job.pendingRunAt == null) {
      throw StateError('job $id has no claimed run awaiting delivery');
    }
    if (job.deliveryRunId != null) {
      if (job.deliveryRunId == runId) return; // idempotent re-queue
      throw StateError(
        'job $id already has a pending delivery for ${job.deliveryRunId}',
      );
    }
    job
      ..deliveryRunId = runId
      ..deliveryText = text.length > maxDeliveryTextLength
          ? text.substring(0, maxDeliveryTextLength)
          : text
      ..deliveryAttempts = 0
      ..deliveryNextAt = DateTime.now().toUtc()
      ..deliveryState = 'pending'
      ..deliveryError = null;
    await save();
  }

  bool deliveryPending(String id) => _jobs[id]?.deliveryRunId != null;

  /// Delivery yang tertangkap di tengah pengiriman saat proses mati:
  /// sudah diklaim (attempts >= 1, next_at null) tapi belum di-ack
  /// maupun dijadwalkan ulang. Pesan platform **mungkin** sudah terkirim —
  /// inilah jendela duplikasi at-least-once.
  List<Job> inFlightDeliveries() => [
    for (final job in _jobs.values)
      if (job.deliveryRunId != null &&
          job.deliveryState == 'pending' &&
          job.deliveryNextAt == null &&
          job.deliveryAttempts >= 1)
        job,
  ];

  /// Klaim output yang retry-nya sudah jatuh tempo. Penghitung upaya
  /// dipersist SEBELUM pengiriman dilakukan, sehingga crash di tengah
  /// pengiriman tetap dihitung sebagai satu upaya (at-least-once).
  Future<List<Job>> claimDueDeliveries(DateTime now) async {
    final n = now.toUtc();
    final due = <Job>[];
    var changed = false;
    for (final job in _jobs.values) {
      if (job.deliveryRunId == null) continue;
      final next = job.deliveryNextAt;
      if (next != null && next.isAfter(n)) continue;
      job.deliveryAttempts += 1;
      job.deliveryNextAt = null;
      due.add(job);
      changed = true;
    }
    if (changed) await save();
    return due;
  }

  /// Ack delivery sukses sekaligus menuntaskan run terjadwal.
  Future<void> completeDelivery(String id, String runId) async {
    final job = _jobs[id];
    if (job == null) return;
    if (job.deliveryRunId != runId) {
      throw StateError('delivery mismatch for job $id: $runId');
    }
    job.lastRun = job.pendingRunAt?.toUtc() ?? job.lastRun;
    job
      ..pendingRunAt = null
      ..scheduledAt = null
      ..deliveryRunId = null
      ..deliveryText = null
      ..deliveryNextAt = null
      ..deliveryError = null
      ..deliveryState = 'delivered'
      ..lastDeliveryAt = DateTime.now().toUtc();
    await save();
  }

  /// Catat upaya delivery gagal dan jadwalkan retry berikutnya.
  Future<void> scheduleDeliveryRetry(
    String id,
    String runId,
    Duration delay, {
    required String error,
  }) async {
    final job = _jobs[id];
    if (job == null) return;
    if (job.deliveryRunId != runId) {
      throw StateError('delivery mismatch for job $id: $runId');
    }
    if (delay < Duration.zero) {
      throw ArgumentError.value(delay, 'delay', 'must not be negative');
    }
    job
      ..deliveryNextAt = DateTime.now().toUtc().add(delay)
      ..deliveryState = 'pending'
      ..deliveryError = _capDeliveryError(error);
    await save();
  }

  /// Menyerah setelah retry habis. Giliran agent sendiri sudah sukses, jadi
  /// run dituntaskan dengan catatan delivery gagal yang durabel, bukan
  /// di-replay (yang akan menduplikasi giliran agent). docs/128 — payload
  /// output dipindah ke dead-letter queue (bukan dihapus) agar operator
  /// bisa inspeksi/replay/discard lewat [replayDeadLetter] /
  /// [discardDeadLetter].
  Future<void> failDeliveryPermanently(
    String id,
    String runId,
    String error,
  ) async {
    final job = _jobs[id];
    if (job == null) return;
    if (job.deliveryRunId != runId) {
      throw StateError('delivery mismatch for job $id: $runId');
    }
    job.lastRun = job.pendingRunAt?.toUtc() ?? job.lastRun;
    job
      ..pendingRunAt = null
      ..scheduledAt = null
      ..deadLetterRunId = runId
      ..deadLetterText = job.deliveryText
      ..deadLetterAt = DateTime.now().toUtc()
      ..deadLetterError = _capDeliveryError(error)
      ..deliveryRunId = null
      ..deliveryText = null
      ..deliveryNextAt = null
      ..deliveryState = 'failed'
      ..deliveryError = _capDeliveryError(error);
    await save();
  }

  /// docs/128 — isi DLQ: job dengan output yang gagal dikirim permanen dan
  /// menunggu tindakan operator (replay atau discard).
  List<Job> deadLetters() => [
    for (final job in _jobs.values)
      if (job.deadLetterRunId != null) job,
  ];

  /// docs/128 — replay dead letter: output diantrekan ulang ke delivery loop
  /// dengan runId yang SAMA, sehingga idempotency key
  /// (`deliveryIdempotencyKey`) tetap stabil dan sink yang mendukung dedup
  /// menolak duplikat. Bukan exactly-once end-to-end: tanpa sink transaksional
  /// jendela duplikasi at-least-once tetap ada. Ditolak bila job sedang punya
  /// delivery pending lain.
  Future<void> replayDeadLetter(String id) async {
    final job = _jobs[id];
    if (job == null) throw StateError('unknown job $id');
    final runId = job.deadLetterRunId;
    if (runId == null) {
      throw StateError('job $id has no dead letter');
    }
    if (job.deliveryRunId != null) {
      throw StateError('job $id already has a pending delivery');
    }
    job
      ..deliveryRunId = runId
      ..deliveryText = job.deadLetterText
      ..deliveryAttempts = 0
      ..deliveryNextAt = DateTime.now().toUtc()
      ..deliveryState = 'pending'
      ..deliveryError = null
      ..deadLetterRunId = null
      ..deadLetterText = null
      ..deadLetterAt = null
      ..deadLetterError = null;
    await save();
  }

  /// docs/128 — discard dead letter: operator memutuskan output dibuang.
  /// Irreversible; job tetap berjalan normal pada jadwal berikutnya.
  Future<void> discardDeadLetter(String id) async {
    final job = _jobs[id];
    if (job == null) throw StateError('unknown job $id');
    if (job.deadLetterRunId == null) {
      throw StateError('job $id has no dead letter');
    }
    job
      ..deadLetterRunId = null
      ..deadLetterText = null
      ..deadLetterAt = null
      ..deadLetterError = null;
    await save();
  }

  String _capDeliveryError(String error) {
    final clean = error.replaceAll('\n', ' ').trim();
    return clean.length > 500 ? clean.substring(0, 500) : clean;
  }
}
