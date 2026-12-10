part of 'tiko_runtime.dart';

/// Runner job scheduler (fase 2 strangler): logika eksekusi satu job —
/// watcher probe, digest harian, pipeline riset, context_from, binding
/// bot/team/skill, turn chat biasa, dan delivery — dipisah dari
/// TikoRuntime tanpa perilaku baru. TikoRuntime tetap satu-satunya
/// composition root; runner hanya memanggil balik lewat field/method
/// runtime (akses privat sah karena satu library via `part`).
class _SchedulerJobRunner {
  _SchedulerJobRunner(this._rt, this._deliver);

  final TikoRuntime _rt;
  final DeliveryHandler? _deliver;

  Future<void> onJob(InboundMessage message, Job job) async {
    _rt.events.emit('job.started', {
      'job_id': job.id,
      'channel': job.channel,
      'session_id': message.sessionKey,
      'scheduled_at': job.scheduledAt?.toIso8601String(),
    });
    try {
      // F5 — watcher: probe read-only dulu; turn agen hanya dijalankan
      // bila fingerprint status berubah (atau baseline kosong). Probe
      // gagal (network) diperlakukan fail-soft: tick dilewati, state
      // tidak berubah, event job.watch_error. Job riset/digest biasa.
      var handlerPrompt = message.text;
      if (job.watchProbe != null) {
        final probe = await runWatchProbe(job.watchProbe!);
        if (probe.error != null) {
          _rt.events.emit('job.watch_error', {
            'job_id': job.id,
            'error': probe.error,
            'detail': probe.detail,
          });
          _rt.jobs.recordSuccess(job.id);
          return;
        }
        final changed =
            job.watchState == null || job.watchState != probe.fingerprint;
        _rt.jobs.recordWatch(job.id, state: probe.fingerprint);
        if (!changed) {
          _rt.events.emit('job.watch_unchanged', {
            'job_id': job.id,
            'detail': probe.detail,
          });
          return;
        }
        _rt.events.emit('job.watch_changed', {
          'job_id': job.id,
          'detail': probe.detail,
        });
        handlerPrompt = '[WATCHER ${job.id} — ${probe.detail}]\n'
            'Status target berubah dari "${job.watchState ?? '(baseline)'}" '
            'menjadi "${probe.fingerprint}".\n\n${message.text}';
      }

      // F5 — digest proaktif harian: deterministik dari state nyata
      // (kanban + riset + scheduler), tanpa turn LLM.
      if (isDigestJobPrompt(handlerPrompt)) {
        final digest = await _rt.buildDailyDigest();
        _rt.jobs.recordSuccess(job.id);
        try {
          await _rt.jobOutputs.record(job.id, digest);
        } catch (_) {} // best-effort
        if (_deliver != null) {
          await _rt.jobs.awaitDelivery(
            job.id,
            message.meta['run_id'] as String? ?? '',
            digest,
          );
        }
        _rt.events.emit('job.completed', {
          'job_id': job.id,
          'channel': job.channel,
          'user_key': job.userKey,
          'session_id': message.sessionKey,
          'kind': 'digest',
          'text': digest,
          'scheduled_at': job.scheduledAt?.toIso8601String(),
          'delivery_pending': _deliver != null,
        });
        return;
      }

      // Fase D — job riset (prompt ber-prefix [RISET]): jalankan
      // pipeline riset penuh, bukan turn chat biasa. Digest dikirim
      // via channel milik job; laporan markdown tetap tersimpan.
      if (isResearchJobPrompt(handlerPrompt)) {
        final record = await _rt.runResearch(
          question: researchQuestionFromPrompt(handlerPrompt),
          jobId: job.id,
        );
        if (record.status != 'ok') {
          throw StateError(
            record.error ?? 'pipeline riset tidak menghasilkan laporan',
          );
        }
        _rt.jobs.recordSuccess(job.id);
        // E5 — surface ringkasan riset tersedia di panel Surface;
        // best-effort: kegagalan UI tidak menggagalkan job riset.
        try {
          _rt.a2ui.ingest(
              message.sessionKey, researchRunSurfaceMessages(record));
        } catch (_) {} // best-effort
        if (_deliver != null) {
          await _rt.jobs.awaitDelivery(
            job.id,
            message.meta['run_id'] as String? ?? '',
            '${record.summary}\n\n'
                'Laporan lengkap: data/research/reports/${record.reportName}'
                '${record.pdfName == null ? '' : '\nPDF: data/research/reports/${record.pdfName}'}',
          );
        }
        _rt.events.emit('job.completed', {
          'job_id': job.id,
          'channel': job.channel,
          'user_key': job.userKey,
          'session_id': message.sessionKey,
          'kind': 'research',
          'run_id': record.runId,
          'run': record.toJson(),
          'text': record.summary,
          'scheduled_at': job.scheduledAt?.toIso8601String(),
          'delivery_pending': _deliver != null,
        });
        return;
      }
      // F5 — suntik konteks antar-job (context_from): output terakhir
      // job sumber (read-only) diberi label jelas; kosong bila tidak ada.
      var promptText = handlerPrompt;
      final contextBlock = buildJobContextBlock(
        job,
        outputFor: _rt.jobOutputs.textFor,
        atFor: _rt.jobOutputs.atFor,
      );
      if (contextBlock.isNotEmpty) {
        promptText = '$contextBlock\n\n$promptText';
      }
      // F15 — job↔bot binding: job dengan field `bot` dijalankan oleh
      // persona bot (persona, model, allowlist, budget via funnel sesi
      // ter-bind). Fail-closed: bot hilang atau sedang pause = run gagal
      // dengan pesan jujur. Binding sesi job dikelola otomatis (sesi job
      // dedicated per job) — bot dikosongkan melepas binding.
      final jobBotId = job.bot?.trim() ?? '';
      if (jobBotId.isNotEmpty) {
        final jobBot = _rt.botStore.get(jobBotId);
        if (jobBot == null) {
          throw StateError(
            'bot "$jobBotId" tidak ditemukan untuk job ${job.id}',
          );
        }
        if (jobBot.paused) {
          throw StateError(
            'bot "$jobBotId" sedang pause — resume bot atau update_job '
            'clear_bot untuk menjalankan tanpa persona',
          );
        }
        if (_rt.botStore.boundBotId(message.sessionKey) != jobBotId) {
          await _rt.botStore.bind(message.sessionKey, jobBotId);
        }
      } else if (_rt.botStore.boundBotId(message.sessionKey) != null) {
        await _rt.botStore.unbind(message.sessionKey);
      }
      // Attach skill (Hermes-parity P2): fail-closed — skill hilang/
      // retired membuat run gagal dengan pesan eksplisit, bukan
      // dijalankan tanpa skill.
      final attachedSkill =
          job.skill == null ? null : _rt.skills.get(job.skill!);
      if (job.skill != null &&
          (attachedSkill == null ||
              attachedSkill.status == SkillStatus.retired)) {
        throw StateError(
          'skill "${job.skill}" tidak tersedia atau sudah retired',
        );
      }
      if (attachedSkill != null) {
        promptText =
            '${attachedSkill.body}\n\nTask:\n$handlerPrompt';
      }
      // F16 — job↔team binding: job dengan field `team` dijalankan
      // sebagai orkestra swarm DAG (planner → node paralel → sintesis)
      // alih-alih satu turn. Fail-closed: team tidak ada = run gagal
      // jujur; bot dan team bersifat eksklusif agar tak ambigu.
      final jobTeamId = job.team?.trim() ?? '';
      if (jobTeamId.isNotEmpty) {
        if (jobBotId.isNotEmpty) {
          throw StateError(
            'job ${job.id} punya bot dan team sekaligus — pilih salah satu '
            '(bot = satu persona, team = orkestra DAG)',
          );
        }
        if (_rt.botTeamStore.get(jobTeamId) == null) {
          throw StateError(
            'team "$jobTeamId" tidak ditemukan untuk job ${job.id}',
          );
        }
        final teamRun = await _rt.runBotTeam(
          goal: promptText,
          teamId: jobTeamId,
        );
        if (!teamRun.success) {
          throw StateError(
            'team run ${teamRun.runId} tidak sukses: '
            '${_rt._sanitizer.output(teamRun.synthesis.isEmpty ? '(tanpa sintesis)' : teamRun.synthesis)}',
          );
        }
        _rt.jobs.recordSuccess(job.id);
        try {
          await _rt.jobOutputs.record(job.id, teamRun.synthesis);
        } catch (e) {
          _rt.events.emit(
            'job.output_record_failed',
            {'job_id': job.id, 'error': '$e'},
          );
        }
        if (_deliver != null) {
          await _rt.jobs.awaitDelivery(
            job.id,
            message.meta['run_id'] as String? ?? teamRun.runId,
            teamRun.synthesis,
          );
        }
        _rt.events.emit('job.completed', {
          'job_id': job.id,
          'channel': job.channel,
          'user_key': job.userKey,
          'session_id': message.sessionKey,
          'kind': 'team',
          'run_id': teamRun.runId,
          'text': teamRun.synthesis,
          'scheduled_at': job.scheduledAt?.toIso8601String(),
          'delivery_pending': _deliver != null,
        });
        return;
      }
      final outcome = await _rt.chatWithStatus(
        promptText,
        sessionId: message.sessionKey,
        channel: job.channel,
        userKey: job.userKey,
      );
      if (attachedSkill != null) {
        _rt.skills.recordUse(attachedSkill.slug, success: outcome.success);
      }
      if (!outcome.success) {
        throw StateError(
          'scheduled agent turn did not complete successfully: ${outcome.text}',
        );
      }
      _rt.jobs.recordSuccess(job.id);
      // F5 — simpan output untuk context_from job lain (cap ketat di
      // JobOutputStore; gagal simpan tidak menggagalkan job).
      try {
        await _rt.jobOutputs.record(job.id, outcome.text);
      } catch (e) {
        _rt.events.emit('job.output_record_failed', {'job_id': job.id, 'error': '$e'});
      }
      if (_deliver != null) {
        // Antre durabel sebelum menerbitkan sukses: crash setelah titik
        // ini me-replay delivery alih-alih kehilangan output.
        await _rt.jobs.awaitDelivery(
          job.id,
          message.meta['run_id'] as String? ?? '',
          outcome.text,
        );
      }
      _rt.events.emit('job.completed', {
        'job_id': job.id,
        'channel': job.channel,
        'user_key': job.userKey,
        'session_id': message.sessionKey,
        'text': outcome.text,
        'scheduled_at': job.scheduledAt?.toIso8601String(),
        'delivery_pending': _deliver != null,
      });
    } catch (error) {
      _rt.jobs.recordFailure(job.id, _rt._sanitizer.output('$error'));
      _rt.events.emit('job.failed', {
        'job_id': job.id,
        'marker': '[CRON_FAILURE]',
        'channel': job.channel,
        'session_id': message.sessionKey,
        'error': _rt._sanitizer.output('$error'),
      });
      rethrow;
    }  }

  void onDelivered(Job job, String runId, int attempts) =>
      _rt.events.emit('job.delivered', {
        'job_id': job.id,
        'channel': job.channel,
        'run_id': runId,
        'attempts': attempts,
      });

  void onDeliveryRetry(Job job, String runId, int attempt, Object error) =>
      _rt.events.emit('job.delivery_retry', {
        'job_id': job.id,
        'channel': job.channel,
        'run_id': runId,
        'attempt': attempt,
        'error': _rt._sanitizer.output('$error'),
      });

  void onDeliveryFailed(Job job, String runId, int attempts, Object error) {
    _rt.jobs.recordFailure(job.id, _rt._sanitizer.output('$error'));
    _rt.events.emit('job.delivery_failed', {
      'job_id': job.id,
      'marker': '[CRON_FAILURE]',
      'channel': job.channel,
      'run_id': runId,
      'attempts': attempts,
      'error': _rt._sanitizer.output('$error'),
      'session_id': '${job.channel}:${job.userKey}:job:${job.id}',
    });
  }

  void onError(Job job, Object error) => _rt.events.emit('job.retry', {
        'job_id': job.id,
        'channel': job.channel,
        'error': _rt._sanitizer.output('$error'),
      });

  /// Circuit breaker (docs/55): job di-pause otomatis setelah streak gagal
  /// mencapai `agent.job_max_failure_streak`. Event jujur dengan alasan;
  /// resume manual via update_job `paused=false` (mereset streak).
  void onJobAutoPaused(Job job, int streak, Object error) =>
      _rt.events.emit('job.auto_paused', {
        'job_id': job.id,
        'marker': '[CRON_FAILURE]',
        'channel': job.channel,
        'session_id': '${job.channel}:${job.userKey}:job:${job.id}',
        'failure_streak': streak,
        'error': _rt._sanitizer.output('$error'),
        'hint': 'resume manual via update_job paused=false',
      });
}
