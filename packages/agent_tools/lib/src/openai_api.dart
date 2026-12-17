import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

/// OpenAI-compatible HTTP endpoint (Hermes-style API Server).
///
/// Exposes the agent as an OpenAI-format backend so any OpenAI-speaking
/// frontend (Open WebUI, LobeChat, LibreChat, …) can connect:
/// - `POST /v1/chat/completions` — streaming (SSE) and non-streaming.
/// - `POST /v1/responses` — Responses API surface (Codex / GPT-5.4+ clients),
///   streaming (SSE events `response.*`) and non-streaming.
/// - `GET /v1/models` — model list.
/// - `GET /health` — liveness, no auth.
///
/// All other routes require `Authorization: Bearer <apiKey>`. The server
/// binds to [OpenAiCompatConfig.host] (default loopback) only; exposing it
/// remotely is the host operator's responsibility (TLS/reverse proxy).

class OpenAiCompatConfig {
  const OpenAiCompatConfig({
    this.host = '127.0.0.1',
    this.port = 0,
    required this.apiKey,
    this.models = const ['tiko-agent'],
    this.requestTimeout = const Duration(minutes: 5),
  });

  final String host;
  final int port;

  /// Bearer token required on every endpoint except `/health`.
  final String apiKey;
  final List<String> models;
  final Duration requestTimeout;
}

/// One normalized chat message from the OpenAI payload.
class OpenAiChatMessage {
  const OpenAiChatMessage({required this.role, required this.content});

  final String role;
  final String content;
}

/// Decoded `/v1/chat/completions` request.
class OpenAiChatRequest {
  const OpenAiChatRequest({
    required this.model,
    required this.messages,
    this.maxTokens,
    this.temperature,
    this.stream = false,
  });

  final String model;
  final List<OpenAiChatMessage> messages;
  final int? maxTokens;
  final double? temperature;
  final bool stream;

  String get lastUserText {
    for (final m in messages.reversed) {
      if (m.role == 'user') return m.content;
    }
    return messages.isEmpty ? '' : messages.last.content;
  }

  String get systemText => messages
      .where((m) => m.role == 'system')
      .map((m) => m.content)
      .join('\n');
}

/// Host callback that runs the agent and returns the final answer text.
typedef OpenAiChatHandler = Future<String> Function(OpenAiChatRequest req);

/// HTTP server speaking the OpenAI chat-completions wire format.
class OpenAiCompatServer {
  OpenAiCompatServer({required this.config, required this.handler});

  final OpenAiCompatConfig config;
  final OpenAiChatHandler handler;

  HttpServer? _server;

  int get port => _server?.port ?? config.port;

  bool get isRunning => _server != null;

  Future<void> start() async {
    if (_server != null) return;
    _server = await HttpServer.bind(config.host, config.port);
    _server!.listen(
      (req) => _handle(req),
      onError: (Object _) {},
    );
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  Future<void> _handle(HttpRequest req) async {
    try {
      if (req.uri.path == '/health') {
        return await _json(req, 200, {'status': 'ok'});
      }
      if (!_authorized(req)) {
        return await _json(req, 401, {
          'error': {
            'message': 'Missing or invalid bearer token',
            'type': 'authentication_error',
          },
        });
      }
      final path = req.uri.path.replaceAll(RegExp(r'/+$'), '');
      if (req.method == 'GET' && path == '/v1/models') {
        return await _json(req, 200, {
          'object': 'list',
          'data': [
            for (final m in config.models)
              {'id': m, 'object': 'model', 'owned_by': 'tiko-agent'},
          ],
        });
      }
      if (req.method == 'POST' && path == '/v1/chat/completions') {
        return await _chatCompletions(req);
      }
      if (req.method == 'POST' && path == '/v1/responses') {
        return await _responses(req);
      }
      await _json(req, 404, {
        'error': {'message': 'Not found: ${req.uri.path}', 'type': 'invalid_request_error'},
      });
    } catch (e) {
      await _json(req, 500, {
        'error': {'message': e.toString(), 'type': 'server_error'},
      });
    }
  }

  bool _authorized(HttpRequest req) {
    final expected = config.apiKey;
    if (expected.isEmpty) return false; // No key configured -> deny (fail-closed)
    final header = req.headers.value('Authorization') ?? '';
    const prefix = 'Bearer ';
    if (!header.startsWith(prefix)) return false;
    return _constantTimeEquals(header.substring(prefix.length), expected);
  }

  /// Constant-time token comparison (auth parity with api_server/http_api).
  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < b.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<void> _chatCompletions(HttpRequest req) async {
    final body = await utf8.decoder.bind(req).join();
    final Map<String, dynamic> payload;
    try {
      payload = jsonDecode(body) as Map<String, dynamic>;
    } catch (_) {
      return await _json(req, 400, {
        'error': {'message': 'Invalid JSON body', 'type': 'invalid_request_error'},
      });
    }
    final request = _decodeRequest(payload);
    final id = 'chatcmpl-${_randomId()}';
    final created = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    if (request.stream) {
      req.response.headers
        ..contentType = ContentType('text', 'event-stream', charset: 'utf-8')
        ..set('Cache-Control', 'no-cache')
        ..set('Connection', 'keep-alive');
      final answer = await handler(request);
      for (final piece in _chunkText(answer)) {
        req.response.write('data: ${jsonEncode({
              'id': id,
              'object': 'chat.completion.chunk',
              'created': created,
              'model': request.model,
              'choices': [
                {
                  'index': 0,
                  'delta': {'content': piece},
                  'finish_reason': null,
                },
              ],
            })}\n\n');
        await req.response.flush();
      }
      req.response.write('data: ${jsonEncode({
            'id': id,
            'object': 'chat.completion.chunk',
            'created': created,
            'model': request.model,
            'choices': [
              {
                'index': 0,
                'delta': {},
                'finish_reason': 'stop',
              },
            ],
          })}\n\n');
      req.response.write('data: [DONE]\n\n');
      await req.response.close();
      return;
    }

    final answer = await handler(request);
    await _json(req, 200, {
      'id': id,
      'object': 'chat.completion',
      'created': created,
      'model': request.model,
      'choices': [
        {
          'index': 0,
          'message': {'role': 'assistant', 'content': answer},
          'finish_reason': 'stop',
        },
      ],
      'usage': {
        'prompt_tokens': _estimateTokens(request.lastUserText),
        'completion_tokens': _estimateTokens(answer),
        'total_tokens':
            _estimateTokens(request.lastUserText) + _estimateTokens(answer),
      },
    });
  }

  /// `POST /v1/responses` — Responses API wire format. Input dapat berupa
  /// string atau array item (`message` dengan content string/part,
  /// `function_call_output`). `instructions` dipetakan ke pesan system.
  Future<void> _responses(HttpRequest req) async {
    final body = await utf8.decoder.bind(req).join();
    final Map<String, dynamic> payload;
    try {
      payload = jsonDecode(body) as Map<String, dynamic>;
    } catch (_) {
      return await _json(req, 400, {
        'error': {'message': 'Invalid JSON body', 'type': 'invalid_request_error'},
      });
    }
    final OpenAiChatRequest request;
    try {
      request = _decodeResponsesRequest(payload);
    } on ArgumentError catch (e) {
      return await _json(req, 400, {
        'error': {'message': e.message.toString(), 'type': 'invalid_request_error'},
      });
    }
    final id = 'resp_${_randomId()}';
    final createdAt = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    final itemId = 'msg_${_randomId()}';
    Map<String, dynamic> responseEnvelope(String outputText) => {
          'id': id,
          'object': 'response',
          'created_at': createdAt,
          'status': 'completed',
          'model': request.model,
          'output': [
            {
              'type': 'message',
              'id': itemId,
              'role': 'assistant',
              'status': 'completed',
              'content': [
                {'type': 'output_text', 'text': outputText, 'annotations': []},
              ],
            },
          ],
          'output_text': outputText,
          'usage': {
            'input_tokens': _estimateTokens(request.lastUserText),
            'output_tokens': _estimateTokens(outputText),
            'total_tokens': _estimateTokens(request.lastUserText) +
                _estimateTokens(outputText),
          },
        };

    if (request.stream) {
      req.response.headers
        ..contentType = ContentType('text', 'event-stream', charset: 'utf-8')
        ..set('Cache-Control', 'no-cache')
        ..set('Connection', 'keep-alive');
      void sse(String event, Map<String, dynamic> data) {
        req.response.write('event: $event\ndata: ${jsonEncode(data)}\n\n');
      }

      final envelope = responseEnvelope('');
      sse('response.created', {
        'type': 'response.created',
        'response': envelope,
        'sequence_number': 0,
      });
      sse('response.output_item.added', {
        'type': 'response.output_item.added',
        'output_index': 0,
        'item': {
          'type': 'message',
          'id': itemId,
          'role': 'assistant',
          'status': 'in_progress',
          'content': [],
        },
        'sequence_number': 1,
      });
      final answer = await handler(request);
      var seq = 2;
      for (final piece in _chunkText(answer)) {
        sse('response.output_text.delta', {
          'type': 'response.output_text.delta',
          'item_id': itemId,
          'output_index': 0,
          'delta': piece,
          'sequence_number': seq++,
        });
        await req.response.flush();
      }
      final done = responseEnvelope(answer);
      sse('response.output_item.done', {
        'type': 'response.output_item.done',
        'output_index': 0,
        'item': (done['output'] as List).first,
        'sequence_number': seq++,
      });
      sse('response.completed', {
        'type': 'response.completed',
        'response': done,
        'sequence_number': seq,
      });
      await req.response.close();
      return;
    }

    final answer = await handler(request);
    await _json(req, 200, responseEnvelope(answer));
  }

  /// Dekode payload `/v1/responses` menjadi [OpenAiChatRequest] internal.
  /// Melempar [ArgumentError] bila input tidak valid (→ HTTP 400).
  OpenAiChatRequest _decodeResponsesRequest(Map<String, dynamic> payload) {
    final messages = <OpenAiChatMessage>[];
    final instructions = payload['instructions'];
    if (instructions is String && instructions.isNotEmpty) {
      messages.add(OpenAiChatMessage(role: 'system', content: instructions));
    }
    final input = payload['input'];
    if (input is String) {
      if (input.isEmpty) {
        throw ArgumentError('input must not be empty');
      }
      messages.add(OpenAiChatMessage(role: 'user', content: input));
    } else if (input is List) {
      for (final raw in input) {
        if (raw is! Map) continue;
        final type = raw['type']?.toString();
        if (type == 'function_call_output') {
          messages.add(OpenAiChatMessage(
            role: 'tool',
            content: raw['output']?.toString() ?? '',
          ));
          continue;
        }
        final role = raw['role']?.toString() ?? 'user';
        final content = raw['content'];
        String text;
        if (content is String) {
          text = content;
        } else if (content is List) {
          text = content
              .whereType<Map>()
              .map((p) => p['text']?.toString() ?? '')
              .where((t) => t.isNotEmpty)
              .join('\n');
        } else {
          text = '';
        }
        messages.add(OpenAiChatMessage(role: role, content: text));
      }
      if (messages.isEmpty ||
          messages.every((m) => m.role != 'user' || m.content.isEmpty)) {
        throw ArgumentError('input must contain at least one non-empty message');
      }
    } else {
      throw ArgumentError('input must be a string or an array of items');
    }
    return OpenAiChatRequest(
      model: payload['model'] as String? ?? config.models.first,
      messages: messages,
      maxTokens: (payload['max_output_tokens'] as num?)?.toInt(),
      temperature: (payload['temperature'] as num?)?.toDouble(),
      stream: payload['stream'] == true,
    );
  }

  OpenAiChatRequest _decodeRequest(Map<String, dynamic> payload) {
    final rawMessages = payload['messages'];
    if (rawMessages is! List || rawMessages.isEmpty) {
      throw ArgumentError('messages must be a non-empty array');
    }
    final messages = <OpenAiChatMessage>[];
    for (final raw in rawMessages) {
      if (raw is! Map) continue;
      messages.add(OpenAiChatMessage(
        role: raw['role'] as String? ?? 'user',
        content: raw['content'] as String? ?? '',
      ));
    }
    return OpenAiChatRequest(
      model: payload['model'] as String? ?? config.models.first,
      messages: messages,
      maxTokens: (payload['max_tokens'] as num?)?.toInt(),
      temperature: (payload['temperature'] as num?)?.toDouble(),
      stream: payload['stream'] == true,
    );
  }

  Future<void> _json(HttpRequest req, int status, Object body) async {
    req.response.headers.contentType = ContentType.json;
    req.response.statusCode = status;
    req.response.write(jsonEncode(body));
    await req.response.close();
  }

  static List<String> _chunkText(String text, {int chunkChars = 24}) {
    if (text.isEmpty) return const [];
    final chunks = <String>[];
    for (var i = 0; i < text.length; i += chunkChars) {
      chunks.add(text.substring(i, math.min(i + chunkChars, text.length)));
    }
    return chunks;
  }

  static int _estimateTokens(String text) =>
      text.isEmpty ? 0 : (text.length / 4).ceil();

  static String _randomId() {
    final rand = math.Random();
    return List.generate(
      12,
      (_) => '0123456789abcdef'[rand.nextInt(16)],
    ).join();
  }
}
