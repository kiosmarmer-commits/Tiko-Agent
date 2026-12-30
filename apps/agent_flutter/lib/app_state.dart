part of 'main.dart';

/// State utama aplikasi (shell, polling, aksi admin, dan dispatch
/// route) — diekstrak dari main.dart memakai pola part yang sama dengan
/// tiko_runtime agar file induk tetap mudah dirawat.

class _AgentAppState extends State<AgentApp> {
  /// docs/116: pesan error yang bisa ditindaklanjuti per kode API —
  /// menggantikan `e.toString()` teknis di semua loader halaman.
  String _describeApiError(Object e) => describeApiError(_locOf(context), e);

  late String baseUrl;
  late String token;
  late AppSettings settings = widget.initialSettings;
  late List<String> profileNames = widget.initialProfileNames;
  late AgentApiClient client;
  late AgentRepository repo;
  late ChatController chat;
  Timer? statusTimer;
  AdminEventFeed? eventFeed;
  bool _eventFeedStarted = false;
  AppRoute route = AppRoute.chat;
  bool mobileMoreOpen = false;
  String sessionKey = 'flutter:default';
  bool inspectorVisible = true;

  Map<String, dynamic>? status;
  Map<String, dynamic>? caps;
  CapabilitySnapshot? capabilitySnapshot;
  bool _onboardingShown = false;
  List<Map<String, dynamic>> doctor = [];
  List<SessionSummary> sessions = [];
  List<ApprovalSummary> approvals = [];

  /// Plan gate (P2, docs/26 §P2) — rencana menunggu/riwayat keputusan.
  List<Map<String, dynamic>> plans = [];
  List<RuntimeEvent> events = [];
  List<TaskItem> tasks = [];
  List<LogFileInfo> logFiles = [];
  List<SkillItem> skills = [];
  List<BotProfileItem> bots = [];
  Map<String, String> botBindings = {};
  ProvidersSnapshot? providerSnapshot;
  List<TtsProviderInfo>? ttsProviders;
  bool loadingTtsProviders = false;
  String? ttsProvidersError;
  PluginsToolsSnapshot? pluginSnapshot;
  ChannelsSnapshot? channelSnapshot;
  JobsSnapshot? jobsSnapshot;
  SecuritySnapshot? securitySnapshot;
  TlsStatus? tlsStatus;
  HooksSnapshot? hooksSnapshot;
  ToolHooksSnapshot? toolHooksSnapshot;
  Map<String, dynamic>? integrationsSnapshot;
  List<Map<String, dynamic>> integrationsFeeds = [];
  bool loadingIntegrations = false;
  String? integrationsError;
  Map<String, dynamic>? agentConfigSnapshot;
  bool loadingAgentConfig = false;
  String? agentConfigError;
  String? digestText;
  bool loadingDigest = false;
  String? digestError;
  AuditQueryResult? auditResult;
  Map<String, String> auditFilters = const {};
  int auditOffset = 0;
  Map<String, dynamic>? governanceSnapshot;
  bool governanceLoading = false;
  String? governanceError;
  ArtifactsListing? artifactsListing;
  Map<String, dynamic>? trainingStatus;
  bool loadingTraining = false;
  String? trainingError;
  String artifactsDir = '';
  ArtifactContent? artifactContent;
  ArtifactDiff? artifactDiff;
  bool loadingArtifacts = false;
  String? artifactsError;
  bool artifactPreviewShowDiff = false;
  RunsSnapshot? runsSnapshot;
  Map<String, dynamic>? agentRunsSnapshot;
  List<Map<String, dynamic>>? teamRunsSnapshot;
  List<Map<String, dynamic>>? missionSnapshot;
  bool missionLoading = false;
  String? missionError;
  Timer? _missionPoll;
  Timer? _swarmPoll;

  // GUI-P4: paritas runtime di GUI — riset, tim bot, ESTOP, insights.
  List<ResearchRunInfo>? researchSnapshot;
  bool researchLoading = false;
  String? researchError;
  List<TeamDoc>? teamsSnapshot;
  bool teamsLoading = false;
  String? teamsError;
  Map<String, dynamic>? swarmSnapshot;
  bool swarmLoading = false;
  String? swarmError;
  EstopSnapshot? estopSnapshot;
  bool estopLoading = false;
  String? estopError;
  Map<String, dynamic>? insightsReport;
  int insightsDays = 30;
  bool insightsLoading = false;
  String? insightsError;
  List<SurfaceCatalogInfo>? surfaceCatalogs;

  /// Papan misi (F21): kartu + autopilot + retention dimuat paralel.
  List<Map<String, dynamic>>? missionBoardCards;
  Map<String, dynamic>? missionBoardAutopilot;
  Map<String, dynamic>? missionBoardRetention;
  bool missionBoardLoading = false;
  String? missionBoardError;
  bool runsLoading = false;
  String? runsError;
  List<Map<String, dynamic>>? surfacesSnapshot;
  bool surfacesLoading = false;
  String? surfacesError;
  CuratedMemoryInfo? curatedMemoryInfo;
  LayersSnapshot? layersSnapshot;
  RagSourcesInfo? ragSources;
  bool memoryExplorerLoading = false;
  String? memoryExplorerError;
  bool auditLoading = false;
  String? auditError;
  List<MemoryFact> memories = [];
  final VoiceService voice = VoiceService();
  bool loadingAdmin = false;
  bool approvalsLoaded = false;
  bool adminRefreshInFlight = false;
  int adminRefreshGeneration = 0;
  String? adminError;

  @override
  void initState() {
    super.initState();
    baseUrl = widget.initialBaseUrl;
    token = widget.initialToken;
    client = AgentApiClient(baseUrl: baseUrl, token: token);
    repo = HttpAgentRepository(client);
    chat = ChatController(repo);
    // docs/84 — TTS GUI: coba daemon dulu (`POST /v1/voice/tts`), gagal /
    // voice off → fallback flutter_tts lokal (fail-soft di voice_service).
    voice.setDaemonSynthesizer((text) async {
      try {
        final result = await client.synthesizeTts(text);
        final audio = result?['audio_base64'];
        if (audio is! String || audio.isEmpty) return null;
        return base64Decode(audio);
      } catch (_) {
        return null;
      }
    });
    unawaited(_initDrafts());
    chat.checkOnline();
    statusTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      chat.checkOnline();
      if (route != AppRoute.chat && route != AppRoute.settings) {
        unawaited(refreshAdmin());
      }
    });
    unawaited(refreshAdmin());
  }

  /// Muat draft composer yang tersimpan (lintas restart) dan pasang store
  /// persistensi. Fail-soft: tanpa storage, draft tetap berjalan in-memory.
  Future<void> _initDrafts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final store = DraftStore(prefs);
      chat.drafts.addEntries(
        store.load().entries.map((e) => MapEntry(e.key, e.value)),
      );
      chat.draftStore = store;
      if (mounted) setState(() {});
    } catch (_) {
      // best-effort
    }
  }

  /// Live push WS (GUI-P2-06): event runtime memicu refresh admin segera
  /// (debounce 1s); polling 15s tetap sebagai fallback bila WS mati. Feed
  /// dimulai setelah refresh admin pertama sukses (daemon terhubung).
  void _startEventFeed() {
    eventFeed?.dispose();
    eventFeed = AdminEventFeed(
      events: repo.runtimeEvents,
      onEvent: (event) {
        // Feed instan: event WS langsung masuk daftar (reversal tampil di
        // EventsPage). Dedupe sederhana: skip bila event terakhir identik.
        final type = '${event['type'] ?? ''}';
        final at = '${event['at'] ?? ''}';
        if (type.isEmpty) return;
        final last = events.isEmpty ? null : events.last;
        if (last != null && last.type == type && last.at == at) return;
        if (!mounted) return;
        setState(() => events.add(RuntimeEvent(type: type, at: at)));
      },
      onRefresh: () async {
        if (route != AppRoute.chat && route != AppRoute.settings) {
          await refreshAdmin();
        }
      },
    )..start();
  }

  Future<void> refreshAdmin({bool force = false}) async {
    if (!mounted || (adminRefreshInFlight && !force)) return;
    final generation = ++adminRefreshGeneration;
    adminRefreshInFlight = true;
    setState(() {
      loadingAdmin = true;
      adminError = null;
    });
    try {
      // These independent GET requests run concurrently to reduce dashboard
      // latency. The in-flight guard prevents timer/manual refresh overlap.
      final results = await Future.wait<Object?>([
        repo.status(),
        repo.capabilities(),
        repo.doctor(),
        repo.sessions(),
        repo.approvals(),
        repo.events(),
        repo.tasks(),
        repo.logs(),
        repo.skills(),
        repo.bots(),
        repo.botBindings(),
        repo.providers(),
        repo.memories(),
        repo.pluginsTools(),
        repo.channels(),
        repo.jobs(),
        repo.security(),
        repo.hooks(),
        repo.toolHooks(),
        repo.plans(),
        client.fetchTlsStatus(),
      ]);
      if (!mounted || generation != adminRefreshGeneration) return;
      setState(() {
        status = results[0] as Map<String, dynamic>;
        caps = results[1] as Map<String, dynamic>;
        doctor = results[2] as List<Map<String, dynamic>>;
        sessions = results[3] as List<SessionSummary>;
        approvals = results[4] as List<ApprovalSummary>;
        approvalsLoaded = true;
        events = results[5] as List<RuntimeEvent>;
        tasks = results[6] as List<TaskItem>;
        logFiles = results[7] as List<LogFileInfo>;
        skills = results[8] as List<SkillItem>;
        bots = results[9] as List<BotProfileItem>;
        botBindings = results[10] as Map<String, String>;
        providerSnapshot = results[11] as ProvidersSnapshot;
        memories = results[12] as List<MemoryFact>;
        pluginSnapshot = results[13] as PluginsToolsSnapshot;
        channelSnapshot = results[14] as ChannelsSnapshot;
        jobsSnapshot = results[15] as JobsSnapshot;
        securitySnapshot = results[16] as SecuritySnapshot;
        hooksSnapshot = results[17] as HooksSnapshot;
        toolHooksSnapshot = results[18] as ToolHooksSnapshot;
        plans = results[19] as List<Map<String, dynamic>>;
        tlsStatus = TlsStatus.tryFromMap(
            results[20] as Map<String, dynamic>? ?? const <String, dynamic>{});
        capabilitySnapshot = CapabilitySnapshot.tryFromMap(caps);
      });
      _maybeShowOnboarding();
      if (!_eventFeedStarted) {
        _eventFeedStarted = true;
        _startEventFeed();
      }
    } catch (e) {
      if (mounted && generation == adminRefreshGeneration) {
        setState(() => adminError = _describeApiError(e));
      }
    } finally {
      if (generation == adminRefreshGeneration) {
        adminRefreshInFlight = false;
        if (mounted) setState(() => loadingAdmin = false);
      }
    }
  }

  /// GUI-P0 Integrations — status integrasi + watchlist feed.
  Future<void> _loadIntegrations() async {
    if (loadingIntegrations) return;
    setState(() {
      loadingIntegrations = true;
      integrationsError = null;
    });
    try {
      final integrations = await repo.integrations();
      final feeds = await repo.feeds();
      if (!mounted) return;
      setState(() {
        integrationsSnapshot = integrations;
        integrationsFeeds = feeds;
        loadingIntegrations = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        integrationsError = _describeApiError(e);
        loadingIntegrations = false;
      });
    }
  }

  /// Fase 56 fase B — snapshot + patch algoritma agent.
  Future<void> _loadAgentConfig() async {
    if (loadingAgentConfig) return;
    setState(() {
      loadingAgentConfig = true;
      agentConfigError = null;
    });
    try {
      final snapshot = await repo.agentConfig();
      if (!mounted) return;
      setState(() {
        agentConfigSnapshot = snapshot;
        loadingAgentConfig = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        agentConfigError = _describeApiError(e);
        loadingAgentConfig = false;
      });
    }
  }

  Future<void> _loadTtsProviders() async {
    if (loadingTtsProviders) return;
    setState(() {
      loadingTtsProviders = true;
      ttsProvidersError = null;
    });
    try {
      final providers = await repo.ttsProviders();
      if (!mounted) return;
      setState(() => ttsProviders = providers);
    } catch (e) {
      if (mounted) {
        setState(() {
          ttsProviders = const [];
          ttsProvidersError = _describeApiError(e);
        });
      }
    } finally {
      if (mounted) setState(() => loadingTtsProviders = false);
    }
  }

  /// GUI-P0 — digest harian deterministik (F5) untuk card dashboard.
  Future<void> _loadDigest() async {
    if (loadingDigest) return;
    setState(() {
      loadingDigest = true;
      digestError = null;
    });
    try {
      final res = await repo.digest();
      if (!mounted) return;
      setState(() {
        digestText = res['digest']?.toString();
        loadingDigest = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        digestError = _describeApiError(e);
        loadingDigest = false;
      });
    }
  }

  /// P0.3 (Fase F): wizard onboarding sekali per perangkat, setelah data
  /// kapabilitas pertama berhasil dimuat.
  void _maybeShowOnboarding() {
    if (_onboardingShown ||
        !mounted ||
        settings.onboardingDone ||
        capabilitySnapshot == null) {
      return;
    }
    _onboardingShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        maybeShowOnboardingWizard(
          context,
          onboardingDone: settings.onboardingDone,
          caps: capabilitySnapshot,
          onComplete: () =>
              _applySettings(settings.copyWith(onboardingDone: true)),
          onSetupProvider: (body) => _upsertProviderConfig(body, silent: true),
          onTestProvider: (body) => repo.testProviderConnection(body),
          onStartChat: (prompt) async {
            // UIUX-NEWUSER: CTA "Kirim pesan pertama" — prefill composer
            // dengan prompt intro lalu pindah ke route chat.
            chat.drafts[sessionKey] = prompt;
            chat.notifyDraftsChanged();
            if (route != AppRoute.chat) _selectRoute(AppRoute.chat);
          },
        ),
      );
    });
  }

  /// UIUX-NEWUSER: starter prompt kontekstual dari snapshot kapabilitas —
  /// mode demo tanpa key, grup web/browser, memory, dan schedule. Maksimal
  /// 3 chip; kosong bila snapshot belum ada (empty state tetap memakai
  /// starter bawaan).
  List<String> _contextualStarters(AppLocalizations loc) {
    final snapshot = capabilitySnapshot;
    if (snapshot == null) return const <String>[];
    final starters = <String>[];
    if (snapshot.defaultProviderMock) starters.add(loc.starterDemoNoKey);
    final groupIds = <String>[
      for (final group in snapshot.groups) group.id.toLowerCase(),
    ];
    final joined = groupIds.join(' ');
    if (joined.contains('browser') || joined.contains('web')) {
      starters.add(loc.starterWebPrompt);
    }
    if (joined.contains('memory')) starters.add(loc.starterMemoryPrompt);
    if (joined.contains('schedule') || joined.contains('cron')) {
      starters.add(loc.starterSchedulePrompt);
    }
    if (starters.isEmpty && groupIds.isNotEmpty) {
      starters.add(loc.starterCapabilitiesPrompt);
    }
    return starters.take(3).toList(growable: false);
  }

  /// Wizard provider (GUI-P0): load config snapshot (untuk katalog preset),
  /// tampilkan dialog, upsert via daemon, lalu refresh. Return null bila
  /// config tidak tersedia (daemon lama) — wizard tampil tanpa preset.
  Future<Map<String, dynamic>?> _upsertProviderConfig(
    Map<String, dynamic> body, {
    bool silent = false,
  }) async {
    try {
      final result = await repo.upsertProviderConfig(body);
      if (!silent) {
        unawaited(refreshAdmin(force: true));
      }
      return result;
    } catch (e) {
      if (mounted) {
        showStatusSnack(context, ok: false, message: '$e');
      }
      rethrow;
    }
  }

  Future<void> _queryAudit(
    Map<String, String> filters, {
    int offset = 0,
  }) async {
    setState(() {
      auditFilters = filters;
      auditOffset = offset;
      auditLoading = true;
      auditError = null;
    });
    try {
      final result = await repo.audit(
        tool: filters['tool'],
        session: filters['session'],
        risk: filters['risk'],
        verdict: filters['verdict'],
        taint: filters['taint'] == 'true' ? true : null,
        offset: offset,
      );
      if (!mounted) return;
      setState(() => auditResult = result);
    } catch (e) {
      if (mounted) setState(() => auditError = _describeApiError(e));
    } finally {
      if (mounted) setState(() => auditLoading = false);
    }
  }

  Future<void> _loadGovernance() async {
    if (governanceLoading) return;
    setState(() {
      governanceLoading = true;
      governanceError = null;
    });
    try {
      final snapshot = await repo.governanceSnapshot();
      if (!mounted) return;
      setState(() => governanceSnapshot = snapshot);
    } catch (e) {
      if (mounted) {
        setState(() => governanceError = _describeApiError(e));
      }
    } finally {
      if (mounted) setState(() => governanceLoading = false);
    }
  }

  Future<void> _loadArtifacts({String dir = ''}) async {
    setState(() {
      artifactsError = null;
      loadingArtifacts = true;
    });
    try {
      final listing = await repo.artifacts(dir: dir);
      if (!mounted) return;
      setState(() {
        artifactsListing = listing;
        artifactsDir = dir;
      });
    } catch (e) {
      if (mounted) setState(() => artifactsError = _describeApiError(e));
    } finally {
      if (mounted) setState(() => loadingArtifacts = false);
    }
  }

  /// Hermes S7: sesi chat aktif (untuk binding panel artifacts).
  SessionSummary? get _currentSession {
    for (final session in sessions) {
      if (session.id == sessionKey) return session;
    }
    return null;
  }

  /// Hermes S7: muat byte gambar (base64 inline) untuk thumbnail/preview.
  Future<List<int>?> _loadArtifactImage(String path) async {
    try {
      final content = await repo.artifactRead(path);
      if (!content.isImage || content.contentBase64.isEmpty) return null;
      return base64Decode(content.contentBase64);
    } catch (_) {
      return null;
    }
  }

  /// Hermes S7: unduh artifact — web via anchor, desktop ke Downloads/temp.
  Future<void> _downloadArtifact(String path) async {
    try {
      final file = await repo.artifactDownload(path);
      saveArtifactDownloaded(file.filename, Uint8List.fromList(file.bytes));
      if (!mounted) return;
      showStatusSnack(
        context,
        ok: true,
        duration: const Duration(seconds: 1),
        message: _locOf(context).fileDownloaded(file.filename),
      );
    } catch (error) {
      if (!mounted) return;
      showResultSnack(
        context,
        _locOf(context).downloadFileFailed('$error'),
        actionLabel: _locOf(context).retry,
        onAction: () => unawaited(_downloadArtifact(path)),
      );
    }
  }

  /// Hermes S7: publish/share artifact — salinan read-only di
  /// `.tiko/published/` milik runtime, pesan share bisa disalin.
  Future<void> _publishArtifact(String path) async {
    try {
      final published = await repo.artifactPublish(path, sessionId: sessionKey);
      final shareText =
          '${published['share_text'] ?? published['published_path'] ?? path}';
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(_locOf(context).artifactPublishedTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_locOf(context).artifactPublishedBody),
              const SizedBox(height: 8),
              SelectableText(
                '${published['published_path'] ?? path}',
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              key: const Key('btn-artifact-share-copy'),
              onPressed: () =>
                  Clipboard.setData(ClipboardData(text: shareText)),
              icon: const Icon(Icons.copy, size: 16),
              label: Text(_locOf(context).copyShareMessage),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(_locOf(context).close),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      showResultSnack(
        context,
        _locOf(context).publishFailed('$error'),
        actionLabel: _locOf(context).retry,
        onAction: () => unawaited(_publishArtifact(path)),
      );
    }
  }

  Future<void> _publishPublicAsset(String path) async {
    final mime = assetMimeForName(path);
    if (mime == null) {
      if (!mounted) return;
      showStatusSnack(
        context,
        ok: false,
        message: _locOf(context).artifactAssetMimeUnsupported(path),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_locOf(context).artifactPublishAsset),
        content: Text(
          _locOf(context).artifactAssetPublishConfirm(path),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_locOf(context).cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_locOf(context).artifactPublishAsset),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final file = await repo.artifactDownload(path);
      if (!mounted) return;
      final published = await repo.uploadAsset(
        file.bytes,
        mime,
        filename: file.filename,
      );
      final url = published['url'];
      if (url is! String || url.isEmpty) {
        throw StateError('asset upload response missing url');
      }
      if (!mounted) return;
      showStatusSnack(
        context,
        ok: true,
        duration: const Duration(seconds: 4),
        message: _locOf(context).artifactAssetPublished(url),
      );
    } catch (error) {
      if (!mounted) return;
      showResultSnack(
        context,
        _locOf(context).publishFailed('$error'),
        actionLabel: _locOf(context).retry,
        onAction: () => unawaited(_publishPublicAsset(path)),
      );
    }
  }

  Future<void> _openArtifact(String path, {bool showDiff = false}) async {
    if (path.isEmpty) {
      setState(() {
        artifactContent = null;
        artifactDiff = null;
      });
      return;
    }
    setState(() {
      artifactsError = null;
      loadingArtifacts = true;
      artifactPreviewShowDiff = showDiff;
    });
    try {
      final content = await repo.artifactRead(path);
      if (!mounted) return;
      setState(() => artifactContent = content);
      if (content.bakExists) {
        final diff = await repo.artifactDiff(path);
        if (!mounted) return;
        setState(() => artifactDiff = diff);
      } else {
        setState(() => artifactDiff = null);
      }
    } catch (e) {
      if (mounted) setState(() => artifactsError = _describeApiError(e));
    } finally {
      if (mounted) setState(() => loadingArtifacts = false);
    }
  }

  /// C3 Chat-UX: tombol "Diff" pada kartu file chat — buka file di panel
  /// dengan tampilan diff langsung (bila `.bak` ada), kalau tidak preview.
  Future<void> _openArtifactDiff(String path) async {
    if (path.isEmpty) return;
    await _openArtifact(path, showDiff: true);
  }

  /// Memory Explorer (GUI-P1-12): kurasi + lapisan + RAG dimuat paralel.
  Future<void> _loadMemoryExplorer() async {
    setState(() {
      memoryExplorerLoading = true;
      memoryExplorerError = null;
    });
    try {
      final results = await Future.wait<Object?>([
        repo.curatedMemory(),
        repo.layered(),
        repo.ragSources(),
      ]);
      if (!mounted) return;
      setState(() {
        curatedMemoryInfo = results[0] as CuratedMemoryInfo;
        layersSnapshot = results[1] as LayersSnapshot;
        ragSources = results[2] as RagSourcesInfo;
      });
    } catch (e) {
      if (mounted) setState(() => memoryExplorerError = _describeApiError(e));
    } finally {
      if (mounted) setState(() => memoryExplorerLoading = false);
    }
  }

  Future<String?> _saveCurated(String file, String text) async {
    try {
      final info = await repo.setCuratedMemory(file: file, text: text);
      if (!mounted) return null;
      setState(() => curatedMemoryInfo = info);
      return null;
    } catch (e) {
      return _describeApiError(e);
    }
  }

  Future<String?> _addLayerEntry(Map<String, dynamic> body) async {
    try {
      await repo.addLayerEntry(body);
      await _loadMemoryExplorer();
      return null;
    } catch (e) {
      return _describeApiError(e);
    }
  }

  Future<String?> _deleteLayerEntry(String id) async {
    final loc = _locOf(context);
    try {
      final ok = await repo.deleteLayerEntry(id);
      if (!ok) {
        return loc.layerEntryDeleteFailed;
      }
      await _loadMemoryExplorer();
      return null;
    } catch (e) {
      return _describeApiError(e);
    }
  }

  /// Training pipeline AI lokal (T0–T5, docs/21): status consent + config.
  Future<void> _loadTraining() async {
    setState(() {
      loadingTraining = true;
      trainingError = null;
    });
    try {
      final snapshot = await repo.trainingStatus();
      if (!mounted) return;
      setState(() => trainingStatus = snapshot);
    } catch (e) {
      if (mounted) setState(() => trainingError = _describeApiError(e));
    } finally {
      if (mounted) setState(() => loadingTraining = false);
    }
  }

  Future<void> _setTrainingConsent(String action, String scope) async {
    await repo.setTrainingConsent(action, scope);
    await _loadTraining();
  }

  Future<void> _loadRuns() async {
    setState(() {
      runsLoading = true;
      runsError = null;
    });
    try {
      final snapshot = await repo.runInspector();
      if (!mounted) return;
      setState(() => runsSnapshot = snapshot);
      try {
        final agentSnapshot = await repo.agentRuns();
        if (mounted) setState(() => agentRunsSnapshot = agentSnapshot);
      } catch (_) {} // best-effort
    } catch (e) {
      if (mounted) setState(() => runsError = _describeApiError(e));
    } finally {
      if (mounted) setState(() => runsLoading = false);
    }
  }

  Future<void> _resumeAgentRun(String id) async {
    try {
      await repo.resumeAgentRun(id);
      await _loadRuns();
    } catch (e) {
      if (mounted) setState(() => runsError = _describeApiError(e));
    }
  }

  Future<void> _replayAgentRun(String id) async {
    try {
      await repo.replayAgentRun(id);
      await _loadRuns();
    } catch (e) {
      if (mounted) setState(() => runsError = _describeApiError(e));
    }
  }

  /// E5 — DAG run team: gagal muat tidak ikut menandai halaman Runs gagal;
  /// bagian run tim hanya sembunyi (best-effort).
  Future<void> _loadTeamRuns() async {
    try {
      final reports = await repo.teamRuns();
      if (!mounted) return;
      setState(() => teamRunsSnapshot = reports);
    } catch (_) {} // best-effort
  }

  /// Mission Control (swarm mode): muat snapshot live run tim + polling
  /// ringan selama halaman aktif (best-effort; error tampil sebagai banner).
  Future<void> _loadMissionRuns() async {
    setState(() {
      missionLoading = true;
      missionError = null;
    });
    try {
      final runs = await repo.teamLiveRuns();
      if (!mounted) return;
      setState(() => missionSnapshot = runs);
    } catch (e) {
      if (mounted) setState(() => missionError = _describeApiError(e));
    } finally {
      if (mounted) setState(() => missionLoading = false);
    }
  }

  Future<bool> _cancelMissionRun(String runId) async {
    try {
      return await repo.cancelTeamRun(runId);
    } catch (_) {
      return false;
    }
  }

  Future<void> _loadResearchRuns() async {
    setState(() {
      researchLoading = true;
      researchError = null;
    });
    try {
      final runs = await repo.researchRuns();
      if (!mounted) return;
      setState(() => researchSnapshot = runs);
    } catch (e) {
      if (mounted) setState(() => researchError = _describeApiError(e));
    } finally {
      if (mounted) setState(() => researchLoading = false);
    }
  }

  Future<void> _startResearch(Map<String, dynamic> body) async {
    final loc = _locOf(context);
    try {
      final result = await repo.startResearch(body);
      if (!mounted) return;
      showStatusSnack(
        context,
        ok: true,
        message: loc.researchStarted('${result['run_id'] ?? ''}'),
      );
    } catch (e) {
      if (!mounted) return;
      showResultSnack(
        context,
        loc.researchStartFailed('$e'),
        actionLabel: loc.retry,
        onAction: () => unawaited(_startResearch(body)),
      );
    }
    await _loadResearchRuns();
  }

  Future<void> _loadTeams() async {
    setState(() {
      teamsLoading = true;
      teamsError = null;
    });
    try {
      final teams = await repo.teams();
      if (!mounted) return;
      setState(() => teamsSnapshot = teams);
    } catch (e) {
      if (mounted) setState(() => teamsError = _describeApiError(e));
    } finally {
      if (mounted) setState(() => teamsLoading = false);
    }
  }

  Future<void> _loadSwarmSnapshot() async {
    setState(() {
      swarmLoading = true;
      swarmError = null;
    });
    try {
      final snapshot = await repo.fetchSwarmSnapshot();
      if (!mounted) return;
      setState(() => swarmSnapshot = snapshot);
    } catch (e) {
      if (mounted) setState(() => swarmError = _describeApiError(e));
    } finally {
      if (mounted) setState(() => swarmLoading = false);
    }
  }

  Future<void> _installMcpFromMarketplace(Map<String, dynamic> body) async {
    await repo.upsertMcpServer(body);
  }

  Future<void> _createTeam(Map<String, dynamic> body) async {
    final loc = _locOf(context);
    try {
      final doc = await repo.createTeam(body);
      if (!mounted) return;
      showStatusSnack(
        context,
        ok: doc != null,
        message: doc == null
            ? loc.teamsSaveFailed('${body['id'] ?? ''}')
            : loc.teamsSaved(doc.id),
      );
    } catch (e) {
      if (!mounted) return;
      showResultSnack(
        context,
        loc.teamsSaveFailed('$e'),
        actionLabel: loc.retry,
        onAction: () => unawaited(_createTeam(body)),
      );
    }
    await _loadTeams();
  }

  Future<void> _updateTeam(String id, Map<String, dynamic> body) async {
    final loc = _locOf(context);
    try {
      final doc = await repo.updateTeam(id, body);
      if (!mounted) return;
      showStatusSnack(
        context,
        ok: doc != null,
        message: doc == null ? loc.teamsSaveFailed(id) : loc.teamsSaved(id),
      );
    } catch (e) {
      if (!mounted) return;
      showResultSnack(
        context,
        loc.teamsSaveFailed('$e'),
        actionLabel: loc.retry,
        onAction: () => unawaited(_updateTeam(id, body)),
      );
    }
    await _loadTeams();
  }

  Future<bool> _deleteTeam(String id) async {
    final deleted = await repo.deleteTeam(id);
    await _loadTeams();
    return deleted;
  }

  Future<void> _startTeamRun(Map<String, dynamic> body) async {
    final loc = _locOf(context);
    try {
      final result = await repo.startTeamRun(body);
      if (!mounted) return;
      showStatusSnack(
        context,
        ok: true,
        message: loc.teamsRunStarted('${result['run_id'] ?? ''}'),
      );
    } catch (e) {
      if (!mounted) return;
      showStatusSnack(context, ok: false, message: loc.teamsRunFailed('$e'));
    }
    await _loadTeams();
  }

  Future<void> _loadEstop() async {
    setState(() {
      estopLoading = true;
      estopError = null;
    });
    try {
      final snapshot = await repo.estop();
      if (!mounted) return;
      setState(() => estopSnapshot = snapshot);
    } catch (e) {
      if (mounted) setState(() => estopError = _describeApiError(e));
    } finally {
      if (mounted) setState(() => estopLoading = false);
    }
  }

  Future<bool> _setEstop(bool engaged, String? reason) async {
    try {
      final snapshot = await repo.setEstop(engaged, reason: reason);
      if (mounted) setState(() => estopSnapshot = snapshot);
      return snapshot.engaged == engaged;
    } catch (_) {
      return false;
    } finally {
      await _loadEstop();
    }
  }

  Future<void> _loadInsights({int? days}) async {
    final effectiveDays = days ?? insightsDays;
    setState(() {
      insightsLoading = true;
      insightsError = null;
      if (days != null) insightsDays = days;
    });
    try {
      final report = await repo.insights(days: effectiveDays);
      if (!mounted) return;
      setState(() => insightsReport = report);
    } catch (e) {
      if (mounted) setState(() => insightsError = _describeApiError(e));
    } finally {
      if (mounted) setState(() => insightsLoading = false);
    }
  }

  Future<void> _loadSurfaceCatalogs() async {
    try {
      final catalogs = await repo.surfaceCatalogs();
      if (!mounted) return;
      setState(() => surfaceCatalogs = catalogs);
    } catch (_) {
      // 501 daemon lama — seksi katalog dibiarkan tidak tampil.
    }
  }

  Future<void> _compactSession(String id) async {
    final loc = _locOf(context);
    try {
      final result = await repo.compactSession(id);
      if (!mounted) return;
      showStatusSnack(
        context,
        ok: result['ok'] == true,
        message: result['ok'] == true
            ? loc.compactSessionDone('${result['message'] ?? ''}')
            : loc.compactSessionFailed('${result['error'] ?? ''}'),
      );
    } catch (e) {
      if (!mounted) return;
      showStatusSnack(
        context,
        ok: false,
        message: loc.compactSessionFailed('$e'),
      );
    }
  }

  void _startMissionPolling() {
    _missionPoll ??= Timer.periodic(
      const Duration(seconds: 4),
      (_) => _loadMissionRuns(),
    );
  }

  void _stopMissionPolling() {
    _missionPoll?.cancel();
    _missionPoll = null;
  }

  /// Papan swarm live (docs/48): polling snapshot 3s saat route terbuka —
  /// progres fine-grained per-node (`current_tool`) tampil tanpa refresh
  /// manual. Konsisten pola polling Mission Control.
  void _startSwarmPolling() {
    _swarmPoll ??= Timer.periodic(
      const Duration(seconds: 3),
      (_) => _loadSwarmSnapshot(),
    );
  }

  void _stopSwarmPolling() {
    _swarmPoll?.cancel();
    _swarmPoll = null;
  }

  /// Papan misi (F21): muat kartu, autopilot, retensi — autopilot/retensi
  /// best-effort (501 daemon lama dibiarkan null, tampil jujur di UI).
  Future<void> _loadMissionBoard() async {
    setState(() {
      missionBoardLoading = true;
      missionBoardError = null;
    });
    try {
      final cardsFuture = repo.missionCards();
      final autopilotFuture = repo.missionAutopilot().catchError(
        (_) => <String, dynamic>{},
      );
      final retentionFuture = repo.missionRetention().catchError(
        (_) => <String, dynamic>{},
      );
      final cards = await cardsFuture;
      final autopilot = await autopilotFuture;
      final retention = await retentionFuture;
      if (!mounted) return;
      setState(() {
        missionBoardCards = cards;
        missionBoardAutopilot = autopilot.isEmpty ? null : autopilot;
        missionBoardRetention = retention.isEmpty ? null : retention;
      });
    } catch (e) {
      if (mounted) setState(() => missionBoardError = _describeApiError(e));
    } finally {
      if (mounted) setState(() => missionBoardLoading = false);
    }
  }

  Future<bool> _missionBoardScan() async {
    try {
      final report = await repo.missionScan();
      return report['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _missionBoardExecute(String cardId) async {
    try {
      return await repo.missionExecute(cardId: cardId);
    } catch (_) {
      return false;
    }
  }

  Future<bool> _missionBoardPauseResume(bool pause) async {
    try {
      return await repo.setMissionAutopilotPaused(pause);
    } catch (_) {
      return false;
    }
  }

  Future<bool> _missionBoardRetentionReset(String? key) async {
    try {
      return await repo.missionRetentionReset(key: key);
    } catch (_) {
      return false;
    }
  }

  Future<void> _loadSurfaces() async {
    setState(() {
      surfacesLoading = true;
      surfacesError = null;
    });
    try {
      final list = await repo.surfaces();
      if (!mounted) return;
      setState(() => surfacesSnapshot = list);
    } catch (e) {
      if (mounted) setState(() => surfacesError = _describeApiError(e));
    } finally {
      if (mounted) setState(() => surfacesLoading = false);
    }
  }

  /// Hermes S8: rute halaman yang memuat seksi surface A2UI dinamis.
  static const Set<AppRoute> _a2uiSurfaceRoutes = {
    AppRoute.surfaces,
    AppRoute.tasks,
    AppRoute.bots,
    AppRoute.automations,
    AppRoute.runs,
    AppRoute.mission,
    AppRoute.skills,
    AppRoute.security,
  };

  /// Hermes S8: seksi surface dinamis untuk halaman statik `target`.
  /// Konvensi surfaceId `page.<target>.` (agent_core, system prompt addon).
  Widget _a2uiSection(String target) => A2uiPageSurfaceSection(
    target: target,
    surfaces: surfacesSnapshot,
    online: chat.online,
    onRefresh: _loadSurfaces,
    onOpenManager: () => _selectRoute(AppRoute.surfaces),
    onLoadSurface: repo.surface,
    onAction: (surfaceId, actionName, payload, sessionKey) => unawaited(
      _submitPageSurfaceAction(surfaceId, actionName, payload, sessionKey),
    ),
    onDelete: (surfaceId) async {
      final deleted = await repo.deleteSurface(surfaceId);
      await _loadSurfaces();
      return deleted;
    },
  );

  /// Hermes S8: aksi surface dari halaman GUI tetap melalui pipeline
  /// anti-replay host (`POST /v1/ui/actions`), sama seperti di chat.
  Future<void> _submitPageSurfaceAction(
    String surfaceId,
    String actionName,
    Map<String, dynamic> payload,
    String sessionKey,
  ) async {
    try {
      final reply = await repo.submitUiAction(
        sessionKey,
        actionName,
        payload,
        surfaceId: surfaceId,
      );
      if (!mounted) return;
      final preview = reply.isEmpty
          ? ''
          : ' — ${reply.length > 120 ? '${reply.substring(0, 120)}…' : reply}';
      showStatusSnack(
        context,
        ok: true,
        message: _locOf(context).actionSent(actionName, preview),
      );
      await _loadSurfaces();
    } catch (e) {
      if (!mounted) return;
      showStatusSnack(
        context,
        ok: false,
        message: _locOf(context).surfaceActionFailed('$e'),
      );
    }
  }

  Future<void> updateConnection({
    required String base,
    required String tok,
  }) async {
    final validation = validateApiBase(base);
    if (validation.error == ApiBaseUrlError.invalid) {
      throw ArgumentError('API base URL tidak valid');
    }
    if (validation.error == ApiBaseUrlError.insecure) {
      throw ArgumentError(
        'HTTP non-loopback ditolak; gunakan HTTPS untuk daemon remote',
      );
    }
    setState(() {
      baseUrl = base;
      token = tok;
      client.baseUrl = base;
      client.token = tok;
    });
    // Kredensial berubah — buang feed lama; refresh penuh akan memulai ulang
    // feed WS dengan kredensial baru bila daemon terhubung.
    eventFeed?.dispose();
    _eventFeedStarted = false;
    await chat.checkOnline();
    await refreshAdmin(force: true);
  }

  Future<void> _applySettings(AppSettings next) async {
    final multiPaneTurnedOn = next.multiPane && !settings.multiPane;
    setState(() => settings = next);
    await next.save();
    // GUI-P2-03: saat multi-pane baru diaktifkan di route chat, muat data
    // inspector agar pane tidak kosong.
    if (multiPaneTurnedOn && route == AppRoute.chat && runsSnapshot == null) {
      unawaited(_loadRuns());
    }
  }

  void _toggleInspector() {
    setState(() => inspectorVisible = !inspectorVisible);
    if (inspectorVisible && runsSnapshot == null) {
      unawaited(_loadRuns());
    }
  }

  /// Buka halaman session history via shortcut Ctrl/Cmd+H.
  void _openSessionHistory() {
    setState(() {
      route = AppRoute.sessions;
      adminError = null;
    });
  }

  /// Pindah ke session sebelumnya/berikutnya pada daftar session
  /// (Ctrl/Cmd+Alt+ArrowUp/Down), wrap-around seperti tab switcher.
  void _cycleSession(int delta) {
    if (sessions.length < 2) return;
    final idx = sessions.indexWhere((session) => session.id == sessionKey);
    final base = idx < 0
        ? (delta < 0 ? sessions.length - 1 : 0)
        : (idx + delta + sessions.length) % sessions.length;
    _openSessionFromPane(sessions[base].id);
  }

  /// Esc global: tutup pratinjau artifact, lalu inspector. Fokus di dalam
  /// dialog berada di luar subtree GlobalShortcuts sehingga Esc dialog
  /// tetap bekerja normal.
  void _globalEscape() {
    if (artifactContent != null) {
      _openArtifact('');
      return;
    }
    if (inspectorVisible) _toggleInspector();
  }

  void _openSessionFromPane(String id) {
    // Sourcery: tolak pemilihan sebelum mengubah sessionKey saat turn
    // aktif, dan cegah fetch sesi yang tumpang-tindih.
    if (chat.busy || id == sessionKey) return;
    setState(() {
      sessionKey = id;
      adminError = null;
      route = AppRoute.chat;
    });
    unawaited(chat.openSession(id));
  }

  /// Sesi chat baru (GUI-P3): sesi dibuat implisit saat pesan pertama
  /// dikirim dengan id baru, meniru pola "New chat" pada agen AI umum.
  void _newChatSession() {
    // Sourcery: jangan clearChat saat turn masih streaming — aiIndex di
    // ChatController akan menunjuk pesan yang sudah terhapus.
    if (chat.busy) return;
    final id =
        'flutter:chat-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
    setState(() {
      sessionKey = id;
      adminError = null;
      route = AppRoute.chat;
    });
    chat.clearChat();
    unawaited(refreshAdmin(force: true));
  }

  /// Pemilih model/provider per-sesi (GUI-P3) di header chat, parity
  /// Hermes `/model`: provider harus terkonfigurasi; bila endpoint
  /// `/v1/providers/<id>/models` mengembalikan daftar model (discovery
  /// live, cache 15 menit), user memilih model spesifik; bila discovery
  /// tidak tersedia (fail-open) lanjut dengan model default provider.
  Future<void> _selectChatProvider(String providerId) async {
    try {
      List<String> models = const [];
      try {
        models = await repo.providerModels(providerId);
      } catch (_) {
        models = const [];
      }
      String? model;
      if (models.isNotEmpty && mounted) {
        model = await showModalBottomSheet<String>(
          context: context,
          showDragHandle: true,
          builder: (sheetContext) => SafeArea(
            // ListView.builder: daftar model bisa ratusan entri (discovery
            // live) — hanya baris terlihat yang di-build.
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: models.length + 1,
              itemBuilder: (sheetContext, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Text(
                      _locOf(context).modelAvailableTitle(providerId),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                }
                final m = models[index - 1];
                return ListTile(
                  key: Key('opt-chat-model-$m'),
                  dense: true,
                  title: Text(m, style: const TextStyle(fontSize: 13)),
                  onTap: () => Navigator.pop(sheetContext, m),
                );
              },
            ),
          ),
        );
        if (model == null) return;
      }
      if (!mounted) return;
      final ok = await repo.setSessionProvider(
        sessionKey,
        providerId,
        model: model,
      );
      if (!ok && mounted) {
        setState(
          () => adminError = _locOf(context).providerNotFound(providerId),
        );
        return;
      }
      if (mounted) setState(() => adminError = null);
      await refreshAdmin(force: true);
    } catch (error) {
      if (mounted) {
        setState(
          () => adminError = _locOf(context).providerSwitchFailed('$error'),
        );
      }
    }
  }

  Future<bool> _sendSkillFeedback(String slug, bool positive) async {
    final ok = await repo.skillFeedback(slug, positive);
    if (ok) {
      if (mounted) setState(() => adminError = null);
      unawaited(refreshAdmin());
    }
    return ok;
  }

  /// R4: edit izin tools skill dari detail sheet; sukses diikuti refresh.
  Future<bool> _updateSkillTools(String slug, List<String> tools) async {
    final ok = await repo.updateSkillTools(slug, tools);
    if (ok) {
      if (mounted) setState(() => adminError = null);
      unawaited(refreshAdmin());
    }
    return ok;
  }

  Future<void> _mutateBots(Future<void> Function() action) async {
    await action();
    if (mounted) setState(() => adminError = null);
    unawaited(refreshAdmin(force: true));
  }

  /// Hooks CRUD (SETTINGS-HOOKS): mutasi diikuti refresh admin agar aturan
  /// live + statistik di UI sinkron dengan daemon.
  Future<void> _mutateHooks(Future<void> Function() action) async {
    await action();
    unawaited(refreshAdmin(force: true));
  }

  @override
  void dispose() {
    _stopMissionPolling();
    _stopSwarmPolling();
    statusTimer?.cancel();
    eventFeed?.dispose();
    chat.dispose();
    unawaited(voice.stopSpeaking());
    voice.dispose();
    client.close();
    super.dispose();
  }

  /// Command palette global (GUI-P2-02): navigasi ke semua route + aksi
  /// refresh — di-trigger Ctrl+K / Ctrl+P via [PaletteShortcut].
  void _openCommandPalette() {
    final actions = [
      for (final entry in visibleRoutes(advanced: settings.advancedMode))
        PaletteAction(
          routeLabel(_locOf(context), entry.route),
          () => _selectRoute(entry.route),
          hint: _locOf(
            context,
          ).openPageHint(routeLabel(_locOf(context), entry.route)),
        ),
      PaletteAction(
        _locOf(context).shortcutOpenCheatSheet,
        () => showShortcutCheatSheet(context),
        hint: 'Shift+/',
      ),
      PaletteAction(
        _locOf(context).reloadAdminData,
        () => refreshAdmin(force: true),
        hint: _locOf(context).reloadAdminHint,
      ),
      // UIUX-41: Studio UI (galeri token & komponen) + toggle density
      // agar power-user bisa mengubah kepadatan tampilan tanpa keluar
      // dari keyboard (Ctrl/Cmd+K).
      PaletteAction(
        _locOf(context).uiuxStudioOpen,
        _openStudio,
        hint: _locOf(context).uiuxStudioSubtitle,
      ),
      PaletteAction(
        '${_locOf(context).uiuxDensityTitle}: '
            '${settings.uiDensity == TikoUiDensity.compact ? _locOf(context).uiuxDensityCompact : _locOf(context).uiuxDensityComfortable}',
        () => unawaited(
          _applySettings(
            settings.copyWith(
              uiDensity: settings.uiDensity == TikoUiDensity.compact
                  ? TikoUiDensity.comfortable
                  : TikoUiDensity.compact,
            ),
          ),
        ),
      ),
    ];
    if (!mounted) return;
    showCommandPalette(context, actions);
  }

  /// UIUX-41: buka Studio UI — galeri token tema & komponen + pengaturan
  /// kepadatan tampilan (density) yang langsung tersimpan via settings.
  void _openStudio() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ComponentGalleryPage(
          density: settings.uiDensity,
          onDensityChanged: (d) => unawaited(
            _applySettings(settings.copyWith(uiDensity: d)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide =
        MediaQuery.sizeOf(context).width >= TikoTheme.desktopBreakpoint;
    final routes = visibleRoutes(advanced: settings.advancedMode);
    return MaterialApp(
      title: 'Tiko',
      debugShowCheckedModeBanner: false,
      locale: Locale(settings.language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: TikoTheme.theme(
        Brightness.light,
        settings.accent,
        highContrast: settings.highContrast,
      ),
      darkTheme: TikoTheme.theme(
        Brightness.dark,
        settings.accent,
        highContrast: settings.highContrast,
      ),
      themeMode: settings.themeMode,
      scrollBehavior: const TikoScrollBehavior(),
      builder: (context, child) {
        final loc = _locOf(context);
        chat.labels = _chatLabels(loc);
        return StatusLabelsScope(
          labels: StatusLabels(
            loading: loc.loadingLabel,
            retry: loc.retryLabel,
            errorPrefix: loc.errorPrefix,
          ),
          child: TikoWidgetLabelsScope(
            labels: TikoWidgetLabels(sendButton: loc.sendButton),
            child: MarkdownLinkScope(
              onOpenLink: (uri) => unawaited(openExternalLink(context, uri)),
              // UIUX-41: density compact memperkecil visualDensity + tap
              // target secara global (comfortable = default, render lama).
              child: Theme(
                data: Theme.of(context).copyWith(
                  visualDensity:
                      settings.uiDensity == TikoUiDensity.compact
                          ? VisualDensity.compact
                          : VisualDensity.standard,
                  materialTapTargetSize:
                      settings.uiDensity == TikoUiDensity.compact
                          ? MaterialTapTargetSize.shrinkWrap
                          : MaterialTapTargetSize.padded,
                  // UI-UX (docs/108): splash beranimasi (InkSparkle) tidak
                  // otomatis hormat reduce motion — ganti NoSplash saat
                  // preferensi gerak minimal aktif (highlight tetap ada).
                  splashFactory: tikoSplashFor(
                    MediaQuery.of(context).disableAnimations ||
                        WidgetsBinding
                            .instance
                            .platformDispatcher
                            .accessibilityFeatures
                            .reduceMotion,
                  ),
                ),
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(settings.textScale),
                    highContrast: settings.highContrast,
                  ),
                  child: child ?? const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        );
      },
      home: GlobalShortcuts(
        onPalette: _openCommandPalette,
        onNewChat: _newChatSession,
        onOpenHistory: _openSessionHistory,
        onPreviousSession: () => _cycleSession(-1),
        onNextSession: () => _cycleSession(1),
        onEscape: _globalEscape,
        onCheatSheet: () => showShortcutCheatSheet(context),
        child: Scaffold(
          body: wide
              ? DesktopShell(
                  selected: route,
                  onSelect: _selectRoute,
                  pendingApprovals: _pendingApprovals,
                  entries: routes,
                  // Laporan Grok §1: rel kiri menampilkan utas.
                  sessions: sessions,
                  currentSession: sessionKey,
                  onNewChat: _newChatSession,
                  onSelectSession: _openSessionFromPane,
                  // UI-UX (docs/114): icon-rail 72 px, tersimpan di settings.
                  collapsed: settings.railCollapsed,
                  onToggleRail: () => unawaited(
                    _applySettings(
                      settings.copyWith(railCollapsed: !settings.railCollapsed),
                    ),
                  ),
                  child: AnimatedBuilder(
                    animation: chat,
                    // UI-UX (docs/107): transisi fade antar halaman shell.
                    builder: (context, _) => RouteFadeSwitcher(
                      routeKey: mobileMoreOpen ? 'more' : route,
                      child: _body(wide: true),
                    ),
                  ),
                )
              : MobileShell(
                  selected:
                      !mobileMoreOpen &&
                          routes.any((entry) => entry.route == route) &&
                          route.primaryOnMobile
                      ? route
                      : null,
                  onSelect: _selectMobileRoute,
                  pendingApprovals: _pendingApprovals,
                  approvalStatusUnavailable:
                      adminError != null || (!approvalsLoaded && !loadingAdmin),
                  entries: routes,
                  child: AnimatedBuilder(
                    animation: chat,
                    builder: (context, _) => RouteFadeSwitcher(
                      routeKey: mobileMoreOpen ? 'more' : route,
                      child: _body(wide: false),
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  int get _pendingApprovals =>
      approvals.where((approval) => approval.isPending).length;

  void _selectRoute(AppRoute next) {
    setState(() {
      route = next;
      mobileMoreOpen = false;
    });
    if (next == AppRoute.artifacts && artifactsListing == null) {
      unawaited(_loadArtifacts());
    }
    if (next == AppRoute.governance && governanceSnapshot == null) {
      unawaited(_loadGovernance());
    }
    if (next == AppRoute.training && trainingStatus == null) {
      unawaited(_loadTraining());
    }
    if (next == AppRoute.integrations) {
      unawaited(_loadIntegrations());
    }
    if (next == AppRoute.agentConfig && agentConfigSnapshot == null) {
      unawaited(_loadAgentConfig());
    }
    if (next == AppRoute.settings &&
        (ttsProviders == null || ttsProvidersError != null)) {
      unawaited(_loadTtsProviders());
    }
    if (next == AppRoute.dashboard) {
      unawaited(_loadDigest());
    }
    if (next == AppRoute.runs &&
        (runsSnapshot == null || agentRunsSnapshot == null)) {
      unawaited(_loadRuns());
    }
    if (next == AppRoute.runs && teamRunsSnapshot == null) {
      unawaited(_loadTeamRuns());
    }
    if (next == AppRoute.mission) {
      unawaited(_loadMissionRuns());
      _startMissionPolling();
    } else {
      _stopMissionPolling();
    }
    if (next == AppRoute.missionBoard && missionBoardCards == null) {
      unawaited(_loadMissionBoard());
    }
    if (next == AppRoute.research && researchSnapshot == null) {
      unawaited(_loadResearchRuns());
    }
    if (next == AppRoute.teams && teamsSnapshot == null) {
      unawaited(_loadTeams());
    }
    if (next == AppRoute.swarm) {
      if (swarmSnapshot == null) {
        unawaited(_loadSwarmSnapshot());
      }
      _startSwarmPolling();
    } else {
      _stopSwarmPolling();
    }
    if (next == AppRoute.dashboard && estopSnapshot == null) {
      unawaited(_loadEstop());
      unawaited(_loadInsights());
    }
    if (_a2uiSurfaceRoutes.contains(next) && surfaceCatalogs == null) {
      unawaited(_loadSurfaceCatalogs());
    }
    if (_a2uiSurfaceRoutes.contains(next) && surfacesSnapshot == null) {
      unawaited(_loadSurfaces());
    }
    // GUI-P2-03: inspector pane di chat butuh snapshot runs saat pertama
    // kali ditampilkan pada mode multi-pane.
    if (next == AppRoute.chat &&
        settings.multiPane &&
        inspectorVisible &&
        runsSnapshot == null) {
      unawaited(_loadRuns());
    }
    if (next == AppRoute.memory &&
        curatedMemoryInfo == null &&
        layersSnapshot == null) {
      unawaited(_loadMemoryExplorer());
    }
    if (next != AppRoute.chat) unawaited(refreshAdmin());
  }

  void _selectMobileRoute(AppRoute? next) {
    if (next == null) {
      setState(() => mobileMoreOpen = true);
      unawaited(refreshAdmin());
      return;
    }
    _selectRoute(next);
  }

  Widget _body({required bool wide}) {
    if (!wide && mobileMoreOpen) {
      return MorePage(
        entries: visibleRoutes(advanced: settings.advancedMode),
        onOpenRoute: _selectRoute,
        online: chat.online,
        pendingApprovals: _pendingApprovals,
        approvalsLoaded: approvalsLoaded,
        approvalStatusUnavailable:
            adminError != null || (!approvalsLoaded && !loadingAdmin),
      );
    }
    switch (route) {
      case AppRoute.chat:
        final chatPage = ChatPage(
          chat: chat,
          sessionKey: sessionKey,
          voice: voice,
          voiceReply: settings.voiceReply,
          multiPane:
              settings.multiPane &&
              MediaQuery.sizeOf(context).width >= TikoTheme.multiPaneBreakpoint,
          inspectorVisible: inspectorVisible,
          onToggleInspector: _toggleInspector,
          providerSnapshot: providerSnapshot,
          onNewChat: _newChatSession,
          onSelectProvider: _selectChatProvider,
          artifactsListing: artifactsListing,
          artifactsDir: artifactsDir,
          artifactsLoading: loadingArtifacts,
          artifactsError: artifactsError,
          previewContent: artifactContent,
          previewDiff: artifactDiff,
          previewLoading: loadingArtifacts,
          previewShowDiff: artifactPreviewShowDiff,
          onLoadArtifacts: () => unawaited(_loadArtifacts()),
          onOpenArtifactDir: (dir) => unawaited(_loadArtifacts(dir: dir)),
          onOpenArtifactFile: (path) => unawaited(_openArtifact(path)),
          onOpenArtifactDiff: (path) => unawaited(_openArtifactDiff(path)),
          onCloseArtifactFile: () => _openArtifact(''),
          onListWorkspace: (dir) async => [
            for (final f in (await repo.artifacts(dir: dir)).files) f.path,
          ],
          sessionStartedAt:
              _currentSession?.createdAt ?? _currentSession?.updatedAt ?? '',
          sessionLabel: _currentSession?.displayTitle,
          onLoadArtifactImage: _loadArtifactImage,
          onDownloadArtifact: (path) => unawaited(_downloadArtifact(path)),
          onPublishArtifact: (path) => unawaited(_publishArtifact(path)),
          onOpenPalette: _openCommandPalette,
          extraStarterPrompts: _contextualStarters(_locOf(context)),
          onOpenLogs: () => _selectRoute(AppRoute.logs),
          onOpenCheatsheet: () => showShortcutCheatSheet(context),
        );
        // GUI-P2-03: multi-pane di layar lebar — sesi kiri, inspector kanan.
        if (!settings.multiPane ||
            MediaQuery.sizeOf(context).width < TikoTheme.multiPaneBreakpoint) {
          return chatPage;
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SessionsPane(
              sessions: sessions,
              current: sessionKey,
              online: chat.online,
              loading: loadingAdmin,
              error: adminError,
              onRefresh: () => refreshAdmin(force: true),
              onSelect: _openSessionFromPane,
            ),
            Expanded(child: chatPage),
            if (inspectorVisible)
              InspectorPane(
                runsSnapshot: runsSnapshot,
                runsLoading: runsLoading,
                runsError: runsError,
                artifactsListing: artifactsListing,
                artifactsError: artifactsError,
                online: chat.online,
                onLoadRuns: _loadRuns,
                onLoadArtifacts: () => unawaited(_loadArtifacts()),
                onOpenArtifactFile: (path) => unawaited(_openArtifact(path)),
                onClose: _toggleInspector,
              ),
          ],
        );
      case AppRoute.dashboard:
        return DashboardPage(
          status: status,
          caps: caps,
          capabilitySnapshot: capabilitySnapshot,
          doctor: doctor,
          events: events,
          approvals: approvals,
          loading: loadingAdmin,
          error: adminError,
          online: chat.online,
          onRefresh: refreshAdmin,
          digestText: digestText,
          digestLoading: loadingDigest,
          digestError: digestError,
          onLoadDigest: _loadDigest,
          estopSnapshot: estopSnapshot,
          estopLoading: estopLoading,
          estopError: estopError,
          onSetEstop: _setEstop,
          onRefreshEstop: _loadEstop,
          insightsReport: insightsReport,
          insightsDays: insightsDays,
          insightsLoading: insightsLoading,
          insightsError: insightsError,
          onLoadInsights: _loadInsights,
          showStarterCard: settings.showStarterCard,
          onStarterChat: () => _selectRoute(AppRoute.chat),
          onStarterProvider: () => _selectRoute(AppRoute.providers),
          onStarterHelp: () => showShortcutCheatSheet(context),
          onDismissStarterCard: () => unawaited(
            _applySettings(settings.copyWith(showStarterCard: false)),
          ),
        );
      case AppRoute.approvals:
        return ApprovalsPage(
          approvals: approvals,
          plans: plans,
          online: chat.online,
          loading: loadingAdmin,
          onRefresh: refreshAdmin,
          onDecide: (id, ok) async {
            try {
              final decided = await repo.decideApproval(id, ok);
              await refreshAdmin();
              if (!decided && mounted) {
                setState(() => adminError = _locOf(context).approvalStale(id));
              }
            } catch (error) {
              if (mounted) {
                setState(
                  () => adminError = _locOf(
                    context,
                  ).approvalDecisionFailed('$error'),
                );
              }
            }
          },
          onDecidePlan: (id, ok) async {
            try {
              final updated = await repo.decidePlan(id, ok);
              await refreshAdmin();
              if (updated == null && mounted) {
                setState(
                  () => adminError = _locOf(context).planStale(id),
                );
              }
            } catch (error) {
              if (mounted) {
                setState(
                  () => adminError = _locOf(
                    context,
                  ).planDecisionFailed('$error'),
                );
              }
            }
          },
        );
      case AppRoute.sessions:
        return SessionsPage(
          sessions: sessions,
          current: sessionKey,
          online: chat.online,
          loading: loadingAdmin,
          error: adminError,
          onRefresh: refreshAdmin,
          onNewChat: _newChatSession,
          onSearchMessages: (query, {required int limit}) =>
              client.searchSessions(query, limit: limit),
          onSelect: (id) {
            setState(() {
              sessionKey = id;
              adminError = null;
              route = AppRoute.chat;
            });
            unawaited(chat.openSession(id));
          },
          onRename: (id, title) async {
            final loc = _locOf(context);
            try {
              final ok = await repo.renameSession(id, title);
              if (!ok) {
                throw StateError(loc.sessionRenameNotFound);
              }
              await refreshAdmin(force: true);
            } catch (error) {
              if (mounted) {
                setState(() => adminError = loc.sessionRenameFailed('$error'));
              }
            }
          },
          onDelete: (id) async {
            final loc = _locOf(context);
            try {
              final deleted = await repo.deleteSession(id);
              if (!deleted) {
                throw StateError(loc.sessionDeleteNotFound);
              }
              if (id == sessionKey) {
                setState(() => sessionKey = 'flutter:default');
                chat.clearChat();
              }
              await refreshAdmin(force: true);
            } catch (error) {
              if (mounted) {
                setState(
                  () => adminError = _locOf(
                    context,
                  ).sessionDeleteFailed('$error'),
                );
              }
            }
          },
          onTogglePin: (id, pinned) async {
            try {
              await repo.updateSession(id, pinned: pinned);
              await refreshAdmin(force: true);
            } catch (error) {
              if (mounted) {
                setState(
                  () => adminError = _locOf(context).sessionPinFailed('$error'),
                );
              }
            }
          },
          onToggleArchive: (id, archived) async {
            try {
              await repo.updateSession(id, archived: archived);
              await refreshAdmin(force: true);
            } catch (error) {
              if (mounted) {
                setState(
                  () => adminError = _locOf(
                    context,
                  ).sessionArchiveFailed('$error'),
                );
              }
            }
          },
          onDuplicate: (id) async {
            try {
              final copy = await repo.duplicateSession(id);
              await refreshAdmin(force: true);
              if (copy != null && copy.id.isNotEmpty) {
                setState(() {
                  sessionKey = copy.id;
                  adminError = null;
                  route = AppRoute.chat;
                });
                unawaited(chat.openSession(copy.id));
              }
            } catch (error) {
              if (mounted) {
                setState(
                  () => adminError = _locOf(
                    context,
                  ).sessionDuplicateFailed('$error'),
                );
              }
            }
          },
          onExport: (id, format) async {
            try {
              final content = await repo.exportSession(id, format: format);
              if (!mounted) return;
              await showDialog<void>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: Text(_locOf(context).exportConversationTitle(format)),
                  content: SizedBox(
                    width: 480,
                    child: SingleChildScrollView(
                      child: SelectableText(
                        content.isEmpty
                            ? _locOf(context).emptyContent
                            : content,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                  actions: [
                    TextButton.icon(
                      key: const Key('btn-session-export-copy'),
                      onPressed: () =>
                          Clipboard.setData(ClipboardData(text: content)),
                      icon: const Icon(Icons.copy, size: 16),
                      label: Text(_locOf(context).copyToClipboard),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: Text(_locOf(context).close),
                    ),
                  ],
                ),
              );
            } catch (error) {
              if (mounted) {
                setState(
                  () => adminError = _locOf(
                    context,
                  ).sessionExportFailed('$error'),
                );
              }
            }
          },
          onCompact: (id) => _compactSession(id),
          onBulkDelete: (ids) async {
            try {
              final deleted = await repo.deleteSessions(ids);
              if (ids.any((id) => id == sessionKey)) {
                setState(() => sessionKey = 'flutter:default');
                chat.clearChat();
              }
              if (mounted) {
                setState(
                  () => adminError = deleted == ids.length
                      ? null
                      : _locOf(context).bulkDeletePartial(deleted, ids.length),
                );
              }
              await refreshAdmin(force: true);
            } catch (error) {
              if (mounted) {
                setState(
                  () => adminError = _locOf(context).bulkDeleteFailed('$error'),
                );
              }
            }
          },
        );
      case AppRoute.tasks:
        return TaskBoardPage(
          tasks: tasks,
          online: chat.online,
          loading: loadingAdmin,
          error: adminError,
          onRefresh: refreshAdmin,
          surfaceSection: _a2uiSection('tasks'),
          onAdd: (title) async {
            await repo.addTask(title);
          },
          onTaskAction: (id, action, {result}) async {
            await repo.taskAction(
              id,
              action,
              result: result,
              claimer: action == 'claim' ? 'flutter' : null,
            );
          },
          onDelete: (id) async {
            await repo.deleteTask(id);
          },
        );
      case AppRoute.events:
        return EventsPage(
          events: events,
          online: chat.online,
          loading: loadingAdmin,
          error: adminError,
          onRefresh: refreshAdmin,
          onOpenChat: () => _selectRoute(AppRoute.chat),
        );
      case AppRoute.logs:
        return LogsPage(
          logs: logFiles,
          online: chat.online,
          loading: loadingAdmin,
          error: adminError,
          onRefresh: refreshAdmin,
          onLoadContent: repo.logContent,
        );
      case AppRoute.skills:
        return SkillsPage(
          skills: skills,
          online: chat.online,
          loading: loadingAdmin,
          error: adminError,
          onRefresh: refreshAdmin,
          onFeedback: _sendSkillFeedback,
          onUpdateTools: _updateSkillTools,
          onEvaluate: repo.evaluateSkill,
          onApprove: repo.approveSkill,
          onRollback: repo.rollbackSkill,
          onLoadHistory: repo.skillHistory,
          surfaceSection: _a2uiSection('skills'),
        );
      case AppRoute.bots:
        return BotsPage(
          bots: bots,
          bindings: botBindings,
          availableSessions: [for (final s in sessions) s.id],
          online: chat.online,
          loading: loadingAdmin,
          error: adminError,
          onRefresh: refreshAdmin,
          onCreate: (body) => _mutateBots(() => repo.createBot(body)),
          onUpdate: (id, body) => _mutateBots(() => repo.updateBot(id, body)),
          onDelete: (id) async {
            final ok = await repo.deleteBot(id);
            if (ok) unawaited(refreshAdmin(force: true));
            return ok;
          },
          onBind: (botId, sessionId) async {
            final ok = await repo.bindBot(botId, sessionId);
            if (ok) unawaited(refreshAdmin(force: true));
            return ok;
          },
          onUnbind: (botId, sessionId) async {
            final ok = await repo.unbindBot(botId, sessionId);
            if (ok) unawaited(refreshAdmin(force: true));
            return ok;
          },
          surfaceSection: _a2uiSection('bots'),
        );
      case AppRoute.providers:
        return ProviderManagerPage(
          snapshot: providerSnapshot,
          availableSessions: [for (final s in sessions) s.id],
          online: chat.online,
          loading: loadingAdmin,
          error: adminError,
          onRefresh: refreshAdmin,
          onSetSessionProvider: (sessionId, providerArg) async {
            final ok = await repo.setSessionProvider(sessionId, providerArg);
            if (ok) unawaited(refreshAdmin(force: true));
            return ok;
          },
          loadProviderConfig: () async {
            try {
              return await repo.providerConfig();
            } catch (_) {
              return null;
            }
          },
          onUpsertProviderConfig: (body) async {
            final result = await _upsertProviderConfig(body);
            if (result == null) {
              throw StateError('konfigurasi provider tidak tersimpan');
            }
            return result;
          },
          onSetDefaultProvider: (id) async {
            final result = await repo.setDefaultProvider(id);
            unawaited(refreshAdmin(force: true));
            return result;
          },
          loadProviderRevisions: () async {
            try {
              return await repo.providerRevisions();
            } catch (_) {
              return null;
            }
          },
          onRollbackProviderConfig: (revision) async {
            final result = await repo.rollbackProviderConfig(revision);
            unawaited(refreshAdmin(force: true));
            return result;
          },
          onDeleteProviderConfig: (id) async {
            final result = await repo.deleteProviderConfig(id);
            unawaited(refreshAdmin(force: true));
            return result;
          },
          onTestProvider: (body) => repo.testProviderConnection(body),
          onReloadProviders: () => repo.reloadProviders(),
        );
      case AppRoute.plugins:
        return PluginManagerPage(
          snapshot: pluginSnapshot,
          online: chat.online,
          loading: loadingAdmin,
          error: adminError,
          onRefresh: refreshAdmin,
          onConsent: (plugin, action) async {
            final message = await repo.setPluginConsent(plugin, action);
            unawaited(refreshAdmin(force: true));
            return message;
          },
          loadMcpConfig: () async {
            try {
              return await repo.mcpConfig();
            } catch (_) {
              return null;
            }
          },
          onUpsertMcpServer: (body) async {
            final result = await repo.upsertMcpServer(body);
            unawaited(refreshAdmin(force: true));
            return result;
          },
          onDeleteMcpServer: (id) async {
            final result = await repo.deleteMcpServer(id);
            unawaited(refreshAdmin(force: true));
            return result;
          },
          onSetMcpServerEnabled: (id, enabled) =>
              repo.setMcpServerEnabled(id, enabled),
          onSetToolEnabled: (tool, enabled) =>
              repo.setToolEnabled(tool, enabled),
        );
      case AppRoute.channels:
        return ChannelsPage(
          snapshot: channelSnapshot,
          online: chat.online,
          loading: loadingAdmin,
          error: adminError,
          onRefresh: refreshAdmin,
          onSetChannelEnv: (channel, values) async {
            final result = await repo.setChannelEnv(channel, values);
            unawaited(refreshAdmin(force: true));
            return result;
          },
        );
      case AppRoute.smartHome:
        return SmartHomePage(
          repo: repo,
          online: chat.online,
          eventSource: repo.runtimeEvents,
        );
      case AppRoute.automations:
        return AutomationPage(
          snapshot: jobsSnapshot,
          online: chat.online,
          loading: loadingAdmin,
          error: adminError,
          onRefresh: refreshAdmin,
          onCreate: (body) async {
            await repo.createJob(body);
            unawaited(refreshAdmin(force: true));
          },
          onUpdate: (id, body) async {
            await repo.updateJob(id, body);
            unawaited(refreshAdmin(force: true));
          },
          onDelete: (id) async {
            final ok = await repo.deleteJob(id);
            if (ok) unawaited(refreshAdmin(force: true));
            return ok;
          },
          onRunNow: (id) async {
            final job = await repo.runJobNow(id);
            if (job != null) unawaited(refreshAdmin(force: true));
            return job;
          },
          onReplayDeadLetter: repo.replayDeadLetter,
          onDiscardDeadLetter: repo.discardDeadLetter,
          surfaceSection: _a2uiSection('automation'),
        );
      case AppRoute.security:
        return SecurityPage(
          snapshot: securitySnapshot,
          online: chat.online,
          loading: loadingAdmin,
          error: adminError,
          onRefresh: refreshAdmin,
          surfaceSection: _a2uiSection('security'),
          tlsStatus: tlsStatus,
          onInstallTrustedCa: () => client.installTrustedCa(),
          onIssueClientCert: (String deviceId, {String password = ''}) =>
              client.issueClientCert(deviceId, password: password),
          onIssueClientMobileConfig:
              (String deviceId, {String password = '', int days = 365}) =>
                  client.fetchClientMobileConfig(
                    deviceId,
                    password: password,
                    days: days,
                  ),
          tlsCaUrl: client.tlsCaUrl,
          tlsMobileconfigUrl: client.tlsMobileconfigUrl,
        );
      case AppRoute.audit:
        return AuditPage(
          result: auditResult,
          online: chat.online,
          loading: auditLoading,
          error: auditError,
          onQuery: _queryAudit,
          onRefresh: () => _queryAudit(auditFilters, offset: auditOffset),
          onNext: () => _queryAudit(
            auditFilters,
            offset: auditOffset + (auditResult?.entries.length ?? 50),
          ),
        );
      case AppRoute.governance:
        return GovernancePage(
          snapshot: governanceSnapshot,
          online: chat.online,
          loading: governanceLoading,
          error: governanceError,
          onRefresh: _loadGovernance,
          onInitialize: repo.initializeGovernance,
          onCreateIncident: repo.createGovernanceIncident,
          onResolveIncident: repo.resolveGovernanceIncident,
          onRecordEvaluation: repo.recordGovernanceEvaluation,
        );
      case AppRoute.deviceAuth:
        return DeviceAuthPage(
          online: chat.online,
          onChallenge: repo.requestDeviceChallenge,
          onAuthenticate: repo.authenticateDevice,
        );
      case AppRoute.artifacts:
        return ArtifactsPage(
          listing: artifactsListing,
          online: chat.online,
          loading: loadingArtifacts,
          error: artifactsError,
          dir: artifactsDir,
          sessionOptions: sessions,
          onOpenDir: (dir) => unawaited(_loadArtifacts(dir: dir)),
          onOpenFile: (path) => unawaited(_openArtifact(path)),
          onClosePreview: () => _openArtifact(''),
          onRefresh: () => _loadArtifacts(dir: artifactsDir),
          onPublishAsset: _publishPublicAsset,
        );
      case AppRoute.runs:
        return RunsPage(
          snapshot: runsSnapshot,
          online: chat.online,
          loading: runsLoading,
          error: runsError,
          onRefresh: _loadRuns,
          teamRuns: teamRunsSnapshot,
          agentSnapshot: agentRunsSnapshot,
          onResumeAgentRun: _resumeAgentRun,
          onReplayAgentRun: _replayAgentRun,
          surfaceSection: _a2uiSection('runs'),
        );
      case AppRoute.mission:
        return MissionControlView(
          online: chat.online,
          runs: missionSnapshot,
          loading: missionLoading,
          error: missionError,
          onRefresh: _loadMissionRuns,
          onCancelRun: _cancelMissionRun,
          reports: events.where((e) => e.type == 'report.ready').toList(),
        );
      case AppRoute.research:
        return ResearchPage(
          runs: researchSnapshot,
          online: chat.online,
          loading: researchLoading,
          error: researchError,
          onRefresh: _loadResearchRuns,
          onStart: _startResearch,
          onShowDetail: (runId) => repo.researchRun(runId),
        );
      case AppRoute.teams:
        return TeamsPage(
          teams: teamsSnapshot,
          online: chat.online,
          loading: teamsLoading,
          error: teamsError,
          onRefresh: _loadTeams,
          onCreate: _createTeam,
          onUpdate: _updateTeam,
          onDelete: _deleteTeam,
          onRun: _startTeamRun,
        );
      case AppRoute.swarm:
        return SwarmBoardView(
          snapshot: swarmSnapshot,
          online: chat.online,
          loading: swarmLoading,
          error: swarmError,
          onRefresh: _loadSwarmSnapshot,
        );
      case AppRoute.mcpMarketplace:
        return McpMarketplaceView(
          online: chat.online,
          onSearch: (query) => repo.searchMcpRegistry(query),
          onPreview: (name, allow, risk, enabled) =>
              repo.previewMcpRegistry({
            'name': name,
            'allow': allow,
            'risk': risk,
            'enabled': enabled,
          }),
          onInstall: _installMcpFromMarketplace,
        );
      case AppRoute.missionBoard:
        return MissionBoardView(
          online: chat.online,
          cards: missionBoardCards,
          autopilot: missionBoardAutopilot,
          retention: missionBoardRetention,
          loading: missionBoardLoading,
          error: missionBoardError,
          onRefresh: _loadMissionBoard,
          onScan: _missionBoardScan,
          onExecute: _missionBoardExecute,
          onPauseResume: _missionBoardPauseResume,
          onRetentionReset: _missionBoardRetentionReset,
        );
      case AppRoute.surfaces:
        return SurfacesPage(
          surfaces: surfacesSnapshot,
          online: chat.online,
          loading: surfacesLoading,
          error: surfacesError,
          onRefresh: _loadSurfaces,
          onShowDetail: repo.surface,
          catalogs: surfaceCatalogs,
          onDelete: (surfaceId) async {
            final deleted = await repo.deleteSurface(surfaceId);
            await _loadSurfaces();
            return deleted;
          },
        );
      case AppRoute.memory:
        return MemoryExplorerPage(
          memories: memories,
          curated: curatedMemoryInfo,
          layers: layersSnapshot,
          rag: ragSources,
          online: chat.online,
          loading: loadingAdmin || memoryExplorerLoading,
          error: memoryExplorerError ?? adminError,
          onRefresh: () async {
            await refreshAdmin();
            await _loadMemoryExplorer();
          },
          onDelete: (id) async {
            final loc = _locOf(context);
            try {
              final deleted = await repo.deleteMemory(id);
              if (!deleted) {
                throw StateError(loc.memoryDeleteNotFound);
              }
              await refreshAdmin();
            } catch (error) {
              if (mounted) {
                setState(() => adminError = loc.memoryDeleteFailed('$error'));
              }
            }
          },
          onSaveCurated: _saveCurated,
          onAddLayer: _addLayerEntry,
          onDeleteLayer: _deleteLayerEntry,
        );
      case AppRoute.training:
        return TrainingPage(
          status: trainingStatus,
          online: chat.online,
          loading: loadingTraining,
          error: trainingError,
          onRefresh: _loadTraining,
          onSetConsent: (action, scope) => _setTrainingConsent(action, scope),
          onBuild: repo.buildTrainingDataset,
          onInduce: repo.induceWorkflows,
          onUnlearn: repo.unlearnTraining,
        );
      case AppRoute.hooks:
        return HooksPage(
          snapshot: hooksSnapshot,
          online: chat.online,
          loading: loadingAdmin,
          error: adminError,
          onRefresh: refreshAdmin,
          onAdd: (body) => _mutateHooks(() => repo.addHook(body)),
          onUpdate: (index, body) =>
              _mutateHooks(() => repo.updateHook(index, body)),
          onDelete: (index) => _mutateHooks(() async {
            await repo.deleteHook(index);
          }),
          onTest: (index) => repo.testHook(index),
        );
      case AppRoute.toolHooks:
        return ToolHooksPage(
          snapshot: toolHooksSnapshot,
          online: chat.online,
          loading: loadingAdmin,
          error: adminError,
          onRefresh: refreshAdmin,
          onAdd: (body) => _mutateHooks(() => repo.addToolHook(body)),
          onUpdate: (index, body) =>
              _mutateHooks(() => repo.updateToolHook(index, body)),
          onDelete: (index) => _mutateHooks(() async {
            await repo.deleteToolHook(index);
          }),
        );
      case AppRoute.agentConfig:
        return AgentConfigPage(
          snapshot: agentConfigSnapshot,
          online: chat.online,
          loading: loadingAgentConfig,
          error: agentConfigError,
          onRefresh: _loadAgentConfig,
          onPatch: (updates) async {
            final result = await repo.patchAgentConfig(updates);
            await _loadAgentConfig();
            return result;
          },
        );
      case AppRoute.listingDraft:
        return ListingDraftPage(
          online: chat.online,
          onCreate: repo.createListingDraft,
        );
      case AppRoute.lessons:
        return LessonsPage(
          online: chat.online,
          onLoad: repo.lessons,
          onDistill: repo.distillLessons,
        );
      case AppRoute.integrations:
        return IntegrationsPage(
          integrations: integrationsSnapshot,
          feeds: integrationsFeeds,
          online: chat.online,
          loading: loadingIntegrations,
          error: integrationsError,
          onRefresh: _loadIntegrations,
          onAddFeed: (url) async {
            await repo.addFeed(url);
            await _loadIntegrations();
          },
          onDeleteFeed: (id) async {
            await repo.deleteFeed(id);
            await _loadIntegrations();
          },
          onCheckFeed: (id) => repo.checkFeed(id),
        );
      case AppRoute.settings:
        return SettingsView(
          settings: settings,
          baseUrl: baseUrl,
          token: token,
          online: chat.online,
          profileNames: profileNames,
          onConnect: updateConnection,
          onSettingsChanged: _applySettings,
          voiceCard: VoiceSettingsCard(
            providers: ttsProviders,
            loading: loadingTtsProviders,
            error: ttsProvidersError,
            onRetry: _loadTtsProviders,
          ),
          daemonCard: DaemonStatusCard(),
          backupCard: BackupCard(
            onExport: () => repo.exportBackup(),
            onBackups: () => repo.backups(),
            onRestore: (name, sections) =>
                repo.restoreBackup(name, sections: sections),
            onDataExport: () => repo.exportDataBackup(),
            onRestoreData: (name) => repo.restoreDataBackup(name),
            onDownload: (name) => repo.downloadBackup(name),
          ),
          daemonStatus: status,
          onOpenHooks: () => _selectRoute(AppRoute.hooks),
          onOpenAgentConfig: () => _selectRoute(AppRoute.agentConfig),
        );
    }
  }
}
