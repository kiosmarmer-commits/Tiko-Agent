import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  group('a2a_card_signing (JWS HS256)', () {
    const key = 'rahasia-kunci-uji';
    final card = <String, dynamic>{
      'name': 'tiko-agent',
      'protocolVersion': '1.0',
      'url': 'http://127.0.0.1:9999/',
    };

    test('sign → verify roundtrip mengembalikan payload kartu', () {
      final jws = signAgentCardJws(card, key);
      final parts = jws.split('.');
      expect(parts.length, 3);
      final verified = verifyAgentCardJws(jws, key);
      expect(verified, isNotNull);
      expect(verified!['name'], 'tiko-agent');
      final header = jsonDecode(
        utf8.decode(base64Url.decode(parts[0] + '=' * ((4 - parts[0].length % 4) % 4))),
      ) as Map<String, dynamic>;
      expect(header['alg'], 'HS256');
      expect(header['typ'], 'JOSE');
    });

    test('payload di-tamper → verifikasi gagal (null)', () {
      final jws = signAgentCardJws(card, key);
      final parts = jws.split('.');
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(parts[1] + '=' * ((4 - parts[1].length % 4) % 4))),
      ) as Map<String, dynamic>;
      payload['name'] = 'penyusup';
      final tampered =
          '${parts[0]}.${base64Url.encode(utf8.encode(jsonEncode(payload))).replaceAll('=', '')}.${parts[2]}';
      expect(verifyAgentCardJws(tampered, key), isNull);
    });

    test('kunci salah → verifikasi gagal', () {
      final jws = signAgentCardJws(card, key);
      expect(verifyAgentCardJws(jws, 'kunci-lain'), isNull);
    });

    test('format tidak valid → null (tanpa crash)', () {
      expect(verifyAgentCardJws('bukan-jws', key), isNull);
      expect(verifyAgentCardJws('a.b', key), isNull);
    });

    test('agentCard dengan signing key memuat signatures yang terverifikasi',
        () {
      final server = A2aHttpServer(
        handler: (text, {String? taskId}) async => text,
        cardSigningKey: key,
      );
      final signed = server.agentCard('127.0.0.1');
      expect(signed['signatures'], isA<List<dynamic>>());
      expect(verifyAgentCardSignatures(signed, key), isTrue);
    });

    test('kartu tanpa signing key tidak punya signatures (fail-closed)', () {
      final server =
          A2aHttpServer(handler: (text, {String? taskId}) async => text);
      expect(server.agentCard('127.0.0.1').containsKey('signatures'), isFalse);
    });
  });

  group('endpoint /.well-known/agent-card.jws', () {
    Future<(A2aHttpServer, HttpClient, int)> start({String? key}) async {
      final server = A2aHttpServer(
        handler: (text, {String? taskId}) async => text,
        cardSigningKey: key,
      );
      await server.serve();
      return (server, HttpClient(), server.boundPort!);
    }

    test('dengan kunci: sidecar mengembalikan JWS yang terverifikasi', () async {
      final (server, client, port) = await start(key: 'kunci-sidecar');
      try {
        final req = await client.get('127.0.0.1', port, '/.well-known/agent-card.jws');
        final resp = await req.close();
        expect(resp.statusCode, 200);
        expect(resp.headers.contentType?.mimeType, 'application/jose');
        final jws = await utf8.decoder.bind(resp).join();
        final payload = verifyAgentCardJws(jws, 'kunci-sidecar');
        expect(payload, isNotNull);
        expect(payload!['name'], 'tiko-agent');
      } finally {
        await server.close();
        client.close();
      }
    });

    test('tanpa kunci: sidecar 404 dan kartu utama tanpa signatures', () async {
      final (server, client, port) = await start();
      try {
        final req = await client.get('127.0.0.1', port, '/.well-known/agent-card.jws');
        final resp = await req.close();
        expect(resp.statusCode, 404);
        final req2 = await client.get('127.0.0.1', port, '/.well-known/agent-card.json');
        final resp2 = await req2.close();
        final card = jsonDecode(await utf8.decoder.bind(resp2).join())
            as Map<String, dynamic>;
        expect(card.containsKey('signatures'), isFalse);
      } finally {
        await server.close();
        client.close();
      }
    });
  });
}
