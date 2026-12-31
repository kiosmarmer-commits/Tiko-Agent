import 'dart:async';
import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

import 'bounded_error_body.dart';
import 'model_discovery.dart';
import 'prompt_cache.dart';

/// Anthropic Messages API adapter (paritas Hermes `anthropic_adapter`).
///
/// Paritas penuh dengan transport OpenAI-compat: streaming SSE
/// (`/v1/messages` dengan `stream: true`), tool calling (blok
/// `tool_use`/`tool_result`), vision (blok image base64), prompt cache
/// (`cache_control`), dan reasoning (`thinking.budget_tokens` dari
/// effort request via [anthropicThinkingBudgetFor]).
class AnthropicProvider implements LlmProvider, ModelDiscovery {
  AnthropicProvider({
    required this.apiKey,
    this.model = 'claude-sonnet-4-20250514',
    this.baseUrl = 'https://api.anthropic.com',
    this.httpClient,
    this.promptCache,
    this.rateLimitTracker,
    this.thinkingEnabled = false,
  });

  final String apiKey;
  final String model;
  final String baseUrl;
  final http.Client? httpClient;

  /// When set, stable system prefixes get Anthropic `cache_control`
  /// breakpoints so Claude reuses the cross-session prefix cache.
  final PromptCacheManager? promptCache;

  /// Hermes `rate_limit_tracker`: header `x-ratelimit-*` dari setiap respons
  /// dicatat ke tracker bersama untuk /usage. Null = tidak dilacak.
  final RateLimitTracker? rateLimitTracker;

  /// Kirim konfigurasi extended thinking legacy (`thinking.type: enabled`
  /// + `budget_tokens`) bila reasoning effort eksplisit. Default false:
  /// extended thinking budget manual sudah deprecated — Claude 4.7+ menolak
  /// request yang memuatnya dengan HTTP 400. Nyalakan lewat config provider
  /// `thinking_enabled: true` hanya untuk model yang masih mendukungnya.
  final bool thinkingEnabled;

  void _captureRateLimit(Map<String, String> headers) {
    final tracker = rateLimitTracker;
    if (tracker == null) return;
    try {
      tracker.update(
        parseRateLimitHeaders(
          headers,
          provider: id,
          clock: () => DateTime.now().microsecondsSinceEpoch / 1e6,
        ),
      );
    } catch (_) {} // best-effort
  }

  @override
  String get id => 'anthropic';

  @override
  Capabilities get capabilities => const Capabilities(
    toolCalling: true,
    streaming: true,
    maxContext: 200000,
  );

  Map<String, String> _headers() => {
    'Content-Type': 'application/json',
    'x-api-key': apiKey,
    'anthropic-version': '2023-06-01',
  };

  Uri get _messagesUri => Uri.parse('$baseUrl/v1/messages');

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    final body = _buildBody(req);
    if (req.stream) {
      yield* _streamChat(body);
    } else {
      yield* _nonStreamChat(body);
    }
  }

  /// Salinan provider dengan model berbeda (paritas model picker
  /// OpenAiCompatProvider): dipakai runtime menerapkan pilihan model hasil
  /// discovery per-sesi tanpa mengubah konfigurasi dasar.
  AnthropicProvider withModel(String model) => AnthropicProvider(
    apiKey: apiKey,
    model: model,
    baseUrl: baseUrl,
    httpClient: httpClient,
    promptCache: promptCache,
    rateLimitTracker: rateLimitTracker,
  );

  Map<String, dynamic> _buildBody(ChatRequest req) {
    final messages = <Map<String, dynamic>>[];
    String? system;
    for (final m in req.messages) {
      if (m.role == 'system') {
        system = (system == null) ? m.content : '$system\n${m.content}';
        continue;
      }
      // Hasil tool (role 'tool' + toolCallId dari context_builder) → blok
      // tool_result dalam pesan user (konvensi Anthropic Messages).
      if (m.role == 'tool') {
        messages.add({
          'role': 'user',
          'content': [
            {
              'type': 'tool_result',
              'tool_use_id': m.toolCallId ?? '',
              'content': [
                {'type': 'text', 'text': m.content},
              ],
            },
          ],
        });
        continue;
      }
      // Assistant dengan toolCalls pending → blok tool_use.
      if (m.role == 'assistant' &&
          m.toolCalls != null &&
          m.toolCalls!.isNotEmpty) {
        messages.add({
          'role': 'assistant',
          'content': [
            if (m.content.isNotEmpty) {'type': 'text', 'text': m.content},
            for (final c in m.toolCalls!)
              {'type': 'tool_use', 'id': c.id, 'name': c.name, 'input': c.args},
          ],
        });
        continue;
      }
      final imgs = m.images;
      if (m.role == 'user' && imgs != null && imgs.isNotEmpty) {
        // Vision Anthropic: content berupa blok (text + image base64).
        messages.add({
          'role': 'user',
          'content': [
            {'type': 'text', 'text': m.content},
            for (final img in imgs)
              {
                'type': 'image',
                'source': {
                  'type': 'base64',
                  'media_type': img.mime,
                  'data': img.base64,
                },
              },
          ],
        });
        continue;
      }
      messages.add({
        'role': m.role == 'assistant' ? 'assistant' : 'user',
        'content': m.content,
      });
    }

    final cache = promptCache;
    if (cache != null && system != null) {
      cache.observe(model: req.model ?? model, systemPrompt: system);
    }
    // Hermes `anthropic_adapter._thinking_kwargs` (jalur budget manual):
    // effort eksplisit → thinking enabled + budget_tokens + temperature 1
    // (wajib saat thinking aktif) + max_tokens >= budget + 4096.
    // Deviasi sadar: jalur adaptive (Claude 4.6+, output_config.effort)
    // tidak di-port — tanpa katalog versi per-model, Tiko selalu memakai
    // jalur budget manual; `none` → field off wire (bukan disable block).
    final budget = thinkingEnabled
        ? anthropicThinkingBudgetFor(req.reasoningEffort)
        : null;
    final baseMaxTokens = req.maxTokens ?? 4096;
    final effectiveMaxTokens = budget == null
        ? baseMaxTokens
        : (baseMaxTokens > budget + 4096 ? baseMaxTokens : budget + 4096);
    final toolChoice = (req.toolChoice == null || req.tools.isEmpty)
        ? null
        : _anthropicToolChoice(req.toolChoice!);
    return {
      'model': req.model ?? model,
      'max_tokens': effectiveMaxTokens,
      'messages': messages,
      if (system != null)
        'system': cache != null
            ? const AnthropicCacheBreaker().buildBlocks(system)
            : system,
      'stream': req.stream,
      if (req.tools.isNotEmpty)
        'tools': [
          for (final t in req.tools)
            {
              'name': t.name,
              'description': t.description,
              'input_schema': t.inputSchema,
            },
        ],
      if (toolChoice != null) 'tool_choice': toolChoice,
      if (budget != null)
        'thinking': {'type': 'enabled', 'budget_tokens': budget},
      if (budget != null)
        'temperature': 1
      else if (req.temperature != null)
        'temperature': req.temperature,
    };
  }

  Stream<LlmEvent> _nonStreamChat(Map<String, dynamic> body) async* {
    final client = httpClient ?? http.Client();
    try {
      final res = await client.post(
        _messagesUri,
        headers: _headers(),
        body: jsonEncode(body),
      );
      _captureRateLimit(res.headers);
      if (res.statusCode >= 400) {
        yield LlmError(
          'Anthropic HTTP ${res.statusCode}: ${decodeHttpResponseText(res.bodyBytes, res.headers)}',
          code: '${res.statusCode}',
        );
        return;
      }
      final json = jsonDecode(decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
      yield* _parseContentBlocks(json['content'] as List<dynamic>? ?? const []);
      final usage = json['usage'] as Map<String, dynamic>?;
      if (usage != null) {
        final prompt = (usage['input_tokens'] as num?)?.toInt() ?? 0;
        final completion = (usage['output_tokens'] as num?)?.toInt() ?? 0;
        yield LlmUsage(
          TokenUsage(
            prompt: prompt,
            completion: completion,
            total: prompt + completion,
          ),
        );
      }
      yield const LlmDone();
    } catch (e) {
      // Respons rusak / bentuk tak terduga: sampaikan sebagai LlmError,
      // konsisten dengan jalur streaming — jangan lempar exception mentah
      // ke konsumen stream.
      yield LlmError('Anthropic respons tidak valid: $e');
    } finally {
      if (httpClient == null) client.close();
    }
  }

  Stream<LlmEvent> _parseContentBlocks(List<dynamic> content) async* {
    for (final c in content) {
      final block = c as Map<String, dynamic>;
      final type = block['type'] as String?;
      if (type == 'text') {
        final text = block['text'] as String? ?? '';
        if (text.isNotEmpty) yield LlmTextDelta(text);
      } else if (type == 'tool_use') {
        yield LlmToolCall(
          ToolCall(
            id: block['id'] as String? ?? '',
            name: block['name'] as String? ?? '',
            args:
                (block['input'] as Map<String, dynamic>?) ??
                const <String, dynamic>{},
          ),
        );
      }
    }
  }

  Stream<LlmEvent> _streamChat(Map<String, dynamic> body) async* {
    final client = httpClient ?? http.Client();
    try {
      final request = http.Request('POST', _messagesUri)
        ..headers.addAll(_headers())
        ..body = jsonEncode(body);
      final response = await client
          .send(request)
          .timeout(const Duration(hours: 1));
      _captureRateLimit(response.headers);
      if (response.statusCode >= 400) {
        final err = await readStreamedErrorBody(response);
        yield LlmError(
          'Anthropic HTTP ${response.statusCode}: $err',
          code: '${response.statusCode}',
        );
        return;
      }

      // Blok tool_use mengalir sebagai content_block_start (id+name) lalu
      // input_json_delta (argumen JSON parsial) — di-akumulasi per index dan
      // di-flush saat content_block_stop.
      final partials = <int, _AnthropicPartialToolCall>{};
      var inputTokens = 0;
      var outputTokens = 0;
      String? stopReason;

      await for (final chunk
          in response.stream
          .timeout(streamIdleTimeout)
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        final line = chunk.trim();
        if (line.isEmpty || !line.startsWith('data:')) continue;
        try {
          final json =
              jsonDecode(line.substring(5).trim()) as Map<String, dynamic>;
          final type = json['type'] as String?;
          if (type == 'content_block_start') {
            final block = json['content_block'] as Map<String, dynamic>?;
            if (block?['type'] == 'tool_use') {
              partials[(json['index'] as num?)?.toInt() ??
                  0] = _AnthropicPartialToolCall(
                (block?['id'] as String?) ?? '',
                (block?['name'] as String?) ?? '',
              );
            }
          } else if (type == 'content_block_delta') {
            final index = (json['index'] as num?)?.toInt() ?? 0;
            final delta = json['delta'] as Map<String, dynamic>? ?? {};
            switch (delta['type'] as String?) {
              case 'text_delta':
                final text = delta['text'] as String? ?? '';
                if (text.isNotEmpty) yield LlmTextDelta(text);
              case 'input_json_delta':
                partials[index]?.arguments +=
                    delta['partial_json'] as String? ?? '';
            }
          } else if (type == 'content_block_stop') {
            final index = (json['index'] as num?)?.toInt() ?? 0;
            final p = partials.remove(index);
            if (p != null && p.name.isNotEmpty) {
              Map<String, dynamic> args;
              try {
                args = p.arguments.isEmpty
                    ? const <String, dynamic>{}
                    : jsonDecode(p.arguments) as Map<String, dynamic>;
              } catch (_) {
                args = {'_raw': p.arguments};
              }
              yield LlmToolCall(ToolCall(id: p.id, name: p.name, args: args));
            }
          } else if (type == 'message_start') {
            final message = json['message'] as Map<String, dynamic>?;
            final u = message?['usage'] as Map<String, dynamic>?;
            inputTokens = (u?['input_tokens'] as num?)?.toInt() ?? 0;
          } else if (type == 'message_delta') {
            final delta = json['delta'] as Map<String, dynamic>? ?? {};
            stopReason = delta['stop_reason'] as String?;
            final u = json['usage'] as Map<String, dynamic>?;
            outputTokens = (u?['output_tokens'] as num?)?.toInt() ?? 0;
          } else if (type == 'error') {
            final err = json['error'] as Map<String, dynamic>?;
            yield LlmError(
              'Anthropic stream error: ${err?['message'] ?? json}',
            );
            return;
          }
        } catch (_) {
          // skip malformed SSE lines (best-effort)
        }
      }
      if (inputTokens > 0 || outputTokens > 0) {
        yield LlmUsage(
          TokenUsage(
            prompt: inputTokens,
            completion: outputTokens,
            total: inputTokens + outputTokens,
          ),
        );
      }
      yield LlmDone(finishReason: stopReason ?? 'stop');
    } catch (e) {
      yield LlmError(e.toString());
    } finally {
      if (httpClient == null) client.close();
    }
  }

  @override
  Future<List<double>> embed(String text) async => const [];

  /// toolChoice gaya OpenAI (`auto|none|required|<nama tool>`) → bentuk
  /// Anthropic (`auto`/`any`/`tool`). `none` tidak ada di Anthropic →
  /// null (field off wire; tools tetap terkirim, model bebas memilih).
  Object? _anthropicToolChoice(String choice) => switch (choice) {
    'auto' => const {'type': 'auto'},
    'required' => const {'type': 'any'},
    'none' => null,
    final name => {'type': 'tool', 'name': name},
  };

  /// Live model discovery via `GET /v1/models` (header `x-api-key`,
  /// `anthropic-version`) dengan pagination `next_page` (default endpoint
  /// hanya ~20 model per halaman). Fail-open: HTTP >= 400 atau error lain
  /// → daftar kosong, tidak pernah throw.
  @override
  Future<List<String>> discoverModels() async {
    final client = httpClient ?? http.Client();
    try {
      final models = <String>[];
      String? nextPage;
      for (var page = 0; page < 20; page++) {
        final res = await client
            .get(
              Uri.parse(
                '$baseUrl/v1/models${nextPage == null ? '' : '?page=$nextPage'}',
              ),
              headers: {
                'x-api-key': apiKey,
                'anthropic-version': '2023-06-01',
                'accept': 'application/json',
              },
            )
            .timeout(const Duration(seconds: 15));
        if (res.statusCode >= 400) return const [];
        final json = jsonDecode(decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
        final data = json['data'] as List<dynamic>?;
        models.addAll([
          for (final e in data ?? const [])
            if (e is Map && e['id'] is String) e['id'] as String,
        ]);
        if (json['has_more'] != true) break;
        nextPage = json['next_page'] as String?;
        if (nextPage == null || nextPage.isEmpty) break;
      }
      return models;
    } catch (_) {
      return const [];
    } finally {
      if (httpClient == null) client.close();
    }
  }
}

class _AnthropicPartialToolCall {
  _AnthropicPartialToolCall(this.id, this.name);
  final String id;
  final String name;
  String arguments = '';
}
