// Listing draft (docs/73, jalur B): `listing_draft` — generator paket
// listing semi-otomasi untuk perusahaan penjualan online lintas
// marketplace: Facebook Marketplace (akun pribadi/C2C), Instagram, TikTok,
// YouTube, X, LinkedIn, Pinterest, Blogger, WordPress.
//
// LATAR KEBIJAKAN (docs/73): Meta tidak menyediakan API publik untuk
// membuat listing Marketplace dari akun pribadi — semua "auto-poster"
// pihak ketiga adalah form-filler browser yang melanggar ToS dan berisiko
// lock akun permanen. Jalur aman: agent menyiapkan seluruh paket listing
// (judul optimal per batas karakter platform, deskripsi/templat, hashtag,
// harga, foto terurut) + deep link form pembuatan listing; manusia
// mem-posting manual via tautan. Ini memangkas 80% pekerjaan tanpa risiko
// ToS. Penjadwalan antrean dipasangkan dengan tool `content_calendar`.
//
// Deterministik penuh: tanpa jaringan, tanpa LLM, clock tersuntik.
// State JSON di workspace `.listing_draft/drafts.json`.

import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

/// `listing_draft` — paket listing siap-posting per platform + deep link.
class ListingDraftTool implements Tool {
  ListingDraftTool({DateTime Function()? clock}) : _clock = clock;

  /// Clock injectable (test deterministik); default UTC sekarang.
  final DateTime Function()? _clock;

  DateTime _now() => (_clock ?? () => DateTime.now().toUtc())();

  /// Counter monotonik statik — id unik walau clock tersuntik tetap.
  static int _seq = 0;

  static const String _dirName = '.listing_draft';
  static const String _fileName = 'drafts.json';
  static const int _maxDrafts = 200;

  static const Set<String> _conditions = {'baru', 'seperti_baru', 'bekas'};
  static const Set<String> _statuses = {
    'ready',
    'posted',
    'failed',
    'cancelled',
  };

  /// Spesifikasi per platform: batas judul/keterangan + deep link form
  /// pembuatan listing. Urutan menentukan urutan output.
  static const Map<String, PlatformSpec> _platforms = {
    'facebook_marketplace': PlatformSpec(
      titleMax: 100,
      bodyMax: 5000,
      hashtags: 0,
      deepLink: 'https://www.facebook.com/marketplace/create',
    ),
    'instagram': PlatformSpec(
      titleMax: 125,
      bodyMax: 2200,
      hashtags: 10,
      deepLink: 'https://www.instagram.com/',
    ),
    'tiktok': PlatformSpec(
      titleMax: 100,
      bodyMax: 2200,
      hashtags: 8,
      deepLink: 'https://www.tiktok.com/upload',
    ),
    'youtube': PlatformSpec(
      titleMax: 100,
      bodyMax: 5000,
      hashtags: 5,
      deepLink: 'https://studio.youtube.com/channel/upload',
    ),
    'x': PlatformSpec(
      titleMax: 0,
      bodyMax: 280,
      hashtags: 3,
      deepLink: 'https://x.com/intent/post',
    ),
    'linkedin': PlatformSpec(
      titleMax: 0,
      bodyMax: 3000,
      hashtags: 5,
      deepLink: 'https://www.linkedin.com/feed/',
    ),
    'pinterest': PlatformSpec(
      titleMax: 100,
      bodyMax: 500,
      hashtags: 4,
      deepLink: 'https://www.pinterest.com/pin-builder/',
    ),
    'blogger': PlatformSpec(
      titleMax: 100,
      bodyMax: 20000,
      hashtags: 0,
      deepLink: 'https://www.blogger.com/blog/post/new',
    ),
    'wordpress': PlatformSpec(
      titleMax: 100,
      bodyMax: 20000,
      hashtags: 0,
      deepLink: 'https://wordpress.com/post/',
    ),
  };

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'listing_draft',
    description:
        'Generator paket listing siap-posting untuk 9 marketplace '
        '(facebook_marketplace, instagram, tiktok, youtube, x, linkedin, '
        'pinterest, blogger, wordpress): judul & deskripsi ter-klamp per '
        'batas karakter platform, hashtag, harga, checklist, dan deep link '
        'form pembuatan listing. Posting dilakukan manual via deep link '
        '(kepatuhan ToS — docs/73); antrean jadwal via content_calendar. '
        'Aksi create|list|show|deep_link|mark|remove. State di workspace '
        '.listing_draft/.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'description': 'create | list | show | deep_link | mark | remove.',
        },
        'name': {
          'type': 'string',
          'description': 'create: nama produk (wajib).',
        },
        'price': {
          'type': 'number',
          'description': 'create: harga (wajib, >= 0).',
        },
        'currency': {
          'type': 'string',
          'description': 'create: mata uang (default IDR).',
        },
        'description': {
          'type': 'string',
          'description': 'create: deskripsi bebas (bullet pakai - di awal baris).',
        },
        'category': {
          'type': 'string',
          'description': 'create: kategori produk, mis. "elektronik".',
        },
        'condition': {
          'type': 'string',
          'description': 'create: baru | seperti_baru | bekas.',
        },
        'location': {
          'type': 'string',
          'description': 'create: lokasi barang, mis. "Jakarta Selatan".',
        },
        'tags': {
          'type': 'array',
          'description': 'create: tag untuk hashtag.',
        },
        'photos': {
          'type': 'array',
          'description': 'create: path/URL foto terurut (foto pertama cover).',
        },
        'platforms': {
          'type': 'array',
          'description':
              'create: platform tujuan (subset nama di atas; default semua).',
        },
        'id': {
          'type': 'string',
          'description': 'show/mark/remove: id draft.',
        },
        'status': {
          'type': 'string',
          'description': 'mark: ready | posted | failed | cancelled.',
        },
        'platform': {
          'type': 'string',
          'description': 'deep_link: platform tujuan.',
        },
      },
      'required': ['action'],
    },
    risk: 'low',
    timeoutSec: 15,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = (args['action'] as String? ?? '').trim();
    try {
      switch (action) {
        case 'create':
          return _done(_create(args, ctx));
        case 'list':
          return _done(_list(ctx));
        case 'show':
          return _done(_show(args, ctx));
        case 'deep_link':
          return _done(_deepLink(args));
        case 'mark':
          return _done(_mark(args, ctx));
        case 'remove':
          return _done(_remove(args, ctx));
      }
      return _err('action harus create|list|show|deep_link|mark|remove');
    } on ArgumentError catch (e) {
      return _err('${e.message ?? 'argumen tidak valid'}');
    } on StateError catch (e) {
      return _err('${e.message}');
    }
  }

  Map<String, dynamic> _create(Map<String, dynamic> args, ToolContext ctx) {
    final name = (args['name'] as String? ?? '').trim();
    if (name.isEmpty) throw ArgumentError('name wajib ada');
    final priceRaw = args['price'];
    final price = priceRaw is num ? priceRaw : num.tryParse('$priceRaw');
    if (price == null || price < 0) {
      throw ArgumentError('price wajib angka >= 0');
    }
    final currency = (args['currency'] as String? ?? 'IDR').trim().toUpperCase();
    final condition = (args['condition'] as String? ?? '').trim();
    if (condition.isNotEmpty && !_conditions.contains(condition)) {
      throw ArgumentError('condition harus salah satu dari: '
          '${_conditions.join(', ')}');
    }
    final platformsRaw = args['platforms'];
    final platforms = (platformsRaw is List && platformsRaw.isNotEmpty)
        ? platformsRaw
            .map((p) => '$p'.trim())
            .where((p) => p.isNotEmpty)
            .toList()
        : _platforms.keys.toList();
    for (final p in platforms) {
      if (!_platforms.containsKey(p)) {
        throw ArgumentError('platform tidak dikenal: $p — pilih dari '
            '${_platforms.keys.join(', ')}');
      }
    }
    final tags = (args['tags'] as List?)
            ?.map((t) => '$t'.trim())
            .where((t) => t.isNotEmpty)
            .toList() ??
        const <String>[];
    final photos = (args['photos'] as List?)
            ?.map((p) => '$p'.trim())
            .where((p) => p.isNotEmpty)
            .toList() ??
        const <String>[];
    final location = (args['location'] as String? ?? '').trim();
    final category = (args['category'] as String? ?? '').trim();
    final description =
        (args['description'] as String? ?? '').trim();

    final store = _load(ctx.workspacePath);
    final drafts = (store['drafts'] as List?) ?? [];
    if (drafts.length >= _maxDrafts) {
      throw StateError('penyimpanan draft penuh (maks $_maxDrafts) — '
          'hapus draft lama dulu');
    }
    final now = _now();
    final id =
        'draft-${now.millisecondsSinceEpoch.toRadixString(36)}-${_seq++}';
    final packages = <Map<String, dynamic>>[];
    for (final p in platforms) {
      final spec = _platforms[p]!;
      final title = spec.titleMax > 0 ? _clip(_title(name, condition), spec.titleMax) : '';
      final hashtags = spec.hashtags > 0
          ? _hashtags([...tags, category], spec.hashtags)
          : const <String>[];
      final body = _clip(
        _body(
          name: name,
          description: description,
          condition: condition,
          category: category,
          location: location,
          currency: currency,
          price: price,
          hashtags: hashtags,
        ),
        spec.bodyMax,
      );
      packages.add({
        'platform': p,
        'title': title,
        'title_chars': title.length,
        'body': body,
        'body_chars': body.length,
        'price_display': '$currency ${_priceStr(price)}',
        'hashtags': hashtags,
        'photos': photos,
        'deep_link': _deepLinkFor(p, body),
        'manual_step': _manualStep(p),
      });
    }
    drafts.add({
      'id': id,
      'name': name,
      'price': price,
      'currency': currency,
      'description': description,
      'category': category,
      'condition': condition,
      'location': location,
      'tags': tags,
      'photos': photos,
      'platforms': platforms,
      'status': 'ready',
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
      'packages': packages,
    });
    store['drafts'] = drafts;
    _save(ctx.workspacePath, store);
    return {
      'id': id,
      'status': 'ready',
      'total_platforms': packages.length,
      'packages': packages,
      'reminder':
          'Posting manual via deep_link per platform (kepatuhan ToS); '
              'jadwalkan antrean dengan tool content_calendar.',
    };
  }

  Map<String, dynamic> _list(ToolContext ctx) {
    final store = _load(ctx.workspacePath);
    final drafts = (store['drafts'] as List?) ?? [];
    return {
      'items': [
        for (final d in drafts)
          if (d is Map)
            {
              'id': '${d['id']}',
              'name': '${d['name']}',
              'price': '${d['currency']} ${_priceStr(d['price'] as num? ?? 0)}',
              'platforms': d['platforms'],
              'status': '${d['status']}',
              'created_at': '${d['created_at']}',
            },
      ],
      'total': drafts.length,
    };
  }

  Map<String, dynamic> _show(Map<String, dynamic> args, ToolContext ctx) {
    final d = _find(args, ctx);
    return {'draft': d};
  }

  Map<String, dynamic> _deepLink(Map<String, dynamic> args) {
    final platform = (args['platform'] as String? ?? '').trim();
    if (!_platforms.containsKey(platform)) {
      throw ArgumentError('platform tidak dikenal: $platform — pilih dari '
          '${_platforms.keys.join(', ')}');
    }
    final text = (args['name'] as String? ?? '').trim();
    final link = _deepLinkFor(platform, text);
    return {'platform': platform, 'deep_link': link};
  }

  Map<String, dynamic> _mark(Map<String, dynamic> args, ToolContext ctx) {
    final status = (args['status'] as String? ?? '').trim();
    if (!_statuses.contains(status)) {
      throw ArgumentError('status harus salah satu dari: '
          '${_statuses.join(', ')}');
    }
    final d = _find(args, ctx);
    d['status'] = status;
    d['updated_at'] = _now().toIso8601String();
    final store = _load(ctx.workspacePath);
    final drafts = (store['drafts'] as List?) ?? [];
    for (var i = 0; i < drafts.length; i++) {
      final other = drafts[i];
      if (other is Map && '${other['id']}' == '${d['id']}') {
        drafts[i] = d;
      }
    }
    store['drafts'] = drafts;
    _save(ctx.workspacePath, store);
    return {'id': '${d['id']}', 'status': status};
  }

  Map<String, dynamic> _remove(Map<String, dynamic> args, ToolContext ctx) {
    final id = (args['id'] as String? ?? '').trim();
    if (id.isEmpty) throw ArgumentError('id wajib ada');
    final store = _load(ctx.workspacePath);
    final drafts = (store['drafts'] as List?) ?? [];
    final before = drafts.length;
    drafts.removeWhere((d) => d is Map && '${d['id']}' == id);
    if (drafts.length == before) {
      throw StateError('id draft tidak ditemukan: $id');
    }
    store['drafts'] = drafts;
    _save(ctx.workspacePath, store);
    return {'id': id, 'removed': true};
  }

  Map<dynamic, dynamic> _find(Map<String, dynamic> args, ToolContext ctx) {
    final id = (args['id'] as String? ?? '').trim();
    if (id.isEmpty) throw ArgumentError('id wajib ada');
    final store = _load(ctx.workspacePath);
    for (final d in (store['drafts'] as List?) ?? []) {
      if (d is Map && '${d['id']}' == id) return d;
    }
    throw StateError('id draft tidak ditemukan: $id');
  }

  /// Judul generik: "Nama — Kondisi".
  String _title(String name, String condition) {
    final cond = _conditionLabel(condition);
    return cond.isEmpty ? name : '$name — $cond';
  }

  /// Templat deskripsi deterministik per paket listing.
  String _body({
    required String name,
    required String description,
    required String condition,
    required String category,
    required String location,
    required String currency,
    required num price,
    required List<String> hashtags,
  }) {
    final buf = StringBuffer();
    final cond = _conditionLabel(condition);
    buf.writeln(name);
    final cat = category.isEmpty ? '' : ' [$category]';
    buf.writeln('${currency} ${_priceStr(price)}$cat'
        '${cond.isEmpty ? '' : ' • $cond'}'
        '${location.isEmpty ? '' : ' • $location'}');
    if (description.isNotEmpty) buf.writeln();
    for (final line in description.split('\n')) {
      final t = line.trim();
      if (t.isEmpty) continue;
      buf.writeln(t.startsWith('-') ? t : '- $t');
    }
    if (hashtags.isNotEmpty) buf.writeln(hashtags.join(' '));
    final out = buf.toString().trim();
    return out;
  }

  static String _conditionLabel(String condition) {
    switch (condition) {
      case 'baru':
        return 'Baru';
      case 'seperti_baru':
        return 'Seperti Baru';
      case 'bekas':
        return 'Bekas';
      default:
        return '';
    }
  }

  /// Hashtag deterministik: token alfanumerik dari tag + kategori,
  /// di-clip ke [max] hashtag pertama (urutan input dipertahankan).
  static List<String> _hashtags(List<String> tags, int max) {
    final seen = <String>{};
    final out = <String>[];
    for (final t in tags) {
      final token =
          RegExp(r'[a-z0-9]+').allMatches(t.toLowerCase()).map((m) => m.group(0)!).join('');
      if (token.isEmpty || !seen.add(token)) continue;
      out.add('#$token');
      if (out.length >= max) break;
    }
    return out;
  }

  /// Deep link form pembuatan listing per platform. X dan LinkedIn
  /// menyisipkan teks (parameter intent resmi mereka); platform lain
  /// membuka form kosong.
  static String _deepLinkFor(String platform, String text) {
    switch (platform) {
      case 'x':
        return 'https://x.com/intent/post'
            '${text.isEmpty ? '' : '?text=${Uri.encodeQueryComponent(text)}'}';
      case 'linkedin':
        return 'https://www.linkedin.com/feed/'
            '${text.isEmpty ? '' : '?shareActive=true&text=${Uri.encodeQueryComponent(text)}'}';
      default:
        return _platforms[platform]!.deepLink;
    }
  }

  /// Langkah manual yang tersisa setelah agent menyiapkan paket.
  static String _manualStep(String platform) {
    switch (platform) {
      case 'facebook_marketplace':
        return 'Buka deep link → tempel judul + deskripsi → pilih kategori & '
            'lokasi → unggah foto (cover pertama) → terbitkan';
      case 'instagram':
        return 'Buat post/Reel via aplikasi → tempel caption → unggah foto '
            '(drive direktori via IG tak tersedia via web)';
      case 'tiktok':
        return 'Buka upload → tempel caption → unggah video/foto';
      case 'youtube':
        return 'Buka Studio upload → tempel judul + deskripsi → unggah video';
      case 'x':
        return 'Buka intent → teks sudah terisi → tambah foto → posting';
      case 'linkedin':
        return 'Buka feed → tempel teks → tambah foto → posting';
      case 'pinterest':
        return 'Buka pin builder → tempel judul + deskripsi → pilih papan → '
            'unggah gambar';
      case 'blogger':
        return 'Buat entri baru → tempel judul + isi → publikasikan';
      case 'wordpress':
        return 'Buka editor post situs Anda → tempel judul + isi → '
            'publikasikan';
      default:
        return 'Posting manual via deep link';
    }
  }

  static String _clip(String s, int max) {
    s = s.trim();
    if (s.length <= max) return s;
    return '${s.substring(0, max - 1)}…';
  }

  static String _priceStr(num p) =>
      p == p.truncateToDouble() ? p.toStringAsFixed(0) : p.toStringAsFixed(2);

  File _storeFile(String workspace) {
    final dir = Directory(
      workspace.endsWith('/') ? '$workspace$_dirName' : '$workspace/$_dirName',
    );
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}/$_fileName');
  }

  Map<String, dynamic> _load(String workspace) {
    final file = _storeFile(workspace);
    if (!file.existsSync()) return {'drafts': <dynamic>[]};
    final raw = file.readAsStringSync();
    if (raw.trim().isEmpty) return {'drafts': <dynamic>[]};
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return {'drafts': <dynamic>[]};
    decoded.putIfAbsent('drafts', () => <dynamic>[]);
    return decoded;
  }

  void _save(String workspace, Map<String, dynamic> store) {
    _storeFile(workspace).writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(store),
    );
  }

  ToolResult _done(Map<String, dynamic> data) => ToolResult(
        callId: '',
        content: jsonEncode({'ok': true, ...data}),
      );

  ToolResult _err(String message) => ToolResult(
        callId: '',
        content: jsonEncode({'ok': false, 'error': message}),
        isError: true,
      );
}

/// Spesifikasi batas + deep link per platform.
class PlatformSpec {
  const PlatformSpec({
    required this.titleMax,
    required this.bodyMax,
    required this.hashtags,
    required this.deepLink,
  });

  /// 0 = platform tidak memakai judul terpisah (caption saja).
  final int titleMax;
  final int bodyMax;
  final int hashtags;
  final String deepLink;
}
