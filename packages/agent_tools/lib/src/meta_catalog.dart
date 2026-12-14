// Meta Catalog (docs/73, jalur A): `meta_catalog` — integrasi resmi
// Commerce Platform Meta via Graph API:
//
// 1. **items_batch** — upload/update/hapus item katalog produk secara
//    massal (`POST /{catalog_id}/items_batch`, maks 5000 item per batch).
//    Item katalog ter-distribusi ke Facebook Shop, Instagram Shop, dan
//    permukaan commerce Meta lainnya.
// 2. **approval_request** — ajukan persetujuan Marketplace untuk seller
//    (Marketplace Approval API: POST `/{merchant_settings_id}` dengan
//    field `onsite_commerce_merchant`).
// 3. **approval_status** — cek status persetujuan Marketplace
//    (GET `/{merchant_settings_id}?fields=cta,setup_status` atau
//    GET `/{page_id}/shop_setup_status`).
//
// CATATAN KEBIJAKAN (docs/73): Meta TIDAK menyediakan API publik untuk
// membuat listing Marketplace dari akun pribadi. Jalur resmi ini hanya
// untuk akun bisnis dengan Commerce Manager + katalog. Untuk listing C2C
// akun pribadi, pakai tool `listing_draft` (jalur B, semi-otomasi).
//
// Default off: tool hanya terdaftar bila `meta.catalog_token` (SecretRef
// env:VAR) terisi. Kredensial tidak pernah muncul di log/error (diredak).
// Semua URL melewati egress check; HTTP non-200 → status + snippet tanpa
// token (fail-closed). Tanpa dependensi baru: package:http + dart:io.

import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

import 'egress.dart';

/// `meta_catalog` — katalog produk resmi Meta + Marketplace Approval API.
class MetaCatalogTool implements Tool {
  MetaCatalogTool({
    required this.baseUrl,
    required this.apiVersion,
    required this.catalogId,
    required this.merchantSettingsId,
    required this.accessToken,
    http.Client? client,
  }) : _client = client;

  /// Base Graph API, default `https://graph.facebook.com`.
  final String baseUrl;

  /// Versi Graph API, mis. `v23.0`.
  final String apiVersion;

  /// Id product catalog (dari Commerce Manager); bisa dioverride per-call.
  final String catalogId;

  /// Id merchant settings seller (Marketplace Approval API); opsional
  /// bila hanya memakai aksi katalog.
  final String merchantSettingsId;

  /// Token ter-resolve dari SecretRef `meta.catalog_token`. Kosong →
  /// fail-closed (tidak pernah memanggil tanpa kredensial).
  final String accessToken;
  final http.Client? _client;

  /// Batas item per batch sesuai dokumentasi `items_batch`.
  static const int _maxItemsPerBatch = 5000;

  static const Set<String> _availability = {
    'in stock',
    'out of stock',
    'preorder',
    'available for order',
  };

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'meta_catalog',
    description:
        'Katalog produk resmi Meta (Commerce Platform): items_batch '
        '(upload/update/hapus massal ke Facebook & Instagram Shop) + '
        'Marketplace Approval API (ajukan/cek persetujuan Marketplace '
        'untuk akun bisnis). Butuh meta.catalog_token (envref) di config. '
        'Untuk listing Marketplace akun pribadi, gunakan listing_draft.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'description': 'items_batch | approval_request | approval_status.',
        },
        'catalog_id': {
          'type': 'string',
          'description': 'items_batch: override catalog id dari config.',
        },
        'item_type': {
          'type': 'string',
          'description': 'items_batch: retail (default) | vehicles | homes.',
        },
        'allow_upsert': {
          'type': 'boolean',
          'description': 'items_batch: buat item bila belum ada (default true).',
        },
        'items': {
          'type': 'array',
          'description':
              'items_batch: daftar item (maks 5000). Tiap item: retailer_id '
              '(wajib), title, description, price, currency, image_url, '
              'availability, condition, brand, link; method: '
              'UPDATE (default) | CREATE | DELETE.',
        },
        'merchant_settings_id': {
          'type': 'string',
          'description':
              'approval_*: override merchant settings id dari config.',
        },
        'page_id': {
          'type': 'string',
          'description':
              'approval_status: cek via Page (GET /{page_id}/shop_setup_status) '
              'sebagai alternatif merchant settings.',
        },
      },
      'required': ['action'],
    },
    risk: 'medium',
    timeoutSec: 120,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    if (accessToken.isEmpty) {
      return const ToolResult(
        callId: '',
        content:
            '{"error":"meta_catalog belum terkonfigurasi: set meta.catalog_token '
            '(SecretRef env:VAR) — fail-closed"}',
        isError: true,
      );
    }
    final action = (args['action'] as String? ?? '').trim();
    try {
      switch (action) {
        case 'items_batch':
          return await _itemsBatch(args, ctx);
        case 'approval_request':
          return await _approvalRequest(args, ctx);
        case 'approval_status':
          return await _approvalStatus(args, ctx);
      }
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'ok': false,
          'error': 'action harus items_batch|approval_request|approval_status',
        }),
        isError: true,
      );
    } on FormatException catch (e) {
      return ToolResult(
        callId: '',
        content: jsonEncode({'ok': false, 'error': 'respons tak valid: ${e.message}'}),
        isError: true,
      );
    } catch (e) {
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'ok': false,
          'error': 'meta_catalog error: ${_redact('$e')}',
        }),
        isError: true,
      );
    }
  }

  /// Upload/update/hapus item katalog massal via `items_batch`.
  Future<ToolResult> _itemsBatch(Map<String, dynamic> args, ToolContext ctx) async {
    final catalog = (args['catalog_id'] as String?)?.trim().isNotEmpty == true
        ? (args['catalog_id'] as String).trim()
        : catalogId;
    if (catalog.isEmpty) {
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'ok': false,
          'error': 'catalog_id wajib (config meta.catalog_id atau argumen)',
        }),
        isError: true,
      );
    }
    final rawItems = args['items'];
    if (rawItems is! List || rawItems.isEmpty) {
      return ToolResult(
        callId: '',
        content: jsonEncode({'ok': false, 'error': 'items wajib (array tidak kosong)'}),
        isError: true,
      );
    }
    if (rawItems.length > _maxItemsPerBatch) {
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'ok': false,
          'error': 'items melebihi batas API ($_maxItemsPerBatch per batch)',
        }),
        isError: true,
      );
    }
    final requests = <Map<String, dynamic>>[];
    for (var i = 0; i < rawItems.length; i++) {
      final it = rawItems[i];
      if (it is! Map) {
        return ToolResult(
          callId: '',
          content: jsonEncode({'ok': false, 'error': 'items[$i] harus objek'}),
          isError: true,
        );
      }
      final err = _validateItem('$i', it);
      if (err != null) {
        return ToolResult(
          callId: '',
          content: jsonEncode({'ok': false, 'error': err}),
          isError: true,
        );
      }
      final method = (it['method'] as String? ?? 'UPDATE').trim().toUpperCase();
      final data = <String, dynamic>{
        'retailer_id': '${it['retailer_id']}'.trim(),
      };
      if (method != 'DELETE') {
        data['title'] = '${it['title']}'.trim();
        data['description'] = '${it['description'] ?? it['title']}'.trim();
        if (it['price'] != null) {
          final currency =
              (it['currency'] as String? ?? 'IDR').trim().toUpperCase();
          data['price'] = '${_priceStr(it['price'])} $currency';
        }
        for (final k in const [
          'image_url',
          'condition',
          'brand',
          'link',
        ]) {
          final v = it[k];
          if (v != null && '${v}'.trim().isNotEmpty) data[k] = '${v}'.trim();
        }
        final availability = it['availability'];
        if (availability != null) data['availability'] = '$availability';
      }
      requests.add({'method': method, 'data': data});
    }
    final url = '$baseUrl/$apiVersion/$catalog/items_batch';
    final egressErr = egressCheck(this, ctx, url);
    if (egressErr != null) {
      return ToolResult(callId: '', content: egressErr, isError: true);
    }
    final item_type = (args['item_type'] as String? ?? 'retail').trim();
    final body = jsonEncode({
      'access_token': accessToken,
      'item_type': item_type.isEmpty ? 'retail' : item_type,
      'allow_upsert': args['allow_upsert'] is bool ? args['allow_upsert'] : true,
      'requests': requests,
    });
    final http.Response res;
    try {
      res = await (_client ?? http.Client())
          .post(Uri.parse(url), body: body, headers: {
        'content-type': 'application/json',
      });
    } catch (e) {
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'ok': false,
          'error': 'items_batch gagal: ${_redact('$e')}',
        }),
        isError: true,
      );
    }
    if (res.statusCode != 200) {
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'ok': false,
          'error':
              'items_batch gagal: HTTP ${res.statusCode} — ${_redact(_snippet(res.body))}',
        }),
        isError: true,
      );
    }
    final decoded = jsonDecode(res.body);
    return ToolResult(
      callId: '',
      content: jsonEncode({
        'ok': true,
        'catalog_id': catalog,
        'submitted': requests.length,
        'item_type': item_type,
        'response': decoded,
      }),
    );
  }

  /// Ajukan persetujuan Marketplace (Marketplace Approval API).
  Future<ToolResult> _approvalRequest(Map<String, dynamic> args, ToolContext ctx) async {
    final target = _targetId(args);
    if (target.isEmpty) {
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'ok': false,
          'error': 'merchant_settings_id wajib (config meta.merchant_settings_id '
              'atau argumen)',
        }),
        isError: true,
      );
    }
    final merchant =
        (args['merchant'] as String? ?? '').trim().isNotEmpty
            ? (args['merchant'] as String).trim()
            : target;
    final url = '$baseUrl/$apiVersion/$target';
    final egressErr = egressCheck(this, ctx, url);
    if (egressErr != null) {
      return ToolResult(callId: '', content: egressErr, isError: true);
    }
    final http.Response res;
    try {
      res = await (_client ?? http.Client()).post(
        Uri.parse(url),
        body: {
          'access_token': accessToken,
          'onsite_commerce_merchant': merchant,
        },
      );
    } catch (e) {
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'ok': false,
          'error': 'approval_request gagal: ${_redact('$e')}',
        }),
        isError: true,
      );
    }
    if (res.statusCode != 200) {
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'ok': false,
          'error':
              'approval_request gagal: HTTP ${res.statusCode} — ${_redact(_snippet(res.body))}',
        }),
        isError: true,
      );
    }
    return ToolResult(
      callId: '',
      content: jsonEncode({
        'ok': true,
        'target_id': target,
        'marketplace_approval_requested': true,
        'response': jsonDecode(res.body),
      }),
    );
  }

  /// Cek status persetujuan Marketplace: via merchant settings
  /// (`?fields=cta,setup_status`) atau via Page (`/shop_setup_status`).
  Future<ToolResult> _approvalStatus(Map<String, dynamic> args, ToolContext ctx) async {
    final pageId = (args['page_id'] as String?)?.trim() ?? '';
    final String url;
    if (pageId.isNotEmpty) {
      url = '$baseUrl/$apiVersion/$pageId/shop_setup_status';
    } else {
      final target = _targetId(args);
      if (target.isEmpty) {
        return ToolResult(
          callId: '',
          content: jsonEncode({
            'ok': false,
            'error': 'merchant_settings_id atau page_id wajib',
          }),
          isError: true,
        );
      }
      url = '$baseUrl/$apiVersion/$target?fields=cta,setup_status';
    }
    final egressErr = egressCheck(this, ctx, url);
    if (egressErr != null) {
      return ToolResult(callId: '', content: egressErr, isError: true);
    }
    final http.Response res;
    try {
      res = await (_client ?? http.Client())
          .get(Uri.parse(url), headers: {'Authorization': 'Bearer $accessToken'});
    } catch (e) {
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'ok': false,
          'error': 'approval_status gagal: ${_redact('$e')}',
        }),
        isError: true,
      );
    }
    if (res.statusCode != 200) {
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'ok': false,
          'error':
              'approval_status gagal: HTTP ${res.statusCode} — ${_redact(_snippet(res.body))}',
        }),
        isError: true,
      );
    }
    final decoded = jsonDecode(res.body);
    return ToolResult(
      callId: '',
      content: jsonEncode({
        'ok': true,
        'via': pageId.isNotEmpty ? 'page' : 'merchant_settings',
        'response': decoded,
      }),
    );
  }

  String _targetId(Map<String, dynamic> args) {
    final override = (args['merchant_settings_id'] as String?)?.trim() ?? '';
    return override.isNotEmpty ? override : merchantSettingsId;
  }

  /// Validasi satu item; kembalikan pesan error atau null.
  String? _validateItem(String idx, Map<dynamic, dynamic> it) {
    final retailerId = '${it['retailer_id'] ?? ''}'.trim();
    if (retailerId.isEmpty) return 'items[$idx]: retailer_id wajib';
    final method = (it['method'] as String? ?? 'UPDATE').trim().toUpperCase();
    if (!const {'CREATE', 'UPDATE', 'DELETE'}.contains(method)) {
      return "items[$idx]: method harus CREATE|UPDATE|DELETE (dapat: $method)";
    }
    if (method != 'DELETE') {
      final title = '${it['title'] ?? ''}'.trim();
      if (title.isEmpty) return 'items[$idx]: title wajib untuk $method';
      final availability = it['availability'];
      if (availability != null &&
          !_availability.contains('$availability')) {
        return "items[$idx]: availability harus salah satu dari "
            "${_availability.join(', ')}";
      }
      final price = it['price'];
      if (price != null) {
        final p = num.tryParse('$price');
        if (p == null || p < 0) return "items[$idx]: price harus angka >= 0";
      }
    }
    return null;
  }

  static String _priceStr(Object price) {
    final p = num.tryParse('$price') ?? 0;
    return p == p.truncateToDouble()
        ? p.toStringAsFixed(0)
        : p.toStringAsFixed(2);
  }

  static String _snippet(String body) {
    final t = body.replaceAll('\n', ' ').trim();
    return t.length > 200 ? t.substring(0, 200) : t;
  }

  /// Hapus nilai yang menyerupai token akses dari pesan error/log.
  static String _redact(String s) {
    var out = s;
    if (accessToken.isNotEmpty) out = out.replaceAll(accessToken, '***');
    return out;
  }
}
