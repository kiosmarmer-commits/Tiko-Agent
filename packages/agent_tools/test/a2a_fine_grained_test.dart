import 'dart:async';
import 'dart:convert';

import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

void main() {
  /// POST JSON-RPC dengan Accept SSE; return (raw, list event data per baris).
  Future<(String, List<String>)> postSse(String base, String body) async {
    final resp = await http
        .post(
          Uri.parse('$base/'),
          headers: {
            'content-type': 'application/json',
            'accept': 'text/event-stream',
          },
          body: body,
        )
        .timeout(const Duration(seconds: 15));
    final raw = resp.body;
    final events = [
      for (final line in raw.split('\n'))
        if (line.startsWith('data: ')) line.substring(6),
    ];
    return (raw, events);
  }

  String rpc(String method, Map<String, dynamic> params) => jsonEncode({
        'jsonrpc': '2.0',
        'id': 1,
        'method': method,
        'params': params,
      });

  Map<String, dynamic> sendParams(String text) => {
        'message': {
          'role': 'user',
          'parts': [
            {'kind': 'text', 'text': text},
          ],
        },
      };

  /// Ekstrak payload `data.parts[0].data` dari semua status-update working.
  List<Map<String, dynamic>> progressPayloads(List<String> events) {
    final out = <Map<String, dynamic>>[];
    for (final e in events) {
      final decoded = jsonDecode(e);
      if (decoded is! Map<String, dynamic>) continue;
      final result = decoded['result'];
      if (result is! Map<String, dynamic>) continue;
      final status = result['status'];
      if (status is! Map<String, dynamic>) continue;
      if (status['state'] != 'working') continue;
      final message = status['message'];
      if (message is! Map<String, dynamic>) continue;
      final parts = message['parts'];
      if (parts is! List || parts.isEmpty) continue;
      final p = parts.first;
      if (p is Map<String, dynamic> &&
          p['kind'] == 'data' &&
          p['data'] is Map<String, dynamic>) {
        out.add(p['data'] as Map<String, dynamic>);
      }
    }
    return out;
  }

  test('fineGrainedHandler: tool_start + delta teks dipancarkan via SSE', () async {
    final server = A2aHttpServer(
      fineGrainedHandler: (text, {String? taskId, A2aProgressSink? progress}) async {
        progress!.phase('menganalisa');
        progress.toolStart('web_search');
        progress.textDelta('ha' * 80);
        progress.textDelta('selesai-');
        return 'jawaban final';
      },
      port: 0,
    );
    await server.serve();
    addTearDown(server.close);
    final base = 'http://127.0.0.1:${server.boundPort}';

    final (raw, events) = await postSse(base, rpc('message/stream', sendParams('halo')));
    expect(raw, contains('completed'));

    final payloads = progressPayloads(events);
    expect(
      payloads.contains({'progress': 'phase', 'label': 'menganalisa'}),
      isTrue,
    );
    expect(
      payloads.contains({'progress': 'tool_start', 'tool': 'web_search'}),
      isTrue,
    );
    // Buffer 160 karakter (>= 120) ter-flush otomatis; sisa 9 karakter
    // ter-flush sebelum artifact (tidak hilang).
    expect(
      payloads.contains({'progress': 'text', 'text': 'ha' * 80}),
      isTrue,
    );
    expect(
      payloads.contains({'progress': 'text', 'text': 'selesai-'}),
      isTrue,
    );

    // Event terminal tetap benar.
    final last = jsonDecode(events.last) as Map<String, dynamic>;
    expect(((last['result'] as Map)['status'] as Map)['state'], 'completed');
    final artifact = events
        .map(jsonDecode)
        .whereType<Map<String, dynamic>>()
        .where((e) => (e['result'] as Map)['kind'] == 'artifact-update')
        .first;
    expect(
      ((((artifact['result'] as Map)['artifact'] as Map)['parts'] as List)
          .first as Map)['text'],
      'jawaban final',
    );
  });

  test('handler lama tetap dipakai bila fineGrainedHandler null', () async {
    final server = A2aHttpServer(
      handler: (text, {String? taskId}) async => 'dari-handler-lama',
      port: 0,
    );
    await server.serve();
    addTearDown(server.close);
    final base = 'http://127.0.0.1:${server.boundPort}';

    final (raw, _) = await postSse(base, rpc('message/stream', sendParams('halo')));
    expect(raw, contains('dari-handler-lama'));
    // Tanpa fine-grained → tidak ada event progres data.
    final events = [
      for (final line in raw.split('\n'))
        if (line.startsWith('data: ')) line.substring(6),
    ];
    expect(progressPayloads(events), isEmpty);
  });

  test('message/send non-streaming: fineGrainedHandler dipakai, sink null', () async {
    A2aProgressSink? received;
    final server = A2aHttpServer(
      fineGrainedHandler: (text, {String? taskId, A2aProgressSink? progress}) async {
        received = progress;
        return 'ok-nonstream';
      },
      port: 0,
    );
    await server.serve();
    addTearDown(server.close);
    final base = 'http://127.0.0.1:${server.boundPort}';

    final resp = await http.post(
      Uri.parse('$base/'),
      headers: {'content-type': 'application/json'},
      body: rpc('message/send', sendParams('halo')),
    );
    expect(resp.body, contains('ok-nonstream'));
    expect(received, isNull);
  });

  test('A2aHttpServer tanpa handler mana pun gagal assert', () {
    expect(
      () => A2aHttpServer(port: 0),
      throwsA(isA<AssertionError>()),
    );
  });
}
