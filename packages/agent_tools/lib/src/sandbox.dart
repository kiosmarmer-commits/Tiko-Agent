import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Detect and run commands inside an OS sandbox (AGD-07, FR-02).
///
/// `SandboxKind.none` is deliberately fail-closed: it never runs a child
/// process on the host. Callers must surface that the capability is disabled.
enum SandboxKind { none, bubblewrap, docker, ssh, modal, daytona, vercel, singularity, sprites }

/// Computes a command risk index R_cmd ∈ [0,1] for sandbox dispatch.
/// Callers that have the full structured policy available (e.g.
/// `ShellPolicy.commandRisk` from agent_security) should inject it via
/// [SandboxRunner.dispatchFor] so scoring stays centralized.
typedef CommandRiskFn = double Function(String command);

/// Argv for `docker exec` into the persistent container (P1-5). Values of
/// [envKeys] are resolved from the docker CLI process environment, so secret
/// values never appear in argv.
List<String> dockerExecArgv({
  required String container,
  required String cwdInContainer,
  required List<String> envKeys,
  required List<String> parts,
}) =>
    [
      'exec',
      '-i',
      '-w',
      cwdInContainer,
      for (final key in envKeys) ...['-e', key],
      container,
      ...parts,
    ];

/// Argv that creates the long-lived hardened persistent container.
List<String> dockerRunPersistentArgv({
  required String container,
  required String root,
  required String image,

  /// C2 (docs/40) — URL proxy opsional; kosong = `--network none` (lama).
  String networkProxy = '',
}) =>
    [
      'run',
      '-d',
      '--pull=never',
      '--name',
      container,
      '--init',
      // C2: proxy aktif -> bridge agar trafik bisa keluar via proxy;
      // tanpa proxy tetap none (hardened default).
      '--network',
      networkProxy.isEmpty ? 'none' : 'bridge',
      // Nilai proxy di-resolve dari environment proses docker CLI (key-only,
      // pola sama dengan envKeys) supaya secret tidak muncul di argv/ps.
      if (networkProxy.isNotEmpty) ...[
        '-e',
        'HTTP_PROXY',
        '-e',
        'HTTPS_PROXY',
        '-e',
        'NO_PROXY',
      ],
      '--read-only',
      '--cap-drop=ALL',
      '--security-opt=no-new-privileges',
      '--pids-limit=64',
      '--memory=256m',
      '--cpus=1.0',
      '--tmpfs',
      '/tmp:rw,noexec,nosuid,size=16m',
      '-v',
      '$root:/work:rw',
      '-w',
      '/work',
      image,
      'sleep',
      '100000000',
    ];

class SandboxRunner {
  SandboxRunner({
    this.kind = SandboxKind.none,
    this.dockerImage = 'python:3.13-alpine',
    this.workspacePath = '.',
    this.maxOutputBytes = 1024 * 1024,
    this.sshHost,
    this.sshPort = 22,
    this.sshRemoteRoot = '/tmp/tiko-work',
    this.modalSandboxId,
    this.daytonaSandboxId,
    this.daytonaApiUrl = 'https://api.daytona.io',
    this.daytonaApiKey,
    this.vercelSandboxId,
    this.vercelApiKey,
    this.vercelApiUrl = 'https://api.vercel.com',
    this.singularityImage,
    this.spritesUrl,
    this.spritesApiKey,
    this.httpClient,
    this.modalBin = 'modal',
    this.containerPersistent = false,
    this.networkProxy = '',
  })  : assert(maxOutputBytes > 0),
        assert(kind != SandboxKind.ssh || (sshHost ?? '').isNotEmpty,
            'ssh sandbox requires an sshHost (user@host)'),
        assert(kind != SandboxKind.modal ||
            (modalSandboxId ?? '').isNotEmpty,
            'modal sandbox requires a modalSandboxId'),
        assert(kind != SandboxKind.daytona ||
            ((daytonaSandboxId ?? '').isNotEmpty &&
                (daytonaApiKey ?? '').isNotEmpty),
            'daytona sandbox requires daytonaSandboxId and daytonaApiKey'),
        assert(kind != SandboxKind.vercel ||
            ((vercelSandboxId ?? '').isNotEmpty &&
                (vercelApiKey ?? '').isNotEmpty),
            'vercel sandbox requires vercelSandboxId and vercelApiKey'),
        assert(kind != SandboxKind.singularity ||
            (singularityImage ?? '').isNotEmpty,
            'singularity sandbox requires singularityImage'),
        assert(kind != SandboxKind.sprites ||
            ((spritesUrl ?? '').isNotEmpty &&
                (spritesApiKey ?? '').isNotEmpty),
            'sprites sandbox requires spritesUrl and spritesApiKey');

  final SandboxKind kind;
  final String dockerImage;
  final String workspacePath;
  final int maxOutputBytes;

  /// FR-02 remote sandbox: `user@host` SSH target. Required for kind ssh.
  final String? sshHost;
  final int sshPort;

  /// Workspace root on the remote host for the ssh sandbox.
  final String sshRemoteRoot;

  /// Cloud sandbox (Modal CLI): target sandbox id (`modal sandbox exec <id>`).
  final String? modalSandboxId;

  /// Cloud sandbox (Daytona REST): target sandbox id.
  final String? daytonaSandboxId;

  /// Daytona API base URL (no default localhost — fail-closed config).
  final String daytonaApiUrl;

  /// Daytona API key (sent as Bearer token).
  final String? daytonaApiKey;

  /// Cloud sandbox (Vercel): target sandbox id.
  final String? vercelSandboxId;

  /// Vercel API key.
  final String? vercelApiKey;

  /// Vercel API base URL.
  final String vercelApiUrl;

  /// Singularity/Apptainer image path.
  final String? singularityImage;

  /// Sprites (Fly.io) URL.
  final String? spritesUrl;

  /// Sprites API key.
  final String? spritesApiKey;

  /// Injectable HTTP client (tests stub the Daytona REST endpoint).
  final http.Client? httpClient;

  /// Modal CLI binary name/path (injectable for tests).
  final String modalBin;

  /// Hermes-parity `container_persistent`: when true, the docker backend
  /// keeps ONE hardened container alive for the lifetime of this runner and
  /// dispatches every command via `docker exec`, so working-directory
  /// changes, installed packages, and files written under /work carry over
  /// between tool calls. The container is removed by [dispose].
  final bool containerPersistent;

  /// C2 (docs/40) — URL proxy opsional untuk backend docker (`bridge` +
  /// env HTTP_PROXY/HTTPS_PROXY/NO_PROXY); kosong = `--network none`.
  /// Backend bubblewrap tetap `--unshare-net` (proxy tidak berlaku).
  final String networkProxy;

  String? _persistentContainer;
  Future<void>? _ensureContainer;

  final Map<int, String> _dockerContainers = {};

  /// Builds a cloud sandbox runner from the environment as an upgrade path
  /// when no local sandbox is available. Returns null when the env vars are
  /// absent/incomplete or the modal CLI is missing (fail-closed to none).
  static Future<SandboxRunner?> cloudFromEnv({
    String workspacePath = '.',
    Map<String, String>? environment,
  }) async {
    final env = environment ?? Platform.environment;
    final daytonaId = env['DAYTONA_SANDBOX_ID'] ?? '';
    final daytonaKey = env['DAYTONA_API_KEY'] ?? '';
    final daytonaUrl = env['DAYTONA_API_URL'] ?? 'https://api.daytona.io';
    if (daytonaId.isNotEmpty && daytonaKey.isNotEmpty) {
      return SandboxRunner(
        kind: SandboxKind.daytona,
        workspacePath: workspacePath,
        daytonaSandboxId: daytonaId,
        daytonaApiKey: daytonaKey,
        daytonaApiUrl: daytonaUrl,
      );
    }
    final modalId = env['MODAL_SANDBOX_ID'] ?? '';
    if (modalId.isNotEmpty && await _has('modal')) {
      return SandboxRunner(
        kind: SandboxKind.modal,
        workspacePath: workspacePath,
        modalSandboxId: modalId,
      );
    }
    return null;
  }

  static Future<SandboxKind> detect({String dockerImage = 'python:3.13-alpine'}) async {
    if (await _probeBubblewrap()) return SandboxKind.bubblewrap;
    if (await _probeDocker(dockerImage)) return SandboxKind.docker;
    return SandboxKind.none;
  }

  /// FR-02 dispatcher: maps a command's risk index to the least-privilege
  /// sandbox that can safely run it.
  ///
  /// - risk < 0.2 → local isolation (bubblewrap, else docker, else none)
  /// - 0.2 ≤ risk < 0.7 → docker container (else bubblewrap, else none)
  /// - risk ≥ 0.7 → remote ssh host (if configured), else daytona, else modal, else docker, else none
  /// When no sandbox backend is available, returns a runner with `SandboxKind.none`.
  /// The runner will throw [UnsupportedError] on any execution attempt (fail-closed).
  /// Callers must check [SandboxRunner.kind] or catch the exception.
  static Future<SandboxRunner> dispatchFor(
    String command, {
    String workspacePath = '.',
    String dockerImage = 'python:3.13-alpine',
    int maxOutputBytes = 1024 * 1024,
    String? sshHost,
    int sshPort = 22,
    String sshRemoteRoot = '/tmp/tiko-work',
    String? modalSandboxId,
    String? daytonaSandboxId,
    String daytonaApiUrl = 'https://api.daytona.io',
    String? daytonaApiKey,
    http.Client? httpClient,
    CommandRiskFn? riskFn,
  }) async {
    final risk = riskFn != null ? riskFn(command) : _fallbackRisk(command);

    final dockerAvailable = await _probeDocker(dockerImage);
    final bwrapAvailable = await _probeBubblewrap();
    final sshAvailable = sshHost != null && sshHost.isNotEmpty && await _probeSsh();
    final modalAvailable = (modalSandboxId ?? '').isNotEmpty && await _has('modal');
    final daytonaAvailable =
        (daytonaSandboxId ?? '').isNotEmpty && (daytonaApiKey ?? '').isNotEmpty;

    SandboxKind kind;
    if (risk < 0.2) {
      kind = bwrapAvailable
          ? SandboxKind.bubblewrap
          : (dockerAvailable ? SandboxKind.docker : SandboxKind.none);
    } else if (risk < 0.7) {
      kind = dockerAvailable
          ? SandboxKind.docker
          : (bwrapAvailable ? SandboxKind.bubblewrap : SandboxKind.none);
    } else {
      // High-risk band: prefer the strongest isolation available.
      if (sshAvailable) {
        kind = SandboxKind.ssh;
      } else if (daytonaAvailable) {
        kind = SandboxKind.daytona;
      } else if (modalAvailable) {
        kind = SandboxKind.modal;
      } else if (dockerAvailable) {
        kind = SandboxKind.docker;
      } else {
        kind = SandboxKind.none;
      }
    }
    return SandboxRunner(
      kind: kind,
      dockerImage: dockerImage,
      workspacePath: workspacePath,
      maxOutputBytes: maxOutputBytes,
      sshHost: sshHost,
      sshPort: sshPort,
      sshRemoteRoot: sshRemoteRoot,
      modalSandboxId: modalSandboxId,
      daytonaSandboxId: daytonaSandboxId,
      daytonaApiUrl: daytonaApiUrl,
      daytonaApiKey: daytonaApiKey,
      httpClient: httpClient,
    );
  }

  /// Conservative fallback scorer used when no structured policy is
  /// injected. Coarse by design: unknown commands land in the container
  /// band (0.3), destructive/privileged patterns land in the remote band.
  static double _fallbackRisk(String command) {
    final cmd = command.trim().toLowerCase();
    if (cmd.isEmpty) return 0;
    const remote = [
      'rm -rf', 'mkfs', 'dd if=', 'shutdown', 'reboot', 'kill -9',
      'sudo', 'su ', 'curl', 'wget', 'apt', 'apt-get', 'yum', 'dnf',
      'pacman', 'pip install', 'npm install', 'chown', 'chmod',
    ];
    if (remote.any(cmd.contains)) return 0.75;
    if (RegExp(r'[;&|`$(){}><]').hasMatch(cmd)) return 0.8;
    return 0.3;
  }

  static Future<bool> _probeBubblewrap() async {
    if (!await _has('bwrap')) return false;
    try {
      // Probe the exact namespace features used by startProcess(). A basic
      // user/pid namespace probe is insufficient: network/uts/ipc or session
      // isolation may still be denied by the host (common on mobile kernels).
      final result = await Process.run('bwrap', [
        '--die-with-parent',
        '--new-session',
        '--unshare-user',
        '--unshare-pid',
        '--unshare-net',
        '--unshare-uts',
        '--unshare-ipc',
        '--ro-bind', '/usr', '/usr',
        '--ro-bind-try', '/bin', '/bin',
        '--ro-bind-try', '/sbin', '/sbin',
        '--ro-bind-try', '/lib', '/lib',
        '--ro-bind-try', '/lib64', '/lib64',
        '--proc', '/proc',
        '--dev', '/dev',
        '--tmpfs', '/tmp',
        '--setenv', 'PATH', '/usr/local/bin:/usr/bin:/bin',
        '--setenv', 'HOME', '/tmp',
        '/usr/bin/true',
      ]).timeout(const Duration(seconds: 3));
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _probeDocker(String image) async {
    if (!await _has('docker')) return false;
    try {
      final engine = await Process.run('docker', ['info', '--format', '{{.ServerVersion}}'])
          .timeout(const Duration(seconds: 4));
      if (engine.exitCode != 0 || (engine.stdout as String).trim().isEmpty) return false;
      final localImage = await Process.run('docker', ['image', 'inspect', image])
          .timeout(const Duration(seconds: 4));
      return localImage.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _probeSsh() async {
    if (!await _has('ssh')) return false;
    try {
      final r = await Process.run('ssh', ['-V']).timeout(const Duration(seconds: 2));
      return r.exitCode == 0 || (r.stderr as String).contains('OpenSSH');
    } catch (_) {
      // `ssh -V` writes to stderr and exits 1 on some builds; treat a
      // non-throwing invocation as available anyway.
      return true;
    }
  }

  static Future<bool> _has(String cmd) async {
    try {
      final r = await Process.run('which', [cmd]).timeout(const Duration(seconds: 2));
      return r.exitCode == 0 && (r.stdout as String).trim().isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Start a long-running process inside the selected sandbox.
  /// The returned process is still owned and must be killed/closed by caller.
  Future<Process> startProcess(
    List<String> parts, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    if (parts.isEmpty || parts.first.trim().isEmpty || parts.length > 64 ||
        parts.any((part) => part.contains('\u0000') || part.length > 8192) ||
        parts.fold<int>(0, (sum, part) => sum + part.length) > 64 * 1024) {
      throw ArgumentError.value(parts, 'parts', 'invalid or oversized argv');
    }
    if (kind == SandboxKind.none) {
      throw UnsupportedError(
        'OS sandbox tidak tersedia; eksekusi shell/script/MCP dinonaktifkan.',
      );
    }
    if (kind == SandboxKind.modal || kind == SandboxKind.daytona) {
      throw UnsupportedError(
        'cloud sandbox ($kind) hanya mendukung run(); startProcess tidak tersedia.',
      );
    }

    final extraEnv = environment ?? const <String, String>{};
    for (final entry in extraEnv.entries) {
      if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]{0,127}$').hasMatch(entry.key) ||
          const {
            'PATH', 'HOME', 'LD_PRELOAD', 'LD_LIBRARY_PATH', 'PYTHONPATH',
            'DOCKER_HOST', 'DOCKER_CONTEXT', 'DOCKER_TLS_VERIFY', 'DOCKER_CERT_PATH',
          }.contains(entry.key.toUpperCase()) ||
          entry.value.contains('\u0000') || entry.value.contains('\n') || entry.value.contains('\r')) {
        throw ArgumentError('invalid sandbox environment variable: ${entry.key}');
      }
    }

    // The remote sshd rebuilds a shell command from argv, so every token
    // must be shell-inert before it is allowed onto the wire.
    if (kind == SandboxKind.ssh) {
      for (final part in parts) {
        if (!RegExp(r'^[A-Za-z0-9_@%+=:,./-]+$').hasMatch(part)) {
          throw ArgumentError.value(
            parts,
            'parts',
            'ssh sandbox only allows inert tokens (no quoting/expansion): $part',
          );
        }
      }
      return _startSsh(parts,
          workingDirectory: workingDirectory, extraEnv: extraEnv);
    }

    final requestedRoot = Directory(workspacePath).absolute;
    await requestedRoot.create(recursive: true);
    final root = requestedRoot.resolveSymbolicLinksSync();
    final requestedCwd = Directory(workingDirectory ?? root).absolute;
    final cwd = requestedCwd.resolveSymbolicLinksSync();
    if (!_isWithin(root, cwd)) {
      throw ArgumentError('working directory is outside the sandbox workspace');
    }
    final env = <String, String>{
      'PATH': '/usr/local/bin:/usr/bin:/bin',
      'HOME': root,
      'LANG': 'C.UTF-8',
      ...extraEnv,
    };
    if (kind == SandboxKind.docker && containerPersistent) {
      return _startDockerExec(parts, root: root, cwd: cwd, extraEnv: extraEnv);
    }
    final containerName = kind == SandboxKind.docker
        ? 'tiko-sbx-$pid-${DateTime.now().microsecondsSinceEpoch}'
        : null;
    final command = _sandboxCommand(parts, root, cwd, extraEnv, containerName);
    // C2 (docs/40) — proxy docker non-persistent: nilai proxy di-inject ke
    // environment proses docker CLI (key-only `--env` di argv membaca dari
    // sini), pola sama dengan envKeys.
    final process = await Process.start(
      command.executable,
      command.arguments,
      workingDirectory: kind == SandboxKind.docker ? root : null,
      environment: {
        ...env,
        if (kind == SandboxKind.docker && networkProxy.isNotEmpty) ...{
          'HTTP_PROXY': networkProxy,
          'HTTPS_PROXY': networkProxy,
          'NO_PROXY': 'localhost,127.0.0.1',
        },
      },
      includeParentEnvironment: false,
      runInShell: false,
    );
    if (containerName != null) {
      _dockerContainers[process.pid] = containerName;
      unawaited(process.exitCode.then((_) => _dockerContainers.remove(process.pid)));
    }
    return process;
  }

  /// Persistent docker backend (P1-5): one long-lived hardened container;
  /// every command runs via `docker exec` so state carries across calls.
  Future<Process> _startDockerExec(
    List<String> parts, {
    required String root,
    required String cwd,
    required Map<String, String> extraEnv,
  }) async {
    await _ensurePersistentContainer(root);
    final name = _persistentContainer!;
    final cwdInContainer = cwd == root
        ? '/work'
        : '/work/${cwd.substring(root.length).replaceAll(Platform.pathSeparator, '/')}';
    return Process.start(
      'docker',
      dockerExecArgv(
        container: name,
        cwdInContainer: cwdInContainer,
        envKeys: extraEnv.keys.toList(),
        parts: parts,
      ),
      workingDirectory: root,
      // C2 (docs/40) — bila proxy aktif, nilai HTTP_PROXY/HTTPS_PROXY/
      // NO_PROXY ikut di-set di environment proses docker CLI supaya flag
      // key-only `-e HTTP_PROXY` di atas terisi.
      environment: networkProxy.isEmpty
          ? extraEnv
          : {
              ...extraEnv,
              'HTTP_PROXY': networkProxy,
              'HTTPS_PROXY': networkProxy,
              'NO_PROXY': 'localhost,127.0.0.1',
            },
      includeParentEnvironment: true,
      runInShell: false,
    );
  }

  Future<void> _ensurePersistentContainer(String root) {
    return _ensureContainer ??= () async {
      final name = 'tiko-sbx-persistent-$pid';
      final res = await Process.run(
        'docker',
        dockerRunPersistentArgv(
          container: name,
          root: root,
          image: dockerImage,
          networkProxy: networkProxy,
        ),
        // C2 (docs/40) — environment docker CLI memuat nilai proxy yang
        // dibaca flag key-only `-e HTTP_PROXY/HTTPS_PROXY/NO_PROXY`.
        environment: networkProxy.isEmpty
            ? null
            : {
                'HTTP_PROXY': networkProxy,
                'HTTPS_PROXY': networkProxy,
                'NO_PROXY': 'localhost,127.0.0.1',
              },
      ).timeout(
        const Duration(seconds: 30),
      );
      if (res.exitCode != 0) {
        throw StateError(
          'docker persistent container gagal dibuat: ${res.stderr}',
        );
      }
      _persistentContainer = name;
    }();
  }

  /// Stops and removes the persistent container (if any). Safe to call
  /// multiple times; best-effort, never throws.
  Future<void> dispose() async {
    final name = _persistentContainer;
    _persistentContainer = null;
    _ensureContainer = null;
    if (name == null) return;
    try {
      await Process.run('docker', ['rm', '--force', name]).timeout(
        const Duration(seconds: 10),
      );
    } catch (_) {} // best-effort
  }

  /// FR-02 remote execution: runs argv on the configured ssh host inside a
  /// non-interactive shell, rooted at [sshRemoteRoot].
  Future<Process> _startSsh(
    List<String> parts, {
    String? workingDirectory,
    required Map<String, String> extraEnv,
  }) async {
    final host = sshHost!;
    var remoteCwd = sshRemoteRoot;
    if (workingDirectory != null && workingDirectory.trim().isNotEmpty) {
      // Only the workspace-relative suffix is honored remotely.
      final root = Directory(workspacePath).absolute.path;
      final abs = Directory(workingDirectory).absolute.path;
      if (!_isWithin(root, abs)) {
        throw ArgumentError('working directory is outside the sandbox workspace');
      }
      final suffix = abs == root
          ? ''
          : abs.substring(root.length).replaceAll(RegExp(r'^[/\\]+'), '');
      remoteCwd = suffix.isEmpty
          ? sshRemoteRoot
          : '$sshRemoteRoot/${suffix.replaceAll(RegExp(r'[^A-Za-z0-9_./-]'), '')}';
    }
    final sb = StringBuffer('mkdir -p ${_shQuote(remoteCwd)} && cd ${_shQuote(remoteCwd)}');
    if (extraEnv.isNotEmpty) {
      sb.write(' && env');
      for (final e in extraEnv.entries) {
        sb.write(' ${e.key}=${_shQuote(e.value)}');
      }
    }
    sb.write(' && exec');
    for (final part in parts) {
      sb.write(' $part'); // tokens are pre-validated inert
    }
    return Process.start(
      'ssh',
      [
        '-p', '$sshPort',
        '-o', 'BatchMode=yes',
        '-o', 'StrictHostKeyChecking=accept-new',
        '-o', 'ConnectTimeout=10',
        host,
        '--',
        sb.toString(),
      ],
      includeParentEnvironment: false,
      runInShell: false,
    );
  }

  static String _shQuote(String s) => "'${s.replaceAll("'", "'\\''")}'";

  /// Cloud execution for [SandboxKind.daytona] (REST exec) and
  /// [SandboxKind.modal] (Modal CLI). Output is bounded by [maxOutputBytes].
  Future<ProcessResult> _runCloud(
    List<String> parts, {
    required Duration timeout,
    String? workingDirectory,
  }) async {
    if (parts.isEmpty || parts.first.trim().isEmpty) {
      throw ArgumentError.value(parts, 'parts', 'invalid argv');
    }
    if (kind == SandboxKind.daytona) {
      return _runDaytona(parts, timeout: timeout, workingDirectory: workingDirectory);
    }
    if (kind == SandboxKind.vercel) {
      return _runVercel(parts, timeout: timeout, workingDirectory: workingDirectory);
    }
    if (kind == SandboxKind.sprites) {
      return _runSprites(parts, timeout: timeout, workingDirectory: workingDirectory);
    }
    return _runModal(parts, timeout: timeout);
  }

  Future<ProcessResult> _runDaytona(
    List<String> parts, {
    required Duration timeout,
    String? workingDirectory,
  }) async {
    final id = daytonaSandboxId!;
    final key = daytonaApiKey!;
    final base = daytonaApiUrl.replaceAll(RegExp(r'/+$'), '');
    final client = httpClient ?? http.Client();
    try {
      final res = await client
          .post(
            Uri.parse('$base/sandbox/$id/exec'),
            headers: {
              'Authorization': 'Bearer $key',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'command': parts.join(' '),
              if (workingDirectory != null && workingDirectory.isNotEmpty)
                'cwd': workingDirectory,
            }),
          )
          .timeout(timeout);
      if (res.statusCode >= 400) {
        throw StateError('daytona exec HTTP ${res.statusCode}: ${res.body}');
      }
      final map = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      if (map is! Map<String, dynamic>) {
        throw StateError('daytona exec: respons bukan objek');
      }
      final rawExit = map['exitCode'] ?? map['exit_code'] ?? 0;
      final exitCode = rawExit is int ? rawExit : int.tryParse('$rawExit') ?? 0;
      final stdout = map['stdout']?.toString() ?? '';
      final stderr = map['stderr']?.toString() ?? '';
      return ProcessResult(0, exitCode, stdout, stderr);
    } finally {
      if (httpClient == null) client.close();
    }
  }

  Future<ProcessResult> _runModal(
    List<String> parts, {
    required Duration timeout,
  }) async {
    final result = await Process.run(
      modalBin,
      ['sandbox', 'exec', modalSandboxId!, '--', ...parts],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    ).timeout(timeout);
    return ProcessResult(result.pid, result.exitCode, result.stdout, result.stderr);
  }

  Future<ProcessResult> _runVercel(
    List<String> parts, {
    required Duration timeout,
    String? workingDirectory,
  }) async {
    final id = vercelSandboxId!;
    final key = vercelApiKey!;
    final base = vercelApiUrl.replaceAll(RegExp(r'/+$'), '');
    final client = httpClient ?? http.Client();
    try {
      final res = await client
          .post(
            Uri.parse('$base/v1/sandboxes/$id/exec'),
            headers: {
              'Authorization': 'Bearer $key',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'command': parts.join(' '),
              if (workingDirectory != null && workingDirectory.isNotEmpty)
                'cwd': workingDirectory,
            }),
          )
          .timeout(timeout);
      if (res.statusCode >= 400) {
        throw StateError('Vercel exec HTTP ${res.statusCode}: ${res.body}');
      }
      final map = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      if (map is! Map<String, dynamic>) {
        throw StateError('Vercel exec: response is not an object');
      }
      final exitCode = map['exitCode'] as int? ?? map['exit_code'] as int? ?? 0;
      final stdout = map['stdout']?.toString() ?? '';
      final stderr = map['stderr']?.toString() ?? '';
      return ProcessResult(0, exitCode, stdout, stderr);
    } finally {
      if (httpClient == null) client.close();
    }
  }

  Future<ProcessResult> _runSprites(
    List<String> parts, {
    required Duration timeout,
    String? workingDirectory,
  }) async {
    final url = spritesUrl!;
    final key = spritesApiKey!;
    final base = url.replaceAll(RegExp(r'/+$'), '');
    final client = httpClient ?? http.Client();
    try {
      final res = await client
          .post(
            Uri.parse('$base/api/sandboxes/exec'),
            headers: {
              'Authorization': 'Bearer $key',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'command': parts.join(' '),
              if (workingDirectory != null && workingDirectory.isNotEmpty)
                'cwd': workingDirectory,
            }),
          )
          .timeout(timeout);
      if (res.statusCode >= 400) {
        throw StateError('Sprites exec HTTP ${res.statusCode}: ${res.body}');
      }
      final map = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      if (map is! Map<String, dynamic>) {
        throw StateError('Sprites exec: response is not an object');
      }
      final exitCode = map['exitCode'] as int? ?? map['exit_code'] as int? ?? 0;
      final stdout = map['stdout']?.toString() ?? '';
      final stderr = map['stderr']?.toString() ?? '';
      return ProcessResult(0, exitCode, stdout, stderr);
    } finally {
      if (httpClient == null) client.close();
    }
  }

  /// Run argv (never through a shell), with bounded output and kill-on-timeout.
  Future<ProcessResult> run(
    List<String> parts, {
    Duration timeout = const Duration(seconds: 15),
    String? stdinText,
    String? workingDirectory,
  }) async {
    if (kind == SandboxKind.modal || kind == SandboxKind.daytona || kind == SandboxKind.vercel || kind == SandboxKind.sprites) {
      return _runCloud(parts, timeout: timeout, workingDirectory: workingDirectory);
    }
    final proc = await startProcess(parts, workingDirectory: workingDirectory);
    final stdoutBytes = BytesBuilder(copy: false);
    final stderrBytes = BytesBuilder(copy: false);
    var stdoutTruncated = false;
    var stderrTruncated = false;

    void appendBounded(BytesBuilder builder, List<int> chunk, bool isStdout) {
      final remaining = maxOutputBytes - builder.length;
      if (remaining <= 0) {
        if (isStdout) {
          stdoutTruncated = true;
        } else {
          stderrTruncated = true;
        }
        return;
      }
      if (chunk.length > remaining) {
        builder.add(chunk.sublist(0, remaining));
        if (isStdout) {
          stdoutTruncated = true;
        } else {
          stderrTruncated = true;
        }
      } else {
        builder.add(chunk);
      }
    }

    final outSub = proc.stdout.listen((chunk) => appendBounded(stdoutBytes, chunk, true));
    final errSub = proc.stderr.listen((chunk) => appendBounded(stderrBytes, chunk, false));
    var exitCode = -1;
    try {
      if (stdinText != null && stdinText.isNotEmpty) {
        proc.stdin.add(utf8.encode(stdinText));
      }
      await proc.stdin.close();
      exitCode = await proc.exitCode.timeout(timeout);
    } on TimeoutException {
      await stopProcess(proc);
      rethrow;
    } catch (_) {
      await stopProcess(proc);
      rethrow;
    } finally {
      await outSub.cancel();
      await errSub.cancel();
    }

    var stdout = utf8.decode(stdoutBytes.takeBytes(), allowMalformed: true);
    var stderr = utf8.decode(stderrBytes.takeBytes(), allowMalformed: true);
    if (stdoutTruncated) stdout = '$stdout\n[stdout truncated at $maxOutputBytes bytes]';
    if (stderrTruncated) stderr = '$stderr\n[stderr truncated at $maxOutputBytes bytes]';
    return ProcessResult(proc.pid, exitCode, stdout, stderr);
  }

  Future<void> stopProcess(Process process) async {
    process.kill(ProcessSignal.sigkill);
    final name = _dockerContainers.remove(process.pid);
    if (name != null) {
      try {
        await Process.run('docker', ['rm', '--force', name]).timeout(const Duration(seconds: 5));
      } catch (_) {} // best-effort
    }
    try {
      await process.exitCode.timeout(const Duration(seconds: 2));
    } catch (_) {} // best-effort
  }

  ({String executable, List<String> arguments}) _sandboxCommand(
    List<String> parts,
    String root,
    String cwd,
    Map<String, String> extraEnv,
    String? containerName,
  ) {
    switch (kind) {
      case SandboxKind.bubblewrap:
        final args = <String>[
          '--die-with-parent',
          '--new-session',
          '--unshare-user',
          '--unshare-pid',
          '--unshare-net',
          '--unshare-uts',
          '--unshare-ipc',
          '--ro-bind', '/usr', '/usr',
          '--ro-bind-try', '/bin', '/bin',
          '--ro-bind-try', '/sbin', '/sbin',
          '--ro-bind-try', '/lib', '/lib',
          '--ro-bind-try', '/lib64', '/lib64',
          '--ro-bind-try', '/etc/ld.so.cache', '/etc/ld.so.cache',
          '--ro-bind-try', '/etc/alternatives', '/etc/alternatives',
          '--bind', root, root,
          '--tmpfs', '/tmp',
          '--proc', '/proc',
          '--dev', '/dev',
          '--chdir', cwd,
          '--setenv', 'PATH', '/usr/local/bin:/usr/bin:/bin',
          '--setenv', 'HOME', root,
          '--setenv', 'LANG', 'C.UTF-8',
          // Process.start receives a scrubbed environment containing only
          // base variables and the explicitly configured MCP secrets.
          '--',
          ...parts,
        ];
        return (executable: 'bwrap', arguments: args);
      case SandboxKind.docker:
        final args = <String>[
          'run',
          '--rm',
          '--pull=never',
          if (containerName != null) ...['--name', containerName],
          '-i',
          '--init',
          // C2 (docs/40) — proxy aktif -> bridge; tanpa proxy tetap none.
          '--network',
          networkProxy.isEmpty ? 'none' : 'bridge',
          if (networkProxy.isNotEmpty) ...[
            // Nilai proxy dibaca dari environment proses docker CLI
            // (key-only, secret tidak muncul di argv/ps).
            '--env',
            'HTTP_PROXY',
            '--env',
            'HTTPS_PROXY',
            '--env',
            'NO_PROXY',
          ],
          '--read-only',
          '--cap-drop=ALL',
          '--security-opt=no-new-privileges',
          '--pids-limit=64',
          '--memory=256m',
          '--cpus=1.0',
          '--tmpfs', '/tmp:rw,noexec,nosuid,size=16m',
          // Docker reads values from the scrubbed host environment. Avoid
          // embedding secret values in argv where they could appear in `ps`.
          for (final entry in extraEnv.entries) ...['--env', entry.key],
          '-v', '$root:/work:rw',
          '-w', cwd == root ? '/work' : '/work/${cwd.substring(root.length).replaceAll(Platform.pathSeparator, '/')}',
          dockerImage,
          ...parts,
        ];
        return (executable: 'docker', arguments: args);
      case SandboxKind.ssh:
        // Handled by _startSsh(); never reached through this path.
        throw UnsupportedError('ssh sandbox must use startProcess directly');
      case SandboxKind.modal:
      case SandboxKind.daytona:
      case SandboxKind.vercel:
      case SandboxKind.sprites:
        // Handled by _runCloud(); never reached through this path.
        throw UnsupportedError('cloud sandbox must use run() directly');
      case SandboxKind.singularity:
        final args = <String>[
          'exec',
          '-B', '$root:/work',
          '-W', '/work',
          for (final entry in extraEnv.entries) ...['--env', '${entry.key}=${entry.value}'],
          singularityImage!,
          ...parts,
        ];
        return (executable: 'singularity', arguments: args);
      case SandboxKind.none:
        throw UnsupportedError('sandbox unavailable');
    }
  }

  bool _isWithin(String root, String path) {
    final separator = Platform.pathSeparator;
    return path == root || path.startsWith(root.endsWith(separator) ? root : '$root$separator');
  }
}
