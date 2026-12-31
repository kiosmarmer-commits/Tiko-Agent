import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  late HttpServer external;
  late Directory temporary;
  late TikoRuntime runtime;

  setUp(() async {
    external = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    external.listen((request) async {
      if (request.method == 'POST' &&
          request.uri.path == '/memories/search') {
        await utf8.decoder.bind(request).join();
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'records': [
              {
                'id': 'owner-hit',
                'text': 'rahasia user satu',
                'score': 1.0,
                'owner_key': 'user-1',
              },
              {
                'id': 'foreign-hit',
                'text': 'rahasia user dua',
                'score': 1.0,
                'owner_key': 'user-2',
              },
              {
                'id': 'legacy-hit',
                'text': 'legacy tanpa owner',
                'score': 1.0,
              },
            ],
          }),
        );
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });

    temporary = await Directory.systemTemp.createTemp('tiko_fanout_owner_');
    final config = File(p.join(temporary.path, 'agent.yaml'));
    await config.writeAsString('''
profile: default
workspace: ${p.join(temporary.path, 'workspace')}
data_dir: ${p.join(temporary.path, 'data')}
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
memory:
  external_providers:
    - kind: http
      base_url: http://127.0.0.1:${external.port}
''');
    runtime = await TikoRuntime.create(configPath: config.path, safe: false);
  });

  tearDown(() async {
    await runtime.close();
    await external.close(force: true);
    if (await temporary.exists()) {
      await temporary.delete(recursive: true);
    }
  });

  test('owner search excludes foreign and unowned external records', () async {
    final scoped = runtime.memory as OwnerScopedMemoryStore;
    final hits = await scoped.searchForOwner(
      'rahasia',
      ownerKey: 'user-1',
      k: 10,
    );

    expect(hits.map((hit) => hit.id), contains('owner-hit'));
    expect(hits.map((hit) => hit.id), isNot(contains('foreign-hit')));
    expect(hits.map((hit) => hit.id), isNot(contains('legacy-hit')));
    expect(hits.every((hit) => hit.ownerKey == 'user-1'), isTrue);
  });
}
