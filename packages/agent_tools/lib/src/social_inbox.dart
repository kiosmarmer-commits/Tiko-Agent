// social_inbox (docs/69): baca komentar/mention + balas, via API resmi
// platform (pola inbox yang sama dengan gateway chat: poll → moderat →
// balas). Read-only untuk `list`; `reply` adalah aksi berdampak (risk
// high, approval gate). Fail-closed + kredensial seperti social_post.
// Platform tanpa API komentar yang layak (pinterest) atau ber-status
// review (tiktok) menolak dengan pesan jujur — bukan silent skip.

import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

import 'social_common.dart';

class SocialInboxTool implements Tool {
  SocialInboxTool({
    required this.platforms,
    this.tokenResolver,
    this.env,
    SocialHttp? http,
  }) : _http = http;

  final Map<String, SocialPlatformConfig> platforms;
  final SocialTokenResolver? tokenResolver;
  final Map<String, String>? env;
  final SocialHttp? _http;

  static const Set<String> inboxPlatforms = {
    'x',
    'facebook_pages',
    'instagram',
    'youtube',
    'wordpress',
    'blogger',
    'linkedin',
  };

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'social_inbox',
        description:
            'Baca komentar/mention (action=list) dan balas '
            '(action=reply, butuh target_id) di platform social via API '
            'resmi: x, facebook_pages, instagram, youtube, wordpress, '
            'blogger, linkedin. Read-only untuk list; reply high-risk. '
            'Fail-closed tanpa kredensial.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'description': 'list | reply.',
            },
            'platform': {
              'type': 'string',
              'description': 'Platform tujuan (lihat deskripsi).',
            },
            'post_id': {
              'type': 'string',
              'description': 'Opsional — filter per post (blogger wajib).',
            },
            'target_id': {
              'type': 'string',
              'description': 'reply: id komentar/tweet tujuan.',
            },
            'text': {
              'type': 'string',
              'description': 'reply: isi balasan.',
            },
          },
          'required': ['action', 'platform'],
        },
        risk: 'medium',
        timeoutSec: 60,
        maxOutputChars: 8000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = (args['action'] as String? ?? '').trim();
    final platform = (args['platform'] as String? ?? '').trim();
    if (action != 'list' && action != 'reply') {
      return ToolResult(
        callId: '',
        content: socialResultErr('action harus list atau reply'),
        isError: true,
      );
    }
    if (!inboxPlatforms.contains(platform)) {
      return ToolResult(
        callId: '',
        content: socialResultErr(
          'platform "$platform" tidak didukung inbox (didukung: '
          '${inboxPlatforms.join(', ')})',
        ),
        isError: true,
      );
    }
    final cfg = platforms[platform];
    if (cfg == null || !cfg.enabled) {
      return ToolResult(
        callId: '',
        content: socialResultErr(
          'platform $platform tidak diaktifkan (fail-closed)',
        ),
        isError: true,
      );
    }
    final http = _http ?? defaultSocialHttp;
    final env = this.env ?? Platform.environment;
    try {
      final token = await socialResolveToken(cfg, tokenResolver, env);
      final result = action == 'list'
          ? await _list(platform, cfg, token, args, http)
          : await _reply(platform, cfg, token, args, http);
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
        content: socialResultErr('social_inbox error: $e'),
        isError: true,
      );
    }
  }

  Future<Map<String, dynamic>> _list(
    String platform,
    SocialPlatformConfig cfg,
    String token,
    Map<String, dynamic> args,
    SocialHttp http,
  ) async {
    switch (platform) {
      case 'x':
        return _listX(cfg, token, args, http);
      case 'facebook_pages':
        return _listFacebook(cfg, token, args, http);
      case 'instagram':
        return _listInstagram(cfg, token, args, http);
      case 'youtube':
        return _listYoutube(cfg, token, args, http);
      case 'wordpress':
        return _listWordpress(cfg, token, args, http);
      case 'blogger':
        return _listBlogger(cfg, token, args, http);
      case 'linkedin':
        return _listLinkedin(cfg, token, args, http);
    }
    throw SocialError('list tidak didukung: $platform');
  }

  Future<Map<String, dynamic>> _reply(
    String platform,
    SocialPlatformConfig cfg,
    String token,
    Map<String, dynamic> args,
    SocialHttp http,
  ) async {
    final targetId = (args['target_id'] as String? ?? '').trim();
    final text = (args['text'] as String? ?? '').trim();
    if (targetId.isEmpty || text.isEmpty) {
      throw SocialError('reply butuh target_id dan text');
    }
    final limitErr = socialCheckTextLimit(platform, text);
    if (limitErr != null) throw SocialError(limitErr);
    switch (platform) {
      case 'x':
        final r = await socialSendJson(
          'POST',
          Uri.parse('https://api.twitter.com/2/tweets'),
          {
            ...socialAuthHeader(cfg, token),
            'Content-Type': 'application/json',
          },
          socialFormJson({
            'text': text,
            'reply': {'in_reply_to_tweet_id': targetId},
          }),
          http,
        );
        final data = r['data'];
        return {'reply_id': data is Map ? data['id'] : r['id']};
      case 'facebook_pages':
        final r = await socialSendJson(
          'POST',
          Uri.parse(
            'https://graph.facebook.com/v21.0/$targetId/comments',
          ),
          const {'Content-Type': 'application/x-www-form-urlencoded'},
          socialForm({'message': text, 'access_token': token}),
          http,
        );
        return {'reply_id': r['id']};
      case 'instagram':
        final r = await socialSendJson(
          'POST',
          Uri.parse('https://graph.facebook.com/v21.0/$targetId/replies'),
          const {'Content-Type': 'application/x-www-form-urlencoded'},
          socialForm({'message': text, 'access_token': token}),
          http,
        );
        return {'reply_id': r['id']};
      case 'youtube':
        final r = await socialSendJson(
          'POST',
          Uri.parse(
            'https://www.googleapis.com/youtube/v3/comments?part=snippet',
          ),
          {
            ...socialAuthHeader(cfg, token),
            'Content-Type': 'application/json',
          },
          socialFormJson({
            'snippet': {
              'parentId': targetId,
              'textOriginal': text,
            },
          }),
          http,
        );
        return {'reply_id': r['id']};
      case 'wordpress':
        final postId = (args['post_id'] as String? ?? '').trim();
        final base = _wordpressBase(cfg);
        final r = await socialSendJson(
          'POST',
          Uri.parse('$base/wp-json/wp/v2/comments'),
          {...socialAuthHeader(cfg, token), 'Content-Type': 'application/json'},
          socialFormJson({
            'post': int.tryParse(postId) ?? 0,
            'parent': int.tryParse(targetId) ?? 0,
            'content': text,
          }),
          http,
        );
        return {'reply_id': r['id']};
      case 'blogger':
        final blogId = cfg.accountId;
        final postId = (args['post_id'] as String? ?? '').trim();
        if (blogId.isEmpty || postId.isEmpty) {
          throw SocialError(
            'blogger reply butuh account_id (blog) dan post_id',
          );
        }
        final r = await socialSendJson(
          'POST',
          Uri.parse(
            'https://blogger.googleapis.com/v3/blogs/$blogId/posts/'
            '$postId/comments',
          ),
          {...socialAuthHeader(cfg, token), 'Content-Type': 'application/json'},
          socialFormJson({'content': text}),
          http,
        );
        return {'reply_id': r['id']};
      case 'linkedin':
        final r = await socialSendJson(
          'POST',
          Uri.parse(
            'https://api.linkedin.com/v2/socialActions/'
            '${Uri.encodeComponent(targetId)}/comments',
          ),
          {...socialAuthHeader(cfg, token), 'Content-Type': 'application/json'},
          socialFormJson({
            'actor': cfg.accountId.startsWith('urn:')
                ? cfg.accountId
                : 'urn:li:person:${cfg.accountId}',
            'object': targetId,
            'message': {'text': text},
          }),
          http,
        );
        return {'reply_id': r['id']};
    }
    throw SocialError('reply tidak didukung: $platform');
  }

  Future<Map<String, dynamic>> _listX(
    SocialPlatformConfig cfg,
    String token,
    Map<String, dynamic> args,
    SocialHttp http,
  ) async {
    if (cfg.accountId.isEmpty) {
      throw SocialError(
        'x inbox butuh social.platforms.x.account_id (user id numerik '
        'dari /2/users/me)',
      );
    }
    final r = await socialSendJson(
      'GET',
      Uri.parse(
        'https://api.twitter.com/2/users/${Uri.encodeComponent(cfg.accountId)}'
        '/mentions?max_results=20',
      ),
      socialAuthHeader(cfg, token),
      '',
      http,
    );
    return {'items': _normalizeItems(r['data'], 'text')};
  }

  Future<Map<String, dynamic>> _listFacebook(
    SocialPlatformConfig cfg,
    String token,
    Map<String, dynamic> args,
    SocialHttp http,
  ) async {
    if (cfg.accountId.isEmpty) {
      throw SocialError('facebook_pages butuh account_id (page id)');
    }
    final postId = (args['post_id'] as String? ?? '').trim();
    final path = postId.isNotEmpty
        ? 'https://graph.facebook.com/v21.0/$postId'
            '/comments?access_token=${Uri.encodeComponent(token)}'
        : 'https://graph.facebook.com/v21.0/${cfg.accountId}/posts'
            '?fields=id,message,comments{message,from{name}}'
            '&access_token=${Uri.encodeComponent(token)}';
    final r = await socialSendJson('GET', Uri.parse(path), const {}, '', http);
    final items = <dynamic>[];
    if (postId.isNotEmpty) {
      items.addAll(_normalizeItems(r['data'], 'message'));
    } else {
      for (final post in (r['data'] as List? ?? const [])) {
        if (post is! Map) continue;
        final comments = post['comments'];
        final list = comments is Map ? comments['data'] : null;
        items.addAll(_normalizeItems(list, 'message'));
      }
    }
    return {'items': items};
  }

  Future<Map<String, dynamic>> _listInstagram(
    SocialPlatformConfig cfg,
    String token,
    Map<String, dynamic> args,
    SocialHttp http,
  ) async {
    if (cfg.accountId.isEmpty) {
      throw SocialError('instagram butuh account_id (ig_user_id)');
    }
    final r = await socialSendJson(
      'GET',
      Uri.parse(
        'https://graph.facebook.com/v21.0/${cfg.accountId}/media'
        '?fields=id,caption,comments{text,username}'
        '&access_token=${Uri.encodeComponent(token)}',
      ),
      const {},
      '',
      http,
    );
    final items = <dynamic>[];
    for (final media in (r['data'] as List? ?? const [])) {
      if (media is! Map) continue;
      final comments = media['comments'];
      items.addAll(
        _normalizeItems(comments is Map ? comments['data'] : null, 'text'),
      );
    }
    return {'items': items};
  }

  Future<Map<String, dynamic>> _listYoutube(
    SocialPlatformConfig cfg,
    String token,
    Map<String, dynamic> args,
    SocialHttp http,
  ) async {
    if (cfg.accountId.isEmpty) {
      throw SocialError(
        'youtube butuh account_id (channel id) untuk commentThreads',
      );
    }
    final r = await socialSendJson(
      'GET',
      Uri.parse(
        'https://www.googleapis.com/youtube/v3/commentThreads'
        '?part=snippet&allThreadsRelatedToChannelId='
        '${Uri.encodeComponent(cfg.accountId)}&maxResults=20'
        '&access_token=${Uri.encodeComponent(token)}',
      ),
      const {},
      '',
      http,
    );
    final items = <dynamic>[];
    for (final thread in (r['items'] as List? ?? const [])) {
      if (thread is! Map) continue;
      final snippet = thread['snippet'];
      final top = snippet is Map
          ? snippet['topLevelComment']
          : null;
      final topSnippet = top is Map ? top['snippet'] : null;
      if (topSnippet is Map) {
        items.add({
          'id': top['id'],
          'from': topSnippet['authorDisplayName'],
          'text': topSnippet['textOriginal'],
        });
      }
    }
    return {'items': items};
  }

  Future<Map<String, dynamic>> _listWordpress(
    SocialPlatformConfig cfg,
    String token,
    Map<String, dynamic> args,
    SocialHttp http,
  ) async {
    final base = _wordpressBase(cfg);
    final r = await socialSendJson(
      'GET',
      Uri.parse('$base/wp-json/wp/v2/comments?per_page=20'),
      socialAuthHeader(cfg, token),
      '',
      http,
    );
    return {'items': _normalizeItems(r['raw'], 'content')};
  }

  Future<Map<String, dynamic>> _listBlogger(
    SocialPlatformConfig cfg,
    String token,
    Map<String, dynamic> args,
    SocialHttp http,
  ) async {
    final blogId = cfg.accountId;
    final postId = (args['post_id'] as String? ?? '').trim();
    if (blogId.isEmpty || postId.isEmpty) {
      throw SocialError(
        'blogger list butuh account_id (blog) dan post_id',
      );
    }
    final r = await socialSendJson(
      'GET',
      Uri.parse(
        'https://blogger.googleapis.com/v3/blogs/$blogId/posts/'
        '$postId/comments?maxResults=20',
      ),
      socialAuthHeader(cfg, token),
      '',
      http,
    );
    return {'items': _normalizeItems(r['items'], 'content')};
  }

  Future<Map<String, dynamic>> _listLinkedin(
    SocialPlatformConfig cfg,
    String token,
    Map<String, dynamic> args,
    SocialHttp http,
  ) async {
    final urn = (args['post_id'] as String? ?? '').trim();
    if (urn.isEmpty) {
      throw SocialError(
        'linkedin list butuh post_id berupa URN aktivitas '
        '(urn:li:share:<id> / ugcPost)',
      );
    }
    final r = await socialSendJson(
      'GET',
      Uri.parse(
        'https://api.linkedin.com/v2/socialActions/'
        '${Uri.encodeComponent(urn)}/comments',
      ),
      socialAuthHeader(cfg, token),
      '',
      http,
    );
    return {'items': _normalizeItems(r['elements'], 'message')};
  }

  String _wordpressBase(SocialPlatformConfig cfg) {
    if (cfg.apiBase.isEmpty) {
      throw SocialError(
        'wordpress butuh social.platforms.wordpress.api_base',
      );
    }
    return cfg.apiBase.replaceAll(RegExp(r'/+$'), '');
  }

  /// Normalisasi daftar item platform ke bentuk seragam
  /// {id, from, text} — toleran struktur beragam (message/text/content).
  List<dynamic> _normalizeItems(dynamic data, String textField) {
    final items = <dynamic>[];
    for (final e in (data as List? ?? const [])) {
      if (e is! Map) continue;
      var text = e[textField];
      if (text is Map) text = text['rendered'] ?? text['text'] ?? '';
      items.add({
        'id': e['id'],
        'from': e['from'] is Map
            ? (e['from']['name'] ?? e['from']['username'])
            : (e['username'] ?? e['authorDisplayName']),
        'text': '$text',
      });
    }
    return items;
  }
}

/// Encode map ke JSON string (untuk body JSON di adapter inbox).
String socialFormJson(Object o) => jsonEncode(o);
