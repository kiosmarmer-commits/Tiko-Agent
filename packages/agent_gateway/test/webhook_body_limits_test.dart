import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

const _limit = 256 * 1024;
const _customSecret = 'custom-webhook-secret-strong-enough';
const _githubSecret = 'github-webhook-secret-strong-enough';

Future<HttpServer> _bind(Future<void> Function(HttpRequest) handler) async {
  final server = await HttpServer.bind('127.0.0.1', 0);
  server.listen((request) async {
    try {
      await handler(request);
    } catch (_) {
      request.response.statusCode = 500;
      await request.response.close();
    }
  });
  return server;
}

Future<int> _postBytes(
  HttpServer server,
  String path,
  List<int> bytes, {
  Map<String, String> headers = const {},
  int chunkSize = 4096,
}) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(
      Uri(scheme: 'http', host: '127.0.0.1', port: server.port, path: path),
    );
    headers.forEach(request.headers.set);
    request.headers.contentType = ContentType.json;
    for (var offset = 0; offset < bytes.length; offset += chunkSize) {
      final end = offset + chunkSize < bytes.length
          ? offset + chunkSize
          : bytes.length;
      request.add(bytes.sublist(offset, end));
    }
    final response = await request.close();
    await response.drain<void>();
    return response.statusCode;
  } finally {
    client.close(force: true);
  }
}

void main() {
  test('custom dan GitHub menolak satu chunk multibyte di atas batas byte',
      () async {
    final tmp = await Directory.systemTemp.createTemp('webhook-body-limit');
    addTearDown(() => tmp.delete(recursive: true));
    final config = File('${tmp.path}/webhooks_in.json');
    await config.writeAsString(jsonEncode({
      'webhooks': [
        {'id': 'ci', 'secret': _customSecret, 'mode': 'event'},
      ],
    }));

    final body = List.filled(140000, 'é').join();
    final bytes = utf8.encode(body);
    expect(bytes.length, greaterThan(_limit));
    expect(body.length, lessThan(_limit));

    var customEmits = 0;
    final custom = CustomWebhookRegistry(
      path: config.path,
      emit: (_, __) => customEmits++,
    );
    final customServer = await _bind((request) => custom.handle(request, 'ci'));
    addTearDown(() => customServer.close(force: true));
    final customStatus = await _postBytes(
      customServer, '/webhooks/custom/ci', bytes, chunkSize: bytes.length);
    expect(customStatus, 413);
    expect(customEmits, 0);

    var githubMessages = 0;
    final github = GitHubWebhookAdapter(
      secret: _githubSecret,
      onMessage: (_) async { githubMessages++; },
    );
    final githubServer = await _bind(github.handle);
    addTearDown(() => githubServer.close(force: true));
    final githubStatus = await _postBytes(
      githubServer,
      '/webhooks/github',
      bytes,
      headers: {
        'x-github-event': 'push',
        'x-hub-signature-256': 'sha256=placeholder',
      },
      chunkSize: bytes.length,
    );
    expect(githubStatus, 413);
    expect(githubMessages, 0);
  });

  test('WhatsApp, Slack, LINE dan Teams membatasi byte sebelum decode/dispatch',
      () async {
    var dispatched = 0;
    final endpoint = WebhookEndpoint(
      whatsapp: WhatsAppGateway(
        phoneNumberId: '123',
        accessToken: 'token',
        verifyToken: 'verify-me',
      ),
      whatsappAppSecret: 'whatsapp-app-secret',
      slack: SlackGateway(webhookUrl: 'https://example.com/slack'),
      slackSigningSecret: 'slack-signing-secret',
      line: LineGateway(
        channelAccessToken: 'line-access-token',
        channelSecret: 'line-channel-secret',
      ),
      lineChannelSecret: 'line-channel-secret',
      teams: TeamsGateway(webhookUrl: 'https://example.com/teams'),
      teamsBotAuthToken: 'teams-bot-token',
      onMessage: (_) async { dispatched++; },
    );
    final server = await _bind(
      (request) => endpoint.handle(request, request.uri.path),
    );
    addTearDown(() => server.close(force: true));

    final body = List.filled(140000, 'é').join();
    final bytes = utf8.encode(body);
    expect(bytes.length, greaterThan(_limit));
    expect(body.length, lessThan(_limit));

    final routes = <(String, Map<String, String>)>[
      ('/webhooks/whatsapp', const {}),
      ('/webhooks/slack', const {}),
      ('/webhooks/line', const {}),
      ('/webhooks/teams',
        const {HttpHeaders.authorizationHeader: 'Bearer teams-bot-token'}),
    ];
    for (final route in routes) {
      final status = await _postBytes(
        server, route.$1, bytes, headers: route.$2, chunkSize: 4096);
      expect(status, 413, reason: 'route ${route.$1} must reject oversized bytes');
    }
    expect(dispatched, 0);
  });
}
