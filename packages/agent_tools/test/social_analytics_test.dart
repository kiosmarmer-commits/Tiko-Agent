// Test social_analytics (docs/69): read-only fetch via transport
// injectable; object_id wajib untuk x/youtube/pinterest; platform off
// fail-closed; parameter days di-clamp.

import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

final session = Session(id: 's1', channel: 'test', userKey: 'u1');

class _Recorder {
  final List<Uri> uris = [];

  Future<(int, String)> call(
    String method,
    Uri uri,
    Map<String, String> headers,
    Object body,
  ) async {
    uris.add(uri);
    return (
      200,
      jsonEncode({
        'data': [
          {'id': 'v1', 'statistics': {'viewCount': '10'}},
        ],
      }),
    );
  }
}

SocialAnalyticsTool _tool(_Recorder rec, {bool enabled = true}) =>
    SocialAnalyticsTool(
      platforms: {
        'youtube': SocialPlatformConfig(
          platform: 'youtube',
          enabled: enabled,
          tokenRef: 'env:TKN',
          accountId: 'ch-1',
        ),
        'x': SocialPlatformConfig(
          platform: 'x',
          enabled: enabled,
          tokenRef: 'env:TKN',
        ),
      },
      env: const {'TKN': 'secret-token'},
      http: rec.call,
    );

void main() {
  late Directory tmp;
  late ToolContext ctx;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('socialstats');
    ctx = ToolContext(session: session, workspacePath: tmp.path);
  });
  tearDown(() async => tmp.delete(recursive: true));

  test('platform tidak didukung → error jelas', () async {
    final r = await _tool(_Recorder())
        .run({'platform': 'blogger'}, ctx);
    expect(r.isError, isTrue);
    expect(r.content, contains('tidak didukung'));
  });

  test('platform off → fail-closed', () async {
    final rec = _Recorder();
    final r = await _tool(rec, enabled: false)
        .run({'platform': 'youtube', 'object_id': 'v1'}, ctx);
    expect(r.isError, isTrue);
    expect(rec.uris, isEmpty);
  });

  test('x tanpa object_id → error', () async {
    final rec = _Recorder();
    final r = await _tool(rec).run({'platform': 'x'}, ctx);
    expect(r.isError, isTrue);
    expect(rec.uris, isEmpty);
  });

  test('youtube statistics: GET dengan id object', () async {
    final rec = _Recorder();
    final r = await _tool(rec)
        .run({'platform': 'youtube', 'object_id': 'v1'}, ctx);
    expect(r.isError, isFalse, reason: r.content);
    expect(rec.uris.single.queryParameters['id'], 'v1');
    expect(rec.uris.single.host, 'www.googleapis.com');
  });
}
