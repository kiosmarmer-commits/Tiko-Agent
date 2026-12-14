// social_analytics (docs/69): metrik engagement read-only via API resmi
// platform (insights/statistics). Tanpa aksi berdampak — hanya GET.
// Fail-closed + kredensial seperti social_post. Metrik yang tidak
// tersedia untuk tier token tertentu dikembalikan apa adanya (error API
// diteruskan, tidak dibungkus diam-diam).

import 'dart:io';

import 'package:agent_core/agent_core.dart';

import 'social_common.dart';

class SocialAnalyticsTool implements Tool {
  SocialAnalyticsTool({
    required this.platforms,
    this.tokenResolver,
    this.env,
    SocialHttp? http,
  }) : _http = http;

  final Map<String, SocialPlatformConfig> platforms;
  final SocialTokenResolver? tokenResolver;
  final Map<String, String>? env;
  final SocialHttp? _http;

  static const Set<String> analyticsPlatforms = {
    'facebook_pages',
    'instagram',
    'x',
    'youtube',
    'pinterest',
    'wordpress',
  };

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'social_analytics',
        description:
            'Ambil metrik engagement read-only via API resmi platform: '
            'facebook_pages & instagram (insights), x (public_metrics per '
            'tweet), youtube (statistics per video), pinterest '
            '(pin analytics), wordpress (stats situs wordpress.com). '
            'Tanpa aksi berdampak. Fail-closed tanpa kredensial.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'platform': {
              'type': 'string',
              'description': 'Platform (lihat deskripsi).',
            },
            'object_id': {
              'type': 'string',
              'description': 'Id objek metrik: tweet id (x), video id '
                  '(youtube), pin id (pinterest).',
            },
            'days': {
              'type': 'integer',
              'description': 'Rentang hari insights (default 7, maks 30).',
            },
          },
          'required': ['platform'],
        },
        risk: 'low',
        timeoutSec: 30,
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final platform = (args['platform'] as String? ?? '').trim();
    if (!analyticsPlatforms.contains(platform)) {
      return ToolResult(
        callId: '',
        content: socialResultErr(
          'platform "$platform" tidak didukung analytics (didukung: '
          '${analyticsPlatforms.join(', ')})',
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
    try {
      final token = await socialResolveToken(
        cfg,
        tokenResolver,
        env ?? Platform.environment,
      );
      final result = await _fetch(platform, cfg, token, args);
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
        content: socialResultErr('social_analytics error: $e'),
        isError: true,
      );
    }
  }

  Future<Map<String, dynamic>> _fetch(
    String platform,
    SocialPlatformConfig cfg,
    String token,
    Map<String, dynamic> args,
  ) async {
    final http = _http ?? defaultSocialHttp;
    final objectId = (args['object_id'] as String? ?? '').trim();
    final daysRaw = args['days'];
    final days = daysRaw is int && daysRaw > 0 && daysRaw <= 30
        ? daysRaw
        : 7;
    switch (platform) {
      case 'facebook_pages':
        if (cfg.accountId.isEmpty) {
          throw SocialError('facebook_pages butuh account_id (page id)');
        }
        return socialSendJson(
          'GET',
          Uri.parse(
            'https://graph.facebook.com/v21.0/${cfg.accountId}/insights'
            '?metric=page_impressions,page_engaged_users,page_post_engagements'
            '&period=day&access_token=${Uri.encodeComponent(token)}',
          ),
          const {},
          '',
          http,
        );
      case 'instagram':
        if (cfg.accountId.isEmpty) {
          throw SocialError('instagram butuh account_id (ig_user_id)');
        }
        return socialSendJson(
          'GET',
          Uri.parse(
            'https://graph.facebook.com/v21.0/${cfg.accountId}/insights'
            '?metric=impressions,reach,profile_views&period=day'
            '&access_token=${Uri.encodeComponent(token)}',
          ),
          const {},
          '',
          http,
        );
      case 'x':
        if (objectId.isEmpty) {
          throw SocialError('x butuh object_id (tweet id)');
        }
        return socialSendJson(
          'GET',
          Uri.parse(
            'https://api.twitter.com/2/tweets/'
            '${Uri.encodeComponent(objectId)}'
            '?tweet.fields=public_metrics,non_public_metrics',
          ),
          socialAuthHeader(cfg, token),
          '',
          http,
        );
      case 'youtube':
        if (objectId.isEmpty) {
          throw SocialError('youtube butuh object_id (video id)');
        }
        return socialSendJson(
          'GET',
          Uri.parse(
            'https://www.googleapis.com/youtube/v3/videos'
            '?part=statistics&id=${Uri.encodeComponent(objectId)}'
            '&access_token=${Uri.encodeComponent(token)}',
          ),
          const {},
          '',
          http,
        );
      case 'pinterest':
        if (objectId.isEmpty) {
          throw SocialError('pinterest butuh object_id (pin id)');
        }
        return socialSendJson(
          'GET',
          Uri.parse(
            'https://api.pinterest.com/v5/pins/'
            '${Uri.encodeComponent(objectId)}'
            '/analytics?start_date=${_isoDate(days * 2)}'
            '&end_date=${_isoDate(1)}'
            '&metric_types=IMPRESSION,OUTBOUND_CLICKS,SAVE,CLICKTHROUGH_RATE',
          ),
          socialAuthHeader(cfg, token),
          '',
          http,
        );
      case 'wordpress':
        if (cfg.apiBase.isEmpty ||
            !cfg.apiBase.contains('public-api.wordpress.com')) {
          throw SocialError(
            'stats wordpress.com butuh api_base '
            'https://public-api.wordpress.com/sites/<site> — self-host '
            'tanpa plugin stats tidak punya endpoint metrik core (jujur)',
          );
        }
        final base = cfg.apiBase.replaceAll(RegExp(r'/+$'), '');
        return socialSendJson(
          'GET',
          Uri.parse('$base/wpcom/v2/sites/'
              '${Uri.encodeComponent(cfg.accountId)}/stats'),
          socialAuthHeader(cfg, token),
          '',
          http,
        );
    }
    throw SocialError('analytics tidak didukung: $platform');
  }
}

String _isoDate(int daysAgo) {
  final d = DateTime.now().toUtc().subtract(Duration(days: daysAgo));
  final mm = d.month.toString().padLeft(2, '0');
  final dd = d.day.toString().padLeft(2, '0');
  return '${d.year}-$mm-$dd';
}
