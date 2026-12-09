import 'dart:convert';
import 'dart:io';

import 'package:tiko_sdk/tiko_sdk.dart';
import 'package:test/test.dart';

void _json(HttpRequest req, Object body, {int status = 200}) {
  req.response.statusCode = status;
  req.response.headers.contentType = ContentType.json;
  req.response.write(jsonEncode(body));
  req.response.close();
}

void main() {
  late HttpServer server;
  late TikoClient client;
  var modelsHits = 0;
  Map<String, dynamic>? sessionBody;

  Future<void> handle(HttpRequest req) async {
    final path = req.uri.path;
    final body = await utf8.decoder.bind(req).join();
    if (req.method == 'GET' && path == '/v1/providers/p1/models') {
      modelsHits++;
      _json(req, {
        'provider': 'p1',
        'discovered': true,
        'models': ['m-a', 'm-b'],
        'count': 2,
      });
      return;
    }
    if (req.method == 'POST' && path == '/v1/providers/session') {
      sessionBody =
          body.isEmpty ? const {} : jsonDecode(body) as Map<String, dynamic>;
      _json(req, {'ok': true, 'session': sessionBody?['session']});
      return;
    }
    if (req.method == 'GET' && path == '/v1/voice/tts/providers') {
      _json(req, {
        'providers': [
          {'id': 'edge-tts', 'label': 'Edge TTS (free)', 'kind': 'command',
           'requires_api_key': false, 'active': true},
        ],
      });
      return;
    }
    if (req.method == 'GET' && path == '/v1/mcp/registry/search') {
      _json(req, {
        'count': 1,
        'servers': [
          {'name': 'io.github.demo/pkg', 'description': 'demo',
           'version': '1.0.0', 'packages': [
              {'registry_type': 'npm', 'identifier': '@demo/pkg',
               'version': '1.0.0'},
           ]},
        ],
      });
      return;
    }
    if (req.method == 'POST' && path == '/v1/mcp/registry/preview') {
      _json(req, {
        'registry_name': 'io.github.demo/pkg',
        'config_id': 'io_github_demo_pkg',
        'snippet': 'mcp:\n  servers:\n    - id: io_github_demo_pkg\n',
      });
      return;
    }
    if (req.method == 'GET' && path == '/v1/swarm/snapshot') {
      _json(req, {
        'run_id': 'run-1',
        'team_id': 't1',
        'goal': 'demo',
        'status': 'running',
        'nodes': [],
      });
      return;
    }
    if (req.method == 'POST' && path == '/v1/voice/tts') {
      final decoded =
          body.isEmpty ? const {} : jsonDecode(body) as Map<String, dynamic>;
      _json(req, {
        'ok': true,
        'audio_base64': base64Encode(utf8.encode('tts:${decoded['text']}')),
        'bytes': 4,
        'format': 'mp3',
      });
      return;
    }
    _json(req, {'error': {'code': 'not_found', 'message': 'no route'}},
        status: 404);
  }

  setUp(() async {
    modelsHits = 0;
    sessionBody = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(handle, cancelOnError: false);
    client = TikoClient(
      baseUrl: Uri.parse('http://127.0.0.1:${server.port}'),
      apiKey: 'kunci-rahasia',
    );
  });

  tearDown(() async {
    client.close();
    await server.close(force: true);
  });

  test('providers.models: GET /v1/providers/<id>/models', () async {
    final out = await client.providers.models('p1');
    expect(modelsHits, 1);
    expect(out['provider'], 'p1');
    expect(out['discovered'], isTrue);
    expect(out['models'], containsAll(['m-a', 'm-b']));
    expect(out['count'], 2);
  });

  test('providers.setSession: POST /v1/providers/session', () async {
    final out = await client.providers.setSession({
      'session': 'cli:default',
      'provider': 'p1',
      'model': 'm-b',
    });
    expect(out['ok'], isTrue);
    expect(sessionBody, isNotNull);
    expect(sessionBody?['session'], 'cli:default');
    expect(sessionBody?['provider'], 'p1');
    expect(sessionBody?['model'], 'm-b');
  });

  test('voice.ttsProviders + voice.tts: endpoint baru terwiring', () async {
    final providers = await client.voice.ttsProviders();
    expect(providers['providers'], isA<List>());
    expect((providers['providers'] as List).first['id'], 'edge-tts');

    final out = await client.voice.tts('halo', voice: 'id-ID-Ardi');
    expect(out['ok'], isTrue);
    expect(out['format'], 'mp3');
    expect(utf8.decode(base64Decode(out['audio_base64'] as String)),
        'tts:halo');
  });

  test('mcp.registrySearch + registryPreview + teams.swarmSnapshot', () async {
    final search = await client.mcp.registrySearch('demo');
    expect(search['count'], 1);
    expect((search['servers'] as List).first['name'], 'io.github.demo/pkg');

    final preview = await client.mcp.registryPreview({
      'name': 'io.github.demo/pkg',
      'allow': ['tool_a'],
    });
    expect(preview['config_id'], 'io_github_demo_pkg');
    expect(preview['snippet'], contains('io_github_demo_pkg'));

    final snap = await client.teams.swarmSnapshot();
    expect(snap, isNotNull);
    expect(snap?['run_id'], 'run-1');
  });
}
