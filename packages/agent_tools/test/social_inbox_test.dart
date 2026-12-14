// Test social_inbox (docs/69): list/reply via transport injectable,
// fail-closed (platform off), balasan X memakai reply.in_reply_to_tweet_id,
// Facebook comments via Graph form token, reply wajib target_id + text.

import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

final session = Session(id: 's1', channel: 'test', userKey: 'u1');

class _Recorder {
  final List<({String method, Uri uri, Object body})> calls = [];
  final Map<String, (int, String)> custom = {};

  Future<(int, String)> call(
    String method,
    Uri uri,
    Map<String, String> headers,
    Object body,
  ) async {
    calls.add((method: method, uri: uri, body: body));
    final key = '${method} ${uri.host}${uri.path}';
    final resp = custom[key];
    if (resp != null) return resp;
    if ('${method} ${uri.host}${uri.path}' ==
        'GET api.twitter.com/2/users/acc-1/mentions') {
      return (
        200,
        jsonEncode({
          'data': [
            {'id': 'm1', 'text': '@tiko katalog?'},
          ],
        }),
      );
    }
    return (200, jsonEncode({'id': 'r-1'}));
  }
}

SocialInboxTool _tool(_Recorder rec, {bool enabled = true}) =>
    SocialInboxTool(
      platforms: {
        'x': SocialPlatformConfig(
          platform: 'x',
          enabled: enabled,
          tokenRef: 'env:TKN',
          accountId: 'acc-1',
        ),
        'facebook_pages': SocialPlatformConfig(
          platform: 'facebook_pages',
          enabled: enabled,
          tokenRef: 'env:TKN',
          accountId: 'page-9',
        ),
      },
      env: const {'TKN': 'secret-token'},
      http: rec.call,
    );

void main() {
  late Directory tmp;
  late ToolContext ctx;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('socialinbox');
    ctx = ToolContext(session: session, workspacePath: tmp.path);
  });
  tearDown(() async => tmp.delete(recursive: true));

  test('action tidak valid → error', () async {
    final r = await _tool(_Recorder())
        .run({'action': 'delete', 'platform': 'x'}, ctx);
    expect(r.isError, isTrue);
  });

  test('platform off → fail-closed tanpa request', () async {
    final rec = _Recorder();
    final r = await _tool(rec, enabled: false)
        .run({'action': 'list', 'platform': 'x'}, ctx);
    expect(r.isError, isTrue);
    expect(rec.calls, isEmpty);
  });

  test('x: list mentions ternormalisasi', () async {
    final rec = _Recorder();
    final r = await _tool(rec).run({
      'action': 'list',
      'platform': 'x',
    }, ctx);
    expect(r.isError, isFalse, reason: r.content);
    final m = jsonDecode(r.content) as Map<String, dynamic>;
    final items = (m['items'] as List).cast<Map>();
    expect(items.single['id'], 'm1');
    expect(items.single['text'], '@tiko katalog?');
  });

  test('x: reply memakai in_reply_to_tweet_id', () async {
    final rec = _Recorder();
    final r = await _tool(rec).run({
      'action': 'reply',
      'platform': 'x',
      'target_id': 'tw-1',
      'text': 'ada kak, cek DM',
    }, ctx);
    expect(r.isError, isFalse, reason: r.content);
    final body = jsonDecode(rec.calls.single.body as String)
        as Map<String, dynamic>;
    expect((body['reply'] as Map)['in_reply_to_tweet_id'], 'tw-1');
  });

  test('reply tanpa target_id/text → error', () async {
    final r = await _tool(_Recorder())
        .run({'action': 'reply', 'platform': 'x'}, ctx);
    expect(r.isError, isTrue);
  });

  test('facebook_pages: reply comment via Graph', () async {
    final rec = _Recorder();
    final r = await _tool(rec).run({
      'action': 'reply',
      'platform': 'facebook_pages',
      'target_id': 'cmt-1',
      'text': 'ready kak',
    }, ctx);
    expect(r.isError, isFalse, reason: r.content);
    expect(rec.calls.single.uri.path, '/v21.0/cmt-1/comments');
    expect(rec.calls.single.body, contains('message=ready+kak'));
  });

  test('tiktok: list komentar business + reply', () async {
    final rec = _Recorder();
    // Response list spesifik: data.comments.
    rec.custom['GET open.tiktokapis.com/v2/business/comment/list/'] = (
      200,
      jsonEncode({
        'data': {
          'comments': [
            {'id': 'c1', 'text': 'harga berapa?'},
          ],
        },
      }),
    );
    final tool = SocialInboxTool(
      platforms: {
        'tiktok': SocialPlatformConfig(
          platform: 'tiktok',
          enabled: true,
          tokenRef: 'env:TKN',
          accountId: 'biz-1',
        ),
      },
      env: const {'TKN': 'secret-token'},
      http: rec.call,
    );
    final list = await tool.run({'action': 'list', 'platform': 'tiktok'}, ctx);
    expect(list.isError, isFalse, reason: list.content);
    final m = jsonDecode(list.content) as Map<String, dynamic>;
    expect((m['items'] as List).cast<Map>().single['id'], 'c1');
    final reply = await tool.run({
      'action': 'reply',
      'platform': 'tiktok',
      'target_id': 'c1',
      'text': '150rb kak',
    }, ctx);
    expect(reply.isError, isFalse, reason: reply.content);
    final replyCall = rec.calls.last;
    expect(replyCall.uri.path, '/v2/business/comment/reply/create/');
    final body = jsonDecode(replyCall.body as String) as Map<String, dynamic>;
    expect(body['business_id'], 'biz-1');
    expect(body['comment_id'], 'c1');
  });

  test('pinterest: list & reply per pin (komentar baru, jujur)',
      () async {
    final rec = _Recorder();
    rec.custom['GET api.pinterest.com/v5/pins/pin-1/comments'] = (
      200,
      jsonEncode({
        'items': [
          {'id': 'pc1', 'text': 'ada ukuran lain?'},
        ],
      }),
    );
    final tool = SocialInboxTool(
      platforms: {
        'pinterest': SocialPlatformConfig(
          platform: 'pinterest',
          enabled: true,
          tokenRef: 'env:TKN',
        ),
      },
      env: const {'TKN': 'secret-token'},
      http: rec.call,
    );
    final noPin = await tool.run(
        {'action': 'list', 'platform': 'pinterest'}, ctx);
    expect(noPin.isError, isTrue);
    final list = await tool.run({
      'action': 'list',
      'platform': 'pinterest',
      'post_id': 'pin-1',
    }, ctx);
    expect(list.isError, isFalse, reason: list.content);
    final m = jsonDecode(list.content) as Map<String, dynamic>;
    expect((m['items'] as List).cast<Map>().single['id'], 'pc1');
    final reply = await tool.run({
      'action': 'reply',
      'platform': 'pinterest',
      'post_id': 'pin-1',
      'target_id': 'pc1',
      'text': 'ada kak',
    }, ctx);
    expect(reply.isError, isFalse, reason: reply.content);
    final m2 = jsonDecode(reply.content) as Map<String, dynamic>;
    expect(m2['note'], contains('bukan threaded reply'));
    expect(rec.calls.last.uri.path, '/v5/pins/pin-1/comments');
  });
}
