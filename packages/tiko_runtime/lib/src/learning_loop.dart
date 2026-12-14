part of 'tiko_runtime.dart';

/// Learning & self-improvement loop (fase 4 strangler): turn authoring
/// `/learn`, closed learning loop (SelfLearningEngine/SelfEvolution),
/// refleksi bertahap, deteksi anomali token + karantina skill, dan
/// konsolidasi memori idle — dipisah dari TikoRuntime tanpa perilaku baru.
/// TikoRuntime tetap satu-satunya composition root; akses privat sah
/// karena satu library via `part`.
class _LearningLoop {
  _LearningLoop(this._rt);

  final TikoRuntime _rt;

  /// Tool yang boleh dipakai saat turn authoring /learn — hanya baca/ambil
  /// materi; penulisan skill dilakukan runtime setelah validasi.
  static const Set<String> _learnToolAllowlist = {
    'read_file',
    'list_dir',
    'grep',
    'web_fetch',
    'http_request',
    'session_search',
  };

  /// `/learn <sumber>` — jalankan turn authoring dengan toolset terbatas,
  /// lalu validasi + simpan hasilnya sebagai draft skill.
  Future<ChatRunResult> runLearnTurn(
    LearnRequest request, {
    required String sessionId,
    required String channel,
    required String userKey,
    Future<bool> Function(ToolCall call, Session session, String approvalId)?
        confirm,
  }) async {
    final known = _rt.registry.specs.map((s) => s.name).toSet();
    final toolFilter = _learnToolAllowlist.intersection(known);
    final authored = await _rt.chatWithStatus(
      LearnPrompt.userPrompt(request),
      sessionId: sessionId,
      channel: channel,
      userKey: userKey,
      confirm: confirm,
      toolFilter: toolFilter,
      internalCommand: true,
    );
    if (!authored.success) return authored;

    final markdown = LearnOutput.extractSkillMarkdown(authored.text);
    if (markdown == null) {
      return ChatRunResult(
        text: 'Tidak menemukan blok ```skill-markdown pada balasan model. '
            'Coba ulang /learn dengan sumber lebih spesifik.\n\n${authored.text}',
        success: false,
        retryable: true,
        tokensUsed: authored.tokensUsed,
        toolCallCount: authored.toolCallCount,
      );
    }

    final skill = SkillParser.parse(markdown);
    if (skill == null) {
      return const ChatRunResult(
        text: 'SKILL.md hasil /learn tidak bisa diparse (frontmatter tidak '
            'valid). Perbaiki format lalu ulangi.',
        success: false,
        retryable: true,
      );
    }
    if (Directory(p.join(_rt.skillsRoot, skill.slug)).existsSync()) {
      return ChatRunResult(
        text: 'Skill `${skill.slug}` sudah ada di skills/. Hapus atau pilih '
            'nama lain sebelum mengulang /learn.',
        success: false,
        retryable: true,
      );
    }
    final validationError =
        SkillValidator.validate(skill, knownTools: known);
    if (validationError != null) {
      return ChatRunResult(
        text: 'Skill `${skill.slug}` ditolak validator: $validationError',
        success: false,
        retryable: true,
      );
    }
    final scan = SkillScanner.scanContent(markdown);
    if (!scan.ok) {
      return ChatRunResult(
        text: 'Skill `${skill.slug}` gagal static scan: '
            '${scan.findings.join('; ')}',
        success: false,
        retryable: true,
      );
    }
    final saved = await SkillDraftBuilder.saveDraft(
      markdown,
      skillsDir: _rt.skillsRoot,
      knownTools: known,
    );
    if (saved == null) {
      return ChatRunResult(
        text: 'Skill `${skill.slug}` gagal disimpan (validasi akhir gagal).',
        success: false,
        retryable: true,
      );
    }
    _rt.skills.register(saved);
    _rt.events.emit('skill.learned', {
      'session': sessionId,
      'slug': saved.slug,
      'sources': request.sources.map((s) => '${s.type}:${s.value}').toList(),
      'focus': request.focus,
    });
    final descWarning = saved.description.length > 60
        ? '\nCatatan: deskripsi ${saved.description.length} char — standar '
            'house maksimal 60; pertimbangkan dipangkas saat approval.'
        : '';
    return ChatRunResult(
      text: 'Skill draft tersimpan: ${saved.slug}\n'
          'Nama: ${saved.name}\n'
          'Deskripsi: ${saved.description}\n'
          'Lokasi: ${p.join(_rt.skillsRoot, saved.slug, 'SKILL.md')}'
          '$descWarning\n\n'
          'Lanjutan: `tiko skills evaluate ${saved.slug} --promote` untuk '
          'menguji, lalu `tiko skills approve ${saved.slug}`.',
      success: true,
      tokensUsed: authored.tokensUsed,
      toolCallCount: authored.toolCallCount,
      toolCallTraces: authored.toolCallTraces,
    );
  }
  /// E1 (opt-in): deteksi lonjakan token per skill. Total token giliran
  /// diatribusikan ke setiap skill yang dipakai giliran itu (bisa dobel
  /// hitung antar skill — pendekatan konservatif). Saat anomali terdeteksi:
  /// audit log + event `security.token_anomaly` + karantina skill ke draft
  /// (cap harian, skill draft/retired dilewati). Best-effort: tidak pernah
  /// menggagalkan giliran chat.
  Future<void> checkTokenAnomaly(
    Session session,
    ChatRunResult result,
  ) async {
    final detector = _rt._tokenAnomaly;
    if (detector == null || result.skillsUsed.isEmpty) return;
    if (result.tokensUsed <= 0) return;
    final now = DateTime.now().toUtc();
    final day = now.toIso8601String().substring(0, 10);
    for (final slug in result.skillsUsed) {
      final TokenAnomaly? anomaly;
      try {
        anomaly = detector.observe(slug, result.tokensUsed, now);
      } catch (_) {
        continue; // best-effort
      }
      if (anomaly == null) continue;

      final quarantined = quarantineOnTokenAnomaly(slug, day);
      final detail = 'lonjakan token: ${anomaly.tokens} '
          '(baseline ${anomaly.baselineMean.toStringAsFixed(0)}, '
          'ambang ${anomaly.threshold.toStringAsFixed(0)}, '
          'sampel ${anomaly.samples})';
      _rt.events.emit('security.token_anomaly', {
        ...anomaly.toJson(),
        'session': session.id,
        'quarantined': quarantined,
      });
      try {
        await _rt.audit.log(
          sessionId: session.id,
          tool: 'token_anomaly',
          args: {'slug': slug},
          risk: 'medium',
          verdict: quarantined ? 'anomali-karantina' : 'anomali',
          resultSummary: detail,
        );
      } catch (_) {
        // Audit best-effort; jangan gagalkan giliran.
      }
    }
  }

  /// E1: karantina skill ke status draft bila anomali token terdeteksi.
  /// Konservatif: cap harian, skill draft/retired dilewati, dan skill
  /// harus ada di _rt.registry. Return true bila karantina dilakukan.
  bool quarantineOnTokenAnomaly(String slug, String day) {
    final maxPerDay = _rt.config.tokenAnomaly.maxQuarantinesPerDay;
    if ((_rt._tokenQuarantinesByDay[day] ?? 0) >= maxPerDay) return false;
    final skill = _rt.skills.get(slug);
    if (skill == null) return false;
    if (skill.status == SkillStatus.draft ||
        skill.status == SkillStatus.retired) {
      return false;
    }
    skill.status = SkillStatus.draft;
    skill.approvedBy = null;
    _rt._tokenQuarantinesByDay[day] = (_rt._tokenQuarantinesByDay[day] ?? 0) + 1;
    try {
      _rt.reflectionEngine?.recordCorrectiveLesson(
        trigger: 'skill $slug lonjakan token anomali',
        insight: 'skill $slug memakai token jauh di atas baseline '
            'historisnya — periksa apakah prompt/argumennya membengkak',
        action: 'tinjau skill sebelum dipromosikan ulang',
        sessionId: 'token-anomaly',
      );
    } catch (_) {
      // best-effort
    }
    return true;
  }

  /// E2 (opt-in): jalankan konsolidasi memori idle (best-effort). Dipicu
  /// setelah giliran chat saat ambang idle tercapai. Saat fakta baru
  /// dihasilkan: event `memory.idle_consolidated` + AuditLog + persist
  /// layered memory segera (tidak menunggu shutdown).
  Future<IdleConsolidationReport?> runIdleConsolidation(
    String sessionId,
  ) async {
    final consolidator = _rt._idleConsolidator;
    if (consolidator == null) return null;
    final IdleConsolidationReport? report;
    try {
      report = await consolidator.noteTurn();
    } catch (_) {
      return null; // best-effort
    }
    if (report == null || report.factsAdded == 0) return report;
    try {
      await _rt.layeredMemory.save(p.join(_rt.dataDir, 'layered_memory.json'));
    } catch (_) {
      // Persist best-effort; memori tetap di memori sampai shutdown.
    }
    try {
      await _rt.audit.log(
        sessionId: sessionId,
        tool: 'idle_consolidation',
        args: const {},
        risk: 'low',
        verdict: 'ok',
        resultSummary:
            '${report.factsAdded} fakta semantik dari ${report.candidates} '
            'entri episodik',
      );
    } catch (_) {
      // Audit best-effort.
    }
    return report;
  }
  /// Closed learning loop (P1-8): after every turn, offer the trajectory to
  /// the [SelfLearningEngine] so a successful multi-tool workflow can be
  /// captured as a reusable skill file. Failures never break the chat turn.
  Future<void> learnOnTurn({
    required Session session,
    required String userText,
    required String assistantText,
    required bool success,
    required List<ToolCallTrace> traces,
    required int tokensUsed,
  }) async {
    final engine = _rt.selfLearningEngine;
    try {
      _rt.selfEvolution?.recordTurn(
        sessionId: session.id,
        success: success,
        toolNames: [for (final t in traces) t.name],
        errorCount: traces.where((t) => t.isError).length,
        task: userText,
      );
    } catch (_) {
      // Evolution bookkeeping is best-effort; never fail the turn.
    }
    if (engine == null || traces.isEmpty) return;
    try {
      final calls = [
        for (final trace in traces)
          ToolCall(
            id: '',
            name: trace.name,
            args: _rt._sanitizer.sanitizeArgs(trace.args),
          ),
      ];
      final result = await engine.processTurn(
        session: session,
        turn: ConversationTurn(
          userMessage: userText,
          assistantMessage: assistantText,
          isSuccessful: success,
          toolCalls: calls,
          tokensUsed: tokensUsed,
        ),
        toolCalls: calls,
        tokensUsed: tokensUsed,
      );
      if (result != null && result.success && result.skill != null) {
        _rt.events.emit('skill.synthesized', {
          'slug': result.skill!.slug,
          'score': result.score,
          'session': session.id,
        });
      }
    } catch (_) {
      // Learning is best-effort; a synthesis failure must not fail the turn.
    }
  }

  /// Appends the turn to the session reflection buffer and runs the
  /// reflection stage once enough turns accumulate (self-improving loop,
  /// reflection stage). Failures never break the chat turn.
  Future<void> reflectOnTurn({
    required String sessionId,
    required String userText,
    required String assistantText,
    required bool success,
  }) async {
    final reflection = _rt.reflectionEngine;
    if (reflection == null || _rt._closed) return;
    final turns = _rt._reflectionTurns.putIfAbsent(sessionId, () => []);
    turns.add(ConversationTurn(
      userMessage: userText,
      assistantMessage: assistantText,
      isSuccessful: success,
    ));
    if (turns.length < reflection.config.minTurnsForReflection) return;
    final result = reflection.reflect(
      turns: List.of(turns),
      sessionId: sessionId,
    );
    turns.clear();
    try {
      await reflection.save();
    } catch (e) {
      stderr.writeln('runtime: reflection.save gagal: $e');
    }
    if (result.newLessons.isNotEmpty) {
      _rt.events.emit('reflection.lessons', {
        'session': sessionId,
        'count': result.newLessons.length,
      });
    }
    // docs/77 — best-effort: distilasi lesson menjadi draft skill bila
    // `agent.lesson_skills` aktif. Kegagalan tidak pernah menggagalkan
    // refleksi itu sendiri (fail-closed).
    if (_rt.config.agentLessonSkills) {
      try {
        await _rt.distillLessonSkills();
      } catch (e) {
        stderr.writeln('runtime: lesson skill distill gagal: $e');
      }
    }
  }
}
