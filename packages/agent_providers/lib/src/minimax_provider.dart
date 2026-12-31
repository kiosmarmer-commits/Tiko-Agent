import 'dart:async';
import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

import 'model_discovery.dart';
import 'openai_compat_wire.dart';

/// MiniMax AI provider adapter.
/// Supports MiniMax's API-compatible endpoints
///
/// API Documentation: https://api.minimax.chat/docs
class MiniMaxProvider implements LlmProvider, ModelDiscovery {
  MiniMaxProvider({
    required this.apiKey,
    this.model = 'abab6-chat',
    this.baseUrl = 'https://api.minimax.chat',
    this.httpClient,
    this.requestTimeout = const Duration(seconds: 120),
  });

  final String apiKey;
  final String model;
  final String baseUrl;
  final http.Client? httpClient;
  final Duration requestTimeout;

  @override
  String get id => 'minimax';

  @override
  Capabilities get capabilities =>
      const Capabilities(toolCalling: true, streaming: true, maxContext: 32768);

  @override
  Future<List<double>> embed(String text) async => const [];

  String get _apiRoot {
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return base.endsWith('/v1') ? base : '$base/v1';
  }

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    final client = httpClient ?? http.Client();
    try {
      final messages = openAiCompatMessages(req.messages);

      final body = <String, dynamic>{
        'model': req.model ?? model,
        'stream': true,
        'messages': messages,
        'temperature': req.temperature ?? 0.7,
        'max_tokens': req.maxTokens,
      };

      addOpenAiCompatToolFields(body, req);
      body.removeWhere((key, value) => value == null);

      final uri = Uri.parse('$_apiRoot/chat/completions');
      final res = await client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $apiKey',
            },
            body: jsonEncode(body),
          )
          .timeout(requestTimeout);

      if (res.statusCode >= 400) {
        yield LlmError(
          'MiniMax HTTP ${res.statusCode}: ${decodeHttpResponseText(res.bodyBytes, res.headers)}',
          code: '${res.statusCode}',
        );
        return;
      }

      // Parse streaming response
      final toolBuf = <int, _ToolCallBuffer>{};
      final lines = decodeHttpResponseText(res.bodyBytes, res.headers).split('\n');
      for (final line in lines) {
        if (line.trim().isEmpty) continue;
        if (line.startsWith('data: ')) {
          final dataStr = line.substring(6).trim();
          if (dataStr == '[DONE]') break;
          try {
            final json = jsonDecode(dataStr) as Map<String, dynamic>;
            final choices = json['choices'] as List<dynamic>? ?? [];
            for (final choice in choices) {
              final choiceMap = choice as Map<String, dynamic>;
              final delta = choiceMap['delta'] as Map<String, dynamic>?;
              if (delta != null) {
                final text = delta['content'] ?? delta['text'];
                if (text is String && text.isNotEmpty) {
                  yield LlmTextDelta(text);
                }
                final toolCalls =
                    (delta['tool_calls'] ?? delta['function_calls'])
                        as List<dynamic>? ??
                    [];
                for (final tc in toolCalls) {
                  final tcMap = tc as Map<String, dynamic>;
                  final function =
                      tcMap['function'] as Map<String, dynamic>? ?? {};
                  final idx = (tcMap['index'] as num?)?.toInt() ?? 0;
                  final buf = toolBuf.putIfAbsent(
                    idx,
                    () => _ToolCallBuffer(),
                  );
                  buf.id = (tcMap['id'] as String?) ?? buf.id;
                  buf.name =
                      (tcMap['name'] as String?) ??
                      (function['name'] as String?) ??
                      buf.name;
                  final arguments =
                      tcMap['arguments'] ?? function['arguments'];
                  if (arguments is String) buf.arguments.write(arguments);
                }
              }
            }
          } catch (e) {
            yield LlmError('MiniMax parse error: $e', code: 'parse_error');
          }
        }
      }

      // Note: Usage is typically sent in the final chunk
      for (final buf in toolBuf.values) {
        Map<String, dynamic> args;
        try {
          args = buf.arguments.isEmpty
              ? <String, dynamic>{}
              : jsonDecode(buf.arguments.toString()) as Map<String, dynamic>;
        } catch (_) {
          args = {'_raw': buf.arguments.toString()};
        }
        yield LlmToolCall(ToolCall(id: buf.id, name: buf.name, args: args));
      }

      yield const LlmUsage(TokenUsage(prompt: 0, completion: 0, total: 0));
      yield const LlmDone();
    } catch (e) {
      yield LlmError('MiniMax error: $e', code: 'network_error');
    } finally {
      if (httpClient == null) client.close();
    }
  }

  /// List available models from the API
  /// Alias [listModels] untuk kontrak [ModelDiscovery]; fail-open ditangani
  /// pemanggil runtime (discoverProviderModels) sesuai kontrak interface.
  @override
  Future<List<String>> discoverModels() => listModels();

  Future<List<String>> listModels() async {
    final client = httpClient ?? http.Client();
    try {
      final res = await client
          .get(
            Uri.parse('$_apiRoot/models'),
            headers: {'Authorization': 'Bearer $apiKey'},
          )
          .timeout(requestTimeout);

      if (res.statusCode >= 400) {
        throw Exception('MiniMax models API error: ${res.statusCode}');
      }

      final json = jsonDecode(decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
      final data = json['data'] as List<dynamic>? ?? [];
      return data
          .map((m) => (m as Map<String, dynamic>)['id'] as String)
          .toList();
    } finally {
      if (httpClient == null) client.close();
    }
  }
}

/// Akumulator fragmen tool call streaming per index chunk (tool call
/// streaming datang terpotong antar chunk SSE).
final class _ToolCallBuffer {
  String id = '';
  String name = '';
  final StringBuffer arguments = StringBuffer();
}
