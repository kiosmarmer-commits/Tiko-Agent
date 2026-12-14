// Test meta_catalog (docs/73 jalur A): items_batch (path, body, harga,
// DELETE, validasi), Marketplace Approval API (request + status), dan
// fail-closed: tanpa token, HTTP non-200 dengan redaksi token, egress deny.

import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

final session = Session(id: 's1', channel: 'test', userKey: 'u1');

http.Response _json(Map<String, dynamic> body, [int status = 200]) =>
    http.Response(jsonEncode(body), status,
        headers: {'content-type': 'application/json'});

MetaCatalogTool _tool({
  required MockClient client,
  String token = 'secret-token-123',
  String catalogId = 'CAT1',
  String merchantId = 'MERCH1',
}) =>
    MetaCatalogTool(
      baseUrl: 'https://graph.example.com',
      apiVersion: 'v23.0',
      catalogId: catalogId,
      merchantSettingsId: merchantId,
      accessToken: token,
      client: client,
    );

void main() {
  late Directory tmp;
  late ToolContext ctx;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('metacat');
    ctx = ToolContext(session: session, workspacePath: tmp.path);
  });
  tearDown(() async => tmp.delete(recursive: true));

  test('tanpa token → error fail-closed, tanpa panggilan HTTP', () async {
    var called = false;
    final tool = MetaCatalogTool(
      baseUrl: 'https://graph.example.com',
      apiVersion: 'v23.0',
      catalogId: 'CAT1',
      merchantSettingsId: '',
      accessToken: '',
      client: MockClient((_) async {
        called = true;
        return _json({});
      }),
    );
    final r = await tool.run({
      'action': 'items_batch',
      'items': [
        {'retailer_id': 'SKU-1', 'title': 'Kopi Gayo', 'price': 149000},
      ],
    }, ctx);
    expect(r.isError, isTrue);
    expect(r.content, contains('fail-closed'));
    expect(called, isFalse);
  });

  test('items_batch: path, item_type, harga, dan requests benar', () async {
    Uri? capturedUri;
    Map<String, dynamic>? capturedBody;
    final tool = _tool(
      client: MockClient((req) async {
        capturedUri = req.url;
        capturedBody = jsonDecode(req.body) as Map<String, dynamic>;
        return _json({'handles': ['h1']});
      }),
    );
    final r = await tool.run({
      'action': 'items_batch',
      'items': [
        {
          'retailer_id': 'SKU-1',
          'title': 'Kopi Gayo',
          'price': 149000,
          'currency': 'IDR',
          'availability': 'in stock',
          'image_url': 'https://img.example/1.jpg',
        },
        {
          'retailer_id': 'SKU-2',
          'title': 'Kopi Toraja',
          'price': '199.50',
          'method': 'CREATE',
        },
      ],
    }, ctx);
    expect(r.isError, isFalse, reason: r.content);
    expect(capturedUri.toString(),
        'https://graph.example.com/v23.0/CAT1/items_batch');
    expect(capturedBody!['item_type'], 'retail');
    expect(capturedBody!['allow_upsert'], isTrue);
    final reqs = capturedBody!['requests'] as List;
    expect(reqs, hasLength(2));
    expect(reqs[0]['method'], 'UPDATE');
    expect(reqs[0]['data']['price'], '149000 IDR');
    expect(reqs[0]['data']['availability'], 'in stock');
    expect(reqs[1]['method'], 'CREATE');
    expect(reqs[1]['data']['price'], '199.50 IDR');
    final out = jsonDecode(r.content) as Map<String, dynamic>;
    expect(out['submitted'], 2);
    expect(out['catalog_id'], 'CAT1');
  });

  test('items_batch DELETE: hanya retailer_id di data', () async {
    Map<String, dynamic>? capturedBody;
    final tool = _tool(
      client: MockClient((req) async {
        capturedBody = jsonDecode(req.body) as Map<String, dynamic>;
        return _json({'handles': []});
      }),
    );
    final r = await tool.run({
      'action': 'items_batch',
      'items': [
        {'retailer_id': 'SKU-9', 'method': 'DELETE'},
      ],
    }, ctx);
    expect(r.isError, isFalse, reason: r.content);
    final req = (capturedBody!['requests'] as List).first as Map;
    expect(req['method'], 'DELETE');
    expect((req['data'] as Map).keys, ['retailer_id']);
  });

  test('items_batch validasi: retailer_id, method, availability, price',
      () async {
    var calls = 0;
    final tool = _tool(client: MockClient((_) async {
      calls++;
      return _json({});
    }));
    final noRetailer = await tool.run({
      'action': 'items_batch',
      'items': [
        {'title': 'x'},
      ],
    }, ctx);
    expect(noRetailer.isError, isTrue);
    expect(noRetailer.content, contains('retailer_id wajib'));

    final badMethod = await tool.run({
      'action': 'items_batch',
      'items': [
        {'retailer_id': 'a', 'title': 'x', 'method': 'PATCH'},
      ],
    }, ctx);
    expect(badMethod.isError, isTrue);
    expect(badMethod.content, contains('CREATE|UPDATE|DELETE'));

    final badAvail = await tool.run({
      'action': 'items_batch',
      'items': [
        {
          'retailer_id': 'a',
          'title': 'x',
          'availability': 'maybe',
        },
      ],
    }, ctx);
    expect(badAvail.isError, isTrue);
    expect(badAvail.content, contains('availability'));

    final badPrice = await tool.run({
      'action': 'items_batch',
      'items': [
        {'retailer_id': 'a', 'title': 'x', 'price': -5},
      ],
    }, ctx);
    expect(badPrice.isError, isTrue);
    expect(badPrice.content, contains('price'));
    expect(calls, 0);
  });

  test('items_batch tanpa items / melebihi 5000 → error', () async {
    final tool = _tool(client: MockClient((_) async => _json({})));
    final empty = await tool.run({'action': 'items_batch'}, ctx);
    expect(empty.isError, isTrue);
    expect(empty.content, contains('items wajib'));

    final tooMany = await tool.run({
      'action': 'items_batch',
      'items': List.generate(5001, (i) => {'retailer_id': 's$i'}),
    }, ctx);
    expect(tooMany.isError, isTrue);
    expect(tooMany.content, contains('5000'));
  });

  test('items_batch tanpa catalog_id → error jelas', () async {
    final tool = MetaCatalogTool(
      baseUrl: 'https://graph.example.com',
      apiVersion: 'v23.0',
      catalogId: '',
      merchantSettingsId: '',
      accessToken: 't',
      client: MockClient((_) async => _json({})),
    );
    final r = await tool.run({
      'action': 'items_batch',
      'items': [
        {'retailer_id': 'a', 'title': 'x'},
      ],
    }, ctx);
    expect(r.isError, isTrue);
    expect(r.content, contains('catalog_id wajib'));
  });

  test('approval_request: POST form ke merchant settings', () async {
    Uri? capturedUri;
    String? capturedBody;
    final tool = _tool(
      client: MockClient((req) async {
        capturedUri = req.url;
        capturedBody = req.body;
        return _json({'onsite_commerce_merchant': {}});
      }),
    );
    final r = await tool.run({'action': 'approval_request'}, ctx);
    expect(r.isError, isFalse, reason: r.content);
    expect(capturedUri.toString(), 'https://graph.example.com/v23.0/MERCH1');
    expect(capturedBody, contains('onsite_commerce_merchant='));
    final out = jsonDecode(r.content) as Map<String, dynamic>;
    expect(out['marketplace_approval_requested'], isTrue);
  });

  test('approval_request tanpa merchant settings id → error', () async {
    final tool = _tool(
      merchantId: '',
      client: MockClient((_) async => _json({})),
    );
    final r = await tool.run({'action': 'approval_request'}, ctx);
    expect(r.isError, isTrue);
    expect(r.content, contains('merchant_settings_id wajib'));
  });

  test('approval_status via merchant settings: fields + bearer token',
      () async {
    Uri? capturedUri;
    Map<String, String>? capturedHeaders;
    final tool = _tool(
      client: MockClient((req) async {
        capturedUri = req.url;
        capturedHeaders = req.headers;
        return _json({
          'cta': 'ONSITE_CHECKOUT',
          'setup_status': {
            'data': [
              {
                'shop_setup': 'SETUP',
                'marketplace_approval_status': 'IN_REVIEW',
              },
            ],
          },
        });
      }),
    );
    final r = await tool.run({'action': 'approval_status'}, ctx);
    expect(r.isError, isFalse, reason: r.content);
    expect(
      capturedUri.toString(),
      'https://graph.example.com/v23.0/MERCH1?fields=cta,setup_status',
    );
    expect(capturedHeaders!['Authorization'], 'Bearer secret-token-123');
    final out = jsonDecode(r.content) as Map<String, dynamic>;
    expect(out['via'], 'merchant_settings');
  });

  test('approval_status via page_id: shop_setup_status', () async {
    Uri? capturedUri;
    final tool = _tool(
      client: MockClient((req) async {
        capturedUri = req.url;
        return _json({'data': []});
      }),
    );
    final r = await tool.run({
      'action': 'approval_status',
      'page_id': 'P99',
    }, ctx);
    expect(r.isError, isFalse, reason: r.content);
    expect(
      capturedUri.toString(),
      'https://graph.example.com/v23.0/P99/shop_setup_status',
    );
    final out = jsonDecode(r.content) as Map<String, dynamic>;
    expect(out['via'], 'page');
  });

  test('HTTP 500 → error dengan snippet, token ter-redaksi', () async {
    final tool = _tool(
      client: MockClient((_) async =>
          http.Response('err access_token=secret-token-123', 500)),
    );
    final r = await tool.run({'action': 'approval_status'}, ctx);
    expect(r.isError, isTrue);
    expect(r.content, contains('HTTP 500'));
    expect(r.content, contains('***'));
    expect(r.content, isNot(contains('secret-token-123')));
  });

  test('egress blockAll → ditolak tanpa panggilan HTTP', () async {
    var called = false;
    final tool = _tool(client: MockClient((_) async {
      called = true;
      return _json({});
    }));
    final ctxEgress = ToolContext(
      session: session,
      workspacePath: tmp.path,
      egress: const EgressPolicy(rules: {
        'meta_catalog': EgressToolRule(blockAll: true),
      }),
    );
    final r = await tool.run({
      'action': 'approval_status',
    }, ctxEgress);
    expect(r.isError, isTrue);
    expect(called, isFalse);
  });
}
