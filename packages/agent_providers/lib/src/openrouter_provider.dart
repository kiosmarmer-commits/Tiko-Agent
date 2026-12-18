import 'dart:async';
import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

import 'model_discovery.dart';

/// OpenRouter provider adapter.
/// Supports OpenRouter's API-compatible endpoints for accessing 200+ LLMs
///
/// API Documentation: https://openrouter.ai/docs
class OpenRouterProvider implements LlmProvider, ModelDiscovery {
  OpenRouterProvider({
    required this.apiKey,
    this.model = 'openai/gpt-4o-mini',
    this.baseUrl = 'https://openrouter.ai/api/v1',
    this.httpClient,
    this.requestTimeout = const Duration(seconds: 120),
    this.siteUrl,
    this.siteName,
    this.rateLimitTracker,
  });

  final String apiKey;
  final String model;
  final String baseUrl;
  final http.Client? httpClient;
  final Duration requestTimeout;
  final String? siteUrl;
  final String? siteName;

  /// Hermes `rate_limit_tracker`: header `x-ratelimit-*` OpenRouter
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
  String get id => 'openrouter';

  @override
  Capabilities get capabilities => const Capabilities(
    toolCalling: true,
    streaming: true,
    maxContext: 131072,
  );

  @override
  Future<List<double>> embed(String text) async => const [];

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    final client = httpClient ?? http.Client();
    try {
      // Convert AgentCore messages to OpenRouter (OpenAI-compatible) format
      final messages = <Map<String, dynamic>>[];
      for (final m in req.messages) {
        final message = <String, dynamic>{
          'role': _mapRole(m.role),
          'content': m.content,
        };
        // Add tool calls if present
        if (m.toolCalls != null && m.toolCalls!.isNotEmpty) {
          message['tool_calls'] = [
            for (final tc in m.toolCalls!)
              {
                'id': tc.id,
                'type': 'function',
                'function': {'name': tc.name, 'arguments': jsonEncode(tc.args)},
              },
          ];
        }
        messages.add(message);
      }

      // Build request body
      final body = <String, dynamic>{
        'model': req.model ?? model,
        'messages': messages,
        'max_tokens': req.maxTokens,
        'temperature': req.temperature ?? 0.7,
        'stream': true,
      };

      // Add OpenRouter-specific headers
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $apiKey',
      };
      if (siteUrl != null) headers['HTTP-Referer'] = siteUrl!;
      if (siteName != null) headers['X-Title'] = siteName!;

      // Remove null values
      body.removeWhere((key, value) => value == null);

      final uri = Uri.parse('$baseUrl/chat/completions');
      final res = await client
          .post(uri, headers: headers, body: jsonEncode(body))
          .timeout(requestTimeout);
      _captureRateLimit(res.headers);

      if (res.statusCode >= 400) {
        yield LlmError(
          'OpenRouter HTTP ${res.statusCode}: ${res.body}',
          code: '${res.statusCode}',
        );
        return;
      }

      // Parse streaming response (Server-Sent Events)
      final lines = res.body.split('\n');
      // Tool call streaming datang terfragmen antar chunk (id/name di chunk
      // pertama, arguments terpotong di chunk berikutnya); dikumpulkan per
      // index lalu di-emit utuh sebelum LlmDone.
      final toolBuf = <int, _ToolCallBuffer>{};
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
                // Handle text delta
                final content = delta['content'] as String?;
                if (content != null && content.isNotEmpty) {
                  yield LlmTextDelta(content);
                }
                // Handle tool call fragments
                if (delta.containsKey('tool_calls')) {
                  final toolCalls = delta['tool_calls'] as List<dynamic>? ?? [];
                  for (final tc in toolCalls) {
                    final tcMap = tc as Map<String, dynamic>;
                    final idx = (tcMap['index'] as num?)?.toInt() ?? 0;
                    final function = tcMap['function'] as Map<String, dynamic>?;
                    if (function == null) continue;
                    final buf = toolBuf.putIfAbsent(
                      idx,
                      () => _ToolCallBuffer(),
                    );
                    buf.id = (tcMap['id'] as String?) ?? buf.id;
                    buf.name = (function['name'] as String?) ?? buf.name;
                    buf.arguments.write(
                      (function['arguments'] as String?) ?? '',
                    );
                  }
                }
              }
            }
          } catch (e) {
            yield LlmError('OpenRouter parse error: $e', code: 'parse_error');
          }
        }
      }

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

      // Note: Usage is typically sent in the final chunk
      yield const LlmUsage(TokenUsage(prompt: 0, completion: 0, total: 0));
      yield const LlmDone();
    } catch (e) {
      yield LlmError('OpenRouter error: $e', code: 'network_error');
    } finally {
      if (httpClient == null) client.close();
    }
  }

  String _mapRole(String role) {
    switch (role) {
      case 'user':
        return 'user';
      case 'assistant':
        return 'assistant';
      case 'system':
        return 'system';
      case 'tool':
        return 'tool';
      default:
        return 'user';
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
            Uri.parse('$baseUrl/models'),
            headers: {'Authorization': 'Bearer $apiKey'},
          )
          .timeout(requestTimeout);

      if (res.statusCode >= 400) {
        throw Exception('OpenRouter models API error: ${res.statusCode}');
      }

      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final data = json['data'] as List<dynamic>? ?? [];
      return data
          .map((m) => (m as Map<String, dynamic>)['id'] as String)
          .toList();
    } finally {
      if (httpClient == null) client.close();
    }
  }
}

/// Akumulator fragmen tool call streaming per index chunk OpenRouter.
final class _ToolCallBuffer {
  String id = '';
  String name = '';
  final StringBuffer arguments = StringBuffer();
}
