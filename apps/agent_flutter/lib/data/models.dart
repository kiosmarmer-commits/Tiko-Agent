/// DTO typed untuk domain GUI (GUI-P0-03). Semua factory toleran terhadap
/// field yang hilang agar daemon versi lama tetap bisa dirender.
class SessionSummary {
  const SessionSummary({
    required this.id,
    this.title = '',
    this.channel = '',
    this.updatedAt = '',
    this.createdAt = '',
    this.turns = 0,
    this.provider = '',
    this.model = '',
    this.pinned = false,
    this.archived = false,
    this.lastFailed = false,
  });

  final String id;
  final String title;
  final String channel;
  final String updatedAt;

  /// Hermes S7: waktu sesi dibuat — dasar filter artifacts "sesi ini".
  final String createdAt;
  final int turns;
  final String provider;
  final String model;
  final bool pinned;
  final bool archived;
  final bool lastFailed;

  factory SessionSummary.fromMap(Map<String, dynamic> map) => SessionSummary(
        id: '${map['id'] ?? ''}',
        title: '${map['title'] ?? ''}',
        channel: '${map['channel'] ?? ''}',
        updatedAt: '${map['updated_at'] ?? ''}',
        createdAt: '${map['created_at'] ?? map['updated_at'] ?? ''}',
        turns: map['turns'] is num ? (map['turns'] as num).toInt() : 0,
        provider: '${map['provider'] ?? ''}',
        model: '${map['model'] ?? ''}',
        pinned: map['pinned'] == true,
        archived: map['archived'] == true,
        lastFailed: map['last_failed'] == true,
      );

  String get displayTitle => title.isEmpty ? id : title;

  SessionSummary copyWith({
    String? title,
    bool? pinned,
    bool? archived,
    bool? lastFailed,
  }) =>
      SessionSummary(
        id: id,
        title: title ?? this.title,
        channel: channel,
        updatedAt: updatedAt,
        createdAt: createdAt,
        turns: turns,
        provider: provider,
        model: model,
        pinned: pinned ?? this.pinned,
        archived: archived ?? this.archived,
        lastFailed: lastFailed ?? this.lastFailed,
      );
}

class SessionMessage {
  const SessionMessage({
    required this.role,
    required this.content,
    this.at = '',
  });

  final String role;
  final String content;
  final String at;

  factory SessionMessage.fromMap(Map<String, dynamic> map) => SessionMessage(
        role: '${map['role'] ?? 'user'}',
        content: '${map['content'] ?? ''}',
        at: '${map['at'] ?? map['ts'] ?? ''}',
      );
}

class ApprovalSummary {
  const ApprovalSummary({
    required this.id,
    this.tool = '',
    this.risk = '',
    this.args = '',
    this.state = '',
    this.actor = '',
    this.createdAt = '',
  });

  final String id;
  final String tool;
  final String risk;
  final String args;
  final String state;
  final String actor;
  final String createdAt;

  bool get isPending => state == 'pending';

  factory ApprovalSummary.fromMap(Map<String, dynamic> map) => ApprovalSummary(
        id: '${map['id'] ?? ''}',
        tool: '${map['tool'] ?? ''}',
        risk: '${map['risk'] ?? ''}',
        args: '${map['args'] ?? ''}',
        state: '${map['state'] ?? ''}',
        actor: '${map['actor'] ?? ''}',
        createdAt: '${map['created_at'] ?? ''}',
      );
}

class MemoryFact {
  const MemoryFact({
    required this.id,
    this.text = '',
    this.kind = '',
    this.state = 'active',
    this.provenance = 'unknown',
    this.confidence = 0.7,
    this.ownerKey,
  });

  final String id;
  final String text;
  final String kind;
  final String state;
  final String provenance;
  final double confidence;
  final String? ownerKey;

  factory MemoryFact.fromMap(Map<String, dynamic> map) => MemoryFact(
        id: '${map['id'] ?? ''}',
        text: '${map['text'] ?? ''}',
        kind: '${map['kind'] ?? ''}',
        state: '${map['state'] ?? 'active'}',
        provenance: '${map['provenance'] ?? 'unknown'}',
        confidence: map['confidence'] is num
            ? (map['confidence'] as num).toDouble()
            : 0.7,
        ownerKey: map['owner_key'] as String?,
      );
}

class RuntimeEvent {
  const RuntimeEvent({
    required this.type,
    this.at = '',
  });

  final String type;
  final String at;

  factory RuntimeEvent.fromMap(Map<String, dynamic> map) => RuntimeEvent(
        type: '${map['type'] ?? ''}',
        at: '${map['at'] ?? ''}',
      );
}

/// Task kanban (GUI-P1-01), sumber data identik dengan web UI.
class TaskItem {
  const TaskItem({
    required this.id,
    this.title = '',
    this.state = 'backlog',
    this.claimedBy = '',
    this.result = '',
  });

  final String id;
  final String title;
  final String state;
  final String claimedBy;
  final String result;

  factory TaskItem.fromMap(Map<String, dynamic> map) => TaskItem(
        id: '${map['id'] ?? ''}',
        title: '${map['title'] ?? ''}',
        state: '${map['state'] ?? 'backlog'}',
        claimedBy: '${map['claimed_by'] ?? ''}',
        result: '${map['result'] ?? ''}',
      );
}

/// Satu file log daemon (GUI-P1-02).
class LogFileInfo {
  const LogFileInfo({
    required this.name,
    this.bytes = 0,
  });

  final String name;
  final int bytes;

  factory LogFileInfo.fromMap(Map<String, dynamic> map) => LogFileInfo(
        name: '${map['name'] ?? ''}',
        bytes: map['bytes'] is num ? (map['bytes'] as num).toInt() : 0,
      );
}

/// Isi satu file log (GUI-P1-02).
class LogFileContent {
  const LogFileContent({
    required this.name,
    this.bytes = 0,
    this.truncated = false,
    this.content = '',
  });

  final String name;
  final int bytes;
  final bool truncated;
  final String content;

  factory LogFileContent.fromMap(Map<String, dynamic> map) => LogFileContent(
        name: '${map['name'] ?? ''}',
        bytes: map['bytes'] is num ? (map['bytes'] as num).toInt() : 0,
        truncated: map['truncated'] == true,
        content: '${map['content'] ?? ''}',
      );
}

/// Satu skill pada Skills Manager (GUI-P1-03). Status mengikuti lifecycle
/// backend (draft/trial/approved/retired); metrics berasal dari ledger.
class SkillItem {
  const SkillItem({
    required this.slug,
    this.name = '',
    this.description = '',
    this.triggers = const [],
    this.tools = const [],
    this.version = 1,
    this.status = 'draft',
    this.uses = 0,
    this.successes = 0,
    this.positive = 0,
    this.negative = 0,
    this.goldenScore = 0,
    this.goldenTotal = 0,
    this.approvedBy,
  });

  final String slug;
  final String name;
  final String description;
  final List<String> triggers;
  final List<String> tools;
  final int version;
  final String status;
  final int uses;
  final int successes;
  final int positive;
  final int negative;
  final double goldenScore;
  final double goldenTotal;
  final String? approvedBy;

  /// Feedback hanya berlaku untuk skill aktif (trial/approved) sesuai
  /// gate backend RuntimeSkillApi.recordFeedback.
  bool get feedbackAllowed => status != 'draft' && status != 'retired';

  double get successRate => uses == 0 ? 0 : successes / uses;

  factory SkillItem.fromMap(Map<String, dynamic> map) {
    final metrics =
        Map<String, dynamic>.from(map['metrics'] as Map? ?? const {});
    int asInt(Object? v) => v is num ? v.toInt() : 0;
    return SkillItem(
      slug: '${map['slug'] ?? ''}',
      name: '${map['name'] ?? ''}',
      description: '${map['description'] ?? ''}',
      triggers: [
        for (final t in map['triggers'] as List? ?? const []) '$t',
      ],
      tools: [
        for (final t in map['tools'] as List? ?? const []) '$t',
      ],
      version: asInt(map['version']),
      status: '${map['status'] ?? 'draft'}',
      uses: asInt(map['uses']),
      successes: asInt(map['successes']),
      positive: asInt(metrics['positive']),
      negative: asInt(metrics['negative']),
      goldenScore:
          map['golden_score'] is num ? (map['golden_score'] as num).toDouble() : 0,
      goldenTotal:
          map['golden_total'] is num ? (map['golden_total'] as num).toDouble() : 0,
      approvedBy:
          map['approved_by'] == null ? null : '${map['approved_by']}',
    );
  }
}

/// Hasil gate skill (GUI-P1-03 evaluate/approve/rollback): SkillGateResult
/// dari SkillPromotionGate di agent_core.
class SkillGateOutcome {
  const SkillGateOutcome({
    required this.ok,
    required this.slug,
    this.stage = '',
    this.findings = const [],
    this.goldenScore = 0,
    this.goldenTotal = 0,
    this.message = '',
  });

  final bool ok;
  final String slug;
  final String stage;
  final List<String> findings;
  final double goldenScore;
  final double goldenTotal;
  final String message;

  factory SkillGateOutcome.fromMap(Map<String, dynamic> map) =>
      SkillGateOutcome(
        ok: map['ok'] == true,
        slug: '${map['slug'] ?? ''}',
        stage: '${map['stage'] ?? ''}',
        findings: [
          for (final f in map['findings'] as List? ?? const []) '$f',
        ],
        goldenScore:
            map['golden_score'] is num ? (map['golden_score'] as num).toDouble() : 0,
        goldenTotal:
            map['golden_total'] is num ? (map['golden_total'] as num).toDouble() : 0,
        message: '${map['message'] ?? ''}',
      );
}

/// Satu baris riwayat skill (GUI-P1-03): SkillLedgerRecord dari ledger.
class SkillHistoryEntry {
  const SkillHistoryEntry({
    required this.action,
    required this.actor,
    required this.at,
    this.reason,
  });

  final String action;
  final String actor;
  final String at;
  final String? reason;

  factory SkillHistoryEntry.fromMap(Map<String, dynamic> map) =>
      SkillHistoryEntry(
        action: '${map['action'] ?? ''}',
        actor: '${map['actor'] ?? ''}',
        at: '${map['at'] ?? ''}',
        reason: map['reason'] == null ? null : '${map['reason']}',
      );
}

/// Snapshot provider & model manager (GUI-P1-05): mirror payload
/// `GET /v1/providers` — daftar provider + health circuit breaker, mapping
/// tier, dan override `/model` per sesi.
/// P0.3 (Fase F): satu grup kapabilitas + level statusnya dari
/// `GET /v1/capabilities` — available/configured/connected/tested/degraded.
class CapabilityGroup {
  const CapabilityGroup({
    required this.id,
    required this.label,
    required this.status,
    this.detail = '',
  });

  final String id;
  final String label;
  final String status;
  final String detail;

  factory CapabilityGroup.fromMap(Map<String, dynamic> map) {
    return CapabilityGroup(
      id: '${map['id'] ?? ''}',
      label: '${map['label'] ?? map['id'] ?? ''}',
      status: '${map['status'] ?? 'unknown'}',
      detail: '${map['detail'] ?? ''}',
    );
  }
}

/// Snapshot `GET /v1/capabilities` untuk GUI (status kapabilitas + wizard
/// onboarding yang menjelaskan default provider `mock`).
class CapabilitySnapshot {
  const CapabilitySnapshot({
    this.degraded = false,
    this.defaultProvider = '',
    this.defaultProviderMock = false,
    this.groups = const [],
  });

  final bool degraded;
  final String defaultProvider;
  final bool defaultProviderMock;
  final List<CapabilityGroup> groups;

  static const _knownLevels = {'available', 'configured', 'connected', 'tested', 'degraded'};

  factory CapabilitySnapshot.fromMap(Map<String, dynamic> map) {
    return CapabilitySnapshot(
      degraded: map['degraded'] == true,
      defaultProvider: '${map['default_provider'] ?? ''}',
      defaultProviderMock: map['default_provider_mock'] == true,
      groups: [
        for (final g in map['groups'] as List? ?? const [])
          CapabilityGroup.fromMap(Map<String, dynamic>.from(g as Map)),
      ],
    );
  }

  /// Grup dengan status di luar kosakata level diberi status 'unknown' oleh
  /// parser; GUI menampilkannya netral (bukan gagal).
  static bool isKnownLevel(String status) => _knownLevels.contains(status);

  static CapabilitySnapshot? tryFromMap(Map<String, dynamic>? map) {
    if (map == null) return null;
    if (map['groups'] is! List) return null;
    return CapabilitySnapshot.fromMap(map);
  }
}

class ProvidersSnapshot {
  const ProvidersSnapshot({
    this.defaultId,
    this.providers = const [],
    this.tiers = const {},
    this.sessionOverrides = const {},
    this.sessionModelChoices = const {},
  });

  final String? defaultId;
  final List<ProviderItem> providers;
  final Map<String, String> tiers;
  final Map<String, String> sessionOverrides;

  /// Model eksplisit hasil discovery per sesi (Hermes-parity); kosong bila
  /// sesi memakai model default provider.
  final Map<String, String> sessionModelChoices;

  factory ProvidersSnapshot.fromMap(Map<String, dynamic> map) {
    final tiers = Map<String, dynamic>.from(map['tiers'] as Map? ?? const {});
    final overrides = Map<String, dynamic>.from(
        map['session_overrides'] as Map? ?? const {});
    final choices = Map<String, dynamic>.from(
        map['session_model_choices'] as Map? ?? const {});
    return ProvidersSnapshot(
      defaultId: map['default'] == null ? null : '${map['default']}',
      providers: [
        for (final p in map['providers'] as List? ?? const [])
          ProviderItem.fromMap(Map<String, dynamic>.from(p as Map)),
      ],
      tiers: {for (final e in tiers.entries) e.key: '${e.value}'},
      sessionOverrides: {for (final e in overrides.entries) e.key: '${e.value}'},
      sessionModelChoices: {
        for (final e in choices.entries) e.key: '${e.value}',
      },
    );
  }
}

/// Satu provider chat + health breaker-nya.
class ProviderItem {
  const ProviderItem({
    required this.id,
    this.toolCalling = false,
    this.vision = false,
    this.streaming = true,
    this.maxContext = 0,
    this.health,
    this.model,
    this.canPull = false,
  });

  final String id;
  final bool toolCalling;
  final bool vision;
  final bool streaming;
  final int maxContext;
  final ProviderHealthInfo? health;
  final String? model;
  final bool canPull;

  factory ProviderItem.fromMap(Map<String, dynamic> map) {
    final caps = Map<String, dynamic>.from(
        map['capabilities'] as Map? ?? const {});
    return ProviderItem(
      id: '${map['id'] ?? ''}',
      toolCalling: caps['tool_calling'] == true,
      vision: caps['vision'] == true,
      streaming: caps['streaming'] != false,
      maxContext: caps['max_context'] is num
          ? (caps['max_context'] as num).toInt()
          : 0,
      health: map['health'] == null
          ? null
          : ProviderHealthInfo.fromMap(
              Map<String, dynamic>.from(map['health'] as Map)),
      model: map['model'] == null ? null : '${map['model']}',
      canPull: map['can_pull'] == true,
    );
  }
}

/// Health circuit breaker satu provider (ProviderHealth.toJson).
class ProviderHealthInfo {
  const ProviderHealthInfo({
    this.failures = 0,
    this.successes = 0,
    this.open = false,
    this.phase = 'unknown',
    this.lastError,
    this.lastLatencyMs = 0,
  });

  final int failures;
  final int successes;
  final bool open;
  final String phase;
  final String? lastError;
  final double lastLatencyMs;

  factory ProviderHealthInfo.fromMap(Map<String, dynamic> map) =>
      ProviderHealthInfo(
        failures: map['failures'] is num ? (map['failures'] as num).toInt() : 0,
        successes:
            map['successes'] is num ? (map['successes'] as num).toInt() : 0,
        open: map['open'] == true,
        phase: '${map['phase'] ?? 'unknown'}',
        lastError: map['last_error'] == null ? null : '${map['last_error']}',
        lastLatencyMs: map['last_latency_ms'] is num
            ? (map['last_latency_ms'] as num).toDouble()
            : 0,
      );
}

/// Satu entry konfigurasi provider (`providers.chat.<id>`) — tanpa secret;
/// hanya nama env var + status ketersediaannya.
class ProviderConfigEntry {
  const ProviderConfigEntry({
    required this.id,
    required this.type,
    this.baseUrl,
    this.model,
    this.secretEnvVar,
    this.secretPresent = false,
    this.enabled = true,
    this.discoverModels = false,
  });

  final String id;
  final String type;
  final String? baseUrl;
  final String? model;
  final String? secretEnvVar;
  final bool secretPresent;
  final bool enabled;
  final bool discoverModels;

  factory ProviderConfigEntry.fromMap(Map<String, dynamic> map) =>
      ProviderConfigEntry(
        id: '${map['id'] ?? ''}',
        type: '${map['type'] ?? ''}',
        baseUrl: map['base_url'] == null ? null : '${map['base_url']}',
        model: map['model'] == null ? null : '${map['model']}',
        secretEnvVar:
            map['secret_env_var'] == null ? null : '${map['secret_env_var']}',
        secretPresent: map['secret_present'] == true,
        enabled: map['enabled'] is bool ? map['enabled'] as bool : true,
        discoverModels: map['discover_models'] == true,
      );
}

/// Snapshot config provider (GUI-P0 wizard) dari GET /v1/providers/config.
class ProviderConfigSnapshot {
  const ProviderConfigSnapshot({
    this.defaultId,
    this.providers = const [],
    this.presets = const [],
  });

  final String? defaultId;
  final List<ProviderConfigEntry> providers;
  final List<ProviderPresetInfo> presets;

  factory ProviderConfigSnapshot.fromMap(Map<String, dynamic> map) {
    final presetList = map['presets'] as List? ?? const [];
    return ProviderConfigSnapshot(
      defaultId: map['default'] == null ? null : '${map['default']}',
      providers: [
        for (final p in map['providers'] as List? ?? const [])
          ProviderConfigEntry.fromMap(Map<String, dynamic>.from(p as Map)),
      ],
      presets: [
        for (final p in presetList)
          ProviderPresetInfo.fromMap(Map<String, dynamic>.from(p as Map)),
      ],
    );
  }
}

class TtsProviderInfo {
  const TtsProviderInfo({
    required this.id,
    required this.label,
    required this.kind,
    this.requiresApiKey = true,
    this.active = false,
  });

  final String id;
  final String label;
  final String kind;
  final bool requiresApiKey;
  final bool active;

  factory TtsProviderInfo.fromMap(Map<String, dynamic> map) =>
      TtsProviderInfo(
        id: '${map['id'] ?? ''}',
        label: '${map['label'] ?? map['id'] ?? ''}',
        kind: '${map['kind'] ?? ''}',
        requiresApiKey: map['requires_api_key'] == true,
        active: map['active'] == true,
      );
}

/// Katalog preset provider Hermes-parity untuk wizard GUI.
class ProviderPresetInfo {
  const ProviderPresetInfo({
    required this.id,
    this.baseUrl = '',
    this.defaultModel,
    this.transport = 'chat_completions',
    this.contextLength = 0,
  });

  final String id;
  final String baseUrl;
  final String? defaultModel;
  final String transport;
  final int contextLength;

  factory ProviderPresetInfo.fromMap(Map<String, dynamic> map) =>
      ProviderPresetInfo(
        id: '${map['id'] ?? ''}',
        baseUrl: '${map['base_url'] ?? ''}',
        defaultModel:
            map['default_model'] == null ? null : '${map['default_model']}',
        transport: '${map['transport'] ?? 'chat_completions'}',
        contextLength: map['context_length'] is num
            ? (map['context_length'] as num).toInt()
            : 0,
      );
}

/// Entry config server MCP (GUI-P1 wizard) dari GET /v1/mcp/config —
/// tanpa nilai secret, hanya nama env var referensinya.
class McpConfigEntry {
  const McpConfigEntry({
    required this.id,
    this.type = 'stdio',
    this.command,
    this.args = const [],
    this.url,
    this.risk = 'high',
    this.enabled = true,
    this.allow = const [],
    this.headers = const {},
    this.envVars = const {},
  });

  final String id;
  final String type;
  final String? command;
  final List<String> args;
  final String? url;
  final String risk;
  final bool enabled;
  final List<String> allow;

  /// Nama header -> nama env var secret-nya (tanpa nilai).
  final Map<String, String> headers;

  /// Nama env var runtime -> nama env var secret-nya (tanpa nilai).
  final Map<String, String> envVars;

  factory McpConfigEntry.fromMap(Map<String, dynamic> map) {
    String? envNameOf(dynamic ref) {
      final s = '$ref';
      return s.startsWith('env:') ? s.substring(4) : null;
    }

    return McpConfigEntry(
      id: '${map['id'] ?? ''}',
      type: '${map['type'] ?? 'stdio'}',
      command: map['command'] == null ? null : '${map['command']}',
      args: [
        if (map['args'] is List)
          for (final a in map['args'] as List) '$a',
      ],
      url: map['url'] == null ? null : '${map['url']}',
      risk: '${map['risk'] ?? 'high'}',
      enabled: map['enabled'] is bool ? map['enabled'] as bool : true,
      allow: [
        if (map['allow'] is List)
          for (final a in map['allow'] as List) '$a',
      ],
      headers: {
        if (map['headers'] is Map)
          for (final e in (map['headers'] as Map).entries)
            if (envNameOf(e.value) != null) '${e.key}': envNameOf(e.value)!,
      },
      envVars: {
        if (map['env'] is Map)
          for (final e in (map['env'] as Map).entries)
            if (envNameOf(e.value) != null) '${e.key}': envNameOf(e.value)!,
      },
    );
  }
}

/// Snapshot config server MCP (GUI-P1 wizard) dari GET /v1/mcp/config.
class McpConfigSnapshot {
  const McpConfigSnapshot({
    this.servers = const [],
    this.maxServers = 8,
    this.restartRequired = true,
  });

  final List<McpConfigEntry> servers;
  final int maxServers;
  final bool restartRequired;

  factory McpConfigSnapshot.fromMap(Map<String, dynamic> map) =>
      McpConfigSnapshot(
        servers: [
          for (final s in map['servers'] as List? ?? const [])
            McpConfigEntry.fromMap(Map<String, dynamic>.from(s as Map)),
        ],
        maxServers: map['max_servers'] is num
            ? (map['max_servers'] as num).toInt()
            : 8,
        restartRequired: map['restart_required'] != false,
      );
}

/// Profil bot persisten (GUI-P1-04): mirror BotProfile.toJson dari
/// tiko_runtime (snake_case).
class BotProfileItem {
  const BotProfileItem({
    required this.id,
    this.name = '',
    this.persona = '',
    this.model,
    this.greeting = '',
    this.toolAllowlist = const [],
    this.createdAt = '',
    this.updatedAt = '',
  });

  final String id;
  final String name;
  final String persona;
  final String? model;
  final String greeting;
  final List<String> toolAllowlist;
  final String createdAt;
  final String updatedAt;

  factory BotProfileItem.fromMap(Map<String, dynamic> map) => BotProfileItem(
        id: '${map['id'] ?? ''}',
        name: '${map['name'] ?? ''}',
        persona: '${map['persona'] ?? ''}',
        model: map['model'] == null ? null : '${map['model']}',
        greeting: '${map['greeting'] ?? ''}',
        toolAllowlist: [
          for (final t in map['tool_allowlist'] as List? ?? const []) '$t',
        ],
        createdAt: '${map['created_at'] ?? ''}',
        updatedAt: '${map['updated_at'] ?? ''}',
      );
}

/// Snapshot plugin & tools manager (GUI-P1-06): mirror payload
/// `GET /v1/plugins` — daftar plugin + status consent, katalog tool
/// registry host, dan status server MCP.
class PluginsToolsSnapshot {
  const PluginsToolsSnapshot({
    this.plugins = const [],
    this.tools = const [],
    this.events = const [],
    this.mcp,
  });

  final List<PluginItem> plugins;
  final List<ToolInfo> tools;
  final List<PluginEventInfo> events;
  final McpStatusInfo? mcp;

  factory PluginsToolsSnapshot.fromMap(Map<String, dynamic> map) {
    final mcp = map['mcp'] as Map?;
    return PluginsToolsSnapshot(
      plugins: [
        for (final p in map['plugins'] as List? ?? const [])
          PluginItem.fromMap(Map<String, dynamic>.from(p as Map)),
      ],
      tools: [
        for (final t in map['tools'] as List? ?? const [])
          ToolInfo.fromMap(Map<String, dynamic>.from(t as Map)),
      ],
      events: [
        for (final e in map['events'] as List? ?? const [])
          PluginEventInfo.fromMap(Map<String, dynamic>.from(e as Map)),
      ],
      mcp: mcp == null
          ? null
          : McpStatusInfo.fromMap(Map<String, dynamic>.from(mcp)),
    );
  }
}

/// Satu plugin: status registrasi + consent (GUI-P1-06).
class PluginItem {
  const PluginItem({
    required this.id,
    this.registered = false,
    this.pending = false,
    this.granted = const [],
    this.requested = const [],
  });

  final String id;
  final bool registered;
  final bool pending;

  /// Permission yang sudah disetujui administrator.
  final List<String> granted;

  /// Permission yang diminta plugin pending consent.
  final List<String> requested;

  factory PluginItem.fromMap(Map<String, dynamic> map) => PluginItem(
        id: '${map['id'] ?? ''}',
        registered: map['registered'] == true,
        pending: map['pending'] == true,
        granted: [
          for (final p in map['granted'] as List? ?? const []) '$p',
        ],
        requested: [
          for (final p in map['requested'] as List? ?? const []) '$p',
        ],
      );
}

/// Satu tool terdaftar di registry host (GUI-P1-06) + status disabled
/// (GUI-P1 toggle enable/disable).
class ToolInfo {
  const ToolInfo({
    required this.name,
    this.description = '',
    this.risk = 'low',
    this.timeoutSec = 30,
    this.parallelSafe = false,
    this.disabled = false,
  });

  final String name;
  final String description;
  final String risk;
  final int timeoutSec;
  final bool parallelSafe;
  final bool disabled;

  factory ToolInfo.fromMap(Map<String, dynamic> map) => ToolInfo(
        name: '${map['name'] ?? ''}',
        description: '${map['description'] ?? ''}',
        risk: '${map['risk'] ?? 'low'}',
        timeoutSec: map['timeout_sec'] is num
            ? (map['timeout_sec'] as num).toInt()
            : 30,
        parallelSafe: map['parallel_safe'] == true,
        disabled: map['disabled'] == true,
      );
}

/// Event hook plugin terakhir (GUI-P1-06, maksimal 10 entri).
class PluginEventInfo {
  const PluginEventInfo({
    this.plugin = '',
    this.hook = '',
    this.detail,
    this.error,
    this.at = '',
  });

  final String plugin;
  final String hook;
  final String? detail;
  final String? error;
  final String at;

  factory PluginEventInfo.fromMap(Map<String, dynamic> map) =>
      PluginEventInfo(
        plugin: '${map['plugin'] ?? ''}',
        hook: '${map['hook'] ?? ''}',
        detail: map['detail'] == null ? null : '${map['detail']}',
        error: map['error'] == null ? null : '${map['error']}',
        at: '${map['at'] ?? ''}',
      );
}

/// Status server MCP (GUI-P1-06, read-only): konfigurasi + hasil loader.
class McpStatusInfo {
  const McpStatusInfo({
    this.started = false,
    this.configured = const [],
    this.loader = const [],
  });

  final bool started;
  final List<McpServerInfo> configured;

  /// Map mentah per server dari `McpToolLoader.statuses` (ready/failed/
  /// disabled/invalid + detail + jumlah tool).
  final List<Map<String, dynamic>> loader;

  factory McpStatusInfo.fromMap(Map<String, dynamic> map) => McpStatusInfo(
        started: map['started'] == true,
        configured: [
          for (final s in map['configured'] as List? ?? const [])
            McpServerInfo.fromMap(Map<String, dynamic>.from(s as Map)),
        ],
        loader: [
          for (final s in map['loader'] as List? ?? const [])
            Map<String, dynamic>.from(s as Map),
        ],
      );
}

/// Konfigurasi satu server MCP (GUI-P1-06, config immutable).
class McpServerInfo {
  const McpServerInfo({
    required this.id,
    this.type = 'stdio',
    this.enabled = true,
    this.risk = 'high',
    this.command,
    this.allow = const [],
  });

  final String id;
  final String type;
  final bool enabled;
  final String risk;
  final String? command;
  final List<String> allow;

  factory McpServerInfo.fromMap(Map<String, dynamic> map) => McpServerInfo(
        id: '${map['id'] ?? ''}',
        type: '${map['type'] ?? 'stdio'}',
        enabled: map['enabled'] != false,
        risk: '${map['risk'] ?? 'high'}',
        command: map['command'] == null ? null : '${map['command']}',
        allow: [
          for (final a in map['allow'] as List? ?? const []) '$a',
        ],
      );
}

/// Snapshot channels setup (GUI-P1-07): mirror payload `GET /v1/channels`
/// — status channel gateway aktif + nama variabel env yang
/// mengonfigurasinya (read-only; ubah env lalu restart daemon).
class ChannelsSnapshot {
  const ChannelsSnapshot({this.channels = const []});

  final List<ChannelInfo> channels;

  factory ChannelsSnapshot.fromMap(Map<String, dynamic> map) =>
      ChannelsSnapshot(
        channels: [
          for (final c in map['channels'] as List? ?? const [])
            ChannelInfo.fromMap(Map<String, dynamic>.from(c as Map)),
        ],
      );
}

/// Satu channel gateway: status aktif + nama env (GUI-P1-07, read-only).
/// GUI-P2: [envSet] menandai env var yang sudah diisi (tanpa nilai secret).
class ChannelInfo {
  const ChannelInfo({
    required this.channel,
    this.active = false,
    this.env = const [],
    this.envSet = const {},
  });

  final String channel;
  final bool active;

  /// Hanya **nama** variabel env; nilai rahasia tidak pernah dikirim server.
  final List<String> env;

  /// Nama env var -> sudah diset di process env/gateway.env (GUI-P2).
  final Map<String, bool> envSet;

  factory ChannelInfo.fromMap(Map<String, dynamic> map) => ChannelInfo(
        channel: '${map['channel'] ?? ''}',
        active: map['active'] == true,
        env: [
          for (final e in map['env'] as List? ?? const []) '$e',
        ],
        envSet: {
          for (final e in
              Map<String, dynamic>.from(map['env_set'] as Map? ?? const {})
                  .entries)
            e.key: e.value == true,
        },
      );
}

class DeadLetterInfo {
  const DeadLetterInfo({
    required this.jobId,
    required this.runId,
    required this.text,
    required this.at,
    required this.error,
    required this.channel,
    required this.prompt,
  });

  final String jobId;
  final String runId;
  final String text;
  final String at;
  final String error;
  final String channel;
  final String prompt;

  factory DeadLetterInfo.fromMap(Map<String, dynamic> map) => DeadLetterInfo(
        jobId: '${map['job_id'] ?? ''}',
        runId: '${map['run_id'] ?? ''}',
        text: '${map['text'] ?? ''}',
        at: '${map['at'] ?? ''}',
        error: '${map['error'] ?? ''}',
        channel: '${map['channel'] ?? ''}',
        prompt: '${map['prompt'] ?? ''}',
      );
}

/// Snapshot job automation (GUI-P1-09): daftar cron job scheduler yang
/// durabel di `jobs.json` beserta dead-letter queue-nya.
class JobsSnapshot {
  const JobsSnapshot({
    this.jobs = const [],
    this.deadLetters = const [],
  });

  final List<JobInfo> jobs;
  final List<DeadLetterInfo> deadLetters;

  factory JobsSnapshot.fromMap(Map<String, dynamic> map) => JobsSnapshot(
        jobs: [
          for (final j in map['jobs'] as List? ?? const [])
            JobInfo.fromMap(Map<String, dynamic>.from(j as Map)),
        ],
        deadLetters: [
          for (final item in map['dead_letters'] as List? ?? const [])
            DeadLetterInfo.fromMap(Map<String, dynamic>.from(item as Map)),
        ],
      );
}

/// Satu cron job scheduler dengan status delivery (GUI-P1-09).
class JobInfo {
  const JobInfo({
    required this.id,
    required this.cron,
    required this.prompt,
    required this.channel,
    required this.userKey,
    required this.nextRun,
    this.lastRun,
    this.enabled = true,
    this.missedPolicy = 'runOnce',
    this.timezone = 'UTC',
    this.deliveryState = 'none',
  });

  final String id;
  final String cron;
  final String prompt;
  final String channel;
  final String userKey;
  final String nextRun;
  final String? lastRun;
  final bool enabled;
  final String missedPolicy;
  final String timezone;

  /// none | pending | delivered | failed — status delivery terakhir.
  final String deliveryState;

  factory JobInfo.fromMap(Map<String, dynamic> map) => JobInfo(
        id: '${map['id'] ?? ''}',
        cron: '${map['cron'] ?? ''}',
        prompt: '${map['prompt'] ?? ''}',
        channel: '${map['channel'] ?? ''}',
        userKey: '${map['user_key'] ?? ''}',
        nextRun: '${map['next_run'] ?? ''}',
        lastRun: map['last_run'] == null ? null : '${map['last_run']}',
        enabled: map['enabled'] != false,
        missedPolicy: '${map['missed_policy'] ?? 'runOnce'}',
        timezone: '${map['timezone'] ?? 'UTC'}',
        deliveryState: '${map['delivery_state'] ?? 'none'}',
      );
}

/// Snapshot Security Center (GUI-P1-10): mirror payload `GET /v1/security`
/// — konsolidasi status keamanan runtime read-only, tanpa nilai rahasia.
class SecuritySnapshot {
  const SecuritySnapshot({
    this.safeMode = false,
    this.panic = false,
    this.stopRequested = false,
    this.sandbox = 'unknown',
    this.sealedStorage = false,
    this.plugins = const [],
    this.tokenAnomalyEnabled = false,
    this.quarantinesToday = 0,
    this.maxQuarantinesPerDay = 0,
    this.tokenSkillStats = const [],
    this.rateWindowSec = 0,
    this.rateMaxEvents = 0,
    this.guardBlockedTurns = 0,
    this.guardSanitizedTurns = 0,
    this.auditTotal = 0,
    this.auditRecent = const [],
    this.activeSessions = 0,
    this.credentialTotal = 0,
    this.credentialProviders = 0,
    this.credentialMaxAgeDays = 0,
    this.autonomy = const {},
  });

  final bool safeMode;
  final bool panic;
  final bool stopRequested;
  final String sandbox;

  /// True saat penyimpanan kredensial terenkripsi at-rest — sekadar flag,
  /// passphrase tidak pernah dikirim.
  final bool sealedStorage;
  final List<SecurityPluginItem> plugins;
  final bool tokenAnomalyEnabled;
  final int quarantinesToday;
  final int maxQuarantinesPerDay;
  final List<SkillTokenStat> tokenSkillStats;
  final int rateWindowSec;
  final int rateMaxEvents;
  final int guardBlockedTurns;
  final int guardSanitizedTurns;
  final int auditTotal;

  /// Entri audit terbaru (sudah direduksi server; tetap Map karena kolom
  /// per-entri heterogen).
  final List<Map<String, dynamic>> auditRecent;
  final int activeSessions;

  /// docs/60 — status otonomi read-only dari snapshot daemon
  /// (`autonomy.profile/godmode/permission_mode_effective/...`). Kosong
  /// bila daemon lama belum menyediakan key ini (fail-open render).
  final Map<String, dynamic> autonomy;

  /// R1 (docs/31): jumlah kredensial pool + provider terdaftar (tanpa
  /// nilai key), dan usia maksimum TTL (hari; 0 = rotasi terjadwal off).
  final int credentialTotal;
  final int credentialProviders;
  final int credentialMaxAgeDays;

  factory SecuritySnapshot.fromMap(Map<String, dynamic> map) {
    final safety = map['safety'] as Map? ?? const {};
    final credentials = map['credentials'] as Map? ?? const {};
    final tokenAnomaly = map['token_anomaly'] as Map? ?? const {};
    final rate = map['rate_anomaly'] as Map? ?? const {};
    final guard = map['guard'] as Map? ?? const {};
    final audit = map['audit'] as Map? ?? const {};
    final credStats = map['credentials'] as Map? ?? const {};
    return SecuritySnapshot(
      safeMode: safety['safe_mode'] == true,
      panic: safety['panic'] == true,
      stopRequested: safety['stop_requested'] == true,
      sandbox: '${map['sandbox'] ?? 'unknown'}',
      sealedStorage: credentials['sealed_storage'] == true,
      credentialTotal: (credStats['total'] as num?)?.toInt() ?? 0,
      credentialProviders: (credStats['providers'] as num?)?.toInt() ?? 0,
      credentialMaxAgeDays: (credStats['max_age_days'] as num?)?.toInt() ?? 0,
      plugins: [
        for (final p in map['plugins'] as List? ?? const [])
          SecurityPluginItem.fromMap(Map<String, dynamic>.from(p as Map)),
      ],
      tokenAnomalyEnabled: tokenAnomaly['enabled'] == true,
      quarantinesToday: (tokenAnomaly['quarantines_today'] as num?)?.toInt() ?? 0,
      maxQuarantinesPerDay:
          (tokenAnomaly['max_quarantines_per_day'] as num?)?.toInt() ?? 0,
      tokenSkillStats: [
        for (final s in tokenAnomaly['skills'] as List? ?? const [])
          SkillTokenStat.fromMap(Map<String, dynamic>.from(s as Map)),
      ],
      rateWindowSec: (rate['window_sec'] as num?)?.toInt() ?? 0,
      rateMaxEvents: (rate['max_events'] as num?)?.toInt() ?? 0,
      guardBlockedTurns: (guard['blocked_turns'] as num?)?.toInt() ?? 0,
      guardSanitizedTurns: (guard['sanitized_turns'] as num?)?.toInt() ?? 0,
      auditTotal: (audit['total_in_memory'] as num?)?.toInt() ?? 0,
      auditRecent: [
        for (final e in audit['recent'] as List? ?? const [])
          Map<String, dynamic>.from(e as Map),
      ],
      activeSessions: (map['active_sessions'] as num?)?.toInt() ?? 0,
      autonomy: map['autonomy'] is Map
          ? Map<String, dynamic>.from(map['autonomy'] as Map)
          : const {},
    );
  }
}

/// Satu plugin pada Security Center: ringkasan consent (GUI-P1-10).
class SecurityPluginItem {
  const SecurityPluginItem({
    required this.id,
    this.registered = false,
    this.pending = false,
    this.grantedCount = 0,
    this.requestedCount = 0,
  });

  final String id;
  final bool registered;
  final bool pending;
  final int grantedCount;
  final int requestedCount;

  factory SecurityPluginItem.fromMap(Map<String, dynamic> map) =>
      SecurityPluginItem(
        id: '${map['id'] ?? ''}',
        registered: map['registered'] == true,
        pending: map['pending'] == true,
        grantedCount: (map['granted_count'] as num?)?.toInt() ?? 0,
        requestedCount: (map['requested_count'] as num?)?.toInt() ?? 0,
      );
}

/// Statistik baseline token per skill dari TokenAnomalyDetector (E1).
class SkillTokenStat {
  const SkillTokenStat({
    required this.slug,
    this.samples = 0,
  });

  final String slug;
  final int samples;

  factory SkillTokenStat.fromMap(Map<String, dynamic> map) => SkillTokenStat(
        slug: '${map['slug'] ?? ''}',
        samples: (map['samples'] as num?)?.toInt() ?? 0,
      );
}

/// Satu entri audit hasil query browser (GUI-P1-11) — sudah teredaksi
/// server-side via SecretRedactor.
class AuditEntry {
  const AuditEntry({
    required this.ts,
    this.session = '-',
    this.tool = '-',
    this.args = const {},
    this.risk = '-',
    this.verdict = '-',
    this.result,
    this.durationMs,
    this.error,
    this.taint = false,
  });

  final String ts;
  final String session;
  final String tool;
  final Map<String, dynamic> args;
  final String risk;
  final String verdict;
  final String? result;
  final int? durationMs;
  final String? error;
  final bool taint;

  factory AuditEntry.fromMap(Map<String, dynamic> map) => AuditEntry(
        ts: '${map['ts'] ?? '-'}',
        session: '${map['session'] ?? '-'}',
        tool: '${map['tool'] ?? '-'}',
        args: map['args'] is Map
            ? Map<String, dynamic>.from(map['args'] as Map)
            : const {},
        risk: '${map['risk'] ?? '-'}',
        verdict: '${map['verdict'] ?? '-'}',
        result: map['result'] == null ? null : '${map['result']}',
        durationMs: (map['duration_ms'] as num?)?.toInt(),
        error: map['error'] == null ? null : '${map['error']}',
        taint: map['taint'] == true,
      );
}

/// Hasil query audit (GUI-P1-11): halaman entri + total semua yang cocok.
class AuditQueryResult {
  const AuditQueryResult({
    this.entries = const [],
    this.total = 0,
  });

  final List<AuditEntry> entries;
  final int total;

  factory AuditQueryResult.fromMap(Map<String, dynamic> map) =>
      AuditQueryResult(
        entries: [
          for (final e in map['entries'] as List? ?? const [])
            AuditEntry.fromMap(Map<String, dynamic>.from(e as Map)),
        ],
        total: (map['total'] as num?)?.toInt() ?? 0,
      );
}

/// Satu file workspace untuk Artifacts browser (GUI-P2-04).
class ArtifactFileInfo {
  const ArtifactFileInfo({
    required this.path,
    this.bytes = 0,
    this.modified = '-',
  });

  final String path;
  final int bytes;
  final String modified;

  factory ArtifactFileInfo.fromMap(Map<String, dynamic> map) =>
      ArtifactFileInfo(
        path: '${map['path'] ?? ''}',
        bytes: (map['bytes'] as num?)?.toInt() ?? 0,
        modified: '${map['modified'] ?? '-'}',
      );
}

/// Daftar file artifacts (GUI-P2-04) + flag truncation listing.
class ArtifactsListing {
  const ArtifactsListing({
    this.files = const [],
    this.truncated = false,
  });

  final List<ArtifactFileInfo> files;
  final bool truncated;

  factory ArtifactsListing.fromMap(Map<String, dynamic> map) =>
      ArtifactsListing(
        files: [
          for (final f in map['files'] as List? ?? const [])
            ArtifactFileInfo.fromMap(Map<String, dynamic>.from(f as Map)),
        ],
        truncated: map['truncated'] == true,
      );
}

/// Isi file teks yang dibaca (GUI-P2-04) — read-only, terpotong di
/// maxBytes server; file biner ditandai tanpa konten.
class ArtifactContent {
  const ArtifactContent({
    required this.path,
    this.bytes = 0,
    this.binary = false,
    this.truncated = false,
    this.content = '',
    this.bakExists = false,
    this.isImage = false,
    this.contentBase64 = '',
  });

  final String path;
  final int bytes;
  final bool binary;
  final bool truncated;
  final String content;
  final bool bakExists;

  /// Hermes S7: gambar inline (<= 1 MB) untuk thumbnail + preview;
  /// payload base64 ada di [contentBase64].
  final bool isImage;
  final String contentBase64;

  factory ArtifactContent.fromMap(Map<String, dynamic> map) =>
      ArtifactContent(
        path: '${map['path'] ?? ''}',
        bytes: (map['bytes'] as num?)?.toInt() ?? 0,
        binary: map['binary'] == true,
        truncated: map['truncated'] == true,
        content: map['content'] == null ? '' : '${map['content']}',
        bakExists: map['bak_exists'] == true,
        isImage: map['is_image'] == true,
        contentBase64: '${map['content_base64'] ?? ''}',
      );
}

/// Hermes S7: hasil unduhan artifact byte mentah dari
/// `GET /v1/artifacts/download`.
class DownloadedArtifact {
  const DownloadedArtifact({required this.filename, required this.bytes});

  final String filename;
  final List<int> bytes;
}

/// Satu baris diff (GUI-P2-04): '=' konteks, '-' baris lama, '+' baru.
class DiffLine {
  const DiffLine({required this.type, this.text = ''});

  final String type;
  final String text;

  factory DiffLine.fromMap(Map<String, dynamic> map) =>
      DiffLine(type: '${map['type'] ?? '='}', text: '${map['text'] ?? ''}');
}

/// Hasil diff file vs `.bak` (GUI-P2-04) — read-only dari runtime.
class ArtifactDiff {
  const ArtifactDiff({
    required this.path,
    this.oldExists = false,
    this.newExists = false,
    this.lines = const [],
    this.truncated = false,
  });

  final String path;
  final bool oldExists;
  final bool newExists;
  final List<DiffLine> lines;
  final bool truncated;

  factory ArtifactDiff.fromMap(Map<String, dynamic> map) => ArtifactDiff(
        path: '${map['path'] ?? ''}',
        oldExists: map['old_exists'] == true,
        newExists: map['new_exists'] == true,
        lines: [
          for (final l in map['lines'] as List? ?? const [])
            DiffLine.fromMap(Map<String, dynamic>.from(l as Map)),
        ],
        truncated: map['truncated'] == true,
      );
}

/// Run-inspector (GUI-P2-04): satu langkah tool dalam run agent.
class RunStepEntry {
  const RunStepEntry({
    required this.tool,
    required this.verdict,
    required this.isError,
    required this.durationMs,
    required this.at,
    this.outputTail,
  });
  final String tool;
  final String verdict;
  final bool isError;
  final int durationMs;
  final String at;

  /// docs/115: ekor output tersanitasi (maks 400 char terakhir); null
  /// bila daemon lama tidak mengirim atau hasil kosong (fail-open).
  final String? outputTail;

  factory RunStepEntry.fromMap(Map<String, dynamic> map) => RunStepEntry(
        tool: '${map['tool'] ?? ''}',
        verdict: '${map['verdict'] ?? ''}',
        isError: map['is_error'] == true,
        durationMs: (map['duration_ms'] as num?)?.toInt() ?? 0,
        at: '${map['at'] ?? ''}',
        outputTail: map['output_tail'] == null
            ? null
            : '${map['output_tail']}',
      );
}

/// Run-inspector (GUI-P2-04): satu run agent (turn) aktif atau riwayat.
class RunEntry {
  const RunEntry({
    required this.id,
    required this.session,
    required this.channel,
    required this.subagent,
    required this.parent,
    required this.input,
    required this.state,
    required this.startedAt,
    required this.endedAt,
    required this.durationMs,
    required this.success,
    required this.tokensUsed,
    required this.toolCalls,
    required this.answer,
    required this.error,
    required this.steps,
  });
  final String id;
  final String session;
  final String channel;
  final bool subagent;
  final String? parent;
  final String input;
  final String state;
  final String startedAt;
  final String? endedAt;
  final int? durationMs;
  final bool? success;
  final int tokensUsed;
  final int toolCalls;
  final String? answer;
  final String? error;
  final List<RunStepEntry> steps;

  bool get running => state == 'running';

  factory RunEntry.fromMap(Map<String, dynamic> map) => RunEntry(
        id: '${map['id'] ?? ''}',
        session: '${map['session'] ?? ''}',
        channel: '${map['channel'] ?? ''}',
        subagent: map['subagent'] == true,
        parent: map['parent'] == null ? null : '${map['parent']}',
        input: '${map['input'] ?? ''}',
        state: '${map['state'] ?? 'running'}',
        startedAt: '${map['started_at'] ?? ''}',
        endedAt: map['ended_at'] == null ? null : '${map['ended_at']}',
        durationMs: (map['duration_ms'] as num?)?.toInt(),
        success: map['success'] == null ? null : map['success'] == true,
        tokensUsed: (map['tokens_used'] as num?)?.toInt() ?? 0,
        toolCalls: (map['tool_calls'] as num?)?.toInt() ?? 0,
        answer: map['answer'] == null ? null : '${map['answer']}',
        error: map['error'] == null ? null : '${map['error']}',
        steps: [
          for (final s in map['steps'] as List? ?? const [])
            RunStepEntry.fromMap(Map<String, dynamic>.from(s as Map)),
        ],
      );
}

/// Memory Explorer (GUI-P1-12): satu file kurasi (MEMORY.md / USER.md).
class CuratedFileInfo {
  const CuratedFileInfo({this.text = '', this.chars = 0});
  final String text;
  final int chars;

  factory CuratedFileInfo.fromMap(Map<String, dynamic> map) => CuratedFileInfo(
        text: '${map['text'] ?? ''}',
        chars: (map['chars'] as num?)?.toInt() ?? 0,
      );
}

/// Memory Explorer (GUI-P1-12): snapshot kurasi + anggaran karakter.
class CuratedMemoryInfo {
  const CuratedMemoryInfo({
    this.memory = const CuratedFileInfo(),
    this.user = const CuratedFileInfo(),
    this.budget = 0,
    this.used = 0,
  });
  final CuratedFileInfo memory;
  final CuratedFileInfo user;
  final int budget;
  final int used;

  factory CuratedMemoryInfo.fromMap(Map<String, dynamic> map) =>
      CuratedMemoryInfo(
        memory: CuratedFileInfo.fromMap(
            Map<String, dynamic>.from(map['memory'] as Map? ?? const {})),
        user: CuratedFileInfo.fromMap(
            Map<String, dynamic>.from(map['user'] as Map? ?? const {})),
        budget: (map['budget'] as num?)?.toInt() ?? 0,
        used: (map['used'] as num?)?.toInt() ?? 0,
      );
}

/// Memory Explorer (GUI-P1-12): satu entri memori berlapis.
class LayerEntry {
  const LayerEntry({
    required this.id,
    this.layer = 'semantic',
    this.text = '',
    this.importance = 0,
    this.tags = const [],
    this.accessCount = 0,
    this.createdAt = '',
    this.lastAccessedAt = '',
    this.ownerKey = '',
    this.sourceSession = '',
  });
  final String id;
  final String layer;
  final String text;
  final double importance;
  final List<String> tags;
  final int accessCount;
  final String createdAt;
  final String lastAccessedAt;
  final String ownerKey;
  final String sourceSession;

  factory LayerEntry.fromMap(Map<String, dynamic> map) => LayerEntry(
        id: '${map['id'] ?? ''}',
        layer: '${map['layer'] ?? 'semantic'}',
        text: '${map['text'] ?? ''}',
        importance: (map['importance'] as num?)?.toDouble() ?? 0,
        tags: [
          for (final t in map['tags'] as List? ?? const []) '$t',
        ],
        accessCount: (map['access_count'] as num?)?.toInt() ?? 0,
        createdAt: '${map['created_at'] ?? ''}',
        lastAccessedAt: '${map['last_accessed_at'] ?? ''}',
        ownerKey: '${map['owner_key'] ?? ''}',
        sourceSession: '${map['source_session'] ?? ''}',
      );
}

/// Per-lapisan: jumlah entri + rata-rata skor importance.
class LayerStats {
  const LayerStats({this.count = 0, this.avgScore = 0});
  final int count;
  final double avgScore;

  factory LayerStats.fromMap(Map<String, dynamic> map) => LayerStats(
        count: (map['count'] as num?)?.toInt() ?? 0,
        avgScore: (map['avg_score'] as num?)?.toDouble() ?? 0,
      );
}

/// Memory Explorer (GUI-P1-12): snapshot entri berlapis + stats.
class LayersSnapshot {
  const LayersSnapshot({
    this.stats = const {},
    this.entries = const [],
    this.total = 0,
    this.truncated = false,
  });
  final Map<String, LayerStats> stats;
  final List<LayerEntry> entries;
  final int total;
  final bool truncated;

  factory LayersSnapshot.fromMap(Map<String, dynamic> map) => LayersSnapshot(
        stats: {
          for (final e in (map['stats'] as Map? ?? const {}).entries)
            '${e.key}': LayerStats.fromMap(
                Map<String, dynamic>.from(e.value as Map? ?? const {})),
        },
        entries: [
          for (final e in map['entries'] as List? ?? const [])
            LayerEntry.fromMap(Map<String, dynamic>.from(e as Map)),
        ],
        total: (map['total'] as num?)?.toInt() ?? 0,
        truncated: map['truncated'] == true,
      );
}

/// Memory Explorer (GUI-P1-12): satu dokumen sumber RAG.
class RagDocInfo {
  const RagDocInfo({
    this.docId = '',
    this.chunks = 0,
    this.chars = 0,
    this.preview = '',
  });
  final String docId;
  final int chunks;
  final int chars;
  final String preview;

  factory RagDocInfo.fromMap(Map<String, dynamic> map) => RagDocInfo(
        docId: '${map['doc_id'] ?? ''}',
        chunks: (map['chunks'] as num?)?.toInt() ?? 0,
        chars: (map['chars'] as num?)?.toInt() ?? 0,
        preview: '${map['preview'] ?? ''}',
      );
}

/// Memory Explorer (GUI-P1-12): snapshot sumber RAG grouped per dokumen.
class RagSourcesInfo {
  const RagSourcesInfo({
    this.chunkCount = 0,
    this.docs = const [],
    this.truncated = false,
  });
  final int chunkCount;
  final List<RagDocInfo> docs;
  final bool truncated;

  factory RagSourcesInfo.fromMap(Map<String, dynamic> map) => RagSourcesInfo(
        chunkCount: (map['chunk_count'] as num?)?.toInt() ?? 0,
        docs: [
          for (final d in map['docs'] as List? ?? const [])
            RagDocInfo.fromMap(Map<String, dynamic>.from(d as Map)),
        ],
        truncated: map['truncated'] == true,
      );
}

/// Run-inspector (GUI-P2-04): snapshot {active, recent, truncated}.
class RunsSnapshot {
  const RunsSnapshot({
    required this.active,
    required this.recent,
    required this.truncated,
    this.cost,
  });
  final List<RunEntry> active;
  final List<RunEntry> recent;
  final bool truncated;

  /// F7 — agregasi biaya/token per user/channel/day (`/v1/runs` `cost`).
  final CostSummary? cost;

  factory RunsSnapshot.fromMap(Map<String, dynamic> map) => RunsSnapshot(
        active: [
          for (final r in map['active'] as List? ?? const [])
            RunEntry.fromMap(Map<String, dynamic>.from(r as Map)),
        ],
        recent: [
          for (final r in map['recent'] as List? ?? const [])
            RunEntry.fromMap(Map<String, dynamic>.from(r as Map)),
        ],
        truncated: map['truncated'] == true,
        cost: map['cost'] is Map
            ? CostSummary.fromMap(Map<String, dynamic>.from(map['cost'] as Map))
            : null,
      );
}

/// F7 — agregasi cost/token (window UTC `days` hari) per bucket.
class CostSummary {
  const CostSummary({
    required this.groupBy,
    required this.days,
    required this.totalTurns,
    required this.totalTokensUsed,
    required this.totalToolCalls,
    required this.totalSuccess,
    required this.buckets,
  });

  final String groupBy;
  final int days;
  final int totalTurns;
  final int totalTokensUsed;
  final int totalToolCalls;
  final int totalSuccess;

  /// Urut token terbesar dulu.
  final List<CostSummaryBucket> buckets;

  factory CostSummary.fromMap(Map<String, dynamic> map) {
    final total = Map<String, dynamic>.from(map['total'] as Map? ?? const {});
    return CostSummary(
      groupBy: map['group_by']?.toString() ?? 'user',
      days: map['days'] is int ? map['days'] as int : 7,
      totalTurns: total['turns'] is int ? total['turns'] as int : 0,
      totalTokensUsed:
          total['tokens_used'] is int ? total['tokens_used'] as int : 0,
      totalToolCalls:
          total['tool_calls'] is int ? total['tool_calls'] as int : 0,
      totalSuccess: total['success'] is int ? total['success'] as int : 0,
      buckets: [
        for (final b in map['buckets'] as List? ?? const [])
          CostSummaryBucket.fromMap(Map<String, dynamic>.from(b as Map)),
      ],
    );
  }
}

class CostSummaryBucket {
  const CostSummaryBucket({
    required this.key,
    required this.turns,
    required this.tokensUsed,
    required this.toolCalls,
    required this.success,
  });

  final String key;
  final int turns;
  final int tokensUsed;
  final int toolCalls;
  final int success;

  factory CostSummaryBucket.fromMap(Map<String, dynamic> map) =>
      CostSummaryBucket(
        key: map['key']?.toString() ?? '',
        turns: map['turns'] is int ? map['turns'] as int : 0,
        tokensUsed: map['tokens_used'] is int ? map['tokens_used'] as int : 0,
        toolCalls: map['tool_calls'] is int ? map['tool_calls'] as int : 0,
        success: map['success'] is int ? map['success'] as int : 0,
      );
}

/// Snapshot event hooks (SETTINGS-HOOKS): aturan aktif + statistik fire
/// dari GET /v1/hooks.
class HooksSnapshot {
  const HooksSnapshot({
    this.rules = const [],
    this.stats = const {},
  });

  final List<HookRuleInfo> rules;

  /// Kunci statistik `hooks[<index>]:<target>` dari daemon
  /// (mis. `hooks[0]:webhook`, `hooks[0]:script`).
  final Map<String, HookStatInfo> stats;

  factory HooksSnapshot.fromMap(Map<String, dynamic> map) => HooksSnapshot(
        rules: [
          for (final r in map['rules'] as List? ?? const [])
            HookRuleInfo.fromMap(Map<String, dynamic>.from(r as Map)),
        ],
        stats: {
          for (final e in (map['stats'] as Map? ?? const {}).entries)
            '${e.key}': HookStatInfo.fromMap(
                Map<String, dynamic>.from(e.value as Map)),
        },
      );
}

class HookRuleInfo {
  const HookRuleInfo({
    required this.event,
    this.webhookUrl,
    this.script,
    this.timeoutSec = 30,
    this.env = const {},
  });

  final String event;
  final String? webhookUrl;
  final String? script;
  final int timeoutSec;
  final Map<String, String> env;

  factory HookRuleInfo.fromMap(Map<String, dynamic> map) => HookRuleInfo(
        event: '${map['event'] ?? ''}',
        webhookUrl: map['webhook'] as String?,
        script: map['script'] as String?,
        timeoutSec: map['timeout_sec'] is int ? map['timeout_sec'] as int : 30,
        env: {
          for (final e in (map['env'] as Map? ?? const {}).entries)
            '${e.key}': '${e.value}',
        },
      );

  Map<String, dynamic> toPayload() => {
        'event': event,
        if (webhookUrl != null && webhookUrl!.isNotEmpty)
          'webhook': webhookUrl,
        if (script != null && script!.isNotEmpty) 'script': script,
        'timeout_sec': timeoutSec,
        if (env.isNotEmpty) 'env': env,
      };
}

class HookStatInfo {
  const HookStatInfo({
    this.fires = 0,
    this.failures = 0,
    this.lastError,
    this.lastAt,
  });

  final int fires;
  final int failures;
  final String? lastError;
  final String? lastAt;

  factory HookStatInfo.fromMap(Map<String, dynamic> map) => HookStatInfo(
        fires: map['fires'] is int ? map['fires'] as int : 0,
        failures: map['failures'] is int ? map['failures'] as int : 0,
        lastError: map['last_error'] as String?,
        lastAt: map['last_at'] as String?,
      );
}

/// Snapshot tool hooks (GUI-PH, docs/26 §4): aturan pre/post tool dari
/// GET /v1/tool-hooks. Statistik fire ada di event feed runtime, bukan di
/// snapshot — cukup `rules` + flag `live`.
class ToolHooksSnapshot {
  const ToolHooksSnapshot({
    this.rules = const [],
    this.live = false,
  });

  final List<ToolHookRuleInfo> rules;

  /// True bila daemon menjalankan HookedToolExecutor aktif (aturan berlaku
  /// live tanpa restart).
  final bool live;

  factory ToolHooksSnapshot.fromMap(Map<String, dynamic> map) =>
      ToolHooksSnapshot(
        rules: [
          for (final r in map['rules'] as List? ?? const [])
            ToolHookRuleInfo.fromMap(Map<String, dynamic>.from(r as Map)),
        ],
        live: map['live'] == true,
      );
}

class ToolHookRuleInfo {
  const ToolHookRuleInfo({
    required this.phase,
    required this.tool,
    required this.script,
    this.timeoutSec = 30,
    this.env = const {},
  });

  /// `pre` (sebelum tool; exit 2 menolak) atau `post` (observasional).
  final String phase;

  /// Nama tool atau `*` untuk semua tool.
  final String tool;

  /// Path script relatif dalam workspace.
  final String script;
  final int timeoutSec;
  final Map<String, String> env;

  factory ToolHookRuleInfo.fromMap(Map<String, dynamic> map) =>
      ToolHookRuleInfo(
        phase: '${map['phase'] ?? 'pre'}',
        tool: '${map['tool'] ?? '*'}',
        script: '${map['script'] ?? ''}',
        timeoutSec: map['timeout_sec'] is int ? map['timeout_sec'] as int : 30,
        env: {
          for (final e in (map['env'] as Map? ?? const {}).entries)
            '${e.key}': '${e.value}',
        },
      );

  Map<String, dynamic> toPayload() => {
        'phase': phase,
        'tool': tool,
        'script': script,
        'timeout_sec': timeoutSec,
        if (env.isNotEmpty) 'env': env,
      };
}

/// Snapshot provider smart-home terkonfigurasi host (F6, `GET /v1/smart-home`).
class SmartHomeSnapshot {
  const SmartHomeSnapshot({this.providers = const []});

  final List<String> providers;

  factory SmartHomeSnapshot.fromMap(Map<String, dynamic> map) =>
      SmartHomeSnapshot(
        providers: [
          for (final p in map['providers'] as List? ?? const []) '$p',
        ],
      );
}

/// Satu perangkat smart-home ternormalisasi (F6, `GET /v1/smart-home/devices`).
/// Shape mengikuti `SmartDevice.toJson` di agent_gateway.
class SmartDeviceInfo {
  const SmartDeviceInfo({
    required this.id,
    required this.name,
    required this.provider,
    this.category,
    this.online,
    this.capabilities = const [],
    this.state = const {},
    this.meta = const {},
  });

  final String id;
  final String name;
  final String provider;
  final String? category;
  final bool? online;
  final List<String> capabilities;
  final Map<String, Object?> state;
  final Map<String, Object?> meta;

  factory SmartDeviceInfo.fromMap(Map<String, dynamic> map) => SmartDeviceInfo(
        id: '${map['id'] ?? ''}',
        name: '${map['name'] ?? ''}',
        provider: '${map['provider'] ?? ''}',
        category: map['category'] as String?,
        online: map['online'] as bool?,
        capabilities: [
          for (final c in map['capabilities'] as List? ?? const []) '$c',
        ],
        state: {
          for (final e in (map['state'] as Map? ?? const {}).entries)
            '${e.key}': e.value,
        },
        meta: {
          for (final e in (map['meta'] as Map? ?? const {}).entries)
            '${e.key}': e.value,
        },
      );

  SmartDeviceInfo withState(
    Map<String, Object?> nextState, {
    bool? online,
  }) => SmartDeviceInfo(
        id: id,
        name: name,
        provider: provider,
        category: category,
        online: online ?? this.online,
        capabilities: capabilities,
        state: nextState,
        meta: meta,
      );
}

/// Rule automasi smart-home dari daemon.
class SmartHomeAutomationRuleInfo {
  const SmartHomeAutomationRuleInfo({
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
    this.nextRun,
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
  final String? nextRun;

  factory SmartHomeAutomationRuleInfo.fromMap(Map<String, dynamic> map) =>
      SmartHomeAutomationRuleInfo(
        id: '${map['id'] ?? ''}',
        name: '${map['name'] ?? ''}',
        trigger: '${map['trigger'] ?? 'device_changed'}',
        action: '${map['action'] ?? ''}',
        enabled: map['enabled'] as bool? ?? true,
        provider: '${map['provider'] ?? ''}',
        deviceId: '${map['device_id'] ?? ''}',
        condition: {
          for (final e in (map['condition'] as Map? ?? const {}).entries)
            '${e.key}': e.value,
        },
        config: {
          for (final e in (map['config'] as Map? ?? const {}).entries)
            '${e.key}': e.value,
        },
        cron: map['cron'] as String?,
        timezone: '${map['timezone'] ?? 'UTC'}',
        nextRun: map['next_run'] as String?,
      );

  Map<String, dynamic> toPayload() => {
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
      };
}

/// Satu run riset otomatis (Fase D) dari `GET /v1/research/runs`.
class ResearchRunInfo {
  const ResearchRunInfo({
    required this.runId,
    required this.question,
    required this.status,
    this.startedAt,
    this.finishedAt,
    this.summary,
    this.reportName,
    this.tokensUsed = 0,
    this.toolCallCount = 0,
    this.error,
  });

  final String runId;
  final String question;
  final String status;
  final String? startedAt;
  final String? finishedAt;
  final String? summary;
  final String? reportName;
  final int tokensUsed;
  final int toolCallCount;
  final String? error;

  bool get ok => status == 'ok';

  factory ResearchRunInfo.fromMap(Map<String, dynamic> map) =>
      ResearchRunInfo(
        runId: '${map['run_id'] ?? ''}',
        question: '${map['question'] ?? ''}',
        status: '${map['status'] ?? 'unknown'}',
        startedAt: map['started_at'] as String?,
        finishedAt: map['finished_at'] as String?,
        summary: map['summary'] as String?,
        reportName: map['report'] as String?,
        tokensUsed: (map['tokens_used'] as num?)?.toInt() ?? 0,
        toolCallCount: (map['tool_call_count'] as num?)?.toInt() ?? 0,
        error: map['error'] as String?,
      );
}

/// Satu anggota tim bot (Fase C) — shape mengikuti `AgentSpec` di agent_core.
class TeamMemberInfo {
  const TeamMemberInfo({
    required this.id,
    required this.prompt,
    this.role = 'custom',
    this.tools = const [],
    this.tier = 'standard',
    this.maxTurns = 8,
  });

  final String id;
  final String prompt;
  final String role;
  final List<String> tools;
  final String tier;
  final int maxTurns;

  Map<String, dynamic> toMap() => {
        'id': id,
        'prompt': prompt,
        'role': role,
        if (tools.isNotEmpty) 'tools': tools,
        'tier': tier,
        'max_turns': maxTurns,
      };

  factory TeamMemberInfo.fromMap(Map<String, dynamic> map) => TeamMemberInfo(
        id: '${map['id'] ?? ''}',
        prompt: '${map['prompt'] ?? map['system_prompt'] ?? ''}',
        role: '${map['role'] ?? 'custom'}',
        tools: [
          for (final t in map['tools'] as List? ?? const []) '$t',
        ],
        tier: '${map['tier'] ?? 'standard'}',
        maxTurns: (map['max_turns'] as num?)?.toInt() ?? 8,
      );
}

/// Satu tim bot (Fase C) dari `GET /v1/teams`.
class TeamDoc {
  const TeamDoc({
    required this.id,
    required this.name,
    this.description = '',
    this.members = const [],
  });

  final String id;
  final String name;
  final String description;
  final List<TeamMemberInfo> members;

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'description': description,
        'members': [for (final m in members) m.toMap()],
      };

  factory TeamDoc.fromMap(Map<String, dynamic> map) => TeamDoc(
        id: '${map['id'] ?? ''}',
        name: '${map['name'] ?? ''}',
        description: '${map['description'] ?? ''}',
        members: [
          for (final m in map['members'] as List? ?? const [])
            if (m is Map)
              TeamMemberInfo.fromMap(Map<String, dynamic>.from(m)),
        ],
      );
}

/// Status ESTOP runtime (GUI-P4) dari `GET /v1/estop`.
class EstopSnapshot {
  const EstopSnapshot({
    required this.engaged,
    this.reason,
    this.engagedAt,
  });

  final bool engaged;
  final String? reason;
  final String? engagedAt;

  factory EstopSnapshot.fromMap(Map<String, dynamic> map) => EstopSnapshot(
        engaged: map['engaged'] == true,
        reason: map['reason'] as String?,
        engagedAt: map['engaged_at'] as String?,
      );
}

/// Satu katalog komponen UI (A2UI) dari `GET /v1/surfaces/catalogs`.
class SurfaceCatalogInfo {
  const SurfaceCatalogInfo({
    required this.catalogId,
    required this.components,
  });

  final String catalogId;
  final List<String> components;

  factory SurfaceCatalogInfo.fromMap(Map<String, dynamic> map) =>
      SurfaceCatalogInfo(
        catalogId: '${map['catalog_id'] ?? map['catalogId'] ?? ''}',
        components: [
          for (final c in map['components'] as List? ?? const []) '$c',
        ],
      );
}

/// docs/83 — status TLS dashboard (CA lokal + sertifikat klien), metadata
/// publik dari `GET /v1/tls/status`; null-toleran — field hilang boleh.
class TlsStatus {
  const TlsStatus({
    this.enabled = false,
    this.hostname = '',
    this.tlsPort = 0,
    this.clientCerts = false,
    this.caNotAfter,
    this.leafNotAfter,
    this.caDaysLeft,
    this.leafDaysLeft,
    this.renewMarginDays = 0,
  });

  final bool enabled;
  final String hostname;
  final int tlsPort;
  final bool clientCerts;
  final String? caNotAfter;
  final String? leafNotAfter;
  final int? caDaysLeft;
  final int? leafDaysLeft;
  final int renewMarginDays;

  static TlsStatus? tryFromMap(Map<String, dynamic> map) {
    if (map['enabled'] != true) return null;
    int? optInt(Object? v) => v is int ? v : (v is num ? v.toInt() : null);
    String? optStr(Object? v) => v is String ? v : null;
    return TlsStatus(
      enabled: true,
      hostname: optStr(map['hostname']) ?? '',
      tlsPort: optInt(map['tls_port']) ?? 0,
      clientCerts: map['client_certs'] == true,
      caNotAfter: optStr(map['ca_not_after']),
      leafNotAfter: optStr(map['leaf_not_after']),
      caDaysLeft: optInt(map['ca_days_left']),
      leafDaysLeft: optInt(map['leaf_days_left']),
      renewMarginDays: optInt(map['renew_margin_days']) ?? 0,
    );
  }
}
