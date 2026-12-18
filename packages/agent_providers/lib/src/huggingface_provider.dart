import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

import 'model_discovery.dart';

/// HuggingFace provider adapter (plugin Hermes-parity).
///
/// OpenAI-compat via HuggingFace Router (`https://router.huggingface.co/v1`):
/// chat/completions streaming SSE + list models, Bearer token HF. Token dari
/// param [apiKey] atau env `HF_TOKEN` — fail-closed bila kosong (chat
/// menghasilkan [LlmError]).
class HuggingFaceProvider implements LlmProvider, ModelDiscovery {
  HuggingFaceProvider({
    String? apiKey,
    this.model = 'meta-llama/Llama-3.1-8B-Instruct',
    this.baseUrl = 'https://router.huggingface.co/v1',
    this.httpClient,
    this.requestTimeout = const Duration(seconds: 120),
  }) : apiKey = apiKey ?? Platform.environment['HF_TOKEN'];

  final String? apiKey;
  final String model;
  final String baseUrl;
  final http.Client? httpClient;
  final Duration requestTimeout;

  @override
  String get id => 'huggingface';

  @override
  Capabilities get capabilities =>
      const Capabilities(toolCalling: true, streaming: true, maxContext: 32768);

  @override
  Future<List<double>> embed(String text) async => const [];

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    if ((apiKey ?? '').trim().isEmpty) {
      yield const LlmError(
        'HuggingFace: token tidak ada. Set HF_TOKEN (fail-closed).',
        code: 'missing_token',
      );
      return;
    }
    final client = httpClient ?? http.Client();
    try {
      final messages = <Map<String, dynamic>>[];
      for (final m in req.messages) {
        final message = <String, dynamic>{
          'role': _mapRole(m.role),
          'content': m.content,
        };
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

      final body = <String, dynamic>{
        'model': req.model ?? model,
        'messages': messages,
        'max_tokens': req.maxTokens,
        'temperature': req.temperature ?? 0.7,
        'stream': true,
      }..removeWhere((key, value) => value == null);

      final res = await client
          .post(
            Uri.parse('$baseUrl/chat/completions'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${apiKey!}',
            },
            body: jsonEncode(body),
          )
          .timeout(requestTimeout);

      if (res.statusCode >= 400) {
        yield LlmError(
          'HuggingFace HTTP ${res.statusCode}: ${res.body}',
          code: '${res.statusCode}',
        );
        return;
      }

      final toolBuf = <int, _ToolCallBuffer>{};
      final lines = res.body.split('\n');
      for (final line in lines) {
        if (line.trim().isEmpty) continue;
        if (!line.startsWith('data: ')) continue;
        final dataStr = line.substring(6).trim();
        if (dataStr == '[DONE]') break;
        try {
          final json = jsonDecode(dataStr) as Map<String, dynamic>;
          final choices = json['choices'] as List<dynamic>? ?? [];
          for (final choice in choices) {
            final choiceMap = choice as Map<String, dynamic>;
            final delta = choiceMap['delta'] as Map<String, dynamic>?;
            if (delta == null) continue;
            if (delta.containsKey('content')) {
              yield LlmTextDelta(delta['content'] as String? ?? '');
            }
            if (delta.containsKey('tool_calls')) {
              final toolCalls = delta['tool_calls'] as List<dynamic>? ?? [];
              // Tool call streaming datang terfragmen antar chunk (id/name
              // di chunk pertama, arguments terpotong di chunk berikutnya);
              // dikumpulkan per index lalu di-emit utuh sebelum LlmDone.
              for (final tc in toolCalls) {
                final tcMap = tc as Map<String, dynamic>;
                final idx = (tcMap['index'] as num?)?.toInt() ?? 0;
                final function = tcMap['function'] as Map<String, dynamic>?;
                if (function == null) continue;
                final buf = toolBuf.putIfAbsent(idx, () => _ToolCallBuffer());
                buf.id = (tcMap['id'] as String?) ?? buf.id;
                buf.name = (function['name'] as String?) ?? buf.name;
                buf.arguments.write((function['arguments'] as String?) ?? '');
              }
            }
          }
        } catch (e) {
          yield LlmError('HuggingFace parse error: $e', code: 'parse_error');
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

      yield const LlmUsage(TokenUsage(prompt: 0, completion: 0, total: 0));
      yield const LlmDone();
    } catch (e) {
      yield LlmError('HuggingFace error: $e', code: 'network_error');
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

  /// Daftar model tersedia di router HF.
  /// Alias [listModels] untuk kontrak [ModelDiscovery]; fail-open ditangani
  /// pemanggil runtime (discoverProviderModels) sesuai kontrak interface.
  @override
  Future<List<String>> discoverModels() => listModels();

  Future<List<String>> listModels() async {
    if ((apiKey ?? '').trim().isEmpty) {
      throw StateError('HuggingFace: token tidak ada (set HF_TOKEN)');
    }
    final client = httpClient ?? http.Client();
    try {
      final res = await client
          .get(
            Uri.parse('$baseUrl/models'),
            headers: {'Authorization': 'Bearer ${apiKey!}'},
          )
          .timeout(requestTimeout);
      if (res.statusCode >= 400) {
        throw StateError('HuggingFace models API error: ${res.statusCode}');
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final data = json['data'] as List<dynamic>? ?? [];
      return data
          .map((m) => (m as Map<String, dynamic>)['id'] as String? ?? '')
          .where((id) => id.isNotEmpty)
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
