import 'dart:async';
import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

import 'bounded_error_body.dart';
import 'model_discovery.dart';

/// Gemini generateContent adapter (paritas Hermes `gemini_adapter`).
///
/// Paritas penuh dengan transport lain: streaming SSE
/// (`:streamGenerateContent?alt=sse`), tool calling (`functionCall` /
/// `functionResponse`), vision (`inline_data` base64), reasoning
/// (`generationConfig.thinkingConfig.thinkingBudget` dari effort request),
/// embeddings (`:embedContent`), dan model override per-request
/// (`req.model`).
class GeminiProvider implements LlmProvider, ModelDiscovery {
  GeminiProvider({
    required this.apiKey,
    this.model = 'gemini-2.0-flash',
    this.embeddingModel = 'text-embedding-004',
    this.baseUrl = 'https://generativelanguage.googleapis.com/v1beta',
    this.httpClient,
    this.rateLimitTracker,
  });

  final String apiKey;
  final String model;

  /// Root API Gemini (override untuk tests / endpoint proxy).
  final String baseUrl;

  /// Model embedding terpisah (Gemini memakai keluarga model berbeda untuk
  /// embedding, bukan model chat; mis. `text-embedding-004`).
  final String embeddingModel;
  final http.Client? httpClient;

  /// Hermes `rate_limit_tracker`: header `x-ratelimit-*` dari setiap respons
  /// dicatat ke tracker bersama untuk /usage. Null = tidak dilacak.
  final RateLimitTracker? rateLimitTracker;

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
  String get id => 'gemini';

  @override
  Capabilities get capabilities => const Capabilities(
    toolCalling: true,
    streaming: true,
    maxContext: 1000000,
  );

  Uri _generateUri(String modelId, {required bool stream}) => Uri.parse(
    '$baseUrl/models/'
    '${Uri.encodeComponent(modelId)}'
    '${stream ? ':streamGenerateContent?alt=sse' : ':generateContent'}',
  );

  /// API key dikirim melalui header agar tidak masuk URL, access log, atau
  /// tracing yang merekam query string.
  Map<String, String> get _apiKeyHeaders => {'x-goog-api-key': apiKey};

  Map<String, String> get _jsonHeaders => {
    'Content-Type': 'application/json',
    ..._apiKeyHeaders,
  };

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    final body = _buildBody(req);
    final modelId = req.model ?? model;
    if (req.stream) {
      yield* _streamChat(modelId, body);
    } else {
      yield* _nonStreamChat(modelId, body);
    }
  }

  /// Salinan provider dengan model berbeda (paritas model picker
  /// OpenAiCompatProvider).
  GeminiProvider withModel(String model) => GeminiProvider(
    apiKey: apiKey,
    model: model,
    embeddingModel: embeddingModel,
    baseUrl: baseUrl,
    httpClient: httpClient,
    rateLimitTracker: rateLimitTracker,
  );

  Map<String, dynamic> _buildBody(ChatRequest req) {
    final contents = <Map<String, dynamic>>[];
    String? system;
    for (final m in req.messages) {
      if (m.role == 'system') {
        // System instruction resmi Gemini (bukan prepend teks user).
        system = (system == null) ? m.content : '$system\n${m.content}';
        continue;
      }
      // Hasil tool (role 'tool' + name dari context_builder) → part
      // functionResponse dalam pesan user (bentuk yang didokumentasikan
      // ai.google.dev; API juga menerima role 'function').
      if (m.role == 'tool') {
        contents.add({
          'role': 'user',
          'parts': [
            {
              'functionResponse': {
                'name': m.name ?? '',
                'response': {'result': m.content},
              },
            },
          ],
        });
        continue;
      }
      // Model dengan toolCalls pending → part functionCall.
      if (m.role == 'assistant' &&
          m.toolCalls != null &&
          m.toolCalls!.isNotEmpty) {
        contents.add({
          'role': 'model',
          'parts': [
            if (m.content.isNotEmpty) {'text': m.content},
            for (final c in m.toolCalls!)
              {
                'functionCall': {'name': c.name, 'args': c.args},
                // Signature harus dikembalikan di part level agar Google
                // tidak menolak follow-up function call (HTTP 400).
                if (c.thoughtSignature != null)
                  'thoughtSignature': c.thoughtSignature,
              },
          ],
        });
        continue;
      }
      final imgs = m.images;
      final parts = <Map<String, dynamic>>[
        {'text': m.content},
        // Vision Gemini: inline_data base64 per gambar.
        if (m.role == 'user' && imgs != null)
          for (final img in imgs)
            {
              'inline_data': {'mime_type': img.mime, 'data': img.base64},
            },
      ];
      contents.add({
        'role': m.role == 'assistant' ? 'model' : 'user',
        'parts': parts,
      });
    }

    final budget = geminiThinkingBudgetFor(req.reasoningEffort);
    final toolConfig = (req.toolChoice == null || req.tools.isEmpty)
        ? null
        : _geminiToolConfig(req.toolChoice!);
    return {
      'contents': contents,
      if (system != null)
        'systemInstruction': {
          'parts': [
            {'text': system},
          ],
        },
      if (req.tools.isNotEmpty)
        'tools': [
          {
            'functionDeclarations': [
              for (final t in req.tools)
                {
                  'name': t.name,
                  'description': t.description,
                  'parameters': t.inputSchema,
                },
            ],
          },
        ],
      if (toolConfig != null) 'tool_config': toolConfig,
      if (budget != null)
        'generationConfig': {
          'thinkingConfig': {'thinkingBudget': budget},
        },
    };
  }

  Stream<LlmEvent> _nonStreamChat(
    String modelId,
    Map<String, dynamic> body,
  ) async* {
    final client = httpClient ?? http.Client();
    try {
      final res = await client.post(
        _generateUri(modelId, stream: false),
        headers: _jsonHeaders,
        body: jsonEncode(body),
      );
      _captureRateLimit(res.headers);
      if (res.statusCode >= 400) {
        yield LlmError(
          'Gemini HTTP ${res.statusCode}: ${decodeHttpResponseText(res.bodyBytes, res.headers)}',
          code: '${res.statusCode}',
        );
        return;
      }
      final json = jsonDecode(decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
      yield* _parseCandidates(json);
      yield* _parseUsageMetadata(json);
      yield const LlmDone();
    } catch (e) {
      yield LlmError('Gemini respons tidak valid: $e');
    } finally {
      if (httpClient == null) client.close();
    }
  }

  /// Parsing kandidat generateContent: text parts → LlmTextDelta,
  /// functionCall parts → LlmToolCall.
  Stream<LlmEvent> _parseCandidates(Map<String, dynamic> json) async* {
    final candidates = json['candidates'] as List<dynamic>? ?? const [];
    if (candidates.isEmpty) return;
    final content =
        (candidates.first as Map)['content'] as Map<String, dynamic>?;
    final parts = content?['parts'] as List<dynamic>? ?? const [];
    for (final p in parts) {
      final part = p as Map<String, dynamic>;
      final text = part['text'] as String?;
      if (text != null && text.isNotEmpty) {
        yield LlmTextDelta(text);
        continue;
      }
      final call = part['functionCall'] as Map<String, dynamic>?;
      if (call != null) {
        yield LlmToolCall(
          ToolCall(
            id: 'call_${call['name'] ?? ''}',
            name: call['name'] as String? ?? '',
            args:
                (call['args'] as Map<String, dynamic>?) ??
                const <String, dynamic>{},
            thoughtSignature:
                part['thoughtSignature'] as String? ??
                part['thought_signature'] as String? ??
                call['thoughtSignature'] as String? ??
                call['thought_signature'] as String?,
          ),
        );
      }
    }
  }

  Stream<LlmEvent> _parseUsageMetadata(Map<String, dynamic> json) async* {
    final u = json['usageMetadata'] as Map<String, dynamic>?;
    if (u == null) return;
    final prompt = (u['promptTokenCount'] as num?)?.toInt() ?? 0;
    final completion = (u['candidatesTokenCount'] as num?)?.toInt() ?? 0;
    if (prompt == 0 && completion == 0) return;
    yield LlmUsage(
      TokenUsage(
        prompt: prompt,
        completion: completion,
        total: (u['totalTokenCount'] as num?)?.toInt() ?? prompt + completion,
      ),
    );
  }

  Stream<LlmEvent> _streamChat(
    String modelId,
    Map<String, dynamic> body,
  ) async* {
    final client = httpClient ?? http.Client();
    try {
      final request = http.Request('POST', _generateUri(modelId, stream: true))
        ..headers.addAll(_jsonHeaders)
        ..body = jsonEncode(body);
      final response = await client
          .send(request)
          .timeout(const Duration(hours: 1));
      _captureRateLimit(response.headers);
      if (response.statusCode >= 400) {
        final errBody = await readStreamedErrorBody(response);
        yield LlmError(
          'Gemini HTTP ${response.statusCode}: $errBody',
          code: '${response.statusCode}',
        );
        return;
      }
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
          yield* _parseCandidates(json);
          yield* _parseUsageMetadata(json);
        } catch (_) {
          // skip malformed SSE lines (best-effort)
        }
      }
      yield const LlmDone();
    } catch (e) {
      yield LlmError(e.toString());
    } finally {
      if (httpClient == null) client.close();
    }
  }

  /// Embedding via `models/{embeddingModel}:embedContent`; API key tetap
  /// dikirim hanya pada header `x-goog-api-key`.
  @override
  Future<List<double>> embed(String text) async {
    final client = httpClient ?? http.Client();
    try {
      final uri = Uri.parse(
        '$baseUrl/models/'
        '${Uri.encodeComponent(embeddingModel)}:embedContent',
      );
      final res = await client.post(
        uri,
        headers: _jsonHeaders,
        body: jsonEncode({
          'content': {
            'parts': [
              {'text': text},
            ],
          },
        }),
      );
      if (res.statusCode >= 400) return const [];
      final json = jsonDecode(decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
      final embedding = json['embedding'] as Map<String, dynamic>?;
      final values = embedding?['values'] as List<dynamic>?;
      return values?.map((e) => (e as num).toDouble()).toList() ?? const [];
    } catch (_) {
      return const [];
    } finally {
      if (httpClient == null) client.close();
    }
  }

  /// Live model discovery via `GET /v1beta/models?pageSize=1000` (models.list
  /// native Gemini); API key dikirim pada header `x-goog-api-key`. Nama
  /// `models/gemini-2.0-flash` dipangkas prefiksnya
  /// agar konsisten dengan id model di wire `:generateContent`. Fail-open:
  /// HTTP >= 400 atau error lain → daftar kosong, tidak pernah throw.
  @override
  Future<List<String>> discoverModels() async {
    final client = httpClient ?? http.Client();
    try {
      final res = await client
          .get(
            Uri.parse('$baseUrl/models?pageSize=1000'),
            headers: {
              'accept': 'application/json',
              ..._apiKeyHeaders,
            },
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode >= 400) return const [];
      final json = jsonDecode(decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
      final models = json['models'] as List<dynamic>?;
      return [
        for (final e in models ?? const [])
          if (e is Map && e['name'] is String && _supportsGenerateContent(e))
            (e['name'] as String).replaceFirst(RegExp('^models/'), ''),
      ];
    } catch (_) {
      return const [];
    } finally {
      if (httpClient == null) client.close();
    }
  }
}

/// Kosakata effort → `thinkingBudget` Gemini (2.5+; `none` → 0 = disable
/// eksplisit pada model yang mengizinkan; level tak dikenal → field off
/// wire, tidak pernah dikarang).
const Map<String, int> geminiThinkingBudget = {
  'none': 0,
  'minimal': 512,
  'low': 1024,
  'medium': 4096,
  'high': 8192,
  'xhigh': 16384,
  'max': 16384,
  'ultra': 16384,
};

/// Effort → `thinkingBudget` Gemini (effort kosong/tak dikenal → null:
/// field off wire).
int? geminiThinkingBudgetFor(String? effort) {
  final e = (effort ?? '').trim().toLowerCase();
  if (e.isEmpty) return null;
  return geminiThinkingBudget[e];
}

/// Hanya model berkemampuan `generateContent` yang layak jadi pilihan
/// chat; model embedding/AQA/tuned difilter keluar. Field tidak ada →
/// model diterima (fail-open, beberapa varian endpoint menghilangkannya).
bool _supportsGenerateContent(dynamic entry) {
  final methods = entry['supportedGenerationMethods'];
  return methods is! List || methods.contains('generateContent');
}

/// toolChoice gaya OpenAI (`auto|none|required|<nama tool>`) →
/// `tool_config.function_calling_config` Gemini. Nama tool spesifik →
/// mode ANY + `allowed_function_names`.
Object? _geminiToolConfig(String choice) => switch (choice) {
  'auto' => const {
    'function_calling_config': {'mode': 'AUTO'},
  },
  'none' => const {
    'function_calling_config': {'mode': 'NONE'},
  },
  'required' => const {
    'function_calling_config': {'mode': 'ANY'},
  },
  final name => {
    'function_calling_config': {
      'mode': 'ANY',
      'allowed_function_names': [name],
    },
  },
};
