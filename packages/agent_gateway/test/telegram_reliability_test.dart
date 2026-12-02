import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_gateway/agent_gateway.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/// Setiap respons mock lewat event loop agar long-poll loop tidak
/// memakan timer queue (pola dari telegram_confirm_test.dart).
Future<http.Response> _ok(Object result) async {
  await Future<void>.delayed(const Duration(milliseconds: 5));
  return http.Response(jsonEncode({'ok': true, 'result': result}), 200);
}

Future<http.Response> _error(String description) async {
  await Future<void>.delayed(const Duration(milliseconds: 5));
  return http.Response(jsonEncode({'ok': false, 'description': description}),
      400);
}

void main() {
  test('parse error Markdown 400: kirim ulang tanpa parse_mode', () async {
    final bodies = <Map<String, dynamic>>[];
    final client = MockClient((req) async {
      bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
      if (bodies.length == 1) {
        return _error("Bad Request: can't parse entities");
      }
      return _ok({'message_id': 1});
    });
    final gw = TelegramGateway(
      token: 't',
      allowedUserIds: {42},
      httpClient: client,
    );
    await gw.send(
      const OutboundMessage(
        sessionKey: 'tg:42',
        text: 'laporan_harian *penting* [tautan](x)',
        markdown: true,
      ),
    );
    expect(bodies, hasLength(2),
        reason: 'percobaan pertama gagal parse \u2014 harus ada percobaan '
            'kedua tanpa parse_mode, bukan balasan hilang');
    expect(bodies.first['parse_mode'], 'Markdown');
    expect(bodies.last.containsKey('parse_mode'), isFalse);
    expect(bodies.last['text'], bodies.first['text']);
    await gw.close();
  });

  test('error bukan parse tetap dilempar (tidak retry polos)', () async {
    final client = MockClient((req) async {
      return _error('Bad Request: chat not found');
    });
    final gw = TelegramGateway(
      token: 't',
      allowedUserIds: {42},
      httpClient: client,
    );
    await expectLater(
      gw.send(
        const OutboundMessage(sessionKey: 'tg:42', text: 'halo'),
      ),
      throwsA(isA<StateError>()),
    );
    await gw.close();
  });

  test('offset dipersistenkan setelah update diproses dan dedupe '
      'lintas restart', () async {
    final tmp = await Directory.systemTemp.createTemp('tg_offset_test_');
    final offsetFile = '${tmp.path}/telegram_offset.txt';
    final inboundCount = <String>[];
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/getUpdates')) {
        return _ok([
          {
            'update_id': 100,
            'message': {
              'message_id': 1,
              'from': {'id': 42, 'username': ' tester'},
              'chat': {'id': 42, 'type': 'private'},
              'text': 'halo agent',
            },
          },
        ]);
      }
      return _ok({'message_id': 1});
    });

    final gw1 = TelegramGateway(
      token: 't',
      allowedUserIds: {42},
      httpClient: client,
      offsetStatePath: offsetFile,
    );
    final sub1 = gw1.inbound.listen((m) => inboundCount.add(m.text));
    await gw1.start();
    await _waitFor(() => inboundCount.isNotEmpty,
        'update pertama harus sampai ke handler');
    await _waitFor(() => File(offsetFile).existsSync(),
        'offset harus ditulis setelah update diproses');
    expect(File(offsetFile).readAsStringSync(), '101',
        reason: 'offset yang disimpan = update_id + 1');
    await gw1.stop();
    await sub1.cancel();
    await gw1.close();

    final gw2 = TelegramGateway(
      token: 't',
      allowedUserIds: {42},
      httpClient: client,
      offsetStatePath: offsetFile,
    );
    final sub2 = gw2.inbound.listen((m) => inboundCount.add(m.text));
    await gw2.start();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await gw2.stop();
    await sub2.cancel();
    await gw2.close();

    expect(inboundCount, hasLength(1),
        reason: 'redelivery update_id lama pasca-restart tidak boleh '
            'memicu turn duplikat');
    await tmp.delete(recursive: true);
  }, timeout: const Timeout(Duration(seconds: 30)));
}

Future<void> _waitFor(
  bool Function() cond,
  String reason, {
  Duration limit = const Duration(seconds: 10),
}) async {
  final end = DateTime.now().add(limit);
  while (!cond()) {
    if (DateTime.now().isAfter(end)) {
      fail('timeout: $reason');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}
