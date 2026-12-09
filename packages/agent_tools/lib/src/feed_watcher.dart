// feed_check — watcher RSS 2.0 + Atom (integrasi P0): ambil feed, parse
// item baru, dedupe via state JSON FIFO di workspace. Parser XML minimal
// pure-Dart tanpa dependensi baru; fetch ter-inject untuk test (pola
// self_dev); fetch default hanya http(s) + SSRF guard; fail-closed.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_core/agent_core.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:path/path.dart' as p;

import 'egress.dart';

import 'ssrf.dart';

/// HTTP GET ter-inject untuk test. Mengembalikan (status, body).
typedef FeedHttp = Future<(int, String)> Function(Uri uri);

/// Default di atas dart:io HttpClient (tanpa dependensi baru);
/// body dibatasi [_maxBodyBytes].
Future<(int, String)> defaultFeedHttp(Uri uri) async {
  final client = HttpClient();
  try {
    final req = await client
        .getUrl(uri)
        .timeout(const Duration(seconds: 15));
    final res = await req.close().timeout(const Duration(seconds: 20));
    final builder = BytesBuilder();
    var total = 0;
    await for (final chunk in res) {
      total += chunk.length;
      if (total > _maxBodyBytes) {
        return (0, 'body feed melebihi batas $_maxBodyBytes byte');
      }
      builder.add(chunk);
    }
    return (res.statusCode, utf8.decode(builder.takeBytes(), allowMalformed: true));
  } finally {
    client.close(force: true);
  }
}

const int _maxBodyBytes = 1 << 20;
const int _maxItems = 50;
const int _maxNewReturned = 20;
const int _maxSeenIds = 200;

class _FeedItem {
  const _FeedItem({
    required this.id,
    required this.title,
    required this.link,
    required this.published,
  });

  final String id;
  final String title;
  final String link;
  final String published;

  Map<String, String> toMap() => {
        'id': id,
        'title': title,
        'link': link,
        'published': published,
      };
}

String _clip(String s, int max) {
  s = s.trim();
  if (s.length <= max) return s;
  return '${s.substring(0, max)}…';
}

String _xmlText(String raw) {
  var s = raw.trim();
  final cdata = RegExp(r'^<!\[CDATA\[(.*)\]\]>$', dotAll: true).firstMatch(s);
  if (cdata != null) return cdata.group(1)!.trim();
  s = s
      .replaceAllMapped(RegExp(r'&#x([0-9A-Fa-f]+);'),
          (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)))
      .replaceAllMapped(RegExp(r'&#(\d+);'),
          (m) => String.fromCharCode(int.parse(m.group(1)!)))
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');
  return s;
}

String? _tag(String block, List<String> names) {
  for (final name in names) {
    final m = RegExp('<$name(?:\\s[^>]*)?>(.*?)</$name>', dotAll: true)
        .firstMatch(block);
    if (m != null) {
      final v = _xmlText(m.group(1)!);
      if (v.isNotEmpty) return v;
    }
  }
  return null;
}

String? _linkHref(String block) {
  final m = RegExp(
    r'<link[^>]*href=["' "']([^\"']+)[\"' ']",
    dotAll: true,
  ).firstMatch(block);
  return m == null ? null : _xmlText(m.group(1)!);
}

/// Parse RSS 2.0 (`<item>`) atau Atom (`<entry>`) minimal — cukup untuk
/// identifikasi + ringkasan item; tidak ada validasi XML penuh.
(String, List<_FeedItem>) parseFeed(String body) {
  final feedTitle =
      _tag(body, ['title']) ?? '';
  final entries = RegExp(
    r'<item(?:\s[^>]*)?>(.*?)</item>|<entry(?:\s[^>]*)?>(.*?)</entry>',
    dotAll: true,
  ).allMatches(body);
  final items = <_FeedItem>[];
  for (final m in entries) {
    if (items.length >= _maxItems) break;
    final block = m.group(1) ?? m.group(2) ?? '';
    final title = _tag(block, ['title']) ?? '';
    final link = _tag(block, ['link']) ?? _linkHref(block) ?? '';
    final id = _tag(block, ['guid', 'id']) ??
        (link.isNotEmpty ? link : (title.isNotEmpty ? title : ''));
    if (id.isEmpty) continue;
    items.add(_FeedItem(
      id: _clip(id, 500),
      title: _clip(title, 300),
      link: _clip(link, 1000),
      published: _clip(_tag(block, ['pubDate', 'updated', 'published']) ?? '', 64),
    ));
  }
  return (feedTitle, items);
}

/// Path state feed: default `.feed_state/<md5(url)>.json` di dalam
/// workspace. Path kustom harus tetap di dalam workspace (traversal
/// ditolak).
String? resolveStatePath(String? state, String workspacePath, String url) {
  if (state == null || state.trim().isEmpty) {
    final hash = crypto.md5.convert(utf8.encode(url)).toString();
    return p.join(workspacePath, '.feed_state', '$hash.json');
  }
  final candidate = p.normalize(p.absolute(
    p.isAbsolute(state) ? state : p.join(workspacePath, state),
  ));
  final root = p.normalize(p.absolute(workspacePath));
  if (candidate != root && !candidate.startsWith('$root${p.context.separator}')) {
    return null;
  }
  return candidate;
}

/// `feed_check` — ambil feed RSS/Atom, kembalikan item baru sejak cek
/// terakhir, dan simpan state seen (FIFO) di workspace. Cek pertama
/// menandai semua item terlihat (`first_run: true`).
class FeedCheckTool implements Tool {
  FeedCheckTool({FeedHttp? fetch}) : _fetch = fetch;

  final FeedHttp? _fetch;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'feed_check',
        description:
            'Ambil feed RSS 2.0/Atom dan kembalikan item baru sejak cek '
            'terakhir. State dedupe disimpan FIFO (maks 200 id) di '
            'workspace (.feed_state/<hash>.json atau path `state`). '
            'Cek pertama menandai semua item terlihat.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'url': {
              'type': 'string',
              'description': 'URL feed http(s) RSS/Atom.',
            },
            'state': {
              'type': 'string',
              'description':
                  'Opsional — path file state JSON di dalam workspace; '
                  'default .feed_state/<hash>.json.',
            },
          },
          'required': ['url'],
        },
        risk: 'low',
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final urlRaw = (args['url'] as String?)?.trim() ?? '';
    if (urlRaw.isEmpty) {
      return const ToolResult(
        callId: '',
        content: '{"error":"url kosong"}',
        isError: true,
      );
    }
    final uri = Uri.tryParse(urlRaw);
    if (uri == null ||
        !uri.hasScheme ||
        !const {'http', 'https'}.contains(uri.scheme.toLowerCase()) ||
        uri.host.isEmpty) {
      return const ToolResult(
        callId: '',
        content: '{"error":"url harus http(s) dengan host"}',
        isError: true,
      );
    }
    final egressErr = egressCheck(this, ctx, urlRaw);
    if (egressErr != null) {
      return ToolResult(
        callId: '',
        content: '{"error":${jsonEncode(egressErr)}}',
        isError: true,
      );
    }
    final statePath = resolveStatePath(
      args['state'] as String?,
      ctx.workspacePath,
      urlRaw,
    );
    if (statePath == null) {
      return const ToolResult(
        callId: '',
        content: '{"error":"state di luar workspace ditolak"}',
        isError: true,
      );
    }

    var status = 0;
    var body = '';
    try {
      if (_fetch != null) {
        (status, body) = await _fetch(uri);
      } else {
        // Fetch default: SSRF guard (loopback/metadata/privat diblokir).
        final guardErr = await SsrfGuard().checkUrl(urlRaw);
        if (guardErr != null) {
          return ToolResult(
            callId: '',
            content: '{"error":${jsonEncode(guardErr)}}',
            isError: true,
          );
        }
        (status, body) = await defaultFeedHttp(uri);
      }
    } catch (e) {
      return ToolResult(
        callId: '',
        content: '{"error":${jsonEncode('gagal fetch feed: $e')}}',
        isError: true,
      );
    }
    if (status != 200) {
      return ToolResult(
        callId: '',
        content:
            '{"error":"HTTP $status saat fetch feed","url":${jsonEncode(urlRaw)}}',
        isError: true,
      );
    }

    final (feedTitle, items) = parseFeed(body);
    final seen = <String>{};
    try {
      final f = File(statePath);
      if (f.existsSync()) {
        final decoded = jsonDecode(f.readAsStringSync());
        if (decoded is Map && decoded['seen'] is List) {
          for (final id in (decoded['seen'] as List)) {
            if (id is String) seen.add(id);
          }
        }
      }
    } catch (_) {
      // best-effort: state rusak dianggap kosong lalu ditimpa.
    }
    final firstRun = seen.isEmpty;
    final fresh = items.where((i) => !seen.contains(i.id)).toList();
    for (final i in items) {
      seen.add(i.id);
    }
    final seenList = seen.toList()..retainWhere((id) => id.isNotEmpty);
    while (seenList.length > _maxSeenIds) {
      seenList.removeAt(0);
    }
    try {
      final f = File(statePath);
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(jsonEncode({'seen': seenList}));
    } catch (e) {
      return ToolResult(
        callId: '',
        content: '{"error":${jsonEncode('gagal simpan state: $e')}}',
        isError: true,
      );
    }

    final returned =
        fresh.take(_maxNewReturned).map((i) => i.toMap()).toList();
    return ToolResult(
      callId: '',
      content: jsonEncode({
        'ok': true,
        'url': urlRaw,
        'feed_title': feedTitle,
        'first_run': firstRun,
        'new_count': fresh.length,
        'new_truncated': fresh.length > returned.length,
        'items': returned,
        'state_path': p.relative(statePath, from: ctx.workspacePath),
      }),
    );
  }
}
