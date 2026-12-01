import 'dart:convert';

import 'package:agent_core/agent_core.dart';

import 'cron.dart';
import 'watch_probe.dart';
import 'job_store.dart';

/// Tool schedule_job (TASK-05-04) — medium risk, needs confirm in ask mode.
class ScheduleJobTool implements Tool {
  ScheduleJobTool(this.store);

  final JobStore store;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'schedule_job',
    description:
        'Jadwalkan prompt berkala. cron: 5 field (menit jam dom bulan dow), mis. "0 7 * * 1-5".',
    inputSchema: {
      'type': 'object',
      'properties': {
        'cron': {'type': 'string'},
        'prompt': {'type': 'string'},
        'channel': {'type': 'string', 'description': 'cli | telegram | …'},
        'user_key': {'type': 'string'},
        'missed_policy': {
          'type': 'string',
          'description': 'skip | run_once | catch_up',
        },
        'timezone': {
          'type': 'string',
          'description':
              'Nama zona IANA penuh, mis. Asia/Jakarta atau America/New_York; DST dihitung otomatis',
        },
        'skill': {
          'type': 'string',
          'description':
              'Slug skill opsional yang dilampirkan ke tiap run; skill harus tersedia dan tidak retired',
        },
        'bot': {
          'type': 'string',
          'description':
              'Id bot opsional yang menjalankan job ini (persona + model + allowlist + budget bot berlaku); bot harus ada dan tidak pause, else run gagal fail-closed',
        },
        'team': {
          'type': 'string',
          'description':
              'Id team opsional (F16) — job dijalankan sebagai orkestra swarm DAG oleh tim (planner → node paralel → sintesis); eksklusif dengan bot; team harus ada, else run gagal fail-closed',
        },
        'context_from': {
          'type': 'array',
          'description':
              'F5 — maks 5 id job sumber; output terakhir job-jobs itu disuntik sebagai konteks tiap run',
        },
        'watch_url': {
          'type': 'string',
          'description':
              'F5 — URL http(s) yang diprobe tiap tick; turn agen hanya jalan bila status berubah (watcher)',
        },
      },
      'required': ['cron', 'prompt'],
    },
    risk: 'medium',
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final cron = (args['cron'] as String?)?.trim() ?? '';
    final prompt = (args['prompt'] as String?)?.trim() ?? '';
    if (cron.isEmpty || prompt.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'cron dan prompt wajib',
        isError: true,
      );
    }
    try {
      CronExpression.parse(cron);
    } catch (e) {
      return ToolResult(callId: '', content: 'cron invalid: $e', isError: true);
    }

    final policyName = (args['missed_policy'] as String?) ?? 'run_once';
    final normalizedPolicy = policyName.replaceAll('_', '').toLowerCase();
    final policy = MissedPolicy.values.firstWhere(
      (p) => p.name.toLowerCase() == normalizedPolicy,
      orElse: () => MissedPolicy.runOnce,
    );

    final timezone = (args['timezone'] as String?) ?? 'UTC';
    late final Job job;
    try {
      job = await store.addAndSave(
        cron: cron,
        prompt: prompt,
        channel: (args['channel'] as String?) ?? ctx.session.channel,
        userKey: (args['user_key'] as String?) ?? ctx.session.userKey,
        missedPolicy: policy,
        timezone: timezone,
        skill: (args['skill'] as String?)?.trim(),
        bot: (args['bot'] as String?)?.trim(),
        team: (args['team'] as String?)?.trim(),
        contextFrom: (args['context_from'] as List?)?.map((e) => e.toString()).toList(),
        watchProbe: (args['watch_url'] as String?)?.trim().isEmpty ?? true
            ? null
            : WatchProbe.url((args['watch_url'] as String).trim()),
      );
    } catch (error) {
      return ToolResult(callId: '', content: 'job tidak dapat disimpan: $error', isError: true);
    }

    return ToolResult(
      callId: '',
      content:
          'Job dibuat id=${job.id}\ncron=${job.cron}'
          '\ntz=${job.timezone}'
          '\nnext_run=${job.nextRun.toIso8601String()}'
          '\nprompt=${job.prompt}',
    );
  }
}

class ListJobsTool implements Tool {
  ListJobsTool(this.store);
  final JobStore store;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'list_jobs',
    description: 'Daftar job terjadwal.',
    inputSchema: {'type': 'object', 'properties': {}},
    risk: 'low',
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final jobs = store.all;
    if (jobs.isEmpty) {
      return const ToolResult(callId: '', content: '(tidak ada job)');
    }
    final lines = jobs.map((j) {
      return '${j.id}  ${j.enabled ? "ON" : "OFF"}  ${j.cron}'
          '  tz=${j.timezone}  next=${j.nextRun.toIso8601String()}'
          '\n  ${j.prompt}';
    });
    return ToolResult(callId: '', content: lines.join('\n'));
  }
}

class CancelJobTool implements Tool {
  CancelJobTool(this.store);
  final JobStore store;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'cancel_job',
    description: 'Hapus job by id.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'id': {'type': 'string'},
      },
      'required': ['id'],
    },
    risk: 'medium',
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final id = (args['id'] as String?)?.trim() ?? '';
    if (id.isEmpty) {
      return const ToolResult(callId: '', content: 'id wajib', isError: true);
    }
    final ok = store.remove(id);
    return ToolResult(
      callId: '',
      content: ok ? 'Job $id dihapus' : 'Job $id tidak ditemukan',
      isError: !ok,
    );
  }
}

/// Tool update_job (F15 — otonomi jadwal): edit cron/prompt/channel/user/
/// skill/bot/watch, pause, resume, enable/disable — semuanya lewat satu
/// tool agar model dapat memelihara jadwalnya sendiri (sebelumnya edit
/// hanya lewat REST PATCH). Validasi memakai [JobStore.update] yang sama
/// dengan REST; error validasi dilaporkan jujur, never-raises.
class UpdateJobTool implements Tool {
  UpdateJobTool(this.store);

  final JobStore store;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'update_job',
    description:
        'Edit/pause/resume job terjadwal. action=update untuk ubah field '
        '(cron, prompt, skill, bot, dll.), action=pause/resume untuk '
        'berhenti/lanjut tanpa mengubah field lain.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['update', 'pause', 'resume'],
          'description': 'Default update.',
        },
        'id': {'type': 'string', 'description': 'Id job; wajib'},
        'cron': {'type': 'string'},
        'prompt': {'type': 'string'},
        'channel': {'type': 'string'},
        'user_key': {'type': 'string'},
        'enabled': {'type': 'boolean'},
        'missed_policy': {
          'type': 'string',
          'description': 'skip | run_once | catch_up',
        },
        'timezone': {'type': 'string'},
        'skill': {
          'type': 'string',
          'description': 'Slug skill; kirim "all" untuk melepas skill',
        },
        'bot': {
          'type': 'string',
          'description':
              'Id bot pelaksana; kirim string kosong atau clear_bot=true untuk melepas',
        },
        'clear_bot': {'type': 'boolean'},
        'team': {
          'type': 'string',
          'description':
              'Id team pelaksana orkestra swarm; kirim string kosong atau clear_team=true untuk melepas',
        },
        'clear_team': {'type': 'boolean'},
        'context_from': {
          'type': 'array',
          'description': 'Maks 5 id job sumber',
        },
        'watch_url': {
          'type': 'string',
          'description': 'URL probe watcher; clear_watch=true untuk melepas',
        },
        'clear_watch': {'type': 'boolean'},
      },
      'required': ['id'],
    },
    risk: 'medium',
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final id = (args['id'] as String?)?.trim() ?? '';
    if (id.isEmpty) {
      return const ToolResult(callId: '', content: 'id wajib', isError: true);
    }
    final action = (args['action'] as String?)?.trim().toLowerCase();
    final paused = switch (action) {
      'pause' => true,
      'resume' => false,
      _ => args['paused'] is bool ? args['paused'] as bool : null,
    };
    try {
      final job = store.update(
        id,
        cron: (args['cron'] as String?)?.trim(),
        prompt: args['prompt'] as String?,
        channel: (args['channel'] as String?)?.trim(),
        userKey: (args['user_key'] as String?)?.trim(),
        enabled: args['enabled'] is bool ? args['enabled'] as bool : null,
        paused: paused,
        missedPolicy: args['missed_policy'] as String?,
        timezone: (args['timezone'] as String?)?.trim(),
        skill: args['skill'] as String?,
        bot: (args['bot'] as String?)?.trim(),
        clearBot: args['clear_bot'] == true,
        team: (args['team'] as String?)?.trim(),
        clearTeam: args['clear_team'] == true,
        contextFrom: (args['context_from'] as List?)
            ?.map((e) => e.toString())
            .toList(),
        watchProbe: (args['watch_url'] as String?)?.trim().isEmpty ?? true
            ? null
            : WatchProbe.url((args['watch_url'] as String).trim()),
        clearWatch: args['clear_watch'] == true,
      );
      if (job == null) {
        return ToolResult(
          callId: '',
          content: 'Job $id tidak ditemukan',
          isError: true,
        );
      }
      return ToolResult(
        callId: '',
        content: const JsonEncoder.withIndent('  ').convert(job.toJson()),
      );
    } on ArgumentError catch (e) {
      return ToolResult(callId: '', content: 'validasi gagal: $e', isError: true);
    } on FormatException catch (e) {
      return ToolResult(callId: '', content: 'validasi gagal: $e', isError: true);
    }
  }
}
