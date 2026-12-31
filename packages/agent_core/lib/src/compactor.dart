import 'compaction_events.dart';
import 'interfaces.dart';
import 'context_builder.dart';
import 'models.dart';
import 'tiktoken.dart';

/// Statistik satu kali kandidat kompresi konteks diperiksa. [compacted] true
/// berarti riwayat benar-benar dipangkas; false berarti ctx dilewati apa
/// adanya (di bawah ambang, atau compactor dimatikan).
class CompactionStats {
  const CompactionStats({
    required this.compacted,
    required this.messagesBefore,
    required this.messagesAfter,
    required this.estTokensBefore,
    required this.estTokensAfter,
    required this.usedLlm,
    this.summary,
    this.summaryMethod = 'naive',
    this.rulesRetained = 0,
    this.recoveredPaths = const <String>[],
  });

  final bool compacted;
  final int messagesBefore;
  final int messagesAfter;
  final int estTokensBefore;
  final int estTokensAfter;

  /// True bila ringkasan dicoba dengan LLM (ctor [Compactor.llm] atau
  /// [Compactor.maybeCompact.llmOverride]); false berarti heuristic naive.
  final bool usedLlm;
  final String? summary;
  final String summaryMethod;

  /// Type-aware (R2): jumlah pesan aturan/keamanan yang dipertahankan
  /// verbatim dan tidak pernah masuk ringkasan yang dipangkas.
  final int rulesRetained;

  /// Post-compact recovery (R6): path file yang diekstrak deterministik dari
  /// pesan yang dibuang dan di-re-inject ke akhir ringkasan (maks
  /// [Compactor.recoveredPathLimit]) — paper menunjukkan kegagalan task
  /// akibat path/file hilang setelah kompresi.
  final List<String> recoveredPaths;

  Map<String, dynamic> toJson() => {
    'compacted': compacted,
    'messages_before': messagesBefore,
    'messages_after': messagesAfter,
    'est_tokens_before': estTokensBefore,
    'est_tokens_after': estTokensAfter,
    'used_llm': usedLlm,
    'summary_method': summaryMethod,
    'rules_retained': rulesRetained,
    'recovered_paths': recoveredPaths,
  };
}

/// Statistik satu kali proactive tool-result prune (Hermes-style,
/// `turn_proactive_prune.py`). [pruned] true berarti minimal satu hasil
/// tool besar diganti stub; konten aslinya diarsipkan agar bisa di-recall.
class ToolResultPruneStats {
  const ToolResultPruneStats({
    required this.pruned,
    required this.pruneCount,
    required this.charsBefore,
    required this.charsAfter,
    this.prunedByTool = const <String, int>{},
  });

  final bool pruned;
  final int pruneCount;
  final int charsBefore;
  final int charsAfter;

  /// Batch B (docs/52): jumlah hasil yang di-prune per nama tool
  /// (bebas-konten; nama tool saja, tanpa isi).
  final Map<String, int> prunedByTool;

  Map<String, dynamic> toJson() => {
        'pruned': pruned,
        'prune_count': pruneCount,
        'chars_before': charsBefore,
        'chars_after': charsAfter,
        'pruned_by_tool': prunedByTool,
      };
}

typedef CompactorSummaryBackend = Future<String> Function(String transcript);

/// Compacts conversation history when approaching context limit (ALG-05).
class Compactor {
  Compactor({
    this.enabled = true,
    this.thresholdRatio = 0.7,
    this.keepLastN = 6,
    this.maxSoftTokens = 6000,
    this.llm,
    this.summaryBackend,
    this.onCompaction,
    this.onCompactionEvent,
    this.preserve,
    this.pruneToolResultsEnabled = true,
    this.maxToolResultChars = 8000,
    this.keepLastToolResults = 2,
    this.keepLastPerTool = const <String, int>{},
    int maxArchivedToolResults = 32,
    this.clearAtLeastTokens = 0,
    this.excludeTools = const <String>{},
    this.maxCompactionsPerWindow = 0,
    this.thrashWindow = const Duration(minutes: 5),
    this.recoveredPathLimit = 5,
    this.nudgeAfterToolCalls = 0,
  }) : maxArchivedToolResults =
           maxArchivedToolResults < 0 ? 0 : maxArchivedToolResults;

  /// False menonaktifkan kompresi penuh: ctx selalu dilewati tanpa diubah.
  final bool enabled;
  final double thresholdRatio;
  final int keepLastN;
  final int maxSoftTokens;

  /// Optional small model for better summaries. Di dalam AgentLoop, pemanggil
  /// biasanya meneruskan LLM aktif turn lewat [Compactor.maybeCompact].
  final LlmProvider? llm;
  final CompactorSummaryBackend? summaryBackend;

  /// Callback observability: dipanggil pada setiap kandidat kompresi yang
  /// benar-benar dipangkas. Kegagalan callback tidak dipropagasi.
  final void Function(CompactionStats stats)? onCompaction;

  /// Hermes compaction events: record v1 bebas-konten per attempt kompresi
  /// (committed/skipped/failed). Publishing tidak pernah melempar.
  final void Function(CompactionEvent event)? onCompactionEvent;

  /// Type-aware retention (R2): predicate tambahan untuk menandai pesan yang
  /// harus dipertahankan verbatim (mis. aturan keamanan kustom dari caller).
  /// Pesan aturan bawaan (role system non-ringkasan, atau teks dengan penanda
  /// aturan) sudah dilindungi otomatis oleh [isRuleMessage].
  final bool Function(ChatMessage message)? preserve;

  /// Proactive tool-result prune (Hermes `turn_proactive_prune`): hasil tool
  /// yang besar diganti stub tanpa LLM, jauh lebih murah daripada kompresi
  /// penuh. False untuk menonaktifkan.
  final bool pruneToolResultsEnabled;

  /// Hasil tool dengan konten lebih panjang dari ini menjadi kandidat prune.
  final int maxToolResultChars;

  /// N hasil tool terakhir selalu tetap panas (belum di-prune) karena model
  /// paling mungkin masih membutuhkannya di iterasi berikutnya.
  final int keepLastToolResults;

  /// Token-efficiency Batch B (docs/52): kuota keep-last PER TOOL — entri
  /// eksplisit untuk tool X MENGGANTIKAN jendela global [keepLastToolResults]
  /// untuk hasil X (kuota lebih besar menjaga lebih banyak; kuota lebih
  /// kecil memangkas lebih agresif). Map kosong (default) = off — perilaku
  /// global seragam seperti sebelumnya. Nilai 0 = hasil X langsung kandidat
  /// prune, dengan satu lantai keamanan: hasil tool paling akhir di
  /// percakapan tetap panas (kontrak Hermes: iterasi terakhir tidak pernah
  /// dibuang). [excludeTools] tetap menang untuk tool yang kontennya tidak
  /// boleh di-stub.
  final Map<String, int> keepLastPerTool;

  /// Batas arsip in-memory hasil tool yang di-prune (LRU) agar memori
  /// tidak tumbuh tanpa batas sepanjang sesi.
  final int maxArchivedToolResults;

  /// Cache-aware knob (R3, Hermes `clear_at_least`): kompresi dilewati bila
  /// estimasi penghematan di bawah nilai ini (token). Kompaksi marginal
  /// menulis ulang prefix prompt dan memutus provider prompt cache (biaya
  /// cached 0.1x) — penghematan kecil sering tidak sebanding. 0 = off.
  final int clearAtLeastTokens;

  /// Content-type knob (R4, TRC-style): nama tool yang hasilnya TIDAK pernah
  /// di-prune (mis. tool keputusan/persisten yang kontennya selalu relevan).
  final Set<String> excludeTools;

  /// Thrashing guard (R4): bila > 0, kompresi otomatis dilewati setelah
  /// [maxCompactionsPerWindow] kompresi dalam [thrashWindow] terakhir —
  /// mencegah siklus compact berulang yang memakan LLM call tanpa progres.
  /// Manual /compact (force) tidak dibatasi guard ini.
  final int maxCompactionsPerWindow;

  /// Jendela waktu thrashing guard. Default 5 menit (Claude Code pakai
  /// pola serupa untuk auto-compact thrashing guard).
  final Duration thrashWindow;

  /// Post-compact recovery (R6): jumlah maksimum path file yang di-re-inject
  /// ke akhir ringkasan setelah kompresi.
  final int recoveredPathLimit;

  /// Scaffolding kompresi aktif (R5, Active Context Compression): LLM tidak
  /// punya cost-awareness intrinsik — nudge sistem berkala setiap N tool
  /// call mengingatkan model menjaga konteks ramping (paper melaporkan
  /// 18–57% hemat pada tugas eksplorasi). 0 = off.
  final int nudgeAfterToolCalls;

  /// Timestamp kompresi terakhir (untuk thrashing guard). Dipangkas ke
  /// jendela [thrashWindow] setiap pemeriksaan agar tidak tumbuh.
  final List<DateTime> _compactionTimes = [];

  int _lastNudgedWindow = 0;
  int _lastNudgeToolCount = 0;

  /// Nudge scaffolding (R5): teks pengingat sistem bila [toolCallsSoFar]
  /// baru melewati kelipatan [nudgeAfterToolCalls] (sekali per jendela).
  /// Null bila knob off, belum mencapai ambang, atau jendela sudah dinudge.
  /// Reset otomatis saat counter per-turn dimulai dari nol lagi.
  String? consumeProgressNudge(int toolCallsSoFar) {
    if (nudgeAfterToolCalls <= 0) return null;
    if (toolCallsSoFar < _lastNudgeToolCount) {
      _lastNudgeToolCount = 0;
      _lastNudgedWindow = 0;
    }
    if (toolCallsSoFar < nudgeAfterToolCalls) return null;
    final window = toolCallsSoFar ~/ nudgeAfterToolCalls;
    if (window <= _lastNudgedWindow) return null;
    _lastNudgedWindow = window;
    _lastNudgeToolCount = toolCallsSoFar;
    return 'Catatan efisiensi: sudah $toolCallsSoFar tool call di turn ini. '
        'Sebelum melanjutkan, pastikan fakta, keputusan, dan path file '
        'penting tercatat ringkas; hindari membaca ulang file besar yang '
        'sama dan jaga konteks tetap ramping.';
  }

  /// Arsip in-memory konten asli hasil tool yang di-prune, dikunci dengan
  /// key stub. Baca lewat [recallToolResult]. LRU: entri terlama dibuang.
  final Map<String, String> _pruneArchive = {};
  int _pruneSeq = 0;

  /// Statistik prune terakhir (null bila belum ada yang dipangkas).
  ToolResultPruneStats? lastPrune;

  /// Konten asli hasil tool yang sudah di-prune, bila key masih berada di
  /// dalam arsip LRU. Null bila key tidak dikenal.
  String? recallToolResult(String key) => _pruneArchive[key];

  /// Key-key konten hasil tool yang masih berada di dalam arsip LRU.
  List<String> get archivedToolResultKeys =>
      List.unmodifiable(_pruneArchive.keys);

  /// Proactive tool-result prune (Hermes `turn_proactive_prune.py`, versi
  /// tanpa I/O): hasil tool berukuran besar — kecuali [keepLastToolResults]
  /// hasil terakhir yang masih panas — diganti stub pendek dan konten
  /// aslinya diarsipkan in-memory untuk recall. Deterministik, sinkron,
  /// dan tanpa jaringan; kontrak commit Hermes (hitung perubahan, jangan
  /// pernah membuang iterasi terakhir) dijaga lewat keep-last.
  AgentContext pruneToolResults(AgentContext ctx) {
    if (!enabled || !pruneToolResultsEnabled) return ctx;
    final watch = Stopwatch()..start();
    final messages = ctx.messages;
    final toolIndexes = <int>[
      for (var i = 0; i < messages.length; i++)
        if (messages[i].role == 'tool') i,
    ];
    // Kuota per tool (Batch B): entri eksplisit MENGGANTIKAN jendela global
    // untuk tool tersebut; tool tanpa entri mengikuti jendela global.
    final perToolRemaining = <String, int>{
      for (final e in keepLastPerTool.entries) e.key: e.value,
    };
    final hot = <int>{};
    // Jendela global hanya untuk nama tool tanpa entri per-tool.
    final globalTail = toolIndexes.length <= keepLastToolResults
        ? toolIndexes
        : toolIndexes.sublist(
            toolIndexes.length - keepLastToolResults,
          );
    for (final i in globalTail) {
      final name = messages[i].name;
      if (name == null || !perToolRemaining.containsKey(name)) hot.add(i);
    }
    // Jendela per tool: berjalan dari ekor, tiap nama dengan entri punya
    // kuota panas sendiri.
    for (final i in toolIndexes.reversed) {
      final name = messages[i].name;
      if (name == null || !perToolRemaining.containsKey(name)) continue;
      final remaining = perToolRemaining[name]!;
      if (remaining > 0) {
        hot.add(i);
        perToolRemaining[name] = remaining - 1;
      }
    }
    // Lantai keamanan (kontrak Hermes: iterasi terakhir tidak pernah
    // dibuang): hasil tool paling akhir selalu panas, meski kuota namanya 0.
    // Hanya aktif saat kuota per tool dipakai agar perilaku default
    // (keepLastPerTool kosong) tidak berubah dari sebelumnya.
    if (keepLastPerTool.isNotEmpty && toolIndexes.isNotEmpty) {
      hot.add(toolIndexes.last);
    }
    final cold = [
      for (final i in toolIndexes)
        if (!hot.contains(i)) i,
    ];
    if (cold.isEmpty) return ctx;
    // Content-type knob (R4): hasil tool yang di-exclude (mis. tool keputusan)
    // tetap panas — kontennya tidak pernah di-stub.
    final prunable = [
      for (final i in cold)
        if (!(messages[i].name != null && excludeTools.contains(messages[i].name)))
          i,
    ];
    if (prunable.isEmpty) return ctx;

    var prunedCount = 0;
    final prunedByTool = <String, int>{};
    final charsBefore = messages.fold<int>(0, (s, m) => s + m.content.length);
    final tokensBeforePrune = messages.fold<int>(0, (s, m) => s + TokenCounter.count(m.content));
    final next = List<ChatMessage>.from(messages);
    for (final i in prunable) {
      final m = next[i];
      if (m.content.length <= maxToolResultChars) continue;
      if (m.content.startsWith(_pruneStubPrefix)) continue;
      if (m.name != null) {
        prunedByTool[m.name!] = (prunedByTool[m.name!] ?? 0) + 1;
      }
      final key = 'prune-${_pruneSeq++}';
      _archivePruned(key, m.content);
      prunedCount++;
      next[i] = ChatMessage(
        role: 'tool',
        content:
            '$_pruneStubPrefix${m.name ?? 'tool'} ($key, '
            '${m.content.length} chars). Konten asli diarsipkan; '
            'minta recall bila diperlukan.',
        toolCallId: m.toolCallId,
        name: m.name,
      );
    }
    if (prunedCount == 0) return ctx;
    final charsAfter = next.fold<int>(0, (s, m) => s + m.content.length);
    final tokensAfterPrune = next.fold<int>(0, (s, m) => s + TokenCounter.count(m.content));
    final stats = ToolResultPruneStats(
      pruned: true,
      pruneCount: prunedCount,
      charsBefore: charsBefore,
      charsAfter: charsAfter,
      prunedByTool: Map.unmodifiable(prunedByTool),
    );
    lastPrune = stats;
    try {
      onCompactionEvent?.call(CompactionEvent(
        kind: 'prune_tool_results',
        trigger: 'turn_start_threshold',
        method: 'deterministic_prune',
        outcome: 'committed',
        tokensBefore: tokensBeforePrune,
        tokensAfter: tokensAfterPrune,
        messagesBefore: messages.length,
        messagesAfter: next.length,
        durationMs: watch.elapsedMilliseconds,
        ts: DateTime.now().toUtc(),
      ));
    } catch (_) {} // best-effort
    return AgentContext(
      messages: next,
      tools: ctx.tools,
      session: ctx.session,
      systemPrompt: ctx.systemPrompt,
      toolFilter: ctx.toolFilter,
    )..recentToolCalls.addAll(ctx.recentToolCalls);
  }

  static const _pruneStubPrefix = '[pruned] tool_result ';

  void _archivePruned(String key, String content) {
    _pruneArchive[key] = content;
    while (_pruneArchive.length > maxArchivedToolResults) {
      _pruneArchive.remove(_pruneArchive.keys.first);
    }
  }

  /// Pesan yang berasal dari kompresi ini tidak boleh dianggap aturan agar
  /// tidak menumpuk tak terhingga lintas putaran kompresi.
  static const _summaryPrefix = 'Ringkasan percakapan sebelumnya:';

  /// Penanda pesan aturan/keamanan yang dipertahankan verbatim saat
  /// kompresi. Pencocokan case-insensitive pada awal tiap baris.
  static const _ruleLinePrefixes = <String>{
    '[rule]',
    '[rules]',
    '[safety]',
    '[aturan]',
    'safety rules',
    'aturan keamanan',
    'aturan mutlak',
    'must never',
    'must always',
    'jangan pernah',
    'harus selalu',
    'dilarang keras',
    'never execute',
    'jangan pernah mengeksekusi',
  };

  /// True bila pesan ini adalah pesan aturan/keamanan yang tidak boleh
  /// dipangkas atau diringkas (harus dipertahankan verbatim). Output tool
  /// tidak pernah dianggap aturan — penanda di konten tool hanyalah data.
  static bool isRuleMessage(ChatMessage m) {
    if (m.role == 'tool') return false;
    if (m.role == 'system' && !m.content.startsWith(_summaryPrefix)) {
      return true;
    }
    for (final line in m.content.split('\n')) {
      final trimmed = line.trim().toLowerCase();
      for (final prefix in _ruleLinePrefixes) {
        if (trimmed.startsWith(prefix)) return true;
      }
    }
    return false;
  }

  /// Statistik kompresi terakhir (null bila belum ada yang dipangkas).
  CompactionStats? lastCompaction;

  Future<AgentContext> maybeCompact(
    AgentContext ctx, {
    LlmProvider? llmOverride,
    bool force = false,
    String trigger = 'turn_start_threshold',
  }) async {
    if (!enabled) return ctx;
    final estTokensBefore =
        ctx.messages.fold<int>(0, (s, m) => s + TokenCounter.count(m.content));
    // `force` (Hermes `conversation_compression_manual.py`): kompresi manual
    // /compact melewati ambang otomatis — user meminta, kompaksi jalan.
    if (!force && estTokensBefore < maxSoftTokens * thresholdRatio) return ctx;
    final watch = Stopwatch()..start();

    // Attempt /compact yang tidak menghasilkan rewrite → record `skipped`.
    void emitSkipped([String method = 'none']) {
      try {
        onCompactionEvent?.call(CompactionEvent(
          kind: 'summarize',
          trigger: force ? 'manual' : trigger,
          method: method,
          outcome: 'skipped',
          tokensBefore: estTokensBefore,
          tokensAfter: estTokensBefore,
          messagesBefore: ctx.messages.length,
          messagesAfter: ctx.messages.length,
          durationMs: watch.elapsedMilliseconds,
          ts: DateTime.now().toUtc(),
        ));
      } catch (_) {} // best-effort
    }

    // Thrashing guard (R4): terlalu banyak kompresi otomatis dalam jendela
    // waktu → lewati pass ini. Siklus compact berulang memakan LLM call
    // tanpa progres dan terus memutus prompt cache. Manual /compact tidak
    // dibatasi (user eksplisit meminta).
    if (!force && maxCompactionsPerWindow > 0) {
      final now = DateTime.now();
      _compactionTimes.removeWhere((t) => now.difference(t) > thrashWindow);
      if (_compactionTimes.length >= maxCompactionsPerWindow) {
        emitSkipped('thrashing_guard');
        return ctx;
      }
    }

    final messagesBefore = ctx.messages.length;

    // Type-aware retention (R2): pesan aturan/keamanan tidak pernah masuk
    // wilayah yang dipangkas. keepLastN hanya berlaku untuk pesan biasa.
    final trimmable = <ChatMessage>[];
    final rules = <ChatMessage>[];
    for (final m in ctx.messages) {
      final protected =
          isRuleMessage(m) || (preserve != null && preserve!(m));
      if (protected) {
        rules.add(m);
      } else {
        trimmable.add(m);
      }
    }
    var keepStart =
        trimmable.length <= keepLastN ? 0 : trimmable.length - keepLastN;
    // Reparasi batas potong: pesan pertama yang dipertahankan tidak boleh
    // pesan tool yatim (assistant pemanggilnya sudah masuk wilayah ringkasan)
    // — API OpenAI/Anthropic menolak transcript dengan tool result tanpa
    // tool_call asalnya. Mundurkan batas sampai induknya ikut disimpan.
    while (keepStart > 0 && trimmable[keepStart].role == 'tool') {
      keepStart--;
    }
    final keep = trimmable.sublist(keepStart);
    final dropped = trimmable.sublist(0, keepStart);
    if (dropped.isEmpty) {
      // Termasuk /compact manual pada history pendek: tidak ada yang bisa
      // dibuang — menambahkan ringkasan di atas salinan verbatim hanya
      // menduplikasi konten dan membengkakkan konteks.
      emitSkipped();
      return ctx;
    }

    final summarizer = llmOverride ?? llm;
    // Cache-aware knob (R3, Hermes `clear_at_least`): bila estimasi
    // penghematan di bawah [clearAtLeastTokens], lewati kompresi — kompaksi
    // marginal menulis ulang prefix prompt dan memutus provider prompt
    // cache, jadi penghematan kecil sering rugi secara ekonomi.
    if (clearAtLeastTokens > 0) {
      final summaryBudget = summarizer != null || summaryBackend != null
          ? 800
          : TokenCounter.count(_naiveSummary(dropped));
      final savings = _estTokens(dropped) - summaryBudget;
      if (savings < clearAtLeastTokens) {
        emitSkipped('clear_at_least');
        return ctx;
      }
    }

    // Sumber ringkasan hanya pesan yang benar-benar dibuang; pesan aturan
    // dipertahankan verbatim, bukan ditebak oleh peringkas.
    final summary = summaryBackend != null
        ? await _backendSummary(summaryBackend!, dropped)
        : summarizer != null
        ? await _llmSummary(summarizer, dropped)
        : _naiveSummary(dropped);
    final summaryMethod = summaryBackend != null
        ? 'recursive'
        : summarizer != null
        ? 'llm'
        : 'naive';
    // Post-compact recovery (R6): path file terbaru dari pesan yang dibuang
    // di-re-inject setelah ringkasan — paper menunjukkan task sering gagal
    // setelah kompresi karena path/file yang sedang dikerjakan hilang.
    final recoveredPaths = _recoverPaths(dropped);
    final summaryText = recoveredPaths.isEmpty
        ? summary
        : '$summary\nFile/path terakhir yang disentuh (dipulihkan otomatis): '
            '${recoveredPaths.join(', ')}';
    final retained = [...rules, ...keep];
    final estTokensAfter = TokenCounter.count(summaryText) + _estTokens(retained);

    final compacted = <ChatMessage>[
      ChatMessage(
        role: 'system',
        content: '$_summaryPrefix\n$summaryText',
      ),
      ...retained,
    ];

    final stats = CompactionStats(
      compacted: true,
      messagesBefore: messagesBefore,
      messagesAfter: compacted.length,
      estTokensBefore: estTokensBefore,
      estTokensAfter: estTokensAfter,
      usedLlm: summarizer != null,
      summary: summaryText,
      summaryMethod: summaryMethod,
      rulesRetained: rules.length,
      recoveredPaths: recoveredPaths,
    );
    lastCompaction = stats;
    _compactionTimes.add(DateTime.now());
    try {
      onCompaction?.call(stats);
    } catch (_) {} // best-effort
    try {
      onCompactionEvent?.call(CompactionEvent(
        kind: 'summarize',
        trigger: force ? 'manual' : trigger,
        method: summaryBackend != null
            ? 'recursive_summary'
            : summarizer != null
            ? 'llm_summary'
            : 'deterministic_fallback',
        outcome: 'committed',
        tokensBefore: estTokensBefore,
        tokensAfter: estTokensAfter,
        messagesBefore: messagesBefore,
        messagesAfter: compacted.length,
        durationMs: watch.elapsedMilliseconds,
        ts: DateTime.now().toUtc(),
      ));
    } catch (_) {} // best-effort

    return AgentContext(
      messages: compacted,
      tools: ctx.tools,
      session: ctx.session..summary = summaryText,
      systemPrompt: ctx.systemPrompt,
      toolFilter: ctx.toolFilter,
    )..recentToolCalls.addAll(ctx.recentToolCalls);
  }

  Future<String> _backendSummary(
    CompactorSummaryBackend backend,
    List<ChatMessage> messages,
  ) async {
    try {
      final out = (await backend(_backendTranscript(messages))).trim();
      return out.isEmpty ? _naiveSummary(messages) : out;
    } catch (_) {
      return _naiveSummary(messages);
    }
  }

  static String _backendTranscript(List<ChatMessage> messages) => messages
      .map((m) {
        final name = m.name == null ? '' : '(${m.name}) ';
        return '${m.role}: $name${m.content}';
      })
      .join('\n');

  Future<String> _llmSummary(
    LlmProvider summarizer,
    List<ChatMessage> messages,
  ) async {
    final transcript = _llmTranscript(messages);
    try {
      final req = ChatRequest(
        messages: [
          const ChatMessage(
            role: 'system',
            content:
                'Ringkas percakapan agent dalam bahasa Indonesia, maks 12 kalimat. '
                'Pertahankan fakta, keputusan, path file, dan hasil tool penting.',
          ),
          ChatMessage(role: 'user', content: transcript),
        ],
        stream: false,
        temperature: 0.2,
        maxTokens: 800,
      );
      final buf = StringBuffer();
      await for (final e in summarizer.chat(req)) {
        if (e is LlmTextDelta) buf.write(e.delta);
      }
      final out = buf.toString().trim();
      return out.isEmpty ? _naiveSummary(messages) : out;
    } catch (_) {
      return _naiveSummary(messages);
    }
  }

  /// Transkrip ringkas untuk LLM peringkas: konten pesan dibatasi per pesan
  /// (bukan 120/80 char seperti fallback naive), dan saat melewati budget
  /// total, pesan TERLAMA yang dibuang lebih dulu — keputusan/path di pesan
  /// baru paling relevan untuk keberlanjutan percakapan.
  static String _llmTranscript(List<ChatMessage> messages) {
    const perMessageCap = 4000;
    const totalBudget = 16000;
    var total = 0;
    final recentFirst = messages.reversed.toList();
    final kept = <String>[];
    for (final m in recentFirst) {
      if (total >= totalBudget) break;
      final cap = m.role == 'tool' ? perMessageCap ~/ 2 : perMessageCap;
      var content = m.content;
      if (content.length > cap) content = '${content.substring(0, cap)}…';
      final name = m.name == null ? '' : '(${m.name}) ';
      final part = '${m.role[0].toUpperCase()}${m.role.substring(1)}: '
          '$name$content';
      if (total + part.length > totalBudget && kept.isNotEmpty) break;
      total += part.length;
      kept.add(part);
    }
    return kept.reversed.join('\n');
  }

  int _estTokens(List<ChatMessage> messages) =>
      messages.fold<int>(0, (s, m) => s + TokenCounter.count(m.content));

  /// Pola path file/direktori untuk recovery (R6): absolut, relatif ber-folder,
  /// atau ~/ — cukup deterministic untuk heuristik re-inject, bukan parser
  /// lengkap.
  static final RegExp _pathPattern = RegExp(
    r'(?:[A-Za-z]:[\\/]|~/|\./)?[A-Za-z0-9._\-\\/]{2,}[/\\][A-Za-z0-9._\-]{1,}',
  );

  /// Ekstrak path file unik dari pesan yang dibuang, TERBARU lebih dulu
  /// (pesan akhir transkrip paling relevan untuk keberlanjutan task),
  /// dibatasi [recoveredPathLimit].
  List<String> _recoverPaths(List<ChatMessage> messages) {
    if (recoveredPathLimit <= 0) return const <String>[];
    final found = <String>[];
    for (final m in messages.reversed) {
      for (final match in _pathPattern.allMatches(m.content)) {
        final path = match.group(0)!;
        if (!found.contains(path)) found.add(path);
        if (found.length >= recoveredPathLimit) return found;
      }
    }
    return found;
  }

  String _naiveSummary(List<ChatMessage> messages) {
    final parts = <String>[];
    for (final m in messages) {
      if (m.role == 'user') {
        parts.add(
          'User: ${m.content.length > 120 ? '${m.content.substring(0, 120)}…' : m.content}',
        );
      } else if (m.role == 'assistant' && m.content.isNotEmpty) {
        parts.add(
          'Assistant: ${m.content.length > 120 ? '${m.content.substring(0, 120)}…' : m.content}',
        );
      } else if (m.role == 'tool') {
        final name = m.name ?? 'tool';
        parts.add(
          'Tool($name): ${m.content.length > 80 ? '${m.content.substring(0, 80)}…' : m.content}',
        );
      }
    }
    return parts.take(12).join('\n');
  }
}
