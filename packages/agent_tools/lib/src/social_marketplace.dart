// social_marketplace (docs/69): Facebook Marketplace TIDAK punya API
// resmi untuk listing — kebijakan jujur Tiko: tool ini HANYA
// (1) menyusun draft listing terstruktur dari data produk, dan
// (2) memberi checklist otomatisasi manual via tool browser yang sudah
// ada (computer_use / cloud_browser / cdp_browser), setelah operator
// mengakui dua gerbang: `social.marketplace_browser: true` (config) dan
// `social.marketplace_ack_tos: true` (pengakuan risiko ToS Meta —
// otomatisasi bisa melanggar ketentuan layanan). Tanpa kedua flag →
// tool menolak (fail-closed). Tool ini TIDAK pernah men-drive browser
// sendiri — keputusan eksekusi tetap di tangan operator + approval gate
// tool browser high-risk.

import 'package:agent_core/agent_core.dart';

import 'social_common.dart';

/// Konfigurasi gerbang marketplace (dari config `social:`):
/// [browserEnabled] = social.marketplace_browser;
/// [tosAcknowledged] = social.marketplace_ack_tos.
class SocialMarketplaceGate {
  const SocialMarketplaceGate({
    this.browserEnabled = false,
    this.tosAcknowledged = false,
  });

  final bool browserEnabled;
  final bool tosAcknowledged;
}

class SocialMarketplaceListingTool implements Tool {
  const SocialMarketplaceListingTool({
    required this.gate,
    this.env,
  });

  final SocialMarketplaceGate gate;
  final Map<String, String>? env;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'social_marketplace_listing',
        description:
            'Facebook Marketplace: susun draft listing terstruktur '
            '(title, price, description, category, checklist otomatisasi '
            'via browser tools). TANPA API resmi — tool tidak men-drive '
            'browser; eksekusi manual oleh operator atau via computer_use '
            'dengan approval. Wajib config social.marketplace_browser: '
            'true DAN social.marketplace_ack_tos: true (risiko ToS Meta).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'title': {
              'type': 'string',
              'description': 'Nama produk.',
            },
            'price': {
              'type': 'number',
              'description': 'Harga (angka tanpa simbol).',
            },
            'currency': {'type': 'string'},
            'description': {'type': 'string'},
            'category': {'type': 'string'},
            'condition': {
              'type': 'string',
              'description': 'new | used_like_new | used_good | used_fair.',
            },
            'location': {'type': 'string'},
            'image_urls': {
              'type': 'array',
              'items': {'type': 'string'},
              'description': 'URL foto produk (host publik).',
            },
          },
          'required': ['title', 'price'],
        },
        risk: 'medium',
        timeoutSec: 15,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    if (!gate.browserEnabled || !gate.tosAcknowledged) {
      return ToolResult(
        callId: '',
        content: socialResultErr(
          'Facebook Marketplace tidak punya API resmi. Untuk memakai '
          'tool ini set kedua config: social.marketplace_browser: true '
          'DAN social.marketplace_ack_tos: true (operator menerima risiko '
          'ToS Meta atas otomatisasi). Tanpa itu fail-closed.',
        ),
        isError: true,
      );
    }
    final title = (args['title'] as String? ?? '').trim();
    final price = args['price'];
    if (title.isEmpty || price is! num) {
      return ToolResult(
        callId: '',
        content: socialResultErr('title dan price (angka) wajib'),
        isError: true,
      );
    }
    final currency = (args['currency'] as String? ?? 'IDR').trim();
    final condition =
        (args['condition'] as String? ?? 'new').trim();
    final images = (args['image_urls'] as List?)
            ?.map((e) => '$e'.trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const <String>[];
    final description = (args['description'] as String? ?? '').trim();
    final draft = {
      'listing': {
        'title': socialClip(title, 100),
        'price': {
          'amount': price,
          'currency': currency,
        },
        'description': socialClip(
          description.isEmpty
              ? '${title.trim()} — kondisi $condition. Hubungi untuk '
                  'detail dan pemesanan.'
              : description,
          2000,
        ),
        'category': (args['category'] as String? ?? '').trim(),
        'condition': condition,
        'location': (args['location'] as String? ?? '').trim(),
        'image_urls': images.take(10).toList(),
      },
      'automation_checklist': [
        '1. Login akun Facebook via computer_use/cloud_browser profile '
            'yang sudah login — JANGAN kirim kredensial ke model.',
        '2. Buka facebook.com/marketplace/create — isi form dengan draft '
            'di atas.',
        '3. Upload foto dari URL (unduh manual bila browser tidak bisa '
            'fetch langsung).',
        '4. Set visibilitas listing & lokasi; review sebelum Publish.',
        '5. Publish adalah aksi high-risk → approval gate wajib aktif.',
      ],
      'disclaimer':
          'Otomatisasi Marketplace dapat melanggar ToS Meta; gunakan '
              'draft + checklist ini dengan keputusan operator.',
    };
    return ToolResult(
      callId: '',
      content: socialResultOk('facebook_marketplace', draft),
    );
  }
}
