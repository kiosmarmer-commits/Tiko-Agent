import 'dart:async';

import 'package:http/http.dart' as http;

import '../agent_api_client.dart';
import 'api_error.dart';
import 'models.dart';

/// Lapisan repository typed (GUI-P0-03): halaman UI memakai DTO, bukan
/// Map mentah. Test dapat mengganti implementasi ini dengan fake.
abstract class AgentRepository {
  Future<bool> health();
  Future<Map<String, dynamic>> status();
  Future<Map<String, dynamic>> capabilities();

  /// Baris doctor tetap Map karena payload per-check heterogen.
  Future<List<Map<String, dynamic>>> doctor();
  Future<List<SessionSummary>> sessions();
  Future<List<SessionMessage>> sessionMessages(
    String sessionId, {
    int limit,
    int offset,
  });
  Future<bool> deleteSession(String sessionId);
  Future<bool> renameSession(String sessionId, String title);
  Future<bool> updateSession(
    String sessionId, {
    String? title,
    bool? pinned,
    bool? archived,
  });
  Future<int> deleteSessions(List<String> sessionIds);
  Future<SessionSummary?> duplicateSession(String sessionId);
  Future<String> exportSession(String sessionId, {String format});
  Future<List<ApprovalSummary>> approvals();
  Future<bool> decideApproval(String id, bool approve);

  /// Plan gate (docs/61): daftar rencana + keputusan approve/reject.
  /// `decidePlan` mengembalikan record ter-update atau `null` bila rencana
  /// tidak ditemukan/kedaluwarsa (fail-closed).
  Future<List<Map<String, dynamic>>> plans();
  Future<Map<String, dynamic>?> decidePlan(String id, bool approve);
  Future<List<RuntimeEvent>> events();
  Future<List<TaskItem>> tasks();
  Future<TaskItem> addTask(String title);
  Future<TaskItem> taskAction(
    String id,
    String action, {
    String? result,
    String? claimer,
  });
  Future<bool> deleteTask(String id);
  Future<List<LogFileInfo>> logs();
  Future<LogFileContent> logContent(String name);
  Future<List<SkillItem>> skills();
  Future<bool> skillFeedback(String slug, bool positive);
  Future<bool> updateSkillTools(String slug, List<String> tools);
  Future<SkillGateOutcome> evaluateSkill(String slug);
  Future<SkillGateOutcome> approveSkill(String slug);
  Future<SkillGateOutcome> rollbackSkill(String slug);
  Future<List<SkillHistoryEntry>> skillHistory(String slug);
  Future<ProvidersSnapshot> providers();

  /// Live model discovery (Hermes-parity); daftar kosong bila endpoint
  /// tidak mendukung.
  Future<List<String>> providerModels(String providerId);
  Future<bool> setSessionProvider(
    String sessionId,
    String providerArg, {
    String? model,
  });

  /// Provider config wizard (GUI-P0): CRUD entry `providers.chat` via
  /// daemon + probe koneksi. Payload heterogen (upsert/test) → Map.
  Future<ProviderConfigSnapshot> providerConfig();
  Future<Map<String, dynamic>> upsertProviderConfig(Map<String, dynamic> body);
  Future<Map<String, dynamic>> setDefaultProvider(String id);
  Future<List<Map<String, dynamic>>> providerRevisions();
  Future<Map<String, dynamic>> rollbackProviderConfig(int revision);
  Future<Map<String, dynamic>> deleteProviderConfig(String id);
  Future<Map<String, dynamic>> testProviderConnection(
    Map<String, dynamic> body,
  );
  Future<List<ProviderPresetInfo>> providerPresets();
  Future<List<TtsProviderInfo>> ttsProviders();

  /// GUI-P3: hot-reload provider config tanpa restart daemon.
  Future<Map<String, dynamic>> reloadProviders();

  /// MCP config wizard (GUI-P1): CRUD server `mcp.servers` + toggle
  /// enabled per server + toggle tool registry.
  Future<McpConfigSnapshot> mcpConfig();

  /// docs/115: health server MCP read-only (status loader per server).
  Future<McpStatusInfo> mcpHealth();
  Future<Map<String, dynamic>> upsertMcpServer(Map<String, dynamic> body);
  Future<Map<String, dynamic>> deleteMcpServer(String id);
  Future<Map<String, dynamic>> setMcpServerEnabled(String id, bool enabled);
  Future<Map<String, dynamic>> setToolEnabled(String tool, bool enabled);
  Future<PluginsToolsSnapshot> pluginsTools();

  /// Papan swarm (lintas proses): snapshot run orkestra tim dari daemon
  /// terpisah. Null bila belum ada snapshot (404).
  Future<Map<String, dynamic>?> fetchSwarmSnapshot();

  /// MCP marketplace: pencarian registry resmi (read-only) + preview
  /// snippet config untuk satu server.
  Future<Map<String, dynamic>> searchMcpRegistry(
    String query, {
    int limit,
    String? name,
  });
  Future<Map<String, dynamic>> previewMcpRegistry(Map<String, dynamic> body);
  Future<String> setPluginConsent(String plugin, String action);
  Future<Map<String, dynamic>> integrations();
  Future<List<Map<String, dynamic>>> feeds();
  Future<Map<String, dynamic>> addFeed(String url);
  Future<void> deleteFeed(String id);
  Future<Map<String, dynamic>> checkFeed(String id);
  Future<Map<String, dynamic>> digest();
  /// Agent algorithm config (fase 56 fase B): snapshot whitelist + patch
  /// tervalidasi `GET/PATCH /v1/config/agent` — payload dari daemon apa
  /// adanya (section/agent map + revision + restart_required).
  Future<Map<String, dynamic>> agentConfig();
  Future<Map<String, dynamic>> patchAgentConfig(Map<String, dynamic> updates);

  Future<HooksSnapshot> hooks();
  Future<HooksSnapshot> addHook(Map<String, dynamic> body);
  Future<HooksSnapshot> updateHook(int index, Map<String, dynamic> body);
  Future<HooksSnapshot> deleteHook(int index);
  Future<Map<String, dynamic>> testHook(int index);

  /// Tool hooks (GUI-PH, docs/26 §4) — aturan pre/post tool.
  Future<ToolHooksSnapshot> toolHooks();
  Future<ToolHooksSnapshot> addToolHook(Map<String, dynamic> body);
  Future<ToolHooksSnapshot> updateToolHook(
    int index,
    Map<String, dynamic> body,
  );
  Future<ToolHooksSnapshot> deleteToolHook(int index);

  /// Training pipeline AI lokal (T0–T5, docs/21); payload heterogen → Map.
  Future<Map<String, dynamic>> trainingStatus();
  Future<Map<String, dynamic>> setTrainingConsent(
    String action,
    String scope, {
    String actor,
  });
  Future<Map<String, dynamic>> buildTrainingDataset(
    Map<String, dynamic> body,
  );
  Future<Map<String, dynamic>> induceWorkflows(Map<String, dynamic> body);
  Future<Map<String, dynamic>> unlearnTraining(Map<String, dynamic> body);
  Future<ChannelsSnapshot> channels();

  /// GUI-P2: simpan env var channel (gateway.env daemon) — butuh restart.
  Future<Map<String, dynamic>> setChannelEnv(
    String channel,
    Map<String, String> values,
  );

  /// GUI-P2: buat backup snapshot config (tanpa nilai secret).
  Future<Map<String, dynamic>> exportBackup();

  /// GUI-P4 lanjutan: daftar backup config + data tersedia.
  Future<Map<String, dynamic>> backups();

  /// GUI-P4 lanjutan: restore config dari backup snapshot (selektif via
  /// [sections]).
  Future<Map<String, dynamic>> restoreBackup(
    String name, {
    List<String>? sections,
  });

  /// GUI-P4 lanjutan: backup/restore data pengguna (sesi + memori + jobs).
  Future<Map<String, dynamic>> exportDataBackup();
  Future<Map<String, dynamic>> restoreDataBackup(String name);

  /// GUI-P4 lanjutan: isi snapshot backup (base64) untuk diunduh user.
  Future<Map<String, dynamic>> downloadBackup(String name);

  /// GUI-P4: kompaksi manual sesi (paritas `/compact` TUI).
  Future<Map<String, dynamic>> compactSession(String sessionId);

  /// docs/76 — buat paket draft listing marketplace
  /// (`POST /v1/listing/draft`, docs/73 jalur B). Payload heterogen
  /// (paket per platform) -> Map mentah.
  Future<Map<String, dynamic>> createListingDraft(
    Map<String, dynamic> body,
  );

  /// docs/77 — daftar lesson refleksi (`GET /v1/lessons`); payload
  /// heterogen (field lesson) -> Map mentah.
  Future<List<Map<String, dynamic>>> lessons();

  /// docs/77 — distilasi lesson menjadi draft skill
  /// (`POST /v1/lessons/distill`); hasil ringkas -> Map.
  Future<Map<String, dynamic>> distillLessons({int? minReinforce});

  /// GUI-P4: status + engage/release ESTOP runtime.
  Future<EstopSnapshot> estop();
  Future<EstopSnapshot> setEstop(bool engaged, {String? reason});

  /// GUI-P4: laporan insight pemakaian (paritas `/insights [days]` TUI);
  /// payload heterogen (overview/per model/aktivitas) → Map.
  Future<Map<String, dynamic>> insights({int days});

  /// Riset otomatis (Fase D): daftar run + detail laporan + mulai run.
  Future<List<ResearchRunInfo>> researchRuns();
  Future<Map<String, dynamic>?> researchRun(String runId);
  Future<Map<String, dynamic>> startResearch(Map<String, dynamic> body);

  /// Tim bot (Fase C): CRUD tim + mulai eksekusi tim.
  Future<List<TeamDoc>> teams();
  Future<TeamDoc?> createTeam(Map<String, dynamic> body);
  Future<TeamDoc?> updateTeam(String id, Map<String, dynamic> body);
  Future<bool> deleteTeam(String id);
  Future<Map<String, dynamic>> startTeamRun(Map<String, dynamic> body);

  /// A2UI (F14): katalog komponen UI yang diizinkan runtime.
  Future<List<SurfaceCatalogInfo>> surfaceCatalogs();
  Future<SmartHomeSnapshot> smartHome();
  Future<List<SmartDeviceInfo>> smartHomeDevices({String? provider});
  Future<Map<String, dynamic>> smartHomeExecute(
    String provider,
    String deviceId,
    Map<String, dynamic> command,
  );
  Future<List<SmartHomeAutomationRuleInfo>> smartHomeAutomations();
  Future<SmartHomeAutomationRuleInfo> createSmartHomeAutomation(
    Map<String, dynamic> body,
  );
  Future<SmartHomeAutomationRuleInfo?> updateSmartHomeAutomation(
    String id,
    Map<String, dynamic> body,
  );
  Future<bool> deleteSmartHomeAutomation(String id);
  Future<bool> runSmartHomeAutomation(String id);
  Future<List<Map<String, dynamic>>> smartHomeAutomationRuns();
  Future<JobsSnapshot> jobs();
  Future<List<DeadLetterInfo>> deadLetters();
  Future<void> replayDeadLetter(String id);
  Future<void> discardDeadLetter(String id);
  Future<SecuritySnapshot> security();

  /// AI governance draft: snapshot, initialization, incident, dan evaluation.
  Future<Map<String, dynamic>> governanceSnapshot();
  Future<Map<String, dynamic>> initializeGovernance();
  Future<Map<String, dynamic>> createGovernanceIncident(
    Map<String, dynamic> body,
  );
  Future<Map<String, dynamic>> resolveGovernanceIncident(
    String id,
    Map<String, dynamic> body,
  );
  Future<Map<String, dynamic>> recordGovernanceEvaluation(
    Map<String, dynamic> body,
  );
  Future<Map<String, dynamic>> requestDeviceChallenge(String deviceId);
  Future<Map<String, dynamic>> authenticateDevice(
    String deviceId,
    String nonce,
    String signature,
  );

  Future<AuditQueryResult> audit({
    String? tool,
    String? session,
    String? risk,
    String? verdict,
    bool? taint,
    int limit = 50,
    int offset = 0,
  });
  Future<ArtifactsListing> artifacts({String dir = ''});
  Future<ArtifactContent> artifactRead(String path);
  Future<ArtifactDiff> artifactDiff(String path);

  /// Hermes S7: publish/share artifact + unduh byte mentah.
  Future<Map<String, dynamic>> artifactPublish(
    String path, {
    String sessionId = '',
  });
  Future<DownloadedArtifact> artifactDownload(String path);
  Future<Map<String, dynamic>> uploadAsset(
    List<int> bytes,
    String mime, {
    String? filename,
  });
  Future<RunsSnapshot> runInspector();
  Future<Map<String, dynamic>> agentRuns();
  Future<Map<String, dynamic>> resumeAgentRun(String id);
  Future<Map<String, dynamic>> replayAgentRun(String id);
  Future<JobInfo> createJob(Map<String, dynamic> body);
  Future<JobInfo> updateJob(String id, Map<String, dynamic> body);
  Future<bool> deleteJob(String id);
  Future<JobInfo?> runJobNow(String id);
  Future<List<BotProfileItem>> bots();
  Future<BotProfileItem> createBot(Map<String, dynamic> body);
  Future<BotProfileItem> updateBot(String id, Map<String, dynamic> body);
  Future<bool> deleteBot(String id);
  Future<Map<String, String>> botBindings();
  Future<bool> bindBot(String botId, String sessionId);
  Future<bool> unbindBot(String botId, String sessionId);
  Future<List<MemoryFact>> memories();
  Future<bool> deleteMemory(String id);
  Future<bool> reviewMemory(String id, {required bool approve});
  Future<bool> editMemory(
    String id, {
    required String text,
    String? ownerKey,
  });
  Future<List<Map<String, dynamic>>> surfaces({String? sessionKey});
  Future<Map<String, dynamic>?> surface(String surfaceId);
  Future<bool> deleteSurface(String surfaceId);

  /// Laporan run team Fase C untuk DAG view halaman Runs (read-only).
  Future<List<Map<String, dynamic>>> teamRuns();

  /// Mission Control (swarm mode): snapshot live run orkestra tim.
  Future<List<Map<String, dynamic>>> teamLiveRuns();

  /// Mission Control: minta pembatalan kooperatif run tim; false bila run
  /// tidak ditemukan atau sudah selesai.
  Future<bool> cancelTeamRun(String runId);

  /// Papan misi (F21): kartu misi, autopilot, eksekusi, retensi.
  Future<List<Map<String, dynamic>>> missionCards();
  Future<Map<String, dynamic>> missionAutopilot();
  Future<bool> setMissionAutopilotPaused(bool pause);
  Future<Map<String, dynamic>> missionScan();
  Future<bool> missionExecute({String? cardId});
  Future<Map<String, dynamic>> missionRetention();
  Future<bool> missionRetentionReset({String? key});
  Future<CuratedMemoryInfo> curatedMemory();
  Future<CuratedMemoryInfo> setCuratedMemory({required String file, required String text});
  Future<LayersSnapshot> layered({String? query, int? limit});
  Future<LayerEntry> addLayerEntry(Map<String, dynamic> body);
  Future<bool> deleteLayerEntry(String id);
  Future<RagSourcesInfo> ragSources();
  Future<String> sendMessage(
    String text, {
    String sessionKey,
    List<ChatAttachmentPayload> attachments,
  });
  Future<String> submitUiAction(
    String sessionKey,
    String actionId,
    Map<String, dynamic> values, {
    String? surfaceId,
  });
  Stream<Map<String, dynamic>> streamChat(
    String text, {
    String sessionKey,
    List<ChatAttachmentPayload> attachments,
  });

  /// C4 Chat-UX: minta pembatalan turn aktif per-sesi (kooperatif). Return
  /// true bila daemon mengonfirmasi sinyal stop.
  Future<bool> cancelTurn(String sessionKey);

  /// Live push event runtime via WebSocket admin feed (GUI-P2-06).
  Stream<Map<String, dynamic>> runtimeEvents();

  /// Katalog model SEMUA provider (GUI) — user tidak mengisi model manual.
  Future<Map<String, dynamic>> allProviderModels();

  /// Download model di provider Ollama lokal (guard di daemon).
  Future<Map<String, dynamic>> pullProviderModel(
    String providerId,
    String model,
  );

  /// LEARN-01: feedback 👍/👎 tingkat turn (session) — skill metrics
  /// durabel + ledger self-evolution.
  Future<Map<String, dynamic>> sendSessionFeedback(
    String sessionKey,
    bool positive,
  );
}

/// Implementasi HTTP di atas [AgentApiClient]; menerjemahkan kegagalan
/// transport menjadi [ApiError] (network/timeout) tanpa mengubah error lain.
class HttpAgentRepository implements AgentRepository {
  HttpAgentRepository(this._client);

  final AgentApiClient _client;

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on ApiError {
      rethrow;
    } on TimeoutException catch (e) {
      throw ApiError.timeout(e.message ?? 'koneksi timeout');
    } on http.ClientException catch (e) {
      throw ApiError.network(e.message);
    }
  }

  @override
  Future<Map<String, dynamic>> sendSessionFeedback(
    String sessionKey,
    bool positive,
  ) =>
      _guard(() => _client.sendSessionFeedback(sessionKey, positive));

  @override
  Future<Map<String, dynamic>> compactSession(String sessionId) =>
      _guard(() => _client.compactSession(sessionId));

  @override
  Future<Map<String, dynamic>> createListingDraft(
    Map<String, dynamic> body,
  ) =>
      _guard(() => _client.createListingDraft(body));

  @override
  Future<List<Map<String, dynamic>>> lessons() =>
      _guard(_client.listLessons);

  @override
  Future<Map<String, dynamic>> distillLessons({int? minReinforce}) =>
      _guard(() => _client.distillLessons(minReinforce: minReinforce));

  @override
  Future<EstopSnapshot> estop() async => EstopSnapshot.fromMap(
        await _guard(_client.fetchEstop),
      );

  @override
  Future<EstopSnapshot> setEstop(bool engaged, {String? reason}) async =>
      EstopSnapshot.fromMap(
        await _guard(() => _client.setEstop(engaged, reason: reason)),
      );

  @override
  Future<Map<String, dynamic>> insights({int days = 30}) =>
      _guard(() => _client.fetchInsights(days: days));

  @override
  Future<List<ResearchRunInfo>> researchRuns() async =>
      (await _guard(_client.fetchResearchRuns))
          .map(ResearchRunInfo.fromMap)
          .toList();

  @override
  Future<Map<String, dynamic>?> researchRun(String runId) =>
      _guard(() => _client.fetchResearchRun(runId));

  @override
  Future<Map<String, dynamic>> startResearch(Map<String, dynamic> body) =>
      _guard(() => _client.startResearch(body));

  @override
  Future<List<TeamDoc>> teams() async => (await _guard(_client.fetchTeams))
      .map(TeamDoc.fromMap)
      .toList();

  @override
  Future<TeamDoc?> createTeam(Map<String, dynamic> body) =>
      _guard(() => _client.createTeam(body))
          .then((doc) => doc == null ? null : TeamDoc.fromMap(doc));

  @override
  Future<TeamDoc?> updateTeam(String id, Map<String, dynamic> body) =>
      _guard(() => _client.updateTeam(id, body))
          .then((doc) => doc == null ? null : TeamDoc.fromMap(doc));

  @override
  Future<bool> deleteTeam(String id) =>
      _guard(() => _client.deleteTeam(id));

  @override
  Future<Map<String, dynamic>> startTeamRun(Map<String, dynamic> body) =>
      _guard(() => _client.startTeamRun(body));

  @override
  Future<List<SurfaceCatalogInfo>> surfaceCatalogs() async {
    final json = await _guard(_client.fetchSurfaceCatalogs);
    return [
      for (final c in json['catalogs'] as List? ?? const [])
        if (c is Map)
          SurfaceCatalogInfo.fromMap(Map<String, dynamic>.from(c)),
    ];
  }

  @override
  Future<bool> health() => _guard(_client.health);

  @override
  Future<Map<String, dynamic>> status() => _guard(_client.status);

  @override
  Future<Map<String, dynamic>> capabilities() => _guard(_client.capabilities);

  @override
  Future<List<Map<String, dynamic>>> doctor() => _guard(_client.doctor);

  @override
  Future<List<SessionSummary>> sessions() async =>
      (await _guard(_client.listSessions))
          .map(SessionSummary.fromMap)
          .toList();

  @override
  Future<List<SessionMessage>> sessionMessages(
    String sessionId, {
    int limit = 50,
    int offset = 0,
  }) async =>
      (await _guard(() => _client.fetchSessionMessages(
            sessionId,
            limit: limit,
            offset: offset,
          )))
          .map(SessionMessage.fromMap)
          .toList();

  @override
  Future<bool> deleteSession(String sessionId) =>
      _guard(() => _client.deleteSession(sessionId));

  @override
  Future<bool> renameSession(String sessionId, String title) =>
      _guard(() => _client.renameSession(sessionId, title));

  @override
  Future<bool> updateSession(
    String sessionId, {
    String? title,
    bool? pinned,
    bool? archived,
  }) =>
      _guard(() => _client.updateSession(
            sessionId,
            title: title,
            pinned: pinned,
            archived: archived,
          ));

  @override
  Future<int> deleteSessions(List<String> sessionIds) =>
      _guard(() => _client.deleteSessions(sessionIds));

  @override
  Future<SessionSummary?> duplicateSession(String sessionId) =>
      _guard(() => _client.duplicateSession(sessionId));

  @override
  Future<String> exportSession(String sessionId, {String format = 'md'}) =>
      _guard(() => _client.exportSession(sessionId, format: format));

  @override
  Future<List<ApprovalSummary>> approvals() async =>
      (await _guard(_client.listApprovals))
          .map(ApprovalSummary.fromMap)
          .toList();

  @override
  Future<bool> decideApproval(String id, bool approve) =>
      _guard(() => _client.decideApproval(id, approve));

  @override
  Future<List<Map<String, dynamic>>> plans() => _guard(_client.plans);

  @override
  Future<Map<String, dynamic>?> decidePlan(String id, bool approve) =>
      _guard(() => _client.decidePlan(id, approve));

  @override
  Future<List<RuntimeEvent>> events() async => (await _guard(_client.listEvents))
      .map(RuntimeEvent.fromMap)
      .toList();

  @override
  Future<List<TaskItem>> tasks() async =>
      (await _guard(_client.listTasks)).map(TaskItem.fromMap).toList();

  @override
  Future<TaskItem> addTask(String title) async =>
      TaskItem.fromMap(await _guard(() => _client.addTask(title)));

  @override
  Future<TaskItem> taskAction(
    String id,
    String action, {
    String? result,
    String? claimer,
  }) async =>
      TaskItem.fromMap(
        await _guard(
          () => _client.taskAction(
            id,
            action,
            result: result,
            claimer: claimer,
          ),
        ),
      );

  @override
  Future<bool> deleteTask(String id) =>
      _guard(() => _client.deleteTask(id));

  @override
  Future<List<LogFileInfo>> logs() async =>
      (await _guard(_client.listLogs)).map(LogFileInfo.fromMap).toList();

  @override
  Future<LogFileContent> logContent(String name) async =>
      LogFileContent.fromMap(await _guard(() => _client.fetchLogContent(name)));

  @override
  Future<List<SkillItem>> skills() async =>
      (await _guard(_client.listSkills)).map(SkillItem.fromMap).toList();

  @override
  Future<bool> skillFeedback(String slug, bool positive) async {
    final result =
        await _guard(() => _client.sendSkillFeedback(slug, positive));
    return result['recorded'] == true;
  }

  @override
  Future<bool> updateSkillTools(String slug, List<String> tools) async {
    final result =
        await _guard(() => _client.updateSkillTools(slug, tools));
    return result['error'] == null;
  }

  @override
  Future<SkillGateOutcome> evaluateSkill(String slug) async =>
      SkillGateOutcome.fromMap(await _guard(() => _client.evaluateSkill(slug)));

  @override
  Future<SkillGateOutcome> approveSkill(String slug) async =>
      SkillGateOutcome.fromMap(await _guard(() => _client.approveSkill(slug)));

  @override
  Future<SkillGateOutcome> rollbackSkill(String slug) async =>
      SkillGateOutcome.fromMap(await _guard(() => _client.rollbackSkill(slug)));

  @override
  Future<List<SkillHistoryEntry>> skillHistory(String slug) async =>
      (await _guard(() => _client.fetchSkillHistory(slug)))
          .map(SkillHistoryEntry.fromMap)
          .toList();

  @override
  Future<List<BotProfileItem>> bots() async =>
      (await _guard(_client.listBots)).map(BotProfileItem.fromMap).toList();

  @override
  Future<ProvidersSnapshot> providers() async =>
      ProvidersSnapshot.fromMap(await _guard(_client.fetchProviders));

  @override
  @override
  Future<List<String>> providerModels(String providerId) async {
    final json = await _guard(() => _client.fetchProviderModels(providerId));
    final models = json['models'] as List? ?? const [];
    return [for (final m in models) if (m is String) m];
  }

  @override
  Future<bool> setSessionProvider(
    String sessionId,
    String providerArg, {
    String? model,
  }) =>
      _guard(
        () => _client.setSessionProvider(sessionId, providerArg, model: model),
      );

  @override
  Future<ProviderConfigSnapshot> providerConfig() async {
    final snapshot = ProviderConfigSnapshot.fromMap(
      await _guard(_client.fetchProviderConfig),
    );
    try {
      final presets = await providerPresets();
      return ProviderConfigSnapshot(
        defaultId: snapshot.defaultId,
        providers: snapshot.providers,
        presets: presets,
      );
    } catch (_) {
      return snapshot;
    }
  }

  @override
  Future<Map<String, dynamic>> upsertProviderConfig(
    Map<String, dynamic> body,
  ) =>
      _guard(() => _client.upsertProviderConfig(body));

  @override
  Future<Map<String, dynamic>> setDefaultProvider(String id) =>
      _guard(() => _client.setDefaultProvider(id));

  @override
  Future<List<Map<String, dynamic>>> providerRevisions() =>
      _guard(_client.fetchProviderRevisions);

  @override
  Future<Map<String, dynamic>> rollbackProviderConfig(int revision) =>
      _guard(() => _client.rollbackProviderConfig(revision));

  @override
  Future<Map<String, dynamic>> deleteProviderConfig(String id) =>
      _guard(() => _client.deleteProviderConfig(id));

  @override
  Future<Map<String, dynamic>> testProviderConnection(
    Map<String, dynamic> body,
  ) =>
      _guard(() => _client.testProviderConnection(body));

  @override
  Future<Map<String, dynamic>> reloadProviders() =>
      _guard(() => _client.reloadProviders());

  @override
  Future<List<ProviderPresetInfo>> providerPresets() async {
    final json = await _guard(_client.fetchProviderPresets);
    final list = json['presets'] as List? ?? const [];
    return [
      for (final p in list)
        ProviderPresetInfo.fromMap(Map<String, dynamic>.from(p as Map)),
    ];
  }

  @override
  Future<List<TtsProviderInfo>> ttsProviders() async {
    final items = await _guard(_client.fetchTtsProviders);
    return [
      for (final item in items) TtsProviderInfo.fromMap(item),
    ];
  }

  @override
  Future<McpConfigSnapshot> mcpConfig() async =>
      McpConfigSnapshot.fromMap(await _guard(_client.fetchMcpConfig));

  @override
  Future<McpStatusInfo> mcpHealth() async =>
      McpStatusInfo.fromMap(await _guard(_client.fetchMcpHealth));

  @override
  Future<Map<String, dynamic>> upsertMcpServer(Map<String, dynamic> body) =>
      _guard(() => _client.upsertMcpServer(body));

  @override
  Future<Map<String, dynamic>> deleteMcpServer(String id) =>
      _guard(() => _client.deleteMcpServer(id));

  @override
  Future<Map<String, dynamic>> setMcpServerEnabled(String id, bool enabled) =>
      _guard(() => _client.setMcpServerEnabled(id, enabled));

  @override
  Future<Map<String, dynamic>> setToolEnabled(String tool, bool enabled) =>
      _guard(() => _client.setToolEnabled(tool, enabled));

  @override
  Future<Map<String, dynamic>?> fetchSwarmSnapshot() =>
      _guard(_client.fetchSwarmSnapshot);

  @override
  Future<Map<String, dynamic>> searchMcpRegistry(
    String query, {
    int limit = 10,
    String? name,
  }) =>
      _guard(() => _client.searchMcpRegistry(query, limit: limit, name: name));

  @override
  Future<Map<String, dynamic>> previewMcpRegistry(Map<String, dynamic> body) =>
      _guard(() => _client.previewMcpRegistry(body));

  @override
  Future<PluginsToolsSnapshot> pluginsTools() async {
    final snapshot = PluginsToolsSnapshot.fromMap(
      await _guard(_client.fetchPlugins),
    );
    try {
      final health = await mcpHealth();
      return PluginsToolsSnapshot(
        plugins: snapshot.plugins,
        tools: snapshot.tools,
        events: snapshot.events,
        mcp: health,
      );
    } catch (_) {
      return snapshot;
    }
  }

  @override
  Future<String> setPluginConsent(String plugin, String action) async {
    final res = await _guard(() => _client.setPluginConsent(plugin, action));
    return '${res['message'] ?? ''}';
  }

  @override
  Future<Map<String, dynamic>> agentConfig() async =>
      _guard(_client.fetchAgentConfig);

  @override
  Future<Map<String, dynamic>> patchAgentConfig(
    Map<String, dynamic> updates,
  ) async =>
      _guard(() => _client.patchAgentConfig(updates));

  @override
  Future<HooksSnapshot> hooks() async =>
      HooksSnapshot.fromMap(await _guard(_client.fetchHooks));

  @override
  Future<Map<String, dynamic>> integrations() async =>
      _guard(_client.fetchIntegrations);

  @override
  Future<List<Map<String, dynamic>>> feeds() async {
    final res = await _guard(_client.fetchFeeds);
    return (res['feeds'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
  }

  @override
  Future<Map<String, dynamic>> addFeed(String url) async =>
      _guard(() => _client.addFeed(url));

  @override
  Future<void> deleteFeed(String id) async =>
      _guard(() => _client.deleteFeed(id));

  @override
  Future<Map<String, dynamic>> checkFeed(String id) async =>
      _guard(() => _client.checkFeed(id));

  @override
  Future<Map<String, dynamic>> digest() async => _guard(_client.fetchDigest);

  @override
  Future<HooksSnapshot> addHook(Map<String, dynamic> body) async =>
      HooksSnapshot.fromMap(await _guard(() => _client.addHook(body)));

  @override
  Future<HooksSnapshot> updateHook(
    int index,
    Map<String, dynamic> body,
  ) async =>
      HooksSnapshot.fromMap(
          await _guard(() => _client.updateHook(index, body)));

  @override
  Future<HooksSnapshot> deleteHook(int index) async =>
      HooksSnapshot.fromMap(await _guard(() => _client.deleteHook(index)));

  @override
  Future<Map<String, dynamic>> testHook(int index) async =>
      _guard(() => _client.testHook(index));

  @override
  Future<ToolHooksSnapshot> toolHooks() async => ToolHooksSnapshot.fromMap(
      await _guard(_client.fetchToolHooks));

  @override
  Future<ToolHooksSnapshot> addToolHook(Map<String, dynamic> body) async =>
      ToolHooksSnapshot.fromMap(
          await _guard(() => _client.addToolHook(body)));

  @override
  Future<ToolHooksSnapshot> updateToolHook(
    int index,
    Map<String, dynamic> body,
  ) async =>
      ToolHooksSnapshot.fromMap(
          await _guard(() => _client.updateToolHook(index, body)));

  @override
  Future<ToolHooksSnapshot> deleteToolHook(int index) async =>
      ToolHooksSnapshot.fromMap(
          await _guard(() => _client.deleteToolHook(index)));

  @override
  Future<Map<String, dynamic>> trainingStatus() async =>
      _guard(_client.fetchTrainingStatus);

  @override
  Future<Map<String, dynamic>> setTrainingConsent(
    String action,
    String scope, {
    String actor = 'gui',
  }) async =>
      _guard(() => _client.setTrainingConsent(action, scope, actor: actor));

  @override
  Future<Map<String, dynamic>> buildTrainingDataset(
    Map<String, dynamic> body,
  ) async =>
      _guard(() => _client.buildTrainingDataset(body));

  @override
  Future<Map<String, dynamic>> induceWorkflows(
    Map<String, dynamic> body,
  ) async =>
      _guard(() => _client.induceWorkflows(body));

  @override
  Future<Map<String, dynamic>> unlearnTraining(
    Map<String, dynamic> body,
  ) async =>
      _guard(() => _client.unlearnTraining(body));

  @override
  Future<ChannelsSnapshot> channels() async =>
      ChannelsSnapshot.fromMap(await _guard(_client.fetchChannels));

  @override
  Future<Map<String, dynamic>> setChannelEnv(
    String channel,
    Map<String, String> values,
  ) =>
      _guard(() => _client.setChannelEnv(channel, values));

  @override
  Future<Map<String, dynamic>> exportBackup() =>
      _guard(() => _client.exportBackup());

  @override
  Future<Map<String, dynamic>> backups() => _guard(_client.fetchBackups);

  @override
  Future<Map<String, dynamic>> restoreBackup(
    String name, {
    List<String>? sections,
  }) =>
      _guard(() => _client.restoreBackup(name, sections: sections));

  @override
  Future<Map<String, dynamic>> exportDataBackup() =>
      _guard(_client.exportDataBackup);

  @override
  Future<Map<String, dynamic>> restoreDataBackup(String name) =>
      _guard(() => _client.restoreDataBackup(name));

  @override
  Future<Map<String, dynamic>> downloadBackup(String name) =>
      _guard(() => _client.downloadBackup(name));

  @override
  Future<SmartHomeSnapshot> smartHome() async =>
      SmartHomeSnapshot.fromMap(await _guard(_client.fetchSmartHomeProviders));

  @override
  Future<List<SmartDeviceInfo>> smartHomeDevices({String? provider}) async {
    final map = await _guard(
      () => _client.fetchSmartHomeDevices(provider: provider),
    );
    return [
      for (final d in map['devices'] as List? ?? const [])
        SmartDeviceInfo.fromMap(Map<String, dynamic>.from(d as Map)),
    ];
  }

  @override
  Future<Map<String, dynamic>> smartHomeExecute(
    String provider,
    String deviceId,
    Map<String, dynamic> command,
  ) =>
      _guard(() => _client.executeSmartHome(provider, deviceId, command));

  @override
  Future<List<SmartHomeAutomationRuleInfo>> smartHomeAutomations() async {
    final map = await _guard(_client.fetchSmartHomeAutomations);
    return [
      for (final item in map['automations'] as List? ?? const [])
        SmartHomeAutomationRuleInfo.fromMap(
          Map<String, dynamic>.from(item as Map),
        ),
    ];
  }

  @override
  Future<SmartHomeAutomationRuleInfo> createSmartHomeAutomation(
    Map<String, dynamic> body,
  ) async => SmartHomeAutomationRuleInfo.fromMap(
    await _guard(() => _client.createSmartHomeAutomation(body)),
  );

  @override
  Future<SmartHomeAutomationRuleInfo?> updateSmartHomeAutomation(
    String id,
    Map<String, dynamic> body,
  ) async {
    final map = await _guard(
      () => _client.updateSmartHomeAutomation(id, body),
    );
    return map == null
        ? null
        : SmartHomeAutomationRuleInfo.fromMap(map);
  }

  @override
  Future<bool> deleteSmartHomeAutomation(String id) =>
      _guard(() => _client.deleteSmartHomeAutomation(id));

  @override
  Future<bool> runSmartHomeAutomation(String id) =>
      _guard(() => _client.runSmartHomeAutomation(id));

  @override
  Future<List<Map<String, dynamic>>> smartHomeAutomationRuns() async {
    final map = await _guard(_client.fetchSmartHomeAutomationRuns);
    return [
      for (final item in map['runs'] as List? ?? const [])
        Map<String, dynamic>.from(item as Map),
    ];
  }

  @override
  Future<SecuritySnapshot> security() async => SecuritySnapshot.fromMap(
      await _guard(() => _client.fetchSecurity()));

  @override
  Future<Map<String, dynamic>> governanceSnapshot() =>
      _guard(_client.fetchGovernance);

  @override
  Future<Map<String, dynamic>> initializeGovernance() =>
      _guard(_client.initializeGovernance);

  @override
  Future<Map<String, dynamic>> createGovernanceIncident(
    Map<String, dynamic> body,
  ) =>
      _guard(() => _client.createGovernanceIncident(body));

  @override
  Future<Map<String, dynamic>> resolveGovernanceIncident(
    String id,
    Map<String, dynamic> body,
  ) =>
      _guard(() => _client.resolveGovernanceIncident(id, body));

  @override
  Future<Map<String, dynamic>> recordGovernanceEvaluation(
    Map<String, dynamic> body,
  ) =>
      _guard(() => _client.recordGovernanceEvaluation(body));

  @override
  Future<Map<String, dynamic>> requestDeviceChallenge(String deviceId) =>
      _guard(() => _client.requestDeviceChallenge(deviceId));

  @override
  Future<Map<String, dynamic>> authenticateDevice(
    String deviceId,
    String nonce,
    String signature,
  ) =>
      _guard(() => _client.authenticateDevice(deviceId, nonce, signature));

  @override
  Future<AuditQueryResult> audit({
    String? tool,
    String? session,
    String? risk,
    String? verdict,
    bool? taint,
    int limit = 50,
    int offset = 0,
  }) async {
    return AuditQueryResult.fromMap(await _guard(() => _client.queryAudit({
          if (tool?.trim().isNotEmpty ?? false) 'tool': tool!.trim(),
          if (session?.trim().isNotEmpty ?? false) 'session': session!.trim(),
          if (risk?.trim().isNotEmpty ?? false) 'risk': risk!.trim(),
          if (verdict?.trim().isNotEmpty ?? false) 'verdict': verdict!.trim(),
          if (taint != null) 'taint': '$taint',
          'limit': '$limit',
          'offset': '$offset',
        })));
  }

  @override
  Future<ArtifactsListing> artifacts({String dir = ''}) async =>
      ArtifactsListing.fromMap(await _guard(() => _client.listArtifacts(dir)));

  @override
  Future<ArtifactContent> artifactRead(String path) async =>
      ArtifactContent.fromMap(await _guard(() => _client.readArtifact(path)));

  @override
  Future<ArtifactDiff> artifactDiff(String path) async =>
      ArtifactDiff.fromMap(await _guard(() => _client.diffArtifact(path)));

  @override
  Future<Map<String, dynamic>> artifactPublish(
    String path, {
    String sessionId = '',
  }) async =>
      _guard(() => _client.publishArtifact(path, sessionId: sessionId));

  @override
  Future<DownloadedArtifact> artifactDownload(String path) async =>
      _guard(() => _client.downloadArtifact(path));

  @override
  Future<Map<String, dynamic>> uploadAsset(
    List<int> bytes,
    String mime, {
    String? filename,
  }) =>
      _guard(() => _client.uploadAsset(bytes, mime, filename: filename));

  @override
  Future<RunsSnapshot> runInspector() async =>
      RunsSnapshot.fromMap(await _guard(_client.listRuns));

  @override
  Future<Map<String, dynamic>> agentRuns() => _guard(_client.listAgentRuns);

  @override
  Future<Map<String, dynamic>> resumeAgentRun(String id) =>
      _guard(() => _client.resumeAgentRun(id));

  @override
  Future<Map<String, dynamic>> replayAgentRun(String id) =>
      _guard(() => _client.replayAgentRun(id));

  @override
  Future<JobsSnapshot> jobs() async {
    final jobs = await _guard<List<Map<String, dynamic>>>(_client.listJobs);
    var deadLetterItems = <DeadLetterInfo>[];
    try {
      deadLetterItems = await deadLetters();
    } on ApiError catch (error) {
      if (error.code != ApiErrorCode.notImplemented) rethrow;
    }
    return JobsSnapshot(
      jobs: [for (final job in jobs) JobInfo.fromMap(job)],
      deadLetters: deadLetterItems,
    );
  }

  @override
  Future<List<DeadLetterInfo>> deadLetters() async => [
        for (final item in await _guard(_client.listDeadLetters))
          DeadLetterInfo.fromMap(item),
      ];

  @override
  Future<void> replayDeadLetter(String id) =>
      _guard(() => _client.replayDeadLetter(id));

  @override
  Future<void> discardDeadLetter(String id) =>
      _guard(() => _client.discardDeadLetter(id));

  @override
  Future<JobInfo> createJob(Map<String, dynamic> body) async =>
      JobInfo.fromMap(await _guard(() => _client.createJob(body)));

  @override
  Future<JobInfo> updateJob(String id, Map<String, dynamic> body) async =>
      JobInfo.fromMap(await _guard(() => _client.updateJob(id, body)));

  @override
  Future<bool> deleteJob(String id) => _guard(() => _client.deleteJob(id));

  @override
  Future<JobInfo?> runJobNow(String id) async {
    final json = await _guard(() => _client.runJobNow(id));
    return json == null ? null : JobInfo.fromMap(json);
  }

  @override
  Future<BotProfileItem> createBot(Map<String, dynamic> body) async =>
      BotProfileItem.fromMap(await _guard(() => _client.createBot(body)));

  @override
  Future<BotProfileItem> updateBot(String id, Map<String, dynamic> body) async =>
      BotProfileItem.fromMap(await _guard(() => _client.updateBot(id, body)));

  @override
  Future<bool> deleteBot(String id) => _guard(() => _client.deleteBot(id));

  @override
  Future<Map<String, String>> botBindings() =>
      _guard(_client.listBotBindings);

  @override
  Future<bool> bindBot(String botId, String sessionId) =>
      _guard(() => _client.bindBot(botId, sessionId));

  @override
  Future<bool> unbindBot(String botId, String sessionId) =>
      _guard(() => _client.unbindBot(botId, sessionId));

  @override
  Future<List<MemoryFact>> memories() async => (await _guard(_client.listMemories))
      .map(MemoryFact.fromMap)
      .toList();

  @override
  Future<bool> deleteMemory(String id) => _guard(() => _client.deleteMemory(id));

  @override
  Future<bool> reviewMemory(String id, {required bool approve}) =>
      _guard(() => _client.reviewMemory(id, approve: approve));

  @override
  Future<bool> editMemory(
    String id, {
    required String text,
    String? ownerKey,
  }) =>
      _guard(() => _client.editMemory(id, text: text, ownerKey: ownerKey));

  @override
  Future<List<Map<String, dynamic>>> surfaces({String? sessionKey}) =>
      _guard(() => _client.listSurfaces(sessionKey: sessionKey));

  @override
  Future<Map<String, dynamic>?> surface(String surfaceId) =>
      _guard(() => _client.getSurface(surfaceId));

  @override
  Future<bool> deleteSurface(String surfaceId) =>
      _guard(() => _client.deleteSurface(surfaceId));

  @override
  Future<List<Map<String, dynamic>>> teamRuns() =>
      _guard(_client.listTeamRuns);

  @override
  Future<List<Map<String, dynamic>>> teamLiveRuns() =>
      _guard(_client.listTeamLiveRuns);

  @override
  Future<bool> cancelTeamRun(String runId) =>
      _guard(() => _client.cancelTeamRun(runId));

  @override
  Future<List<Map<String, dynamic>>> missionCards() =>
      _guard(_client.listMissionCards);

  @override
  Future<Map<String, dynamic>> missionAutopilot() =>
      _guard(_client.fetchMissionAutopilot);

  @override
  Future<bool> setMissionAutopilotPaused(bool pause) =>
      _guard(() => _client.missionAutopilotSetPaused(pause));

  @override
  Future<Map<String, dynamic>> missionScan() =>
      _guard(_client.triggerMissionScan);

  @override
  Future<bool> missionExecute({String? cardId}) =>
      _guard(() => _client.executeMission(cardId: cardId));

  @override
  Future<Map<String, dynamic>> missionRetention() =>
      _guard(_client.fetchMissionRetention);

  @override
  Future<bool> missionRetentionReset({String? key}) =>
      _guard(() => _client.resetMissionRetention(key: key));

  @override
  Future<CuratedMemoryInfo> curatedMemory() async => CuratedMemoryInfo.fromMap(
      await _guard(_client.memoryCurated));

  @override
  Future<CuratedMemoryInfo> setCuratedMemory(
      {required String file, required String text}) async {
    await _guard(() => _client.updateMemoryCurated(file, text));
    return curatedMemory();
  }

  @override
  Future<LayersSnapshot> layered({String? query, int? limit}) async =>
      LayersSnapshot.fromMap(
          await _guard(() => _client.memoryLayers(query: query, limit: limit)));

  @override
  Future<LayerEntry> addLayerEntry(Map<String, dynamic> body) async =>
      LayerEntry.fromMap(await _guard(() => _client.addLayerEntry(body)));

  @override
  Future<bool> deleteLayerEntry(String id) =>
      _guard(() => _client.deleteLayerEntry(id));

  @override
  Future<RagSourcesInfo> ragSources() async =>
      RagSourcesInfo.fromMap(await _guard(_client.memoryRag));

  @override
  @override
  Future<String> sendMessage(
    String text, {
    String sessionKey = 'flutter:default',
    List<ChatAttachmentPayload> attachments = const [],
  }) =>
      _guard(() => _client.sendMessage(
            text,
            sessionKey: sessionKey,
            attachments: attachments,
          ));

  @override
  Future<String> submitUiAction(
    String sessionKey,
    String actionId,
    Map<String, dynamic> values, {
    String? surfaceId,
  }) =>
      _guard(() => _client.submitUiAction(
            sessionKey,
            actionId,
            values,
            surfaceId: surfaceId,
          ));

  @override
  Stream<Map<String, dynamic>> streamChat(
    String text, {
    String sessionKey = 'flutter:default',
    List<ChatAttachmentPayload> attachments = const [],
  }) =>
      _client.streamChat(
        text,
        sessionKey: sessionKey,
        attachments: attachments,
      );

  @override
  Future<bool> cancelTurn(String sessionKey) =>
      _guard(() => _client.cancelTurn(sessionKey));

  @override
  Stream<Map<String, dynamic>> runtimeEvents() => _client.streamEvents();

  @override
  Future<Map<String, dynamic>> allProviderModels() =>
      _guard(_client.fetchAllProviderModels);

  @override
  Future<Map<String, dynamic>> pullProviderModel(
    String providerId,
    String model,
  ) =>
      _guard(() => _client.pullProviderModel(providerId, model));
}
