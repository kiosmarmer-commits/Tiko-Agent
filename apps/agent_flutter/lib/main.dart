import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'attachment_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, LogicalKeyboardKey;
import 'package:shared_preferences/shared_preferences.dart';

import 'agent_api_client.dart';
import 'app/app_routes.dart';
import 'app/route_labels.dart';
import 'daemon/desktop_daemon.dart';
import 'daemon/token_secret.dart';
import 'data/admin_event_feed.dart';
import 'data/agent_repository.dart';
import 'data/artifact_saver.dart';
import 'data/models.dart';
import 'shell/desktop_shell.dart';
import 'shell/mobile_shell.dart';
import 'ui/chat_controller.dart';
import 'ui/command_palette.dart';
import 'ui/draft_store.dart';
import 'ui/global_shortcuts.dart';
import 'ui/logs_view.dart';
import 'l10n/generated/app_localizations.dart';
import 'ui/link_launcher.dart';
import 'l10n/loc.dart';
import 'ui/page_header.dart';
import 'ui/shortcut_cheatsheet.dart';
import 'ui/turn_progress_strip.dart';
import 'ui/file_card.dart';
import 'ui/info_card.dart';
import 'ui/bot_manager_view.dart';
import 'ui/provider_manager_view.dart';
import 'ui/plugin_manager_view.dart';
import 'ui/channels_view.dart';
import 'ui/backup_card.dart';
import 'ui/context_ref_suggest.dart';
import 'ui/agent_config_view.dart';
import 'ui/hooks_view.dart';
import 'ui/tool_hooks_view.dart';
import 'ui/chat_search_bar.dart';
import 'ui/integrations_view.dart';
import 'ui/automation_view.dart';
import 'ui/artifact_view.dart';
import 'ui/a2ui_page_surface_section.dart';
import 'ui/chat_artifact_panel.dart';
import 'ui/audit_page.dart';
import 'ui/memory_explorer_page.dart';
import 'ui/multi_pane_view.dart';
import 'ui/session_history_view.dart';
import 'ui/mission_board_view.dart';
import 'ui/mission_control_view.dart';
import 'ui/estop_card.dart';
import 'ui/insights_card.dart';
import 'ui/research_view.dart';
import 'ui/teams_view.dart';
import 'ui/runs_page.dart';
import 'ui/surfaces_view.dart';
import 'ui/approval_card.dart';
import 'ui/security_view.dart';
import 'ui/skills_view.dart';
import 'ui/training_view.dart';
import 'ui/capability_status_view.dart';
import 'ui/onboarding_wizard.dart';
import 'ui/settings_store.dart';
import 'ui/settings_view.dart';
import 'ui/smart_home_view.dart';

import 'ui/theme.dart';
import 'ui/tiko_mark.dart';
import 'ui/tasks_view.dart';
import 'ui/events_view.dart';
import 'ui/voice_service.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

AppLocalizations _locOf(BuildContext context) => locOf(context);

ChatLabels _chatLabels(AppLocalizations loc) => ChatLabels(
      typing: loc.chatTyping,
      composing: loc.chatComposing,
      turnStopped: loc.chatTurnStopped,
      turnDone: loc.chatTurnDone,
      daemonNotStopped: loc.chatDaemonNotStopped,
      failedPrefix: loc.failedPrefix2,
      failedConnection: loc.chatFailedConnection,
      decideSendFailed: (error) => loc.chatDecideSendFailed('$error'),
      uiActionSendFailed: (error) => loc.chatUiActionSendFailed('$error'),
      transcriptLoadFailed: (error) => loc.chatTranscriptLoadFailed('$error'),
      approvalState: (id, state) => loc.chatApprovalState(id, state),
      approvalExpired: (id) => loc.chatApprovalExpired(id),
      statusOnline: loc.chatStatusOnline,
      statusOffline: loc.chatStatusOffline,
    );

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  var token = const String.fromEnvironment('API_TOKEN', defaultValue: '');
  var base = const String.fromEnvironment('API_BASE');
  if (base.isEmpty) {
    // Jalur A fase 1: saat dilayani agentd (same-origin), pakai origin
    // halaman; di luar web, fallback ke daemon loopback default.
    base = kIsWeb ? Uri.base.origin : 'http://127.0.0.1:8787';
  }
  // Self-contained desktop bootstrap (Hermes-parity): spawn/reuse the bundled
  // agentd daemon so the app works without a manually started daemon. Falls
  // back to the dart-define connection settings when bootstrap does not apply
  // (web/Android) or fails.
  final settings = await AppSettings.load();
  // M3 (docs/30): profil aktif menentukan home daemon yang di-bootstrap
  // (config/data/secret terisolasi per profil). Null = home default.
  final profileHomePath =
      kIsWeb ? null : DesktopDaemon.profileHome(settings.activeProfile);
  try {
    final conn = await DesktopDaemon.ensure(
      homeOverride: profileHomePath,
      binaryOverride: const String.fromEnvironment(
        'AGENTD_BIN',
        defaultValue: '',
      ),
    );
    if (conn != null) {
      base = conn.baseUrl;
      token = conn.token;
    }
  } catch (_) {
    // Bootstrap is best-effort; the manual connection settings still work.
  }
  // M3 (docs/30): daftar profil untuk dropdown Settings — best-effort,
  // kosong di web/Android atau tanpa registry.
  final profileNames =
      kIsWeb ? const <String>[] : DesktopDaemon.listProfiles();
  // M4 (docs/30): opt-in — token tersimpan terenkripsi hanya dipakai bila
  // tidak ada token dari daemon/dart-define; gagal baca = tanpa token
  // (fail-closed, minta input ulang).
  if (!kIsWeb && token.isEmpty && settings.rememberToken) {
    final saved = await readSavedToken(
      home: DesktopDaemon.secretHome(settings.activeProfile),
      passphrase: DesktopDaemon.secretPassphrase(),
    );
    if (saved != null && saved.isNotEmpty) token = saved;
  }
  runApp(
    AgentApp(
      initialBaseUrl: base,
      initialToken: token,
      initialSettings: settings,
      initialProfileNames: profileNames,
    ),
  );
}

class AgentApp extends StatefulWidget {
  const AgentApp({
    super.key,
    required this.initialBaseUrl,
    required this.initialToken,
    required this.initialSettings,
    this.initialProfileNames = const [],
  });

  final String initialBaseUrl;
  final String initialToken;
  final AppSettings initialSettings;

  /// M3 (docs/30): daftar profil dari registry untuk dropdown Settings
  /// (kosong di web/Android atau tanpa registry).
  final List<String> initialProfileNames;

  @override
  State<AgentApp> createState() => _AgentAppState();
}

class _AgentAppState extends State<AgentApp> {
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
  List<RuntimeEvent> events = [];
  List<TaskItem> tasks = [];
  List<LogFileInfo> logFiles = [];
  List<SkillItem> skills = [];
  List<BotProfileItem> bots = [];
  Map<String, String> botBindings = {};
  ProvidersSnapshot? providerSnapshot;
  PluginsToolsSnapshot? pluginSnapshot;
  ChannelsSnapshot? channelSnapshot;
  JobsSnapshot? jobsSnapshot;
  SecuritySnapshot? securitySnapshot;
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
  List<Map<String, dynamic>>? teamRunsSnapshot;
  List<Map<String, dynamic>>? missionSnapshot;
  bool missionLoading = false;
  String? missionError;
  Timer? _missionPoll;

  // GUI-P4: paritas runtime di GUI — riset, tim bot, ESTOP, insights.
  List<ResearchRunInfo>? researchSnapshot;
  bool researchLoading = false;
  String? researchError;
  List<TeamDoc>? teamsSnapshot;
  bool teamsLoading = false;
  String? teamsError;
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
      events: repo.runtimeEvents(),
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
        capabilitySnapshot = CapabilitySnapshot.tryFromMap(caps);
      });
      _maybeShowOnboarding();
      if (!_eventFeedStarted) {
        _eventFeedStarted = true;
        _startEventFeed();
      }
    } catch (e) {
      if (mounted && generation == adminRefreshGeneration) {
        setState(() => adminError = e.toString());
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
        integrationsError = e.toString();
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
        agentConfigError = e.toString();
        loadingAgentConfig = false;
      });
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
        digestError = e.toString();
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
      unawaited(maybeShowOnboardingWizard(
        context,
        onboardingDone: settings.onboardingDone,
        caps: capabilitySnapshot,
        onComplete: () =>
            _applySettings(settings.copyWith(onboardingDone: true)),
        onSetupProvider: (body) => _upsertProviderConfig(body, silent: true),
        onTestProvider: (body) => repo.testProviderConnection(body),
      ));
    });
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: Theme.of(context).colorScheme.error,
              content: Text('$e')),
        );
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
      if (mounted) setState(() => auditError = e.toString());
    } finally {
      if (mounted) setState(() => auditLoading = false);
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
      if (mounted) setState(() => artifactsError = e.toString());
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_locOf(context).fileDownloaded(file.filename)),
          duration: const Duration(seconds: 1),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(
        SnackBar(content: Text(_locOf(context).downloadFileFailed('$error'))),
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_locOf(context).publishFailed('$error'))),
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
      if (mounted) setState(() => artifactsError = e.toString());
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
      if (mounted) setState(() => memoryExplorerError = e.toString());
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
      return e.toString();
    }
  }

  Future<String?> _addLayerEntry(Map<String, dynamic> body) async {
    try {
      await repo.addLayerEntry(body);
      await _loadMemoryExplorer();
      return null;
    } catch (e) {
      return e.toString();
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
      return e.toString();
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
      if (mounted) setState(() => trainingError = e.toString());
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
    } catch (e) {
      if (mounted) setState(() => runsError = e.toString());
    } finally {
      if (mounted) setState(() => runsLoading = false);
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
      if (mounted) setState(() => missionError = e.toString());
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
      if (mounted) setState(() => researchError = e.toString());
    } finally {
      if (mounted) setState(() => researchLoading = false);
    }
  }

  Future<void> _startResearch(Map<String, dynamic> body) async {
    final loc = _locOf(context);
    try {
      final result = await repo.startResearch(body);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            loc.researchStarted('${result['run_id'] ?? ''}'),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(loc.researchStartFailed('$e'))),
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
      if (mounted) setState(() => teamsError = e.toString());
    } finally {
      if (mounted) setState(() => teamsLoading = false);
    }
  }

  Future<void> _createTeam(Map<String, dynamic> body) async {
    final loc = _locOf(context);
    try {
      final doc = await repo.createTeam(body);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(doc == null
              ? loc.teamsSaveFailed('${body['id'] ?? ''}')
              : loc.teamsSaved(doc.id),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(loc.teamsSaveFailed('$e'))),
      );
    }
    await _loadTeams();
  }

  Future<void> _updateTeam(String id, Map<String, dynamic> body) async {
    final loc = _locOf(context);
    try {
      final doc = await repo.updateTeam(id, body);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(doc == null
              ? loc.teamsSaveFailed(id)
              : loc.teamsSaved(id)),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(loc.teamsSaveFailed('$e'))),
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            loc.teamsRunStarted('${result['run_id'] ?? ''}'),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(loc.teamsRunFailed('$e'))),
      );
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
      if (mounted) setState(() => estopError = e.toString());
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
      if (mounted) setState(() => insightsError = e.toString());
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result['ok'] == true
                ? loc.compactSessionDone('${result['message'] ?? ''}')
                : loc.compactSessionFailed('${result['error'] ?? ''}'),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(loc.compactSessionFailed('$e'))),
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

  /// Papan misi (F21): muat kartu, autopilot, retensi — autopilot/retensi
  /// best-effort (501 daemon lama dibiarkan null, tampil jujur di UI).
  Future<void> _loadMissionBoard() async {
    setState(() {
      missionBoardLoading = true;
      missionBoardError = null;
    });
    try {
      final cardsFuture = repo.missionCards();
      final autopilotFuture =
          repo.missionAutopilot().catchError((_) => <String, dynamic>{});
      final retentionFuture =
          repo.missionRetention().catchError((_) => <String, dynamic>{});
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
      if (mounted) setState(() => missionBoardError = e.toString());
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
      if (mounted) setState(() => surfacesError = e.toString());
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _locOf(context).actionSent(actionName, preview),
          ),
        ),
      );
      await _loadSurfaces();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_locOf(context).surfaceActionFailed('$e'))),
      );
    }
  }

  Future<void> updateConnection({
    required String base,
    required String tok,
  }) async {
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
            child: ListView(
              shrinkWrap: true,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Text(
                    _locOf(context).modelAvailableTitle(providerId),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                for (final m in models)
                  ListTile(
                    key: Key('opt-chat-model-$m'),
                    dense: true,
                    title: Text(m, style: const TextStyle(fontSize: 13)),
                    onTap: () => Navigator.pop(sheetContext, m),
                  ),
              ],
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
          hint: _locOf(context)
              .openPageHint(routeLabel(_locOf(context), entry.route)),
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
    ];
    if (!mounted) return;
    showCommandPalette(context, actions);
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
      theme: TikoTheme.theme(Brightness.light, settings.accent,
          highContrast: settings.highContrast),
      darkTheme: TikoTheme.theme(Brightness.dark, settings.accent,
          highContrast: settings.highContrast),
      themeMode: settings.themeMode,
      builder: (context, child) {
        final loc = _locOf(context);
        chat.labels = _chatLabels(loc);
        return StatusLabelsScope(
          labels: StatusLabels(
            loading: loc.loadingLabel,
            retry: loc.retryLabel,
            errorPrefix: loc.errorPrefix,
          ),
          child: MarkdownLinkScope(
            onOpenLink: (uri) => unawaited(
              openExternalLink(context, uri),
            ),
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(settings.textScale),
                highContrast: settings.highContrast,
              ),
              child: child ?? const SizedBox.shrink(),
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
                  child: AnimatedBuilder(
                    animation: chat,
                    builder: (context, _) => _body(wide: true),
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
                    builder: (context, _) => _body(wide: false),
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
    if (next == AppRoute.training && trainingStatus == null) {
      unawaited(_loadTraining());
    }
    if (next == AppRoute.integrations) {
      unawaited(_loadIntegrations());
    }
    if (next == AppRoute.agentConfig && agentConfigSnapshot == null) {
      unawaited(_loadAgentConfig());
    }
    if (next == AppRoute.dashboard) {
      unawaited(_loadDigest());
    }
    if (next == AppRoute.runs && runsSnapshot == null) {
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
      return _MorePage(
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
        final chatPage = _ChatPage(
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
        return _DashboardPage(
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
        );
      case AppRoute.approvals:
        return _ApprovalsPage(
          approvals: approvals,
          online: chat.online,
          loading: loadingAdmin,
          onRefresh: refreshAdmin,
          onDecide: (id, ok) async {
            try {
              final decided = await repo.decideApproval(id, ok);
              await refreshAdmin();
              if (!decided && mounted) {
                setState(
                  () => adminError = _locOf(context).approvalStale(id),
                );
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
        );
      case AppRoute.sessions:
        return _SessionsPage(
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
                setState(
                  () => adminError = loc.sessionRenameFailed('$error'),
                );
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
                  () => adminError = _locOf(context).sessionDeleteFailed(
                    '$error',
                  ),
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
                  () => adminError = _locOf(context).sessionPinFailed(
                    '$error',
                  ),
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
                  () => adminError = _locOf(context).sessionArchiveFailed(
                    '$error',
                  ),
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
                  () => adminError = _locOf(context).sessionDuplicateFailed(
                    '$error',
                  ),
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
                  title: Text(
                    _locOf(context).exportConversationTitle(format),
                  ),
                  content: SizedBox(
                    width: 480,
                    child: SingleChildScrollView(
                      child: SelectableText(
                        content.isEmpty ? _locOf(context).emptyContent : content,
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
                  () => adminError = _locOf(context).sessionExportFailed(
                    '$error',
                  ),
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
                  () => adminError = _locOf(context).bulkDeleteFailed(
                    '$error',
                  ),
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
        );
      case AppRoute.events:
        return EventsPage(
          events: events,
          online: chat.online,
          loading: loadingAdmin,
          error: adminError,
          onRefresh: refreshAdmin,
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
          onUpsertProviderConfig: (body) async =>
              (await _upsertProviderConfig(body))!,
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
        return SmartHomePage(repo: repo, online: chat.online);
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
        );
      case AppRoute.runs:
        return RunsPage(
          snapshot: runsSnapshot,
          online: chat.online,
          loading: runsLoading,
          error: runsError,
          onRefresh: _loadRuns,
          teamRuns: teamRunsSnapshot,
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
                setState(
                  () => adminError = loc.memoryDeleteFailed('$error'),
                );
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
          onSetConsent: (action, scope) =>
              _setTrainingConsent(action, scope),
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
          daemonCard: _DaemonStatusCard(),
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

// ——— Chat ———
class _ChatPage extends StatefulWidget {
  const _ChatPage({
    required this.chat,
    required this.sessionKey,
    required this.voice,
    this.voiceReply = false,
    this.multiPane = false,
    this.inspectorVisible = false,
    this.onToggleInspector,
    this.providerSnapshot,
    this.onNewChat,
    this.onSelectProvider,
    this.artifactsListing,
    this.artifactsDir = '',
    this.artifactsLoading = false,
    this.artifactsError,
    this.previewContent,
    this.previewDiff,
    this.previewLoading = false,
    this.previewShowDiff = false,
    this.onLoadArtifacts,
    this.onOpenArtifactDir,
    this.onOpenArtifactFile,
    this.onOpenArtifactDiff,
    this.onCloseArtifactFile,
    this.onListWorkspace,
    this.sessionStartedAt = '',
    this.sessionLabel,
    this.onLoadArtifactImage,
    this.onDownloadArtifact,
    this.onPublishArtifact,
  });
  final ChatController chat;
  final String sessionKey;
  final VoiceService voice;
  final bool voiceReply;
  final bool multiPane;
  final bool inspectorVisible;
  final VoidCallback? onToggleInspector;
  final ProvidersSnapshot? providerSnapshot;
  final VoidCallback? onNewChat;
  final Future<void> Function(String providerId)? onSelectProvider;

  /// C3 Chat-UX: panel file artifacts terintegrasi di chat (read-only).
  final ArtifactsListing? artifactsListing;
  final String artifactsDir;
  final bool artifactsLoading;
  final String? artifactsError;
  final ArtifactContent? previewContent;
  final ArtifactDiff? previewDiff;
  final bool previewLoading;
  final bool previewShowDiff;
  final VoidCallback? onLoadArtifacts;
  final ValueChanged<String>? onOpenArtifactDir;
  final ValueChanged<String>? onOpenArtifactFile;
  final ValueChanged<String>? onOpenArtifactDiff;
  final VoidCallback? onCloseArtifactFile;

  /// SETTINGS-CONTEXT-REFS: daftar path file workspace untuk autocomplete
  /// chip `@file:`/`@dir:` di composer (null = autocomplete nonaktif).
  final Future<List<String>> Function(String dir)? onListWorkspace;

  /// Hermes S7: binding panel artifacts ke sesi — waktu mulai sesi aktif
  /// untuk filter "Sesi ini", loader gambar inline, unduh, dan publish.
  final String sessionStartedAt;
  final String? sessionLabel;
  final Future<List<int>?> Function(String path)? onLoadArtifactImage;
  final void Function(String path)? onDownloadArtifact;
  final void Function(String path)? onPublishArtifact;

  @override
  State<_ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<_ChatPage> {
  late final ScrollController _scrollController;
  bool _filesOpen = false;
  /// Pencarian dalam sesi chat (Chat-UX P1): bar filter di bawah header;
  /// daftar pesan disaring ke pesan cocok saat query non-kosong.
  bool _searchOpen = false;
  String _searchQuery = '';

  /// UX-polish: tombol lompat ke bawah muncul saat user scroll jauh ke atas.
  bool _showJumpToBottom = false;


  /// P0 fix atribusi feedback: 👍/👎 hanya untuk turn terakhir dan sekali
  /// per turn — direset saat turn baru mulai (busy).
  bool? _feedbackSent;

  /// P0 fix performa: hasil parse+decode lampiran dicache per raw JSON
  /// (LRU 32 entri) agar tidak re-decode base64 setiap frame streaming.
  final Map<String, List<({String mime, String name, Uint8List? bytes})>>
  _attachmentCache = {};

  /// C3: buka/tutup panel file; panel pertama kali dibuka memicu muat
  /// daftar artifacts bila belum ada.
  void _toggleFilesPane() {
    final opening = !_filesOpen;
    setState(() => _filesOpen = opening);
    if (opening) widget.onLoadArtifacts?.call();
  }

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    widget.chat.addListener(_onChatChanged);
    _scrollController.addListener(_onScroll);
  }

  void _onChatChanged() {
    _followLatestMessage();
    if (widget.chat.busy && _feedbackSent != null) {
      setState(() => _feedbackSent = null);
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final show =
        position.hasContentDimensions &&
        position.maxScrollExtent - position.pixels > 240;
    if (show != _showJumpToBottom) {
      setState(() => _showJumpToBottom = show);
    }
  }

  void _jumpToBottom() {
    if (!_scrollController.hasClients) return;
    final target = _scrollController.position.maxScrollExtent;
    if (prefersReducedMotion(context)) {
      _scrollController.jumpTo(target);
      return;
    }
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
  }

  String _formatTs(String iso) {
    final time = DateTime.tryParse(iso);
    if (time == null) return iso;
    return '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}';
  }

  void _followLatestMessage() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final shouldFollow =
        !position.hasContentDimensions ||
        position.maxScrollExtent - position.pixels <= 120;
    if (!shouldFollow) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final target = _scrollController.position.maxScrollExtent;
      if (prefersReducedMotion(context)) {
        _scrollController.jumpTo(target);
        return;
      }
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  /// Voice UI: setelah turn selesai, bacakan balasan assistant terakhir
  /// bila preferensi "balasan suara" aktif.
  Future<void> _onSend(
    String text,
    List<ChatAttachmentPayload> attachments,
  ) async {
    await widget.chat.send(
      text,
      sessionKey: widget.sessionKey,
      attachments: attachments,
    );
    if (!mounted || !widget.voiceReply) return;
    final reply = VoiceService.speakableReply(widget.chat.messages);
    if (reply == null) return;
    await widget.voice.speak(reply);
  }

  /// R1 (UX agent, Amershi et al. CHI 2019 — easy undo): kirim chat command
  /// `/undo` runtime untuk memulihkan checkpoint batch terakhir sesi ini.
  void _onUndoTurn() {
    unawaited(
      widget.chat.send('/undo', sessionKey: widget.sessionKey),
    );
  }

  /// C1 UX: tombol "Salin" per pesan assistant — salin teks mentah
  /// (termasuk markdown) ke clipboard, feedback lewat SnackBar.
  /// LEARN-01: feedback 👍/👎 turn aktif — skill yang dipakai turn terakhir
  /// dinilai (registry sink durabel) + ledger self-evolution.
  Future<void> _sendTurnFeedback(bool positive) async {
    try {
      await widget.chat.repo.sendSessionFeedback(
        widget.chat.activeSessionKey,
        positive,
      );
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() => _feedbackSent = positive);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          positive
              ? _locOf(context).feedbackSentGood
              : _locOf(context).feedbackSentBad,
        ),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  /// Ekspor percakapan aktif (markdown) langsung dari header chat — pola
  /// sama dengan ekspor di halaman Sessions: dialog pratinjau + salin.
  Future<void> _exportCurrentSession() async {
    final messenger = ScaffoldMessenger.of(context);
    final loc = AppLocalizations.of(context)!;
    try {
      final content = await widget.chat.repo.exportSession(
        widget.sessionKey,
        format: 'md',
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(loc.exportTitleMd),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: SelectableText(
                content.isEmpty ? loc.emptyContent : content,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
          ),
          actions: [
            TextButton.icon(
              key: const Key('btn-chat-export-copy'),
              onPressed: () => Clipboard.setData(ClipboardData(text: content)),
              icon: const Icon(Icons.copy, size: 16),
              label: Text(loc.copyToClipboard),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(loc.close),
            ),
          ],
        ),
      );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text(loc.exportFailed('$error'))),
      );
    }
  }

  Future<void> _copyMessage(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.copiedMessage),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  /// Edit pesan user lalu kirim ulang. Mengedit pesan user TERAKHIR
  /// mengganti turn terakhir secara utuh (branch-on-edit ala ChatGPT):
  /// bubble user + jawaban lamanya dibuang dan prompt baru dikirim dengan
  /// lampiran aslinya. Mengedit pesan lama tetap menambah prompt baru.
  Future<void> _editAndResend(int index, String text) async {
    final edited = await showDialog<String>(
      context: context,
      builder: (dialogContext) =>
          _EditPromptDialog(initialText: text),
    );
    final value = edited?.trim() ?? '';
    if (value.isEmpty || value == text.trim()) return;
    final chat = widget.chat;
    if (chat.busy) return;
    final lastUserIndex = chat.messages.lastIndexWhere(
      (m) => m['role'] == 'user',
    );
    final isLastUser = index == lastUserIndex && index < chat.messages.length;
    final attachments = isLastUser
        ? ChatController.attachmentsFromRaw(chat.messages[index]['attachments'])
        : const <ChatAttachmentPayload>[];
    // Ringkasan lampiran ('📎 ...') pada gelembung user adalah label
    // turunan, bukan bagian prompt — dibuang sebelum kirim ulang.
    var prompt = value;
    if (attachments.isNotEmpty) {
      prompt = value
          .split('\n')
          .where((line) => !line.trimLeft().startsWith('\u{1F4CE}'))
          .join('\n')
          .trim();
    }
    if (prompt.isEmpty) return;
    if (isLastUser) {
      chat.messages.removeRange(index, chat.messages.length);
      await chat.send(
        prompt,
        sessionKey: widget.sessionKey,
        attachments: attachments,
      );
    } else {
      await _onSend(prompt, const []);
    }
  }

  /// Voice UI: tombol "dengarkan" per pesan assistant; bila sedang berbicara,
  /// tap menghentikan TTS.
  void _speakOrStop(String text) {
    final voice = widget.voice;
    if (voice.speaking) {
      unawaited(voice.stopSpeaking());
      return;
    }
    unawaited(
      voice.speak(text).catchError((Object error) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(
          SnackBar(content: Text(_locOf(context).ttsUnavailable('$error'))),
        );
      }),
    );
  }

  /// C3: chip `@file:` — logika parsingnya di `collectFileRefs`
  /// (chat_artifact_panel.dart); karakter berisiko dilewati fail-closed.
  List<String> _collectFileRefs(String text) => collectFileRefs(text);

  /// Pratinjau lampiran user (`message['attachments']` JSON daftar
  /// {name, mime, data_base64}). Gambar dirender sebagai thumbnail
  /// `Image.memory`; lampiran non-gambar tampil sebagai pill nama file.
  /// Hasil parse+decode di-cache per raw JSON agar rebuild streaming tidak
  /// meng-decode ulang base64 setiap frame.
  List<({String mime, String name, Uint8List? bytes})> _parsedAttachments(
    String raw,
  ) {
    final cached = _attachmentCache[raw];
    if (cached != null) return cached;
    final List<dynamic> parsed;
    try {
      parsed = jsonDecode(raw) as List<dynamic>;
    } catch (_) {
      return const [];
    }
    final out = <({String mime, String name, Uint8List? bytes})>[];
    for (final entry in parsed) {
      if (entry is! Map) continue;
      final mime = '${entry['mime'] ?? ''}';
      final name = '${entry['name'] ?? ''}';
      Uint8List? bytes;
      if (mime.startsWith('image/')) {
        try {
          bytes = base64Decode('${entry['data_base64'] ?? ''}');
        } catch (_) {
          bytes = null;
        }
        if (bytes != null && bytes.isEmpty) bytes = null;
      }
      out.add((mime: mime, name: name, bytes: bytes));
    }
    if (_attachmentCache.length > 32) {
      _attachmentCache.remove(_attachmentCache.keys.first);
    }
    _attachmentCache[raw] = out;
    return out;
  }

  List<Widget> _attachmentVisuals(Map<String, String> message, int i) {
    final raw = message['attachments'];
    if (raw == null || raw.isEmpty) return const [];
    final attachments = _parsedAttachments(raw);
    final visuals = <Widget>[];
    for (var j = 0; j < attachments.length; j++) {
      final attachment = attachments[j];
      if (attachment.bytes != null) {
        visuals.add(
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
              child: Image.memory(
                key: Key('img-attachment-$i-$j'),
                attachment.bytes!,
                width: 180,
                height: 130,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ),
        );
      } else {
        visuals.add(
          Container(
            key: Key('chip-file-attachment-$i-$j'),
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: context.simpulSurfaceHover,
              borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
              border: Border.all(color: context.simpulBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.insert_drive_file_outlined,
                  size: 14,
                  color: context.simpulMuted,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    attachment.name.isEmpty
                        ? attachment.mime
                        : attachment.name,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: context.simpulMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }
    }
    return visuals;
  }

  /// C3: kartu file yang disentuh tool turn aktif (`message['files']` berupa
  /// daftar {path, changed}); wiring sumbernya menyusul di C4 (WS frames).
  List<Widget> _fileCards(Map<String, String> message, int i) {
    List<ChatFileCardData> parsed;
    try {
      parsed = parseMessageFileCards(message['files']);
    } catch (_) {
      return const [];
    }
    if (parsed.isEmpty) return const [];
    return [
      Container(
        margin: const EdgeInsets.only(bottom: 8),
        constraints: const BoxConstraints(maxWidth: 760),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (var j = 0; j < parsed.length; j++)
              FileCard(
                key: Key('card-file-$i-$j'),
                path: parsed[j].path,
                changed: parsed[j].changed,
                onOpen: widget.onOpenArtifactFile == null
                    ? null
                    : () => widget.onOpenArtifactFile!(parsed[j].path),
                onOpenDiff: widget.onOpenArtifactFile == null
                    ? null
                    : () => _openArtifactDiffView(parsed[j].path),
              ),
          ],
        ),
      ),
    ];
  }

  void _openArtifactDiffView(String path) {
    // Diff langsung dari kartu chat: panel dibuka dengan tampilan diff
    // (turunan _openArtifact via callback root bila tersedia).
    widget.onOpenArtifactDiff?.call(path);
  }

  String _chatProviderLabel() {
    final snapshot = widget.providerSnapshot;
    if (snapshot == null) return 'default';
    final id =
        snapshot.sessionOverrides[widget.sessionKey] ??
        snapshot.defaultId ??
        'default';
    final model = snapshot.sessionModelChoices[widget.sessionKey];
    return model == null ? id : '$id · $model';
  }

  /// Chip pemilih model/provider gaya chat AI modern (GUI-P3): pill kecil
  /// di header chat membuka menu provider yang tersedia untuk sesi ini.
  Widget _chatModelChip(BuildContext context) {
    final snapshot = widget.providerSnapshot;
    final current = _chatProviderLabel();
    return PopupMenuButton<String>(
      key: const Key('btn-chat-provider-picker'),
      tooltip: _locOf(context).pickModelTooltip,
      onSelected: (id) {
        if (id != current) unawaited(widget.onSelectProvider!(id));
      },
      itemBuilder: (context) {
        final defaultId = snapshot?.defaultId;
        return [
          if (defaultId != null && defaultId.isNotEmpty)
            PopupMenuItem<String>(
              value: defaultId,
              child: _providerMenuRow(
                defaultId,
                selected: current == defaultId,
              ),
            ),
          for (final p in snapshot?.providers ?? const [])
            if (p.id != snapshot?.defaultId)
              PopupMenuItem<String>(
                value: p.id,
                child: _providerMenuRow(p.id, selected: current == p.id),
              ),
        ];
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: context.simpulSurfaceHover,
          borderRadius: BorderRadius.circular(SimpulTheme.radiusPill),
          border: Border.all(color: context.simpulBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.tune, size: 14, color: context.simpulMuted),
            const SizedBox(width: 6),
            Text(
              current,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            Icon(Icons.arrow_drop_down, size: 16, color: context.simpulMuted),
          ],
        ),
      ),
    );
  }

  Widget _providerMenuRow(String id, {required bool selected}) {
    return Row(
      children: [
        Icon(selected ? Icons.check : Icons.circle_outlined, size: 14),
        const SizedBox(width: 8),
        Text(id, style: const TextStyle(fontSize: 13)),
      ],
    );
  }

  @override
  void dispose() {
    widget.chat.removeListener(_onChatChanged);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.chat,
      builder: (context, _) => _layoutWithPanel(context, widget.chat),
    );
  }

  /// Indeks pesan yang cocok dengan query pencarian aktif (kosong = semua).
  List<int> get _searchMatches =>
      ChatSearchBar.matchIndices(widget.chat.messages, _searchQuery);

  /// Pencarian aktif — bar terbuka dan query tidak kosong.
  bool get _searchActive => _searchOpen && _searchQuery.trim().isNotEmpty;

  /// C3 Chat-UX: chat dapat memakai panel file di kanan (lebar ≥1100px) atau
  /// overlay penuh (layar sempit). Panel read-only dari data nama yang sama.
  Widget _layoutWithPanel(BuildContext context, ChatController chat) {
    final loc = AppLocalizations.of(context)!;
    final chatColumn = Column(
      children: [
        PageHeader(
          title: 'Chat',
          subtitle: widget.sessionKey,
          online: chat.online,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                key: const Key('btn-chat-search'),
                tooltip: loc.chatSearchTooltip,
                icon: Icon(_searchOpen ? Icons.search_off : Icons.search),
                onPressed: () => setState(() {
                  _searchOpen = !_searchOpen;
                  if (!_searchOpen) _searchQuery = '';
                }),
              ),
              IconButton(
                key: const Key('btn-chat-export'),
                tooltip: loc.exportConversationTooltip,
                icon: const Icon(Icons.ios_share_outlined),
                onPressed: () => unawaited(_exportCurrentSession()),
              ),
              if (widget.onNewChat != null)
                IconButton(
                  key: const Key('btn-chat-new-session'),
                  tooltip: loc.newChatTooltip,
                  icon: const Icon(Icons.add_comment_outlined),
                  onPressed: widget.onNewChat,
                ),
              if (widget.onOpenArtifactFile != null)
                IconButton(
                  key: const Key('btn-chat-files'),
                  tooltip: _filesOpen
                      ? loc.closeFilesPanel
                      : loc.openFilesPanel,
                  icon: Icon(
                    _filesOpen ? Icons.close : Icons.folder_open_outlined,
                  ),
                  onPressed: _toggleFilesPane,
                ),
              if (widget.onSelectProvider != null &&
                  (widget.providerSnapshot?.providers.isNotEmpty ?? false))
                _chatModelChip(context),
              if (widget.multiPane)
                IconButton(
                  tooltip: widget.inspectorVisible
                      ? loc.closeInspector
                      : loc.openInspector,
                  icon: Icon(
                    widget.inspectorVisible
                        ? Icons.chevron_right
                        : Icons.view_column_outlined,
                  ),
                  onPressed: widget.onToggleInspector,
                ),
            ],
          ),
        ),
        if (_searchOpen)
          CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  setState(() {
                    _searchOpen = false;
                    _searchQuery = '';
                  }),
            },
            child: ChatSearchBar(
              query: _searchQuery,
              resultCount: _searchMatches.length,
              totalCount: chat.messages.length,
              hintText: loc.chatSearchHint,
              resultsText: loc.chatSearchResults(_searchMatches.length),
              noResultsText: loc.chatSearchNoResults,
              closeTooltip: loc.chatSearchClose,
              onChanged: (q) => setState(() => _searchQuery = q),
              onClose: () => setState(() {
                _searchOpen = false;
                _searchQuery = '';
              }),
            ),
          ),
        Expanded(
          child: chat.messages.isEmpty
              ? _buildEmptyChat(context, chat)
              : Stack(
                  children: [
                    ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.all(16),
                      itemCount: _searchMatches.length,
                      itemBuilder: (context, i) => _buildMessageItem(
                        context,
                        chat,
                        _searchMatches[i],
                      ),
                    ),
                    if (_showJumpToBottom)
                      Positioned(
                        right: 16,
                        bottom: 12,
                        child: FloatingActionButton.small(
                          key: const Key('btn-scroll-bottom'),
                          tooltip: loc.jumpToLastMessage,
                          onPressed: _jumpToBottom,
                          child: const Icon(Icons.arrow_downward_rounded),
                        ),
                      ),
                  ],
                ),
        ),
        AnimatedSize(
          duration: prefersReducedMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: chat.pendingConfirm == null
              ? const SizedBox(width: double.infinity, height: 0)
              : ApprovalCard(
                  confirm: chat.pendingConfirm!,
                  onAllow: () => chat.respondConfirm(true),
                  onDeny: () => chat.respondConfirm(false),
                ),
        ),
        AnimatedBuilder(
          animation: chat,
          builder: (context, _) => AnimatedSwitcher(
            duration: prefersReducedMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 200),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: TurnProgressStrip(
              key: ValueKey('${chat.busy}:${chat.lastTurnTrace.isNotEmpty}'),
              chat: chat,
              onUndoTurn: chat.busy ? null : _onUndoTurn,
            ),
          ),
        ),
        _Composer(
          onSend: _onSend,
          drafts: chat.drafts,
          sessionKey: widget.sessionKey,
          voice: widget.voice,
          onListWorkspace: widget.onListWorkspace,
          onDraftChanged: widget.chat.notifyDraftsChanged,
        ),
      ],
    );
    if (!_filesOpen || widget.onOpenArtifactFile == null) return chatColumn;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= TikoTheme.desktopBreakpoint;
        final panel = ChatArtifactPanel(
          online: chat.online,
          listing: widget.artifactsListing,
          dir: widget.artifactsDir,
          listingLoading: widget.artifactsLoading,
          listingError: widget.artifactsError,
          preview: widget.previewContent,
          diff: widget.previewDiff,
          previewLoading: widget.previewLoading,
          previewShowDiff: widget.previewShowDiff,
          onOpenDir: widget.onOpenArtifactDir,
          onOpenFile: widget.onOpenArtifactFile,
          onClosePreview: widget.onCloseArtifactFile,
          onRefresh: widget.onLoadArtifacts,
          sessionStartedAt: widget.sessionStartedAt,
          sessionLabel: widget.sessionLabel,
          sessionRefs: [
            for (final message in chat.messages)
              ...collectFileRefs(message['content'] ?? ''),
          ],
          onLoadImage: widget.onLoadArtifactImage,
          onDownload: widget.onDownloadArtifact,
          onPublish: widget.onPublishArtifact,
        );
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: chatColumn),
              SizedBox(width: 380, child: Material(child: panel)),
            ],
          );
        }
        return Stack(
          children: [
            Positioned.fill(child: chatColumn),
            Positioned.fill(child: Material(child: panel)),
          ],
        );
      },
    );
  }

  /// Empty state chat: saat daemon offline tampilkan state "tidak
  /// terjangkau" (bukan starter prompt yang tidak bisa jalan); saat online,
  /// tampilkan starter prompt spesifik (pola empty-state produk AI modern).
  Widget _buildEmptyChat(BuildContext context, ChatController chat) {
    final loc = AppLocalizations.of(context)!;
    if (!chat.online) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.cloud_off_outlined, size: 44, color: context.simpulMuted),
            const SizedBox(height: 14),
            Text(
              loc.daemonUnreachable,
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              loc.daemonUnreachableHint,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: context.simpulMuted),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              key: const Key('btn-check-online'),
              onPressed: () => unawaited(chat.checkOnline()),
              icon: const Icon(Icons.refresh, size: 16),
              label: Text(loc.checkConnection),
            ),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, emptyConstraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: emptyConstraints.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: context.simpulAccent,
                  borderRadius: BorderRadius.circular(SimpulTheme.radiusLarge),
                ),
                child: const Center(child: TikoMark(size: 34)),
              ),
              const SizedBox(height: 16),
              Text(
                loc.startConversation,
                style: TextStyle(color: context.simpulMuted),
              ),
              const SizedBox(height: 4),
              Text(
                loc.riskyToolApproval,
                style: TextStyle(fontSize: 12, color: context.simpulMuted),
              ),
              const SizedBox(height: 20),
              Text(
                loc.tryStartHere,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: context.simpulMuted,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  _starterPrompt(context, loc.starterSummarizeWorkspace),
                  _starterPrompt(
                    context,
                    loc.starterUnderstandProject,
                  ),
                  _starterPrompt(context, loc.starterAgentStatus),
                  _starterPrompt(
                    context,
                    loc.starterSecurityAudit,
                  ),
                  _starterPrompt(
                    context,
                    loc.starterRecentChanges,
                  ),
                  _starterPrompt(
                    context,
                    loc.starterDailyTasks,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Satu baris pesan chat.
  /// Aksi per pesan (Dengarkan/Salin/Regenerate) hanya untuk bubble
  /// assistant yang bukan placeholder; feedback hanya di turn terakhir
  /// (P0 atribusi); timestamp subtle selalu tampak di bawah bubble;
  /// marker "Dihentikan pengguna" untuk turn yang di-stop.
  Widget _buildMessageItem(BuildContext context, ChatController chat, int i) {
    final loc = AppLocalizations.of(context)!;
    final message = chat.messages[i];
    final user = message['role'] == 'user';
    final isAssistant = message['role'] == 'assistant';
    final messageText = (message['text'] ?? '').toString();
    // Flag eksplisit dari ChatController — bukan string-matching label,
    // supaya perubahan/l10n label placeholder tidak merusak logika.
    final isPlaceholder = message['pending'] == '1';
    final lastAssistantIndex = chat.messages.lastIndexWhere(
      (m) => m['role'] == 'assistant',
    );
    final isLastAssistant = isAssistant && i == lastAssistantIndex;
    final hasPromptBefore = i >= 1 && chat.messages[i - 1]['role'] == 'user';
    final speakable = isAssistant
        ? VoiceService.speakableReply([message])
        : null;
    final fileRefs = widget.onOpenArtifactFile == null
        ? const <String>[]
        : _collectFileRefs(messageText);
    final ts = message['ts'] ?? '';
    final actions = <Widget>[
      if (isAssistant &&
          !isPlaceholder &&
          speakable != null &&
          speakable.isNotEmpty)
        IconButton(
          key: Key('btn-speak-msg-$i'),
          tooltip: widget.voice.speaking ? loc.stopAudio : loc.listen,
          visualDensity: VisualDensity.compact,
          iconSize: 16,
          color: context.simpulMuted,
          onPressed: () => _speakOrStop(speakable),
          icon: Icon(
            widget.voice.speaking ? Icons.stop : Icons.volume_up_outlined,
          ),
        ),
      if (user && messageText.trim().isNotEmpty)
        IconButton(
          key: Key('btn-edit-msg-$i'),
          tooltip: loc.editResend,
          visualDensity: VisualDensity.compact,
          iconSize: 16,
          color: context.simpulMuted,
          onPressed: () => _editAndResend(i, messageText),
          icon: const Icon(Icons.edit_outlined),
        ),
      if (isAssistant && message['error'] == '1')
        IconButton(
          key: Key('btn-retry-msg-$i'),
          tooltip: loc.retry,
          visualDensity: VisualDensity.compact,
          iconSize: 16,
          color: context.simpulMuted,
          onPressed: chat.retryText == null
              ? null
              : () => unawaited(
                  chat.retryLast(sessionKey: widget.sessionKey),
                ),
          icon: const Icon(Icons.refresh),
        ),
      if (isAssistant &&
          !isPlaceholder &&
          message['error'] != '1' &&
          isLastAssistant &&
          hasPromptBefore &&
          !chat.busy)
        IconButton(
          key: const Key('btn-chat-regenerate'),
          tooltip: loc.regenerateAnswer,
          visualDensity: VisualDensity.compact,
          iconSize: 16,
          color: context.simpulMuted,
          onPressed: () => unawaited(
            chat.regenerateLast(sessionKey: widget.sessionKey),
          ),
          icon: const Icon(Icons.replay_rounded),
        ),
      if (isAssistant && !isPlaceholder && messageText.isNotEmpty)
        IconButton(
          key: Key('btn-copy-msg-$i'),
          tooltip: loc.copyMessage,
          visualDensity: VisualDensity.compact,
          iconSize: 16,
          color: context.simpulMuted,
          onPressed: () => _copyMessage(messageText),
          icon: const Icon(Icons.copy_rounded),
        ),
      if (isAssistant &&
          !isPlaceholder &&
          isLastAssistant &&
          !chat.busy &&
          _feedbackSent == null &&
          messageText.isNotEmpty) ...[
        IconButton(
          key: Key('btn-feedback-up-$i'),
          tooltip: loc.feedbackGood,
          visualDensity: VisualDensity.compact,
          iconSize: 16,
          color: context.simpulMuted,
          onPressed: () => _sendTurnFeedback(true),
          icon: const Icon(Icons.thumb_up_outlined),
        ),
        IconButton(
          key: Key('btn-feedback-down-$i'),
          tooltip: loc.feedbackBad,
          visualDensity: VisualDensity.compact,
          iconSize: 16,
          color: context.simpulMuted,
          onPressed: () => _sendTurnFeedback(false),
          icon: const Icon(Icons.thumb_down_outlined),
        ),
      ],
    ];
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: Column(
        crossAxisAlignment: user
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(14),
              constraints: const BoxConstraints(maxWidth: 760),
              decoration: BoxDecoration(
                color: user
                    ? context.simpulUserBubble
                    : context.simpulBotBubble,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(SimpulTheme.radiusLarge),
                  topRight: const Radius.circular(SimpulTheme.radiusLarge),
                  bottomLeft: Radius.circular(
                    user ? SimpulTheme.radiusLarge : 4,
                  ),
                  bottomRight: Radius.circular(
                    user ? 4 : SimpulTheme.radiusLarge,
                  ),
                ),
              ),
              child: isAssistant
                  ? TikoSurfaceOrMessageView(
                      text: messageText,
                      highlightQuery: _searchActive ? _searchQuery : null,
                      onAction: (actionId, values) {
                        unawaited(
                          chat.sendUiAction(
                            actionId,
                            values,
                            sessionKey: widget.sessionKey,
                          ),
                        );
                      },
                      onSurfaceAction: (surfaceId, actionName, payload) {
                        unawaited(
                          chat.sendUiAction(
                            actionName,
                            payload,
                            sessionKey: widget.sessionKey,
                            surfaceId: surfaceId,
                          ),
                        );
                      },
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: user
                          ? CrossAxisAlignment.end
                          : CrossAxisAlignment.start,
                      children: [
                        ..._attachmentVisuals(message, i),
                        if (_searchActive)
                          SelectableText.rich(
                            TextSpan(
                              children: ChatSearchBar.highlightSpans(
                                messageText,
                                _searchQuery,
                                SimpulTheme.body,
                                SimpulTheme.body.copyWith(
                                  backgroundColor:
                                      context.simpulSurfaceSelected.withValues(
                                    alpha: 0.7,
                                  ),
                                ),
                              ),
                            ),
                          )
                        else
                          SelectableText(messageText, style: SimpulTheme.body),
                      ],
                    ),
          ),
          if (!user && (message['interrupted'] ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.front_hand_outlined,
                    size: 13,
                    color: context.simpulWarn,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    loc.stoppedByUser,
                    style: TextStyle(fontSize: 11, color: context.simpulWarn),
                  ),
                ],
              ),
            ),
          ..._fileCards(message, i),
          for (var j = 0; j < fileRefs.length; j++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ActionChip(
                key: Key('chip-file-ref-$i-$j'),
                visualDensity: VisualDensity.compact,
                label: Text(
                  '@file:${fileRefs[j]}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                  ),
                ),
                onPressed: () => widget.onOpenArtifactFile!(fileRefs[j]),
              ),
            ),
          if (ts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                _formatTs(ts),
                style: TextStyle(fontSize: 11, color: context.simpulMuted),
              ),
            ),
          if (actions.isNotEmpty)
            Wrap(spacing: 0, runSpacing: 0, children: actions),
          if (isAssistant &&
              isLastAssistant &&
              !isPlaceholder &&
              chat.lastTurnUsage != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                _formatUsage(loc, chat.lastTurnUsage!),
                key: const Key('text-turn-usage'),
                style: TextStyle(fontSize: 11, color: context.simpulMuted),
              ),
            ),
          if (isAssistant &&
              isLastAssistant &&
              !isPlaceholder &&
              !chat.busy &&
              hasPromptBefore &&
              _variantsOf(chat.messages[i - 1]).length > 1)
            Builder(
              builder: (context) {
                final variants = _variantsOf(chat.messages[i - 1]);
                final index = _variantIndexOf(chat.messages[i], variants);
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: const Key('btn-variant-prev'),
                      tooltip: loc.variantPrev,
                      visualDensity: VisualDensity.compact,
                      iconSize: 14,
                      color: context.simpulMuted,
                      onPressed: index <= 0
                          ? null
                          : () => _cycleVariant(i, -1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Text(
                      '${index + 1}/${variants.length}',
                      key: const Key('text-variant-pos'),
                      style: TextStyle(
                        fontSize: 11,
                        color: context.simpulMuted,
                      ),
                    ),
                    IconButton(
                      key: const Key('btn-variant-next'),
                      tooltip: loc.variantNext,
                      visualDensity: VisualDensity.compact,
                      iconSize: 14,
                      color: context.simpulMuted,
                      onPressed: index >= variants.length - 1
                          ? null
                          : () => _cycleVariant(i, 1),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                );
              },
            ),
          if (_feedbackSent != null &&
              isAssistant &&
              isLastAssistant &&
              !chat.busy)
            Text(
              _feedbackSent! ? loc.feedbackSentGood : loc.feedbackSentBad,
              style: TextStyle(fontSize: 11, color: context.simpulMuted),
            ),
        ],
      ),
    );
  }

  /// Varian jawaban turn: daftar seluruh jawaban yang pernah dihasilkan
  /// untuk prompt user ini (JSON dititipkan di pesan user oleh controller).
  List<String> _variantsOf(Map<String, String> user) {
    final raw = user['variants'];
    if (raw == null || raw.isEmpty) return const [];
    try {
      return [for (final v in jsonDecode(raw) as List<dynamic>) '$v'];
    } catch (_) {
      // best-effort
      return const [];
    }
  }

  int _variantIndexOf(Map<String, String> assistant, List<String> variants) {
    final parsed = int.tryParse(assistant['variantIndex'] ?? '');
    if (parsed != null && parsed >= 0 && parsed < variants.length) {
      return parsed;
    }
    final text = (assistant['text'] ?? '').toString();
    final byText = variants.indexOf(text);
    return byText >= 0 ? byText : variants.length - 1;
  }

  /// Navigasi carousel varian jawaban: tampilkan varian lain tanpa mengirim
  /// ulang prompt. Index aktif disimpan di pesan assistant.
  void _cycleVariant(int assistantIndex, int delta) {
    final chat = widget.chat;
    if (assistantIndex < 1 || chat.busy) return;
    final variants = _variantsOf(chat.messages[assistantIndex - 1]);
    if (variants.isEmpty) return;
    final current = _variantIndexOf(chat.messages[assistantIndex], variants);
    final next = (current + delta).clamp(0, variants.length - 1);
    setState(() {
      chat.messages[assistantIndex]['text'] = variants[next];
      chat.messages[assistantIndex]['variantIndex'] = '$next';
    });
  }

  /// Ringkasan usage token turn terakhir: total + rincian prompt/completion
  /// bila daemon mengirimkannya (frame `chat.usage`).
  String _formatUsage(AppLocalizations loc, Map<String, int> usage) {
    final buffer = StringBuffer(loc.tokenCount(usage['tokens'] ?? 0));
    final prompt = usage['prompt'];
    final completion = usage['completion'];
    if (prompt != null && completion != null) {
      buffer.write(' · prompt $prompt · completion $completion');
    }
    return buffer.toString();
  }

  Widget _starterPrompt(BuildContext context, String prompt) {
    return ActionChip(
      avatar: Icon(
        Icons.auto_awesome_outlined,
        size: 15,
        color: context.simpulAccent,
      ),
      label: Text(prompt),
      onPressed: () => unawaited(_onSend(prompt, const [])),
    );
  }
}

/// Dialog edit prompt. Controller dimiliki dialog (dispose saat unmount)
/// agar tidak dipakai setelah dispose saat animasi tutup dialog berjalan.
class _EditPromptDialog extends StatefulWidget {
  const _EditPromptDialog({required this.initialText});

  final String initialText;

  @override
  State<_EditPromptDialog> createState() => _EditPromptDialogState();
}

class _EditPromptDialogState extends State<_EditPromptDialog> {
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller.text = widget.initialText;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(loc.editPromptTitle),
      content: TextField(
        controller: _controller,
        autofocus: true,
        minLines: 2,
        maxLines: 6,
        decoration: InputDecoration(hintText: loc.rewritePromptHint),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(loc.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text(loc.resend),
        ),
      ],
    );
  }
}

class _Composer extends StatefulWidget {
  const _Composer({
    required this.onSend,
    required this.drafts,
    required this.sessionKey,
    this.voice,
    this.onListWorkspace,
    this.onDraftChanged,
  });
  final Future<void> Function(String, List<ChatAttachmentPayload>) onSend;
  final Map<String, String> drafts;
  final String sessionKey;
  final VoiceService? voice;
  final Future<List<String>> Function(String dir)? onListWorkspace;

  /// Dipanggil tiap draft berubah (setelah ditulis ke [drafts]) agar host
  /// dapat memicu persistensi.
  final VoidCallback? onDraftChanged;
  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final c = TextEditingController();
  bool busy = false;
  VoiceService? _ownedVoice;
  final attachments = <ChatAttachmentPayload>[];

  /// SETTINGS-CONTEXT-REFS: chip visual + autocomplete `@file:`/`@dir:`/
  /// `@url:`/`@git:` saat mengetik. Entri workspace di-fetch debounced via
  /// [widget.onListWorkspace] dan dicache per direktori.
  List<ContextRefToken> _contextRefs = const [];
  ContextRefSuggestion _suggestion = const ContextRefSuggestion();
  Timer? _entriesDebounce;
  List<String> _workspaceEntries = const [];
  String _entriesDir = '';

  VoiceService get voice => widget.voice ?? _ownedVoice!;

  @override
  void initState() {
    super.initState();
    if (widget.voice == null) _ownedVoice = VoiceService();
    c.text = widget.drafts[widget.sessionKey] ?? '';
    c.addListener(_onTextChanged);
    _onTextChanged();
  }

  @override
  void didUpdateWidget(_Composer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final draft = widget.drafts[widget.sessionKey] ?? '';
    if (oldWidget.sessionKey != widget.sessionKey) {
      c.text = draft;
      c.selection = TextSelection.collapsed(offset: c.text.length);
      _onTextChanged();
    } else if (draft != c.text && draft.isNotEmpty) {
      // Draft dimuat asinkron dari storage: sinkronkan field. Draft kosong
      // tidak pernah menghapus teks yang sedang diketik pengguna.
      c.text = draft;
      c.selection = TextSelection.collapsed(offset: c.text.length);
    }
  }

  void _onTextChanged() {
    widget.drafts[widget.sessionKey] = c.text;
    widget.onDraftChanged?.call();
    final caret = c.selection.baseOffset;
    final text = c.text;
    setState(() {
      _contextRefs = parseContextRefs(text);
      _suggestion = caret >= 0 && caret <= text.length
          ? suggestAt(text, caret)
          : const ContextRefSuggestion();
    });
    _maybeLoadEntries(_suggestion);
  }

  void _maybeLoadEntries(ContextRefSuggestion suggestion) {
    final callback = widget.onListWorkspace;
    if (callback == null) return;
    final kind = suggestion.activeKind;
    if (kind != 'file' && kind != 'dir') return;
    final prefix = suggestion.targetPrefix;
    final slash = prefix.lastIndexOf('/');
    final dir = slash < 0 ? '' : prefix.substring(0, slash);
    if (dir == _entriesDir) return;
    _entriesDebounce?.cancel();
    _entriesDebounce = Timer(const Duration(milliseconds: 180), () {
      unawaited(_loadEntries(dir, callback));
    });
  }

  Future<void> _loadEntries(
    String dir,
    Future<List<String>> Function(String) fetch,
  ) async {
    try {
      final entries = await fetch(dir);
      if (!mounted) return;
      setState(() {
        _entriesDir = dir;
        _workspaceEntries = entries;
      });
    } catch (_) {
      // Listing workspace gagal: autocomplete tetap jalan tanpa entri.
    }
  }

  int get _caret {
    final offset = c.selection.baseOffset;
    return offset < 0 ? c.text.length : offset;
  }

  /// Pasangan (path penuh, label) saran workspace sesuai kind aktif.
  /// Path relatif terhadap [_entriesDir].
  List<(String, String)> get _entrySuggestions {
    final suggestion = _suggestion;
    final kind = suggestion.activeKind;
    if (kind != 'file' && kind != 'dir') return const [];
    final dir = _entriesDir;
    final prefix = suggestion.targetPrefix;
    var rel = prefix;
    if (dir.isNotEmpty) {
      if (prefix.startsWith('$dir/')) {
        rel = prefix.substring(dir.length + 1);
      } else {
        return const [];
      }
    }
    final lower = rel.toLowerCase();
    final files = [
      for (final e in _workspaceEntries)
        if (e.toLowerCase().startsWith(lower)) e,
    ];
    if (kind == 'file') return [for (final f in files) (f, f)];
    return [for (final d in parentDirsOf(files)) (d, d)];
  }

  /// Sisipkan newline pada posisi caret (Shift+Enter) tanpa mengirim pesan.
  void _insertNewline() {
    final caret = _caret;
    c.value = c.value.copyWith(
      text: c.text.replaceRange(caret, caret, '\n'),
      selection: TextSelection.collapsed(offset: caret + 1),
    );
  }

  void _removeContextRef(ContextRefToken token) {
    final text = removeRange(c.text, token.start, token.end);
    final collapsed = text.replaceAll(RegExp(r'\s{2,}'), ' ');
    final caret = token.start.clamp(0, collapsed.length);
    c.value = c.value.copyWith(
      text: collapsed,
      selection: TextSelection.collapsed(offset: caret),
    );
  }

  /// Sisipkan token builtin (`@file:`, `@git:diff`, ...) — mengganti partial
  /// `@fi` bila caret masih menempel, atau menyisipkan posisi caret.
  void _insertBuiltin(String token) {
    final caret = _caret;
    if (caret > 0) {
      final at = c.text.lastIndexOf('@', caret - 1);
      if (at >= 0) {
        final partial = c.text.substring(at, caret);
        if (partial.length >= 2 &&
            !partial.contains(' ') &&
            !partial.contains(':')) {
          c.value = c.value.copyWith(
            text: c.text.replaceRange(at, caret, token),
            selection: TextSelection.collapsed(offset: at + token.length),
          );
          return;
        }
      }
    }
    c.value = c.value.copyWith(
      text: c.text.replaceRange(caret, caret, token),
      selection: TextSelection.collapsed(offset: caret + token.length),
    );
  }

  /// Terima saran path workspace: ganti target token aktif dengan path
  /// penuh, kind (`@file:`/`@dir:`) dipertahankan.
  void _acceptEntry(String path) {
    final active = activeTokenAt(c.text, _caret);
    if (active == null) return;
    final targetStart = active.start + active.kind.length + 2;
    c.value = c.value.copyWith(
      text: c.text.replaceRange(targetStart, active.end, path),
      selection: TextSelection.collapsed(offset: targetStart + path.length),
    );
  }

  IconData _refIcon(String kind) => switch (kind) {
    'file' => Icons.insert_drive_file_outlined,
    'dir' => Icons.folder_outlined,
    'url' => Icons.link,
    _ => Icons.merge,
  };

  Widget? _buildSuggestionRow(BuildContext context) {
    if (busy) return null;
    final loc = AppLocalizations.of(context)!;
    final builtins = _suggestion.builtins;
    final entries = _entrySuggestions;
    if (builtins.isEmpty && entries.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
      child: SizedBox(
        height: 36,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final b in builtins)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ActionChip(
                  key: Key('chip-suggest-builtin-$b'),
                  label: Text(b, style: const TextStyle(fontSize: 12)),
                  tooltip: loc.insertFormat(b),
                  onPressed: () => _insertBuiltin(b),
                ),
              ),
            for (final (path, label) in entries.take(12))
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ActionChip(
                  key: Key('chip-suggest-entry-$label'),
                  label: Text(label, style: const TextStyle(fontSize: 12)),
                  tooltip: path,
                  onPressed: () => _acceptEntry(path),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// C2 Chat-UX: pilih lampiran (Web: input file native browser; platform
  /// lain gagal jujur dan mengarahkan ke referensi `@file:`).
  Future<void> _pickAttachments() async {
    try {
      final picked = await pickChatAttachments();
      if (!mounted || picked.isEmpty) return;
      setState(
        () => attachments.addAll([
          for (final p in picked)
            ChatAttachmentPayload(
              name: p.name,
              mime: p.mime,
              dataBase64: p.dataBase64,
            ),
        ]),
      );
    } on AttachmentPickerException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    } on UnsupportedError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('${e.message}')));
      }
    }
  }

  void _removeAttachment(int index) {
    setState(() => attachments.removeAt(index));
  }

  /// Voice UI: toggle dikte; hasil final STT mengganti isi text field agar
  /// pengguna masih bisa menyunting sebelum mengirim.
  Future<void> _toggleMic() async {
    try {
      await voice.toggleListening(
        onFinal: (text) {
          if (!mounted || text.trim().isEmpty) return;
          c.text = text.trim();
        },
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(
          SnackBar(content: Text(_locOf(context).voiceUnavailable('$error'))),
        );
      }
    }
  }

  @override
  void dispose() {
    _entriesDebounce?.cancel();
    _ownedVoice
      ?..stopListening()
      ..stopSpeaking()
      ..dispose();
    c.dispose();
    super.dispose();
  }

  Future<void> _submit(String value) async {
    final text = value.trim();
    if (text.isEmpty || busy) return;
    setState(() => busy = true);
    try {
      await widget.onSend(text, List.of(attachments));
      if (!mounted) return;
      // Field dibersihkan hanya bila isinya masih persis teks yang
      // dikirim — teks baru yang diketik pengguna saat turn berjalan
      // tidak boleh hilang.
      if (c.text.trim() == text) c.clear();
      setState(attachments.clear);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(
          SnackBar(content: Text(_locOf(context).sendMessageFailed('$error'))),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        border: Border(top: BorderSide(color: context.simpulBorder)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: AnimatedBuilder(
            animation: voice,
            builder: (context, _) {
              return Container(
                decoration: BoxDecoration(
                  color: context.simpulSurfaceHover,
                  borderRadius: BorderRadius.circular(SimpulTheme.radiusPill),
                  border: Border.all(color: context.simpulBorder),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (attachments.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (var i = 0; i < attachments.length; i++)
                              InputChip(
                                key: Key('chip-attachment-$i'),
                                label: Text(
                                  attachments[i].name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                tooltip:
                                    '${attachments[i].name} • ${attachments[i].mime}',
                                onDeleted: () => _removeAttachment(i),
                              ),
                          ],
                        ),
                      ),
                    if (_contextRefs.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (var i = 0; i < _contextRefs.length; i++)
                              InputChip(
                                key: Key('chip-context-ref-$i'),
                                avatar: Icon(
                                  _refIcon(_contextRefs[i].kind),
                                  size: 16,
                                ),
                                label: Text(
                                  _contextRefs[i].fullLabel,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                tooltip: _locOf(context).contextRefTooltip(
                                  _contextRefs[i].kind,
                                  _contextRefs[i].target,
                                ),
                                onDeleted: () =>
                                    _removeContextRef(_contextRefs[i]),
                              ),
                          ],
                        ),
                      ),
                    if ((_suggestion.builtins.isNotEmpty ||
                            _entrySuggestions.isNotEmpty) &&
                        !busy)
                      _buildSuggestionRow(context)!,
                    Row(
                      children: [
                        IconButton(
                          key: const Key('btn-slash-help'),
                          tooltip: loc.slashHelpTooltip,
                          onPressed: busy
                              ? null
                              : () => showSlashCommandHelp(context),
                          icon: const Icon(Icons.terminal),
                        ),
                        IconButton(
                          key: const Key('btn-attach'),
                          tooltip: loc.attachTooltip,
                          onPressed: busy ? null : _pickAttachments,
                          icon: const Icon(Icons.attach_file),
                        ),
                        IconButton(
                          key: const Key('btn-voice-mic'),
                          tooltip: voice.listening
                              ? loc.dictationStop
                              : loc.dictationStart,
                          onPressed: _toggleMic,
                          icon: Icon(
                            voice.listening ? Icons.mic : Icons.mic_none,
                            color: voice.listening
                                ? context.simpulDanger
                                : null,
                          ),
                        ),
                        Expanded(
                          child: CallbackShortcuts(
                            bindings: {
                              // Shift+Enter menyisipkan newline agar prompt
                              // multi-baris bisa diketik; Enter polos mengirim
                              // (binding diperlukan — tanpa ini Enter jatuh ke
                              // TextField dan menyisipkan newline, bukan submit).
                              SingleActivator(
                                LogicalKeyboardKey.enter,
                                shift: true,
                              ): _insertNewline,
                              SingleActivator(LogicalKeyboardKey.enter):
                                  () => _submit(c.text),
                              SingleActivator(
                                LogicalKeyboardKey.enter,
                                control: true,
                              ): () =>
                                  _submit(c.text),
                              SingleActivator(
                                LogicalKeyboardKey.enter,
                                meta: true,
                              ): () =>
                                  _submit(c.text),
                            },
                            child: TextField(
                              controller: c,
                              minLines: 1,
                              maxLines: 4,
                              decoration: InputDecoration(
                                hintText: voice.listening
                                    ? loc.listeningHint
                                    : loc.messageHint,
                                helperText:
                                    voice.listening && voice.partial.isNotEmpty
                                    ? voice.partial
                                    : null,
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                isDense: true,
                              ),
                              onSubmitted: (value) => _submit(value),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton.filled(
                          tooltip: loc.sendMessage,
                          onPressed: busy ? null : () => _submit(c.text),
                          icon: busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.send),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Dialog bantuan slash command runtime (GUI-P4): paritas `/help` TUI.
/// Perintah diketik langsung di kolom chat — diproses runtime internal.
Future<void> showSlashCommandHelp(BuildContext context) async {
  final loc = _locOf(context);
  final commands = <(String, String)>[
    ('/btw <pertanyaan>', loc.slashHelpBtw),
    ('/compact', loc.slashHelpCompact),
    ('/plan <tugas>', loc.slashHelpPlan),
    ('/insights [hari]', loc.slashHelpInsights),
    ('/pause [alasan]', loc.slashHelpPause),
    ('/resume', loc.slashHelpResume),
    ('/fast [provider]', loc.slashHelpFast),
    ('/reasoning <mode>', loc.slashHelpReasoning),
    ('/feedback \ud83d\udc4d/\ud83d\udc4e', loc.slashHelpFeedback),
    ('/plan-execute <tujuan>',
        'Susun + eksekusi rencana langkah-per-langkah (opt-in: agent.plan_execute).'),
  ];
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(loc.slashHelpTitle),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                loc.slashHelpIntro,
                style: const TextStyle(height: 1.4),
              ),
              const SizedBox(height: 10),
              for (final (cmd, desc) in commands)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: RichText(
                    text: TextSpan(
                      style: DefaultTextStyle.of(dialogContext).style,
                      children: [
                        TextSpan(
                          text: '$cmd  ',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontFamily: 'monospace',
                          ),
                        ),
                        TextSpan(text: desc),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(loc.closeButton),
        ),
      ],
    ),
  );
}

// ——— Dashboard ———
class _DashboardPage extends StatelessWidget {
  const _DashboardPage({
    required this.status,
    required this.caps,
    required this.capabilitySnapshot,
    required this.doctor,
    required this.events,
    required this.approvals,
    required this.loading,
    required this.error,
    required this.online,
    required this.onRefresh,
    this.digestText,
    this.digestLoading = false,
    this.digestError,
    this.onLoadDigest,
    this.estopSnapshot,
    this.estopLoading = false,
    this.estopError,
    this.onSetEstop,
    this.onRefreshEstop,
    this.insightsReport,
    this.insightsDays = 30,
    this.insightsLoading = false,
    this.insightsError,
    this.onLoadInsights,
  });

  /// Digest harian deterministik (F5) — null = belum dimuat.
  final String? digestText;
  final bool digestLoading;
  final String? digestError;
  final Future<void> Function()? onLoadDigest;

  /// GUI-P4: kartu ESTOP runtime.
  final EstopSnapshot? estopSnapshot;
  final bool estopLoading;
  final String? estopError;
  final Future<bool> Function(bool engaged, String? reason)? onSetEstop;
  final Future<void> Function()? onRefreshEstop;

  /// GUI-P4: kartu insight pemakaian (paritas `/insights [days]` TUI).
  final Map<String, dynamic>? insightsReport;
  final int insightsDays;
  final bool insightsLoading;
  final String? insightsError;
  final Future<void> Function({int? days})? onLoadInsights;

  final Map<String, dynamic>? status;
  final Map<String, dynamic>? caps;
  final CapabilitySnapshot? capabilitySnapshot;
  final List<Map<String, dynamic>> doctor;
  final List<RuntimeEvent> events;
  final List<ApprovalSummary> approvals;
  final bool loading;
  final String? error;
  final bool online;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final loc = _locOf(context);
    final pending = approvals.where((a) => a.isPending).length;
    final routing = RoutingSummary.fromStatus(status);
    return Column(
      children: [
        PageHeader(
          title: loc.dashboardTitle,
          subtitle: online ? 'online' : 'offline',
          online: online,
          trailing: IconButton(
            tooltip: loc.reloadTooltip,
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh),
          ),
        ),
        if (loading) StatusViews.loadingBanner(context),
        if (error != null)
          StatusViews.errorBanner(context, error!, onRetry: onRefresh),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  InfoCard(
                    title: loc.runtimeCard,
                    child: Text(
                      'provider: ${status?['provider'] ?? caps?['provider'] ?? '—'}\n'
                      'memory: ${status?['memory'] ?? caps?['memory'] ?? '—'}\n'
                      'profile: ${status?['resource_profile'] ?? caps?['resource_profile'] ?? '—'}\n'
                      'safe: ${status?['safe_mode'] ?? '—'}\n'
                      'sandbox: ${status?['sandbox'] ?? caps?['sandbox'] ?? '—'}',
                      style: const TextStyle(height: 1.5),
                    ),
                  ),
                  InfoCard(
                    title: loc.capabilityTitle,
                    child: CapabilityStatusSection(
                        snapshot: capabilitySnapshot),
                  ),
                  InfoCard(
                    title: loc.routingCard,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(loc.routingDefaultProvider(routing.defaultProvider)),
                        for (final tier in const ['1', '2', '3'])
                          Text(loc.routingTierMapping(tier, routing.providerForTier(tier))),
                        if (routing.health.isEmpty)
                          Text(
                            loc.noHealthData,
                            style: TextStyle(color: context.simpulMuted),
                          ),
                        for (final e in routing.health.entries)
                          Text(
                            '${e.key}: ${e.value['open'] == true ? loc.circuitOpen : loc.healthy}'
                            ' (${loc.failuresCount((e.value['failures'] ?? 0) as int)})',
                            style: TextStyle(
                              color: e.value['open'] == true
                                  ? context.simpulDanger
                                  : context.simpulMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  InfoCard(
                    title: loc.mcpCard,
                    child: routing.mcpServers.isEmpty
                        ? Text(
                            loc.noMcpServers,
                            style: TextStyle(color: context.simpulMuted),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final s in routing.mcpServers)
                                Text(
                                  '${s['id']} · ${s['type']} · '
                                  '${s['enabled'] == true ? loc.mcpActive : loc.mcpInactive}',
                                  style: TextStyle(
                                    color: s['enabled'] == true
                                        ? null
                                        : context.simpulMuted,
                                  ),
                                ),
                            ],
                          ),
                  ),
                  EstopCard(
                    snapshot: estopSnapshot,
                    loading: estopLoading,
                    error: estopError,
                    onToggle: onSetEstop,
                    onRefresh: onRefreshEstop,
                  ),
                  InsightsCard(
                    report: insightsReport,
                    days: insightsDays,
                    loading: insightsLoading,
                    error: insightsError,
                    onDaysChanged: (days) =>
                        onLoadInsights?.call(days: days),
                    onRefresh: () async {
                      await onLoadInsights?.call();
                    },
                  ),
                  InfoCard(
                    title: loc.digestCardTitle,
                    child: digestLoading
                        ? Text(
                            '…',
                            style: TextStyle(color: context.simpulMuted),
                          )
                        : digestError != null
                            ? Text(
                                digestError!,
                                style:
                                    TextStyle(color: context.simpulDanger),
                              )
                            : Text(
                                (digestText == null || digestText!.isEmpty)
                                    ? loc.digestEmpty
                                    : digestText!,
                                style: const TextStyle(height: 1.4),
                              ),
                  ),
                  InfoCard(
                    title: loc.approvalsCard,
                    child: Text(
                      pending == 0
                          ? loc.noPendingApprovals
                          : loc.pendingDecisionCount(pending),
                      style: TextStyle(
                        color: pending > 0
                            ? context.simpulWarn
                            : context.simpulMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  InfoCard(
                    title: loc.doctorCard,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: doctor.isEmpty
                          ? [
                              Text(
                                '—',
                                style: TextStyle(color: context.simpulMuted),
                              ),
                            ]
                          : doctor
                                .map(
                                  (c) => Text(
                                    '[${c['status']}] ${c['name']}: ${c['detail']}',
                                    style: TextStyle(
                                      color: c['status'] == 'fail'
                                          ? context.simpulDanger
                                          : c['status'] == 'warn'
                                          ? context.simpulWarn
                                          : null,
                                      height: 1.4,
                                    ),
                                  ),
                                )
                                .toList(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                loc.recentEvents,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              ...events
                  .take(20)
                  .map(
                    (e) => ListTile(
                      dense: true,
                      title: Text(e.type),
                      subtitle: Text(e.at),
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}

// ——— Approvals ———
class _ApprovalsPage extends StatelessWidget {
  const _ApprovalsPage({
    required this.approvals,
    required this.online,
    required this.loading,
    required this.onRefresh,
    required this.onDecide,
  });

  final List<ApprovalSummary> approvals;
  final bool online;
  final bool loading;
  final Future<void> Function() onRefresh;
  final Future<void> Function(String id, bool approve) onDecide;

  @override
  Widget build(BuildContext context) {
    final loc = _locOf(context);
    final pending = approvals.where((a) => a.isPending).toList();
    final rest = approvals.where((a) => !a.isPending).toList();
    return Column(
      children: [
        PageHeader(
          title: loc.approvalsCard,
          subtitle: loc.pendingCountSubtitle(pending.length),
          online: online,
          trailing: IconButton(
            tooltip: loc.reloadTooltip,
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh),
          ),
        ),
        Expanded(
          child: loading
              ? StatusViews.skeletonList(context, rows: 6, rowHeight: 60)
              : ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    if (pending.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    loc.noApprovalRequests,
                    style: TextStyle(color: context.simpulMuted),
                  ),
                ),
              ...pending.map(
                (a) => Card(
                  color: context.simpulPanel,
                  child: ListTile(
                    title: Text(
                      '${a.tool} · ${a.risk}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${a.id}\n${a.args}\n${a.createdAt}',
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                    ),
                    isThreeLine: true,
                    trailing: Wrap(
                      spacing: 2,
                      children: [
                        IconButton(
                          tooltip: 'Approve',
                          onPressed: () => onDecide(a.id, true),
                          icon: Icon(
                            Icons.check_circle,
                            color: context.simpulAccent,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Deny',
                          onPressed: () => onDecide(a.id, false),
                          icon: Icon(Icons.cancel, color: context.simpulDanger),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (rest.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
                  child: Text(
                    loc.historySection,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                ...rest
                    .take(30)
                    .map(
                      (a) => ListTile(
                        dense: true,
                        title: Text(
                          '${a.state} · ${a.tool}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${a.id} · ${a.actor}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// ——— Sessions ———
class _SessionsPage extends StatelessWidget {
  const _SessionsPage({
    required this.sessions,
    required this.current,
    required this.online,
    required this.loading,
    required this.error,
    required this.onRefresh,
    required this.onNewChat,
    required this.onSelect,
    required this.onRename,
    required this.onDelete,
    required this.onTogglePin,
    required this.onToggleArchive,
    required this.onDuplicate,
    required this.onExport,
    this.onCompact,
    required this.onBulkDelete,
    this.onSearchMessages,
  });

  final List<SessionSummary> sessions;
  final String current;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function() onRefresh;
  final VoidCallback onNewChat;
  final void Function(String id) onSelect;
  final Future<void> Function(String id, String title) onRename;
  final Future<void> Function(String id) onDelete;
  final Future<void> Function(String id, bool pinned) onTogglePin;
  final Future<void> Function(String id, bool archived) onToggleArchive;
  final Future<void> Function(String id) onDuplicate;
  final Future<void> Function(String id, String format) onExport;
  final Future<void> Function(String id)? onCompact;
  final Future<void> Function(List<String> ids) onBulkDelete;
  final Future<List<Map<String, dynamic>>> Function(
    String query, {
    required int limit,
  })?
  onSearchMessages;

  @override
  Widget build(BuildContext context) {
    return SessionHistoryView(
      sessions: sessions,
      current: current,
      online: online,
      loading: loading,
      error: error,
      onRefresh: onRefresh,
      onNewChat: onNewChat,
      onSelect: onSelect,
      onRename: onRename,
      onDelete: onDelete,
      onTogglePin: onTogglePin,
      onToggleArchive: onToggleArchive,
      onDuplicate: onDuplicate,
      onExport: onExport,
      onCompact: onCompact,
      onBulkDelete: onBulkDelete,
      onSearchMessages: onSearchMessages,
    );
  }
}

// ——— Settings ———
/// Shows the self-contained desktop daemon bootstrap state (Hermes-parity):
/// which daemon the app is using, its home directory and log location.
class _DaemonStatusCard extends StatelessWidget {
  final DaemonConnection? conn = DesktopDaemon.lastConnection;

  @override
  Widget build(BuildContext context) {
    final c = conn;
    final loc = _locOf(context);
    final String modeText;
    final String detail;
    if (c == null) {
      modeText = 'manual';
      detail = loc.daemonManualDetail;
    } else if (c.mode == 'reuse') {
      modeText = loc.daemonReused;
      detail = loc.daemonReusedDetail(c.baseUrl, c.home ?? '');
    } else if (c.mode == 'started') {
      modeText = loc.daemonSpawned;
      detail = loc.daemonSpawnedDetail('${c.pid}', c.home ?? '', c.logPath ?? '');
    } else {
      modeText = c.mode;
      detail = c.home ?? '';
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.simpulBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            loc.daemonLabel(modeText),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            detail,
            style: TextStyle(color: context.simpulMuted, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _MorePage extends StatefulWidget {
  const _MorePage({
    required this.entries,
    required this.onOpenRoute,
    required this.pendingApprovals,
    required this.approvalsLoaded,
    required this.approvalStatusUnavailable,
    required this.online,
  });

  final List<AppRouteInfo> entries;
  final ValueChanged<AppRoute> onOpenRoute;
  final int pendingApprovals;
  final bool approvalsLoaded;
  final bool approvalStatusUnavailable;
  final bool online;

  @override
  State<_MorePage> createState() => _MorePageState();
}

class _MorePageState extends State<_MorePage> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  static const _sectionOrder = [
    'Workspace',
    'Agents',
    'Knowledge',
    'Connections',
    'Control',
    'Settings',
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = _locOf(context);
    final menuEntries = widget.entries
        .where((entry) => !entry.primaryOnMobile)
        .where(
          (entry) =>
              _query.isEmpty ||
              routeLabel(loc, entry.route).toLowerCase().contains(_query),
        )
        .toList();
    return Column(
      children: [
        PageHeader(
          title: loc.moreTitle,
          subtitle: loc.moreSubtitle,
          online: widget.online,
        ),
        if (widget.approvalStatusUnavailable || widget.pendingApprovals > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Card(
              child: ListTile(
                leading: Badge(
                  label: Text(
                    widget.approvalStatusUnavailable
                        ? '!'
                        : '${widget.pendingApprovals}',
                  ),
                  child: Icon(
                    widget.approvalStatusUnavailable
                        ? Icons.warning_amber_rounded
                        : Icons.verified_user_outlined,
                  ),
                ),
                title: Text(
                  widget.approvalStatusUnavailable
                      ? loc.approvalsNeedReview
                      : loc.approvalsWaitingCount(widget.pendingApprovals),
                ),
                subtitle: Text(
                  widget.approvalStatusUnavailable
                      ? widget.approvalsLoaded
                            ? loc.approvalsStaleCount
                            : loc.approvalsStatusUnavailable
                      : loc.approvalsSubtitle,
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => widget.onOpenRoute(AppRoute.approvals),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: TextField(
            controller: _searchController,
            onChanged: (value) =>
                setState(() => _query = value.trim().toLowerCase()),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: loc.searchMenuHint,
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: loc.clearSearchTooltip,
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                      icon: const Icon(Icons.close),
                    ),
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
            children: [
              for (final section in _sectionOrder)
                if (menuEntries.any((entry) => entry.section == section)) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 6),
                    child: Text(
                      section.toUpperCase(),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: context.simpulMuted,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                  for (final entry in menuEntries.where(
                    (e) => e.section == section,
                  ))
                    ListTile(
                      selected: false,
                      leading: entry.route == AppRoute.approvals
                          ? Badge(
                              isLabelVisible:
                                  widget.approvalStatusUnavailable ||
                                  widget.pendingApprovals > 0,
                              label: Text(
                                widget.approvalStatusUnavailable
                                    ? '!'
                                    : '${widget.pendingApprovals}',
                              ),
                              child: Icon(
                                widget.approvalStatusUnavailable
                                    ? Icons.warning_amber_rounded
                                    : entry.icon,
                              ),
                            )
                          : Icon(entry.icon),
                      title: Text(routeLabel(loc, entry.route)),
                      subtitle: entry.route == AppRoute.approvals
                          ? Text(
                              widget.approvalStatusUnavailable
                                  ? widget.approvalsLoaded
                                        ? loc.cannotRefreshCount
                                        : loc.statusUnavailable
                                  : !widget.approvalsLoaded
                                  ? loc.loadingApprovalStatus
                                  : widget.pendingApprovals == 0
                                  ? loc.noActionsWaiting
                                  : loc.actionsWaitingCount(
                                      widget.pendingApprovals,
                                    ),
                            )
                          : null,
                      onTap: () => widget.onOpenRoute(entry.route),
                    ),
                ],
              if (menuEntries.isEmpty)
                StatusViews.empty(context, message: loc.menuNotFound),
            ],
          ),
        ),
      ],
    );
  }
}


