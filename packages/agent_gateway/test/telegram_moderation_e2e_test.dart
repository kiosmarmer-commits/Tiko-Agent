import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

/// Rewrites api.telegram.org traffic to a loopback mock (pola
/// external_gateways_e2e_test).
class _RoutedClient extends http.BaseClient {
  _RoutedClient(this.mockBase);

  final Uri mockBase;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final method =
        request.url.pathSegments.length > 1 ? request.url.pathSegments.last : '';
    final target = mockBase.replace(
      path: method,
      queryParameters: request.url.queryParameters,
    );
    final req = http.Request(request.method, target);
    req.headers.addAll(request.headers);
    if (request is http.Request) {
      req.bodyBytes = request.bodyBytes;
    }
    final response = await req.send();
    return http.StreamedResponse(
      response.stream,
      response.statusCode,
      contentLength: response.contentLength,
      headers: response.headers,
      reasonPhrase: response.reasonPhrase,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
    );
  }
}

class _Captured {
  _Captured(this.path, this.body);
  final String path;
  final Map<String, dynamic> body;
}

void main() {
  late HttpServer server;
  late Uri mockBase;
  final captured = <_Captured>[];
  final queuedUpdates = <Map<String, dynamic>>[];

  setUp(() async {
    captured.clear();
    queuedUpdates.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final raw = await utf8.decoder.bind(req).join();
      Map<String, dynamic> body = {};
      if (raw.isNotEmpty) {
        try {
          body = jsonDecode(raw) as Map<String, dynamic>;
        } catch (_) {
          body = {};
        }
      }
      captured.add(_Captured(req.uri.path, body));
      req.response.headers.contentType = ContentType.json;
      if (req.uri.path == '/getUpdates') {
        req.response.write(jsonEncode({
          'ok': true,
          'result': queuedUpdates.isEmpty ? [] : [queuedUpdates.removeAt(0)],
        }));
      } else {
        req.response.write(jsonEncode({'ok': true}));
      }
      await req.response.close();
    }, onError: (Object _) {});
    mockBase = Uri.parse('http://127.0.0.1:${server.port}');
  });

  tearDown(() async {
    await server.close(force: true);
  });

  Map<String, dynamic> update({
    required int updateId,
    required int userId,
    required int messageId,
    required Object chatId,
    required String text,
  }) =>
      {
        'update_id': updateId,
        'message': {
          'message_id': messageId,
          'from': {'id': userId, 'username': 'user$userId'},
          'chat': {'id': chatId},
          'text': text,
          'date': 1760000000,
        },
      };

  test('pesan spam dari non-allowlist di chat auto-delete → delete + warn',
      () async {
    final tmp = Directory.systemTemp.createTempSync('tg-mod');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final moderator = ChatModerator(
      config: const ChatModerationConfig(
        bannedWords: ['kasar'],
        autoDeleteChats: ['-100'],
      ),
      ledger: ModerationLedger(path: '${tmp.path}/mod.jsonl'),
    );
    queuedUpdates.add(
        update(updateId: 1, userId: 999, messageId: 7, chatId: -100, text: 'kamu kasar'));
    final gw = TelegramGateway(
      token: 'tok',
      allowedUserIds: const {42},
      httpClient: _RoutedClient(mockBase),
      pollTimeoutSec: 1,
      moderator: moderator,
    );
    await gw.start();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await gw.stop();

    final paths = captured.map((c) => c.path).toList();
    expect(paths, contains('/deleteMessage'));
    final del = captured.firstWhere((c) => c.path == '/deleteMessage');
    expect(del.body['chat_id'], -100);
    expect(del.body['message_id'], 7);
    expect(paths, contains('/sendMessage'));
    final warn = captured.firstWhere((c) => c.path == '/sendMessage');
    expect(warn.body['chat_id'], -100);
    expect(warn.body['text'], contains('moderasi'));

    final ledger = ModerationLedger(path: '${tmp.path}/mod.jsonl');
    final entries = ledger.recent();
    expect(entries, hasLength(1));
    expect(entries.first['label'], 'toxic');
    expect(entries.first['user_id'], '999');
  });

  test('pesan non-allowlist di chat non-auto-delete → hanya ledger (escalate)',
      () async {
    final moderator = ChatModerator(
      config: const ChatModerationConfig(bannedWords: ['kasar']),
    );
    queuedUpdates.add(
        update(updateId: 1, userId: 999, messageId: 8, chatId: 555, text: 'kamu kasar'));
    final gw = TelegramGateway(
      token: 'tok',
      allowedUserIds: const {42},
      httpClient: _RoutedClient(mockBase),
      pollTimeoutSec: 1,
      moderator: moderator,
    );
    await gw.start();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await gw.stop();

    expect(captured.map((c) => c.path), isNot(contains('/deleteMessage')));
    expect(captured.map((c) => c.path), isNot(contains('/sendMessage')));
  });

  test('user allowlist (operator) dikecualikan dari moderasi', () async {
    final moderator = ChatModerator(
      config: const ChatModerationConfig(
        bannedWords: ['kasar'],
        autoDeleteChats: ['-100'],
      ),
    );
    queuedUpdates.add(
        update(updateId: 1, userId: 42, messageId: 9, chatId: -100, text: 'kamu kasar'));
    final gw = TelegramGateway(
      token: 'tok',
      allowedUserIds: const {42},
      httpClient: _RoutedClient(mockBase),
      pollTimeoutSec: 1,
      moderator: moderator,
    );
    await gw.start();
    final inbound = gw.inbound.first.timeout(const Duration(seconds: 10));
    final msg = await inbound;
    await gw.stop();
    expect(msg.text, 'kamu kasar');
    expect(captured.map((c) => c.path), isNot(contains('/deleteMessage')));
  });
}
