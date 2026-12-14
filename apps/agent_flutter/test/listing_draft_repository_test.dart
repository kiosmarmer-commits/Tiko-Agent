import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_flutter/agent_api_client.dart';
import 'package:agent_flutter/data/agent_repository.dart';
import 'package:agent_flutter/data/api_error.dart';
import 'package:flutter_test/flutter_test.dart';

/// docs/76 — halaman draft listing marketplace di atas fake agentd:
/// `POST /v1/listing/draft` sukses, validasi 400, dan fail-closed 501
/// (agent.listing_draft off) diangkat jadi [ApiError].
void main() {
  group('GUI listing draft (docs/76)', () {
    late _ApiServer fake;
    late AgentApiClient client;
    late HttpAgentRepository repo;

    setUp(() async {
      fake = _ApiServer();
      client = AgentApiClient(baseUrl: await fake.start(), token: 't');
      repo = HttpAgentRepository(client);
    });

    tearDown(() async {
      client.close();
      await fake.close();
    });

    test('createListingDraft() mengirim body dan mengembalikan paket',
        () async {
      final result = await repo.createListingDraft({
        'action': 'create',
        'name': 'Kerajinan Bambu',
        'price': 150000,
      });
      expect(result['ok'], isTrue);
      expect(result['total_platforms'], 2);
      expect(fake.lastListingBody['name'], 'Kerajinan Bambu');
      expect(fake.lastListingBody['price'], 150000);
      expect(fake.lastAuthHeader, 'Bearer t');
    });

    test('payload error 200 (error key) diangkat jadi ApiError', () async {
      fake.nextListingError = 'price wajib angka >= 0';
      await expectLater(
        repo.createListingDraft({'name': 'x', 'price': -1}),
        throwsA(isA<ApiError>()),
      );
    });

    test('501 fail-closed (listing off) menjadi ApiError', () async {
      fake.listingUnavailable = true;
      try {
        await repo.createListingDraft({'name': 'x', 'price': 1});
        fail('harusnya melempar');
      } on ApiError catch (e) {
        expect(e.statusCode, 501);
        expect(e.message, isNotEmpty);
      }
    });
  });
}

class _ApiServer {
  HttpServer? _server;
  Map<String, dynamic> lastListingBody = {};
  String lastAuthHeader = '';
  String? nextListingError;
  bool listingUnavailable = false;

  Future<String> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    unawaited(() async {
      await for (final req in server) {
        final path = req.uri.path;
        req.response.headers.contentType = ContentType.json;
        lastAuthHeader = req.headers.value('authorization') ?? '';
        if (path == '/v1/listing/draft' && req.method == 'POST') {
          final raw = await utf8.decoder.bind(req).join();
          lastListingBody = Map<String, dynamic>.from(jsonDecode(raw) as Map);
          if (listingUnavailable) {
            req.response.statusCode = 501;
            req.response.write(jsonEncode(<String, dynamic>{
              'error': 'not_implemented',
              'message':
                  'listing draft not configured (aktifkan agent.listing_draft)',
            }));
          } else if (nextListingError != null) {
            req.response.write(jsonEncode(<String, dynamic>{
              'ok': false,
              'error': nextListingError,
            }));
          } else {
            req.response.write(jsonEncode(<String, dynamic>{
              'ok': true,
              'id': 'draft-test-1',
              'status': 'ready',
              'total_platforms': 2,
              'packages': [
                {'platform': 'facebook_marketplace', 'title': 'Kerajinan'},
                {'platform': 'x', 'body': 'Jual'},
              ],
            }));
          }
        } else {
          req.response.statusCode = 404;
          req.response.write(jsonEncode(<String, dynamic>{'error': '404'}));
        }
        await req.response.close();
      }
    }());
    return 'http://127.0.0.1:${server.port}';
  }

  Future<void> close() async {
    await _server?.close(force: true);
  }
}
