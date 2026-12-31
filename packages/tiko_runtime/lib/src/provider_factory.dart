import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';



import 'tiko_config.dart';

/// Builds runtime providers from `providers.chat.*` (PRD P0: provider factory
/// from config, so `providers.default_chat` really selects the runtime model).
///
/// Hermes-parity provider layer:
/// - `type` may be a built-in type or a [providerPresets] id (e.g. `deepseek`).
/// - Extended fields: credential pools (`api_keys`), OAuth device flow,
///   per-provider/model timeouts, context-length metadata, model discovery.
class ProviderFactory {
  ProviderFactory({Map<String, String>? env}) : _env = env;
  final Map<String, String>? _env;

  /// Shared cross-session prompt prefix cache; consulted by the Anthropic
  /// and OpenAI-compatible adapters to attach cache markers/hints.
  final PromptCacheManager promptCache = PromptCacheManager();

  /// Hermes `rate_limit_tracker`: tracker bersama lintas provider — header
  /// `x-ratelimit-*` dari setiap respons HTTP dicatat di sini untuk /usage.
  final RateLimitTracker rateLimitTracker = RateLimitTracker();

  String? _secret(String? ref) => TikoConfig.resolveSecretRef(ref, env: _env);

  CredentialPool? _pool(ProviderConfig c) {
    final keys = <String>[
      if (_secret(c.apiKeyRef) != null) _secret(c.apiKeyRef)!,
      for (final ref in c.apiKeyRefs)
        if (_secret(ref) != null) _secret(ref)!,
    ];
    if (keys.length < 2) return null;
    return CredentialPool(keys);
  }

  OAuthDeviceFlow? _oauth(ProviderConfig c) {
    if (c.oauthDeviceUrl == null ||
        c.oauthTokenUrl == null ||
        c.oauthClientId == null) {
      return null;
    }
    return OAuthDeviceFlow(
      OAuthDeviceConfig(
        clientId: c.oauthClientId!,
        deviceAuthUrl: c.oauthDeviceUrl!,
        tokenUrl: c.oauthTokenUrl!,
        scopes: c.oauthScopes,
        tokenCachePath: c.oauthTokenCache,
      ),
    );
  }

  Duration? _timeout(ProviderConfig c) =>
      c.requestTimeoutSec != null && c.requestTimeoutSec! > 0
          ? Duration(seconds: c.requestTimeoutSec!)
          : null;

  /// Idle timeout streaming (`stream_idle_timeout_sec`); null = default
  /// provider (3 menit).
  Duration? _idleTimeout(ProviderConfig c) =>
      c.streamIdleTimeoutSec != null && c.streamIdleTimeoutSec! > 0
          ? Duration(seconds: c.streamIdleTimeoutSec!)
          : null;

  /// Hint khusus OpenAI hanya dipasang bila diaktifkan eksplisit lewat
  /// config `openai_hints: true` — default off supaya backend strict
  /// (Gemini OpenAI-compat, dsb.) tidak menolak field asing dengan HTTP 400.
  PromptCacheManager? _cacheHint(ProviderConfig c) =>
      c.openAiHints ? promptCache : null;

  /// Capability default per transport, dioverride config `tool_calling` /
  /// `vision` (null = auto). Klaim jujur: `llamacpp` (llama-server tanpa
  /// --jinja) default tanpa tool; vision hanya transport yang benar-benar
  /// memetakan blok gambar di adapter Tiko (Bedrock adapter belum).
  Capabilities _capabilities(
    ProviderConfig c,
    ProviderPreset? preset, {
    bool streaming = true,
    String effectiveType = '',
  }) =>
      Capabilities(
        toolCalling: c.toolCalling ?? (effectiveType != 'llamacpp'),
        vision: c.vision ?? _defaultVision(effectiveType),
        streaming: streaming,
        maxContext: c.contextLength ?? preset?.contextLength ?? 32768,
      );

  bool _defaultVision(String effectiveType) => switch (effectiveType) {
        'openai_responses' ||
        'responses' ||
        'azure' ||
        'anthropic' ||
        'gemini' =>
          true,
        _ => false,
      };

  LlmProvider build(ProviderConfig c) {
    final provider = _build(c);
    if (c.toolCalling == null && c.vision == null) return provider;
    final capabilities = Capabilities(
      toolCalling: c.toolCalling ?? provider.capabilities.toolCalling,
      vision: c.vision ?? provider.capabilities.vision,
      logprobs: provider.capabilities.logprobs,
      streaming: provider.capabilities.streaming,
      jsonSchemaOutput: provider.capabilities.jsonSchemaOutput,
      maxContext: c.contextLength ?? provider.capabilities.maxContext,
    );
    if (provider is ModelDiscovery) {
      return _ConfiguredModelDiscoveryProvider(provider, capabilities);
    }
    return _ConfiguredProvider(provider, capabilities);
  }

  LlmProvider _build(ProviderConfig c) {
    final preset = findProviderPreset(c.type);
    final rawType = preset?.transport ?? c.type;
    final effectiveType = switch (rawType) {
      'openai_responses' => 'responses',
      'azure_openai' => 'azure',
      'chat_completions' => 'openai_compat',
      'anthropic_messages' => 'anthropic',
      final t => t,
    };
    final oauth = _oauth(c);
    final pool = _pool(c);
    final timeout = _timeout(c);
    final baseUrl = c.baseUrl ?? preset?.baseUrl;
    final model = c.model ?? preset?.defaultModel;

    switch (effectiveType) {
      case 'mock':
        return MockLlmProvider(scenario: _mockScenario(c.scenario));
      case 'llama_cpp':
        // F22 (P2): inferensi lokal via FFI libllama — fail-closed: tanpa
        // model_path atau tanpa library, konfigurasi ditolak dengan pesan
        // jelas (pola sama dengan case 'bedrock').
        final modelPath = c.modelPath ?? c.baseUrl;
        if (modelPath == null || modelPath.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (llama_cpp) butuh model_path (file .gguf)",
          );
        }
        final llama = LlamaCppProvider.tryCreate(
          id: c.id,
          modelPath: modelPath,
          contextTokens: c.contextLength ?? 0,
          promptFormat: c.promptFormat,
        );
        if (llama == null) {
          throw ArgumentError(
            "provider '${c.id}' (llama_cpp): libllama.so tidak ditemukan — "
            'instal llama.cpp atau set TIKO_LLAMA_PATH ke path library',
          );
        }
        return llama;
      case 'openai_compat':
        return OpenAiCompatProvider(
          id: c.id,
          baseUrl: baseUrl ?? 'http://127.0.0.1:11434/v1',
          model: model ?? 'qwen2.5:3b',
          apiKey: _secret(c.apiKeyRef),
          promptCache: _cacheHint(c),
          openAiHints: c.openAiHints,
          rateLimitTracker: rateLimitTracker,
          credentialPool: pool,
          tokenProvider: oauth?.getAccessToken,
          requestTimeout: timeout,
          idleTimeout: _idleTimeout(c),
          modelTimeouts: c.modelTimeouts,
          capabilities: _capabilities(c, preset, effectiveType: effectiveType),
        );
      case 'responses':
        return OpenAiResponsesProvider(
          id: c.id,
          baseUrl: baseUrl ?? 'https://api.openai.com/v1',
          model: model ?? 'gpt-5-codex',
          apiKey: _secret(c.apiKeyRef),
          promptCache: _cacheHint(c),
          rateLimitTracker: rateLimitTracker,
          credentialPool: pool,
          tokenProvider: oauth?.getAccessToken,
          requestTimeout: timeout,
          idleTimeout: _idleTimeout(c),
          modelTimeouts: c.modelTimeouts,
          capabilities: _capabilities(c, preset, effectiveType: effectiveType),
        );
      case 'azure':
        return AzureOpenAIProvider(
          id: c.id,
          baseUrl: baseUrl ?? 'https://YOUR-RESOURCE.openai.azure.com',
          model: model ?? 'gpt-4o',
          apiKey: _secret(c.apiKeyRef),
          promptCache: _cacheHint(c),
          openAiHints: c.openAiHints,
          credentialPool: pool,
          tokenProvider: oauth?.getAccessToken,
          requestTimeout: timeout,
          idleTimeout: _idleTimeout(c),
          modelTimeouts: c.modelTimeouts,
          capabilities: _capabilities(c, preset, effectiveType: effectiveType),
          apiVersion: c.apiVersion ?? '2024-10-21',
        );
      case 'bedrock':
        final accessKey = _secret(c.accessKeyRef);
        final secretKey = _secret(c.secretKeyRef);
        if (c.region == null ||
            accessKey == null ||
            accessKey.isEmpty ||
            secretKey == null ||
            secretKey.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (bedrock) butuh region + access_key_id + "
            'secret_access_key (SecretRef env:)',
          );
        }
        return BedrockProvider(
          id: c.id,
          region: c.region!,
          model: model ?? 'anthropic.claude-sonnet-4-20250514-v1:0',
          accessKeyId: accessKey,
          secretAccessKey: secretKey,
          sessionToken: _secret(c.sessionTokenRef),
          requestTimeout: timeout,
          thinkingEnabled: c.thinkingEnabled,
          capabilities: _capabilities(c, preset, streaming: true, effectiveType: 'bedrock'),
        );
      case 'ollama_native':
        return OllamaNativeProvider(
          id: c.id,
          baseUrl: (baseUrl ?? 'http://127.0.0.1:11434').replaceAll('/v1', ''),
          model: model ?? 'qwen2.5:3b',
        );
      case 'llamacpp':
        // T2 (docs/21 §6) — adapter hasil fine-tune lokal dilayani
        // `llama-server` (OpenAI-compatible di 127.0.0.1, tanpa API key);
        // dataset Tiko + gerbang `eval suite --baseline` melengkapi loop.
        return OpenAiCompatProvider(
          id: c.id,
          baseUrl: baseUrl ?? 'http://127.0.0.1:8080/v1',
          model: model ?? 'local-adapter',
          apiKey: _secret(c.apiKeyRef),
          promptCache: _cacheHint(c),
          openAiHints: c.openAiHints,
          rateLimitTracker: rateLimitTracker,
          credentialPool: pool,
          requestTimeout: timeout,
          idleTimeout: _idleTimeout(c),
          modelTimeouts: c.modelTimeouts,
          capabilities: _capabilities(c, preset, effectiveType: 'llamacpp'),
        );
      case 'anthropic_messages':
      case 'anthropic':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (anthropic) membutuhkan api_key (SecretRef env:)",
          );
        }
        return AnthropicProvider(
          apiKey: key,
          model: model ?? 'claude-sonnet-4-20250514',
          baseUrl: baseUrl ?? 'https://api.anthropic.com',
          promptCache: promptCache,
          rateLimitTracker: rateLimitTracker,
          thinkingEnabled: c.thinkingEnabled,
        );
      case 'gemini':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (gemini) membutuhkan api_key (SecretRef env:)",
          );
        }
        return GeminiProvider(
          apiKey: key,
          model: model ?? 'gemini-2.0-flash',
          baseUrl: baseUrl ?? 'https://generativelanguage.googleapis.com/v1beta',
          rateLimitTracker: rateLimitTracker,
        );
      case 'mistral':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (mistral) membutuhkan api_key (SecretRef env:)",
          );
        }
        return MistralProvider(
          apiKey: key,
          model: model ?? 'mistral-tiny',
          baseUrl: baseUrl ?? 'https://api.mistral.ai',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'minimax':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (minimax) membutuhkan api_key (SecretRef env:)",
          );
        }
        return MiniMaxProvider(
          apiKey: key,
          model: model ?? 'abab6-chat',
          baseUrl: baseUrl ?? 'https://api.minimax.chat',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'openrouter':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (openrouter) membutuhkan api_key (SecretRef env:)",
          );
        }
        return OpenRouterProvider(
          apiKey: key,
          model: model ?? 'openai/gpt-4o-mini',
          baseUrl: baseUrl ?? 'https://openrouter.ai/api/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
          rateLimitTracker: rateLimitTracker,
        );
      case 'deepseek':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (deepseek) membutuhkan api_key (SecretRef env:)",
          );
        }
        return DeepSeekProvider(
          apiKey: key,
          model: model ?? 'deepseek-chat',
          baseUrl: baseUrl ?? 'https://api.deepseek.com',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'fireworks':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (fireworks) membutuhkan api_key (SecretRef env:)",
          );
        }
        return FireworksProvider(
          apiKey: key,
          model: model ?? 'accounts/fireworks/models/llama-v3p1-70b',
          baseUrl: baseUrl ?? 'https://api.fireworks.ai/inference/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'novita':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (novita) membutuhkan api_key (SecretRef env:)",
          );
        }
        return NovitaProvider(
          apiKey: key,
          model: model ?? 'novita-llama-3.2-1B',
          baseUrl: baseUrl ?? 'https://api.novita.ai/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'nous_portal':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (nous_portal) membutuhkan api_key (SecretRef env:)",
          );
        }
        return NousPortalProvider(
          apiKey: key,
          model: model ?? 'nous-hermes-2-pro',
          baseUrl: baseUrl ?? 'https://api.nousresearch.com/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'xiaomi_mimo':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (xiaomi_mimo) membutuhkan api_key (SecretRef env:)",
          );
        }
        return XiaomiMimoProvider(
          apiKey: key,
          model: model ?? 'MiMo-7B',
          baseUrl: baseUrl ?? 'https://api.mimo.xiaomi.com/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'kimi':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (kimi) membutuhkan api_key (SecretRef env:)",
          );
        }
        return KimiProvider(
          apiKey: key,
          model: model ?? 'moonshot-v1-8k',
          baseUrl: baseUrl ?? 'https://api.moonshot.cn/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );

      case 'ai_gateway':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (ai_gateway) membutuhkan api_key (SecretRef env:)",
          );
        }
        return AiGatewayProvider(
          apiKey: key,
          model: model ?? 'gpt-4o',
          baseUrl: baseUrl ?? 'https://api.aigateway.ai/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'zai':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (zai) membutuhkan api_key (SecretRef env:)",
          );
        }
        return ZaiProvider(
          apiKey: key,
          model: model ?? 'glm-4.6',
          baseUrl: baseUrl ?? 'https://api.z.ai/api/paas/v4',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'arcee':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (arcee) membutuhkan api_key (SecretRef env:)",
          );
        }
        return ArceeProvider(
          apiKey: key,
          model: model ?? 'arcee-hermes-2.5',
          baseUrl: baseUrl ?? 'https://models.arcee.ai/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'gmi':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (gmi) membutuhkan api_key (SecretRef env:)",
          );
        }
        return GMIProvider(
          apiKey: key,
          model: model ?? 'gmi-70b',
          baseUrl: baseUrl ?? 'https://api.gmi-serving.com/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'nebius':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (nebius) membutuhkan api_key (SecretRef env:)",
          );
        }
        return NebiusProvider(
          apiKey: key,
          model: model ?? 'nebius-70b',
          baseUrl: baseUrl ?? 'https://api.studio.nebius.com/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'kilocode':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (kilocode) membutuhkan api_key (SecretRef env:)",
          );
        }
        return KiloCodeProvider(
          apiKey: key,
          model: model ?? 'kilocode-70b',
          baseUrl: baseUrl ?? 'https://api.kilo.ai/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'tokenhub':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (tokenhub) membutuhkan api_key (SecretRef env:)",
          );
        }
        return TokenHubProvider(
          apiKey: key,
          model: model ?? 'tokenhub-70b',
          baseUrl: baseUrl ?? 'https://api.tokenhub.ai/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'tokenplan':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (tokenplan) membutuhkan api_key (SecretRef env:)",
          );
        }
        return TokenPlanProvider(
          apiKey: key,
          model: model ?? 'tokenplan-70b',
          baseUrl: baseUrl ?? 'https://api.tokenplan.ai/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'alibaba':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (alibaba) membutuhkan api_key (SecretRef env:)",
          );
        }
        return AlibabaDashScopeProvider(
          apiKey: key,
          model: model ?? 'qwen-max',
          baseUrl: baseUrl ?? 'https://dashscope-intl.aliyuncs.com/compatible-mode/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'opencode_zen':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (opencode_zen) membutuhkan api_key (SecretRef env:)",
          );
        }
        return OpenCodeZenProvider(
          apiKey: key,
          model: model ?? 'opencode-zen-70b',
          baseUrl: baseUrl ?? 'https://opencode.ai/zen/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'opencode_go':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (opencode_go) membutuhkan api_key (SecretRef env:)",
          );
        }
        return OpenCodeGoProvider(
          apiKey: key,
          model: model ?? 'opencode-go-70b',
          baseUrl: baseUrl ?? 'https://opencode.ai/go/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'commandcode':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (commandcode) membutuhkan api_key (SecretRef env:)",
          );
        }
        return CommandCodeProvider(
          apiKey: key,
          model: model ?? 'command-r-plus',
          baseUrl: baseUrl ?? 'https://api.commandcode.ai/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'actual':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (actual) membutuhkan api_key (SecretRef env:)",
          );
        }
        return ActualComputerProvider(
          apiKey: key,
          model: model ?? 'actual-70b',
          baseUrl: baseUrl ?? 'https://api.actualai.io/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'ramprouter':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (ramprouter) membutuhkan api_key (SecretRef env:)",
          );
        }
        return RampRouterProvider(
          apiKey: key,
          model: model ?? 'ramp-70b',
          baseUrl: baseUrl ?? 'https://api.ramp.ai/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );
      case 'langchain_gateway':
        final key = _secret(c.apiKeyRef);
        if (key == null || key.isEmpty) {
          throw ArgumentError(
            "provider '${c.id}' (langchain_gateway) membutuhkan api_key (SecretRef env:)",
          );
        }
        return LangChainGatewayProvider(
          apiKey: key,
          model: model ?? 'langchain-70b',
          baseUrl: baseUrl ?? 'https://gateway.langchain.com/v1',
          requestTimeout: timeout ?? const Duration(seconds: 120),
        );

      case 'moa':
        // Ensemble tidak bisa dibangun tunggal; lewat ProviderFactory.buildAll.
        throw ArgumentError(
          "provider moa '${c.id}' dibangun oleh buildAll (member dirujuk dari "
          'providers.chat lain)',
        );

      default:
        throw ArgumentError('Tipe provider tidak didukung: ${c.type}');
    }
  }

  /// Builds every enabled provider; returns the map keyed by provider id.
  /// Provider `type: moa` (R3) dibangun pada pass kedua karena butuh map
  /// provider lain sebagai member/ranker.
  Map<String, LlmProvider> buildAll(TikoConfig cfg) {
    final out = <String, LlmProvider>{
      for (final c in cfg.providers.values)
        if (c.enabled && c.type != 'moa') c.id: build(c),
    };
    for (final c in cfg.providers.values) {
      if (!c.enabled || c.type != 'moa') continue;
      final members = [
        for (final id in c.members)
          if (out[id] != null) out[id]!,
      ];
      if (members.isEmpty) {
        throw ArgumentError(
          'provider moa "${c.id}" butuh minimal 1 member yang valid di '
          'providers.chat (members: ${c.members.join(', ')})',
        );
      }
      final ranker = (c.moaRanker != null) ? out[c.moaRanker] : null;
      out[c.id] = MoaProvider(
        members: members,
        ranker: ranker,
        strategy: switch (c.moaStrategy) {
          'ranker' => MoaStrategy.ranker,
          'first' => MoaStrategy.first,
          _ => MoaStrategy.majority,
        },
      );
    }
    return out;
  }

  /// Builds the decision provider (Jev/Laya systemone, AGD-02) from the
  /// `decision:` config section. Returns null when disabled — the Router
  /// then falls back to its keyword heuristics.
  DecisionProvider? buildDecision(TikoConfig cfg, [LlmProvider? fallbackLlm]) {
    final d = cfg.decision;
    if (!d.enabled) {
      return (d.llmFallback && fallbackLlm != null)
          ? LlmJsonDecisionProvider(fallbackLlm)
          : null;
    }
    return SystemOneDecisionProvider(
      baseUrl: d.baseUrl,
      model: d.model,
      apiKey: TikoConfig.resolveSecretRef(d.apiKeyRef, env: _env),
    );
  }

  /// Builds the memory embedding function from `memory.embed`. Returns null
  /// when disabled — the vector recall path then stays dormant (BM25/FTS
  /// remains authoritative).
  /// [chatEmbed] dipakai saat `memory.embed.provider: chat` — suplai
  /// `embed()` dari provider chat terkonfigurasi (mis. Gemini /OpenAI-compat
  /// `/v1/embeddings`). Null saat provider chat tidak ada → embedder
  /// melempar error jelas (fail-closed), bukan vektor kosong senyap.
  Future<List<double>> Function(String text)? buildEmbedder(
    TikoConfig cfg, {
    Future<List<double>> Function(String text)? chatEmbed,
  }) {
    final e = cfg.memoryEmbed;
    if (!e.enabled) return null;
    if (e.provider == 'chat') {
      return (text) async {
        final embed = chatEmbed;
        if (embed == null) {
          throw StateError(
            'memory.embed.provider=chat: tidak ada provider chat terkonfigurasi',
          );
        }
        final vec = await embed(text);
        if (vec.isEmpty) {
          throw StateError(
            'embed kosong: provider chat tidak mendukung embedding '
            '(pilih provider dengan endpoint /embeddings, mis. gemini)',
          );
        }
        return vec;
      };
    }
    final embedder = OllamaEmbedder(baseUrl: e.baseUrl, model: e.model);
    return embedder.embed;
  }
}

MockScenario _mockScenario(String? raw) => switch (raw) {
      'plain' => MockScenario.plain,
      'assisted' || 'auto' || null => MockScenario.assisted,
      'single_tool' => MockScenario.singleTool,
      'multi_tool' => MockScenario.multiTool,
      'loop_trap' => MockScenario.loopTrap,
      _ => MockScenario.plain,
    };

class _ConfiguredProvider implements LlmProvider {
  _ConfiguredProvider(this.inner, this.capabilities);

  final LlmProvider inner;
  @override
  final Capabilities capabilities;

  @override
  String get id => inner.id;

  @override
  Stream<LlmEvent> chat(ChatRequest request) {
    if (capabilities.toolCalling) return inner.chat(request);
    return inner.chat(request.withoutToolCalling());
  }

  @override
  Future<List<double>> embed(String text) => inner.embed(text);
}

class _ConfiguredModelDiscoveryProvider extends _ConfiguredProvider
    implements ModelDiscovery {
  _ConfiguredModelDiscoveryProvider(LlmProvider inner, Capabilities capabilities)
      : super(inner, capabilities);

  @override
  Future<List<String>> discoverModels() {
    final discovery = inner;
    if (discovery is ModelDiscovery) return discovery.discoverModels();
    return Future.value(const <String>[]);
  }
}
