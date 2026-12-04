import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

void main() {
  mainResponses();
  Future<(OpenAiCompatServer, Uri)> startServer() async {
    final server = OpenAiCompatServer(
      config: const OpenAiCompatConfig(
          apiKey: 'test-key-123', models: ['tiko-agent']),
      handler: (req) async =>
          'balasan untuk: ${req.lastUserText}',
    );
    await server.start();
    return (server, Uri.parse('http://127.0.0.1:${server.port}'));
  }

  test('health endpoint is open without auth', () async {
    final (server, base) = await startServer();
    final res = await http.get(base.replace(path: '/health'));
    expect(res.statusCode, 200);
    expect(jsonDecode(res.body)['status'], 'ok');
    await server.stop();
  });

  test('missing bearer token is rejected', () async {
    final (server, base) = await startServer();
    final res = await http.post(base.replace(path: '/v1/chat/completions'),
        body: jsonEncode({'messages': []}),
        headers: {'Content-Type': 'application/json'});
    expect(res.statusCode, 401);
    expect(jsonDecode(res.body)['error']['type'], 'authentication_error');
    await server.stop();
  });

  test('models endpoint lists models', () async {
    final (server, base) = await startServer();
    final res = await http.get(base.replace(path: '/v1/models'),
        headers: {'Authorization': 'Bearer test-key-123'});
    expect(res.statusCode, 200);
    final data = jsonDecode(res.body)['data'] as List;
    expect(data.single['id'], 'tiko-agent');
    await server.stop();
  });

  test('non-streaming chat completion returns OpenAI format', () async {
    final (server, base) = await startServer();
    final res = await http.post(
      base.replace(path: '/v1/chat/completions'),
      headers: {
        'Authorization': 'Bearer test-key-123',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'model': 'tiko-agent',
        'messages': [
          {'role': 'system', 'content': 'kamu asisten'},
          {'role': 'user', 'content': 'halo dunia'},
        ],
      }),
    );
    expect(res.statusCode, 200);
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    expect(json['object'], 'chat.completion');
    expect((json['id'] as String).startsWith('chatcmpl-'), isTrue);
    final choice = (json['choices'] as List).single;
    expect(choice['message']['content'], 'balasan untuk: halo dunia');
    expect(json['usage']['total_tokens'], greaterThan(0));
    await server.stop();
  });

  test('streaming chat completion emits SSE chunks and [DONE]', () async {
    final (server, base) = await startServer();
    final client = http.Client();
    final req = http.Request(
      'POST',
      base.replace(path: '/v1/chat/completions'),
    )
      ..headers['Authorization'] = 'Bearer test-key-123'
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode({
        'model': 'tiko-agent',
        'stream': true,
        'messages': [
          {'role': 'user', 'content': 'stream tolong'},
        ],
      });
    final res = await client.send(req);
    expect(res.statusCode, 200);
    expect(res.headers['content-type'], contains('text/event-stream'));
    final body = await res.stream.transform(utf8.decoder).join();
    final lines = body
        .split('\n')
        .where((l) => l.startsWith('data: '))
        .map((l) => l.substring(6))
        .toList();
    expect(lines.last, '[DONE]');
    final chunks = lines
        .take(lines.length - 1)
        .map((l) => jsonDecode(l) as Map<String, dynamic>)
        .toList();
    final content = chunks
        .map((c) => ((c['choices'] as List).first
            as Map)['delta'] as Map)
        .map((d) => d['content'] as String? ?? '')
        .join();
    expect(content, 'balasan untuk: stream tolong');
    expect(
      (chunks.last['choices'] as List).first['finish_reason'],
      isNotNull,
    );
    client.close();
    await server.stop();
  });

  test('invalid json body returns 400', () async {
    final (server, base) = await startServer();
    final res = await http.post(base.replace(path: '/v1/chat/completions'),
        headers: {'Authorization': 'Bearer test-key-123'}, body: '{nope');
    expect(res.statusCode, 400);
    await server.stop();
  });

  test('handler failure returns 500 in OpenAI error format', () async {
    final server = OpenAiCompatServer(
      config: const OpenAiCompatConfig(apiKey: 'k'),
      handler: (req) async => throw StateError('boom'),
    );
    await server.start();
    final base = Uri.parse('http://127.0.0.1:${server.port}');
    final res = await http.post(
      base.replace(path: '/v1/chat/completions'),
      headers: {'Authorization': 'Bearer k'},
      body: jsonEncode({
        'messages': [
          {'role': 'user', 'content': 'x'},
        ],
      }),
    );
    expect(res.statusCode, 500);
    expect(jsonDecode(res.body)['error']['type'], 'server_error');
    await server.stop();
  });

  test('unknown path returns 404', () async {
    final (server, base) = await startServer();
    final res = await http.get(base.replace(path: '/v1/unknown'),
        headers: {'Authorization': 'Bearer test-key-123'});
    expect(res.statusCode, 404);
    await server.stop();
  });
}

void mainResponses() {
  Future<(OpenAiCompatServer, Uri)> startServer() async {
    final server = OpenAiCompatServer(
      config: const OpenAiCompatConfig(
          apiKey: 'test-key-123', models: ['tiko-agent']),
      handler: (req) async =>
          'balasan untuk: ${req.lastUserText} (sys: ${req.systemText})',
    );
    await server.start();
    return (server, Uri.parse('http://127.0.0.1:${server.port}'));
  }

  test('non-streaming response returns Responses API format', () async {
    final (server, base) = await startServer();
    final res = await http.post(
      base.replace(path: '/v1/responses'),
      headers: {
        'Authorization': 'Bearer test-key-123',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'model': 'tiko-agent',
        'instructions': 'jadilah ringkas',
        'input': 'halo dunia',
      }),
    );
    expect(res.statusCode, 200);
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    expect(body['object'], 'response');
    expect(body['status'], 'completed');
    final item = (body['output'] as List).single as Map<String, dynamic>;
    expect(item['type'], 'message');
    expect(item['role'], 'assistant');
    final part = (item['content'] as List).single as Map<String, dynamic>;
    expect(part['type'], 'output_text');
    expect(part['text'], contains('halo dunia'));
    expect(part['text'], contains('jadilah ringkas'));
    expect((body['usage'] as Map)['total_tokens'], greaterThan(0));
    await server.stop();
  });

  test('input array dengan part content dan function_call_output', () async {
    final (server, base) = await startServer();
    final res = await http.post(
      base.replace(path: '/v1/responses'),
      headers: {
        'Authorization': 'Bearer test-key-123',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'input': [
          {
            'type': 'message',
            'role': 'user',
            'content': [
              {'type': 'input_text', 'text': 'baris satu'},
              {'type': 'input_text', 'text': 'baris dua'},
            ],
          },
        ],
      }),
    );
    expect(res.statusCode, 200);
    final part = (((jsonDecode(res.body)['output'] as List)
            .single as Map)['content'] as List)
        .single as Map<String, dynamic>;
    expect(part['text'], contains('baris satu\nbaris dua'));
    await server.stop();
  });

  test('streaming response emits response.* SSE events', () async {
    final (server, base) = await startServer();
    final req = await HttpClient()
        .postUrl(base.replace(path: '/v1/responses'))
        .then((r) {
      r.headers.set(HttpHeaders.authorizationHeader, 'Bearer test-key-123');
      r.headers.contentType = ContentType.json;
      r.write(jsonEncode({'input': 'halo stream', 'stream': true}));
      return r.close();
    });
    expect(req.headers.contentType?.mimeType, 'text/event-stream');
    final body = await utf8.decoder.bind(req).join();
    expect(body, contains('event: response.created'));
    expect(body, contains('event: response.output_item.added'));
    expect(body, contains('event: response.output_text.delta'));
    expect(body, contains('"delta":"balasan untuk: halo'));
    expect(body, contains('event: response.output_item.done'));
    expect(body, contains('event: response.completed'));
    final completed = body
        .split('\n\n')
        .firstWhere((c) => c.contains('response.completed'));
    final dataLine =
        completed.split('\n').firstWhere((l) => l.startsWith('data: '));
    final response =
        (jsonDecode(dataLine.substring(6)) as Map)['response'] as Map;
    expect(response['output_text'], contains('halo stream'));
    expect(response['status'], 'completed');
    await server.stop();
  });

  test('empty input returns 400 invalid_request_error', () async {
    final (server, base) = await startServer();
    final res = await http.post(
      base.replace(path: '/v1/responses'),
      headers: {
        'Authorization': 'Bearer test-key-123',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'input': ''}),
    );
    expect(res.statusCode, 400);
    expect(jsonDecode(res.body)['error']['type'], 'invalid_request_error');
    await server.stop();
  });
}
