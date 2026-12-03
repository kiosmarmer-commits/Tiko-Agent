// github_read / github_comment — tool GitHub REST v3 (integrasi P0):
// baca issue/PR/komentar dan kirim komentar. Token env
// `GITHUB_TOKEN`/`GH_TOKEN` (fail-closed tanpa token); HTTP ter-inject
// untuk test (pola self_dev); tanpa shell, URL dibangun terstruktur.
// github_comment risk high (approval-gated, never cache).

import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

/// HTTP GitHub ter-inject untuk test. Mengembalikan (status, body).
typedef GitHubHttp = Future<(int, String)> Function(
  String method,
  Uri uri,
  Map<String, String> headers,
  String? body,
);

/// Default di atas dart:io HttpClient (tanpa dependensi baru).
Future<(int, String)> defaultGitHubHttp(
  String method,
  Uri uri,
  Map<String, String> headers,
  String? body,
) async {
  final client = HttpClient();
  try {
    final req = await client
        .openUrl(method, uri)
        .timeout(const Duration(seconds: 20));
    headers.forEach(req.headers.set);
    if (body != null) req.add(utf8.encode(body));
    final res = await req.close().timeout(const Duration(seconds: 30));
    final text = await res.transform(utf8.decoder).join();
    return (res.statusCode, text);
  } finally {
    client.close(force: true);
  }
}

String? githubTokenFromEnv() =>
    Platform.environment['GITHUB_TOKEN'] ?? Platform.environment['GH_TOKEN'];

/// Validasi `owner/name` (tanpa path traversal, tanpa subpath).
bool validRepoSlug(String repo) =>
    RegExp(r'^[A-Za-z0-9_.-]{1,100}/[A-Za-z0-9_.-]{1,100}$').hasMatch(repo);

Uri _api(String path, [Map<String, String>? query]) => Uri(
      scheme: 'https',
      host: 'api.github.com',
      path: path,
      queryParameters: query,
    );

(String, Map<String, String>) _auth(String? token) => (
      token == null || token.isEmpty
          ? 'GITHUB_TOKEN/GH_TOKEN tidak tersedia — aksi GitHub ditolak '
              '(fail-closed). Set env token lalu coba lagi.'
          : '',
      {
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'tiko-agent',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      }
    );

ToolResult _jsonOut(int status, String body, {bool array = false}) {
  if (status < 200 || status >= 300) {
    return ToolResult(
      callId: '',
      content: 'GitHub API $status: ${_clip(body, 300)}',
      isError: true,
    );
  }
  try {
    final decoded = jsonDecode(body);
    if (array && decoded is List) {
      return ToolResult(
        callId: '',
        content: const JsonEncoder.withIndent('  ').convert([
          for (final e in decoded)
            if (e is Map<String, dynamic>) _compact(e),
        ]),
      );
    }
    if (decoded is Map<String, dynamic>) {
      return ToolResult(
        callId: '',
        content: const JsonEncoder.withIndent('  ').convert(_compact(decoded)),
      );
    }
    return ToolResult(callId: '', content: _clip(body, 2000));
  } catch (e) {
    return ToolResult(
      callId: '',
      content: 'respons GitHub bukan JSON: ${_clip(body, 200)}',
      isError: true,
    );
  }
}

/// Ringkas entri GitHub agar hemat token: field inti saja.
Map<String, dynamic> _compact(Map<String, dynamic> e) => {
      'number': e['number'],
      'title': e['title'],
      'state': e['state'],
      'user': e['user'] is Map<String, dynamic>
          ? (e['user'] as Map<String, dynamic>)['login']
          : null,
      'labels': [
        for (final l in (e['labels'] as List<dynamic>? ?? const []))
          if (l is Map<String, dynamic>) l['name'],
      ],
      'html_url': e['html_url'],
      if (e.containsKey('body'))
        'body': _clip(e['body']?.toString() ?? '', 500),
      if (e.containsKey('created_at')) 'created_at': e['created_at'],
      if (e['pull_request'] != null) 'is_pr': true,
    };

String _clip(String s, int max) =>
    s.length <= max ? s : '${s.substring(0, max - 1)}…';

/// Tool `github_read` — list/read issue, PR, dan komentar (read-only).
class GithubReadTool implements Tool {
  const GithubReadTool({
    this.http = defaultGitHubHttp,
    this.token,
  });

  final GitHubHttp http;
  final String? token;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'github_read',
        description:
            'Baca GitHub (read-only): daftar issue/PR, detail satu '
            'issue/PR (opsional dengan komentar). Argumen: repo '
            '(owner/name), kind (issues|pulls|issue), number (untuk '
            'kind=issue), state (open|closed|all), comments (bool). '
            'Tanpa token env → ditolak fail-closed.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'repo': {'type': 'string'},
            'kind': {
              'type': 'string',
              'enum': ['issues', 'pulls', 'issue'],
            },
            'number': {'type': 'integer'},
            'state': {'type': 'string'},
            'comments': {'type': 'boolean'},
          },
          'required': ['repo', 'kind'],
        },
        risk: 'low',
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final repo = (args['repo'] as String?)?.trim() ?? '';
    if (!validRepoSlug(repo)) {
      return const ToolResult(
        callId: '',
        content: 'repo wajib format owner/name',
        isError: true,
      );
    }
    final kind = (args['kind'] as String?)?.trim() ?? '';
    final (authError, headers) = _auth(token);
    if (authError.isNotEmpty) {
      return ToolResult(callId: '', content: authError, isError: true);
    }
    final state = (args['state'] as String?)?.trim() ?? 'open';
    final stateOk = state == 'open' || state == 'closed' || state == 'all';
    try {
      switch (kind) {
        case 'issues':
        case 'pulls':
          if (!stateOk) {
            return const ToolResult(
                callId: '',
                content: 'state wajib open|closed|all',
                isError: true);
          }
          final (status, body) = await http(
            'GET',
            _api('/repos/$repo/${kind == 'pulls' ? 'pulls' : 'issues'}', {
              'state': state,
              'per_page': '30',
            }),
            headers,
            null,
          );
          return _jsonOut(status, body, array: true);
        case 'issue':
          final number = args['number'] is int ? args['number'] as int : 0;
          if (number <= 0) {
            return const ToolResult(
                callId: '',
                content: 'kind=issue wajib number (> 0)',
                isError: true);
          }
          final (status, body) = await http(
            'GET',
            _api('/repos/$repo/issues/$number'),
            headers,
            null,
          );
          final out = _jsonOut(status, body);
          final wantComments = args['comments'] == true;
          if (status >= 200 && status < 300 && wantComments) {
            final (cStatus, cBody) = await http(
              'GET',
              _api('/repos/$repo/issues/$number/comments',
                  {'per_page': '30'}),
              headers,
              null,
            );
            try {
              final merged = jsonDecode(out.content) as Map<String, dynamic>;
              merged['comments'] = [
                if (cStatus >= 200 && cStatus < 300)
                  for (final c in jsonDecode(cBody) as List<dynamic>)
                    if (c is Map<String, dynamic>)
                      {
                        'user':
                            (c['user'] as Map<String, dynamic>?)?['login'],
                        'body': _clip(c['body']?.toString() ?? '', 500),
                        'created_at': c['created_at'],
                      },
              ];
              return ToolResult(
                callId: '',
                content:
                    const JsonEncoder.withIndent('  ').convert(merged),
              );
            } catch (_) {
              // best-effort: detail utama tetap dikembalikan
            }
          }
          return out;
        default:
          return const ToolResult(
              callId: '',
              content: 'kind wajib issues | pulls | issue',
              isError: true);
      }
    } catch (e) {
      return ToolResult(
          callId: '', content: 'github_read gagal: $e', isError: true);
    }
  }
}

/// Tool `github_comment` — kirim komentar ke issue/PR (risk high,
/// approval-gated). Fail-closed tanpa token.
class GithubCommentTool implements Tool {
  const GithubCommentTool({
    this.http = defaultGitHubHttp,
    this.token,
  });

  final GitHubHttp http;
  final String? token;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'github_comment',
        description:
            'Kirim komentar ke issue/PR GitHub. Argumen: repo '
            '(owner/name), number, body (maks 8000 karakter). Wajib '
            'env GITHUB_TOKEN/GH_TOKEN; risk high — butuh persetujuan.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'repo': {'type': 'string'},
            'number': {'type': 'integer'},
            'body': {'type': 'string'},
          },
          'required': ['repo', 'number', 'body'],
        },
        risk: 'high',
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final repo = (args['repo'] as String?)?.trim() ?? '';
    if (!validRepoSlug(repo)) {
      return const ToolResult(
          callId: '', content: 'repo wajib format owner/name', isError: true);
    }
    final number = args['number'] is int ? args['number'] as int : 0;
    if (number <= 0) {
      return const ToolResult(
          callId: '', content: 'number wajib > 0', isError: true);
    }
    final body = (args['body'] as String?)?.trim() ?? '';
    if (body.isEmpty || body.length > 8000) {
      return const ToolResult(
          callId: '', content: 'body wajib 1..8000 karakter', isError: true);
    }
    final (authError, headers) = _auth(token);
    if (authError.isNotEmpty) {
      return ToolResult(callId: '', content: authError, isError: true);
    }
    try {
      final (status, resBody) = await http(
        'POST',
        _api('/repos/$repo/issues/$number/comments'),
        {
          ...headers,
          'Content-Type': 'application/json',
        },
        jsonEncode({'body': body}),
      );
      if (status == 201) {
        final decoded =
            jsonDecode(resBody) as Map<String, dynamic>? ?? const {};
        return ToolResult(
          callId: '',
          content: jsonEncode({
            'ok': true,
            'repo': repo,
            'number': number,
            'comment_url': decoded['html_url'],
          }),
        );
      }
      return ToolResult(
        callId: '',
        content: 'GitHub API $status: ${_clip(resBody, 300)}',
        isError: true,
      );
    } catch (e) {
      return ToolResult(
          callId: '', content: 'github_comment gagal: $e', isError: true);
    }
  }
}
