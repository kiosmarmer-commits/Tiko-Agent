// Test social_post (docs/69): adapter platform via transport injectable —
// deterministik tanpa jaringan. Cover: fail-closed (platform off, token
// tidak ada), limit teks, dry_run, wordpress basic auth + upload media,
// x (tweet + media upload), instagram dua langkah, youtube multipart,
// tiktok PULL_FROM_URL, pinterest URL-only, linkedin menolak media.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

final session = Session(id: 's1', channel: 'test', userKey: 'u1');

class _Recorder {
  final List<({String method, Uri uri, Map<String, String> headers, Object body})>
      calls = [];
  final Map<String, (int, String)> responses;

  _Recorder(this.responses);

  Future<(int, String)> call(
    String method,
    Uri uri,
    Map<String, String> headers,
    Object body,
  ) async {
    calls.add((
      method: method,
      uri: uri,
      headers: headers,
      body: body,
    ));
    final key = '${method} ${uri.host}${uri.path}';
    final resp = responses[key] ??
        responses['*${uri.host}${uri.path}'] ??
        (200, '{}');
    return resp;
  }
}

SocialPlatformConfig _cfg(
  String platform, {
  bool enabled = true,
  String connection = '',
  String tokenRef = 'env:TKN',
  String accountId = 'acc-1',
  String apiBase = '',
  String authScheme = 'bearer',
  bool dryRun = false,
}) =>
    SocialPlatformConfig(
      platform: platform,
      enabled: enabled,
      connection: connection,
      tokenRef: tokenRef,
      accountId: accountId,
      apiBase: apiBase,
      authScheme: authScheme,
      dryRun: dryRun,
    );

SocialPostTool _tool(
  Map<String, (int, String)> responses, {
  Map<String, SocialPlatformConfig>? platforms,
  _Recorder? recorder,
}) {
  final rec = recorder ?? _Recorder(responses);
  return SocialPostTool(
    platforms: platforms ??
        {
          'wordpress': _cfg('wordpress',
              apiBase: 'https://blog.example.com', authScheme: 'basic'),
          'x': _cfg('x'),
          'instagram': _cfg('instagram', accountId: '178900000'),
          'youtube': _cfg('youtube'),
          'tiktok': _cfg('tiktok'),
          'pinterest': _cfg('pinterest'),
          'linkedin': _cfg('linkedin'),
          'blogger': _cfg('blogger'),
          'facebook_pages': _cfg('facebook_pages', accountId: 'page-9'),
        },
    env: const {'TKN': 'secret-token'},
    http: rec.call,
    fetcher: (_) async => Uint8List.fromList(utf8.encode('binari-media')),
  );
}

void main() {
  late Directory tmp;
  late ToolContext ctx;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('socialpost');
    ctx = ToolContext(session: session, workspacePath: tmp.path);
  });
  tearDown(() async => tmp.delete(recursive: true));

  test('platform tidak dikenal → error jelas', () async {
    final r = await _tool({}).run(
      {'platform': 'myspace', 'text': 'halo'},
      ctx,
    );
    expect(r.isError, isTrue);
    expect(r.content, contains('tidak didukung'));
  });

  test('platform tidak diaktifkan → fail-closed', () async {
    final tool = _tool({}, platforms: {
      'x': _cfg('x', enabled: false),
    });
    final r = await tool.run({'platform': 'x', 'text': 'halo'}, ctx);
    expect(r.isError, isTrue);
    expect(r.content, contains('tidak diaktifkan'));
  });

  test('env token tidak ada → fail-closed tanpa kirim request', () async {
    final rec = _Recorder({});
    final tool = SocialPostTool(
      platforms: {'x': _cfg('x')},
      env: const {},
      http: rec.call,
    );
    final r = await tool.run({'platform': 'x', 'text': 'halo'}, ctx);
    expect(r.isError, isTrue);
    expect(r.content, contains('fail-closed'));
    expect(rec.calls, isEmpty);
  });

  test('limit teks x (281 karakter) → ditolak sebelum kirim', () async {
    final rec = _Recorder({});
    final tool = _tool({}, platforms: {'x': _cfg('x')}, recorder: rec);
    final r = await tool.run({'platform': 'x', 'text': 'a' * 281}, ctx);
    expect(r.isError, isTrue);
    expect(rec.calls, isEmpty);
  });

  test('dry_run → preview tanpa request keluar', () async {
    final rec = _Recorder({});
    final tool = _tool(
      {},
      platforms: {'x': _cfg('x', dryRun: true)},
      recorder: rec,
    );
    final r = await tool.run({'platform': 'x', 'text': 'halo'}, ctx);
    expect(r.isError, isFalse);
    final m = jsonDecode(r.content) as Map<String, dynamic>;
    expect(m['dry_run'], isTrue);
    expect(rec.calls, isEmpty);
  });

  test('wordpress: media upload lalu create post (draft, basic auth)',
      () async {
    final rec = _Recorder({
      'POST blog.example.com/wp-json/wp/v2/media':
          (201, jsonEncode({'id': 42})),
      'POST blog.example.com/wp-json/wp/v2/posts':
          (201, jsonEncode({'id': 7, 'link': 'https://blog.example.com/?p=7',
              'status': 'draft'})),
    });
    final tool = _tool({}, recorder: rec);
    // media via path lokal di workspace.
    await File('${tmp.path}/foto.jpg').writeAsBytes(utf8.encode('jpg-bytes'));
    final r = await tool.run({
      'platform': 'wordpress',
      'text': 'Katalog baru',
      'title': 'Katalog',
      'media': ['foto.jpg'],
    }, ctx);
    expect(r.isError, isFalse, reason: r.content);
    final mediaCall =
        rec.calls.firstWhere((c) => c.uri.path.endsWith('/wp/v2/media'));
    expect(mediaCall.headers['Authorization'], startsWith('Basic '));
    expect(mediaCall.headers['Content-Type'], 'image/jpeg');
    final postCall =
        rec.calls.firstWhere((c) => c.uri.path.endsWith('/wp/v2/posts'));
    final body = jsonDecode(postCall.body as String) as Map<String, dynamic>;
    expect(body['status'], 'draft');
    expect(body['featured_media'], 42);
  });

  test('x: teks + media → upload v1.1 lalu POST /2/tweets', () async {
    final rec = _Recorder({
      'POST upload.twitter.com/1.1/media/upload.json':
          (200, jsonEncode({'media_id_string': 'm-1'})),
      'POST api.twitter.com/2/tweets':
          (201, jsonEncode({'data': {'id': 'tw-9'}})),
    });
    final tool = _tool({}, recorder: rec);
    final r = await tool.run({
      'platform': 'x',
      'text': 'promo',
      'media': ['https://cdn.example.com/a.png'],
    }, ctx);
    expect(r.isError, isFalse, reason: r.content);
    final tweet = rec.calls
        .firstWhere((c) => c.uri.path == '/2/tweets');
    final body = jsonDecode(tweet.body as String) as Map<String, dynamic>;
    expect(body['text'], 'promo');
    expect((body['media'] as Map)['media_ids'], ['m-1']);
    expect(tweet.headers['Authorization'], 'Bearer secret-token');
  });

  test('instagram: container lalu media_publish (form, token di body)',
      () async {
    final rec = _Recorder({
      'POST graph.facebook.com/v21.0/178900000/media':
          (200, jsonEncode({'id': 'cont-1'})),
      'POST graph.facebook.com/v21.0/178900000/media_publish':
          (200, jsonEncode({'id': 'ig-1'})),
    });
    final tool = _tool({}, recorder: rec);
    final r = await tool.run({
      'platform': 'instagram',
      'text': 'katalog',
      'media': ['https://cdn.example.com/p.jpg'],
    }, ctx);
    expect(r.isError, isFalse, reason: r.content);
    final m = jsonDecode(r.content) as Map<String, dynamic>;
    expect(m['id'], 'ig-1');
    final publish = rec.calls.last;
    expect(publish.body, contains('creation_id=cont-1'));
    expect(publish.body, isNot(contains('Bearer')));
  });

  test('youtube: multipart/related berisi metadata + byte video', () async {
    final rec = _Recorder({
      'POST www.googleapis.com/upload/youtube/v3/videos':
          (200, jsonEncode({'id': 'yt-1'})),
    });
    final tool = _tool({}, recorder: rec);
    await File('${tmp.path}/demo.mp4').writeAsBytes(utf8.encode('mp4-bytes'));
    final r = await tool.run({
      'platform': 'youtube',
      'text': 'demo produk',
      'title': 'Demo',
      'media': ['demo.mp4'],
    }, ctx);
    expect(r.isError, isFalse, reason: r.content);
    final call = rec.calls.single;
    expect(call.headers['Content-Type'], contains('multipart/related'));
    final body = call.body as List<int>;
    final bodyStr = utf8.decode(body, allowMalformed: true);
    expect(bodyStr, contains('"title":"Demo"'));
    expect(bodyStr, contains('mp4-bytes'));
  });

  test('tiktok: init PULL_FROM_URL + privacy mapping', () async {
    final rec = _Recorder({
      'POST open.tiktokapis.com/v2/post/publish/content/init/': (
        200,
        jsonEncode({
          'data': {'publish_id': 'tt-1'},
        }),
      ),
    });
    final tool = _tool({}, recorder: rec);
    final r = await tool.run({
      'platform': 'tiktok',
      'text': 'katalog',
      'privacy': 'private',
      'media': ['https://cdn.example.com/v.mp4'],
    }, ctx);
    expect(r.isError, isFalse, reason: r.content);
    final body =
        jsonDecode(rec.calls.single.body as String) as Map<String, dynamic>;
    expect(
      (body['post_info'] as Map)['privacy_level'],
      'SELF_ONLY',
    );
    expect(
      (body['source_info'] as Map)['video_url'],
      'https://cdn.example.com/v.mp4',
    );
  });

  test('pinterest menolak media non-URL; linkedin menolak video', () async {
    final rec = _Recorder({});
    final tool = _tool({}, recorder: rec);
    final rp = await tool.run({
      'platform': 'pinterest',
      'text': 'katalog',
      'media': ['lokal.png'],
    }, ctx);
    expect(rp.isError, isTrue);
    expect(rp.content, contains('URL gambar publik'));
    final rl = await tool.run({
      'platform': 'linkedin',
      'text': 'katalog',
      'media': ['https://cdn.example.com/v.mp4'],
    }, ctx);
    expect(rl.isError, isTrue);
    expect(rl.content, contains('video LinkedIn'));
    expect(rec.calls, isEmpty);
  });

  test('linkedin: gambar via asset dua langkah (register → PUT → post)',
      () async {
    final rec = _Recorder({
      'POST api.linkedin.com/v2/assets': (
        200,
        jsonEncode({
          'value': {
            'asset': 'urn:li:digitalmediaAsset:C5600',
            'uploadMechanism': {
              'com.linkedin.digitalmedia.uploading.MediaUploadHttpRequest': {
                'uploadUrl': 'https://upload.linkedin.com/xyz',
              },
            },
          },
        }),
      ),
      'PUT upload.linkedin.com/xyz': (201, ''),
      'POST api.linkedin.com/v2/ugcPosts': (201, jsonEncode({'id': 'li-1'})),
    });
    final tool = _tool({}, recorder: rec);
    final r = await tool.run({
      'platform': 'linkedin',
      'text': 'katalog baru',
      'title': 'Katalog',
      'media': ['https://cdn.example.com/p.jpg'],
    }, ctx);
    expect(r.isError, isFalse, reason: r.content);
    expect(rec.calls, hasLength(3));
    final register = rec.calls[0];
    final registerBody =
        jsonDecode(register.body as String) as Map<String, dynamic>;
    expect(
      ((registerBody['registerUploadRequest'] as Map)['recipes'] as List)
          .single,
      'urn:li:digitalmediaRecipe:feedshare-image',
    );
    final put = rec.calls[1];
    expect(put.method, 'PUT');
    expect(put.uri.toString(), 'https://upload.linkedin.com/xyz');
    expect(put.headers['Content-Type'], 'image/jpeg');
    final post = rec.calls[2];
    final postBody = jsonDecode(post.body as String) as Map<String, dynamic>;
    final share = postBody['specificContent'][
        'com.linkedin.ugc.ShareContent'] as Map<String, dynamic>;
    expect(share['shareMediaCategory'], 'IMAGE');
    final media = (share['media'] as List).single as Map<String, dynamic>;
    expect(media['media'], 'urn:li:digitalmediaAsset:C5600');
    expect(media['status'], 'READY');
  });

  test('blogger: post + embed gambar URL', () async {
    final rec = _Recorder({
      'POST blogger.googleapis.com/v3/blogs/acc-1/posts/': (
        200,
        jsonEncode({'id': 'b-1', 'url': 'https://b.blogspot.com/2026/12/x'}),
      ),
    });
    final tool = _tool({}, recorder: rec);
    final r = await tool.run({
      'platform': 'blogger',
      'text': 'artikel',
      'status': 'publish',
      'media': ['https://cdn.example.com/g.png'],
    }, ctx);
    expect(r.isError, isFalse, reason: r.content);
    final body = jsonDecode(rec.calls.single.body as String)
        as Map<String, dynamic>;
    expect(body['content'], contains('<img src="https://cdn.example.com/g.png"'));
  });

  test('facebook_pages: feed text-only dengan link', () async {
    final rec = _Recorder({
      'POST graph.facebook.com/v21.0/page-9/feed': (
        200,
        jsonEncode({'id': 'fb-1'}),
      ),
    });
    final tool = _tool({}, recorder: rec);
    final r = await tool.run({
      'platform': 'facebook_pages',
      'text': 'katalog',
      'link': 'https://toko.example.com',
    }, ctx);
    expect(r.isError, isFalse, reason: r.content);
    expect(rec.calls.single.body, contains('link=https%3A%2F%2Ftoko.example.com'));
  });
}
