part of 'tiko_runtime.dart';

/// V4 otonomi (docs/15 §12) — self-dev loop.
///
/// Tool `self_dev`: branch → gate eval replay (gerbang regresi wajib
/// sebelum push) → push → PR → baca CI. Semua git lewat argv tetap tanpa
/// shell; GitHub REST butuh token env (fail-closed tanpa token); aksi
/// remote ditolak bila gerbang regresi tidak lulus. Never-raises.
typedef SelfDevProcRunner = Future<SelfDevProcOut> Function(
  String executable,
  List<String> argv, {
  Duration? timeout,
});

class SelfDevProcOut {
  const SelfDevProcOut({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
  });

  final int exitCode;
  final String stdout;
  final String stderr;

  bool get ok => exitCode == 0;
}

/// Default di atas `Process.run` argv tetap (tanpa shell).
Future<SelfDevProcOut> defaultSelfDevProcRunner(
  String executable,
  List<String> argv, {
  Duration? timeout,
}) async {
  final result = await Process.run(
    executable,
    argv,
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  ).timeout(timeout ?? const Duration(seconds: 60));
  return SelfDevProcOut(
    exitCode: result.exitCode,
    stdout: (result.stdout as String).trim(),
    stderr: (result.stderr as String).trim(),
  );
}

/// HTTP GitHub ter-inject untuk test. Mengembalikan (status, body).
typedef SelfDevHttp = Future<SelfDevHttpResponse> Function(
  String method,
  Uri uri,
  Map<String, String> headers,
  String? body,
);

class SelfDevHttpResponse {
  const SelfDevHttpResponse({required this.status, required this.body});

  final int status;
  final String body;
}

/// Default di atas `dart:io` HttpClient (tanpa dependensi baru).
Future<SelfDevHttpResponse> defaultSelfDevHttp(
  String method,
  Uri uri,
  Map<String, String> headers,
  String? body,
) async {
  final client = HttpClient();
  try {
    final request = await client
        .openUrl(method, uri)
        .timeout(const Duration(seconds: 30));
    headers.forEach(request.headers.set);
    if (body != null) {
      request.add(utf8.encode(body));
    }
    final response = await request.close().timeout(const Duration(seconds: 60));
    final text = await response.transform(utf8.decoder).join();
    return SelfDevHttpResponse(status: response.statusCode, body: text);
  } finally {
    client.close(force: true);
  }
}

String? defaultSelfDevToken() =>
    Platform.environment['GITHUB_TOKEN'] ?? Platform.environment['GH_TOKEN'];

class SelfDevTool implements Tool {
  SelfDevTool({
    required this.repoRoot,
    this.tokenProvider = defaultSelfDevToken,
    this.procRunner = defaultSelfDevProcRunner,
    this.http = defaultSelfDevHttp,
    this.gateRunner,
    this.apiBaseUrl = 'https://api.github.com',
  });

  final String repoRoot;
  final String? Function() tokenProvider;
  final SelfDevProcRunner procRunner;
  final SelfDevHttp http;

  /// Gerbang regresi (eval replay trajectory + baseline). Null = push
  /// remote ditolak kecuali `allow_ungated: true` eksplisit.
  final Future<Map<String, dynamic>> Function({
    String? trajectoryDir,
    String? baselinePath,
    bool? requireTools,
  })? gateRunner;

  final String apiBaseUrl;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'self_dev',
        description:
            'Loop self-dev GitHub: status repo, buat branch, commit, '
            'gerbang regresi eval replay, push, buka draft PR, baca CI. '
            'Push wajib lulus gerbang regresi (fail-closed); aksi remote '
            'butuh token GitHub di env GITHUB_TOKEN/GH_TOKEN.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': ['status', 'branch', 'commit', 'gate', 'push', 'pr', 'ci'],
              'description': 'Aksi loop self-dev',
            },
            'name': {'type': 'string', 'description': 'Nama branch (branch)'},
            'base': {
              'type': 'string',
              'description': 'Branch dasar (branch/pr, default main)',
            },
            'message': {'type': 'string', 'description': 'Pesan commit (commit)'},
            'title': {'type': 'string', 'description': 'Judul PR (pr)'},
            'body': {'type': 'string', 'description': 'Deskripsi PR (pr)'},
            'trajectory_dir': {
              'type': 'string',
              'description': 'Direktori trayektori eval (gate/push)',
            },
            'baseline_path': {
              'type': 'string',
              'description': 'Laporan baseline untuk perbandingan regresi',
            },
            'require_tools': {
              'type': 'boolean',
              'description': 'Gerbang wajib memakai tool (gate/push)',
            },
            'allow_ungated': {
              'type': 'boolean',
              'description': 'Eksplisit: push tanpa gerbang (default false)',
            },
            'ref': {
              'type': 'string',
              'description': 'Sha/branch target CI (ci, default HEAD)',
            },
          },
          'required': ['action'],
        },
        risk: 'high',
      );

  Future<SelfDevProcOut> _git(
    List<String> args, {
    Duration? timeout,
  }) =>
      procRunner('git', ['-C', repoRoot, ...args], timeout: timeout);

  Future<SelfDevProcOut> _gitOk(
    List<String> args, {
    Duration? timeout,
  }) async {
    final r = await _git(args, timeout: timeout);
    if (!r.ok) {
      throw StateError('git ${args.first} gagal (exit ${r.exitCode}): '
          '${r.stderr.isEmpty ? r.stdout : r.stderr}');
    }
    return r;
  }

  static bool _isSafeRef(String ref) =>
      RegExp(r'^[A-Za-z0-9][A-Za-z0-9._/-]{0,127}$').hasMatch(ref) &&
      !ref.contains('..') &&
      !ref.endsWith('.lock') &&
      !ref.endsWith('/');

  Future<String> _currentBranch() =>
      _gitOk(['rev-parse', '--abbrev-ref', 'HEAD']).then((r) => r.stdout);

  Future<bool> _isDirty() async {
    final r = await _gitOk(['status', '--porcelain']);
    return r.stdout.isNotEmpty;
  }

  Future<(String, String)> _originOwnerRepo() async {
    final r = await _gitOk(['remote', 'get-url', 'origin']);
    final url = r.stdout;
    final m = RegExp(r'github\.com[/:]([A-Za-z0-9._-]+)/([A-Za-z0-9._-]+?)(?:\.git)?$')
        .firstMatch(url);
    if (m == null) {
      throw StateError('remote origin bukan GitHub: $url');
    }
    return (m.group(1)!, m.group(2)!);
  }

  Map<String, String> _githubHeaders(String token) => {
        'Authorization': 'Bearer $token',
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'tiko-agent',
        'Content-Type': 'application/json',
        'X-GitHub-Api-Version': '2022-11-28',
      };

  Future<SelfDevHttpResponse> _github(
    String method,
    String path,
    String token, {
    Map<String, dynamic>? body,
  }) {
    final uri = Uri.parse('$apiBaseUrl$path');
    return http(
      method,
      uri,
      _githubHeaders(token),
      body == null ? null : jsonEncode(body),
    );
  }

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = (args['action'] as String?)?.trim() ?? '';
    try {
      switch (action) {
        case 'status':
          return await _status();
        case 'branch':
          return await _branch(args);
        case 'commit':
          return await _commit(args);
        case 'gate':
          return await _gate(args);
        case 'push':
          return await _push(args);
        case 'pr':
          return await _pr(args);
        case 'ci':
          return await _ci(args);
        default:
          return const ToolResult(
            callId: '',
            content: 'aksi tidak dikenal; pilih status|branch|commit|gate|'
                'push|pr|ci',
            isError: true,
          );
      }
    } catch (e) {
      return ToolResult(callId: '', content: 'self_dev $action gagal: $e', isError: true);
    }
  }

  ToolResult _json(Map<String, dynamic> report) => ToolResult(
        callId: '',
        content: const JsonEncoder.withIndent('  ').convert(report),
      );

  Future<ToolResult> _status() async {
    final branch = await _currentBranch();
    final sb = await _gitOk(['status', '--porcelain', '-b']);
    final lines = sb.stdout.isEmpty
        ? const <String>[]
        : sb.stdout.split('\n').skip(1).toList();
    final first = sb.stdout.isEmpty ? '' : sb.stdout.split('\n').first;
    final ahead = RegExp(r'ahead (\d+)').firstMatch(first)?.group(1) ?? '0';
    final behind = RegExp(r'behind (\d+)').firstMatch(first)?.group(1) ?? '0';
    return _json({
      'ok': true,
      'branch': branch,
      'dirty': lines.isNotEmpty,
      'changed': lines.length,
      'files': lines.take(20).toList(),
      'ahead': int.tryParse(ahead) ?? 0,
      'behind': int.tryParse(behind) ?? 0,
    });
  }

  Future<ToolResult> _branch(Map<String, dynamic> args) async {
    final name = (args['name'] as String?)?.trim() ?? '';
    final base = (args['base'] as String?)?.trim() ?? '';
    if (!_isSafeRef(name)) {
      return const ToolResult(
        callId: '',
        content: 'nama branch tidak valid ([A-Za-z0-9._/-], tanpa "..", '
            'maks 128)',
        isError: true,
      );
    }
    if (base.isNotEmpty && !_isSafeRef(base)) {
      return const ToolResult(
        callId: '',
        content: 'branch dasar tidak valid',
        isError: true,
      );
    }
    if (await _isDirty()) {
      return const ToolResult(
        callId: '',
        content: 'working tree kotor — commit atau bersihkan dulu sebelum '
            'membuat branch (fail-closed)',
        isError: true,
      );
    }
    final r = await _gitOk([
      'checkout',
      '-b',
      name,
      if (base.isNotEmpty) base,
    ]);
    return _json({
      'ok': true,
      'branch': name,
      'output': r.stdout.isEmpty ? r.stderr : r.stdout,
    });
  }

  Future<ToolResult> _commit(Map<String, dynamic> args) async {
    final message = (args['message'] as String?)?.trim() ?? '';
    if (message.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'message wajib untuk commit',
        isError: true,
      );
    }
    final branch = await _currentBranch();
    if (branch == 'main' || branch == 'master') {
      return ToolResult(
        callId: '',
        content: 'commit ke $branch ditolak — buat branch dulu (aksi branch)',
        isError: true,
      );
    }
    if (!(await _isDirty())) {
      return const ToolResult(
        callId: '',
        content: 'tidak ada perubahan untuk di-commit',
        isError: true,
      );
    }
    final clean = message.replaceAll(RegExp(r'\s+'), ' ');
    final capped = clean.length > 200 ? clean.substring(0, 200) : clean;
    await _gitOk(['add', '-A']);
    final r = await _gitOk(['commit', '-m', capped], timeout: const Duration(seconds: 120));
    final sha = await _gitOk(['rev-parse', '--short', 'HEAD']);
    return _json({
      'ok': true,
      'branch': branch,
      'sha': sha.stdout,
      'message': capped,
      'output': r.stdout,
    });
  }

  Future<ToolResult> _gate(Map<String, dynamic> args) async {
    final runner = gateRunner;
    if (runner == null) {
      return const ToolResult(
        callId: '',
        content: 'gerbang eval tidak terpasang di runtime ini',
        isError: true,
      );
    }
    final report = await runner(
      trajectoryDir: (args['trajectory_dir'] as String?)?.trim(),
      baselinePath: (args['baseline_path'] as String?)?.trim(),
      requireTools: args['require_tools'] == true,
    );
    return _json(report);
  }

  Future<ToolResult> _push(Map<String, dynamic> args) async {
    final allowUngated = args['allow_ungated'] == true;
    final branch = await _currentBranch();
    if (branch == 'main' || branch == 'master') {
      return ToolResult(
        callId: '',
        content: 'push langsung ke $branch ditolak — kerja di branch dev',
        isError: true,
      );
    }
    if (await _isDirty()) {
      return const ToolResult(
        callId: '',
        content: 'working tree kotor — commit dulu sebelum push',
        isError: true,
      );
    }
    Map<String, dynamic>? gateReport;
    if (!allowUngated) {
      final runner = gateRunner;
      if (runner == null) {
        return const ToolResult(
          callId: '',
          content: 'push ditolak (fail-closed): gerbang eval regresi tidak '
              'tersedia. Jalankan gate dulu atau set allow_ungated=true '
              'secara eksplisit.',
          isError: true,
        );
      }
      gateReport = await runner(
        trajectoryDir: (args['trajectory_dir'] as String?)?.trim(),
        baselinePath: (args['baseline_path'] as String?)?.trim(),
        requireTools: args['require_tools'] == true,
      );
      final passed = gateReport['comparison'] is Map
          ? gateReport['comparison']['gate_passed'] == true
          : gateReport['gate_passed'] == true;
      if (!passed) {
        return ToolResult(
          callId: '',
          content: 'push ditolak: gerbang regresi gagal\n'
              '${const JsonEncoder.withIndent('  ').convert(gateReport)}',
          isError: true,
        );
      }
    }
    final r = await _gitOk(['push', '-u', 'origin', branch],
        timeout: const Duration(seconds: 120));
    return _json({
      'ok': true,
      'branch': branch,
      if (gateReport != null)
        'gate_passed': true,
      'output': r.stdout.isEmpty ? r.stderr : r.stdout,
    });
  }

  Future<ToolResult> _pr(Map<String, dynamic> args) async {
    final title = (args['title'] as String?)?.trim() ?? '';
    if (title.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'title wajib untuk pr',
        isError: true,
      );
    }
    final token = tokenProvider();
    if (token == null || token.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'token GitHub tidak tersedia (set GITHUB_TOKEN/GH_TOKEN) — '
            'aksi remote ditolak (fail-closed)',
        isError: true,
      );
    }
    final branch = await _currentBranch();
    if (branch == 'main' || branch == 'master') {
      return ToolResult(
        callId: '',
        content: 'PR dari $branch ditolak — kerja di branch dev',
        isError: true,
      );
    }
    final (owner, repo) = await _originOwnerRepo();
    final base = (args['base'] as String?)?.trim().isNotEmpty == true
        ? (args['base'] as String).trim()
        : 'main';
    final body = (args['body'] as String?)?.trim();
    final response = await _github(
      'POST',
      '/repos/$owner/$repo/pulls',
      token,
      body: {
        'title': title.length > 250 ? title.substring(0, 250) : title,
        'head': branch,
        'base': base,
        'draft': true,
        if (body != null && body.isNotEmpty) 'body': body,
      },
    );
    if (response.status == 201) {
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      return _json({
        'ok': true,
        'pr_url': json['html_url'],
        'pr_number': json['number'],
        'draft': true,
      });
    }
    return ToolResult(
      callId: '',
      content: 'GitHub PR gagal (HTTP ${response.status}): '
          '${_githubError(response.body)}',
      isError: true,
    );
  }

  Future<ToolResult> _ci(Map<String, dynamic> args) async {
    final token = tokenProvider();
    if (token == null || token.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'token GitHub tidak tersedia (set GITHUB_TOKEN/GH_TOKEN) — '
            'aksi remote ditolak (fail-closed)',
        isError: true,
      );
    }
    final (owner, repo) = await _originOwnerRepo();
    final refArg = (args['ref'] as String?)?.trim() ?? '';
    final sha = refArg.isEmpty
        ? (await _gitOk(['rev-parse', 'HEAD'])).stdout
        : refArg;
    final status = await _github(
      'GET',
      '/repos/$owner/$repo/commits/$sha/status',
      token,
    );
    if (status.status != 200) {
      return ToolResult(
        callId: '',
        content: 'GitHub CI gagal (HTTP ${status.status}): '
            '${_githubError(status.body)}',
        isError: true,
      );
    }
    final json = jsonDecode(status.body) as Map<String, dynamic>;
    final checks = await _github(
      'GET',
      '/repos/$owner/$repo/commits/$sha/check-runs?per_page=50',
      token,
    );
    final checkList = <Map<String, dynamic>>[];
    if (checks.status == 200) {
      final cj = jsonDecode(checks.body) as Map<String, dynamic>;
      for (final item in cj['check_runs'] as List? ?? const []) {
        if (item is! Map) continue;
        checkList.add({
          'name': item['name'],
          'status': item['status'],
          'conclusion': item['conclusion'],
        });
      }
    }
    return _json({
      'ok': true,
      'sha': sha,
      'state': json['state'],
      'statuses': [
        for (final s in json['statuses'] as List? ?? const [])
          if (s is Map)
            {
              'context': s['context'],
              'state': s['state'],
            },
      ],
      'check_runs': checkList,
    });
  }

  String _githubError(String body) {
    try {
      final json = jsonDecode(body);
      if (json is Map && json['message'] is String) {
        return json['message'] as String;
      }
    } catch (_) {} // best-effort
    return body.length > 300 ? '${body.substring(0, 300)}…' : body;
  }
}
