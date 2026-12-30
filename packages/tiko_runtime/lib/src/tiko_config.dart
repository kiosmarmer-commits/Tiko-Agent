import 'dart:io';

import 'package:agent_core/agent_core.dart'
    show EgressMode, EgressPolicy, EgressToolRule, parseServiceTier;
import 'package:agent_providers/agent_providers.dart' show findProviderPreset;
import 'package:yaml/yaml.dart';

import 'config_migrations.dart';

/// One provider entry under `providers.chat.<id>`.
class ProviderConfig {
  const ProviderConfig({
    required this.id,
    required this.type,
    this.baseUrl,
    this.model,
    this.apiKeyRef,
    this.scenario,
    this.enabled = true,
    this.apiKeyRefs = const [],
    this.requestTimeoutSec,
    this.streamIdleTimeoutSec,
    this.openAiHints = false,
    this.thinkingEnabled = false,
    this.modelTimeouts = const {},
    this.contextLength,
    this.discoverModels = false,
    this.toolCalling,
    this.vision,
    this.modelPath,
    this.promptFormat,
    this.apiVersion,
    this.region,
    this.accessKeyRef,
    this.secretKeyRef,
    this.sessionTokenRef,
    this.oauthDeviceUrl,
    this.oauthTokenUrl,
    this.oauthClientId,
    this.oauthScopes = const [],
    this.oauthTokenCache,
    this.weight = 1,
    this.cost,
    this.members = const [],
    this.moaStrategy,
    this.moaRanker,
  });

  final String id;

  /// Built-in type, a [providerPresets] id (e.g. `deepseek`), or one of the
  /// Hermes-parity transports: `openai_responses`, `azure_openai`, `bedrock`.
  final String type;
  final String? baseUrl;
  final String? model;

  /// A [SecretRef] such as `env:OPENAI_API_KEY`. Never a raw secret.
  final String? apiKeyRef;

  /// Mock-only behavior selector: plain | assisted | single_tool |
  /// multi_tool | loop_trap. Kosong = `assisted` (jawaban kontekstual).
  final String? scenario;
  final bool enabled;

  /// Credential pool (Hermes-parity): additional SecretRefs; rotated on
  /// 401/429 failures. [apiKeyRef] remains the primary key.
  final List<String> apiKeyRefs;

  /// Provider-wide request timeout in seconds (Hermes-parity
  /// `request_timeout_seconds`).
  final int? requestTimeoutSec;

  /// Idle timeout antar chunk SSE streaming dalam detik
  /// (`stream_idle_timeout_sec`). Null = default provider (3 menit).
  /// Naikkan untuk model lokal lambat (ollama di CPU) yang tidak mengirim
  /// token dalam beberapa menit.
  final int? streamIdleTimeoutSec;

  /// Kirim hint khusus OpenAI ke backend OpenAI-compat
  /// (`openai_hints: true`): `prompt_cache_key`, `service_tier`, dan
  /// `reasoning_effort`. Default false: banyak backend strict (mis.
  /// endpoint OpenAI-compat Google/Gemini) menolak field asing ini dengan
  /// HTTP 400. Hanya nyalakan bila backend memang mendukungnya.
  final bool openAiHints;

  /// Kirim extended thinking legacy Anthropic/Bedrock
  /// (`thinking_enabled: true`): `thinking.type: enabled` + budget dari
  /// reasoning effort. Default false karena jalur budget manual sudah
  /// deprecated — Claude 4.7+ menolak request yang memuatnya (HTTP 400).
  /// Nyalakan hanya untuk model yang masih mendukungnya.
  final bool thinkingEnabled;

  /// Per-model timeout override in seconds.
  final Map<String, int> modelTimeouts;

  /// Capability metadata: context window override for this provider.
  final int? contextLength;

  /// Path file model native (F22, `llama_cpp`): file `.gguf` untuk
  /// provider inferensi lokal via FFI.
  final String? modelPath;

  /// Format prompt provider `llama_cpp` (F24): `plain` (default, format v1
  /// `SYSTEM:/USER:/ASSISTANT:`) atau `chatml` (template ChatML eksplisit).
  /// Null = plain.
  final String? promptFormat;

  /// When true, `tiko models <id>` queries the endpoint's model catalog.
  final bool discoverModels;

  /// Override capability tool calling (default: true, kecuali transport
  /// lokal tanpa dukungan tool seperti `llamacpp`). Null = auto.
  final bool? toolCalling;

  /// Override capability vision (default: true untuk transport dengan blok
  /// gambar native — anthropic/gemini/responses/azure; false untuk lainnya).
  /// Null = auto.
  final bool? vision;

  /// Azure OpenAI `api-version` query parameter.
  final String? apiVersion;

  /// Bedrock AWS region.
  final String? region;

  /// Bedrock credentials as SecretRefs (`env:AWS_ACCESS_KEY_ID`, …).
  final String? accessKeyRef;
  final String? secretKeyRef;
  final String? sessionTokenRef;

  /// OAuth2 device flow (Hermes-parity `*-oauth` providers). Endpoints are
  /// provider-specific; the token is cached at [oauthTokenCache].
  final String? oauthDeviceUrl;
  final String? oauthTokenUrl;
  final String? oauthClientId;
  final List<String> oauthScopes;
  final String? oauthTokenCache;

  /// Hermes-parity P6: prioritas fallback. Urutan fallback (setelah primary)
  /// = weight desc, lalu cost asc, lalu urutan config (stabil). Default 1
  /// = neutral; semua provider setara.
  final int weight;

  /// Hermes-parity P6: biaya relatif per permintaan (opsional, >= 0);
  /// hanya penentu urutan saat [weight] sama, dan `null` = tak diketahui
  /// (diperlakukan netral).
  final double? cost;

  /// MoA (R3): id provider member (proposer) yang dirujuk dari
  /// `providers.chat.*`. Hanya untuk `type: moa`.
  final List<String> members;

  /// MoA: `majority` (default) | `ranker` | `first`.
  final String? moaStrategy;

  /// MoA: id provider aggregator untuk `strategy: ranker`.
  final String? moaRanker;
}

class ConfigValidationException implements Exception {
  ConfigValidationException(this.issues);
  final List<ConfigIssue> issues;

  @override
  String toString() => [
        'Konfigurasi Tiko tidak valid:',
        ...issues.where((issue) => issue.fatal).map((issue) => issue.toString()),
        'Jalankan `tiko doctor` untuk diagnosis atau `tiko config set` untuk perbaikan.',
      ].join('\n');
}

class ConfigIssue {
  const ConfigIssue(this.path, this.message, {this.fatal = true});
  final String path;
  final String message;
  final bool fatal;

  @override
  String toString() => '${fatal ? 'ERROR' : 'WARN'} $path: $message';
}


/// Decision model (Jev / Laya, AGD-02 §3): typed decisions over
/// `POST {baseUrl}/v1/systemone`. Disabled by default; when enabled the
/// Router consults it for need_tools / danger / complexity before picking
/// a tier. Thresholds live in agent_core's DecisionThresholds.
class DecisionConfig {
  const DecisionConfig({
    this.enabled = false,
    this.baseUrl = 'https://api.typesafe.ai',
    this.model = 'jev-latest',
    this.apiKeyRef,
    this.llmFallback = false,
  });

  final bool enabled;
  final String baseUrl;
  final String model;

  /// `env:JEV_API_KEY` — never a raw secret.
  final String? apiKeyRef;

  /// When true and systemone is unreachable, an LLM+JSON decision fallback
  /// is used instead of pure heuristics.
  final bool llmFallback;
}

/// Memory embedding (AGD-04): vectors for semantic recall are only
/// populated when an embedder is explicitly enabled. Default model runs on
/// a local Ollama instance.
class MemoryEmbedConfig {
  const MemoryEmbedConfig({
    this.enabled = false,
    this.baseUrl = 'http://127.0.0.1:11434',
    this.model = 'nomic-embed-text',
    this.provider = 'ollama',
  });

  final bool enabled;
  final String baseUrl;
  final String model;

  /// Sumber embedding: `ollama` (default, daemon lokal) atau `chat`
  /// (provider chat terkonfigurasi yang mendukung `embed()`, mis. Gemini /
  /// OpenAI-compat `/v1/embeddings`). Provider chat tanpa dukungan
  /// embedding menghasilkan error jelas (fail-closed), bukan vektor kosong.
  final String provider;
}

/// S22 — konfigurasi indeks kode semantik (`code.index`). Indexer membaca
/// workspace lokal, menyimpan chunk+embedding persisten (aditif, read-only
/// terhadap kode). Default enabled dengan fallback hashing offline; bila
/// `memory.embed.enabled`, provider embedding dipakai untuk vektor penuh.
class CodeIndexConfig {
  const CodeIndexConfig({
    this.enabled = true,
    this.maxChunks = 6000,
  });

  final bool enabled;
  final int maxChunks;
}

/// G1 (docs/39) — satu server LSP dari config `lsp:<id>` ala OpenCode:
/// `command` argv array (tanpa shell), `extensions` daftar ekstensi file
/// (mis. ['.dart']). Operator-controlled; runtime fail-closed bila binary
/// tidak ditemukan.
class LspConfigEntry {
  const LspConfigEntry({
    required this.id,
    required this.command,
    required this.extensions,
  });

  final String id;
  final List<String> command;
  final List<String> extensions;
}

/// Administrator-declared external memory provider (Hermes-style memory
/// providers). Credentials are references to env vars; raw secrets are
/// never accepted in the YAML configuration.
/// Plugin out-of-process yang di-spawn runtime saat startup (rekomendasi #5).
/// Plugin berjalan sebagai proses OS terpisah dan tunduk pada capability
/// consent sebelum hook-nya aktif.
class ProcessPluginConfig {
  const ProcessPluginConfig({
    required this.name,
    required this.command,
    this.args = const [],
    this.permissions = const [],
  });

  /// Id plugin (`^[a-z][a-z0-9-]{1,63}$`, sama dengan PluginManifest).
  final String name;

  /// Executable yang di-spawn (mis. `dart`, `python3`, binary bundle).
  final String command;
  final List<String> args;

  /// Permission yang diminta (`tools.read`, `memory.write`, dst — kosakata
  /// [PluginPermission]); tidak dikenal = gagal validasi (fail-closed).
  final List<String> permissions;
}

class ExternalMemoryProviderConfig {
  const ExternalMemoryProviderConfig({
    required this.baseUrl,
    this.kind = 'http',
    this.name,
    this.apiKeyRef,
  });

  final String baseUrl;

  /// Adapter shape: `http` (generic REST contract), `mem0`, `honcho`,
  /// `supermemory`, `hindsight`, or `chroma` (self-hosted Chroma REST v2).
  final String kind;

  /// Optional provider id used in merged results and metrics. For `mem0`
  /// it doubles as the default user_id; for `honcho` as the session id;
  /// for `chroma`/`qdrant` it is wajib and names the target collection.
  final String? name;

  /// SecretRef `env:NAME`; null means the endpoint needs no auth.
  final String? apiKeyRef;
}

/// Administrator-declared MCP server. Credentials are references to env vars;
/// raw secrets are never accepted in the YAML configuration.
class McpServerConfig {
  const McpServerConfig({
    required this.id,
    required this.type,
    this.command,
    this.args = const [],
    this.url,
    this.protocolVersion = '2025-11-25',
    this.maxReadRetries = 2,
    this.headerRefs = const {},
    this.allow = const [],
    this.risk = 'high',
    this.enabled = true,
    this.environmentRefs = const {},
    this.allowPrivateNetwork = false,
    this.oauthTokenUrl,
    this.oauthClientId,
    this.oauthClientSecretRef,
    this.oauthScopes = const [],
    this.oauthGrantType = 'client_credentials',
    this.oauthServerUrl,
    this.oauthAuthorizationUrl,
    this.oauthRegistrationUrl,
    this.oauthRedirectPort = 0,
    this.oauthAuthMethod = 'auto',
    this.oauthUseDiscovery = true,
    this.oauthUsePkce = true,
    this.oauthTokenStore,
    this.oauthDeviceAuthUrl,
    this.exposePrompts = true,
    this.exposeResources = true,
  });

  final String id;

  /// stdio (local child process) | http (remote Streamable HTTP endpoint).
  final String type;

  /// Executable for stdio servers; null for http servers.
  final String? command;
  final List<String> args;

  /// MCP endpoint URL for http servers; null for stdio servers.
  final String? url;

  /// Streamable HTTP protocol version offered to the server.
  final String protocolVersion;

  /// Maximum retries for safe/read-only HTTP JSON-RPC methods (0–3).
  final int maxReadRetries;

  /// HTTP header name → `env:VAR` SecretRef (e.g. Authorization).
  final Map<String, String> headerRefs;
  final List<String> allow;
  final String risk;
  final bool enabled;
  final Map<String, String> environmentRefs;
  final bool allowPrivateNetwork;

  /// OAuth 2.0 client-credentials (P2-14): token endpoint URL. Null disables
  /// OAuth for this server.
  final String? oauthTokenUrl;

  /// OAuth client id (public identifier, not a secret).
  final String? oauthClientId;

  /// OAuth client secret as `env:VAR` SecretRef.
  final String? oauthClientSecretRef;

  /// OAuth scopes requested from the token endpoint.
  final List<String> oauthScopes;

  /// Grant OAuth: `client_credentials` (default) atau `authorization_code`
  /// (login browser + PKCE, kompatibel Gmail/Notion/Slack).
  final String oauthGrantType;

  /// URL dasar server MCP untuk discovery RFC 9728 + Resource Indicator
  /// RFC 8707; null berarti pakai [url].
  final String? oauthServerUrl;

  /// Endpoint otorisasi manual (melewati discovery); null = discovery.
  final String? oauthAuthorizationUrl;

  /// Endpoint registrasi dinamis manual (RFC 7591); null = discovery.
  final String? oauthRegistrationUrl;

  /// Port redirect loopback; 0 = ephemeral (disarankan).
  final int oauthRedirectPort;

  /// Cara mengirim kredensial klien: `auto|basic|post|none`.
  final String oauthAuthMethod;

  /// Coba metadata discovery (RFC 9728 + RFC 8414) bila endpoint manual
  /// belum lengkap.
  final bool oauthUseDiscovery;

  /// PKCE S256 (RFC 7636); wajib untuk public client.
  final bool oauthUsePkce;

  /// Path file JSON (mode 0600) penyimpanan token antar proses; null =
  /// runtime memakai path default di dataDir.
  final String? oauthTokenStore;

  /// Endpoint device authorization (RFC 8628) untuk grant `device_code`.
  final String? oauthDeviceAuthUrl;

  /// Ekspos kapabilitas prompts server sebagai tool agent (masih digate
  /// allowlist). Default true.
  final bool exposePrompts;

  /// Ekspos kapabilitas resources server sebagai tool agent (masih digate
  /// allowlist). Default true.
  final bool exposeResources;

  bool get hasOauth =>
      oauthGrantType == 'authorization_code' ||
      oauthGrantType == 'device_code' ||
      (oauthTokenUrl != null &&
          oauthClientId != null &&
          oauthClientSecretRef != null);
}

/// Typed, validated configuration (PRD P0: typed config schema).
/// Reads the existing `config/agent.yaml` layout so old files keep working.
/// Opt-in (E1): deteksi anomali token per skill. Default false.
class TokenAnomalyConfig {
  const TokenAnomalyConfig({
    this.enabled = false,
    this.minSamples = 5,
    this.windowSize = 50,
    this.zMultiplier = 3.0,
    this.minSpikeRatio = 3.0,
    this.cooldownMinutes = 60,
    this.maxQuarantinesPerDay = 3,
  });

  final bool enabled;

  /// Sampel minimum sebelum baseline dipercaya.
  final int minSamples;

  /// Ukuran jendela rolling per skill.
  final int windowSize;

  /// Ambang z-score: tokens > mean + z * stddev.
  final double zMultiplier;

  /// Lantai rasio: tokens >= mean * rasio (anti false-positive baseline
  /// datar).
  final double minSpikeRatio;

  /// Jeda minimum antar alarm untuk skill yang sama.
  final int cooldownMinutes;

  /// Cap karantina skill per UTC day (anti-spam penindakan).
  final int maxQuarantinesPerDay;
}

/// Opt-in (E2): konsolidasi memori idle via LLM auxiliar. Default false.
class IdleConsolidationCfg {
  const IdleConsolidationCfg({
    this.enabled = false,
    this.idleTurns = 25,
    this.minCandidates = 5,
    this.maxEntriesPerBatch = 20,
    this.maxSummariesPerDay = 6,
    this.maxRetention = 0.5,
    this.maxOutputFacts = 8,
  });

  final bool enabled;
  final int idleTurns;
  final int minCandidates;
  final int maxEntriesPerBatch;
  final int maxSummariesPerDay;
  final double maxRetention;
  final int maxOutputFacts;
}

/// Aturan event hook Hermes-parity (P1): event lifecycle runtime memicu
/// POST webhook atau eksekusi script workspace dari config `hooks:`.

class HookRuleConfig {
  const HookRuleConfig({
    required this.event,
    this.webhookUrl,
    this.script,
    this.prompt,
    this.mcpTool,
    this.args = const {},
    this.timeoutSec = 30,
    this.env = const {},
  });

  /// Nama event EventBus (mis. `model.switched`, `approval.denied`) atau
  /// `*` untuk semua event.
  final String event;

  /// URL webhook HTTP(S) — POST JSON `{event, at, data}`. Salah satu dari
  /// [webhookUrl]/[script]/[prompt]/[mcpTool] wajib ada (divalidasi parser).
  final String? webhookUrl;

  /// Path script relatif di dalam workspace (tanpa `..`, tanpa absolut) —
  /// dijalankan via `sh` dengan env minimal `TIKO_EVENT` +
  /// `TIKO_EVENT_DATA_JSON`.
  final String? script;

  /// Handler tipe prompt (paritas Claude Code, docs/26 §P1): teks ini
  /// di-antrekan untuk di-inject ke konteks turn BERIKUTNYA sesi pemicu
  /// (blok `[HOOK PROMPT]`). Maks 4000 karakter — di-clamp, bukan gagal.
  final String? prompt;

  /// Handler tipe MCP tool (paritas Claude Code): nama tool pada registry
  /// (mis. `mcp_server_tool`) yang dipanggil saat hook fire. Hanya berjalan
  /// bila host memasang [HookExecutor.toolRunner]; fire-and-forget.
  final String? mcpTool;

  /// Argumen statis untuk handler [mcpTool] (mapping JSON/YAML sederhana).
  final Map<String, dynamic> args;

  /// Batas waktu 1..120 detik (divalidasi di parser).
  final int timeoutSec;

  /// Variabel env tambahan non-rahasia untuk script hook.
  final Map<String, String> env;

  Map<String, dynamic> toJson() => {
        'event': event,
        if (webhookUrl != null) 'webhook': webhookUrl,
        if (script != null) 'script': script,
        if (prompt != null) 'prompt': prompt,
        if (mcpTool != null) 'mcp_tool': mcpTool,
        if (args.isNotEmpty) 'args': args,
        'timeout_sec': timeoutSec,
        'env': env,
      };

  /// Aturan siap ditulis ke config `hooks:` (Hermes-parity P1).
  Map<String, dynamic> toYamlEntry() => {
        'event': event,
        if (webhookUrl != null) 'webhook': webhookUrl,
        if (script != null) 'script': script,
        if (prompt != null) 'prompt': prompt,
        if (mcpTool != null) 'mcp_tool': mcpTool,
        if (args.isNotEmpty) 'args': args,
        'timeout_sec': timeoutSec,
        if (env.isNotEmpty) 'env': env,
      };

  /// Validasi satu aturan dari payload JSON (API/GUI). Konsisten dengan
  /// parser config `_parseHooks`: aturan tanpa target, timeout out-of-range,
  /// atau path script yang keluar workspace ditolak.
  static List<String> validateJson(Map<String, dynamic> raw) {
    final errors = <String>[];
    final event = raw['event'];
    if (event is! String || event.trim().isEmpty) {
      errors.add('event harus string non-kosong (nama event atau *)');
    }
    final webhook = raw['webhook'];
    if (webhook != null &&
        (webhook is! String ||
            !(webhook.startsWith('http://') ||
                webhook.startsWith('https://')))) {
      errors.add('webhook harus URL http:// atau https://');
    }
    final script = raw['script'];
    if (script != null && script is! String) {
      errors.add('script harus berupa path string');
    }
    final scriptPath = script is String ? script.trim() : null;
    if (scriptPath != null &&
        (scriptPath.startsWith('/') ||
            scriptPath.startsWith('~') ||
            scriptPath.split('/').contains('..'))) {
      errors.add('script harus path relatif dalam workspace (tanpa .. atau absolut)');
    }
    final prompt = raw['prompt'];
    if (prompt != null && prompt is! String) {
      errors.add('prompt harus berupa string');
    }
    final mcpTool = raw['mcp_tool'];
    if (mcpTool != null && (mcpTool is! String || mcpTool.trim().isEmpty)) {
      errors.add('mcp_tool harus nama tool registry non-kosong');
    }
    final argsRaw = raw['args'];
    if (argsRaw != null && argsRaw is! Map) {
      errors.add('args harus mapping');
    }
    final hasTarget =
        (webhook is String && webhook.trim().isNotEmpty) ||
            (scriptPath != null && scriptPath.isNotEmpty) ||
            (prompt is String && prompt.trim().isNotEmpty) ||
            (mcpTool is String && mcpTool.trim().isNotEmpty);
    if (!hasTarget) {
      errors.add('butuh salah satu webhook, script, prompt, atau mcp_tool');
    }
    final timeout = raw['timeout_sec'];
    if (timeout != null &&
        (timeout is! int || timeout < 1 || timeout > 120)) {
      errors.add('timeout_sec harus integer 1..120');
    }
    final env = raw['env'];
    if (env != null) {
      if (env is! Map) {
        errors.add('env harus mapping string');
      } else if (env.keys.any((k) => k is! String) ||
          env.values.any((v) => v is! String)) {
        errors.add('env harus mapping string');
      }
    }
    return errors;
  }

  /// Bangun aturan dari payload JSON yang sudah lolos [validateJson];
  /// field tidak dikenal diabaikan.
  static HookRuleConfig fromJson(Map<String, dynamic> raw) {
    final event = (raw['event'] as String).trim();
    final webhook = (raw['webhook'] as String?)?.trim();
    final script = (raw['script'] as String?)?.trim();
    final prompt = (raw['prompt'] as String?)?.trim();
    final mcpTool = (raw['mcp_tool'] as String?)?.trim();
    final timeout = raw['timeout_sec'];
    final envRaw = raw['env'];
    final argsRaw = raw['args'];
    return HookRuleConfig(
      event: event,
      webhookUrl: (webhook == null || webhook.isEmpty) ? null : webhook,
      script: (script == null || script.isEmpty) ? null : script,
      prompt: (prompt == null || prompt.isEmpty) ? null : prompt,
      mcpTool: (mcpTool == null || mcpTool.isEmpty) ? null : mcpTool,
      args: argsRaw is Map
          ? Map<String, dynamic>.from(argsRaw)
          : const {},
      timeoutSec: timeout is int ? timeout : 30,
      env: envRaw is Map
          ? {
              for (final e in envRaw.entries) '${e.key}': '${e.value}',
            }
          : const {},
    );
  }
}

/// Aturan tool hook per-tool (R3, paritas Claude Code PreToolUse/PostToolUse
/// — docs/26 §4): script workspace dijalankan sebelum (phase `pre`, exit 2 =
/// tolak) atau sesudah (phase `post`, observasional) tool call tertentu.
/// Fail-closed: phase hanya pre|post, script relatif workspace, timeout 1..120.
class ToolHookRuleConfig {
  const ToolHookRuleConfig({
    required this.phase,
    required this.tool,
    required this.script,
    this.timeoutSec = 30,
    this.env = const {},
  });

  /// Fase hook: `pre` (sebelum tool; exit 2 menolak) atau `post`.
  final String phase;

  /// Nama tool, atau `*` untuk semua tool.
  final String tool;

  /// Path script relatif di dalam workspace — dijalankan via `sh` dengan
  /// env minimal `TIKO_TOOL`/`TIKO_TOOL_ARGS_JSON`/`TIKO_HOOK_PHASE`.
  final String script;

  /// Batas waktu 1..120 detik (divalidasi di parser).
  final int timeoutSec;

  /// Variabel env tambahan non-rahasia untuk script hook.
  final Map<String, String> env;

  Map<String, dynamic> toJson() => {
        'phase': phase,
        'tool': tool,
        'script': script,
        'timeout_sec': timeoutSec,
        'env': env,
      };

  /// Validasi satu aturan dari payload JSON (API/GUI). Konsisten dengan
  /// parser config `_parseToolHooks`.
  static List<String> validateJson(Map<String, dynamic> raw) {
    final errors = <String>[];
    final phase = raw['phase'];
    if (phase is! String || (phase != 'pre' && phase != 'post')) {
      errors.add("phase harus 'pre' atau 'post'");
    }
    final tool = raw['tool'];
    if (tool is! String || tool.trim().isEmpty) {
      errors.add('tool harus nama tool non-kosong atau *');
    }
    final script = raw['script'];
    final scriptPath = script is String ? script.trim() : null;
    if (scriptPath == null ||
        scriptPath.isEmpty ||
        scriptPath.startsWith('/') ||
        scriptPath.startsWith('~') ||
        scriptPath.split('/').contains('..')) {
      errors.add(
          'script harus path relatif dalam workspace (tanpa .. atau absolut)');
    }
    final timeout = raw['timeout_sec'];
    if (timeout != null &&
        (timeout is! int || timeout < 1 || timeout > 120)) {
      errors.add('timeout_sec harus integer 1..120');
    }
    final env = raw['env'];
    if (env != null) {
      if (env is! Map ||
          env.keys.any((k) => k is! String) ||
          env.values.any((v) => v is! String)) {
        errors.add('env harus mapping string');
      }
    }
    return errors;
  }

  /// Bangun aturan dari payload JSON yang sudah lolos [validateJson];
  /// field tidak dikenal diabaikan.
  static ToolHookRuleConfig fromJson(Map<String, dynamic> raw) {
    final envRaw = raw['env'];
    return ToolHookRuleConfig(
      phase: (raw['phase'] as String).trim(),
      tool: (raw['tool'] as String).trim(),
      script: (raw['script'] as String).trim(),
      timeoutSec: raw['timeout_sec'] is int ? raw['timeout_sec'] as int : 30,
      env: envRaw is Map
          ? {
              for (final e in envRaw.entries) '${e.key}': '${e.value}',
            }
          : const {},
    );
  }
}

/// Hermes background review (`agent/background_review.py` +
/// `agent/review_idle_queue.py`): konfigurasi review latar otomatis.
/// `enabled` default true (fail-open seperti Hermes).
class ReviewConfig {
  const ReviewConfig({
    this.enabled = true,
    this.idleDelaySec = 5,
    this.cooldownSec = 300,
    this.minMessages = 4,
    this.maxTranscriptChars = 12000,
  });

  final bool enabled;

  /// Jeda idle sebelum review dijalankan setelah turn kasar berakhir
  /// (review_idle_queue: debounce agar review tak mengalahkan turn berikut).
  final int idleDelaySec;

  /// Jarak minimum antar review untuk sesi yang sama.
  final int cooldownSec;

  /// Transcript lebih pendek dari ini tidak di-review.
  final int minMessages;

  final int maxTranscriptChars;
}

/// Hermes Self-RAG evidence gate (audit 2026-11-28 §8.2): konfigurasi gerbang
/// relevansi konteks RAG sebelum disuntikkan ke system prompt. Default on —
/// konteks lemah (false positive BM25) tidak pernah masuk prompt.
class RagConfig {
  const RagConfig({
    this.evidenceGate = true,
    this.evidenceGateMinCoverage = 0.25,
    this.evidenceGateMaxQueryChars = 1000,
    this.contextCompression = false,
    this.contextCompressionRatio = 0.6,
  });

  /// Gerbang Self-RAG aktif; `false` mengembalikan perilaku lama
  /// (semua hasil retrieval langsung masuk prompt).
  final bool evidenceGate;

  /// Ambang coverage lexical minimum (0..1) bila embedder tak terkonfigurasi.
  final double evidenceGateMinCoverage;

  /// Query lebih panjang dari ini dianggap bukan query knowledge (ditolak).
  final int evidenceGateMaxQueryChars;

  /// LLMLingua-lite (docs/102, `rag.context_compression`, default false):
  /// blok konteks RAG dikompresi deterministik (segment-dropping skor
  /// kepentingan leksikal) sebelum masuk prompt. Fail-open: hasil kosong →
  /// teks asli.
  final bool contextCompression;

  /// Rasio target panjang konteks terkompresi (docs/102,
  /// `rag.context_compression_ratio`, 0..1, default 0.6; di-clamp 0.1..0.9
  /// oleh [PromptCompressor]).
  final double contextCompressionRatio;
}

/// Fase 30 — ToT/LATS bounded deep-solve (audit 2026-11-28 §6.5, "adopt
/// selectively"): planner eksplorasi bounded untuk task berat. Default off
/// (panggilan LLM berbiaya) — aktifkan eksplisit via `enabled`.
class AdversarialTwinCfg {
  const AdversarialTwinCfg({
    this.enabled = false,
    this.maxCallsPerDay = 10,
    this.maxTokensPerCall = 700,
    this.maxDraftChars = 4000,
    this.divergenceAlertBelow = 0.15,
    this.autoOnHighRisk = false,
  });

  /// Default off — panggilan LLM kedua berbiaya; aktifkan eksplisit.
  final bool enabled;

  /// Cap panggilan twin per UTC day (fail-closed saat habis).
  final int maxCallsPerDay;

  final int maxTokensPerCall;

  /// Cap karakter draft per permintaan (clamp, bukan tolak).
  final int maxDraftChars;

  /// Divergence di bawah ini pada draft panjang = red flag gema.
  final double divergenceAlertBelow;

  /// Fase 55 — S12 opt-in kedua: verifikasi otomatis (advisory) output turn
  /// yang memakai tool high/critical. Default false; engine tetap di-cap
  /// budget harian `max_calls_per_day`.
  final bool autoOnHighRisk;
}

/// docs/59 — section `autotune:` — auto-tune heuristik fitur orkestra.
///
/// Dua lapis default-off: master `enabled` DAN tiap sub-flag fitur. Bila
/// keduanya tidak diaktifkan operator, tuner tidak pernah elevate apa pun
/// (fail-closed). Hanya fitur non-keamanan yang dapat di-whitelist; knob
/// keamanan (sandbox, private network, flagged tools) tidak tersentuh.
/// Elevasi berlaku in-memory per sesi runtime dan tidak pernah persist.
class AutoTuneCfg {
  const AutoTuneCfg({
    this.enabled = false,
    this.teamReplan = false,
    this.teamMailbox = false,
    this.teamNested = false,
    this.teamVerifyConcurrent = false,
    this.planExecute = false,
    this.teamLedger = false,
    this.maxActivationsPerSession = 8,
    this.cooldownSec = 300,
    this.teamReplanMaxElevated = 1,
  });

  /// Master switch — default off. Tanpa ini tuner pasif total.
  final bool enabled;

  /// Whitelist per fitur (semua default off): tanpa sub-flag, fitur tidak
  /// akan pernah di-elevate meski master on.
  final bool teamReplan;
  final bool teamMailbox;
  final bool teamNested;
  final bool teamVerifyConcurrent;

  /// plan-then-execute otomatis per turn (docs/53) bila whitelist +/atau
  /// LLM meminta via tool `autotune`.
  final bool planExecute;

  /// docs/87 — buku besar tim (docs/85) sebagai kandidat elevasi auto-tune
  /// (sub-whitelist `autotune.team_ledger`, default off).
  final bool teamLedger;

  /// Budget elevasi per sesi runtime (in-memory, reset saat restart).
  final int maxActivationsPerSession;

  /// Cooldown per fitur antar-elevasi (detik).
  final int cooldownSec;

  /// Nilai `maxReplans` saat team_replan di-elevate (1..2).
  final int teamReplanMaxElevated;
}

/// docs/60 — AutonomyCfg: section `autonomy:` (default off dua lapis).
///
/// Profil otonomi operator: satu keputusan eksplisit yang menyalakan paket
/// fitur otonom sekaligus (autopilot misi, tool-maker auto, SWE pipeline,
/// plan-then-execute, orkestra tim penuh, auto-tune, check-in proaktif)
/// dan — bila [godmode] — menaikkan tool high-risk ke auto di gate izin.
///
/// Konvensi repo tetap terjaga:
/// - **Default off**: `profile: 'off'` → perilaku runtime identik dengan
///   sebelum fitur ini ada (nol regresi).
/// - **Operator-only**: section ini TIDAK ada di whitelist REST/tool config
///   (`agent_config_api.dart`) — hanya file config milik operator yang
///   bisa mengubahnya; LLM tidak punya jalur menaikkan otonomi sendiri.
/// - **Bukan tak terbatas**: budget di bawah tetap berlaku (nilai lebih
///   longgar dari default, bukan infinity) — ESTOP, cooldown, dan circuit
///   breaker tidak pernah dimatikan profil.
class AutonomyCfg {
  const AutonomyCfg({
    this.profile = 'off',
    this.godmode = false,
    this.reportChannel = '',
    this.maxMissionsPerCycle = 2,
    this.toolMakerPerDay = 6,
    this.teamReplanMax = 2,
  })  : assert(maxMissionsPerCycle >= 1 && maxMissionsPerCycle <= 5),
        assert(toolMakerPerDay >= 1 && toolMakerPerDay <= 20),
        assert(teamReplanMax >= 1 && teamReplanMax <= 2);

  /// 'off' (default) | 'autopilot'. Nilai lain diabaikan → off (fail-closed).
  final String profile;

  /// Sub-knob operator-only: tool high-risk juga auto di gate izin.
  /// Hanya berpengaruh bila [profile] == 'autopilot'. Tool kredensial
  /// (`secret_broker`) TIDAK PERNAH auto walau godmode (hard deny-list).
  final bool godmode;

  /// Label kanal tujuan laporan otonom (metadata event `report.ready`);
  /// kosong = tanpa hint kanal (laporan tetap via event/webhook).
  final String reportChannel;

  /// Budget misi per tick autopilot saat profil menyalakan autopilot
  /// (clamp 1..5, konsisten cap engine).
  final int maxMissionsPerCycle;

  /// Budget instalasi tool otonom per hari saat profil menyalakan
  /// tool-maker auto (clamp 1..20).
  final int toolMakerPerDay;

  /// Nilai `maxReplans` orkestra saat profil aktif dan operator tidak
  /// mengatur `agent.team_replan_max` (clamp 1..2, konsisten cap replan).
  final int teamReplanMax;
}

/// docs/73 jalur A — section `meta:`: katalog produk resmi Meta
/// (Commerce Platform) + Marketplace Approval API. Default OFF
/// (`catalog_token` kosong → tool `meta_catalog` tidak terdaftar).
/// Kredensial hanya via referensi env `env:VAR` — literal tidak dipakai.
class MetaCfg {
  const MetaCfg({
    this.catalogTokenRef = '',
    this.catalogBaseUrl = 'https://graph.facebook.com',
    this.catalogVersion = 'v23.0',
    this.catalogId = '',
    this.merchantSettingsId = '',
  });

  /// Referensi env `env:NAMA_VAR` token akses Graph API.
  final String catalogTokenRef;

  /// Base URL Graph API (bisa diarahkan ke mock/proxy internal).
  final String catalogBaseUrl;

  /// Versi Graph API, mis. `v23.0`.
  final String catalogVersion;

  /// Id product catalog dari Commerce Manager (wajib untuk `items_batch`).
  final String catalogId;

  /// Id merchant settings seller (wajib untuk aksi approval Marketplace).
  final String merchantSettingsId;
}

/// Fase 55 — Voice wiring (docs/23 §5b.6): section `voice:`. Default OFF
/// (`tts_provider` kosong). Kunci API hanya via referensi env `env:VAR`.
class VoiceCfg {
  const VoiceCfg({
    this.ttsProvider = '',
    this.ttsBaseUrl = '',
    this.ttsApiKeyRef = '',
    this.defaultVoice = '',
    this.defaultModel = '',
    this.commandTemplate = const [],
    this.sttProvider = '',
    this.sttBaseUrl = '',
    this.sttApiKeyRef = '',
    this.sttModel = 'whisper-1',
    this.replyVoice = false,
    this.replyVoiceMaxChars = 1000,
  });

  /// Id provider pada katalog `TtsProviderFactory` ('' = voice off).
  final String ttsProvider;

  final String ttsBaseUrl;

  /// Referensi env `env:NAMA_VAR`; literal kunci tidak pernah dipakai.
  final String ttsApiKeyRef;

  final String defaultVoice;

  final String defaultModel;

  /// Template argv untuk provider `custom`/unknown id (fail-closed: wajib
  /// bila id tidak ada di katalog).
  final List<String> commandTemplate;

  /// STT (docs/71) — transkripsi audio → teks melalui provider yang dipilih.
  /// `sttProvider` kosong = tool `speech_stt` tidak terdaftar; `sttBaseUrl`
  /// kosong memakai default provider-specific. Kunci API hanya via referensi
  /// env `voice.stt_api_key: env:VAR` (fail-closed).
  final String sttProvider;
  final String sttBaseUrl;
  final String sttApiKeyRef;
  final String sttModel;

  /// Balasan suara per-channel (docs/86): bila true DAN provider TTS aktif
  /// (`voice.tts_provider`), balasan ke chat yang pesan terakhirnya suara/
  /// audio dikirim sebagai audio pada channel yang mendukung (Telegram,
  /// WhatsApp, Discord). Gagal sintesis atau kirim jatuh balik ke teks biasa
  /// (fail-open — balasan tidak pernah hilang). Default off.
  final bool replyVoice;

  /// Cap karakter teks yang disintesis ke audio (clamp 200..4096). Teks lebih
  /// panjang tetap dikirim sebagai teks — mencegah audio maraton dan biaya
  /// TTS membengkak.
  final int replyVoiceMaxChars;
}

class DeepSolveCfg {
  const DeepSolveCfg({
    this.enabled = false,
    this.branching = 2,
    this.depth = 2,
    this.maxLlmCalls = 8,
    this.maxTokensPerCall = 800,
    this.maxWallClockSec = 120,
  })  : assert(branching >= 1 && branching <= 4),
        assert(depth >= 1 && depth <= 3),
        assert(maxLlmCalls >= 1 && maxLlmCalls <= 64),
        assert(maxWallClockSec >= 5);

  /// Default off — panggilan LLM berbiaya; aktifkan eksplisit.
  final bool enabled;

  /// Kandidat pendekatan per level (ToT branching factor).
  final int branching;

  /// Kedalaman refine (LATS-style depth); 1 = expand + judge saja.
  final int depth;

  /// Cap keras total panggilan LLM per solve.
  final int maxLlmCalls;

  /// Cap max_tokens per panggilan LLM.
  final int maxTokensPerCall;

  /// Cap wall-clock per solve.
  final int maxWallClockSec;
}

/// Fase F14 (V5 otonomi) — ekonomi otonomi: policy downgrade ke model lokal
/// saat kredit harian mendekati limit. Default off — mengubah pilihan routing
/// hanya bila diaktifkan eksplisit (fail-closed konsisten konvensi repo).
class EconomyCfg {
  const EconomyCfg({
    this.enabled = false,
    this.downgradeRatio = 0.8,
    this.localProvider,
  }) : assert(downgradeRatio >= 0.1 && downgradeRatio <= 1.0);

  /// Default off — policy tidak mengubah routing bila mati.
  final bool enabled;

  /// Rasio pemicu: downgrade aktif saat `spent_today >= ratio * limit`.
  /// Harus 0.1..1.0.
  final double downgradeRatio;

  /// Id provider lokal tujuan downgrade. Null = auto-detect dari tipe
  /// provider lokal (`ollama`, `ollama_native`, `llamacpp`).
  final String? localProvider;
}

/// Fase 34 — GraphRAG-lite (audit §6 #13): pipeline query graph simpul ke
/// agent utama. Default off + butuh vault_dir — khusus pengguna simpul.
class GraphRagCfg {
  const GraphRagCfg({
    this.enabled = false,
    this.vaultDir = '',
    this.maxHops = 2,
    this.maxNotes = 500,
  })  : assert(maxHops >= 1 && maxHops <= 4),
        assert(maxNotes >= 1);

  final bool enabled;
  final String vaultDir;
  final int maxHops;
  final int maxNotes;
}

/// Fase 35 — inter-agent messaging AutoGen-style (audit §6 #14): group chat
/// bergiliran dengan speaker selection + terminasi TERMINATE. Default off
/// (panggilan LLM berbiaya per putaran) — aktifkan eksplisit via `enabled`.
class GroupChatCfg {
  const GroupChatCfg({
    this.enabled = false,
    this.maxRounds = 8,
    this.maxCharsPerMessage = 4000,
    this.maxTranscriptMessages = 20,
    this.speakerSelection = 'round_robin',
    this.maxAgents = 8,
  })  : assert(maxRounds >= 1 && maxRounds <= 24),
        assert(maxCharsPerMessage >= 200),
        assert(maxTranscriptMessages >= 2),
        assert(maxAgents >= 2 && maxAgents <= 12);

  /// Default off — panggilan LLM berbiaya per putaran; aktifkan eksplisit.
  final bool enabled;

  /// Cap keras jumlah putaran percakapan.
  final int maxRounds;

  /// Truncation konten per pesan (keamanan konteks).
  final int maxCharsPerMessage;

  /// Jumlah pesan terakhir yang dikirim ke pembicara berikutnya.
  final int maxTranscriptMessages;

  /// 'round_robin' (deterministik, default) atau 'auto' (LLM, fail-open).
  final String speakerSelection;

  /// Cap jumlah anggota yang ikut percakapan (dari roster tim).
  final int maxAgents;
}

/// Fase 37 — LATM maker/user tool-generation pipeline (audit §6 #16):
/// maker LLM mendesain tool reusable + contract tests; default on
/// dengan konfirmasi approval per pemanggilan (risk high + never cache).
class ToolMakerCfg {
  const ToolMakerCfg({
    this.enabled = true,
    this.maxTests = 8,
    this.maxCommandParts = 12,
    this.autoEnabled = false,
    this.autoMissedThreshold = 3,
    this.autoErrorThreshold = 5,
    this.autoCooldownMinutes = 360,
    this.autoMaxPerDay = 2,
    this.cacheEnabled = true,
  })  : assert(maxTests >= 1 && maxTests <= 16),
        assert(maxCommandParts >= 2 && maxCommandParts <= 32),
        assert(autoMissedThreshold >= 2 && autoMissedThreshold <= 20),
        assert(autoErrorThreshold >= 2 && autoErrorThreshold <= 50),
        assert(autoCooldownMinutes >= 1 && autoCooldownMinutes <= 60 * 24 * 7),
        assert(autoMaxPerDay >= 1 && autoMaxPerDay <= 20);

  /// Default on (Fase 37): setiap pemanggilan tetap wajib konfirmasi
  /// approval (risk high + never cache), contract tests fail-closed tanpa
  /// sandbox, dan registrasi butuh LLM auxiliar. Matikan eksplisit via
  /// `tool_maker.enabled: false` bila ingin menutup jalur pembuatan tool.
  final bool enabled;

  /// Cap jumlah contract tests per tool hasil maker.
  final int maxTests;

  /// Cap jumlah bagian command sandbox.
  final int maxCommandParts;

  /// Fase 50 — pemicu otonom: auto-trigger pipeline saat missed-tool /
  /// tool-error berulang. Default off (LLM + instalasi tool nyata).
  final bool autoEnabled;

  /// Ambang pemanggilan tool yang tidak terdaftar sebelum auto-trigger.
  final int autoMissedThreshold;

  /// Ambang error tool terdaftar yang sama sebelum auto-trigger.
  final int autoErrorThreshold;

  /// Cooldown percobaan per-signature (menit).
  final int autoCooldownMinutes;

  /// Batas instalasi otonom per hari.
  final int autoMaxPerDay;

  /// Fase 50 — cache lintas-instansi tool `made_*` (manifest ber-checksum,
  /// contract tests wajib lulus saat load). Default on bila enabled.
  final bool cacheEnabled;
}

/// Fase 50 — evolusi prompt reflektif (GEPA/AutoGuide-style): refleksi
/// trajektori → kandidat guideline → A/B tugas golden → promosi fail-closed.
/// Default off — satu siklus memanggil LLM + menjalankan eval nyata.
class PromptEvolutionCfg {
  const PromptEvolutionCfg({
    this.enabled = false,
    this.repeats = 2,
    this.maxTasks = 12,
    this.minImprovement = 0.05,
    this.maxGuidelineChars = 1200,
    this.maxLedgerEntries = 50,
  })  : assert(repeats >= 1 && repeats <= 5),
        assert(maxTasks >= 1 && maxTasks <= 100),
        assert(minImprovement >= 0 && minImprovement <= 0.5),
        assert(maxGuidelineChars >= 100 && maxGuidelineChars <= 8000),
        assert(maxLedgerEntries >= 5 && maxLedgerEntries <= 500);

  /// Default off — aktifkan eksplisit via `prompt_evolution.enabled: true`.
  final bool enabled;

  /// Pengulangan evaluasi interleaved per tugas.
  final int repeats;

  /// Batas jumlah tugas golden per siklus.
  final int maxTasks;

  /// Kenaikan weighted-rate minimum agar kandidat dipromosikan.
  final double minImprovement;

  /// Batas panjang teks guideline.
  final int maxGuidelineChars;

  /// Batas jumlah entri ledger.
  final int maxLedgerEntries;
}

/// Fase 38 — Routines (paritas Grok Bot "observe → retain → rerun"): rekam
/// langkah tool-call sukses menjadi resep deterministik yang bisa dijalankan
/// ulang tanpa LLM. Default off — replay mengeksekusi tool nyata.
class RoutineCfg {
  const RoutineCfg({
    this.enabled = false,
    this.maxSteps = 64,
    this.maxArgsChars = 2000,
  })  : assert(maxSteps >= 1 && maxSteps <= 256),
        assert(maxArgsChars >= 64);

  /// Default off — replay mengeksekusi tool nyata; aktifkan eksplisit.
  final bool enabled;

  /// Cap jumlah langkah per resep (resep panjang tidak aman direplay).
  final int maxSteps;

  /// Truncation nilai string argumen saat perekaman.
  final int maxArgsChars;
}

/// Fase 39 — AuthorizationMemory (paritas Grok Bot "smarter approvals"):
/// mengingat aksi (tool + hash argumen) yang sudah di-approve agar approval
/// sama tidak ditanyakan berulang dalam jendela TTL. Default off — mengubah
/// semantik approval; aktifkan eksplisit.
class AuthorizationMemoryCfg {
  const AuthorizationMemoryCfg({
    this.enabled = false,
    this.ttlMinutes = 60,
    this.maxEntries = 256,
    this.neverCacheTools = const ['tool_maker', 'spawn_subagent', 'routine', 'bot_manage'],
  })  : assert(ttlMinutes >= 5 && ttlMinutes <= 10080),
        assert(maxEntries >= 1 && maxEntries <= 2000);

  /// Default off — approval tetap selalu ditanyakan; aktifkan eksplisit.
  final bool enabled;

  /// Umur otorisasi tersimpan (menit).
  final int ttlMinutes;

  /// Cap jumlah entry tersimpan (yang tertua dibuang).
  final int maxEntries;

  /// Tool yang tidak boleh diotorisasi otomatis (fail-closed permanen).
  final List<String> neverCacheTools;
}

/// Fase 40 — Review learnings queue (paritas Grok Bot "Review learnings"):
/// pelajaran bot diantrikan dan wajib approve owner sebelum masuk memori
/// bot. Default off — tool hanya terdaftar bila operator mengaktifkan.
class ReviewLearningsCfg {
  const ReviewLearningsCfg({
    this.enabled = false,
    this.maxProposals = 200,
    this.maxLearningsPerBot = 64,
  })  : assert(maxProposals >= 1 && maxProposals <= 1000),
        assert(maxLearningsPerBot >= 1 && maxLearningsPerBot <= 256);

  /// Default off — aktifkan eksplisit via `enabled`.
  final bool enabled;

  /// Cap jumlah proposal tersimpan di antrian.
  final int maxProposals;

  /// Cap pelajaran approved per bot.
  final int maxLearningsPerBot;
}

/// Fase 44 — Proactive check-ins (paritas Grok Bot): bot menawarkan bantuan
/// pada sesi idle, dipicu tick deterministik. Default off — mengirim pesan
/// tanpa diminta; aktifkan eksplisit.
class ProactiveCheckinCfg {
  const ProactiveCheckinCfg({
    this.enabled = false,
    this.idleMinutes = 30,
    this.maxPerSessionPerDay = 2,
    this.maxSessionsPerTick = 10,
  })  : assert(idleMinutes >= 1 && idleMinutes <= 10080),
        assert(maxPerSessionPerDay >= 1 && maxPerSessionPerDay <= 20),
        assert(maxSessionsPerTick >= 1 && maxSessionsPerTick <= 100);

  /// Default off — kirim pesan proaktif butuh persetujuan operator.
  final bool enabled;

  /// Sesi dianggap idle setelah sekian menit tanpa aktivitas.
  final int idleMinutes;

  /// Budget anti-spam: maks check-in per sesi per hari.
  final int maxPerSessionPerDay;

  /// Cap sesi yang dilayani per tick scheduler.
  final int maxSessionsPerTick;
}

/// Fase 45 — Marketplace skill packages: export/import paket tool buatan
/// (`made_*`) ber-checksum. Default off — impor mengeksekusi command nyata.
class ToolPackageCfg {
  const ToolPackageCfg({this.enabled = false, this.maxTools = 32})
      : assert(maxTools >= 1 && maxTools <= 128);

  /// Default off — aktifkan eksplisit.
  final bool enabled;

  /// Cap jumlah tool per paket.
  final int maxTools;
}

/// Fase 46 — CRITIC universal final-claim gate: periksa klaim jawaban final
/// sebelum diserahkan. Default off — mengubah jawaban user; aktifkan
/// eksplisit. Mode `llm` berbiaya tambahan.
class CriticCfg {
  const CriticCfg({this.enabled = false, this.mode = 'deterministic'})
      : assert(mode == 'deterministic' || mode == 'llm');

  /// Default off — aktifkan eksplisit.
  final bool enabled;

  /// `deterministic` (default) atau `llm` (judge auxiliar tambahan).
  final String mode;
}

/// Fase 49 — SWE pipeline lanjutan (issue → localize → edit → validate).
/// Default off — turn LLM berulang + verifikasi nyata.
class SweCfg {
  const SweCfg({this.enabled = false, this.maxIterations = 3})
      : assert(maxIterations >= 1 && maxIterations <= 8);

  /// Default off — aktifkan eksplisit.
  final bool enabled;

  /// Cap iterasi fix per run.
  final int maxIterations;
}

/// docs/20 §6 — pipeline dataset training AI lokal. Default off:
/// dataset hanya dibangun bila fitur diaktifkan eksplisit DAN user memberi
/// consent per sumber data (fail-closed, lihat [TrainingConsentLedger]).
class TrainingDataCfg {
  const TrainingDataCfg({
    this.enabled = false,
    this.minQuality = 55,
    this.includeFailures = false,
    this.format = 'messages',
  })  : assert(minQuality >= 0 && minQuality <= 100),
        assert(
            format == 'messages' ||
                format == 'sharegpt' ||
                format == 'dpo' ||
                format == 'text');

  /// Default off — aktifkan eksplisit.
  final bool enabled;

  /// Ambang skor kualitas deterministik 0..100 (docs/20 §6 item 3).
  final int minQuality;

  /// Sertakan trayektori gagal sebagai negative sample (Agent-FLAN [3]).
  final bool includeFailures;

  /// Format dataset: `messages` | `sharegpt` | `dpo` | `text`.
  final String format;
}

/// Fase 31 — classifier heuristik task (audit 2026-11-28 §7.2): deterministik,
/// tanpa LLM, advisory-only. Default on.
class TaskClassifierCfg {
  const TaskClassifierCfg({
    this.enabled = true,
    this.fastMaxChars = 200,
    this.extraKeywords = const {},
  }) : assert(fastMaxChars >= 0);

  final bool enabled;

  /// Input tanpa sinyal ≤ panjang ini → mode fast.
  final int fastMaxChars;

  /// Keyword tambahan per mode (key: coding/research/knowledge/plan/deep/tool).
  final Map<String, List<String>> extraKeywords;

  List<String> keywordsFor(String mode) => extraKeywords[mode] ?? const [];
}

/// Hermes gateway idle compaction (`170d9637`): sesi yang menganggur
/// melewati ambang idle dikompaksi di latar per channel sehingga pesan
/// pertama setelah idle panjang tidak menunggu ringkasan. Default off
/// (panggilan LLM latar berbiaya) — aktifkan eksplisit via `enabled`.
class IdleCompactionConfig {
  const IdleCompactionConfig({
    this.enabled = false,
    this.afterSec = 3600,
    this.tickSec = 60,
    this.minMessages = 8,
    this.minTokens = 1000,
    this.channelOverrides = const {},
  });

  final bool enabled;

  /// Sesi dianggap idle setelah sekian detik tanpa aktivitas; 0 = off global.
  final int afterSec;

  /// Periode housekeeping tick pemindai sesi idle.
  final int tickSec;

  /// Riwayat lebih pendek dari ini tidak layak diringkas.
  final int minMessages;

  /// Estimasi token riwayat di bawah ini tidak layak diringkas.
  final int minTokens;

  /// Override ambang per channel (`<channel>: detik`); `0` = off channel
  /// itu; channel tanpa entri memakai [afterSec] global.
  final Map<String, int> channelOverrides;
}

/// F18 (docs/15 §19) — mission autopilot: loop otonom periodik yang
/// memindai sinyal kegagalan lalu mengeksekusi kartu misi backlog tanpa
/// pemicu manual. Default `enabled: false` (fail-closed — memicu LLM dan
/// aksi ber-tool berkala), diaktifkan eksplisit via config.
class MissionAutopilotConfig {
  const MissionAutopilotConfig({
    this.enabled = false,
    this.intervalSec = 1800,
    this.maxMissionsPerCycle = 1,
    this.scanFirst = true,
  });

  final bool enabled;

  /// Periode tick autopilot; 0 = off.
  final int intervalSec;

  /// Maks kartu misi yang dikerjakan per tick.
  final int maxMissionsPerCycle;

  /// Jalankan mission scan (usulkan kartu dari sinyal) sebelum eksekusi.
  final bool scanFirst;
}

/// F19 (docs/15 §20) — kebijakan retensi sinyal mission scan (anti-churn
/// otonom): batasi berapa kali misi tindak lanjut boleh diusulkan per
/// sumber sinyal dan seberapa sering. Default `enabled: true` karena
/// sifatnya protektif (membatasi pembakaran kredit), bukan fitur berisiko.
class MissionRetentionCfg {
  const MissionRetentionCfg({
    this.enabled = true,
    this.maxFollowupsPerSource = 3,
    this.cooldownSec = 0,
  });

  final bool enabled;

  /// Maks kartu misi yang ditambahkan per sumber sinyal (clamp 0..20);
  /// tercapai → sinyal diblokir dari scan berikutnya.
  final int maxFollowupsPerSource;

  /// Jeda minimum antar penambahan kartu per sumber sinyal, detik
  /// (clamp 0..604800); 0 = tanpa cooldown.
  final int cooldownSec;
}

/// Hermes webhook outbound (`agent/webhook_outbound.py`): satu endpoint
/// tujuan event runtime. `events` kosong = semua event; non-kosong = filter
/// prefix tipe event. Secret kosong/null = POST tanpa header tanda tangan.
class OutboundWebhookConfig {
  const OutboundWebhookConfig({
    required this.url,
    this.secret,
    this.events = const [],
  });

  final String url;
  final String? secret;
  final List<String> events;
}

/// R7 (docs/31): parse `oauth.connections.<name>` sebagai raw map —
/// validasi HTTPS/env-ref dilakukan di OAuthConnectionConfig.fromMap.
Map<String, Map<String, dynamic>> _parseOauthConnections(dynamic root) {
  if (root is! Map) return const {};
  final oauth = root['oauth'];
  if (oauth is! Map) return const {};
  final connections = oauth['connections'];
  if (connections is! Map) return const {};
  final result = <String, Map<String, dynamic>>{};
  for (final entry in connections.entries) {
    if (entry.value is Map) {
      result['${entry.key}'] =
          Map<String, dynamic>.from(entry.value as Map);
    }
  }
  return result;
}

/// docs/69: parse `oauth.social.<platform>` sebagai raw map — URL/token
/// endpoint diambil dari preset resmi di agent_tools (social_oauth.dart).
Map<String, Map<String, dynamic>> _parseOauthSocial(dynamic root) {
  if (root is! Map) return const {};
  final oauth = root['oauth'];
  if (oauth is! Map) return const {};
  final social = oauth['social'];
  if (social is! Map) return const {};
  final result = <String, Map<String, dynamic>>{};
  for (final entry in social.entries) {
    if (entry.value is Map) {
      result['${entry.key}'] =
          Map<String, dynamic>.from(entry.value as Map);
    }
  }
  return result;
}

/// docs/69: parse section `social:` — raw map per platform; validasi
/// env-ref/https dilakukan di SocialPlatformConfig.fromMap (agent_tools).
Map<String, Map<String, dynamic>> _parseSocialPlatforms(dynamic root) {
  if (root is! Map) return const {};
  final social = root['social'];
  if (social is! Map) return const {};
  final platforms = social['platforms'];
  if (platforms is! Map) return const {};
  final result = <String, Map<String, dynamic>>{};
  for (final entry in platforms.entries) {
    if (entry.value is Map) {
      result['${entry.key}'] =
          Map<String, dynamic>.from(entry.value as Map);
    }
  }
  return result;
}

class TikoConfig {
  TikoConfig({
    this.profile = 'default',
    this.workspace = '.',
    this.dataDir = 'data',
    this.logsDir = 'logs',
    this.dbPath = 'data/agent.db',
    this.defaultProvider = 'mock',
    this.providers = const {},
    this.tierProviders = const {},
    this.permissionMode = 'ask',
    this.shellAllowlist = const ['ls', 'cat', 'git status', 'pwd', 'echo'],
    this.requireConfirm = const [
      'write_file',
      'patch_file',
      'delete_file',
      'move_copy',
      'shell',
      'http_request',
      'schedule_job',
    ],
    this.securityProfile = 'strict',
    this.riskOverrides = const {},
    this.httpDomainAllowlist = const [],
    this.browserReadUrl = true,
    this.browserExecuteUrl = true,
    this.browserDownloadUrl = true,
    this.nousPortalEnabled = false,
    this.nousPortalBaseUrl = 'https://api.nousresearch.com',
    this.nousPortalApiKeyRef,
    this.nousPortalClientId = 'tiko-agent',
    this.nousPortalDeviceAuthUrl = '',
    this.nousPortalTokenUrl = '',
    this.nousPortalScopes = const [],
    this.lspServers = const [],
    this.formatterRules = const {},
    this.apiDiscovery = false,
    this.discoveryPort = 47819,
    this.a2uiOpenUrlAllow = const [],
    this.mcpServers = const [],
    this.oauthConnections = const {},
    this.oauthSocial = const {},
    this.socialEnabled = false,
    this.socialDryRun = false,
    this.socialMarketplaceBrowser = false,
    this.socialMarketplaceAckTos = false,
    this.socialPlatforms = const {},
    this.mcpAnswerServerRequests = false,
    this.skillsAutoInstallDeps = false,
    this.mcpLazySchemas = false,
    this.mcpAllowFlaggedTools = false,
    this.mcpLazyStart = false,
    this.toolsDisabled = const [],
    this.decision = const DecisionConfig(),
    this.memoryEmbed = const MemoryEmbedConfig(),
    this.codeIndex = const CodeIndexConfig(),
    this.memoryProviders = const [],
    this.processPlugins = const [],
    this.hooks = const [],
    this.toolHooks = const [],
    this.searxngBaseUrl = 'http://127.0.0.1:8080',
    this.tavilyApiKeyRef,
    this.brightdataApiKeyRef,
    this.apifyApiKeyRef,
    this.falApiKeyRef,
    this.openaiApiKeyRef,
    this.maxIterations = 12,
    this.maxTokensPerTask = 60000,
    this.maxWallClockSec = 300,
    this.maxToolCalls = 30,
    this.toolSubsetThreshold = 24,
    this.toolSubsetK = 20,
    this.toolDescMaxChars = 0,
    this.skillDescMaxChars = 0,
    this.skillSemantic = false,
    this.skillSemanticThreshold = 0.82,
    this.teamMaxSlotChars = 0,
    this.teamReplanMax = 0,
    this.teamMailbox = false,
    this.teamNested = false,
    this.teamVerifyConcurrent = false,
    this.teamLedger = false,
    this.teamLedgerPersist = false,
    this.teamLedgerCurate = false,
    this.credentialMaxAgeDays = 90,
    this.contextCompaction = true,
    this.compactorThresholdRatio = 0.7,
    this.compactorKeepLastN = 6,
    this.compactorKeepLastPerTool = const <String, int>{},
    this.compactorMaxSoftTokens = 6000,
    this.compactorRecursiveSummary = false,
    this.deltaCompaction = false,
    this.deltaCompactionMaxBullets = 96,
    this.apiPort = 8787,
    this.apiHost = '127.0.0.1',
    this.apiAllowedHosts = const <String>[],
    this.apiMdns = false,
    this.apiMdnsHostname = 'tiko.local',
    this.apiUiCookieLan = false,
    this.apiTls = false,
    this.apiTlsPort = 8443,
    this.apiTlsCaDir = '',
    this.apiClientCerts = false,
    this.apiMtls = false,
    this.enableImageGeneration = false,
    this.enableVideoGeneration = false,
    this.enableVision = false,
    this.sandboxDockerPersistent = false,
    this.sandboxNetworkProxy = '',
    this.sandboxAllowHostExec = false,
    this.agentEditLoopVerify = false,
    this.agentIdeIntegration = false,
    this.agentComputerUse = false,
    this.agentDbSearchPaths = const [],
    this.agentMemoryAmem = false,
    this.agentMemoryMultihop = false,
    this.agentRagHyde = false,
    this.agentPlanExecute = false,
    this.agentPlanThenExecute = false,
    this.agentPlanThenExecuteMaxSteps = 5,
    this.agentStabilizePrefix = false,
    this.agentToolResultCache = false,
    this.agentToolResultCacheAllowlist = const [],
    this.agentAdaptiveEffort = false,
    this.agentCacheAccounting = false,
    this.cascadeEnabled = false,
    this.cascadeCheap = '',
    this.cascadeVerifier = '',
    this.cascadeExpensive = '',
    this.routingWeightedLoadbalance = false,
    this.routingRules = const [],
    this.routingSemantic = false,
    this.routingSemanticThreshold = 0.82,
    this.routingSemanticRoutes = const [],
    this.agentRetryStatusCodes = const [],
    this.cascadeAnswerCache = false,
    this.cascadeAnswerCacheThreshold = 0.95,
    this.cascadeAnswerCacheTtlMinutes = 60,
    this.cascadeGuardrails = false,
    this.agentNlToSql = false,
    this.agentRagDedup = false,
    this.agentErrorRecall = true,
    this.agentInteroception = true,
    this.agentSubgoalContract = true,
    this.agentSelfModel = true,
    this.agentRetryStrategyAttempts = 1,
    this.agentProvenanceTrust = true,
    this.agentCounterfactualHints = true,
    this.agentHandoffNote = true,
    this.agentSessionForkWorktree = false,
    this.agentValueDensity = true,
    this.agentTurnJournal = true,
    this.agentContradictionReconcile = true,
    this.agentDomainCalibration = true,
    this.agentDomainCalibrationGate = true,
    this.agentVoiGate = true,
    this.agentVoiGateEnforce = false,
    this.adversarialTwin = const AdversarialTwinCfg(),
    this.autoTune = const AutoTuneCfg(),
    this.autonomy = const AutonomyCfg(),
    this.agentDeliberation = true,
    this.voice = const VoiceCfg(),
    this.meta = const MetaCfg(),
    this.agentListingDraft = false,
    this.agentLessonSkills = false,
    this.agentAssets = false,
    this.agentAssetsPublicBaseUrl = '',
    this.agentAssetsMaxBytes = 25 * 1024 * 1024,
    this.agentAutoTitle = true,
    this.agentTitleModelUpgrade = false,
    this.dailyCreditLimitUsd = 0.0,
    this.economy = const EconomyCfg(),
    this.agentTurnLivenessTimeoutSec = 600,
    this.agentRetryWaitCapSec = 90,
    this.agentServiceTier,
    this.agentFastAutoSeconds = 60,
    this.agentReasoningEffort,
    this.agentPreflightCompaction = true,
    this.agentImageEviction = false,
    this.memoryNudgeIntervalTurns = 10,
    this.memoryCuratedCharBudget = 3575,
    this.interruptRedirect = true,
    this.schedulerDuplicatePolicy = 'resend',
    this.jobMaxFailureStreak = 0,
    this.scriptSelfRepair = false,
    this.tokenAnomaly = const TokenAnomalyConfig(),
    this.egressPolicy = const EgressPolicy(),
    this.idleConsolidation = const IdleConsolidationCfg(),
    this.webhookOutbound = const [],
    this.review = const ReviewConfig(),
    this.idleCompaction = const IdleCompactionConfig(),
    this.missionAutopilot = const MissionAutopilotConfig(),
    this.missionRetention = const MissionRetentionCfg(),
    this.rag = const RagConfig(),
    this.deepSolve = const DeepSolveCfg(),
    this.taskClassifier = const TaskClassifierCfg(),
    this.graphRag = const GraphRagCfg(),
    this.groupChat = const GroupChatCfg(),
    this.toolMaker = const ToolMakerCfg(),
    this.promptEvolution = const PromptEvolutionCfg(),
    this.routine = const RoutineCfg(),
    this.authorizationMemory = const AuthorizationMemoryCfg(),
    this.reviewLearnings = const ReviewLearningsCfg(),
    this.proactiveCheckins = const ProactiveCheckinCfg(),
    this.toolPackage = const ToolPackageCfg(),
    this.critic = const CriticCfg(),
    this.swe = const SweCfg(),
    this.trainingData = const TrainingDataCfg(),
  });

  final String profile;
  final String workspace;
  final String dataDir;
  final String logsDir;
  final String dbPath;
  final String defaultProvider;
  final Map<String, ProviderConfig> providers;

  /// Pemetaan tier routing adaptif (tier 1, 2, atau 3) ke id provider dari
  /// providers.tiers di config; kosong berarti semua tier memakai default.
  final Map<int, String> tierProviders;

  /// Hermes-parity P6 — urutan fallback chain chat provider: [primary] di
  /// depan, lalu provider enabled diurutkan weight desc, cost asc, dan
  /// urutan config sebagai tie-breaker stabil (index-numbered sort karena
  /// List.sort tidak stabil). Disabled tidak pernah masuk chain.
  List<String> fallbackChainIds(String primary) {
    final ids = providers.keys.toList();
    final ranked = <MapEntry<int, ProviderConfig>>[
      for (var i = 0; i < ids.length; i++)
        if (ids[i] != primary && providers[ids[i]]!.enabled)
          MapEntry(i, providers[ids[i]]!),
    ]..sort((a, b) {
        final byWeight = b.value.weight.compareTo(a.value.weight);
        if (byWeight != 0) return byWeight;
        final ac = a.value.cost;
        final bc = b.value.cost;
        if (ac != null && bc != null && ac != bc) {
          return ac.compareTo(bc);
        }
        if (ac != null && bc == null) return -1;
        if (ac == null && bc != null) return 1;
        return a.key.compareTo(b.key);
      });
    return [primary, ...ranked.map((e) => e.value.id)];
  }

  final String permissionMode;
  final List<String> shellAllowlist;
  final List<String> requireConfirm;

  /// F8.1 (docs/15 §9) — profil security preset: `strict` (default,
  /// perilaku lama), `standard` (mode `guided` + allowlist toolchain dev +
  /// override `verify_project: medium`), `trusted_workspace` (standard, tapi
  /// medium tidak dikonfirmasi lagi). Preset hanya mengisi field yang TIDAK
  /// diset eksplisit di `security.*`; nilai eksplisit selalu menang.
  final String securityProfile;

  /// F8.1 — koreksi risiko per-tool (`tool -> low|medium|high|critical`)
  /// dari `security.risk_overrides`, diteruskan ke MatrixPermissionGate.
  /// Kepemilikan operator: bagian config di luar jangkauan jail workspace.
  final Map<String, String> riskOverrides;

  final List<String> httpDomainAllowlist;

  /// Preset izin browser ala Antigravity (`browser.permissions.*`).
  /// `read_url` — navigasi/baca/screenshot/rekam; `execute_url` — evaluasi
  /// JS, klik, ketik, form, cookie; `download_url` — tulis file ke disk.
  /// Semua default `true` agar kompatibel dengan config lama.
  final bool browserReadUrl;

  /// Lihat [browserReadUrl].
  final bool browserExecuteUrl;

  /// Lihat [browserReadUrl].
  final bool browserDownloadUrl;

  /// G2 (docs/38) — bundling Nous Portal: bila aktif, runtime menautkan
  /// WebSearchTool backend `nous_portal` dan tool browser cloud portal
  /// dengan kredensial yang di-resolve dari SecretRef [nousPortalApiKeyRef]
  /// atau token hasil `tiko portal login` (device-code RFC 8628).
  final bool nousPortalEnabled;

  /// Base URL Nous Portal (Tool Gateway + serving model).
  final String nousPortalBaseUrl;

  /// SecretRef `env:NOUS_PORTAL_API_KEY`; null/kosong berarti fallback ke
  /// token device-code di [PortalTokenStore].
  final String? nousPortalApiKeyRef;

  /// OAuth client_id untuk grant device-code.
  final String nousPortalClientId;

  /// Endpoint OAuth device (RFC 8628). Kosong = diturunkan dari
  /// [nousPortalBaseUrl] (`<base>/oauth/device/code` dan `/token`).
  final String nousPortalDeviceAuthUrl;

  /// Lihat [nousPortalDeviceAuthUrl].
  final String nousPortalTokenUrl;

  /// Scope OAuth yang diminta saat login portal.
  final List<String> nousPortalScopes;

  /// G1 (docs/39) — LSP server per bahasa (`lsp:<id>`); kosong = fitur
  /// nonaktif (default ala OpenCode: off sampai dikonfigurasi).
  final List<LspConfigEntry> lspServers;

  /// G2 (docs/39) — rule formatter per ekstensi ('.dart' -> argv dengan
  /// placeholder {file}); kosong = tidak ada auto-format.
  final Map<String, List<String>> formatterRules;

  /// G4 (docs/39) — responder discovery UDP (opt-in, default off): agentd
  /// menjawab probe `TIKO-DISCOVER` agar `tiko discover` menemukannya di
  /// jaringan lokal tanpa tahu port/hostname.
  final bool apiDiscovery;

  /// Port UDP discovery (default 47819).
  final int discoveryPort;

  /// Allowlist URL untuk aksi `open_url` pada surface A2UI (E5); entri
  /// `host`, `https://host/path`, atau wildcard `*.host`. Kosong = semua URL
  /// ditolak (fail-closed, diperiksa `A2uiOpenUrlPolicy`).
  final List<String> a2uiOpenUrlAllow;
  final List<McpServerConfig> mcpServers;

  /// Nama tool registry yang dinonaktifkan lewat GUI (`tools.disabled`);
  /// disembunyikan dari model dan eksekusinya ditolak (GUI-P1).
  final List<String> toolsDisabled;

  /// Opt-in (C2): jawab request JSON-RPC ber-ID yang diinisiasi server MCP
  /// HTTP via GET SSE. Default false — request hanya dicatat (fail-closed).
  final bool mcpAnswerServerRequests;

  /// docs/56: auto-install dependency skill (`skills.auto_install_deps`,
  /// default false). Bila aktif, perintah `deps:` di frontmatter SKILL.md
  /// dijalankan SEKALI per versi skill di OS sandbox saat skill dimuat;
  /// tanpa sandbox atau gagal = dilewati dengan event jujur (skill tetap
  /// dimuat — dependency mungkin belum tersedia).
  final bool skillsAutoInstallDeps;

  /// Mode lazy schema proxy tool MCP (hemat token, gaya MCP-Zero):
  /// deskripsi ringkas + argumen bebas; server memvalidasi skema penuh.
  final bool mcpLazySchemas;

  /// Bila true, tool MCP terindikasi poisoning oleh screening tetap dimuat
  /// (operator menanggung risiko). Default false = fail-closed.
  final bool mcpAllowFlaggedTools;

  /// C4 (docs/40) — `mcp.lazy_start`: start server MCP stdio saat interaksi
  /// pertama (turn-granularity ala Codex), bukan saat boot; daemon idle
  /// tidak menahan child MCP. Default false = start saat boot (lama).
  final bool mcpLazyStart;

  /// Opt-in (D3): loop koreksi-diri script (`script_selfheal`) — saat script
  /// gagal, error dikirim ke LLM auxiliar untuk patch, retry ≤3. Default
  /// false karena membakar token LLM dan mengeksekusi kode hasil LLM.
  final bool scriptSelfRepair;

  /// Opt-in (E1): deteksi anomali token per skill. Default false.
  final TokenAnomalyConfig tokenAnomaly;

  /// Opt-in: kebijakan egress jaringan per-tool (`security.egress`).
  /// Kosong (isEmpty) = tidak ada pembatasan (perilaku lama).
  final EgressPolicy egressPolicy;

  /// Opt-in (E2): konsolidasi memori idle via LLM auxiliar. Default false.
  final IdleConsolidationCfg idleConsolidation;

  /// Hermes webhook outbound (`agent/webhook_outbound.py`): daftar endpoint
  /// `webhooks.outbound` — POST JSON setiap event yang cocok (fail-open).
  final List<OutboundWebhookConfig> webhookOutbound;

  /// Hermes background review (`auxiliary.background_review`): engine review
  /// latar setelah turn kasar — lihat [ReviewConfig].
  final ReviewConfig review;

  /// Kompaksi idle latar per channel (Hermes `170d9637`) — lihat
  /// [IdleCompactionConfig].
  final IdleCompactionConfig idleCompaction;

  /// Loop otonom mission scan→execute (F18) — lihat
  /// [MissionAutopilotConfig].
  final MissionAutopilotConfig missionAutopilot;

  /// Kebijakan retensi sinyal misi (F19) — lihat [MissionRetentionCfg].
  final MissionRetentionCfg missionRetention;

  /// Hermes Self-RAG evidence gate (audit 2026-11-28 §8.2).
  final RagConfig rag;

  /// Fase 30 — ToT/LATS bounded deep-solve (default off).
  final DeepSolveCfg deepSolve;

  /// Fase 31 — task classifier heuristik (advisory telemetry).
  final TaskClassifierCfg taskClassifier;

  /// Fase 34 — GraphRAG-lite (default off).
  final GraphRagCfg graphRag;

  /// Fase 35 — inter-agent messaging AutoGen-style (default off).
  final GroupChatCfg groupChat;

  /// Fase 37 — LATM maker/user pipeline (default off).
  final ToolMakerCfg toolMaker;

  /// Fase 38 — routines (default off).
  final RoutineCfg routine;

  /// Fase 50 — evolusi prompt reflektif GEPA/AutoGuide-style (default off).
  final PromptEvolutionCfg promptEvolution;

  /// Fase 39 — smart approvals authorization memory (default off).
  final AuthorizationMemoryCfg authorizationMemory;

  /// Fase 40 — review learnings queue (default off).
  final ReviewLearningsCfg reviewLearnings;

  /// Fase 44 — check-in proaktif sesi idle.
  final ProactiveCheckinCfg proactiveCheckins;

  /// Fase 45 — paket tool buatan ber-checksum.
  final ToolPackageCfg toolPackage;

  /// Fase 46 — final-claim critic gate.
  final CriticCfg critic;

  /// Fase 49 — SWE pipeline lanjutan.
  final SweCfg swe;

  /// docs/20 §6 — dataset training AI lokal (default off).
  final TrainingDataCfg trainingData;

  final DecisionConfig decision;
  final MemoryEmbedConfig memoryEmbed;

  /// S22 — indeks kode semantik (`code.index`, default enabled).
  final CodeIndexConfig codeIndex;

  /// Nudge memori terkurasi: jarak giliran antar refleksi (0/0 turn =
  /// dinonaktifkan lewat features atau interval 0).
  final int memoryNudgeIntervalTurns;

  /// Anggaran karakter gabungan MEMORY.md + USER.md.
  final int memoryCuratedCharBudget;

  /// Interrupt-and-redirect: pesan baru saat sesi sibuk memotong turn
  /// aktif secara kooperatif lalu diproses setelah lock lepas.
  final bool interruptRedirect;

  /// Kebijakan delivery scheduler yang tertangkap di tengah pengiriman saat
  /// proses mati (pesan platform mungkin sudah terkirim): `resend` = kirim
  /// ulang (at-least-once, bisa duplikat); `review` = tandai gagal permanen
  /// untuk ditinjau operator (tanpa duplikat, risiko output tertahan).
  final String schedulerDuplicatePolicy;

  /// Circuit breaker scheduler (docs/55): job yang gagal run berturut-turut
  /// mencapai nilai ini di-pause otomatis (`agent.job_max_failure_streak`),
  /// berhenti diklaim tick berikutnya sampai resume manual (update_job
  /// `paused=false` — resume mereset streak). 0 (default) = off —
  /// at-least-once tanpa batas seperti sebelumnya.
  final int jobMaxFailureStreak;

  /// External memory providers fanned out together with the built-in store.
  final List<ExternalMemoryProviderConfig> memoryProviders;

  /// Plugin out-of-process yang di-spawn saat startup (tunduk consent).
  final List<ProcessPluginConfig> processPlugins;

  /// Aturan event hook (Hermes-parity P1); kosong = fitur nonaktif.
  final List<HookRuleConfig> hooks;

  /// Aturan tool hook per-tool (R3, docs/26 §4); kosong = fitur nonaktif.
  final List<ToolHookRuleConfig> toolHooks;
  final String searxngBaseUrl;

  /// SecretRef `env:TAVILY_API_KEY` untuk cadangan Tavily (AGD-04 §7);
  /// null berarti fallback nonaktif.
  final String? tavilyApiKeyRef;

  /// SecretRef `env:BRIGHTDATA_API_TOKEN` untuk provider BrightData SERP;
  /// null berarti provider nonaktif.
  final String? brightdataApiKeyRef;

  /// SecretRef `env:APIFY_API_TOKEN` untuk provider Apify; null berarti
  /// provider nonaktif.
  final String? apifyApiKeyRef;

  /// SecretRef `env:FAL_KEY` untuk FAL.ai image generation
  final String? falApiKeyRef;

  /// SecretRef `env:OPENAI_API_KEY` untuk OpenAI vision
  final String? openaiApiKeyRef;

  /// Enable image generation tools (FAL.ai)
  final bool enableImageGeneration;

  /// Enable video generation tools (FAL.ai queue API, Hermes-parity P2-1)
  final bool enableVideoGeneration;

  /// Enable vision tools (image analysis, OCR)
  final bool enableVision;

  /// Fase 51 — S1 interoception (`agent.interoception`, default true): satu
  /// baris status jujur (iterasi maks, kredit harian, kegagalan tool
  /// berurutan) disuntik ke system prompt tiap turn; matikan bila tidak
  /// diinginkan.
  final bool agentInteroception;

  /// Fase 51 — S2 kontrak subgoal (`agent.subgoal_contract`, default true):
  /// kriteria penerimaan terstruktur di `/plan-execute` diverifikasi mesin
  /// (file_ada/output_cocok/test_lulus); kriteria gagal → langkah tidak
  /// selesai (fail-closed).
  final bool agentSubgoalContract;

  /// Fase 51 — S3 self-model (`agent.self_model`, default true): pola
  /// gagal→perbaikan per tool direkam ke memori prosedural dan ringkasannya
  /// disuntik ke system prompt.
  final bool agentSelfModel;

  /// Fase 52 — S4 (docs/33 §4): kesempatan ganti-axis saat loop terdeteksi
  /// sebelum turn diakhiri; clamp 1..3, 0 = off (`agent.retry_strategy:
  /// false` atau `retry_strategy_attempts: 0`).
  final int agentRetryStrategyAttempts;

  /// Fase 52 — S5 (docs/33 §4): kebijakan provenance-weighted trust
  /// (urutan trust + kebijakan sumber untuk langkah berisiko tinggi).
  final bool agentProvenanceTrust;

  /// Fase 52 — S6 (docs/33 §4): hint kontrafaktual berkondisi dari error
  /// memory, inject via jalur error recall.
  final bool agentCounterfactualHints;

  /// A1 — jurnal tool durabel (docs/35 §2): pasangan begin/end per eksekusi
  /// tool ke `<dataDir>/journal/turn_journal.jsonl` (bebas-konten). Default
  /// on; `agent.turn_journal: false` menonaktifkan decorator jurnal.
  final bool agentTurnJournal;

  /// Fase 52 — S7 (docs/33 §4): handoff note 4 field antar-sesi (tool
  /// `handoff_note` + inject di awal sesi lanjutan).
  final bool agentHandoffNote;

  /// F5 (docs/36 — paritas Codex fork↔worktree): fork/duplicate sesi via
  /// `forkSession` otomatis membuat worktree git `fork-<ts>` dan menyimpan
  /// pemetaan sesi→worktree. Default OFF (fork murni sesi); aktifkan via
  /// `agent.session_fork_worktree: true`.
  final bool agentSessionForkWorktree;

  /// Fase 53 — S8 (docs/33 §5): telemetri value-density + eviksi memori
  /// berbasis usefulness terbukti (konservatif: min sampel + cap per pass).
  final bool agentValueDensity;

  /// Fase 53 — S9 (docs/33 §5): rekonsiliasi kontradiksi fakta berkala
  /// (pihak kalah ditandai pending, tidak pernah dihapus).
  final bool agentContradictionReconcile;

  /// Fase 53 — S10 (docs/33 §5): kalibrasi keandalan per-domain + blok
  /// advisory verifikasi wajib untuk domain buruk.
  final bool agentDomainCalibration;

  /// Fase 53 — S11 (docs/33 §5): VOI gating eksplorasi (advisory-telemetry).
  final bool agentVoiGate;

  /// Fase 54 — keterikatan gate S10 (docs/33 §5/§6): tool di domain dengan
  /// keandalan terukur buruk dieskalasi allowed → needsConfirm (verifikasi
  /// user wajib). Hanya mengetatkan; default on.
  final bool agentDomainCalibrationGate;

  /// Fase 54 — keterikatan gate S11 (docs/33 §5/§6): setelah N langkah
  /// eksplorasi beruntun tanpa deklarasi VOI, panggilan eksplorasi
  /// berikutnya tanpa deklarasi ditolak. Default OFF — mengubah perilaku
  /// eksekusi; aktifkan via `agent.voi_gate_enforce: true`.
  final bool agentVoiGateEnforce;

  /// Fase 53 — S12 (docs/33 §5): kembar adversarial (LLM kedua menyerang
  /// draft); default OFF — panggilan berbiaya, opt-in eksplisit.
  final AdversarialTwinCfg adversarialTwin;

  /// docs/59 — auto-tune heuristik fitur orkestra (default off dua lapis).
  final AutoTuneCfg autoTune;

  /// docs/60 — profil otonomi operator (`autonomy:`); default off.
  final AutonomyCfg autonomy;

  /// Fase 55 — deliberasi berbudget (docs/33 item #4): keputusan
  /// reasoning-effort deterministik dari mode task + tekanan kredit.
  /// Default ON (murni deterministik, tanpa LLM; tanpa limit kredit
  /// keputusannya netral).
  final bool agentDeliberation;

  /// Fase 55 — section `voice:` (default off; lihat [VoiceCfg]).
  final VoiceCfg voice;

  /// docs/73 jalur A — section `meta:` katalog produk resmi Meta
  /// (default off; lihat [MetaCfg]).
  final MetaCfg meta;

  /// docs/73 jalur B — opt-in tool `listing_draft`
  /// (`agent.listing_draft`, default false): paket listing semi-otomasi
  /// untuk 9 marketplace + deep link. Tanpa ini tool tidak terdaftar.
  final bool agentListingDraft;

  /// docs/77 — opt-in jembatan "Lessons → Skills"
  /// (`agent.lesson_skills`, default false): lesson refleksi yang cukup
  /// diperkuat didistilasi menjadi draft skill di skillsRoot. Tanpa ini
  /// distilasi hanya lewat endpoint/`/lessons distill` manual.
  final bool agentLessonSkills;

  /// docs/80 — opt-in asset host internal (`agent.assets`, default false):
  /// endpoint `POST /v1/assets` + `GET /v1/assets/<sha256>` untuk media
  /// yang wajib URL publik (Pinterest/Instagram/YouTube/TikTok, docs/69 §2).
  /// Fail-closed: tanpa ini tidak ada upload dan tidak ada serving.
  final bool agentAssets;

  /// docs/80 — base URL publik yang ditempel di depan `/v1/assets/<id>`.
  /// Kosong → saveAsset gagal jujur (URL tidak bisa dibentuk). Contoh:
  /// `https://tiko.example.com`.
  final String agentAssetsPublicBaseUrl;

  /// docs/80 — batas ukuran per aset (default 25 MiB, sejalan docs/71 §2).
  final int agentAssetsMaxBytes;

  /// Hermes-parity `container_persistent`: keep one hardened docker container
  /// alive and dispatch commands via `docker exec` so state (cwd, installed
  /// packages, /work files) carries between tool calls. Off by default.
  final bool sandboxDockerPersistent;

  /// C2 (docs/40) — `sandbox.network_proxy`: URL proxy HTTP/SOCKS5 (atau
  /// `env:VAR`) untuk backend docker; container memakai `--network bridge`
  /// dan env HTTP_PROXY/HTTPS_PROXY/NO_PROXY di-resolve dari environment
  /// proses docker CLI. Kosong (default) = `--network none` (lama).
  /// Backend bubblewrap TETAP ter-isolasi jaringan (proxy tidak berlaku).
  final String sandboxNetworkProxy;

  /// Fase F1 — opt-in eksplisit operator (`sandbox.allow_host_exec`, default
  /// false): bila tidak ada sandbox OS tersedia, tool `shell` boleh menjalankan
  /// argv TANPA interpreter shell di host (pola `verify_project`).
  /// Validasi metachar + PathSafety + jail workspace + approval tetap berlaku.
  final bool sandboxAllowHostExec;

  /// Fase F2 — edit loop guard (`agent.edit_loop_verify`, default false):
  /// setelah `patch_file` sukses, `verify_project` wajib sukses dulu sebelum
  /// tool lain dieksekusi.
  final bool agentEditLoopVerify;

  /// Fase F2 — wiring tool `ide_integration` (`agent.ide_integration`, default
  /// false): daftar tool live dari registry diteruskan ke ACP.
  final bool agentIdeIntegration;

  /// S20-A — Opt-in eksplisit tool computer-use (`agent.computer_use`,
  /// default false). Bila aktif, tool `computer_use` terdaftar dengan risk
  /// `high` (approval PermissionGate tetap wajib per aksi).
  final bool agentComputerUse;

  /// docs/70 — opt-in tool `memory_amem` (`agent.memory_amem`, default
  /// false): graph memori A-Mem self-organizing di workspace. Tanpa ini
  /// tool tidak terdaftar (fail-closed, nol regresi).
  final bool agentMemoryAmem;

  /// docs/79 — opt-in tool `memory_multihop` (`agent.memory_multihop`,
  /// default off): retrieval multi-hop HippoRAG (F29 EntityGraph) di atas
  /// fakta memori aktif.
  final bool agentMemoryMultihop;

  /// R7 (docs/22) — allowlist file database SQLite untuk tool `db_search`
  /// (`agent.db_search_paths`, default kosong = tool menolak semua path).
  /// Kueri dibuka read-only; hanya SELECT/WITH satu pernyataan.
  final List<String> agentDbSearchPaths;

  /// R8 (docs/22) — HyDE untuk RAG (`agent.rag_hyde`, default false):
  /// dokumen hipotetis dibangkitkan LLM auxiliar per query retrieval;
  /// menambah biaya satu panggilan LLM per rag_query.
  final bool agentRagHyde;

  /// R1 plan-execute (docs/26 §3) — `/plan-execute <tujuan>` opt-in
  /// (`agent.plan_execute`, default false): rencana dieksekusi langkah-per-
  /// langkah via turn chat per-sesi dengan gate kebijakan/approval penuh.
  final bool agentPlanExecute;

  /// Token-efficiency Batch C (docs/53) — plan-then-execute in-loop opt-in
  /// (`agent.plan_then_execute`, default false): satu panggilan planner
  /// murah membuat rencana bernomor sebagai scaffold loop ReAct untuk turn
  /// berbutuh tool (berbeda dengan [agentPlanExecute] yang turn-per-langkah
  /// dipicu perintah user). Menambah biaya satu panggilan LLM kecil per
  /// turn ber-tool.
  final bool agentPlanThenExecute;

  /// Batas langkah rencana plan-then-execute (di-clamp 1..12 di loop).
  final int agentPlanThenExecuteMaxSteps;

  /// GAP-1b (docs/42) — stabilisasi prefix request (`agent.stabilize_prefix`,
  /// default false): menata ulang bagian awal request agar stabil antar-turn
  /// agar prompt-cache provider-side (Anthropic/OpenAI) lebih mungkin hit.
  final bool agentStabilizePrefix;

  /// GAP-4 (docs/42) — cache hasil tool read-only (`agent.tool_result_cache`,
  /// default false): hasil call identik yang dinyatakan cacheable oleh
  /// [agentToolResultCacheAllowlist] disajikan dari LRU+TTL; hasil error
  /// tidak pernah di-cache; fail-closed — tanpa allowlist tidak ada yang
  /// tersaji dari cache walau flag aktif.
  final bool agentToolResultCache;

  /// Nama tool yang boleh memakai cache hasil (`agent.tool_result_cache_allowlist`,
  /// default kosong). Fail-closed: daftar kosong berarti cache mati efektif.
  final List<String> agentToolResultCacheAllowlist;

  /// GAP-3 (docs/42) — thinking budget adaptif per turn
  /// (`agent.adaptive_effort`, default false): effort reasoning dipilih
  /// deterministik dari kompleksitas turn + riwayat stres; tanpa keputusan
  /// tidak ada wire reasoning yang dikirim (perilaku lama).
  final bool agentAdaptiveEffort;

  /// GAP-1 (docs/42) — akuntansi prompt-cache provider-side
  /// (`agent.cache_accounting`, default false): mencatat cacheRead/cacheWrite
  /// per model ke [CacheAccountant]; murni observability, tidak mengubah
  /// perilaku turn. Snapshot muncul di `agentMonitorStatus()`.
  final bool agentCacheAccounting;

  /// GAP-2 (docs/42, docs/66) — router cascade sadar-biaya
  /// (`cascade.enabled`, default false): pertanyaan dijawab provider murah
  /// dulu; verifier murah menilai; eskalasi ke provider mahal hanya bila
  /// verdict `no`. Wiring host berbentuk command CLI `tiko cascade` —
  /// tidak mengubah jalur chat utama. Fail-closed: provider id yang tidak
  /// dikenal melempar error jelas; di dalam router, tanpa tier mahal
  /// jawaban murah tetap dikembalikan (fail-open).
  final bool cascadeEnabled;

  /// Id provider murah untuk cascade (`cascade.cheap`; wajib bila enabled).
  final String cascadeCheap;

  /// Id provider verifier (opsional; kosong = jawab murah tanpa verifikasi).
  final String cascadeVerifier;

  /// Id provider mahal untuk eskalasi (opsional; kosong = tanpa eskalasi).
  final String cascadeExpensive;

  /// Load-balancing berbobot (docs/67, `routing.weighted_loadbalance`,
  /// default false): pemilihan primer tanpa pin eksplisit memilih provider
  /// sehat secara weighted-random menurut `weight` tiap provider.
  final bool routingWeightedLoadbalance;

  /// Rule routing kondisional (docs/67, `routing.rules`): daftar rule
  /// berurutan (sudah divalidasi saat parse — rule invalid dibuang dengan
  /// ConfigIssue non-fatal). Kosong = off (perilaku router biasa).
  final List<Map<String, Object?>> routingRules;

  /// Semantic router (docs/102, `routing.semantic`, default false):
  /// query diarahkan ke provider berdasarkan kemiripan kosinus terhadap
  /// contoh utterance per route (`routing.semantic_routes`). Dormant tanpa
  /// embedder (`memory.embed`) — classify selalu null (fail-open).
  final bool routingSemantic;

  /// Ambang kosinus semantic router (docs/102, `routing.semantic_threshold`,
  /// 0..1, default 0.82; di-clamp 0.5..0.99 oleh [SemanticRouter]).
  final double routingSemanticThreshold;

  /// Daftar route semantic (docs/102, `routing.semantic_routes`): map
  /// `{name, provider, examples: [...]}` (sudah divalidasi saat parse —
  /// route invalid dibuang dengan ConfigIssue non-fatal).
  final List<Map<String, Object?>> routingSemanticRoutes;

  /// Kode status HTTP tambahan yang di-retry di provider sama sebelum
  /// fallback (docs/67, `agent.retry_status_codes`; default kosong = off).
  final List<int> agentRetryStatusCodes;
  /// Semantic cache jawaban cascade (docs/68, `cascade.answer_cache`,
  /// default false): prompt cukup mirip (cosine >= threshold) disajikan
  /// dari cache tanpa memanggil provider. Dormant tanpa embedder
  /// (`memory.embed`) — lookup selalu miss dengan alasan `no_embedder`.
  final bool cascadeAnswerCache;

  /// Ambang cosine cache jawaban (docs/68, `cascade.answer_cache_threshold`,
  /// 0..1, default 0.95; invalid → default, fail-open).
  final double cascadeAnswerCacheThreshold;

  /// Umur maksimum entri cache jawaban dalam menit (docs/68,
  /// `cascade.answer_cache_ttl_minutes`, default 60; <= 0 = tanpa TTL).
  final int cascadeAnswerCacheTtlMinutes;

  /// Guardrail jalur cascade (docs/68, `cascade.guardrails`, default false):
  /// PromptGuard `inspectInput` sebelum jawab (block → error jelas,
  /// sanitize → teks dibersihkan dipakai) dan `inspectOutput` pada jawaban
  /// (sanitize → jawaban dibersihkan) sebelum dikembalikan.
  final bool cascadeGuardrails;

  /// R7-lanjutan (docs/22 §3) — NL-to-SQL opt-in (`agent.nl_to_sql`,
  /// default false): tool `nl_to_sql` menerjemahkan pertanyaan bahasa
  /// natural menjadi satu pernyataan SELECT/WITH read-only via LLM
  /// auxiliar lalu eksekusi via db_search (allowlist `db_search_paths`
  /// tetap berlaku). Menambah biaya satu panggilan LLM per pemanggilan.
  final bool agentNlToSql;

  /// Dedup near-duplicate dokumen RAG (docs/103, `agent.rag_dedup`,
  /// default false): MinHash+LSH datasketch-parity — dokumen yang hampir
  /// identik dengan dokumen terdaftar dilewati saat ingest (hemat storage,
  /// cegah bias retrieval). Fail-open: dokumen pendek tidak pernah dianggap
  /// duplikat.
  final bool agentRagDedup;

  /// Fase F3 — auto-recall error memory (`agent.error_recall`, default true):
  /// ContextBuilder menarik maks 3 kecocokan dari ErrorMemoryStore per turn
  /// (read-only; matikan dengan `error_recall: false`).
  final bool agentErrorRecall;

  /// Hermes `title_generator`: judul sesi otomatis instant-deterministik.
  /// Judul yang diketik user tidak pernah ditimpa.
  final bool agentAutoTitle;

  /// Hermes `title_generator` tahap 2 (upgrade LLM kecil). **Default false**
  /// — deviasi sadar dari Hermes (default true): aux Tiko selalu berbagi
  /// endpoint dengan provider utama (BreakerLlmProvider di atas provider
  /// pertama router), dan Hermes sendiri menghindari panggilan judul
  /// serentak ke endpoint yang sama satu-slot (#117296).
  final bool agentTitleModelUpgrade;

  /// Hermes `credits_tracker`: limit pengeluaran USD per hari UTC (0 = off).
  final double dailyCreditLimitUsd;

  /// Fase F14 (V5 otonomi) — policy ekonomi: downgrade otomatis ke model
  /// lokal saat kredit harian mendekati limit.
  final EconomyCfg economy;

  /// Hermes turn liveness (`agent.turn_liveness.timeout_s`, default 600s):
  /// batas tanpa progres sebelum turn macet di-abort supaya sesi terbebas.
  /// 0 = off.
  final int agentTurnLivenessTimeoutSec;

  /// Hermes `retry_utils.LIVE_RETRY_WAIT_CAP_S` (default 90s): cooldown
  /// Retry-After di atas cap ini mengakhiri turn dengan pesan jelas.
  final int agentRetryWaitCapSec;

  /// Hermes fast mode (`agent.service_tier`, `agent/fast_mode.py`): tier
  /// default sesi — null = normal. Kata dinormalisasi `parseServiceTier`.
  final String? agentServiceTier;

  /// Hermes `agent.fast_auto_seconds` (default 60): panjang jendela fast
  /// bounded (`/fast auto`) per user turn.
  final int agentFastAutoSeconds;

  /// Hermes `agent.reasoning_effort` (`agent/reasoning_effort.py`): effort
  /// reasoning default — null = field off wire. Nilai tak dikenal diteruskan
  /// apa adanya (fail-open; provider meng-clamp ke kosakata wire-nya).
  final String? agentReasoningEffort;

  /// Hermes preflight gate (`agent.turn_preflight_gate.py`): kompresi
  /// pra-API tiap iterasi saat tekanan request di atas ambang. Default on
  /// seperti Hermes; matikan via `agent.preflight_compaction: false`.
  final bool agentPreflightCompaction;

  /// Hermes fase-20 (`image_eviction_policy.py`): eviksi gambar tool-result
  /// lama di send-path saat mendekati limit provider. Default off.
  final bool agentImageEviction;

  final int maxIterations;
  final int maxTokensPerTask;
  final int maxWallClockSec;
  final int maxToolCalls;

  /// P2-2: dynamic tool-schema subset. When the registry carries more than
  /// [toolSubsetThreshold] tools, the model only receives the top
  /// [toolSubsetK] relevant specs plus `tool_search`.
  final int toolSubsetThreshold;
  final int toolSubsetK;

  /// Token-efficiency Batch D (docs/54): batas karakter deskripsi tool yang
  /// dikirim ke model (`agent.tool_desc_max_chars`, kompresi deterministik
  /// kalimat pertama via `ToolSpec.shortened`). 0 (default) = off —
  /// deskripsi apa adanya.
  final int toolDescMaxChars;

  /// Token-efficiency Batch D (docs/54): batas karakter deskripsi skill di
  /// blok "Skills tersedia" (`agent.skill_desc_max_chars`).
  /// 0 (default) = off.
  final int skillDescMaxChars;

  /// docs/104: matching semantik skill (`agent.skill_semantic`, default
  /// off) — fallback [SkillRegistry.match] via kosinus embedder bila tidak
  /// ada trigger substring yang cocok; butuh embedder aktif
  /// (`memory.embed` atau fallback hashing offline).
  final bool skillSemantic;

  /// docs/104: ambang kosinus matching semantik skill
  /// (`agent.skill_semantic_threshold`, default 0.82; di-clamp 0.5..0.99).
  final double skillSemanticThreshold;
  /// Token-efficiency (docs/51): batas karakter per slot blackboard tim
  /// (`agent.team_max_slot_chars`). 0 (default) = off — output node penuh
  /// masuk konteks node hilir seperti sebelumnya. > 0 → slot besar jadi
  /// digest jujur dan anggota tim dapat membaca potongan penuh on-demand
  /// via tool `team_slot_read`.
  final int teamMaxSlotChars;

  /// Re-plan otomatis tim (docs/58, `agent.team_replan_max`). Maksimum
  /// pemanggilan ulang planner ketika ada node DAG yang gagal — planner
  /// menyusun DAG LANJUTAN (tugas sukses tidak diulang). 0 (default) = off.
  final int teamReplanMax;

  /// Pesan antar-peer tim (docs/58, `agent.team_mailbox`): anggota mendapat
  /// tool `team_mail_send`; pesan ke node yang belum jalan disuntikkan ke
  /// prompt node tersebut. Default off.
  final bool teamMailbox;

  /// Team of teams (docs/58, `agent.team_nested`): node dengan metadata
  /// `subteam: true` dieksekusi sebagai nested run tim (kedalaman maks 1,
  /// maks 2 subteam per run). Default off.
  final bool teamNested;

  /// Verifikasi paralel tim (docs/58, `agent.team_verify_concurrent`):
  /// review critic dan verify pertama dijalankan bersamaan. Default off.
  final bool teamVerifyConcurrent;

  /// Buku besar tim (docs/85, `agent.team_ledger`): fakta hasil node sukses
  /// + kegagalan dicatat deterministik dan disuntikkan ke prompt node
  /// berikutnya (pola task/progress ledger Magentic-One). Default off.
  final bool teamLedger;

  /// Buku besar lintas-run (docs/87, `agent.team_ledger_persist`): isi buku
  /// besar disimpan atomik ke JSON di dataDir dan di-seed ke run berikutnya
  /// (fakta lama diberi penanda jujur `[run sebelumnya]`). Hanya aktif bila
  /// `team_ledger` juga on. Default off.
  final bool teamLedgerPersist;

  /// Kurasi buku besar via LLM sebelum prompt re-plan (docs/87,
  /// `agent.team_ledger_curate`): blok mentah dikirim ke satu panggilan LLM
  /// murah tanpa tool untuk diringkas; gagal → blok mentah tetap dipakai
  /// (fail-open). Default off.
  final bool teamLedgerCurate;

  /// R2 (docs/31): usia maksimum kredensial pool (hari) sebelum
  /// di-revoke otomatis saat startup runtime. 0 = nonaktif.
  final int credentialMaxAgeDays;

  /// R7 (docs/31): koneksi OAuth generik dari YAML `oauth.connections`
  /// (raw map per koneksi; tipe aman divalidasi di agent_tools).
  final Map<String, Map<String, dynamic>> oauthConnections;

  /// docs/69: preset OAuth social dari YAML `oauth.social.<platform>`
  /// (raw map; URL endpoint + scope diambil dari preset resmi).
  final Map<String, Map<String, dynamic>> oauthSocial;

  /// docs/69: section `social:` — master switch + platform raw map
  /// (tipe aman divalidasi di agent_tools).
  final bool socialEnabled;
  final bool socialDryRun;
  final bool socialMarketplaceBrowser;
  final bool socialMarketplaceAckTos;
  final Map<String, Map<String, dynamic>> socialPlatforms;

  /// ALG-05 kompresi konteks: false mematikan compactor (riwayat penuh
  /// selalu dikirim ke provider), true mengaktifkan ringkasan otomatis.
  final bool contextCompaction;

  /// Kompresi dipicu saat estimasi token riwayat (len/4) melampaui
  /// [compactorMaxSoftTokens] * [compactorThresholdRatio] (0.1..1.0).
  final double compactorThresholdRatio;

  /// Jumlah pesan terakhir yang dipertahankan apa adanya saat kompresi.
  final int compactorKeepLastN;

  /// Token-efficiency Batch B (docs/52): kuota keep-last prune hasil tool
  /// PER TOOL (`agent.compactor_keep_last_per_tool`, map nama→int).
  /// Map kosong (default) = off — perilaku global seragam. Entri eksplisit
  /// menggantikan jendela global untuk tool tersebut; nilai 0 = langsung
  /// kandidat prune, dengan lantai keamanan hasil tool paling akhir tetap
  /// panas. Contoh: `{read_file: 1, search: 0}`.
  final Map<String, int> compactorKeepLastPerTool;

  /// Ambang token lembut ringkasan (estimasi len/4, bukan hitungan token
  /// provider); minimal 256, default 6000 sesuai ambang ALG-05.
  final int compactorMaxSoftTokens;

  /// Ringkasan rekursif opsional untuk kompaktor (`agent.compactor_recursive_summary`,
  /// default false). Bila aktif, backend `RecursiveSummarizer` dipakai saat
  /// transkrip dikompresi; kegagalan backend tetap memakai fallback naïf.
  final bool compactorRecursiveSummary;

  /// F23 kompaksi delta gaya ACE (arXiv 2510.04618): true mengganti pipeline
  /// persist `/compact` + idle compaction dari rewrite penuh LLM menjadi
  /// playbook bullet delta (bullet lama tak pernah direwrite, hanya pesan
  /// baru yang didistilasi, merge deterministik). Default false (opt-in).
  final bool deltaCompaction;

  /// Cap bullet playbook delta; bullet tertua di-evict FIFO saat terlampaui
  /// (clamp 8..512, default 96).
  final int deltaCompactionMaxBullets;
  final int apiPort;

  /// docs/81 — host bind API (mirip env `API_HOST`; env tetap menang).
  /// `0.0.0.0`/IP LAN = akses dari perangkat lain di jaringan (opsi C);
  /// default loopback.
  final String apiHost;

  /// docs/81 — hostname tambahan yang diizinkan pada Host/Origin header
  /// (mis. `tiko.local`). Default kosong = hanya loopback/bind host
  /// (fail-closed, anti DNS-rebinding tetap aktif).
  final List<String> apiAllowedHosts;

  /// docs/81 — announce hostname via mDNS (multicast 224.0.0.251:5353)
  /// agar perangkat lain di LAN bisa meresolv [apiMdnsHostname]. Opt-in,
  /// best-effort: gagal tidak menjatuhkan daemon.
  final bool apiMdns;

  /// docs/81 — hostname yang di-announce mDNS (default `tiko.local`).
  final String apiMdnsHostname;

  /// docs/81 — gerbang eksplisit: terbitkan cookie UI otomatis saat bind
  /// non-loopback. Default false — di LAN, perangkat lain harus memakai
  /// bearer token sampai operator sadar risikonya (dashboard terbuka untuk
  /// seisi jaringan bila true).
  final bool apiUiCookieLan;

  /// docs/82 — HTTPS dashboard via CA lokal otomatis (bootstrap + renewal
  /// sertifikat lewat binary `openssl`). Opt-in, default off: tanpa ini
  /// server tetap HTTP biasa. HTTPS melayani listener tambahan di
  /// [apiTlsPort]; HTTP di [apiPort] tetap hidup (akses pra-trust).
  final bool apiTls;

  /// docs/82 — port listener HTTPS saat [apiTls] aktif (default 8443).
  final int apiTlsPort;

  /// docs/82 — direktori CA + sertifikat; kosong = `<dataDir>/tls`.
  final String apiTlsCaDir;

  /// docs/83 — izinkan penerbitan sertifikat klien (mTLS issuance) via
  /// `POST /v1/tls/clients`. Opt-in, default false: penerbitan identitas
  /// klien adalah operasi operator; endpoint tetap butuh auth + 501 bila
  /// off.
  final bool apiClientCerts;

  /// docs/127 — enforcement mTLS pada listener HTTPS (`api.mtls`). Opt-in,
  /// default false. Efektif hanya saat `api.tls` aktif: listener HTTPS
  /// meminta sertifikat klien, request tanpa sertifikat ditolak 401, dan
  /// listener HTTP plain dimatikan (fail-closed, tanpa bypass). Klien
  /// wajib memakai sertifikat yang diterbitkan CA lokal (`api.client_certs`).
  final bool apiMtls;

  static const knownProviderTypes = {
    'mock',
    'openai_compat',
    'openai_responses',
    'azure_openai',
    'bedrock',
    'ollama_native',
    'llamacpp',
    'anthropic',
    'gemini',
    'moa',
  };

  /// Parses YAML text with a real YAML parser (duplicate keys are an error).
  /// Returns the config plus validation issues; never throws on bad content.
  static (TikoConfig, List<ConfigIssue>) parse(String text, {String? preset}) {
    final issues = <ConfigIssue>[];
    var root = YamlMap();
    try {
      final doc = loadYaml(text);
      if (doc == null) {
        // keep the empty mapping
      } else if (doc is YamlMap) {
        root = doc;
      } else {
        return (
          TikoConfig(),
          [const ConfigIssue('/', 'root harus berupa mapping')],
        );
      }
    } on YamlException catch (e) {
      return (TikoConfig(), [ConfigIssue('/', 'YAML tidak valid: ${e.message}')]);
    }

    // C7 (docs/40) — presets ala Codex profile: section `presets.<nama>`
    // berisi overlay {provider, security_profile}. Kata kunci lain diabaikan.
    Map<dynamic, dynamic>? presetMap;
    if (preset != null) {
      final presets = root['presets'];
      if (presets is YamlMap && presets[preset] is YamlMap) {
        presetMap = presets[preset] as YamlMap;
        issues.add(ConfigIssue(
          'presets.$preset',
          "preset '$preset' diterapkan",
          fatal: false,
        ));
      } else {
        issues.add(ConfigIssue(
          'presets.$preset',
          "preset '$preset' tidak ditemukan — config dipakai apa adanya",
          fatal: false,
        ));
      }
    }

    for (final section in [
      'agent',
      'providers',
      'security',
      'storage',
      'api',
      'search',
      'http',
      'mcp',
      'decision',
      'memory',
    ]) {
      final value = root[section];
      if (value != null && value is! YamlMap) {
        issues.add(ConfigIssue(section, 'harus berupa mapping'));
      }
    }
    if (root['profile'] != null && root['profile'] is! String) {
      issues.add(const ConfigIssue('profile', 'harus berupa string'));
    }
    for (final key in ['workspace', 'logs_dir']) {
      final value = root[key];
      if (value != null && value is! String) {
        issues.add(ConfigIssue(key, 'harus berupa string'));
      } else if (value is String && value.trim().isEmpty) {
        issues.add(ConfigIssue(key, 'tidak boleh kosong'));
      }
    }

    final positiveIntFields = <String, int>{
      'max_iterations': 100,
      'max_tokens_per_task': 10000000,
      'max_wall_clock_sec': 86400,
      'max_tool_calls': 10000,
    };
    final agentSection = root['agent'];
    if (agentSection is YamlMap) {
      for (final entry in positiveIntFields.entries) {
        final value = agentSection[entry.key];
        if (value != null &&
            (value is! int || value < 1 || value > entry.value)) {
          issues.add(ConfigIssue(
            'agent.${entry.key}',
            'harus berupa integer antara 1 dan ${entry.value}',
          ));
        }
      }
    }

    String str(Object? v, String d) => v is String && v.isNotEmpty ? v : d;
    int intOf(Object? v, int d) => v is int ? v : d;

    // SecretRef untuk search API key: null = nonaktif; wajib bentuk
    // 'env:NAMA_VAR' (sama dengan aturan tavily_api_key).
    String? searchEnvRef(Object? v, String field) {
      if (v == null) return null;
      if (v is! String) {
        issues.add(ConfigIssue(field, 'harus berupa string'));
        return null;
      }
      if (v.isEmpty || !v.startsWith('env:')) {
        issues.add(ConfigIssue(
          field,
          "gunakan SecretRef 'env:NAMA_VAR', jangan menulis secret di file",
        ));
        return null;
      }
      return v;
    }
    List<String> strList(Object? v, List<String> d) =>
        v is YamlList ? v.map((e) => '$e').toList() : d;
    YamlMap sec(String k) {
      final v = root[k];
      return v is YamlMap ? v : YamlMap();
    }

    final agent = sec('agent');
    final security = sec('security');
    final providersSec = sec('providers');
    final storage = sec('storage');
    final http = sec('http');
    final a2ui = sec('a2ui');
    final portalSec = sec('nous_portal');
    final portalBaseUrl = portalSec['base_url'];
    if (portalBaseUrl != null && portalBaseUrl is! String) {
      issues.add(const ConfigIssue('nous_portal.base_url', 'harus berupa string'));
    }
    final portalDeviceUrl = portalSec['device_auth_url'];
    if (portalDeviceUrl != null && portalDeviceUrl is! String) {
      issues.add(
        const ConfigIssue('nous_portal.device_auth_url', 'harus berupa string'),
      );
    }
    final portalTokenUrlValue = portalSec['token_url'];
    if (portalTokenUrlValue != null && portalTokenUrlValue is! String) {
      issues.add(const ConfigIssue('nous_portal.token_url', 'harus berupa string'));
    }
    final portalScopes = strList(portalSec['scopes'], const []);
    if (portalSec['scopes'] != null && portalSec['scopes'] is! YamlList) {
      issues.add(
        const ConfigIssue('nous_portal.scopes', 'harus berupa daftar string'),
      );
    }
    final browserPerms =
        (sec('browser')['permissions'] as Map?)?.cast<String, dynamic>() ??
            const {};
    final search = sec('search');
    final api = sec('api');
    final mcp = sec('mcp');
    final scriptSec = sec('script');
    final decisionSec = sec('decision');
    final memorySec = sec('memory');
    final featuresSec = sec('features');

    // ---- tools (GUI-P1): daftar tool registry yang dinonaktifkan ----
    final toolsSec = sec('tools');
    final rawToolsDisabled = toolsSec['disabled'];
    final toolsDisabled = <String>[
      if (rawToolsDisabled is YamlList)
        for (final v in rawToolsDisabled)
          if (v is String && v.trim().isNotEmpty) v.trim(),
    ];
    if (rawToolsDisabled != null && rawToolsDisabled is! YamlList) {
      issues.add(
        const ConfigIssue('tools.disabled', 'harus berupa daftar nama tool'),
      );
    }

    // ---- G1/G2/G4 (docs/39): lsp, formatter, api.discovery ----
    final lspSec = sec('lsp');
    final lspServers = <LspConfigEntry>[];
    if (lspSec.isNotEmpty) {
      lspSec.forEach((key, value) {
        if (value is! YamlMap) {
          issues.add(ConfigIssue(
            'lsp.$key',
            'harus berupa map {command: [...], extensions: [...]}',
          ));
          return;
        }
        final cmd = value['command'];
        final exts = value['extensions'];
        final command = cmd is YamlList
            ? cmd.map((e) => '$e').toList()
            : <String>[];
        final extensions = exts is YamlList
            ? exts.map((e) => '$e').toList()
            : <String>[];
        if (command.isEmpty || command.any((c) => c.trim().isEmpty)) {
          issues.add(ConfigIssue(
            'lsp.$key.command',
            'wajib argv array tidak kosong (tanpa shell)',
          ));
        }
        if (extensions.isEmpty ||
            extensions.any((e) => !e.startsWith('.'))) {
          issues.add(ConfigIssue(
            'lsp.$key.extensions',
            "wajib daftar ekstensi berawalan '.' (mis. ['.dart'])",
          ));
        }
        lspServers.add(LspConfigEntry(
          id: '$key',
          command: command,
          extensions: extensions,
        ));
      });
    }
    final formatterSec = sec('formatter');
    final formatterRules = <String, List<String>>{};
    formatterSec.forEach((key, value) {
      // Placeholder `{file}` tanpa kutip dalam YAML flow-list diparse sebagai
      // flow-map `{file: null}` — normalisasi kembali menjadi string
      // `{file}` agar contoh config tanpa kutip tetap valid.
      String normalize(Object? e) {
        if (e is YamlMap &&
            e.length == 1 &&
            e.values.first == null) {
          return '{${e.keys.first}}';
        }
        return '$e';
      }

      final argv =
          value is YamlList ? value.map(normalize).toList() : null;
      if (argv == null ||
          argv.isEmpty ||
          !argv.contains('{file}') ||
          argv.any((a) => a.trim().isEmpty)) {
        issues.add(ConfigIssue(
          'formatter.$key',
          "wajib argv array yang memuat placeholder {file} (mis. "
          "['dart', 'format', '{file}'])",
        ));
        return;
      }
      formatterRules['$key'] = argv;
    });
    final rawDiscovery = api['discovery'];
    if (rawDiscovery != null && rawDiscovery is! bool) {
      issues.add(const ConfigIssue('api.discovery', 'harus berupa boolean'));
    }
    final rawDiscoveryPort = api['discovery_port'];
    if (rawDiscoveryPort != null &&
        (rawDiscoveryPort is! int ||
            rawDiscoveryPort < 1024 ||
            rawDiscoveryPort > 65535)) {
      issues.add(const ConfigIssue(
        'api.discovery_port',
        'harus integer 1024..65535',
      ));
    }

    // ---- decision (Jev/Laya systemone) ----
    final decisionCfg = _parseDecision(decisionSec, issues);

    // ---- memory.embed ----
    final memoryEmbedCfg = _parseMemoryEmbed(memorySec, issues);

    // ---- code.index (S22) ----
    final codeIndexCfg = _parseCodeIndex(sec('code'), issues);

    // ---- memory.external_providers ----
    final memoryProvidersCfg = _parseMemoryProviders(memorySec, issues);

    // ---- plugins.process ----
    final processPluginsCfg = _parseProcessPlugins(sec('plugins'), issues);
    final hooksCfg = _parseHooks(issues, root: root);
    final toolHooksCfg = _parseToolHooks(issues, root: root);

    // ---- scheduler.duplicate_policy ----
    var schedulerDuplicatePolicy = 'resend';
    final dupPolicyRaw = sec('scheduler')['duplicate_policy'];
    if (dupPolicyRaw != null) {
      final value = dupPolicyRaw.toString();
      if (value == 'resend' || value == 'review') {
        schedulerDuplicatePolicy = value;
      } else {
        issues.add(const ConfigIssue(
          'scheduler.duplicate_policy',
          'harus resend atau review',
        ));
      }
    }

    // ---- agent.job_max_failure_streak (docs/55) ----
    var jobMaxFailureStreak = 0;
    final jobMaxStreakRaw = agent['job_max_failure_streak'];
    if (jobMaxStreakRaw != null) {
      final value = int.tryParse('$jobMaxStreakRaw');
      if (value != null && value >= 0) {
        jobMaxFailureStreak = value;
      } else {
        issues.add(const ConfigIssue(
          'agent.job_max_failure_streak',
          'harus integer >= 0',
        ));
      }
    }

    if (providersSec['default_chat'] != null &&
        providersSec['default_chat'] is! String) {
      issues.add(const ConfigIssue('providers.default_chat', 'harus berupa string'));
    }
    if (security['mode'] != null && security['mode'] is! String) {
      issues.add(const ConfigIssue('security.mode', 'harus berupa string'));
    }
    for (final field in ['data_dir', 'db_path']) {
      final value = storage[field];
      if (value != null && value is! String) {
        issues.add(ConfigIssue('storage.$field', 'harus berupa string'));
      }
    }
    final searchUrl = search['searxng_base_url'];
    if (searchUrl != null && searchUrl is! String) {
      issues.add(const ConfigIssue('search.searxng_base_url', 'harus berupa string'));
    }
    final tavilyKeyValue = search['tavily_api_key'];
    if (tavilyKeyValue != null && tavilyKeyValue is! String) {
      issues.add(const ConfigIssue('search.tavily_api_key', 'harus berupa string'));
    }
    if (tavilyKeyValue is String &&
        tavilyKeyValue.isNotEmpty &&
        !tavilyKeyValue.startsWith('env:')) {
      issues.add(const ConfigIssue(
        'search.tavily_api_key',
        "gunakan SecretRef 'env:NAMA_VAR', jangan menulis secret di file",
      ));
    }
    // ---- features (image generation / vision) ----
    final imageGenValue = featuresSec['image_generation'];
    if (imageGenValue != null && imageGenValue is! bool) {
      issues.add(const ConfigIssue(
          'features.image_generation', 'harus berupa boolean'));
    }
    final videoGenValue = featuresSec['video_generation'];
    if (videoGenValue != null && videoGenValue is! bool) {
      issues.add(const ConfigIssue(
          'features.video_generation', 'harus berupa boolean'));
    }
    final visionValue = featuresSec['vision'];
    if (visionValue != null && visionValue is! bool) {
      issues.add(
          const ConfigIssue('features.vision', 'harus berupa boolean'));
    }
    final falKeyValue = featuresSec['fal_api_key'];
    if (falKeyValue != null && falKeyValue is! String) {
      issues.add(
          const ConfigIssue('features.fal_api_key', 'harus berupa string'));
    }
    if (falKeyValue is String &&
        falKeyValue.isNotEmpty &&
        !falKeyValue.startsWith('env:')) {
      issues.add(const ConfigIssue(
        'features.fal_api_key',
        "gunakan SecretRef 'env:NAMA_VAR', jangan menulis secret di file",
      ));
    }
    final featuresOpenaiKeyValue = featuresSec['openai_api_key'];
    if (featuresOpenaiKeyValue != null && featuresOpenaiKeyValue is! String) {
      issues.add(const ConfigIssue(
          'features.openai_api_key', 'harus berupa string'));
    }
    if (featuresOpenaiKeyValue is String &&
        featuresOpenaiKeyValue.isNotEmpty &&
        !featuresOpenaiKeyValue.startsWith('env:')) {
      issues.add(const ConfigIssue(
        'features.openai_api_key',
        "gunakan SecretRef 'env:NAMA_VAR', jangan menulis secret di file",
      ));
    }
    for (final entry in [
      ('security.shell_allowlist', security['shell_allowlist']),
      ('security.require_confirm', security['require_confirm']),
      ('http.domain_allowlist', http['domain_allowlist']),
      ('a2ui.open_url_allow', a2ui['open_url_allow']),
    ]) {
      final value = entry.$2;
      if (value != null &&
          (value is! YamlList || value.any((item) => item is! String))) {
        issues.add(ConfigIssue(entry.$1, 'harus berupa daftar string'));
      }
    }

    final providers = <String, ProviderConfig>{};
    final chat = providersSec['chat'];
    if (chat != null && chat is! YamlMap) {
      issues.add(const ConfigIssue('providers.chat', 'harus berupa mapping'));
    }
    if (chat is YamlMap) {
      for (final e in chat.entries) {
        final id = '${e.key}';
        final v = e.value;
        if (v is! YamlMap) {
          issues.add(ConfigIssue('providers.chat.$id', 'harus berupa mapping'));
          continue;
        }
        final type = str(v['type'], '');
        final baseUrlValue = v['base_url'];
        final modelValue = v['model'];
        final apiKeyValue = v['api_key'];
        final scenarioValue = v['scenario'];
        final enabledValue = v['enabled'];
        var invalidField = false;
        if (scenarioValue != null && scenarioValue is! String) {
          issues.add(const ConfigIssue(
            'providers.chat.scenario',
            'harus berupa string (plain | assisted | single_tool | multi_tool | loop_trap)',
          ));
          invalidField = true;
        }
        if (baseUrlValue != null &&
            (baseUrlValue is! String || baseUrlValue.trim().isEmpty)) {
          issues.add(ConfigIssue(
            'providers.chat.$id.base_url',
            'harus berupa URL string yang tidak kosong',
          ));
          invalidField = true;
        } else if (baseUrlValue is String) {
          final uri = Uri.tryParse(baseUrlValue);
          if (uri == null || !const {'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty) {
            issues.add(ConfigIssue(
              'providers.chat.$id.base_url',
              'harus berupa URL HTTP/HTTPS yang valid',
            ));
            invalidField = true;
          }
        }
        if (modelValue != null &&
            (modelValue is! String || modelValue.trim().isEmpty)) {
          issues.add(ConfigIssue(
            'providers.chat.$id.model',
            'harus berupa string yang tidak kosong',
          ));
          invalidField = true;
        }
        if (apiKeyValue != null && apiKeyValue is! String) {
          issues.add(ConfigIssue(
            'providers.chat.$id.api_key',
            'harus berupa SecretRef string env:NAMA_VAR',
          ));
          invalidField = true;
        }
        if (enabledValue != null && enabledValue is! bool) {
          issues.add(ConfigIssue('providers.chat.$id.enabled', 'harus berupa boolean'));
          invalidField = true;
        }
        if (invalidField) continue;
        if (!knownProviderTypes.contains(type) && findProviderPreset(type) == null) {
          issues.add(ConfigIssue(
            'providers.chat.$id.type',
            "tipe '$type' tidak didukung (${knownProviderTypes.join('|')} "
                'atau id preset provider)',
          ));
          continue;
        }
        final keyRef = apiKeyValue;
        if (keyRef is String && keyRef.isNotEmpty && !keyRef.startsWith('env:')) {
          issues.add(ConfigIssue(
            'providers.chat.$id.api_key',
            "gunakan SecretRef 'env:NAMA_VAR', jangan menulis secret di file",
          ));
          continue;
        }

        // Hermes-parity extended provider fields.
        final apiKeysValue = v['api_keys'];
        final extraKeyRefs = <String>[];
        if (apiKeysValue is YamlList) {
          for (final k in apiKeysValue) {
            if (k is String && k.startsWith('env:')) extraKeyRefs.add(k);
          }
        } else if (apiKeysValue != null) {
          issues.add(ConfigIssue(
            'providers.chat.$id.api_keys',
            'harus berupa daftar SecretRef env:NAMA_VAR',
          ));
        }
        final timeoutValue = v['request_timeout_sec'];
        if (timeoutValue != null && timeoutValue is! int) {
          issues.add(ConfigIssue(
            'providers.chat.$id.request_timeout_sec',
            'harus berupa integer detik',
          ));
        }
        final streamIdleValue = v['stream_idle_timeout_sec'];
        if (streamIdleValue != null && streamIdleValue is! int) {
          issues.add(ConfigIssue(
            'providers.chat.$id.stream_idle_timeout_sec',
            'harus berupa integer detik',
          ));
        }
        final openAiHintsValue = v['openai_hints'];
        if (openAiHintsValue != null && openAiHintsValue is! bool) {
          issues.add(ConfigIssue(
            'providers.chat.$id.openai_hints',
            'harus berupa boolean',
          ));
        }
        final thinkingEnabledValue = v['thinking_enabled'];
        if (thinkingEnabledValue != null && thinkingEnabledValue is! bool) {
          issues.add(ConfigIssue(
            'providers.chat.$id.thinking_enabled',
            'harus berupa boolean',
          ));
        }
        final modelTimeouts = <String, int>{};
        final mtValue = v['model_timeouts'];
        if (mtValue is YamlMap) {
          mtValue.forEach((k, val) {
            if (val is int) modelTimeouts['$k'] = val;
          });
        } else if (mtValue != null) {
          issues.add(ConfigIssue(
            'providers.chat.$id.model_timeouts',
            'harus berupa mapping model -> detik',
          ));
        }
        final contextValue = v['context_length'];
        if (contextValue != null && contextValue is! int) {
          issues.add(ConfigIssue(
            'providers.chat.$id.context_length',
            'harus berupa integer',
          ));
        }
        final modelPathValue = v['model_path'];
        if (modelPathValue != null &&
            (modelPathValue is! String || modelPathValue.trim().isEmpty)) {
          issues.add(ConfigIssue(
            'providers.chat.$id.model_path',
            'harus berupa string path file model (mis. .gguf) tidak kosong',
          ));
        }
        // F24: format prompt llama_cpp — nilai invalid tidak fatal (diabaikan
        // agar config salah tidak membunuh runtime; pola weight/cost).
        String? promptFormatValue;
        final rawPromptFormat = v['prompt_format'];
        if (rawPromptFormat != null) {
          final asText =
              rawPromptFormat is String ? rawPromptFormat.trim() : null;
          if (asText == 'plain' || asText == 'chatml') {
            promptFormatValue = asText;
          } else {
            issues.add(ConfigIssue(
              'providers.chat.$id.prompt_format',
              "harus 'plain' atau 'chatml'",
              fatal: false,
            ));
          }
        }
        final discoverValue = v['discover_models'];
        if (discoverValue != null && discoverValue is! bool) {
          issues.add(ConfigIssue(
            'providers.chat.$id.discover_models',
            'harus berupa boolean',
          ));
        }
        final toolCallingValue = v['tool_calling'];
        if (toolCallingValue != null && toolCallingValue is! bool) {
          issues.add(ConfigIssue(
            'providers.chat.$id.tool_calling',
            'harus berupa boolean',
          ));
        }
        final visionValue = v['vision'];
        if (visionValue != null && visionValue is! bool) {
          issues.add(ConfigIssue(
            'providers.chat.$id.vision',
            'harus berupa boolean',
          ));
        }
        final apiVersionValue = v['api_version'];
        final regionValue = v['region'];
        // Hermes-parity P6: weight/cost per provider (validasi non-fatal,
        // nilai invalid diabaikan agar config salah tidak membunuh runtime).
        var weightValue = 1;
        if (v['weight'] != null) {
          if (v['weight'] is int && (v['weight'] as int) >= 0) {
            weightValue = v['weight'] as int;
          } else {
            issues.add(ConfigIssue(
              'providers.chat.$id.weight',
              'harus berupa integer >= 0',
              fatal: false,
            ));
          }
        }
        double? costValue;
        final rawCost = v['cost'];
        if (rawCost != null) {
          final asNum = rawCost is num ? rawCost.toDouble() : null;
          if (asNum != null && asNum >= 0) {
            costValue = asNum;
          } else {
            issues.add(ConfigIssue(
              'providers.chat.$id.cost',
              'harus berupa angka >= 0',
              fatal: false,
            ));
          }
        }
        String? secretRefOf(dynamic value, String field) {
          if (value == null) return null;
          if (value is String && value.startsWith('env:')) return value;
          issues.add(ConfigIssue(
            'providers.chat.$id.$field',
            "gunakan SecretRef 'env:NAMA_VAR'",
          ));
          return null;
        }

        final membersValue = <String>[
          if (v['members'] is YamlList)
            for (final m in v['members'] as YamlList)
              if ('$m'.trim().isNotEmpty) '$m'.trim(),
        ];
        providers[id] = ProviderConfig(
          id: id,
          type: type,
          members: membersValue,
          moaStrategy: v['strategy'] is String ? v['strategy'] as String : null,
          moaRanker: v['ranker'] is String ? v['ranker'] as String : null,
          baseUrl: baseUrlValue as String?,
          model: modelValue as String?,
          apiKeyRef: keyRef is String && keyRef.isNotEmpty ? keyRef : null,
          scenario: scenarioValue is String ? scenarioValue : null,
          enabled: enabledValue is bool ? enabledValue : true,
          apiKeyRefs: extraKeyRefs,
          requestTimeoutSec: timeoutValue is int ? timeoutValue : null,
          streamIdleTimeoutSec:
              streamIdleValue is int ? streamIdleValue : null,
          openAiHints: openAiHintsValue is bool ? openAiHintsValue : false,
          thinkingEnabled: thinkingEnabledValue is bool
              ? thinkingEnabledValue
              : false,
          modelTimeouts: modelTimeouts,
          contextLength: contextValue is int ? contextValue : null,
          discoverModels: discoverValue == true,
          toolCalling: toolCallingValue is bool ? toolCallingValue : null,
          vision: visionValue is bool ? visionValue : null,
          modelPath: modelPathValue is String && modelPathValue.trim().isNotEmpty
              ? modelPathValue.trim()
              : null,
          promptFormat: promptFormatValue,
          apiVersion: apiVersionValue is String ? apiVersionValue : null,
          region: regionValue is String ? regionValue : null,
          accessKeyRef: secretRefOf(v['access_key_id'], 'access_key_id'),
          secretKeyRef: secretRefOf(v['secret_access_key'], 'secret_access_key'),
          sessionTokenRef: secretRefOf(v['session_token'], 'session_token'),
          oauthDeviceUrl: v['oauth_device_url'] is String ? v['oauth_device_url'] as String : null,
          oauthTokenUrl: v['oauth_token_url'] is String ? v['oauth_token_url'] as String : null,
          oauthClientId: v['oauth_client_id'] is String ? v['oauth_client_id'] as String : null,
          oauthScopes: v['oauth_scopes'] is YamlList
              ? [for (final s in v['oauth_scopes'] as YamlList) '$s']
              : const [],
          oauthTokenCache: v['oauth_token_cache'] is String
              ? v['oauth_token_cache'] as String
              : null,
          weight: weightValue,
          cost: costValue,
        );
      }
    }
    if (providers.isEmpty) {
      providers['mock'] = const ProviderConfig(id: 'mock', type: 'mock');
    }

    final rawAnswerServerRequests = mcp['answer_server_requests'];
    if (rawAnswerServerRequests != null && rawAnswerServerRequests is! bool) {
      issues.add(const ConfigIssue(
        'mcp.answer_server_requests',
        'harus boolean',
      ));
    }
    final mcpAnswerServerRequests = rawAnswerServerRequests is bool
        ? rawAnswerServerRequests
        : false;

    // ---- skills.auto_install_deps (docs/56) ----
    final skillsSec = sec('skills');
    final rawAutoDeps = skillsSec['auto_install_deps'];
    if (rawAutoDeps != null && rawAutoDeps is! bool) {
      issues.add(const ConfigIssue(
        'skills.auto_install_deps',
        'harus boolean',
      ));
    }
    final skillsAutoInstallDeps = rawAutoDeps is bool ? rawAutoDeps : false;

    final rawLazySchemas = mcp['lazy_schemas'];
    if (rawLazySchemas != null && rawLazySchemas is! bool) {
      issues.add(const ConfigIssue('mcp.lazy_schemas', 'harus boolean'));
    }
    final mcpLazySchemas = rawLazySchemas is bool ? rawLazySchemas : false;

    final rawAllowFlagged = mcp['allow_flagged_tools'];
    if (rawAllowFlagged != null && rawAllowFlagged is! bool) {
      issues.add(const ConfigIssue('mcp.allow_flagged_tools', 'harus boolean'));
    }
    final mcpAllowFlaggedTools =
        rawAllowFlagged is bool ? rawAllowFlagged : false;

    // C4 (docs/40) — lazy start server MCP (turn-granularity).
    final rawLazyStart = mcp['lazy_start'];
    if (rawLazyStart != null && rawLazyStart is! bool) {
      issues.add(const ConfigIssue(
        'mcp.lazy_start',
        'harus boolean',
        fatal: false,
      ));
    }
    final mcpLazyStart = rawLazyStart is bool ? rawLazyStart : false;

    final rawScriptSelfRepair = scriptSec['self_repair'];
    if (rawScriptSelfRepair != null && rawScriptSelfRepair is! bool) {
      issues.add(const ConfigIssue(
        'script.self_repair',
        'harus boolean',
      ));
    }
    final scriptSelfRepair = rawScriptSelfRepair is bool
        ? rawScriptSelfRepair
        : false;

    // E1 (opt-in): security.token_anomaly
    final tokenAnomalyCfg = _parseTokenAnomaly(security['token_anomaly'],
        issues);

    // Opt-in: security.egress (kebijakan egress per-tool)
    final egressCfg = _parseEgress(security['egress'], issues);

    // E2 (opt-in): memory.idle_consolidation
    final idleConsolidationCfg =
        _parseIdleConsolidation(memorySec['idle_consolidation'], issues);

    final mcpServers = <McpServerConfig>[];
    final rawMcpServers = mcp['servers'];
    if (rawMcpServers != null && rawMcpServers is! YamlList) {
      issues.add(const ConfigIssue('mcp.servers', 'harus berupa daftar mapping'));
    } else if (rawMcpServers is YamlList) {
      if (rawMcpServers.length > 8) {
        issues.add(const ConfigIssue('mcp.servers', 'maksimal 8 server MCP'));
      }
      final seenMcpIds = <String>{};
      for (var index = 0; index < rawMcpServers.length && index < 8; index++) {
        final entry = rawMcpServers[index];
        final path = 'mcp.servers[$index]';
        if (entry is! YamlMap) {
          issues.add(ConfigIssue(path, 'harus berupa mapping'));
          continue;
        }
        final idValue = entry['id'];
        final typeValue = entry['type'] ?? 'stdio';
        final commandValue = entry['command'];
        final urlValue = entry['url'];
        final protocolVersionValue = entry['protocol_version'] ?? '2025-11-25';
        final maxReadRetriesValue = entry['max_read_retries'] ?? 2;
        final headersValue = entry['headers'];
        final argsValue = entry['args'];
        final allowValue = entry['allow'];
        final riskValue = entry['risk'] ?? 'high';
        final enabledValue = entry['enabled'] ?? true;
        final envValue = entry['env'];
        var valid = true;
        if (idValue is! String || !RegExp(r'^[a-z][a-z0-9_-]{0,31}$').hasMatch(idValue) || !seenMcpIds.add(idValue)) {
          issues.add(ConfigIssue('$path.id', 'id wajib unik dan cocok [a-z][a-z0-9_-]{0,31}'));
          valid = false;
        }
        if (typeValue is! String || !const {'stdio', 'http'}.contains(typeValue)) {
          issues.add(ConfigIssue('$path.type', "type harus 'stdio' atau 'http'"));
          valid = false;
        }
        if (typeValue == 'http' &&
            (protocolVersionValue is! String ||
                !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(protocolVersionValue))) {
          issues.add(ConfigIssue('$path.protocol_version', 'harus berupa versi protokol YYYY-MM-DD'));
          valid = false;
        }
        if (typeValue == 'stdio' && entry.containsKey('protocol_version')) {
          issues.add(ConfigIssue('$path.protocol_version', 'hanya berlaku untuk server MCP type http'));
          valid = false;
        }
        if (typeValue == 'http' &&
            (maxReadRetriesValue is! int ||
                maxReadRetriesValue < 0 ||
                maxReadRetriesValue > 3)) {
          issues.add(ConfigIssue('$path.max_read_retries', 'harus berupa bilangan bulat 0–3'));
          valid = false;
        }
        if (typeValue == 'stdio' && entry.containsKey('max_read_retries')) {
          issues.add(ConfigIssue('$path.max_read_retries', 'hanya berlaku untuk server MCP type http'));
          valid = false;
        }
        if (typeValue == 'stdio') {
          if (commandValue is! String || commandValue.trim().isEmpty || commandValue.contains('\u0000')) {
            issues.add(ConfigIssue('$path.command', 'command wajib berupa string executable untuk server stdio'));
            valid = false;
          }
        } else {
          if (commandValue != null) {
            issues.add(ConfigIssue('$path.command', 'command hanya berlaku untuk server stdio'));
            valid = false;
          }
          if (urlValue is! String || urlValue.trim().isEmpty) {
            issues.add(ConfigIssue('$path.url', 'url wajib untuk server http'));
            valid = false;
          } else {
            final uri = Uri.tryParse(urlValue);
            if (uri == null ||
                !const {'http', 'https'}.contains(uri.scheme) ||
                uri.host.isEmpty ||
                uri.userInfo.isNotEmpty ||
                uri.hasFragment ||
                RegExp(r'[\x00-\x20\x7F]').hasMatch(urlValue)) {
              issues.add(ConfigIssue(
                '$path.url',
                'harus berupa URL HTTP/HTTPS tanpa user-info, fragment, atau karakter kontrol',
              ));
              valid = false;
            }
          }
        }
        if (argsValue != null && (argsValue is! YamlList || argsValue.length > 32 || argsValue.any((v) => v is! String || v.length > 2048))) {
          issues.add(ConfigIssue('$path.args', 'args harus berupa daftar string (maksimal 32)'));
          valid = false;
        }
        if (allowValue is! YamlList || allowValue.isEmpty || allowValue.length > 128 || allowValue.any((v) => v is! String || !RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$').hasMatch(v))) {
          issues.add(ConfigIssue('$path.allow', 'allow wajib berupa allowlist nama tool yang tidak kosong'));
          valid = false;
        }
        if (riskValue is! String || !const {'medium', 'high', 'critical'}.contains(riskValue)) {
          issues.add(ConfigIssue('$path.risk', 'risiko MCP minimal medium'));
          valid = false;
        }
        if (enabledValue is! bool) {
          issues.add(ConfigIssue('$path.enabled', 'harus berupa boolean'));
          valid = false;
        }
        final envRefs = <String, String>{};
        if (envValue != null && envValue is! YamlMap) {
          issues.add(ConfigIssue('$path.env', 'harus berupa mapping nama variabel ke SecretRef env:'));
          valid = false;
        } else if (envValue is YamlMap) {
          for (final item in envValue.entries) {
            final key = item.key;
            final ref = item.value;
            if (key is! String || !RegExp(r'^[A-Za-z_][A-Za-z0-9_]{0,127}$').hasMatch(key) ||
                ref is! String || !RegExp(r'^env:[A-Z_][A-Z0-9_]{0,127}$').hasMatch(ref)) {
              issues.add(ConfigIssue('$path.env', 'setiap nilai wajib berupa SecretRef env:NAMA_VAR; secret mentah dilarang'));
              valid = false;
            } else {
              envRefs[key] = ref;
            }
          }
        }
        final headerRefs = <String, String>{};
        if (headersValue != null && headersValue is! YamlMap) {
          issues.add(ConfigIssue('$path.headers', 'harus berupa mapping nama header ke SecretRef env:'));
          valid = false;
        } else if (headersValue is YamlMap) {
          if (headersValue.length > 32) {
            issues.add(ConfigIssue('$path.headers', 'maksimal 32 header MCP'));
            valid = false;
          }
          for (final item in headersValue.entries) {
            final key = item.key;
            final ref = item.value;
            if (key is! String ||
                !RegExp(r'^[A-Za-z0-9-]{1,64}$').hasMatch(key) ||
                const {
                  'content-type',
                  'accept',
                  'mcp-session-id',
                  'mcp-protocol-version',
                }.contains(key.toLowerCase()) ||
                ref is! String ||
                !RegExp(r'^env:[A-Z_][A-Z0-9_]{0,127}$').hasMatch(ref)) {
              issues.add(ConfigIssue('$path.headers', 'header harus aman dan bernilai SecretRef env:NAMA_VAR; header protokol tidak boleh ditimpa'));
              valid = false;
            } else {
              headerRefs[key] = ref;
            }
          }
        }
        var oauthTokenUrl = '';
        var oauthClientId = '';
        var oauthClientSecretRef = '';
        var oauthGrantType = 'client_credentials';
        String? oauthServerUrl;
        String? oauthAuthorizationUrl;
        String? oauthRegistrationUrl;
        var oauthRedirectPort = 0;
        var oauthAuthMethod = 'auto';
        var oauthUseDiscovery = true;
        var oauthUsePkce = true;
        String? oauthTokenStore;
        String? oauthDeviceAuthUrl;
        var exposePrompts = true;
        var exposeResources = true;
        final oauthScopes = <String>[];
        final oauthValue = entry['oauth'];
        if (oauthValue != null) {
          if (typeValue != 'http') {
            issues.add(ConfigIssue('$path.oauth', 'oauth hanya berlaku untuk server type http'));
            valid = false;
          } else if (oauthValue is! YamlMap) {
            issues.add(ConfigIssue('$path.oauth', 'harus berupa mapping'));
            valid = false;
          } else {
            final grantValue = oauthValue['grant_type'] ?? 'client_credentials';
            if (grantValue is! String ||
                !const {
                  'client_credentials',
                  'authorization_code',
                  'device_code',
                }.contains(grantValue)) {
              issues.add(ConfigIssue(
                '$path.oauth.grant_type',
                "harus 'client_credentials', 'authorization_code', atau 'device_code'",
              ));
              valid = false;
            } else {
              oauthGrantType = grantValue;
            }
            bool safeOptionalUrl(String key) {
              final value = oauthValue[key];
              if (value == null) return true;
              if (value is! String || value.trim().isEmpty) {
                issues.add(ConfigIssue('$path.oauth.$key', 'harus berupa URL non-kosong atau dihilangkan'));
                return false;
              }
              final parsed = Uri.tryParse(value);
              if (parsed == null ||
                  !const {'http', 'https'}.contains(parsed.scheme) ||
                  parsed.host.isEmpty ||
                  parsed.userInfo.isNotEmpty ||
                  parsed.hasFragment ||
                  RegExp(r'[\x00-\x20\x7F]').hasMatch(value)) {
                issues.add(ConfigIssue(
                  '$path.oauth.$key',
                  'harus berupa URL HTTP/HTTPS tanpa user-info, fragment, atau karakter kontrol',
                ));
                return false;
              }
              return true;
            }
            if (grantValue == 'authorization_code') {
              // PKCE + discovery: token_url/client_id/secret semuanya
              // opsional (public client + DCR RFC 7591).
              final serverUrlValue = oauthValue['server_url'];
              if (serverUrlValue != null) {
                if (serverUrlValue is! String || serverUrlValue.trim().isEmpty) {
                  issues.add(ConfigIssue('$path.oauth.server_url', 'harus berupa URL non-kosong atau dihilangkan'));
                  valid = false;
                } else {
                  final parsed = Uri.tryParse(serverUrlValue);
                  if (parsed == null ||
                      !const {'http', 'https'}.contains(parsed.scheme) ||
                      parsed.host.isEmpty ||
                      parsed.userInfo.isNotEmpty ||
                      parsed.hasFragment ||
                      RegExp(r'[\x00-\x20\x7F]').hasMatch(serverUrlValue)) {
                    issues.add(ConfigIssue(
                      '$path.oauth.server_url',
                      'harus berupa URL HTTP/HTTPS tanpa user-info, fragment, atau karakter kontrol',
                    ));
                    valid = false;
                  } else {
                    oauthServerUrl = serverUrlValue;
                  }
                }
              }
              for (final key in const ['authorization_url', 'registration_url', 'token_url']) {
                if (!safeOptionalUrl(key)) {
                  valid = false;
                } else if (oauthValue[key] is String) {
                  if (key == 'authorization_url') {
                    oauthAuthorizationUrl = oauthValue[key] as String;
                  } else if (key == 'registration_url') {
                    oauthRegistrationUrl = oauthValue[key] as String;
                  } else {
                    oauthTokenUrl = oauthValue[key] as String;
                  }
                }
              }
              final clientIdValue = oauthValue['client_id'];
              if (clientIdValue != null) {
                final cimd = clientIdValue is String && clientIdValue.startsWith('https://');
                var ok = clientIdValue is String &&
                    clientIdValue.length <= (cimd ? 2048 : 128);
                if (ok && cimd) {
                  final parsed = Uri.tryParse(clientIdValue);
                  ok = parsed != null &&
                      parsed.scheme == 'https' &&
                      parsed.host.isNotEmpty &&
                      parsed.userInfo.isEmpty &&
                      !parsed.hasFragment &&
                      !RegExp(r'[\x00-\x20\x7F]').hasMatch(clientIdValue);
                }
                if (!ok) {
                  issues.add(ConfigIssue(
                    '$path.oauth.client_id',
                    cimd
                        ? 'URL client_id CIMD maksimal 2048 karakter HTTPS tanpa user-info, fragment, atau karakter kontrol'
                        : 'harus berupa string 0-128 karakter',
                  ));
                  valid = false;
                } else {
                  oauthClientId = clientIdValue;
                }
              }
              final clientSecretValue = oauthValue['client_secret'];
              if (clientSecretValue != null) {
                if (clientSecretValue is! String ||
                    !RegExp(r'^env:[A-Z_][A-Z0-9_]{0,127}$').hasMatch(clientSecretValue)) {
                  issues.add(ConfigIssue(
                    '$path.oauth.client_secret',
                    "gunakan SecretRef 'env:NAMA_VAR', jangan menulis secret di file",
                  ));
                  valid = false;
                } else {
                  oauthClientSecretRef = clientSecretValue;
                }
              }
              final redirectPortValue = oauthValue['redirect_port'];
              if (redirectPortValue != null &&
                  (redirectPortValue is! int || redirectPortValue < 0 || redirectPortValue > 65535)) {
                issues.add(ConfigIssue('$path.oauth.redirect_port', 'harus berupa bilangan bulat 0-65535'));
                valid = false;
              } else if (redirectPortValue is int) {
                oauthRedirectPort = redirectPortValue;
              }
              final authMethodValue = oauthValue['auth_method'];
              if (authMethodValue != null &&
                  (authMethodValue is! String ||
                      !const {'auto', 'basic', 'post', 'none'}.contains(authMethodValue))) {
                issues.add(ConfigIssue('$path.oauth.auth_method', "harus 'auto', 'basic', 'post', atau 'none'"));
                valid = false;
              } else if (authMethodValue is String) {
                oauthAuthMethod = authMethodValue;
              }
              for (final pair in const [
                ('use_discovery', true),
                ('use_pkce', true),
              ]) {
                final flagValue = oauthValue[pair.$1];
                if (flagValue != null && flagValue is! bool) {
                  issues.add(ConfigIssue('$path.oauth.${pair.$1}', 'harus boolean'));
                  valid = false;
                } else if (flagValue is bool) {
                  if (pair.$1 == 'use_discovery') {
                    oauthUseDiscovery = flagValue;
                  } else {
                    oauthUsePkce = flagValue;
                  }
                }
              }
              final tokenStoreValue = oauthValue['token_store'];
              if (tokenStoreValue != null) {
                if (tokenStoreValue is! String ||
                    tokenStoreValue.trim().isEmpty ||
                    tokenStoreValue.length > 4096 ||
                    tokenStoreValue.contains('\u0000')) {
                  issues.add(ConfigIssue('$path.oauth.token_store', 'harus berupa path file non-kosong'));
                  valid = false;
                } else {
                  oauthTokenStore = tokenStoreValue;
                }
              }
            } else if (grantValue == 'device_code') {
              // RFC 8628: device_auth_url + token_url + client_id wajib;
              // secret opsional (confidential client boleh, public tanpa).
              final deviceAuthUrlValue = oauthValue['device_auth_url'];
              if (deviceAuthUrlValue is! String || deviceAuthUrlValue.trim().isEmpty) {
                issues.add(ConfigIssue('$path.oauth.device_auth_url', 'wajib berupa URL device authorization endpoint'));
                valid = false;
              } else {
                final parsed = Uri.tryParse(deviceAuthUrlValue);
                if (parsed == null ||
                    !const {'http', 'https'}.contains(parsed.scheme) ||
                    parsed.host.isEmpty ||
                    parsed.userInfo.isNotEmpty ||
                    parsed.hasFragment ||
                    RegExp(r'[\x00-\x20\x7F]').hasMatch(deviceAuthUrlValue)) {
                  issues.add(ConfigIssue(
                    '$path.oauth.device_auth_url',
                    'harus berupa URL HTTP/HTTPS tanpa user-info, fragment, atau karakter kontrol',
                  ));
                  valid = false;
                } else {
                  oauthDeviceAuthUrl = deviceAuthUrlValue;
                }
              }
              final tokenUrlValue = oauthValue['token_url'];
              if (tokenUrlValue is! String || tokenUrlValue.trim().isEmpty) {
                issues.add(ConfigIssue('$path.oauth.token_url', 'wajib berupa URL token endpoint'));
                valid = false;
              } else {
                final uri = Uri.tryParse(tokenUrlValue);
                if (uri == null ||
                    !const {'http', 'https'}.contains(uri.scheme) ||
                    uri.host.isEmpty ||
                    uri.userInfo.isNotEmpty ||
                    uri.hasFragment ||
                    RegExp(r'[\x00-\x20\x7F]').hasMatch(tokenUrlValue)) {
                  issues.add(ConfigIssue(
                    '$path.oauth.token_url',
                    'harus berupa URL HTTP/HTTPS tanpa user-info, fragment, atau karakter kontrol',
                  ));
                  valid = false;
                } else {
                  oauthTokenUrl = tokenUrlValue;
                }
              }
              final clientIdValue = oauthValue['client_id'];
              if (clientIdValue is! String || clientIdValue.trim().isEmpty || clientIdValue.length > 128) {
                issues.add(ConfigIssue('$path.oauth.client_id', 'wajib berupa string 1-128 karakter'));
                valid = false;
              } else {
                oauthClientId = clientIdValue;
              }
              final clientSecretValue = oauthValue['client_secret'];
              if (clientSecretValue != null) {
                if (clientSecretValue is! String ||
                    !RegExp(r'^env:[A-Z_][A-Z0-9_]{0,127}$').hasMatch(clientSecretValue)) {
                  issues.add(ConfigIssue(
                    '$path.oauth.client_secret',
                    "gunakan SecretRef 'env:NAMA_VAR', jangan menulis secret di file",
                  ));
                  valid = false;
                } else {
                  oauthClientSecretRef = clientSecretValue;
                }
              }
            } else {
              final tokenUrlValue = oauthValue['token_url'];
              final clientIdValue = oauthValue['client_id'];
              final clientSecretValue = oauthValue['client_secret'];
              if (tokenUrlValue is! String || tokenUrlValue.trim().isEmpty) {
                issues.add(ConfigIssue('$path.oauth.token_url', 'wajib berupa URL token endpoint'));
                valid = false;
              } else {
                final uri = Uri.tryParse(tokenUrlValue);
                if (uri == null ||
                    !const {'http', 'https'}.contains(uri.scheme) ||
                    uri.host.isEmpty ||
                    uri.userInfo.isNotEmpty ||
                    uri.hasFragment ||
                    RegExp(r'[\x00-\x20\x7F]').hasMatch(tokenUrlValue)) {
                  issues.add(ConfigIssue(
                    '$path.oauth.token_url',
                    'harus berupa URL HTTP/HTTPS tanpa user-info, fragment, atau karakter kontrol',
                  ));
                  valid = false;
                } else {
                  oauthTokenUrl = tokenUrlValue;
                }
              }
              if (clientIdValue is! String || clientIdValue.trim().isEmpty || clientIdValue.length > 128) {
                issues.add(ConfigIssue('$path.oauth.client_id', 'wajib berupa string 1-128 karakter'));
                valid = false;
              } else {
                oauthClientId = clientIdValue;
              }
              if (clientSecretValue is! String ||
                  !RegExp(r'^env:[A-Z_][A-Z0-9_]{0,127}$').hasMatch(clientSecretValue)) {
                issues.add(ConfigIssue(
                  '$path.oauth.client_secret',
                  "gunakan SecretRef 'env:NAMA_VAR', jangan menulis secret di file",
                ));
                valid = false;
              } else {
                oauthClientSecretRef = clientSecretValue;
              }
            }
            if (oauthValue['scopes'] != null) {
              final scopesValue = oauthValue['scopes'];
              if (scopesValue is! YamlList ||
                  scopesValue.length > 32 ||
                  scopesValue.any((v) => v is! String || v.isEmpty || v.length > 128)) {
                issues.add(ConfigIssue('$path.oauth.scopes', 'harus berupa daftar string (maksimal 32)'));
                valid = false;
              } else {
                oauthScopes.addAll(scopesValue.cast<String>());
              }
            }
          }
        }
        // Kapabilitas prompts/resources: flag level server (bukan bagian
        // oauth); registrasi tetap digate allowlist nama derived.
        for (final pair in const [('expose_prompts', 'exposePrompts'), ('expose_resources', 'exposeResources')]) {
          final flagValue = entry[pair.$1];
          if (flagValue != null && flagValue is! bool) {
            issues.add(ConfigIssue('$path.${pair.$1}', 'harus boolean'));
            valid = false;
          } else if (flagValue is bool) {
            if (pair.$1 == 'expose_prompts') {
              exposePrompts = flagValue;
            } else {
              exposeResources = flagValue;
            }
          }
        }
        if (valid) {
          mcpServers.add(McpServerConfig(
            id: idValue as String,
            type: typeValue as String,
            command: commandValue is String ? commandValue : null,
            args: (argsValue as YamlList?)?.cast<String>().toList() ?? const [],
            url: urlValue is String ? urlValue : null,
            protocolVersion: protocolVersionValue as String,
            maxReadRetries: maxReadRetriesValue as int,
            headerRefs: headerRefs,
            allow: (allowValue as YamlList).cast<String>().toList(),
            risk: riskValue as String,
            enabled: enabledValue as bool,
            environmentRefs: envRefs,
            oauthTokenUrl: oauthTokenUrl.isEmpty ? null : oauthTokenUrl,
            oauthClientId: oauthClientId.isEmpty ? null : oauthClientId,
            oauthClientSecretRef: oauthClientSecretRef.isEmpty ? null : oauthClientSecretRef,
            oauthScopes: oauthScopes,
            oauthGrantType: oauthGrantType,
            oauthServerUrl: oauthServerUrl,
            oauthAuthorizationUrl: oauthAuthorizationUrl,
            oauthRegistrationUrl: oauthRegistrationUrl,
            oauthRedirectPort: oauthRedirectPort,
            oauthAuthMethod: oauthAuthMethod,
            oauthUseDiscovery: oauthUseDiscovery,
            oauthUsePkce: oauthUsePkce,
            oauthTokenStore: oauthTokenStore,
            oauthDeviceAuthUrl: oauthDeviceAuthUrl,
            exposePrompts: exposePrompts,
            exposeResources: exposeResources,
          ));
        }
      }
    }

    var defaultProvider = str(providersSec['default_chat'], 'mock');
    final presetProvider = presetMap?['provider'];
    if (presetProvider is String && presetProvider.trim().isNotEmpty) {
      defaultProvider = presetProvider.trim();
    }
    if (!providers.containsKey(defaultProvider)) {
      issues.add(ConfigIssue(
        'providers.default_chat',
        "provider '$defaultProvider' tidak terdefinisi",
      ));
    } else if (!providers[defaultProvider]!.enabled) {
      issues.add(ConfigIssue(
        'providers.default_chat',
        "provider '$defaultProvider' dipilih sebagai default tetapi disabled",
      ));
    }
    // ---- providers.tiers: pemetaan tier routing adaptif (ALG-06) ----
    final tierProviders = <int, String>{};
    final tiersValue = providersSec['tiers'];
    if (tiersValue != null && tiersValue is! YamlMap) {
      issues.add(const ConfigIssue(
        'providers.tiers',
        'harus berupa mapping tier (1|2|3) ke id provider',
      ));
    } else if (tiersValue is YamlMap) {
      for (final entry in tiersValue.entries) {
        final key = entry.key;
        final value = entry.value;
        final tier = key is int ? key : int.tryParse('$key');
        if (tier == null || tier < 1 || tier > 3) {
          issues.add(ConfigIssue(
            'providers.tiers.$key',
            'tier harus 1, 2, atau 3',
          ));
          continue;
        }
        if (value is! String || value.trim().isEmpty) {
          issues.add(ConfigIssue(
            'providers.tiers.$key',
            'harus berupa id provider yang tidak kosong',
          ));
          continue;
        }
        if (!providers.containsKey(value)) {
          issues.add(ConfigIssue(
            'providers.tiers.$key',
            "provider '$value' tidak terdefinisi",
          ));
          continue;
        }
        if (!providers[value]!.enabled) {
          issues.add(ConfigIssue(
            'providers.tiers.$key',
            "provider '$value' disabled",
          ));
          continue;
        }
        tierProviders[tier] = value;
      }
    }

    final configuredPort = api['port'];
    if (configuredPort != null &&
        (configuredPort is! int || configuredPort < 1 || configuredPort > 65535)) {
      issues.add(const ConfigIssue('api.port', 'harus berupa integer 1 sampai 65535'));
    }
    final modeRaw = security['mode'];
    final mode = str(modeRaw, 'ask');
    if (!const {'auto', 'guided', 'ask', 'deny'}.contains(mode)) {
      issues.add(ConfigIssue('security.mode', "mode '$mode' tidak dikenal"));
    }
    if (mode == 'auto') {
      issues.add(const ConfigIssue(
        'security.mode',
        "mode 'auto' mengurangi konfirmasi; pakai 'ask' kecuali sadar risikonya",
        fatal: false,
      ));
    }

    // F8.1: profil security preset. Nilai eksplisit di security.*
    // (mode, shell_allowlist, require_confirm, risk_overrides) selalu
    // menang atas preset; preset hanya mengisi celah.
    var secProfile = str(security['profile'], 'strict');
    final presetSecProfile = presetMap?['security_profile'];
    if (presetSecProfile is String && presetSecProfile.trim().isNotEmpty) {
      secProfile = presetSecProfile.trim();
    }
    if (!const {'strict', 'standard', 'trusted_workspace'}
        .contains(secProfile)) {
      issues.add(ConfigIssue(
        'security.profile',
        "profil '$secProfile' tidak dikenal; fallback 'strict'",
        fatal: false,
      ));
      secProfile = 'strict';
    }

    final riskOverrideRaw = security['risk_overrides'];
    final riskOverrides = <String, String>{};
    if (riskOverrideRaw != null) {
      if (riskOverrideRaw is! Map) {
        issues.add(const ConfigIssue(
          'security.risk_overrides',
          'harus berupa map tool -> label risiko',
          fatal: false,
        ));
      } else {
        for (final entry in riskOverrideRaw.entries) {
          final value = '${entry.value}';
          if (!const {'low', 'medium', 'high', 'critical'}
              .contains(value)) {
            issues.add(ConfigIssue(
              'security.risk_overrides.${entry.key}',
              "label '$value' tidak valid (low|medium|high|critical)",
              fatal: false,
            ));
            continue;
          }
          riskOverrides['${entry.key}'] = value;
        }
      }
    }

    // Preset allowlist toolchain dev — mode `guided` menanyakan sekali per
    // aksi high di luar allowlist ini, jadi toolchain build/test diriwayatkan
    // tanpa membuka metacharacter (ShellPolicy tetap menolak `;&|` dsb).
    const devTools = [
      'git status', 'git diff', 'git log',
      'dart', 'flutter', 'make', 'cmake',
      'gcc', 'g++', 'clang', 'javac', 'java',
      'go', 'cargo', 'rustc',
      'npm', 'node', 'npx',
      'python', 'python3', 'pip', 'pip3', 'pytest',
      'grep', 'wc', 'head', 'tail', 'find',
    ];
    final baseAllowlist = const ['ls', 'cat', 'git status', 'pwd', 'echo'];
    final permissionMode = modeRaw == null
        ? (secProfile == 'strict' ? 'ask' : 'guided')
        : (const {'auto', 'guided', 'ask', 'deny'}.contains(mode) ? mode : 'ask');
    final shellAllowlist = security['shell_allowlist'] == null
        ? (secProfile == 'strict'
            ? baseAllowlist
            : [...baseAllowlist, ...devTools])
        : strList(security['shell_allowlist'], baseAllowlist);
    if (riskOverrideRaw == null && secProfile != 'strict') {
      riskOverrides['verify_project'] = 'medium';
    }

    final cfg = TikoConfig(
      profile: str(root['profile'], 'default'),
      workspace: str(root['workspace'], '.'),
      dataDir: str(storage['data_dir'], 'data'),
      logsDir: str(root['logs_dir'], 'logs'),
      dbPath: str(storage['db_path'], 'data/agent.db'),
      defaultProvider: providers.containsKey(defaultProvider)
          ? defaultProvider
          : providers.keys.first,
      providers: providers,
      tierProviders: tierProviders,
      permissionMode: permissionMode,
      shellAllowlist: List.unmodifiable(shellAllowlist),
      requireConfirm: security['require_confirm'] == null &&
              secProfile == 'trusted_workspace'
          ? const []
          : strList(security['require_confirm'], const [
              'write_file',
              'patch_file',
              'delete_file',
              'move_copy',
              'shell',
              'http_request',
              'schedule_job',
            ]),
      securityProfile: secProfile,
      riskOverrides: Map.unmodifiable(riskOverrides),
      httpDomainAllowlist: strList(http['domain_allowlist'], const []),
      browserReadUrl: browserPerms['read_url'] is bool
          ? browserPerms['read_url'] as bool
          : true,
      browserExecuteUrl: browserPerms['execute_url'] is bool
          ? browserPerms['execute_url'] as bool
          : true,
      browserDownloadUrl: browserPerms['download_url'] is bool
          ? browserPerms['download_url'] as bool
          : true,
      nousPortalEnabled: portalSec['enabled'] is bool
          ? portalSec['enabled'] as bool
          : false,
      nousPortalBaseUrl:
          portalBaseUrl is String && portalBaseUrl.trim().isNotEmpty
              ? portalBaseUrl.trim()
              : 'https://api.nousresearch.com',
      nousPortalApiKeyRef:
          searchEnvRef(portalSec['api_key'], 'nous_portal.api_key'),
      nousPortalClientId:
          portalSec['client_id'] is String &&
              (portalSec['client_id'] as String).trim().isNotEmpty
          ? (portalSec['client_id'] as String).trim()
          : 'tiko-agent',
      nousPortalDeviceAuthUrl:
          portalDeviceUrl is String ? portalDeviceUrl.trim() : '',
      nousPortalTokenUrl:
          portalTokenUrlValue is String ? portalTokenUrlValue.trim() : '',
      nousPortalScopes: portalScopes,
      a2uiOpenUrlAllow: strList(a2ui['open_url_allow'], const []),
      mcpServers: mcpServers,
      mcpAnswerServerRequests: mcpAnswerServerRequests,
      skillsAutoInstallDeps: skillsAutoInstallDeps,
      mcpLazySchemas: mcpLazySchemas,
      mcpAllowFlaggedTools: mcpAllowFlaggedTools,
      mcpLazyStart: mcpLazyStart,
      scriptSelfRepair: scriptSelfRepair,
      tokenAnomaly: tokenAnomalyCfg,
      egressPolicy: egressCfg,
      idleConsolidation: idleConsolidationCfg,
      decision: decisionCfg,
      memoryEmbed: memoryEmbedCfg,
      codeIndex: codeIndexCfg,
      memoryProviders: memoryProvidersCfg,
      processPlugins: processPluginsCfg,
      hooks: hooksCfg,
      toolHooks: toolHooksCfg,
      toolsDisabled: toolsDisabled,
      webhookOutbound: _parseWebhooks(issues, root: root),
      review: _parseReview(root),
      idleCompaction: _parseIdleCompaction(root, issues),
      missionAutopilot: _parseMissionAutopilot(root, issues),
      missionRetention: _parseMissionRetention(root, issues),
      rag: _parseRag(root),
      deepSolve: _parseDeepSolve(root),
      taskClassifier: _parseTaskClassifier(root),
      graphRag: _parseGraphRag(root),
      groupChat: _parseGroupChat(root),
      toolMaker: _parseToolMaker(root),
      promptEvolution: _parsePromptEvolution(root),
      routine: _parseRoutine(root),
      authorizationMemory: _parseAuthorizationMemory(root),
      reviewLearnings: _parseReviewLearnings(root),
      proactiveCheckins: _parseProactiveCheckins(root),
      toolPackage: _parseToolPackage(root),
      critic: _parseCritic(root),
      swe: _parseSwe(root),
      trainingData: _parseTrainingData(root),
      memoryNudgeIntervalTurns:
          intOf(memorySec['nudge_interval_turns'], 10),
      memoryCuratedCharBudget:
          intOf(memorySec['curated_char_budget'], 3575),
      interruptRedirect: agent['interrupt_redirect'] is! bool
          ? true
          : (agent['interrupt_redirect'] as bool),
      schedulerDuplicatePolicy: schedulerDuplicatePolicy,
      jobMaxFailureStreak: jobMaxFailureStreak,
      searxngBaseUrl: str(search['searxng_base_url'], 'http://127.0.0.1:8080'),
      tavilyApiKeyRef:
          tavilyKeyValue is String && tavilyKeyValue.startsWith('env:')
              ? tavilyKeyValue
              : null,
      brightdataApiKeyRef:
          searchEnvRef(search['brightdata_api_key'], 'search.brightdata_api_key'),
      apifyApiKeyRef:
          searchEnvRef(search['apify_api_token'], 'search.apify_api_token'),
      maxIterations: intOf(agent['max_iterations'], 12),
      maxTokensPerTask: intOf(agent['max_tokens_per_task'], 60000),
      maxWallClockSec: intOf(agent['max_wall_clock_sec'], 300),
      maxToolCalls: intOf(agent['max_tool_calls'], 30),
      toolSubsetThreshold: intOf(agent['tool_subset_threshold'], 24),
      toolSubsetK: intOf(agent['tool_subset_k'], 20),
      toolDescMaxChars: intOf(agent['tool_desc_max_chars'], 0),
      skillDescMaxChars: intOf(agent['skill_desc_max_chars'], 0),
      skillSemantic: agent['skill_semantic'] is bool
          ? agent['skill_semantic'] as bool
          : false,
      skillSemanticThreshold: () {
        final raw = agent['skill_semantic_threshold'];
        return raw is num && raw >= 0 && raw <= 1
            ? raw.toDouble()
            : 0.82;
      }(),
      teamMaxSlotChars: intOf(agent['team_max_slot_chars'], 0),
      teamReplanMax: _teamReplanMax(agent['team_replan_max']),
      teamMailbox: agent['team_mailbox'] is! bool
          ? false
          : (agent['team_mailbox'] as bool),
      teamNested: agent['team_nested'] is! bool
          ? false
          : (agent['team_nested'] as bool),
      teamVerifyConcurrent: agent['team_verify_concurrent'] is! bool
          ? false
          : (agent['team_verify_concurrent'] as bool),
      teamLedger: agent['team_ledger'] is! bool
          ? false
          : (agent['team_ledger'] as bool),
      teamLedgerPersist: agent['team_ledger_persist'] is! bool
          ? false
          : (agent['team_ledger_persist'] as bool),
      teamLedgerCurate: agent['team_ledger_curate'] is! bool
          ? false
          : (agent['team_ledger_curate'] as bool),
      credentialMaxAgeDays: intOf(agent['credential_max_age_days'], 90),
      oauthConnections: _parseOauthConnections(root),
      oauthSocial: _parseOauthSocial(root),
      socialEnabled:
          root['social'] is Map && (root['social'] as Map)['enabled'] == true,
      socialDryRun:
          root['social'] is Map && (root['social'] as Map)['dry_run'] == true,
      socialMarketplaceBrowser:
          root['social'] is Map &&
              (root['social'] as Map)['marketplace_browser'] == true,
      socialMarketplaceAckTos:
          root['social'] is Map &&
              (root['social'] as Map)['marketplace_ack_tos'] == true,
      socialPlatforms: _parseSocialPlatforms(root),
      contextCompaction: agent['context_compaction'] is! bool
          ? true
          : (agent['context_compaction'] as bool),
      compactorThresholdRatio: _compactorRatio(agent['compactor_threshold_ratio']),
      compactorKeepLastN: _compactorKeepLastN(agent['compactor_keep_last_n']),
      compactorKeepLastPerTool:
          _compactorKeepLastPerTool(agent['compactor_keep_last_per_tool']),
      compactorMaxSoftTokens:
          _compactorSoftTokens(agent['compactor_max_soft_tokens']),
      compactorRecursiveSummary: agent['compactor_recursive_summary'] == true,
      deltaCompaction: agent['delta_compaction'] == true,
      deltaCompactionMaxBullets:
          _deltaMaxBullets(agent['delta_compaction_max_bullets']),
      apiPort: configuredPort is int && configuredPort >= 1 && configuredPort <= 65535
          ? configuredPort
          : 8787,
      apiHost: () {
        final raw = api['host'];
        final value = raw is String ? raw.trim() : '';
        return value.isEmpty ? '127.0.0.1' : value;
      }(),
      apiAllowedHosts: [
        for (final h in strList(api['allowed_hosts'], const []))
          if (h.trim().isNotEmpty) h.trim().toLowerCase(),
      ],
      apiMdns: api['mdns'] == true,
      apiMdnsHostname: () {
        final raw = api['mdns_hostname'];
        var value = raw is String ? raw.trim().toLowerCase() : '';
        if (value.endsWith('.')) value = value.substring(0, value.length - 1);
        return value.isEmpty ? 'tiko.local' : value;
      }(),
      apiUiCookieLan: api['ui_cookie_lan'] == true,
      apiTls: api['tls'] == true,
      apiTlsPort: () {
        final raw = api['tls_port'];
        return raw is int && raw >= 1 && raw <= 65535 ? raw : 8443;
      }(),
      apiTlsCaDir: () {
        final raw = api['tls_ca_dir'];
        final value = raw is String ? raw.trim() : '';
        return value.isEmpty ? '' : value;
      }(),
      apiClientCerts: api['client_certs'] == true,
      apiMtls: api['mtls'] == true,
      lspServers: lspServers,
      formatterRules: Map.unmodifiable(formatterRules),
      apiDiscovery: rawDiscovery == true,
      discoveryPort:
          rawDiscoveryPort is int && rawDiscoveryPort >= 1024 && rawDiscoveryPort <= 65535
              ? rawDiscoveryPort
              : 47819,
      enableImageGeneration: imageGenValue == true,
      enableVideoGeneration: videoGenValue == true,
      enableVision: visionValue == true,
      sandboxDockerPersistent:
          root['sandbox'] is YamlMap &&
              (root['sandbox'] as YamlMap)['container_persistent'] == true,
      sandboxAllowHostExec:
          root['sandbox'] is YamlMap &&
              (root['sandbox'] as YamlMap)['allow_host_exec'] == true,
      sandboxNetworkProxy: _parseSandboxNetworkProxy(root, issues),
      agentEditLoopVerify:
          root['agent'] is YamlMap &&
              (root['agent'] as YamlMap)['edit_loop_verify'] == true,
      agentIdeIntegration:
          root['agent'] is YamlMap &&
              (root['agent'] as YamlMap)['ide_integration'] == true,
      agentComputerUse:
          root['agent'] is YamlMap &&
              (root['agent'] as YamlMap)['computer_use'] == true,
      agentMemoryAmem:
          root['agent'] is YamlMap &&
              (root['agent'] as YamlMap)['memory_amem'] == true,
      agentMemoryMultihop:
          root['agent'] is YamlMap &&
              (root['agent'] as YamlMap)['memory_multihop'] == true,
      agentDbSearchPaths:
          root['agent'] is YamlMap
              ? strList((root['agent'] as YamlMap)['db_search_paths'], const [])
              : const [],
      agentRagHyde:
          root['agent'] is YamlMap &&
              (root['agent'] as YamlMap)['rag_hyde'] == true,
      agentPlanExecute:
          root['agent'] is YamlMap &&
              (root['agent'] as YamlMap)['plan_execute'] == true,
      agentPlanThenExecute:
          root['agent'] is YamlMap &&
              (root['agent'] as YamlMap)['plan_then_execute'] == true,
      agentPlanThenExecuteMaxSteps: _planThenExecuteMaxSteps(
        root['agent'] is YamlMap
            ? (root['agent'] as YamlMap)['plan_then_execute_max_steps']
            : null,
      ),
      agentStabilizePrefix:
          root['agent'] is YamlMap &&
              (root['agent'] as YamlMap)['stabilize_prefix'] == true,
      agentToolResultCache:
          root['agent'] is YamlMap &&
              (root['agent'] as YamlMap)['tool_result_cache'] == true,
      agentToolResultCacheAllowlist:
          root['agent'] is YamlMap
              ? strList(
                  (root['agent'] as YamlMap)['tool_result_cache_allowlist'],
                  const [],
                )
              : const [],
      agentAdaptiveEffort:
          root['agent'] is YamlMap &&
              (root['agent'] as YamlMap)['adaptive_effort'] == true,
      agentCacheAccounting:
          root['agent'] is YamlMap &&
              (root['agent'] as YamlMap)['cache_accounting'] == true,
      cascadeEnabled:
          root['cascade'] is YamlMap &&
              (root['cascade'] as YamlMap)['enabled'] == true,
      cascadeCheap: root['cascade'] is YamlMap
          ? str((root['cascade'] as YamlMap)['cheap'], '')
          : '',
      cascadeVerifier: root['cascade'] is YamlMap
          ? str((root['cascade'] as YamlMap)['verifier'], '')
          : '',
      cascadeExpensive: root['cascade'] is YamlMap
          ? str((root['cascade'] as YamlMap)['expensive'], '')
          : '',
      routingWeightedLoadbalance:
          root['routing'] is YamlMap &&
              (root['routing'] as YamlMap)['weighted_loadbalance'] == true,
      routingSemantic:
          root['routing'] is YamlMap &&
              (root['routing'] as YamlMap)['semantic'] == true,
      routingSemanticThreshold: () {
        if (root['routing'] is! YamlMap) return 0.82;
        final raw =
            (root['routing'] as YamlMap)['semantic_threshold'];
        if (raw is num && raw > 0 && raw <= 1) return raw.toDouble();
        return 0.82;
      }(),
      routingSemanticRoutes: _parseSemanticRoutes(
        root['routing'] is YamlMap
            ? (root['routing'] as YamlMap)['semantic_routes']
            : null,
        issues,
      ),
      routingRules: _parseRoutingRules(
        root['routing'] is YamlMap
            ? (root['routing'] as YamlMap)['rules']
            : null,
        issues,
      ),
      agentRetryStatusCodes: _parseIntList(
        root['agent'] is YamlMap
            ? (root['agent'] as YamlMap)['retry_status_codes']
            : null,
        'agent.retry_status_codes',
        issues,
      ),
      cascadeAnswerCache:
          root['cascade'] is YamlMap &&
              (root['cascade'] as YamlMap)['answer_cache'] == true,
      cascadeAnswerCacheThreshold: root['cascade'] is YamlMap
          ? _ratioClamp((root['cascade'] as YamlMap)['answer_cache_threshold'],
              0.95)
          : 0.95,
      cascadeAnswerCacheTtlMinutes: root['cascade'] is YamlMap
          ? _positiveIntOr(
              (root['cascade'] as YamlMap)['answer_cache_ttl_minutes'], 60)
          : 60,
      cascadeGuardrails:
          root['cascade'] is YamlMap &&
              (root['cascade'] as YamlMap)['guardrails'] == true,
      agentNlToSql:
          root['agent'] is YamlMap &&
              (root['agent'] as YamlMap)['nl_to_sql'] == true,
      agentRagDedup:
          root['agent'] is YamlMap &&
              (root['agent'] as YamlMap)['rag_dedup'] == true,
      agentErrorRecall: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['error_recall'] != false
          : true,
      agentInteroception: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['interoception'] != false
          : true,
      agentSubgoalContract: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['subgoal_contract'] != false
          : true,
      agentSelfModel: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['self_model'] != false
          : true,
      agentRetryStrategyAttempts: _retryStrategyAttempts(root),
      agentProvenanceTrust: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['provenance_trust'] != false
          : true,
      agentCounterfactualHints: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['counterfactual_hints'] != false
          : true,
      agentTurnJournal: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['turn_journal'] != false
          : true,
      agentHandoffNote: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['handoff_note'] != false
          : true,
      agentSessionForkWorktree: root['agent'] is YamlMap &&
          (root['agent'] as YamlMap)['session_fork_worktree'] == true,
      agentValueDensity: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['value_density'] != false
          : true,
      agentContradictionReconcile: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['contradiction_reconcile'] != false
          : true,
      agentDomainCalibration: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['domain_calibration'] != false
          : true,
      agentVoiGate: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['voi_gate'] != false
          : true,
      agentDomainCalibrationGate: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['domain_calibration_gate'] != false
          : true,
      agentVoiGateEnforce: root['agent'] is YamlMap &&
          (root['agent'] as YamlMap)['voi_gate_enforce'] == true,
      adversarialTwin: _parseAdversarialTwin(root),
      autoTune: _parseAutoTune(root),
      autonomy: _parseAutonomy(root),
      agentDeliberation: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['deliberation'] != false
          : true,
      voice: _parseVoice(root),
      meta: _parseMeta(root),
      agentListingDraft: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['listing_draft'] == true
          : false,
      agentLessonSkills: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['lesson_skills'] == true
          : false,
      agentAssets: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['assets'] == true
          : false,
      agentAssetsPublicBaseUrl: root['agent'] is YamlMap
          ? ((root['agent'] as YamlMap)['assets_public_base_url'] as String? ??
                  '')
              .trim()
          : '',
      agentAssetsMaxBytes: root['agent'] is YamlMap &&
              (root['agent'] as YamlMap)['assets_max_bytes'] is int &&
              ((root['agent'] as YamlMap)['assets_max_bytes'] as int) > 0
          ? (root['agent'] as YamlMap)['assets_max_bytes'] as int
          : 25 * 1024 * 1024,
      agentAutoTitle: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['auto_title'] != false
          : true,
      agentTitleModelUpgrade: root['agent'] is YamlMap &&
          (root['agent'] as YamlMap)['title_model_upgrade'] == true,
      dailyCreditLimitUsd: root['agent'] is YamlMap
          ? _creditLimitUsd((root['agent'] as YamlMap)['daily_credit_limit_usd'])
          : 0.0,
      economy: _parseEconomy(root),
      agentTurnLivenessTimeoutSec: root['agent'] is YamlMap
          ? _positiveIntSec(
              (root['agent'] as YamlMap)['turn_liveness_timeout_sec'],
              600,
            )
          : 600,
      agentRetryWaitCapSec: root['agent'] is YamlMap
          ? _positiveIntSec(
              (root['agent'] as YamlMap)['retry_wait_cap_sec'],
              90,
            )
          : 90,
      agentServiceTier: root['agent'] is YamlMap
          ? parseServiceTier((root['agent'] as YamlMap)['service_tier'])
          : null,
      agentFastAutoSeconds: root['agent'] is YamlMap
          ? _positiveIntSec(
              (root['agent'] as YamlMap)['fast_auto_seconds'],
              60,
            )
          : 60,
      agentReasoningEffort: root['agent'] is YamlMap
          ? _effortFromYaml((root['agent'] as YamlMap)['reasoning_effort'])
          : null,
      agentPreflightCompaction: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['preflight_compaction'] != false
          : true,
      agentImageEviction: root['agent'] is YamlMap
          ? (root['agent'] as YamlMap)['image_eviction'] == true
          : false,
      falApiKeyRef:
          falKeyValue is String && falKeyValue.startsWith('env:')
              ? falKeyValue
              : null,
      openaiApiKeyRef:
          featuresOpenaiKeyValue is String &&
                  featuresOpenaiKeyValue.startsWith('env:')
              ? featuresOpenaiKeyValue
              : null,
    );
    return (cfg, issues);
  }

  /// E2: parse blok `memory.idle_consolidation` (opt-in, default false).
  /// Nilai tidak valid -> ConfigIssue + fallback default (fail-closed).
  static IdleConsolidationCfg _parseIdleConsolidation(
    Object? raw,
    List<ConfigIssue> issues,
  ) {
    if (raw == null) return const IdleConsolidationCfg();
    if (raw is bool) {
      return IdleConsolidationCfg(enabled: raw);
    }
    if (raw is! YamlMap) {
      issues.add(const ConfigIssue(
        'memory.idle_consolidation',
        'harus boolean atau mapping',
      ));
      return const IdleConsolidationCfg();
    }
    int intOf(Object? v, int fallback, String key, int min) {
      if (v == null) return fallback;
      if (v is int && v >= min) return v;
      issues.add(ConfigIssue('memory.idle_consolidation.$key',
          'harus integer >= $min'));
      return fallback;
    }

    final rawEnabled = raw['enabled'];
    if (rawEnabled != null && rawEnabled is! bool) {
      issues.add(const ConfigIssue('memory.idle_consolidation.enabled',
          'harus boolean'));
    }
    final rawRetention = raw['max_retention'];
    double maxRetention = 0.5;
    if (rawRetention != null) {
      if (rawRetention is num) {
        maxRetention = rawRetention.toDouble().clamp(0.0, 1.0);
      } else {
        issues.add(const ConfigIssue(
          'memory.idle_consolidation.max_retention',
          'harus angka 0..1',
        ));
      }
    }
    return IdleConsolidationCfg(
      enabled: rawEnabled is bool ? rawEnabled : false,
      idleTurns: intOf(raw['idle_turns'], 25, 'idle_turns', 1),
      minCandidates: intOf(raw['min_candidates'], 5, 'min_candidates', 1),
      maxEntriesPerBatch:
          intOf(raw['max_entries_per_batch'], 20, 'max_entries_per_batch', 1),
      maxSummariesPerDay: intOf(
          raw['max_summaries_per_day'], 6, 'max_summaries_per_day', 0),
      maxRetention: maxRetention,
      maxOutputFacts:
          intOf(raw['max_output_facts'], 8, 'max_output_facts', 1),
    );
  }

  /// E1: parse blok `security.token_anomaly` (opt-in, default false).
  /// Nilai tidak valid -> ConfigIssue + fallback default (fail-closed).
  static TokenAnomalyConfig _parseTokenAnomaly(
    Object? raw,
    List<ConfigIssue> issues,
  ) {
    if (raw == null) return const TokenAnomalyConfig();
    if (raw is bool) {
      // Bentuk ringkas: security.token_anomaly: true
      return TokenAnomalyConfig(enabled: raw);
    }
    if (raw is! YamlMap) {
      issues.add(const ConfigIssue(
        'security.token_anomaly',
        'harus boolean atau mapping',
      ));
      return const TokenAnomalyConfig();
    }
    int intOf(Object? v, int fallback, String key, int min) {
      if (v == null) return fallback;
      if (v is int && v >= min) return v;
      issues.add(ConfigIssue('security.token_anomaly.$key',
          'harus integer >= $min'));
      return fallback;
    }

    double doubleOf(Object? v, double fallback, String key, double min) {
      if (v == null) return fallback;
      if (v is num && v >= min) return v.toDouble();
      issues.add(ConfigIssue('security.token_anomaly.$key',
          'harus angka >= $min'));
      return fallback;
    }

    final rawEnabled = raw['enabled'];
    if (rawEnabled != null && rawEnabled is! bool) {
      issues.add(const ConfigIssue('security.token_anomaly.enabled',
          'harus boolean'));
    }
    return TokenAnomalyConfig(
      enabled: rawEnabled is bool ? rawEnabled : false,
      minSamples: intOf(raw['min_samples'], 5, 'min_samples', 2),
      windowSize: intOf(raw['window_size'], 50, 'window_size', 5),
      zMultiplier:
          doubleOf(raw['z_multiplier'], 3.0, 'z_multiplier', 0.1),
      minSpikeRatio:
          doubleOf(raw['min_spike_ratio'], 3.0, 'min_spike_ratio', 1.0),
      cooldownMinutes:
          intOf(raw['cooldown_minutes'], 60, 'cooldown_minutes', 0),
      maxQuarantinesPerDay: intOf(
          raw['max_quarantines_per_day'], 3, 'max_quarantines_per_day', 0),
    );
  }

  /// Opt-in: parse blok `security.egress` — kebijakan egress jaringan
  /// per-tool. Nilai tidak valid -> ConfigIssue + fallback default
  /// (tanpa pembatasan), sesuai pola fail-closed config lain.
  static EgressPolicy _parseEgress(
    Object? raw,
    List<ConfigIssue> issues,
  ) {
    if (raw == null) return const EgressPolicy();
    if (raw is! YamlMap) {
      issues.add(const ConfigIssue('security.egress', 'harus mapping'));
      return const EgressPolicy();
    }

    EgressMode defaultMode = EgressMode.allow;
    final rawDefault = raw['default'];
    if (rawDefault != null) {
      final s = '$rawDefault'.trim().toLowerCase();
      if (s == 'allow') {
        defaultMode = EgressMode.allow;
      } else if (s == 'deny') {
        defaultMode = EgressMode.deny;
      } else {
        issues.add(const ConfigIssue(
          'security.egress.default',
          'harus allow|deny',
        ));
      }
    }

    final globalDeny = _parseHostList(
      raw['deny_hosts'],
      'security.egress.deny_hosts',
      issues,
    );

    final rules = <String, EgressToolRule>{};
    final rawTools = raw['tools'];
    if (rawTools != null) {
      if (rawTools is! YamlMap) {
        issues.add(const ConfigIssue(
          'security.egress.tools',
          'harus mapping nama tool',
        ));
      } else {
        for (final entry in rawTools.entries) {
          final toolName = '${entry.key}'.trim();
          if (toolName.isEmpty) continue;
          final value = entry.value;
          if (value is bool) {
            // Bentuk ringkas: tool: true berarti blockAll.
            rules[toolName] = EgressToolRule(blockAll: value);
            continue;
          }
          if (value is! YamlMap) {
            issues.add(ConfigIssue(
              'security.egress.tools.$toolName',
              'harus boolean atau mapping',
            ));
            continue;
          }
          final rawBlockAll = value['block_all'];
          var blockAll = false;
          if (rawBlockAll != null) {
            if (rawBlockAll is bool) {
              blockAll = rawBlockAll;
            } else {
              issues.add(ConfigIssue(
                'security.egress.tools.$toolName.block_all',
                'harus boolean',
              ));
            }
          }
          final allowHosts = _parseHostList(
            value['allow'],
            'security.egress.tools.$toolName.allow',
            issues,
          );
          // Rule tanpa efek (blockAll false + allowlist kosong, mis. hasil
          // nilai invalid) tidak perlu didaftarkan — fallback tanpa
          // pembatasan, konsisten dengan pola fail-closed config lain.
          if (blockAll || allowHosts.isNotEmpty) {
            rules[toolName] = EgressToolRule(
              blockAll: blockAll,
              allowHosts: allowHosts,
            );
          }
        }
      }
    }

    return EgressPolicy(
      defaultMode: defaultMode,
      rules: rules,
      globalDenyHosts: globalDeny,
    );
  }

  /// Parse daftar rule routing kondisional (docs/67, `routing.rules`).
  /// Rule invalid dibuang dengan ConfigIssue non-fatal (fail-open, pola
  /// weight/cost): `provider` wajib string tak-kosong; `contains` daftar
  /// string; `regex` string (kevalidan dicek ConditionalRule saat match);
  /// `min_len`/`max_len` int >= 0; `id` string opsional.
  /// Parser route semantic (docs/102, `routing.semantic_routes`): map
  /// `{name, provider, examples}` — name/provider/examples non-kosong;
  /// route invalid dibuang dengan ConfigIssue non-fatal (fail-open).
  static List<Map<String, Object?>> _parseSemanticRoutes(
    Object? raw,
    List<ConfigIssue> issues,
  ) {
    if (raw == null) return const [];
    if (raw is! YamlList) {
      issues.add(const ConfigIssue(
          'routing.semantic_routes',
          'harus berupa daftar route (YAML list)',
          fatal: false));
      return const [];
    }
    final out = <Map<String, Object?>>[];
    var index = 0;
    for (final item in raw) {
      final key = 'routing.semantic_routes[$index]';
      index++;
      if (item is! YamlMap) {
        issues.add(ConfigIssue(key, 'route harus berupa map', fatal: false));
        continue;
      }
      final name = '${item['name'] ?? ''}'.trim();
      final provider = '${item['provider'] ?? ''}'.trim();
      final examples = <String>[
        if (item['examples'] is YamlList)
          for (final v in item['examples'] as YamlList)
            if ('$v'.trim().isNotEmpty) '$v'.trim(),
      ];
      if (name.isEmpty || provider.isEmpty || examples.isEmpty) {
        issues.add(ConfigIssue(
            key, 'butuh `name`, `provider`, dan `examples` non-kosong',
            fatal: false));
        continue;
      }
      out.add({
        'name': name,
        'provider': provider,
        'examples': examples,
      });
    }
    return out;
  }

  static List<Map<String, Object?>> _parseRoutingRules(    Object? raw,
    List<ConfigIssue> issues,
  ) {
    if (raw == null) return const [];
    if (raw is! YamlList) {
      issues.add(const ConfigIssue(
          'routing.rules', 'harus berupa daftar rule (YAML list)',
          fatal: false));
      return const [];
    }
    final out = <Map<String, Object?>>[];
    var index = 0;
    for (final item in raw) {
      final key = 'routing.rules[$index]';
      index++;
      if (item is! YamlMap) {
        issues.add(ConfigIssue(key, 'rule harus berupa map', fatal: false));
        continue;
      }
      final provider = '${item['provider'] ?? ''}'.trim();
      if (provider.isEmpty) {
        issues.add(ConfigIssue(key, 'field `provider` wajib diisi',
            fatal: false));
        continue;
      }
      final rule = <String, Object?>{'provider': provider};
      final id = '${item['id'] ?? ''}'.trim();
      if (id.isNotEmpty) rule['id'] = id;
      if (item['contains'] is YamlList) {
        rule['contains'] = [
          for (final v in item['contains'] as YamlList) '$v',
        ];
      } else if (item['contains'] != null) {
        issues.add(ConfigIssue(
            '$key.contains', 'harus berupa daftar string',
            fatal: false));
      }
      if (item['regex'] != null) {
        rule['regex'] = '${item['regex']}';
      }
      final minLen = item['min_len'];
      if (minLen is int && minLen >= 0) rule['min_len'] = minLen;
      final maxLen = item['max_len'];
      if (maxLen is int && maxLen >= 0) rule['max_len'] = maxLen;
      out.add(rule);
    }
    return out;
  }

  /// Parse daftar int untuk knob status-code (docs/67). Item non-int atau
  /// di luar rentang 100..599 dibuang dengan ConfigIssue non-fatal.
  static List<int> _parseIntList(
    Object? raw,
    String key,
    List<ConfigIssue> issues,
  ) {
    if (raw == null) return const [];
    if (raw is! YamlList) {
      issues.add(ConfigIssue(key, 'harus berupa daftar angka',
          fatal: false));
      return const [];
    }
    final out = <int>[];
    for (final item in raw) {
      final v = item is int ? item : int.tryParse('$item');
      if (v == null || v < 100 || v > 599) {
        issues.add(ConfigIssue(key, 'kode status tidak valid: $item',
            fatal: false));
        continue;
      }
      out.add(v);
    }
    return out;
  }

  /// Parse daftar pola host: string lowercase, tanpa skema/port, boleh
  /// diawali `*.` atau `.`. Pola tidak valid -> ConfigIssue dan di-skip.
  static List<String> _parseHostList(
    Object? raw,
    String key,
    List<ConfigIssue> issues,
  ) {
    if (raw == null) return const [];
    if (raw is! YamlList) {
      issues.add(ConfigIssue(key, 'harus berupa daftar string'));
      return const [];
    }
    final out = <String>[];
    for (final item in raw) {
      final host = '$item'.trim().toLowerCase();
      final valid = host.isNotEmpty &&
          !host.contains('://') &&
          !host.contains('/') &&
          !host.contains(':') &&
          (host == '*' ||
              host.startsWith('*.') ||
              host.startsWith('.') ||
              !host.contains('*'));
      if (!valid) {
        issues.add(ConfigIssue(
          key,
          'pola host tidak valid: $host (pakai host atau awalan *. / .)',
        ));
        continue;
      }
      out.add(host);
    }
    return out;
  }

  /// ALG-05: parsing aman knob kompresi konteks. Nilai invalid kembali ke
  /// default fail-open (runtime tetap jalan), gaya sama dengan knob agent
  /// lain pada bagian `agent:` config.
  static double _compactorRatio(Object? v) {
    if (v is num && v > 0 && v <= 1) return v.toDouble();
    return 0.7;
  }

  /// Parsing aman rasio 0..1 (docs/68): invalid → [fallback] (fail-open).
  static double _ratioClamp(Object? v, double fallback) {
    if (v is num && v >= 0 && v <= 1) return v.toDouble();
    return fallback;
  }

  /// Parsing aman int positif (docs/68): invalid → [fallback] (fail-open).
  static int _positiveIntOr(Object? v, int fallback) {
    if (v is int && v >= 0) return v;
    return fallback;
  }

  static int _compactorKeepLastN(Object? v) {
    if (v is int && v >= 1) return v;
    return 6;
  }

  /// Parsing aman map kuota keep-last per tool (docs/52): hanya entri
  /// nama non-kosong bernilai int >= 0 yang diterima; invalid → off ({}).
  static Map<String, int> _compactorKeepLastPerTool(Object? v) {
    if (v is! Map) return const <String, int>{};
    final out = <String, int>{};
    for (final entry in v.entries) {
      final name = entry.key?.toString().trim() ?? '';
      final quota = entry.value;
      if (name.isEmpty || quota is! int || quota < 0) continue;
      out[name] = quota;
    }
    return Map.unmodifiable(out);
  }

  static int _compactorSoftTokens(Object? v) {
    if (v is int && v >= 256) return v;
    return 6000;
  }

  /// Token-efficiency Batch C (docs/53): batas langkah rencana
  /// plan-then-execute; invalid → default 5 (clamp 1..12 di AgentLoop).
  static int _planThenExecuteMaxSteps(Object? v) {
    if (v is int && v >= 1 && v <= 12) return v;
    return 5;
  }

  /// Re-plan otomatis tim (docs/58): invalid → off (0); valid hanya 0..2
  /// (replan tanpa batas memanggil LLM berulang — fail-closed bounded).
  static int _teamReplanMax(Object? v) {
    if (v is int && v >= 0 && v <= 2) return v;
    return 0;
  }

  /// F23: cap bullet playbook delta; invalid → default 96 (clamp di
  /// DeltaCompactor 8..512).
  static int _deltaMaxBullets(Object? v) {
    if (v is int && v >= 8 && v <= 512) return v;
    return 96;
  }

  /// Parsing aman limit kredit harian USD; nilai invalid → 0 (off).
  static double _creditLimitUsd(Object? v) {
    if (v is num && v >= 0 && v.isFinite) return v.toDouble();
    return 0.0;
  }

  /// Parser `agent.economy` (fase F14, V5 otonomi). Fail-open: nilai invalid
  /// memakai default tanpa menggagalkan start; ratio di-clamp 0.1..1.0.
  static EconomyCfg _parseEconomy(YamlMap root) {
    final agent = root['agent'];
    if (agent is! YamlMap) return const EconomyCfg();
    final sec = agent['economy'];
    if (sec is! YamlMap) return const EconomyCfg();
    final ratio = sec['downgrade_ratio'];
    final provider = sec['local_provider'];
    return EconomyCfg(
      enabled: sec['enabled'] is bool ? sec['enabled'] as bool : false,
      downgradeRatio: ratio is num && ratio.isFinite
          ? ratio.toDouble().clamp(0.1, 1.0).toDouble()
          : 0.8,
      localProvider:
          provider is String && provider.trim().isNotEmpty
              ? provider.trim()
              : null,
    );
  }

  /// Knob durasi detik yang aman: num finite >= 0 dipakai apa adanya
  /// (0 mematikan fitur), selain itu fallback ke default — never-raises.
  static int _positiveIntSec(Object? v, int defaultSec) {
    if (v is num && v >= 0 && v.isFinite) return v.toInt();
    return defaultSec;
  }

  /// Fase 52 — S4 (docs/33 §4): jumlah kesempatan ganti-axis saat loop
  /// terdeteksi. `agent.retry_strategy: false` → 0 (off); angka di-clamp
  /// 0..3 (fail-open ala fase 50); tanpa key → default 1.
  static int _retryStrategyAttempts(YamlMap root) {
    if (root['agent'] is! YamlMap) return 1;
    final agent = root['agent'] as YamlMap;
    if (agent['retry_strategy'] == false) return 0;
    final v = agent['retry_strategy_attempts'];
    if (v is num && v.isFinite) return v.toInt().clamp(0, 3);
    return 1;
  }

  /// Hermes `agent.reasoning_effort`: kata (string) diteruskan apa adanya
  /// (fail-open); non-string → null (off) tanpa issue — unset tetap unset.
  static String? _effortFromYaml(Object? v) {
    if (v is String && v.trim().isNotEmpty) return v.trim().toLowerCase();
    return null;
  }

  static DecisionConfig _parseDecision(YamlMap sec, List<ConfigIssue> issues) {
    final enabledValue = sec['enabled'];
    if (enabledValue != null && enabledValue is! bool) {
      issues.add(const ConfigIssue('decision.enabled', 'harus berupa boolean'));
    }
    final baseUrlValue = sec['base_url'];
    if (baseUrlValue != null &&
        (baseUrlValue is! String || baseUrlValue.trim().isEmpty)) {
      issues.add(const ConfigIssue(
        'decision.base_url',
        'harus berupa URL string yang tidak kosong',
      ));
    } else if (baseUrlValue is String) {
      final uri = Uri.tryParse(baseUrlValue);
      if (uri == null ||
          !const {'http', 'https'}.contains(uri.scheme) ||
          uri.host.isEmpty) {
        issues.add(const ConfigIssue(
          'decision.base_url',
          'harus berupa URL HTTP/HTTPS yang valid',
        ));
      }
    }
    final modelValue = sec['model'];
    if (modelValue != null && (modelValue is! String || modelValue.trim().isEmpty)) {
      issues.add(const ConfigIssue('decision.model', 'harus berupa string yang tidak kosong'));
    }
    final apiKeyValue = sec['api_key'];
    if (apiKeyValue is String &&
        apiKeyValue.isNotEmpty &&
        !apiKeyValue.startsWith('env:')) {
      issues.add(const ConfigIssue(
        'decision.api_key',
        "gunakan SecretRef 'env:NAMA_VAR', jangan menulis secret di file",
      ));
    }
    final llmFallbackValue = sec['llm_fallback'];
    if (llmFallbackValue != null && llmFallbackValue is! bool) {
      issues.add(const ConfigIssue('decision.llm_fallback', 'harus berupa boolean'));
    }
    return DecisionConfig(
      enabled: enabledValue is bool ? enabledValue : false,
      baseUrl: baseUrlValue is String && baseUrlValue.trim().isNotEmpty
          ? baseUrlValue
          : 'https://api.typesafe.ai',
      model: modelValue is String && modelValue.trim().isNotEmpty
          ? modelValue
          : 'jev-latest',
      apiKeyRef: apiKeyValue is String && apiKeyValue.isNotEmpty
          ? apiKeyRefOf(apiKeyValue)
          : null,
      llmFallback: llmFallbackValue is bool ? llmFallbackValue : false,
    );
  }

  static String? apiKeyRefOf(String value) =>
      value.startsWith('env:') ? value : null;

  static MemoryEmbedConfig _parseMemoryEmbed(
    YamlMap sec,
    List<ConfigIssue> issues,
  ) {
    final embed = sec['embed'];
    if (embed != null && embed is! YamlMap) {
      issues.add(const ConfigIssue('memory.embed', 'harus berupa mapping'));
      return const MemoryEmbedConfig();
    }
    final m = embed is YamlMap ? embed : YamlMap();
    final enabledValue = m['enabled'];
    if (enabledValue != null && enabledValue is! bool) {
      issues.add(const ConfigIssue('memory.embed.enabled', 'harus berupa boolean'));
    }
    final baseUrlValue = m['base_url'];
    if (baseUrlValue != null && (baseUrlValue is! String || baseUrlValue.trim().isEmpty)) {
      issues.add(const ConfigIssue('memory.embed.base_url', 'harus berupa string yang tidak kosong'));
    }
    final modelValue = m['model'];
    if (modelValue != null && (modelValue is! String || modelValue.trim().isEmpty)) {
      issues.add(const ConfigIssue('memory.embed.model', 'harus berupa string yang tidak kosong'));
    }
    final providerValue = m['provider'];
    if (providerValue != null &&
        providerValue != 'ollama' &&
        providerValue != 'chat') {
      issues.add(const ConfigIssue(
        'memory.embed.provider',
        "harus 'ollama' atau 'chat'",
      ));
    }
    return MemoryEmbedConfig(
      enabled: enabledValue is bool ? enabledValue : false,
      baseUrl: baseUrlValue is String && baseUrlValue.trim().isNotEmpty
          ? baseUrlValue
          : 'http://127.0.0.1:11434',
      model: modelValue is String && modelValue.trim().isNotEmpty
          ? modelValue
          : 'nomic-embed-text',
      provider: providerValue == 'chat' ? 'chat' : 'ollama',
    );
  }

  /// S22 — parse blok `code.index` (default enabled=true, max_chunks=6000).
  /// Nilai tidak valid -> ConfigIssue + fallback default (fail-closed).
  static CodeIndexConfig _parseCodeIndex(YamlMap sec, List<ConfigIssue> issues) {
    final idx = sec['index'];
    if (idx != null && idx is! YamlMap) {
      issues.add(const ConfigIssue('code.index', 'harus berupa mapping'));
      return const CodeIndexConfig();
    }
    final m = idx is YamlMap ? idx : YamlMap();
    final enabledValue = m['enabled'];
    if (enabledValue != null && enabledValue is! bool) {
      issues.add(
          const ConfigIssue('code.index.enabled', 'harus berupa boolean'));
    }
    final maxChunksValue = m['max_chunks'];
    if (maxChunksValue != null &&
        (maxChunksValue is! int || maxChunksValue < 200)) {
      issues.add(const ConfigIssue(
          'code.index.max_chunks', 'harus integer >= 200'));
    }
    return CodeIndexConfig(
      enabled: enabledValue is bool ? enabledValue : true,
      maxChunks: maxChunksValue is int && maxChunksValue >= 200
          ? maxChunksValue.clamp(200, 50000)
          : 6000,
    );
  }

  static List<ProcessPluginConfig> _parseProcessPlugins(
    YamlMap sec,
    List<ConfigIssue> issues,
  ) {
    final raw = sec['process'];
    if (raw == null) return const [];
    if (raw is! YamlList) {
      issues.add(const ConfigIssue(
        'plugins.process',
        'harus berupa daftar mapping',
      ));
      return const [];
    }
    final knownPermissions = const {
      'tools.read',
      'tools.execute',
      'tools.register',
      'memory.read',
      'memory.write',
      'network.fetch',
      'sessions.read',
    };
    final namePattern = RegExp(r'^[a-z][a-z0-9-]{1,63}$');
    final out = <ProcessPluginConfig>[];
    for (var i = 0; i < raw.length; i++) {
      final entry = raw[i];
      if (entry is! YamlMap) {
        issues.add(ConfigIssue('plugins.process[$i]', 'harus berupa mapping'));
        continue;
      }
      final name = entry['name'];
      if (name is! String || !namePattern.hasMatch(name)) {
        issues.add(ConfigIssue(
          'plugins.process[$i].name',
          'harus cocok ^[a-z][a-z0-9-]{1,63}\$',
        ));
        continue;
      }
      final command = entry['command'];
      if (command is! String || command.trim().isEmpty) {
        issues.add(ConfigIssue(
          'plugins.process[$i].command',
          'harus berupa string yang tidak kosong',
        ));
        continue;
      }
      final args = <String>[
        if (entry['args'] is YamlList)
          for (final a in entry['args'] as YamlList) a.toString(),
      ];
      final permissions = <String>[];
      final rawPerms = entry['permissions'];
      var permsValid = true;
      if (rawPerms is YamlList) {
        for (final p in rawPerms) {
          final perm = p.toString();
          if (!knownPermissions.contains(perm)) {
            issues.add(ConfigIssue(
              'plugins.process[$i].permissions',
              'permission tidak dikenal: "$perm"',
            ));
            permsValid = false;
            continue;
          }
          permissions.add(perm);
        }
      } else if (rawPerms != null) {
        issues.add(ConfigIssue(
          'plugins.process[$i].permissions',
          'harus berupa daftar string',
        ));
        permsValid = false;
      }
      if (!permsValid) continue;
      out.add(ProcessPluginConfig(
        name: name,
        command: command.trim(),
        args: args,
        permissions: permissions,
      ));
    }
    return out;
  }

  /// Hermes-parity event hooks (P1): aturan lifecycle di `hooks:` (daftar
  /// mapping). Fail-closed: aturan invalid dilompati dengan issue eksplisit.
  static List<HookRuleConfig> _parseHooks(
    List<ConfigIssue> issues, {
    required YamlMap root,
  }) {
    final raw = root['hooks'];
    if (raw == null) return const [];
    if (raw is! YamlList) {
      issues.add(const ConfigIssue(fatal: false, 'hooks', 'harus berupa daftar mapping'));
      return const [];
    }
    final out = <HookRuleConfig>[];
    for (var i = 0; i < raw.length; i++) {
      final entry = raw[i];
      if (entry is! YamlMap) {
        issues.add(ConfigIssue(fatal: false, 'hooks[$i]', 'harus berupa mapping'));
        continue;
      }
      final event = entry['event'];
      if (event is! String || event.trim().isEmpty) {
        issues.add(ConfigIssue(fatal: false,
          'hooks[$i].event',
          'harus berupa string yang tidak kosong (nama event atau *)',
        ));
        continue;
      }
      final webhook = entry['webhook'];
      if (webhook != null &&
          (webhook is! String ||
              !(webhook.startsWith('http://') ||
                  webhook.startsWith('https://')))) {
        issues.add(ConfigIssue(fatal: false,
          'hooks[$i].webhook',
          'harus URL http:// atau https://',
        ));
        continue;
      }
      final script = entry['script'];
      if (script != null && script is! String) {
        issues.add(ConfigIssue(fatal: false, 'hooks[$i].script', 'harus berupa path string'));
        continue;
      }
      final scriptPath = script is String ? script.trim() : null;
      if (scriptPath != null &&
          (scriptPath.startsWith('/') ||
              scriptPath.startsWith('~') ||
              scriptPath.split('/').contains('..'))) {
        issues.add(ConfigIssue(fatal: false,
          'hooks[$i].script',
          'harus path relatif di dalam workspace (tanpa .. atau absolut)',
        ));
        continue;
      }
      final prompt = entry['prompt'];
      if (prompt != null && prompt is! String) {
        issues.add(ConfigIssue(fatal: false, 'hooks[$i].prompt', 'harus berupa string'));
        continue;
      }
      final mcpTool = entry['mcp_tool'];
      if (mcpTool != null && (mcpTool is! String || mcpTool.trim().isEmpty)) {
        issues.add(ConfigIssue(fatal: false,
          'hooks[$i].mcp_tool',
          'harus nama tool registry non-kosong',
        ));
        continue;
      }
      final argsRawHook = entry['args'];
      if (argsRawHook != null && argsRawHook is! YamlMap) {
        issues.add(ConfigIssue(fatal: false, 'hooks[$i].args', 'harus berupa mapping'));
        continue;
      }
      final hasTarget =
          (webhook is String && webhook.trim().isNotEmpty) ||
              (scriptPath != null && scriptPath.isNotEmpty) ||
              (prompt is String && prompt.trim().isNotEmpty) ||
              (mcpTool is String && mcpTool.trim().isNotEmpty);
      if (!hasTarget) {
        issues.add(ConfigIssue(fatal: false,
          'hooks[$i]',
          'butuh salah satu webhook, script, prompt, atau mcp_tool',
        ));
        continue;
      }
      var timeoutSec = 30;
      final rawTimeout = entry['timeout_sec'];
      if (rawTimeout != null) {
        if (rawTimeout is! int || rawTimeout < 1 || rawTimeout > 120) {
          issues.add(ConfigIssue(fatal: false,
            'hooks[$i].timeout_sec',
            'harus berupa integer antara 1 dan 120',
          ));
          continue;
        }
        timeoutSec = rawTimeout;
      }
      final env = <String, String>{};
      final rawEnv = entry['env'];
      if (rawEnv is YamlMap) {
        for (final e in rawEnv.entries) {
          env['${e.key}'] = '${e.value}';
        }
      } else if (rawEnv != null) {
        issues.add(ConfigIssue(fatal: false,
          'hooks[$i].env',
          'harus berupa mapping string',
        ));
        continue;
      }
      out.add(HookRuleConfig(
        event: event.trim(),
        webhookUrl: (webhook as String?)?.trim(),
        script: scriptPath == null || scriptPath.isEmpty ? null : scriptPath,
        prompt: prompt is String && prompt.trim().isEmpty ? null : prompt as String?,
        mcpTool: mcpTool is String ? mcpTool.trim() : null,
        args: argsRawHook is YamlMap
            ? Map<String, dynamic>.from(argsRawHook)
            : const {},
        timeoutSec: timeoutSec,
        env: env,
      ));
    }
    return out;
  }

  /// Hermes webhook outbound (`agent/webhook_outbound.py`): parser config
  /// Aturan tool hook per-tool (R3, docs/26 §4): daftar mapping di
  /// `tool_hooks:`. Fail-closed: aturan invalid dilompati dengan issue
  /// eksplisit (pola sama dengan `_parseHooks`).
  static List<ToolHookRuleConfig> _parseToolHooks(
    List<ConfigIssue> issues, {
    required YamlMap root,
  }) {
    final raw = root['tool_hooks'];
    if (raw == null) return const [];
    if (raw is! YamlList) {
      issues.add(
          const ConfigIssue(fatal: false, 'tool_hooks', 'harus berupa daftar mapping'));
      return const [];
    }
    final out = <ToolHookRuleConfig>[];
    for (var i = 0; i < raw.length; i++) {
      final entry = raw[i];
      if (entry is! YamlMap) {
        issues.add(
            ConfigIssue(fatal: false, 'tool_hooks[$i]', 'harus berupa mapping'));
        continue;
      }
      final phase = entry['phase'];
      if (phase is! String || (phase.trim() != 'pre' && phase.trim() != 'post')) {
        issues.add(ConfigIssue(fatal: false,
          'tool_hooks[$i].phase',
          "harus 'pre' atau 'post'",
        ));
        continue;
      }
      final tool = entry['tool'];
      if (tool is! String || tool.trim().isEmpty) {
        issues.add(ConfigIssue(fatal: false,
          'tool_hooks[$i].tool',
          'harus nama tool non-kosong atau *',
        ));
        continue;
      }
      final script = entry['script'];
      final scriptPath = script is String ? script.trim() : null;
      if (scriptPath == null ||
          scriptPath.isEmpty ||
          scriptPath.startsWith('/') ||
          scriptPath.startsWith('~') ||
          scriptPath.split('/').contains('..')) {
        issues.add(ConfigIssue(fatal: false,
          'tool_hooks[$i].script',
          'harus path relatif di dalam workspace (tanpa .. atau absolut)',
        ));
        continue;
      }
      var timeoutSec = 30;
      final rawTimeout = entry['timeout_sec'];
      if (rawTimeout != null) {
        if (rawTimeout is! int || rawTimeout < 1 || rawTimeout > 120) {
          issues.add(ConfigIssue(fatal: false,
            'tool_hooks[$i].timeout_sec',
            'harus berupa integer antara 1 dan 120',
          ));
          continue;
        }
        timeoutSec = rawTimeout;
      }
      final env = <String, String>{};
      final rawEnv = entry['env'];
      if (rawEnv is YamlMap) {
        for (final e in rawEnv.entries) {
          env['${e.key}'] = '${e.value}';
        }
      } else if (rawEnv != null) {
        issues.add(ConfigIssue(fatal: false,
          'tool_hooks[$i].env',
          'harus berupa mapping string',
        ));
        continue;
      }
      out.add(ToolHookRuleConfig(
        phase: phase.trim(),
        tool: tool.trim(),
        script: scriptPath,
        timeoutSec: timeoutSec,
        env: env,
      ));
    }
    return out;
  }

  /// `webhooks.outbound` (daftar mapping `url`/`secret`/`events`). Fail-open:
  /// entri invalid dilompati dengan issue eksplisit, tanpa menggagalkan start.
  static List<OutboundWebhookConfig> _parseWebhooks(
    List<ConfigIssue> issues, {
    required YamlMap root,
  }) {
    final sec = root['webhooks'];
    if (sec == null) return const [];
    if (sec is! YamlMap) {
      issues.add(const ConfigIssue(fatal: false, 'webhooks', 'harus berupa mapping'));
      return const [];
    }
    final raw = sec['outbound'];
    if (raw == null) return const [];
    if (raw is! YamlList) {
      issues.add(const ConfigIssue(
        fatal: false,
        'webhooks.outbound',
        'harus berupa daftar mapping',
      ));
      return const [];
    }
    final out = <OutboundWebhookConfig>[];
    for (var i = 0; i < raw.length; i++) {
      final entry = raw[i];
      if (entry is! YamlMap) {
        issues.add(ConfigIssue(
          fatal: false,
          'webhooks.outbound[$i]',
          'harus berupa mapping',
        ));
        continue;
      }
      final url = entry['url'];
      if (url is! String ||
          !(url.trim().startsWith('http://') ||
              url.trim().startsWith('https://'))) {
        issues.add(ConfigIssue(
          fatal: false,
          'webhooks.outbound[$i].url',
          'harus URL http:// atau https://',
        ));
        continue;
      }
      final secret = entry['secret'];
      if (secret != null && secret is! String) {
        issues.add(ConfigIssue(
          fatal: false,
          'webhooks.outbound[$i].secret',
          'harus berupa string',
        ));
        continue;
      }
      final rawEvents = entry['events'];
      final events = <String>[];
      if (rawEvents is YamlList) {
        for (final e in rawEvents) {
          if (e is String && e.trim().isNotEmpty) events.add(e.trim());
        }
      } else if (rawEvents != null) {
        issues.add(ConfigIssue(
          fatal: false,
          'webhooks.outbound[$i].events',
          'harus berupa daftar string',
        ));
        continue;
      }
      out.add(OutboundWebhookConfig(
        url: url.trim(),
        secret: secret is String && secret.trim().isNotEmpty
            ? secret.trim()
            : null,
        events: List.unmodifiable(events),
      ));
    }
    return out;
  }

  /// Parser `deep_solve:` (fase 30, ToT/LATS bounded). Fail-open: scalar
  /// invalid memakai default tanpa menggagalkan start.
  /// Parser `adversarial_twin:` (fase 53 — S12). Fail-open: nilai invalid
  /// memakai default tanpa menggagalkan start.
  static AdversarialTwinCfg _parseAdversarialTwin(YamlMap root) {
    final sec = root['adversarial_twin'];
    if (sec is! YamlMap) return const AdversarialTwinCfg();
    int intVal(Object? v, int def, {int? min, int? max}) {
      if (v is int && (min == null || v >= min) && (max == null || v <= max)) {
        return v;
      }
      return def;
    }
    return AdversarialTwinCfg(
      enabled: sec['enabled'] is bool ? sec['enabled'] as bool : false,
      maxCallsPerDay: intVal(sec['max_calls_per_day'], 10, min: 1, max: 200),
      maxTokensPerCall: intVal(sec['max_tokens_per_call'], 700, min: 64),
      maxDraftChars: intVal(sec['max_draft_chars'], 4000, min: 200),
      divergenceAlertBelow: sec['divergence_alert_below'] is num
          ? (sec['divergence_alert_below'] as num)
              .toDouble()
              .clamp(0.0, 1.0)
          : 0.15,
      autoOnHighRisk: sec['auto_on_high_risk'] == true,
    );
  }

  /// docs/59 — section `autotune:` (default off dua lapis). Fail-closed:
  /// nilai invalid diabaikan (fallback default), tidak pernah throw.
  static AutoTuneCfg _parseAutoTune(YamlMap root) {
    final sec = root['autotune'];
    if (sec is! YamlMap) return const AutoTuneCfg();
    int intVal(Object? v, int def, {int? min, int? max}) {
      if (v is int && (min == null || v >= min) && (max == null || v <= max)) {
        return v;
      }
      return def;
    }
    return AutoTuneCfg(
      enabled: sec['enabled'] == true,
      teamReplan: sec['team_replan'] == true,
      teamMailbox: sec['team_mailbox'] == true,
      teamNested: sec['team_nested'] == true,
      teamVerifyConcurrent: sec['team_verify_concurrent'] == true,
      planExecute: sec['plan_execute'] == true,
      teamLedger: sec['team_ledger'] == true,
      maxActivationsPerSession:
          intVal(sec['max_activations_per_session'], 8, min: 1, max: 64),
      cooldownSec: intVal(sec['cooldown_sec'], 300, min: 0, max: 86400),
      teamReplanMaxElevated:
          intVal(sec['team_replan_max_elevated'], 1, min: 1, max: 2),
    );
  }

  /// docs/60 — section `autonomy:` (default off). Fail-closed: profile
  /// selain 'autopilot' dianggap off; nilai invalid diabaikan (fallback
  /// default), tidak pernah throw.
  static AutonomyCfg _parseAutonomy(YamlMap root) {
    final sec = root['autonomy'];
    if (sec is! YamlMap) return const AutonomyCfg();
    int intVal(Object? v, int def, {int? min, int? max}) {
      if (v is int && (min == null || v >= min) && (max == null || v <= max)) {
        return v;
      }
      return def;
    }
    return AutonomyCfg(
      profile: sec['profile'] == 'autopilot' ? 'autopilot' : 'off',
      godmode: sec['godmode'] == true,
      reportChannel:
          sec['report_channel'] is String ? sec['report_channel'] as String : '',
      maxMissionsPerCycle:
          intVal(sec['max_missions_per_cycle'], 2, min: 1, max: 5),
      toolMakerPerDay: intVal(sec['tool_maker_per_day'], 6, min: 1, max: 20),
      teamReplanMax: intVal(sec['team_replan_max'], 2, min: 1, max: 2),
    );
  }

  /// Fase 55 — section `voice:` (default OFF). Fail-closed: nilai non-string
  /// diabaikan; template argv dibatasi 32 elemen (konsisten cap args MCP).
  static MetaCfg _parseMeta(YamlMap root) {
    final sec = root['meta'];
    if (sec is! YamlMap) return const MetaCfg();
    String str(Object? v) => v is String ? v.trim() : '';
    return MetaCfg(
      catalogTokenRef: str(sec['catalog_token']),
      catalogBaseUrl: str(sec['catalog_base_url']).isNotEmpty
          ? str(sec['catalog_base_url'])
          : 'https://graph.facebook.com',
      catalogVersion: str(sec['catalog_version']).isNotEmpty
          ? str(sec['catalog_version'])
          : 'v23.0',
      catalogId: str(sec['catalog_id']),
      merchantSettingsId: str(sec['merchant_settings_id']),
    );
  }

  static VoiceCfg _parseVoice(YamlMap root) {
    final sec = root['voice'];
    if (sec is! YamlMap) return const VoiceCfg();
    String str(Object? v) => v is String ? v.trim() : '';
    final template = <String>[];
    final rawTemplate = sec['command_template'];
    if (rawTemplate is List) {
      for (final item in rawTemplate) {
        if (item is String && item.trim().isNotEmpty) {
          template.add(item.trim());
        }
        if (template.length >= 32) break;
      }
    }
    return VoiceCfg(
      ttsProvider: str(sec['tts_provider']),
      ttsBaseUrl: str(sec['tts_base_url']),
      ttsApiKeyRef: str(sec['tts_api_key']),
      defaultVoice: str(sec['default_voice']),
      defaultModel: str(sec['default_model']),
      commandTemplate: template,
      sttProvider: str(sec['stt_provider']),
      sttBaseUrl: str(sec['stt_base_url']),
      sttApiKeyRef: str(sec['stt_api_key']),
      sttModel: str(sec['stt_model']) == '' ? 'whisper-1' : str(sec['stt_model']),
      replyVoice:
          sec['reply_voice'] is! bool ? false : (sec['reply_voice'] as bool),
      replyVoiceMaxChars: () {
        final v = sec['reply_voice_max_chars'];
        final n = v is int ? v : (int.tryParse('$v') ?? 1000);
        return n < 200 ? 200 : (n > 4096 ? 4096 : n);
      }(),
    );
  }

  static DeepSolveCfg _parseDeepSolve(YamlMap root) {
    final sec = root['deep_solve'];
    if (sec is! YamlMap) return const DeepSolveCfg();
    bool boolVal(Object? v, bool def) => v is bool ? v : def;
    int intVal(Object? v, int def, {int? min, int? max}) {
      if (v is int && (min == null || v >= min) && (max == null || v <= max)) {
        return v;
      }
      return def;
    }
    return DeepSolveCfg(
      enabled: boolVal(sec['enabled'], false),
      branching: intVal(sec['branching'], 2, min: 1, max: 4),
      depth: intVal(sec['depth'], 2, min: 1, max: 3),
      maxLlmCalls: intVal(sec['max_llm_calls'], 8, min: 1, max: 64),
      maxTokensPerCall: intVal(sec['max_tokens_per_call'], 800, min: 64),
      maxWallClockSec: intVal(sec['max_wall_clock_sec'], 120, min: 5),
    );
  }

  /// Parser `task_classifier:` (fase 31, audit §7.2). Fail-open: nilai
  /// scalar/list invalid memakai default tanpa menggagalkan start.
  static TaskClassifierCfg _parseTaskClassifier(YamlMap root) {
    final sec = root['task_classifier'];
    if (sec is! YamlMap) return const TaskClassifierCfg();
    String listForKey(String yamlKey) {
      final v = sec[yamlKey];
      if (v is! YamlList) return '';
      return v
          .map((e) => '$e'.trim().toLowerCase())
          .where((s) => s.isNotEmpty)
          .join('\u0000');
    }
    Map<String, List<String>> extras() {
      final out = <String, List<String>>{};
      const pairs = {
        'coding': 'coding_keywords',
        'research': 'research_keywords',
        'knowledge': 'knowledge_keywords',
        'plan': 'plan_keywords',
        'deep': 'deep_keywords',
        'tool': 'tool_keywords',
      };
      for (final entry in pairs.entries) {
        final raw = listForKey(entry.value);
        if (raw.isNotEmpty) {
          out[entry.key] = raw.split('\u0000').toList();
        }
      }
      return out;
    }
    final fastMax = sec['fast_max_chars'];
    return TaskClassifierCfg(
      enabled: sec['enabled'] is bool ? sec['enabled'] as bool : true,
      fastMaxChars: fastMax is int && fastMax >= 0 ? fastMax : 200,
      extraKeywords: extras(),
    );
  }

  /// Parser `routine:` (fase 38, Grok-style routines). Fail-open: scalar
  /// invalid memakai default tanpa menggagalkan start.
  static RoutineCfg _parseRoutine(YamlMap root) {
    final sec = root['routine'];
    if (sec is! YamlMap) return const RoutineCfg();
    final steps = sec['max_steps'];
    final chars = sec['max_args_chars'];
    return RoutineCfg(
      enabled: sec['enabled'] is bool ? sec['enabled'] as bool : false,
      maxSteps: steps is int && steps >= 1 && steps <= 256 ? steps : 64,
      maxArgsChars: chars is int && chars >= 64 ? chars : 2000,
    );
  }

  /// Parser `authorization_memory:` (fase 39, smart approvals). Fail-open.
  static AuthorizationMemoryCfg _parseAuthorizationMemory(YamlMap root) {
    final sec = root['authorization_memory'];
    if (sec is! YamlMap) return const AuthorizationMemoryCfg();
    final ttl = sec['ttl_minutes'];
    final max = sec['max_entries'];
    final never = sec['never_cache_tools'];
    final neverTools = <String>[];
    if (never is List) {
      for (final item in never) {
        if (item is String && item.trim().isNotEmpty) {
          neverTools.add(item.trim());
        }
      }
    }
    return AuthorizationMemoryCfg(
      enabled: sec['enabled'] is bool ? sec['enabled'] as bool : false,
      ttlMinutes: ttl is int && ttl >= 5 && ttl <= 10080 ? ttl : 60,
      maxEntries: max is int && max >= 1 && max <= 2000 ? max : 256,
      neverCacheTools: neverTools,
    );
  }

  /// Parser `review_learnings:` (fase 40, review learnings queue). Fail-open.
  static ReviewLearningsCfg _parseReviewLearnings(YamlMap root) {
    final sec = root['review_learnings'];
    if (sec is! YamlMap) return const ReviewLearningsCfg();
    final proposals = sec['max_proposals'];
    final learnings = sec['max_learnings_per_bot'];
    return ReviewLearningsCfg(
      enabled: sec['enabled'] is bool ? sec['enabled'] as bool : false,
      maxProposals:
          proposals is int && proposals >= 1 && proposals <= 1000
              ? proposals
              : 200,
      maxLearningsPerBot: learnings is int &&
              learnings >= 1 &&
              learnings <= 256
          ? learnings
          : 64,
    );
  }

  /// Parser `proactive_checkins:` (fase 44). Fail-open.
  static ProactiveCheckinCfg _parseProactiveCheckins(YamlMap root) {
    final sec = root['proactive_checkins'];
    if (sec is! YamlMap) return const ProactiveCheckinCfg();
    final idle = sec['idle_minutes'];
    final perDay = sec['max_per_session_per_day'];
    final perTick = sec['max_sessions_per_tick'];
    return ProactiveCheckinCfg(
      enabled: sec['enabled'] is bool ? sec['enabled'] as bool : false,
      idleMinutes: idle is int && idle >= 1 && idle <= 10080 ? idle : 30,
      maxPerSessionPerDay:
          perDay is int && perDay >= 1 && perDay <= 20 ? perDay : 2,
      maxSessionsPerTick:
          perTick is int && perTick >= 1 && perTick <= 100 ? perTick : 10,
    );
  }

  /// Parser `tool_package:` (fase 45). Fail-open.
  static ToolPackageCfg _parseToolPackage(YamlMap root) {
    final sec = root['tool_package'];
    if (sec is! YamlMap) return const ToolPackageCfg();
    final max = sec['max_tools'];
    return ToolPackageCfg(
      enabled: sec['enabled'] is bool ? sec['enabled'] as bool : false,
      maxTools: max is int && max >= 1 && max <= 128 ? max : 32,
    );
  }

  /// Parser `critic:` (fase 46). Fail-open.
  static CriticCfg _parseCritic(YamlMap root) {
    final sec = root['critic'];
    if (sec is! YamlMap) return const CriticCfg();
    final mode = '${sec['mode'] ?? ''}'.trim();
    return CriticCfg(
      enabled: sec['enabled'] is bool ? sec['enabled'] as bool : false,
      mode: mode == 'llm' ? 'llm' : 'deterministic',
    );
  }

  /// Parser `swe:` (fase 49). Fail-open.
  static SweCfg _parseSwe(YamlMap root) {
    final sec = root['swe'];
    if (sec is! YamlMap) return const SweCfg();
    final iters = sec['max_iterations'];
    return SweCfg(
      enabled: sec['enabled'] is bool ? sec['enabled'] as bool : false,
      maxIterations: iters is int && iters >= 1 && iters <= 8 ? iters : 3,
    );
  }

  /// Parser `training_data:` (docs/20 §6). Fail-open.
  static TrainingDataCfg _parseTrainingData(YamlMap root) {
    final sec = root['training_data'];
    if (sec is! YamlMap) return const TrainingDataCfg();
    final mq = sec['min_quality'];
    final fmt = '${sec['format'] ?? ''}'.trim();
    return TrainingDataCfg(
      enabled: sec['enabled'] is bool ? sec['enabled'] as bool : false,
      minQuality: mq is int && mq >= 0 && mq <= 100 ? mq : 55,
      includeFailures: sec['include_failures'] is bool
          ? sec['include_failures'] as bool
          : false,
      format:
          fmt == 'sharegpt' || fmt == 'dpo' || fmt == 'text' ? fmt : 'messages',
    );
  }

  /// Parser `graph_rag:` (fase 34, GraphRAG-lite). Fail-open.
  static GraphRagCfg _parseGraphRag(YamlMap root) {
    final sec = root['graph_rag'];
    if (sec is! YamlMap) return const GraphRagCfg();
    final hops = sec['max_hops'];
    final maxNotes = sec['max_notes'];
    final vaultDir = sec['vault_dir'];
    return GraphRagCfg(
      enabled: sec['enabled'] is bool ? sec['enabled'] as bool : false,
      vaultDir: vaultDir is String && vaultDir.trim().isNotEmpty
          ? vaultDir.trim()
          : '',
      maxHops: hops is int && hops >= 1 && hops <= 4 ? hops : 2,
      maxNotes: maxNotes is int && maxNotes >= 1 ? maxNotes : 500,
    );
  }

  /// Parser `tool_maker:` (fase 37, LATM). Fail-open: scalar invalid
  /// memakai default (enabled) tanpa menggagalkan start.
  static ToolMakerCfg _parseToolMaker(YamlMap root) {
    final sec = root['tool_maker'];
    if (sec is! YamlMap) return const ToolMakerCfg();
    final tests = sec['max_tests'];
    final parts = sec['max_command_parts'];
    final missed = sec['auto_missed_threshold'];
    final errors = sec['auto_error_threshold'];
    final cooldown = sec['auto_cooldown_minutes'];
    final perDay = sec['auto_max_per_day'];
    return ToolMakerCfg(
      enabled: sec['enabled'] is bool ? sec['enabled'] as bool : true,
      maxTests: tests is int && tests >= 1 && tests <= 16 ? tests : 8,
      maxCommandParts:
          parts is int && parts >= 2 && parts <= 32 ? parts : 12,
      autoEnabled:
          sec['auto_enabled'] is bool ? sec['auto_enabled'] as bool : false,
      autoMissedThreshold:
          missed is int && missed >= 2 && missed <= 20 ? missed : 3,
      autoErrorThreshold:
          errors is int && errors >= 2 && errors <= 50 ? errors : 5,
      autoCooldownMinutes: cooldown is int &&
              cooldown >= 1 &&
              cooldown <= 60 * 24 * 7
          ? cooldown
          : 360,
      autoMaxPerDay:
          perDay is int && perDay >= 1 && perDay <= 20 ? perDay : 2,
      cacheEnabled:
          sec['cache_enabled'] is bool ? sec['cache_enabled'] as bool : true,
    );
  }

  /// Parser `prompt_evolution:` (fase 50, GEPA-style). Fail-open: scalar
  /// invalid memakai default tanpa menggagalkan start.
  static PromptEvolutionCfg _parsePromptEvolution(YamlMap root) {
    final sec = root['prompt_evolution'];
    if (sec is! YamlMap) return const PromptEvolutionCfg();
    final repeats = sec['repeats'];
    final maxTasks = sec['max_tasks'];
    final minImp = sec['min_improvement'];
    final maxChars = sec['max_guideline_chars'];
    final maxLedger = sec['max_ledger_entries'];
    return PromptEvolutionCfg(
      enabled: sec['enabled'] is bool ? sec['enabled'] as bool : false,
      repeats: repeats is int && repeats >= 1 && repeats <= 5 ? repeats : 2,
      maxTasks:
          maxTasks is int && maxTasks >= 1 && maxTasks <= 100 ? maxTasks : 12,
      minImprovement:
          minImp is num && minImp >= 0 && minImp <= 0.5
              ? minImp.toDouble()
              : 0.05,
      maxGuidelineChars:
          maxChars is int && maxChars >= 100 && maxChars <= 8000
              ? maxChars
              : 1200,
      maxLedgerEntries:
          maxLedger is int && maxLedger >= 5 && maxLedger <= 500
              ? maxLedger
              : 50,
    );
  }

  /// Parser `group_chat:` (fase 35, AutoGen-style). Fail-open: scalar
  /// invalid memakai default tanpa menggagalkan start.
  static GroupChatCfg _parseGroupChat(YamlMap root) {
    final sec = root['group_chat'];
    if (sec is! YamlMap) return const GroupChatCfg();
    final rounds = sec['max_rounds'];
    final chars = sec['max_chars_per_message'];
    final transcript = sec['max_transcript_messages'];
    final agents = sec['max_agents'];
    final selection = sec['speaker_selection'];
    return GroupChatCfg(
      enabled: sec['enabled'] is bool ? sec['enabled'] as bool : false,
      maxRounds: rounds is int && rounds >= 1 && rounds <= 24 ? rounds : 8,
      maxCharsPerMessage:
          chars is int && chars >= 200 ? chars : 4000,
      maxTranscriptMessages:
          transcript is int && transcript >= 2 ? transcript : 20,
      speakerSelection: selection == 'auto' ? 'auto' : 'round_robin',
      maxAgents: agents is int && agents >= 2 && agents <= 12 ? agents : 8,
    );
  }

  /// Parser config `rag` (audit 2026-11-28 §8.2). Fail-open: nilai scalar
  /// invalid memakai default tanpa menggagalkan start.
  static RagConfig _parseRag(YamlMap root) {
    final sec = root['rag'];
    if (sec is! YamlMap) return const RagConfig();
    bool boolVal(Object? v, bool def) => v is bool ? v : def;
    int intVal(Object? v, int def, {int? min}) {
      if (v is int && (min == null || v >= min)) return v;
      return def;
    }
    final rawCoverage = sec['evidence_gate_min_coverage'];
    final coverage = rawCoverage is num &&
            rawCoverage >= 0 &&
            rawCoverage <= 1
        ? rawCoverage.toDouble()
        : 0.25;
    return RagConfig(
      evidenceGate: boolVal(sec['evidence_gate'], true),
      evidenceGateMinCoverage: coverage,
      evidenceGateMaxQueryChars:
          intVal(sec['evidence_gate_max_query_chars'], 1000, min: 1),
      contextCompression: boolVal(sec['context_compression'], false),
      contextCompressionRatio: () {
        final raw = sec['context_compression_ratio'];
        if (raw is num && raw > 0 && raw <= 1) return raw.toDouble();
        return 0.6;
      }(),
    );
  }

  /// Hermes background review: parser config `review` (mapping opsional).
  /// Fail-open: nilai invalid dipakai default tanpa menggagalkan start.
  static ReviewConfig _parseReview(YamlMap root) {
    final sec = root['review'];
    if (sec is! YamlMap) return const ReviewConfig();
    bool boolVal(Object? v, bool def) => v is bool ? v : def;
    int intVal(Object? v, int def, {int? min}) {
      if (v is int && (min == null || v >= min)) return v;
      return def;
    }
    return ReviewConfig(
      enabled: boolVal(sec['enabled'], true),
      idleDelaySec:
          intVal(sec['idle_delay_sec'], 5, min: 0),
      cooldownSec:
          intVal(sec['cooldown_sec'], 300, min: 0),
      minMessages:
          intVal(sec['min_messages'], 4, min: 0),
      maxTranscriptChars:
          intVal(sec['max_transcript_chars'], 12000, min: 200),
    );
  }

  /// Parser `mission_autopilot:` (F18). Validasi non-fatal: nilai scalar
  /// invalid memakai default.
  static MissionAutopilotConfig _parseMissionAutopilot(
    YamlMap root,
    List<ConfigIssue> issues,
  ) {
    final sec = root['mission_autopilot'];
    if (sec == null) return const MissionAutopilotConfig();
    if (sec is! YamlMap) {
      issues.add(const ConfigIssue(
        'mission_autopilot',
        'harus berupa mapping',
        fatal: false,
      ));
      return const MissionAutopilotConfig();
    }
    bool boolVal(Object? v, bool def) => v is bool ? v : def;
    int intVal(Object? v, int def) => v is int ? v : def;
    return MissionAutopilotConfig(
      enabled: boolVal(sec['enabled'], false),
      intervalSec: intVal(sec['interval_sec'], 1800),
      maxMissionsPerCycle: intVal(sec['max_missions_per_cycle'], 1),
      scanFirst: boolVal(sec['scan_first'], true),
    );
  }

  /// Parser `mission_retention:` (F19). Validasi non-fatal: nilai scalar
  /// invalid memakai default (pola `_parseMissionAutopilot`).
  static MissionRetentionCfg _parseMissionRetention(
    YamlMap root,
    List<ConfigIssue> issues,
  ) {
    final sec = root['mission_retention'];
    if (sec == null) return const MissionRetentionCfg();
    if (sec is! YamlMap) {
      issues.add(const ConfigIssue(
        'mission_retention',
        'harus berupa mapping',
        fatal: false,
      ));
      return const MissionRetentionCfg();
    }
    bool boolVal(Object? v, bool def) => v is bool ? v : def;
    int intVal(Object? v, int def) => v is int ? v : def;
    return MissionRetentionCfg(
      enabled: boolVal(sec['enabled'], true),
      maxFollowupsPerSource: intVal(sec['max_followups_per_source'], 3),
      cooldownSec: intVal(sec['cooldown_sec'], 0),
    );
  }

  /// Parser `idle_compaction:` (Hermes `170d9637`). Validasi non-fatal:
  /// nilai scalar invalid memakai default; override channel non-int/np
  /// dilompati dengan issue `fatal: false`.
  static IdleCompactionConfig _parseIdleCompaction(
    YamlMap root,
    List<ConfigIssue> issues,
  ) {
    final sec = root['idle_compaction'];
    if (sec == null) return const IdleCompactionConfig();
    if (sec is! YamlMap) {
      issues.add(const ConfigIssue(
        'idle_compaction',
        'harus berupa mapping',
        fatal: false,
      ));
      return const IdleCompactionConfig();
    }
    bool boolVal(Object? v, bool def) => v is bool ? v : def;
    int intVal(Object? v, int def) => v is int ? v : def;
    final overrides = <String, int>{};
    final rawOverrides = sec['channel_overrides'];
    if (rawOverrides != null) {
      if (rawOverrides is Map) {
        for (final e in rawOverrides.entries) {
          final channel = '${e.key}'.trim();
          if (channel.isEmpty) continue;
          final v = e.value;
          if (v is int && v >= 0) {
            overrides[channel] = v;
          } else {
            issues.add(ConfigIssue(
              'idle_compaction.channel_overrides.$channel',
              'harus integer >= 0 (detik; 0 = off)',
              fatal: false,
            ));
          }
        }
      } else {
        issues.add(const ConfigIssue(
          'idle_compaction.channel_overrides',
          'harus berupa mapping channel -> detik',
          fatal: false,
        ));
      }
    }
    return IdleCompactionConfig(
      enabled: boolVal(sec['enabled'], false),
      afterSec: intVal(sec['after_sec'], 3600),
      tickSec: intVal(sec['tick_sec'], 60),
      minMessages: intVal(sec['min_messages'], 8),
      minTokens: intVal(sec['min_tokens'], 1000),
      channelOverrides: Map.unmodifiable(overrides),
    );
  }

  static List<ExternalMemoryProviderConfig> _parseMemoryProviders(
    YamlMap sec,
    List<ConfigIssue> issues,
  ) {
    final raw = sec['external_providers'];
    if (raw == null) return const [];
    if (raw is! YamlList) {
      issues.add(const ConfigIssue(
        'memory.external_providers',
        'harus berupa daftar mapping',
      ));
      return const [];
    }
    final out = <ExternalMemoryProviderConfig>[];
    for (var i = 0; i < raw.length; i++) {
      final entry = raw[i];
      if (entry is! YamlMap) {
        issues.add(ConfigIssue(
          'memory.external_providers[$i]',
          'harus berupa mapping',
        ));
        continue;
      }
      final kindValue = entry['kind'];
      final kind = kindValue is String && kindValue.trim().isNotEmpty
          ? kindValue.trim()
          : 'http';
      if (!const {
        'http',
        'mem0',
        'honcho',
        'supermemory',
        'hindsight',
        'chroma',
        'qdrant',
      }.contains(kind)) {
        issues.add(ConfigIssue(
          'memory.external_providers[$i].kind',
          'harus salah satu dari: http, mem0, honcho, supermemory, hindsight, chroma, qdrant',
        ));
        continue;
      }
      final baseUrl = entry['base_url'];
      // best-effort: mem0/honcho/supermemory punya default hosted; chroma
      // dan qdrant self-hosted saja sehingga base_url wajib.
      final needsBaseUrl =
          kind == 'http' || kind == 'hindsight' || kind == 'chroma' ||
              kind == 'qdrant';
      final hasBaseUrl = baseUrl is String && baseUrl.trim().isNotEmpty;
      if (needsBaseUrl && !hasBaseUrl) {
        issues.add(ConfigIssue(
          'memory.external_providers[$i].base_url',
          needsBaseUrl && kind != 'chroma' && kind != 'qdrant'
              ? 'harus berupa string yang tidak kosong'
              : 'harus berupa string (chroma/qdrant self-hosted, tanpa default)',
        ));
        continue;
      }
      final nameValue = entry['name'];
      if (nameValue != null && nameValue is! String) {
        issues.add(ConfigIssue(
          'memory.external_providers[$i].name',
          'harus berupa string',
        ));
      }
      // best-effort: untuk chroma/qdrant, name berarti nama collection —
      // wajib ada supaya tidak menulis ke collection yang salah (fail-closed).
      if ((kind == 'chroma' || kind == 'qdrant') &&
          !(nameValue is String && nameValue.trim().isNotEmpty)) {
        issues.add(ConfigIssue(
          'memory.external_providers[$i].name',
          'wajib untuk kind $kind (nama collection tujuan)',
        ));
        continue;
      }
      // best-effort: qdrant butuh vektor — wajib ada embedder aktif
      // (`memory.embed.enabled: true`); tanpa itu provider tidak bisa
      // bekerja dan lebih jujur ditolak saat parse (fail-closed).
      if (kind == 'qdrant') {
        final embed = sec['embed'];
        final embedEnabled = embed is YamlMap && embed['enabled'] == true;
        if (!embedEnabled) {
          issues.add(ConfigIssue(
            'memory.external_providers[$i].kind',
            "kind qdrant membutuhkan memory.embed.enabled: true (provider "
                "butuh vektor embedding)",
          ));
          continue;
        }
      }
      final keyValue = entry['api_key'];
      if (keyValue != null && keyValue is! String) {
        issues.add(ConfigIssue(
          'memory.external_providers[$i].api_key',
          'harus berupa string',
        ));
      }
      if (keyValue is String &&
          keyValue.isNotEmpty &&
          !keyValue.startsWith('env:')) {
        issues.add(ConfigIssue(
          'memory.external_providers[$i].api_key',
          "gunakan SecretRef 'env:NAMA_VAR', jangan menulis secret di file",
        ));
      }
      out.add(ExternalMemoryProviderConfig(
        baseUrl: hasBaseUrl ? baseUrl.trim() : '',
        kind: kind,
        name: nameValue is String && nameValue.trim().isNotEmpty
            ? nameValue.trim()
            : null,
        apiKeyRef: keyValue is String && keyValue.startsWith('env:')
            ? keyValue
            : null,
      ));
    }
    return out;
  }

  /// Generates the canonical onboarding configuration consumed by [parse].
  /// Only the documented first-run providers are accepted to avoid silently
  /// generating a config that cannot be constructed by ProviderFactory.
  static String setupYaml({
    String provider = 'mock',
    String workspace = '.',
  }) {
    final providerId = switch (provider) {
      'mock' => 'mock',
      'ollama' || 'ollama_native' => 'ollama_local',
      _ => throw ArgumentError.value(
          provider,
          'provider',
          'pilih mock atau ollama',
        ),
    };
    if (workspace.trim().isEmpty) {
      throw ArgumentError.value(workspace, 'workspace', 'tidak boleh kosong');
    }
    final selectedType = providerId == 'mock' ? 'mock' : 'ollama_native';
    String quote(String value) =>
        '"${value.replaceAll('\\', '\\\\').replaceAll('"', '\\"').replaceAll('\r', '\\r').replaceAll('\n', '\\n').replaceAll('\t', '\\t')}"';

    return '''
# Generated by `tiko setup`; schema is validated by TikoConfig.
profile: default
workspace: ${quote(workspace)}
logs_dir: "logs"
agent:
  max_iterations: 12
  max_tokens_per_task: 60000
  max_wall_clock_sec: 300
  max_tool_calls: 30
providers:
  default_chat: $providerId
  tiers: {}
  chat:
    mock:
      type: mock
      enabled: ${selectedType == 'mock'}
    ollama_local:
      type: ollama_native
      base_url: "http://127.0.0.1:11434"
      model: "qwen2.5:3b"
      enabled: ${selectedType == 'ollama_native'}
security:
  mode: ask
  shell_allowlist: ["ls", "pwd", "echo", "git status"]
  require_confirm: ["write_file", "patch_file", "shell", "http_request"]
storage:
  data_dir: "data"
  db_path: "data/agent.db"
api:
  port: 8787
search:
  searxng_base_url: "http://127.0.0.1:8080"
http:
  domain_allowlist: []
a2ui:
  open_url_allow: []
mcp:
  servers: []
skills:
  auto_install_deps: false
decision:
  enabled: false
  base_url: "https://api.typesafe.ai"
  model: "jev-latest"
  llm_fallback: false
memory:
  embed:
    enabled: false
    base_url: "http://127.0.0.1:11434"
    model: "nomic-embed-text"
'''.trimLeft();
  }

  static (TikoConfig, List<ConfigIssue>) load(String path, {String? preset}) {
    final f = File(path);
    if (!f.existsSync()) {
      final (defaults, _) = parse('');
      return (
        defaults,
        [ConfigIssue(path, 'file config tidak ditemukan, memakai default', fatal: false)],
      );
    }
    // R5 config migrations (docs/26 §6): migrasikan skema lama ke versi
    // terkini sebelum parse; config lebih baru dari runtime ditolak
    // fail-closed (tidak pernah menebak arti field yang belum dikenal).
    try {
      final applied = migrateConfigFile(path);
      if (applied.isNotEmpty) {
        final issues = <ConfigIssue>[
          for (final m in applied)
            ConfigIssue(path, 'migrasi skema diterapkan: $m', fatal: false),
        ];
        final (cfg, parsed) = parse(f.readAsStringSync(), preset: preset);
        return (cfg, [...issues, ...parsed]);
      }
    } on StateError catch (e) {
      final (defaults, _) = parse('');
      return (defaults, [ConfigIssue(path, e.message, fatal: true)]);
    }
    return parse(f.readAsStringSync(), preset: preset);
  }

  /// Resolves `env:NAME` to the environment value; returns null when unset.
  static String? resolveSecretRef(String? ref, {Map<String, String>? env}) {
    if (ref == null || !ref.startsWith('env:')) return null;
    final v = (env ?? Platform.environment)[ref.substring(4)];
    return (v == null || v.isEmpty) ? null : v;
  }

  /// C2 (docs/40) — parse `sandbox.network_proxy` (URL proxy atau `env:REF`);
  /// kosong = perilaku lama (`--network none`). Prefix wajib http://,
  /// https://, atau socks5:// (issue non-fatal bila tidak valid).
  static String _parseSandboxNetworkProxy(
    YamlMap root,
    List<ConfigIssue> issues,
  ) {
    if (root['sandbox'] is! YamlMap) return '';
    final raw = (root['sandbox'] as YamlMap)['network_proxy'];
    if (raw == null) return '';
    if (raw is! String || raw.trim().isEmpty) {
      issues.add(
        const ConfigIssue(
          'sandbox.network_proxy',
          'harus string URL proxy',
          fatal: false,
        ),
      );
      return '';
    }
    var proxy = raw.trim();
    if (proxy.startsWith('env:')) {
      final resolved = resolveSecretRef(proxy);
      if (resolved == null) {
        issues.add(
          ConfigIssue(
            'sandbox.network_proxy',
            'env ref "$proxy" tidak ter-set di environment — proxy diabaikan',
            fatal: false,
          ),
        );
        return '';
      }
      proxy = resolved;
    }
    if (!proxy.startsWith('http://') &&
        !proxy.startsWith('https://') &&
        !proxy.startsWith('socks5://')) {
      issues.add(
        const ConfigIssue(
          'sandbox.network_proxy',
          'harus http://, https://, atau socks5://',
          fatal: false,
        ),
      );
      return '';
    }
    return proxy;
  }
}
