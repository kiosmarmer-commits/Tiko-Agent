import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_providers/agent_providers.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status);

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('tiko-c02');
  });

  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  OAuthDeviceConfig config({String? cache, Duration? timeout}) =>
      OAuthDeviceConfig(
        clientId: 'c',
        deviceAuthUrl: 'http://x.test/device',
        tokenUrl: 'http://x.test/token',
        tokenCachePath: cache,
        requestTimeout: timeout ?? const Duration(seconds: 30),
      );

  MockClient server({
    required Map<String, Object> token,
    List<String>? hits,
  }) => MockClient((req) async {
    hits?.add(req.url.path);
    if (req.url.path == '/device') {
      return _json({'device_code': 'd', 'interval': 0, 'expires_in': 600});
    }
    return _json(token);
  });

  test('request yang menggantung dihentikan oleh requestTimeout', () async {
    final client = MockClient((req) => Completer<http.Response>().future);
    final flow = OAuthDeviceFlow(
      config(timeout: const Duration(milliseconds: 50)),
      client: client,
    );

    await expectLater(
      flow.getAccessToken().timeout(const Duration(seconds: 5)),
      throwsA(isA<OAuthDeviceException>()),
    );
  });

  group('cache token (POSIX)', () {
    test('file dan folder baru dibuat owner-only', () async {
      final path = '${tmp.path}/baru/token.json';
      final flow = OAuthDeviceFlow(
        config(cache: path),
        client: server(token: {'access_token': 'a', 'refresh_token': 'r'}),
      );

      expect(await flow.getAccessToken(), 'a');
      expect(File(path).statSync().mode & 0x1FF, 384); // 0600
      expect(File(path).parent.statSync().mode & 0x1FF, 448); // 0700
    }, skip: Platform.isWindows);

    test('cache lama yang terbuka diperketat saat dibaca', () async {
      final path = '${tmp.path}/token.json';
      File(path).writeAsStringSync(
        jsonEncode({
          'access_token': 'lama',
          'refresh_token': 'r',
          'expires_at': DateTime.now().millisecondsSinceEpoch + 3600000,
        }),
      );
      Process.runSync('chmod', ['644', path]);
      final flow = OAuthDeviceFlow(
        config(cache: path),
        client: server(token: {'access_token': 'baru'}),
      );

      expect(await flow.getAccessToken(), 'lama');
      expect(File(path).statSync().mode & 0x3F, 0);
    }, skip: Platform.isWindows);

    test('symlink sebagai cache diabaikan', () async {
      final real = File('${tmp.path}/asli.json')
        ..writeAsStringSync(
          jsonEncode({
            'access_token': 'dari-symlink',
            'expires_at': DateTime.now().millisecondsSinceEpoch + 3600000,
          }),
        );
      final path = '${tmp.path}/token.json';
      Link(path).createSync(real.path);
      final hits = <String>[];
      final flow = OAuthDeviceFlow(
        config(cache: path),
        client: server(token: {'access_token': 'a'}, hits: hits),
      );

      expect(await flow.getAccessToken(), 'a');
      expect(hits, isNotEmpty);
    }, skip: Platform.isWindows);
  });

  test('hasil refresh disimpan dan refresh_token lama dipertahankan', () async {
    final path = '${tmp.path}/token.json';
    File(path).writeAsStringSync(
      jsonEncode({
        'access_token': 'kedaluwarsa',
        'refresh_token': 'refresh-lama',
        'expires_at': 0,
      }),
    );
    final hits = <String>[];
    final flow = OAuthDeviceFlow(
      config(cache: path),
      client: server(
        token: {'access_token': 'baru', 'expires_in': 3600},
        hits: hits,
      ),
    );

    expect(await flow.getAccessToken(), 'baru');
    expect(await flow.getAccessToken(), 'baru');
    expect(hits, ['/token']); // refresh sekali saja

    final saved = jsonDecode(File(path).readAsStringSync()) as Map;
    expect(saved['access_token'], 'baru');
    expect(saved['refresh_token'], 'refresh-lama');
  });
}
