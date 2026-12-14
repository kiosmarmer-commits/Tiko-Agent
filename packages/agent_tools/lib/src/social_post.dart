// social_post (docs/69): tool posting konten ke platform social/commerce
// via API resmi masing-masing provider. Semua adapter:
// - fail-closed: tanpa kredensial / konfigurasi → error jelas, tanpa
//   fallback diam-diam;
// - kredensial hanya via credential store (provider `oauth:<connection>`)
//   atau env-ref (`env:VAR`) — token tidak pernah tampil di hasil;
// - egress check per URL + SSRF guard untuk unduhan media user;
// - HTTP injectable (pola self_dev) sehingga test deterministik tanpa
//   jaringan;
// - `dry_run` per platform (default false): request disusun tapi tidak
//   dikirim, hasil memuat preview JSON tanpa token.
//
// Yang TIDAK dilakukan sengaja (jujur, docs/69 §3): posting Facebook
// Marketplace (tidak ada API resmi — lihat `social_marketplace_listing`),
// dan unggah media LinkedIn (butuh registrasi aset dua langkah — error
// jelas, bukan silent skip).

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_core/agent_core.dart';

import 'egress.dart';
import 'ssrf.dart';
import 'social_common.dart';

/// Satu permintaan posting yang sudah dinormalisasi (token ter-resolve,
/// argumen tervalidasi) — diteruskan ke adapter platform.
class SocialPostRequest {
  const SocialPostRequest({
    required this.cfg,
    required this.token,
    required this.text,
    required this.title,
    required this.media,
    required this.link,
    required this.status,
    required this.privacy,
    required this.workspace,
    required this.extra,
  });

  final SocialPlatformConfig cfg;
  final String token;
  final String text;
  final String title;
  final List<String> media;
  final String link;
  final String status;
  final String privacy;
  final String workspace;
  final Map<String, dynamic> extra;
}

typedef SocialPostAdapter = Future<Map<String, dynamic>> Function(
  SocialPostRequest req,
  SocialHttp http,
  SocialMediaFetcher fetcher,
);

/// `social_post` — posting konten ke satu platform social. Argumen
/// `media` menerima path file (di dalam workspace) atau URL http(s)
/// publik (beberapa platform mensyaratkan URL publik — error jelas bila
/// tidak cocok, lihat docs/69 §2).
class SocialPostTool implements Tool {
  SocialPostTool({
    required this.platforms,
    this.tokenResolver,
    this.env,
    SocialHttp? http,
    SocialMediaFetcher? fetcher,
  })  : _http = http,
        _fetcher = fetcher;

  final Map<String, SocialPlatformConfig> platforms;
  final SocialTokenResolver? tokenResolver;
  final Map<String, String>? env;
  final SocialHttp? _http;
  final SocialMediaFetcher? _fetcher;

  static const Set<String> supportedPlatforms = {
    'wordpress',
    'blogger',
    'linkedin',
    'x',
    'pinterest',
    'youtube',
    'instagram',
    'facebook_pages',
    'tiktok',
  };

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'social_post',
        description:
            'Posting konten ke platform social/commerce via API resmi: '
            'wordpress, blogger, linkedin, x, pinterest, youtube, '
            'instagram, facebook_pages, tiktok. Platform wajib diaktifkan '
            'di config (social.enabled + social.platforms.<name>.enabled, '
            'default off). Tanpa kredensial tool menolak (fail-closed).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'platform': {
              'type': 'string',
              'description': 'Nama platform (social_post mendukung 9 '
                  'platform — lihat deskripsi).',
            },
            'text': {
              'type': 'string',
              'description': 'Teks posting (caption/message/description).',
            },
            'title': {
              'type': 'string',
              'description': 'Judul (wajib untuk wordpress/blogger/youtube; '
                  'opsional platform lain).',
            },
            'media': {
              'type': 'array',
              'items': {'type': 'string'},
              'description': 'Path file (di workspace) atau URL publik '
                  'http(s). Beberapa platform butuh URL publik.',
            },
            'link': {
              'type': 'string',
              'description': 'Tautan pelengkap (facebook feed, linkedin '
                  'article).',
            },
            'status': {
              'type': 'string',
              'description': 'wordpress/blogger: draft|publish '
                  '(default draft — aman).',
            },
            'privacy': {
              'type': 'string',
              'description': 'youtube: public|unlisted|private '
                  '(default public). tiktok: privacy_level.',
            },
            'board_id': {
              'type': 'string',
              'description': 'pinterest: id board tujuan (override '
                  'config).',
            },
          },
          'required': ['platform', 'text'],
        },
        risk: 'high',
        timeoutSec: 120,
        maxOutputChars: 4000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final platform = (args['platform'] as String? ?? '').trim();
    if (!supportedPlatforms.contains(platform)) {
      return ToolResult(
        callId: '',
        content: socialResultErr(
          'platform "$platform" tidak didukung (didukung: '
          '${supportedPlatforms.join(', ')})',
        ),
        isError: true,
      );
    }
    final cfg = platforms[platform];
    if (cfg == null || !cfg.enabled) {
      return ToolResult(
        callId: '',
        content: socialResultErr(
          'platform $platform tidak diaktifkan (fail-closed) — set '
          '`social.enabled: true` dan '
          '`social.platforms.$platform.enabled: true` di config',
        ),
        isError: true,
      );
    }
    final text = (args['text'] as String? ?? '').trim();
    if (text.isEmpty && (args['media'] as List?) == null) {
      return ToolResult(
        callId: '',
        content: socialResultErr('text atau media wajib ada'),
        isError: true,
      );
    }
    final limitErr = socialCheckTextLimit(platform, text);
    if (limitErr != null) {
      return ToolResult(
        callId: '',
        content: socialResultErr(limitErr),
        isError: true,
      );
    }
    try {
      final token = await socialResolveToken(
        cfg,
        tokenResolver,
        env ?? Platform.environment,
      );
      final req = SocialPostRequest(
        cfg: cfg,
        token: token,
        text: text,
        title: (args['title'] as String? ?? '').trim(),
        media: (args['media'] as List?)
                ?.map((e) => '$e'.trim())
                .where((e) => e.isNotEmpty)
                .toList() ??
            const <String>[],
        link: (args['link'] as String? ?? '').trim(),
        status: (args['status'] as String? ?? 'draft').trim(),
        privacy: (args['privacy'] as String? ?? 'public').trim(),
        workspace: ctx.workspacePath,
        extra: {
          if (args['board_id'] != null) 'board_id': '${args['board_id']}'.trim(),
        },
      );
      if (cfg.dryRun) {
        return ToolResult(
          callId: '',
          content: socialResultOk(platform, {
            'dry_run': true,
            'adapter': platform,
            'title': req.title,
            'text_preview': socialClip(req.text, 200),
            'media_count': req.media.length,
            if (req.link.isNotEmpty) 'link': req.link,
          }),
        );
      }
      final egressErr = _checkEgress(ctx, req);
      if (egressErr != null) {
        return ToolResult(
          callId: '',
          content: socialResultErr(egressErr),
          isError: true,
        );
      }
      final result = await _adapterFor(platform)(
        req,
        _http ?? defaultSocialHttp,
        _fetcher ?? _defaultFetcherWithGuard,
      );
      return ToolResult(callId: '', content: socialResultOk(platform, result));
    } on SocialError catch (e) {
      return ToolResult(
        callId: '',
        content: socialResultErr(e.message),
        isError: true,
      );
    } catch (e) {
      return ToolResult(
        callId: '',
        content: socialResultErr('social_post error: $e'),
        isError: true,
      );
    }
  }

  /// Egress check untuk URL yang dikendalikan config/argumen (api_base,
  /// media, link). Host API resmi tetap konstanta — kebijakan egress
  /// wildcard `*` tetap berlaku lewat egressCheck bila diset.
  String? _checkEgress(ToolContext ctx, SocialPostRequest req) {
    final urls = <String>[
      if (req.cfg.apiBase.isNotEmpty) req.cfg.apiBase,
      ..._splitMedia(req.media).urls,
      if (req.link.isNotEmpty) req.link,
    ];
    for (final url in urls) {
      final err = egressCheck(this, ctx, url);
      if (err != null) return err;
    }
    return null;
  }

  /// Unduh media default dengan SSRF guard (URL user-supplied — loopback /
  /// metadata / privat diblokir sebelum fetch).
  Future<Uint8List> _defaultFetcherWithGuard(String url) async {
    final guardErr = await SsrfGuard().checkUrl(url);
    if (guardErr != null) throw SocialError(guardErr);
    return defaultSocialMediaFetcher(url);
  }

  SocialPostAdapter _adapterFor(String platform) {
    switch (platform) {
      case 'wordpress':
        return _postWordpress;
      case 'blogger':
        return _postBlogger;
      case 'linkedin':
        return _postLinkedin;
      case 'x':
        return _postX;
      case 'pinterest':
        return _postPinterest;
      case 'youtube':
        return _postYoutube;
      case 'instagram':
        return _postInstagram;
      case 'facebook_pages':
        return _postFacebookPages;
      case 'tiktok':
        return _postTiktok;
    }
    throw SocialError('adapter tidak ditemukan: $platform');
  }
}

// ---------------------------------------------------------------------------
// Helper bersama adapter
// ---------------------------------------------------------------------------

Future<Map<String, dynamic>> _sendJson(
  String method,
  Uri uri,
  Map<String, String> headers,
  Object body,
  SocialHttp http,
) =>
    socialSendJson(method, uri, headers, body, http);

String _json(Object o) => jsonEncode(o);

String _textContentToHtml(String text) => text
    .split('\n')
    .map((l) => l.trim())
    .where((l) => l.isNotEmpty)
    .map((l) => '<p>${_escapeHtml(l)}</p>')
    .join('\n');

String _escapeHtml(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

/// Klasifikasi argumen media: URL publik vs path lokal.
({List<String> urls, List<String> localPaths}) _splitMedia(
  List<String> media,
) {
  final urls = <String>[];
  final local = <String>[];
  for (final m in media) {
    final uri = Uri.tryParse(m);
    if (uri != null &&
        uri.hasScheme &&
        const {'http', 'https'}.contains(uri.scheme) &&
        uri.host.isNotEmpty) {
      urls.add(m);
    } else {
      local.add(m);
    }
  }
  return (urls: urls, localPaths: local);
}

Future<Uint8List> _mediaBytes(
  String workspace,
  String pathOrUrl,
  SocialMediaFetcher fetcher,
) async {
  final split = _splitMedia([pathOrUrl]);
  if (split.urls.isNotEmpty) {
    return socialDownloadMedia(fetcher, split.urls.first);
  }
  return socialReadLocalMedia(workspace, pathOrUrl);
}

// ---------------------------------------------------------------------------
// Adapter per platform
// ---------------------------------------------------------------------------

/// WordPress REST API (`/wp-json/wp/v2`) — self-host via api_base atau
/// wordpress.com (api_base `https://public-api.wordpress.com/sites/<site>`).
Future<Map<String, dynamic>> _postWordpress(
  SocialPostRequest req,
  SocialHttp http,
  SocialMediaFetcher fetcher,
) async {
  if (req.cfg.apiBase.isEmpty) {
    throw SocialError(
      'wordpress butuh social.platforms.wordpress.api_base (https://...)',
    );
  }
  final base = req.cfg.apiBase.replaceAll(RegExp(r'/+$'), '');
  final auth = socialAuthHeader(req.cfg, req.token);
  var featuredMedia = 0;
  for (final m in req.media) {
    final bytes = await _mediaBytes(req.workspace, m, fetcher);
    final (status, body) = await http(
      'POST',
      Uri.parse('$base/wp-json/wp/v2/media'),
      {
        ...auth,
        'Content-Type': socialGuessContentType(m),
        'Content-Disposition': 'attachment; filename="tiko-media"',
      },
      bytes,
    );
    if (status < 200 || status >= 300) {
      throw SocialError(
        'upload media wordpress gagal (HTTP $status): '
        '${socialClip(body, 300)}',
      );
    }
    final decoded = jsonDecode(body);
    if (decoded is Map && decoded['id'] is int) {
      featuredMedia = decoded['id'] as int;
    }
  }
  final result = await _sendJson(
    'POST',
    Uri.parse('$base/wp-json/wp/v2/posts'),
    {...auth, 'Content-Type': 'application/json'},
    _json({
      'title': req.title.isEmpty ? socialClip(req.text, 60) : req.title,
      'content': _textContentToHtml(req.text),
      'status': req.status == 'publish' ? 'publish' : 'draft',
      if (featuredMedia > 0) 'featured_media': featuredMedia,
    }),
    http,
  );
  return {
    'id': result['id'],
    'url': result['link'],
    'status': result['status'],
  };
}

/// Blogger API v3 — posts.insert.
Future<Map<String, dynamic>> _postBlogger(
  SocialPostRequest req,
  SocialHttp http,
  SocialMediaFetcher fetcher,
) async {
  final blogId = req.cfg.accountId;
  if (blogId.isEmpty) {
    throw SocialError('blogger butuh social.platforms.blogger.account_id');
  }
  final split = _splitMedia(req.media);
  final content = StringBuffer(_textContentToHtml(req.text));
  for (final url in split.urls) {
    content.writeln('<img src="${_escapeHtml(url)}" alt="">');
  }
  if (split.localPaths.isNotEmpty) {
    throw SocialError(
      'blogger butuh media berupa URL publik (gambar di-host dulu, mis. '
      'via upload_s3) — path lokal tidak bisa di-embed langsung',
    );
  }
  final result = await _sendJson(
    'POST',
    Uri.parse(
      'https://blogger.googleapis.com/v3/blogs/$blogId/posts/?isDraft='
      '${req.status == 'publish' ? 'false' : 'true'}',
    ),
    {...socialAuthHeader(req.cfg, req.token), 'Content-Type': 'application/json'},
    _json({
      'title': req.title.isEmpty ? socialClip(req.text, 60) : req.title,
      'content': content.toString(),
    }),
    http,
  );
  return {
    'id': result['id'],
    'url': result['url'],
  };
}

/// LinkedIn UGC Posts — text share, article via `link`, dan gambar via
/// asset registration dua langkah (registerUpload → PUT bytes → post).
Future<Map<String, dynamic>> _postLinkedin(
  SocialPostRequest req,
  SocialHttp http,
  SocialMediaFetcher fetcher,
) async {
  if (req.cfg.accountId.isEmpty) {
    throw SocialError(
      'linkedin butuh social.platforms.linkedin.account_id '
      '(urn:li:person:<id> atau id numerik member)',
    );
  }
  var author = req.cfg.accountId;
  if (!author.startsWith('urn:')) author = 'urn:li:person:$author';
  final isArticle = req.link.isNotEmpty;
  final auth = socialAuthHeader(req.cfg, req.token);

  final mediaRefs = <Map<String, dynamic>>[];
  if (req.media.isNotEmpty) {
    if (req.media.length > 1) {
      throw SocialError('linkedin hanya menerima satu gambar per post');
    }
    if (req.media.first.toLowerCase().endsWith('.mp4')) {
      throw SocialError(
        'unggah video LinkedIn (multi-part + transcode) belum '
        'diimplementasi — gunakan gambar saja (jujur; docs/69 §5)',
      );
    }
    // 1) Register asset (recipe feedshare-image).
    final registered = await _sendJson(
      'POST',
      Uri.parse('https://api.linkedin.com/v2/assets?action=registerUpload'),
      {...auth, 'Content-Type': 'application/json'},
      _json({
        'registerUploadRequest': {
          'owner': author,
          'recipes': ['urn:li:digitalmediaRecipe:feedshare-image'],
          'serviceRelationships': [
            {
              'identifier': 'urn:li:userGeneratedContent',
              'relationshipType': 'OWNER',
            },
          ],
        },
      }),
      http,
    );
    final value = registered['value'];
    if (value is! Map) {
      throw SocialError(
        'linkedin registerUpload tanpa value (respons tidak wajar)',
      );
    }
    final assetUrn = '${value['asset'] ?? ''}';
    final mechanism = value['uploadMechanism'];
    final httpReq = mechanism is Map
        ? mechanism['com.linkedin.digitalmedia.uploading.'
            'MediaUploadHttpRequest']
        : null;
    final uploadUrl = httpReq is Map ? '${httpReq['uploadUrl'] ?? ''}' : '';
    if (assetUrn.isEmpty || uploadUrl.isEmpty) {
      throw SocialError(
        'linkedin registerUpload tanpa asset/uploadUrl (respons tidak wajar)',
      );
    }
    // 2) Upload byte gambar ke uploadUrl (PUT).
    final bytes = await _mediaBytes(req.workspace, req.media.first, fetcher);
    final (putStatus, putBody) = await http(
      'PUT',
      Uri.parse(uploadUrl),
      {...auth, 'Content-Type': socialGuessContentType(req.media.first)},
      bytes,
    );
    if (putStatus < 200 || putStatus >= 300) {
      throw SocialError(
        'upload gambar LinkedIn gagal (HTTP $putStatus): '
        '${socialClip(putBody, 300)}',
      );
    }
    mediaRefs.add({
      'status': 'READY',
      'media': assetUrn,
      if (req.title.isNotEmpty)
        'title': {'text': req.title},
    });
  }

  final result = await _sendJson(
    'POST',
    Uri.parse('https://api.linkedin.com/v2/ugcPosts'),
    {...auth, 'Content-Type': 'application/json'},
    _json({
      'author': author,
      'lifecycleState': 'PUBLISHED',
      'specificContent': {
        'com.linkedin.ugc.ShareContent': {
          'shareCommentary': {'text': req.text},
          'shareMediaCategory': mediaRefs.isNotEmpty
              ? 'IMAGE'
              : (isArticle ? 'ARTICLE' : 'NONE'),
          if (mediaRefs.isNotEmpty) 'media': mediaRefs,
          if (mediaRefs.isEmpty && isArticle)
            'media': [
              {
                'status': 'READY',
                'originalUrl': req.link,
              },
            ],
        },
      },
      'visibility': {
        'com.linkedin.ugc.MemberNetworkVisibility': 'PUBLIC',
      },
    }),
    http,
  );
  return {'id': result['id']};
}

/// X API v2 — POST /2/tweets (+ upload media v1.1 bila ada).
Future<Map<String, dynamic>> _postX(
  SocialPostRequest req,
  SocialHttp http,
  SocialMediaFetcher fetcher,
) async {
  final mediaIds = <String>[];
  for (final m in req.media) {
    final bytes = await _mediaBytes(req.workspace, m, fetcher);
    final (status, body) = await http(
      'POST',
      Uri.parse('https://upload.twitter.com/1.1/media/upload.json'),
      {
        ...socialAuthHeader(req.cfg, req.token),
        'Content-Type': 'application/octet-stream',
      },
      bytes,
    );
    if (status < 200 || status >= 300) {
      throw SocialError(
        'upload media X gagal (HTTP $status): ${socialClip(body, 300)}',
      );
    }
    final decoded = jsonDecode(body);
    if (decoded is Map && decoded['media_id_string'] != null) {
      mediaIds.add('${decoded['media_id_string']}');
    }
  }
  final result = await _sendJson(
    'POST',
    Uri.parse('https://api.twitter.com/2/tweets'),
    {...socialAuthHeader(req.cfg, req.token), 'Content-Type': 'application/json'},
    _json({
      'text': req.text,
      if (mediaIds.isNotEmpty)
        'media': {'media_ids': mediaIds},
    }),
    http,
  );
  final data = result['data'];
  return {
    'id': data is Map ? data['id'] : result['id'],
  };
}

/// Pinterest API v5 — pins.create (media wajib URL publik).
Future<Map<String, dynamic>> _postPinterest(
  SocialPostRequest req,
  SocialHttp http,
  SocialMediaFetcher fetcher,
) async {
  final boardId = (req.extra['board_id'] as String?) ?? req.cfg.accountId;
  if (boardId.isEmpty) {
    throw SocialError(
      'pinterest butuh board_id (argumen board_id atau '
      'social.platforms.pinterest.account_id)',
    );
  }
  final split = _splitMedia(req.media);
  if (split.urls.isEmpty) {
    throw SocialError(
      'pinterest butuh media berupa URL gambar publik (image_url) — '
      'host dulu via upload_s3 lalu pakai URL hasilnya',
    );
  }
  final result = await _sendJson(
    'POST',
    Uri.parse('https://api.pinterest.com/v5/pins'),
    {...socialAuthHeader(req.cfg, req.token), 'Content-Type': 'application/json'},
    _json({
      'board_id': boardId,
      'description': req.text,
      if (req.title.isNotEmpty) 'title': req.title,
      'media_source': {
        'source_type': 'image_url',
        'url': split.urls.first,
      },
    }),
    http,
  );
  return {'id': result['id']};
}

/// YouTube Data API v3 — videos.insert (multipart/related).
Future<Map<String, dynamic>> _postYoutube(
  SocialPostRequest req,
  SocialHttp http,
  SocialMediaFetcher fetcher,
) async {
  if (req.media.isEmpty) {
    throw SocialError('youtube butuh satu file video (argumen media)');
  }
  if (req.media.length > 1) {
    throw SocialError('youtube hanya menerima satu video per post');
  }
  final bytes = await _mediaBytes(req.workspace, req.media.first, fetcher);
  final metadata = {
    'snippet': {
      'title': req.title.isEmpty ? socialClip(req.text, 60) : req.title,
      'description': req.text,
    },
    'status': {
      'privacyStatus':
          const {'public', 'unlisted', 'private'}.contains(req.privacy)
              ? req.privacy
              : 'public',
    },
  };
  final boundary = 'tiko-social-youtube-boundary';
  final metaBytes = utf8.encode(
    '--$boundary\r\n'
    'Content-Type: application/json; charset=UTF-8\r\n\r\n'
    '${_json(metadata)}\r\n'
    '--$boundary\r\n'
    'Content-Type: video/*\r\n\r\n',
  );
  final tailBytes = utf8.encode('\r\n--$boundary--\r\n');
  final body = <int>[...metaBytes, ...bytes, ...tailBytes];
  final result = await _sendJson(
    'POST',
    Uri.parse(
      'https://www.googleapis.com/upload/youtube/v3/videos'
      '?uploadType=multipart&part=snippet,status',
    ),
    {
      ...socialAuthHeader(req.cfg, req.token),
      'Content-Type': 'multipart/related; boundary=$boundary',
    },
    body,
    http,
  );
  return {
    'id': result['id'],
    'url': 'https://www.youtube.com/watch?v=${result['id']}',
    'privacy': req.privacy,
  };
}

/// Instagram Graph API — dua langkah: media container → publish.
/// Media wajib URL publik (persyaratan Graph API; file lokal tidak bisa).
Future<Map<String, dynamic>> _postInstagram(
  SocialPostRequest req,
  SocialHttp http,
  SocialMediaFetcher fetcher,
) async {
  final igUserId = req.cfg.accountId;
  if (igUserId.isEmpty) {
    throw SocialError(
      'instagram butuh social.platforms.instagram.account_id (ig_user_id '
      'dari akun Business/Creator yang terhubung Facebook Page)',
    );
  }
  final split = _splitMedia(req.media);
  if (split.urls.length != 1 || split.localPaths.isNotEmpty) {
    throw SocialError(
      'instagram butuh tepat satu media berupa URL publik (image_url / '
      'video_url) — host dulu via upload_s3',
    );
  }
  final isVideo = split.urls.first.toLowerCase().endsWith('.mp4');
  final token = req.token;
  final container = await _sendJson(
    'POST',
    Uri.parse('https://graph.facebook.com/v21.0/$igUserId/media'),
    const {'Content-Type': 'application/x-www-form-urlencoded'},
    {
      if (isVideo) 'media_type': 'REELS',
      if (isVideo) 'video_url': split.urls.first,
      if (!isVideo) 'image_url': split.urls.first,
      'caption': req.text,
      'access_token': token,
    }
        .entries
        .map((e) =>
            '${Uri.encodeQueryComponent(e.key)}='
            '${Uri.encodeQueryComponent(e.value)}')
        .join('&'),
    http,
  );
  final creationId = '${container['id'] ?? ''}';
  if (creationId.isEmpty) {
    throw SocialError('instagram container tanpa id (respons tidak wajar)');
  }
  final publish = await _sendJson(
    'POST',
    Uri.parse('https://graph.facebook.com/v21.0/$igUserId/media_publish'),
    const {'Content-Type': 'application/x-www-form-urlencoded'},
    'creation_id=${Uri.encodeQueryComponent(creationId)}'
        '&access_token=${Uri.encodeQueryComponent(token)}',
    http,
  );
  return {'id': publish['id'], 'container_id': creationId};
}

/// Facebook Pages Graph API — feed (text/link), photos (URL), videos (URL).
Future<Map<String, dynamic>> _postFacebookPages(
  SocialPostRequest req,
  SocialHttp http,
  SocialMediaFetcher fetcher,
) async {
  final pageId = req.cfg.accountId;
  if (pageId.isEmpty) {
    throw SocialError(
      'facebook_pages butuh social.platforms.facebook_pages.account_id '
      '(page id) — token harus Page access token (dari /me/accounts)',
    );
  }
  final token = req.token;
  String form(Map<String, String> fields) => fields.entries
      .map((e) =>
          '${Uri.encodeQueryComponent(e.key)}='
          '${Uri.encodeQueryComponent(e.value)}')
      .join('&');
  final split = _splitMedia(req.media);
  if (split.localPaths.isNotEmpty) {
    throw SocialError(
      'facebook_pages butuh media berupa URL publik (Graph API '
      'url/file_url) — host dulu via upload_s3',
    );
  }
  if (split.urls.isNotEmpty) {
    final isVideo = split.urls.first.toLowerCase().endsWith('.mp4');
    final result = await _sendJson(
      'POST',
      Uri.parse(
        'https://graph.facebook.com/v21.0/$pageId/${isVideo ? 'videos' : 'photos'}',
      ),
      const {'Content-Type': 'application/x-www-form-urlencoded'},
      form({
        if (isVideo) 'file_url': split.urls.first,
        if (!isVideo) 'url': split.urls.first,
        if (isVideo)
          'description': req.text
        else
          'caption': req.text,
        'access_token': token,
      }),
      http,
    );
    return {
      'id': result['post_id'] ?? result['id'],
    };
  }
  final result = await _sendJson(
    'POST',
    Uri.parse('https://graph.facebook.com/v21.0/$pageId/feed'),
    const {'Content-Type': 'application/x-www-form-urlencoded'},
    form({
      'message': req.text,
      if (req.link.isNotEmpty) 'link': req.link,
      'access_token': token,
    }),
    http,
  );
  return {'id': result['id']};
}

/// TikTok Content Posting API — init PULL_FROM_URL (video wajib URL
/// publik yang bisa di-pull TikTok; host via upload_s3).
Future<Map<String, dynamic>> _postTiktok(
  SocialPostRequest req,
  SocialHttp http,
  SocialMediaFetcher fetcher,
) async {
  final split = _splitMedia(req.media);
  if (split.urls.length != 1 || split.localPaths.isNotEmpty) {
    throw SocialError(
      'tiktok butuh tepat satu video berupa URL publik (PULL_FROM_URL) — '
      'host dulu via upload_s3',
    );
  }
  final privacy = const {
    'public': 'PUBLIC_TO_EVERYONE',
    'unlisted': 'SELF_ONLY',
    'private': 'SELF_ONLY',
  }[req.privacy] ?? 'PUBLIC_TO_EVERYONE';
  final result = await _sendJson(
    'POST',
    Uri.parse('https://open.tiktokapis.com/v2/post/publish/content/init/'),
    {...socialAuthHeader(req.cfg, req.token), 'Content-Type': 'application/json'},
    _json({
      'post_info': {
        'title': socialClip(req.text, 2200),
        'privacy_level': privacy,
        'disable_duet': false,
        'disable_comment': false,
        'disable_stitch': false,
      },
      'source_info': {
        'source': 'PULL_FROM_URL',
        'video_url': split.urls.first,
      },
    }),
    http,
  );
  final data = result['data'];
  return {
    'publish_id': data is Map ? data['publish_id'] : result['publish_id'],
    'note': 'client belum audited → video berstatus SELF_ONLY '
        'sampai app review TikTok lolos (jujur)',
  };
}
