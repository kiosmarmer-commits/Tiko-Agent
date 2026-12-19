// docs/128 — endpoint DLQ scheduler: `GET /v1/jobs/dead-letters`,
// `POST /v1/jobs/<id>/dead-letter/replay`, `POST /v1/jobs/<id>/dead-letter/discard`.
// Callback null → 501 fail-closed; StateError store diterjemahkan host menjadi
// 404 (tidak ada) / 409 (delivery pending).
import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

void main() {
  Future<(int, Map<String, dynamic>)> call(
    HttpApiServer server,
    String method,
    String path,
  ) async {
    final client = HttpClient();
    try {
      final request = await client.openUrl(
        method,
        Uri.parse('http://127.0.0.1:${server.boundPort}$path'),
      );
      request.headers.set(
        'authorization',
        'Bearer manager-token-0123456789abcdef',
      );
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      return (
        response.statusCode,
        body.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(body) as Map<String, dynamic>,
      );
    } finally {
      client.close();
    }
  }

  test('tanpa callback → 501 fail-closed', () async {
    final server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
    );
    await server.start();
    addTearDown(server.stop);

    final (listStatus, listBody) =
        await call(server, 'GET', '/v1/jobs/dead-letters');
    expect(listStatus, 501);
    expect(listBody['code'], 'not_implemented');

    final (replayStatus, _) = await call(
        server, 'POST', '/v1/jobs/job-1/dead-letter/replay');
    expect(replayStatus, 501);

    final (discardStatus, _) = await call(
        server, 'POST', '/v1/jobs/job-1/dead-letter/discard');
    expect(discardStatus, 501);
  });

  test('dengan callback: list/replay/discard + validasi id + 409', () async {
    final replayed = <String>[];
    final discarded = <String>[];
    final server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      deadLettersProvider: () async => [
        {
          'job_id': 'job-1',
          'run_id': 'run-dlq',
          'text': 'output penting',
          'error': 'gateway down',
        },
      ],
      replayDeadLetter: (id) async {
        if (id == 'job-busy') {
          throw ApiRequestException(409, 'conflict', 'delivery pending');
        }
        if (id != 'job-1') {
          throw ApiRequestException(404, 'not_found', 'unknown job');
        }
        replayed.add(id);
      },
      discardDeadLetter: (id) async => discarded.add(id),
    );
    await server.start();
    addTearDown(server.stop);

    final (listStatus, listBody) =
        await call(server, 'GET', '/v1/jobs/dead-letters');
    expect(listStatus, 200);
    final deadLetters = listBody['dead_letters'] as List;
    expect(deadLetters, hasLength(1));
    expect(deadLetters.single['run_id'], 'run-dlq');

    final (replayStatus, replayBody) = await call(
        server, 'POST', '/v1/jobs/job-1/dead-letter/replay');
    expect(replayStatus, 200);
    expect(replayBody['replayed'], isTrue);
    expect(replayed, ['job-1']);

    final (notFoundStatus, _) = await call(
        server, 'POST', '/v1/jobs/asing/dead-letter/replay');
    expect(notFoundStatus, 404);

    final (conflictStatus, _) = await call(
        server, 'POST', '/v1/jobs/job-busy/dead-letter/replay');
    expect(conflictStatus, 409);

    final (badIdStatus, _) = await call(
        server, 'POST', '/v1/jobs/a/b/dead-letter/replay');
    expect(badIdStatus, 400);

    final (discardStatus, discardBody) = await call(
        server, 'POST', '/v1/jobs/job-1/dead-letter/discard');
    expect(discardStatus, 200);
    expect(discardBody['discarded'], isTrue);
    expect(discarded, ['job-1']);
  });
}
