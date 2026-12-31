import 'dart:async';
import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

import 'credential_pool.dart';
import 'bounded_error_body.dart';
import 'model_discovery.dart';
import 'prompt_cache.dart';

/// Thin OpenAI-compatible chat provider (Ollama /v1, LM Studio, OpenRouter, Groq, …).
/// TASK-02-01: streaming + tool calling.
///
/// Hermes-parity extensions: credential pool rotation (401/429), OAuth device
/// token injection, per-provider/model request timeout, and model discovery
/// via GET /models.
class OpenAiCompatProvider implements LlmProvider, ModelDiscovery {
  OpenAiCompatProvider({
    required this.id,
    required this.baseUrl,
    required this.model,
    this.apiKey,
    this.httpClient,
    this.promptCache,
    this.credentialPool,
    this.tokenProvider,
    this.requestTimeout,
    this.idleTimeout,
    this.openAiHints = false,
    this.modelTimeouts = const {},
    this.rateLimitTracker,
    Capabilities? capabilities,
  }) : capabilities =
           capabilities ??
           const Capabilities(
             toolCalling: true,
             streaming: true,
             maxContext: 32768,
           );

  @override
  final String id;
  final String baseUrl; // e.g. http://127.0.0.1:11434/v1
  final String model;
  final String? apiKey;
  final http.Client? httpClient;

  /// Multi-key rotation for the same provider; used when [apiKey] is null.
  final CredentialPool? credentialPool;

  /// Resolves a bearer token per request (e.g. OAuth device flow cache).
  final Future<String?> Function()? tokenProvider;

  /// Provider-wide request timeout (connection + response headers).
  final Duration? requestTimeout;

  /// Idle timeout antar chunk SSE saat streaming. Null = default global
  /// [streamIdleTimeout] (3 menit). Naikkan untuk model lokal yang lambat
  /// (mis. ollama di CPU) lewat config `stream_idle_timeout_sec`.
  final Duration? idleTimeout;

  /// Kirim hint khusus OpenAI (`prompt_cache_key`, `service_tier`,
  /// `reasoning_effort`) ke backend OpenAI-compat. Default false: backend
  /// strict (mis. endpoint OpenAI-compat Google/Gemini) menolak field asing
  /// ini dengan HTTP 400. Nyalakan lewat config `openai_hints: true` hanya
  /// bila backend memang mendukungnya.
  final bool openAiHints;

  /// Per-model timeout override (seconds), checked with `req.model ?? model`.
  final Map<String, int> modelTimeouts;

  /// Hermes `rate_limit_tracker`: header `x-ratelimit-*` dari setiap respons
  /// dicatat ke tracker bersama untuk /usage. Null = tidak dilacak.
  final RateLimitTracker? rateLimitTracker;

  double get _clock => DateTime.now().microsecondsSinceEpoch / 1e6;

  /// Catat header rate-limit dari respons terakhir (fail-open: kegagalan
  /// parse atau tracker null tidak pernah memengaruhi turn).
  /// Lihat [OpenAiCompatProvider.captureRateLimit].
  void captureRateLimit(Map<String, String> headers) {
    final tracker = rateLimitTracker;
    if (tracker == null) return;
    try {
      tracker.update(
        parseRateLimitHeaders(headers, provider: id, clock: () => _clock),
      );
    } catch (_) {} // best-effort
  }

  /// When set, stable system prefixes are tracked cross-session and the
  /// OpenAI-style `prompt_cache_key` hint is attached so compatible backends
  /// (OpenAI, OpenRouter, vLLM, …) reuse the cached prefix.
  final PromptCacheManager? promptCache;

  @override
  final Capabilities capabilities;

  Uri get chatUri {
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse('$base/chat/completions');
  }

  Future<String?> resolveKey() async {
    // Pool sudah memuat api_key sebagai entri pertama; dahulukan agar rotasi berlaku.
    final pool = credentialPool;
    if (pool != null && pool.length > 0) return pool.current;
    if (apiKey != null && apiKey!.isNotEmpty) return apiKey;
    final tp = tokenProvider;
    if (tp != null) return await tp();
    return null;
  }

  Future<Map<String, String>> headersFor(String? key) async => {
    'Content-Type': 'application/json',
    if (key != null && key.isNotEmpty) 'Authorization': 'Bearer $key',
  };

  Duration? _timeoutFor(String modelId) {
    final perModel = modelTimeouts[modelId];
    if (perModel != null && perModel > 0) return Duration(seconds: perModel);
    return requestTimeout;
  }

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    final attempts = (credentialPool != null && credentialPool!.length > 1)
        ? credentialPool!.length
        : 1;
    for (var attempt = 1; attempt <= attempts; attempt++) {
      final key = await resolveKey();
      final headers = await headersFor(key);
      final events = req.stream
          ? _guardIdleTimeout(_chat(req, headers))
          : _chat(req, headers);
      if (attempt == attempts) {
        yield* events;
        return;
      }
      final it = StreamIterator(events);
      if (!await it.moveNext()) return;
      final first = it.current;
      if (first is LlmError && _shouldRotate(first.code)) {
        credentialPool?.reportFailure();
        continue;
      }
      yield first;
      while (await it.moveNext()) {
        yield it.current;
      }
      return;
    }
  }

  bool _shouldRotate(String? code) =>
      code == '401' || code == '403' || code == '429';

  /// Bungkus stream agar `TimeoutException` dari `Stream.timeout` Dart SDK
  /// (pesan mentah "No stream event") berubah menjadi [LlmError] deskriptif
  /// berkode `stream_idle_timeout`, lengkap dengan saran perbaikan. Dipakai
  /// hanya untuk request streaming agar timeout non-stream tetap apa adanya.
  Stream<LlmEvent> _guardIdleTimeout(Stream<LlmEvent> source) async* {
    try {
      await for (final e in source) {
        yield e;
      }
    } on TimeoutException {
      final idle = idleTimeout ?? streamIdleTimeout;
      yield LlmError(
        'Provider $id gagal streaming: tidak ada event dalam '
        '${idle.inSeconds} detik (stream idle timeout) atau response headers '
        'timeout. Untuk model lokal yang lambat/masih loading, naikkan '
        'stream_idle_timeout_sec (dan request_timeout_sec bila perlu) di '
        'config provider, lalu coba lagi.',
        code: 'stream_idle_timeout',
      );
    }
  }

  /// Vision: message dengan [ChatMessage.images] dikirim sebagai content
  /// array (text + image_url data URL); pesan biasa tetap bentuk lama.
  Map<String, dynamic> _openAiMessage(ChatMessage m) {
    final images = m.images;
    if (images == null || images.isEmpty) return m.toJson();
    if (m.role != 'user') {
      // Hanya pesan user yang memuat gambar (konvensi semua API vision).
      final stripped = m.toJson();
      return stripped;
    }
    final withTools = m.toJson();
    withTools['content'] = [
      {'type': 'text', 'text': m.content},
      for (final img in images)
        {
          'type': 'image_url',
          'image_url': {'url': 'data:${img.mime};base64,${img.base64}'},
        },
    ];
    return withTools;
  }

  Stream<LlmEvent> _chat(ChatRequest req, Map<String, String> headers) async* {
    final cache = promptCache;
    String? systemPrompt;
    for (final m in req.messages) {
      if (m.role == 'system') {
        systemPrompt = (systemPrompt == null)
            ? m.content
            : '$systemPrompt\n${m.content}';
      }
    }
    String? cacheKey;
    if (openAiHints && cache != null && systemPrompt != null) {
      cache.observe(model: req.model ?? model, systemPrompt: systemPrompt);
      cacheKey = cache.cacheKey(
        model: req.model ?? model,
        systemPrompt: systemPrompt,
      );
    }
    final body = <String, dynamic>{
      'model': req.model ?? model,
      // Vision (ChatImage): pesan ber-gambar dikirim sebagai content array
      // (text + image_url data URL) sesuai format OpenAI-compatible.
      'messages': req.messages.map(_openAiMessage).toList(),
      'stream': req.stream,
      if (cacheKey != null) 'prompt_cache_key': cacheKey,
      if (req.maxTokens != null) 'max_tokens': req.maxTokens,
      if (req.temperature != null) 'temperature': req.temperature,
      if (req.tools.isNotEmpty)
        'tools': req.tools
            .map(
              (t) => {
                'type': 'function',
                'function': {
                  'name': t.name,
                  'description': t.description,
                  'parameters': t.inputSchema,
                },
              },
            )
            .toList(),
      if (req.toolChoice != null) 'tool_choice': req.toolChoice,
      // Hermes fast mode: tier wire hanya saat jendela terbuka / tier
      // static — request normal tidak pernah berubah bentuk. Hanya dikirim
      // bila backend mengaktifkan hint OpenAI (`openai_hints`).
      if (openAiHints &&
          req.serviceTier != null &&
          req.serviceTier!.isNotEmpty)
        'service_tier': req.serviceTier,
      // Hermes `reasoning_effort.py`: dikirim hanya bila eksplisit; di-
      // clamp ke kosakata wire OpenAI-compat (never escalate, never none).
      // Backend strict menolak field ini — hanya bila `openai_hints` aktif.
      if (openAiHints &&
          req.reasoningEffort != null &&
          req.reasoningEffort!.trim().isNotEmpty)
        'reasoning_effort': clampEffort(
          req.reasoningEffort,
          openAiCompatWireEfforts,
        ),
    };

    final client = httpClient ?? http.Client();
    try {
      if (req.stream) {
        yield* _streamChat(client, body, headers);
      } else {
        yield* _nonStreamChat(client, body, headers);
      }
    } catch (e) {
      yield LlmError(e.toString());
    } finally {
      if (httpClient == null) client.close();
    }
  }

  Stream<LlmEvent> _streamChat(
    http.Client client,
    Map<String, dynamic> body,
    Map<String, String> headers,
  ) async* {
    final request = http.Request('POST', chatUri)
      ..headers.addAll(headers)
      ..body = jsonEncode(body);

    final timeout = _timeoutFor(body['model'] as String? ?? model);
    final response = await client
        .send(request)
        .timeout(timeout ?? const Duration(hours: 1));
    captureRateLimit(response.headers);
    if (response.statusCode >= 400) {
      final err = await readStreamedErrorBody(response);
      yield LlmError(
        'HTTP ${response.statusCode}: $err',
        code: '${response.statusCode}',
      );
      return;
    }

    final toolCallsAcc = <int, _PartialToolCall>{};
    var usage = const TokenUsage();

    await for (final chunk
        in response.stream
          .timeout(idleTimeout ?? streamIdleTimeout)
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      final line = chunk.trim();
      if (line.isEmpty || !line.startsWith('data:')) continue;
      final data = line.substring(5).trim();
      if (data == '[DONE]') {
        yield* _flushStreamTail(toolCallsAcc, usage);
        return;
      }

      try {
        final json = jsonDecode(data) as Map<String, dynamic>;
        final choices = json['choices'] as List<dynamic>?;
        if (choices == null || choices.isEmpty) continue;
        final delta =
            (choices.first as Map<String, dynamic>)['delta']
                as Map<String, dynamic>? ??
            {};

        final content = delta['content'] as String?;
        if (content != null && content.isNotEmpty) {
          yield LlmTextDelta(content);
        }

        final tcs = delta['tool_calls'] as List<dynamic>?;
        if (tcs != null) {
          for (final raw in tcs) {
            final tc = raw as Map<String, dynamic>;
            final idx = tc['index'] as int? ?? 0;
            final partial = toolCallsAcc.putIfAbsent(
              idx,
              () => _PartialToolCall(idx),
            );
            if (tc['id'] != null) partial.id = tc['id'] as String;
            final fn = tc['function'] as Map<String, dynamic>?;
            if (fn != null) {
              if (fn['name'] != null) partial.name = fn['name'] as String;
              if (fn['arguments'] != null) {
                partial.arguments += fn['arguments'] as String;
              }
            }
          }
        }

        final u = json['usage'] as Map<String, dynamic>?;
        if (u != null) {
          usage = TokenUsage(
            prompt: (u['prompt_tokens'] as num?)?.toInt() ?? 0,
            completion: (u['completion_tokens'] as num?)?.toInt() ?? 0,
            total: (u['total_tokens'] as num?)?.toInt() ?? 0,
          );
        }

        final finish = (choices.first as Map)['finish_reason'] as String?;
        if (finish != null && finish != 'null') {
          // will be emitted after stream ends
        }
      } catch (_) {
        // skip malformed SSE lines
      }
    }
    // Stream berakhir TANPA [DONE] (koneksi putus, backend tidak mengirim
    // sentinel): tanpa flush ini tool call yang sudah utuh hilang diam-diam
    // dan konsumen tidak pernah menerima penanda akhir stream.
    yield* _flushStreamTail(toolCallsAcc, usage);
  }

  /// Flush tool call utuh + usage + LlmDone di akhir stream (dipakai baik
  /// saat sentinel [DONE] maupun saat stream berakhir prematur).
  Stream<LlmEvent> _flushStreamTail(
    Map<int, _PartialToolCall> toolCallsAcc,
    TokenUsage usage,
  ) async* {
    for (final p in toolCallsAcc.values) {
      if (p.name != null && p.arguments.isNotEmpty) {
        try {
          final args = jsonDecode(p.arguments) as Map<String, dynamic>;
          yield LlmToolCall(
            ToolCall(id: p.id ?? 'call_${p.index}', name: p.name!, args: args),
          );
        } catch (_) {
          yield LlmToolCall(
            ToolCall(
              id: p.id ?? 'call_${p.index}',
              name: p.name!,
              args: {'_raw': p.arguments},
            ),
          );
        }
      }
    }
    if (usage.total > 0) yield LlmUsage(usage);
    yield const LlmDone();
  }

  Stream<LlmEvent> _nonStreamChat(
    http.Client client,
    Map<String, dynamic> body,
    Map<String, String> headers,
  ) async* {
    final base = _timeoutFor(body['model'] as String? ?? model);
    final hops = outputBudgetHops(body['max_tokens']);
    final response = await client
        .post(chatUri, headers: headers, body: jsonEncode(body))
        .timeout(base == null ? const Duration(hours: 1) : base * hops);
    captureRateLimit(response.headers);
    if (response.statusCode >= 400) {
      yield LlmError(
        'HTTP ${response.statusCode}: ${decodeHttpResponseText(response.bodyBytes, response.headers)}',
        code: '${response.statusCode}',
      );
      return;
    }
    final json = jsonDecode(decodeHttpResponseText(response.bodyBytes, response.headers)) as Map<String, dynamic>;
    final choices = json['choices'] as List<dynamic>?;
    if (choices == null || choices.isEmpty) {
      yield const LlmDone();
      return;
    }
    final msg =
        (choices.first as Map<String, dynamic>)['message']
            as Map<String, dynamic>? ??
        {};
    final content = msg['content'] as String?;
    if (content != null && content.isNotEmpty) yield LlmTextDelta(content);

    final tcs = msg['tool_calls'] as List<dynamic>?;
    if (tcs != null) {
      for (final raw in tcs) {
        yield LlmToolCall(ToolCall.fromJson(raw as Map<String, dynamic>));
      }
    }

    final u = json['usage'] as Map<String, dynamic>?;
    if (u != null) {
      yield LlmUsage(
        TokenUsage(
          prompt: (u['prompt_tokens'] as num?)?.toInt() ?? 0,
          completion: (u['completion_tokens'] as num?)?.toInt() ?? 0,
          total: (u['total_tokens'] as num?)?.toInt() ?? 0,
        ),
      );
    }
    final finish = (choices.first as Map)['finish_reason'] as String? ?? 'stop';
    yield LlmDone(finishReason: finish);
  }

  /// Salinan provider dengan model berbeda (Hermes-parity model picker):
  /// dipakai runtime menerapkan pilihan model hasil discovery per-sesi tanpa
  /// mengubah konfigurasi dasar.
  OpenAiCompatProvider withModel(String model) => OpenAiCompatProvider(
    id: id,
    baseUrl: baseUrl,
    model: model,
    apiKey: apiKey,
    httpClient: httpClient,
    promptCache: promptCache,
    credentialPool: credentialPool,
    tokenProvider: tokenProvider,
    requestTimeout: requestTimeout,
    modelTimeouts: modelTimeouts,
    rateLimitTracker: rateLimitTracker,
    capabilities: capabilities,
  );

  /// Lists model ids advertised by the endpoint (Hermes-parity
  /// `discover_models`). Returns an empty list on any error.
  @override
  Future<List<String>> discoverModels() async {
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final client = httpClient ?? http.Client();
    try {
      final key = await resolveKey();
      final res = await client
          .get(Uri.parse('$base/models'), headers: await headersFor(key))
          .timeout(requestTimeout ?? const Duration(seconds: 30));
      if (res.statusCode >= 400) return const [];
      final json = jsonDecode(decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
      final data = json['data'] as List<dynamic>?;
      if (data == null) return const [];
      return [
        for (final e in data)
          if (e is Map && e['id'] is String) e['id'] as String,
      ];
    } catch (_) {
      return const [];
    } finally {
      if (httpClient == null) client.close();
    }
  }

  @override
  Future<List<double>> embed(String text) async {
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final uri = Uri.parse('$base/embeddings');
    final client = httpClient ?? http.Client();
    try {
      final key = await resolveKey();
      final res = await client.post(
        uri,
        headers: await headersFor(key),
        body: jsonEncode({'model': model, 'input': text}),
      );
      if (res.statusCode >= 400) return const [];
      final json = jsonDecode(decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
      final data = json['data'] as List<dynamic>?;
      if (data == null || data.isEmpty) return const [];
      final emb = (data.first as Map)['embedding'] as List<dynamic>?;
      return emb?.map((e) => (e as num).toDouble()).toList() ?? const [];
    } finally {
      if (httpClient == null) client.close();
    }
  }
}

class _PartialToolCall {
  _PartialToolCall(this.index);
  final int index;
  String? id;
  String? name;
  String arguments = '';
}
