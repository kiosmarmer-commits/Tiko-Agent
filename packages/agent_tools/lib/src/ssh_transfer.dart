import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

import 'egress.dart';
import 'path_safety.dart';

typedef SshProcessResult = ({int exitCode, String stdout, String stderr});

/// ssh_transfer — salin file ke/dari host remote via scp atau sftp.
///
/// Binari host (`scp` / `sftp`) dijalankan via [Process.run] dengan timeout;
/// kredensial/keystore tidak pernah dikirim sebagai argumen teks (kunci
/// privat hanya dari env `TIKO_SSH_KEY`). Fail-closed: host wajib terdaftar
/// di env `TIKO_SSH_TRANSFER_HOSTS` (dipisah koma, boleh `user@host` atau
/// `host`); tanpa env itu tool menolak semua operasi. Host key baru tidak
/// pernah diterima otomatis — `accept_new_host_key` opt-in memakai
/// `StrictHostKeyChecking=accept-new` (TOFU eksplisit oleh operator/model).
class SshTransferTool implements Tool {
  SshTransferTool({
    Map<String, String>? env,
    this.timeout = const Duration(seconds: 120),
    Future<SshProcessResult> Function(List<String> argv, {String? stdin})?
    runner,
  }) : _env = env,
       _runner = runner;

  final Map<String, String>? _env;
  final Duration timeout;

  /// Override eksekusi proses (dipakai test deterministik tanpa sshd).
  final Future<SshProcessResult> Function(List<String> argv, {String? stdin})?
  _runner;

  Map<String, String> get _effectiveEnv => _env ?? Platform.environment;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'ssh_transfer',
    description:
        'Salin file ke/dari host SSH via scp/sftp. Host wajib ada di env '
        'TIKO_SSH_TRANSFER_HOSTS (allowlist). Path lokal relatif workspace; '
        'path remote absolut atau relatif home user remote.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'mode': {
          'type': 'string',
          'enum': ['download', 'upload'],
          'description': 'download = remote → lokal; upload = lokal → remote.',
        },
        'host': {
          'type': 'string',
          'description':
              'Host tujuan (boleh user@host) — wajib terdaftar di '
              'TIKO_SSH_TRANSFER_HOSTS.',
        },
        'port': {'type': 'integer', 'description': 'Port SSH (default 22).'},
        'remote_path': {
          'type': 'string',
          'description': 'Path di host remote.',
        },
        'path': {
          'type': 'string',
          'description': 'Path lokal relatif workspace.',
        },
        'protocol': {
          'type': 'string',
          'enum': ['scp', 'sftp'],
          'description': 'Protokol transfer (default scp).',
        },
        'accept_new_host_key': {
          'type': 'boolean',
          'description':
              'Terima host key yang belum dikenal (accept-new). Default false.',
        },
      },
      'required': ['mode', 'host', 'remote_path', 'path'],
    },
    risk: 'high',
    timeoutSec: 300,
    maxOutputChars: 4000,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final mode = ((args['mode'] as String?) ?? '').trim();
    if (mode != 'download' && mode != 'upload') {
      return const ToolResult(
        callId: '',
        content: 'error: mode harus download atau upload',
        isError: true,
      );
    }
    final host = ((args['host'] as String?) ?? '').trim();
    if (host.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'error: host wajib',
        isError: true,
      );
    }
    final remotePath = ((args['remote_path'] as String?) ?? '').trim();
    if (remotePath.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'error: remote_path wajib',
        isError: true,
      );
    }
    final rel = ((args['path'] as String?) ?? '').trim();
    if (rel.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'error: path wajib',
        isError: true,
      );
    }
    final resolved = PathSafety.resolveInRoot(ctx.workspacePath, rel);
    if (resolved == null) {
      return const ToolResult(
        callId: '',
        content: 'error: path di luar workspace',
        isError: true,
      );
    }
    final protocol = ((args['protocol'] as String?) ?? 'scp').trim();
    if (protocol != 'scp' && protocol != 'sftp') {
      return const ToolResult(
        callId: '',
        content: 'error: protocol harus scp atau sftp',
        isError: true,
      );
    }
    if (_controlChars.hasMatch(remotePath) || _controlChars.hasMatch(host)) {
      return const ToolResult(
        callId: '',
        content: 'error: karakter kontrol tidak diizinkan pada host/remote_path',
        isError: true,
      );
    }
    if (!_hostPattern.hasMatch(host)) {
      return const ToolResult(
        callId: '',
        content: 'error: format host tidak valid',
        isError: true,
      );
    }
    if (protocol == 'scp' && _scpUnsafe.hasMatch(remotePath)) {
      return const ToolResult(
        callId: '',
        content:
            'error: remote_path tidak aman untuk scp; gunakan protocol sftp',
        isError: true,
      );
    }
    final port = (args['port'] is int && (args['port'] as int) > 0)
        ? args['port'] as int
        : 22;

    final allowRaw = (_effectiveEnv['TIKO_SSH_TRANSFER_HOSTS'] ?? '').trim();
    if (allowRaw.isEmpty) {
      return const ToolResult(
        callId: '',
        content:
            'error: TIKO_SSH_TRANSFER_HOSTS belum diset — tool ssh '
            'transfer fail-closed tanpa allowlist host',
        isError: true,
      );
    }
    final allowed = allowRaw
        .split(',')
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toSet();
    final hostKey = host.toLowerCase();
    final hostOnly = hostKey.contains('@')
        ? hostKey.substring(hostKey.indexOf('@') + 1)
        : hostKey;
    final permitted = allowed.any((entry) {
      final entryHost = entry.contains('@')
          ? entry.substring(entry.indexOf('@') + 1)
          : entry;
      return entry == hostKey || entryHost == hostOnly;
    });
    if (!permitted) {
      return ToolResult(
        callId: '',
        content: 'error: host tidak ada di TIKO_SSH_TRANSFER_HOSTS: $host',
        isError: true,
      );
    }

    // EgressPolicy hanya mengenali skema http/https; cek level-host
    // memakai kanonikal http dengan host yang sama.
    final egressErr = egressCheck(this, ctx, 'http://$hostOnly:$port/');
    if (egressErr != null) {
      return ToolResult(callId: '', content: egressErr, isError: true);
    }

    final local = File(resolved);
    if (mode == 'upload' && !local.existsSync()) {
      return ToolResult(
        callId: '',
        content: 'error: file lokal tidak ada: $rel',
        isError: true,
      );
    }
    if (mode == 'download' && local.existsSync()) {
      return ToolResult(
        callId: '',
        content:
            'error: file tujuan sudah ada: $rel (fail-closed, '
            'hapus dulu bila ingin menimpa)',
        isError: true,
      );
    }

    final binary = protocol == 'sftp' ? 'sftp' : 'scp';
    if (_runner == null && !await _binaryExists(binary)) {
      return ToolResult(
        callId: '',
        content: 'error: binari $binary tidak ditemukan di host ini',
        isError: true,
      );
    }

    SshProcessResult result;
    try {
      final argv = await _buildArgv(
        protocol: protocol,
        mode: mode,
        host: host,
        port: port,
        remotePath: remotePath,
        localPath: resolved,
        acceptNew: args['accept_new_host_key'] == true,
      );
      final batch = mode == 'download'
          ? 'get ${_sftpQuote(remotePath)} ${_sftpQuote(resolved)}\n'
          : 'put ${_sftpQuote(resolved)} ${_sftpQuote(remotePath)}\n';
      result = _runner != null
          ? await _runner(argv, stdin: protocol == 'sftp' ? batch : null)
          : protocol == 'sftp'
          ? await _runWithStdin(argv, stdin: batch)
          : await _runPlain(argv);
    } on TimeoutException {
      return const ToolResult(
        callId: '',
        content: 'error: transfer timeout',
        isError: true,
      );
    } on ProcessException catch (e) {
      return ToolResult(
        callId: '',
        content: 'error: gagal menjalankan $binary: ${e.message}',
        isError: true,
      );
    }
    if (result.exitCode != 0) {
      final err = result.stderr.trim();
      return ToolResult(
        callId: '',
        content:
            'error: $binary keluar dengan kode ${result.exitCode}'
            '${err.isEmpty ? '' : ': ${_clip(err)}'}',
        isError: true,
      );
    }
    return ToolResult(
      callId: '',
      content: mode == 'download'
          ? 'download sukses: $host:$remotePath → $rel'
          : 'upload sukses: $rel → $host:$remotePath',
    );
  }

  static final _controlChars = RegExp(r'[\x00-\x1f\x7f]');

  // Host tidak boleh berawalan '-' (dibaca ssh sebagai opsi), termasuk
  // pada bagian user sebelum '@'.
  static final _hostPattern = RegExp(
    r'^(?:[A-Za-z0-9_][A-Za-z0-9._+-]*@)?[A-Za-z0-9_\[][A-Za-z0-9._:\[\]-]*$',
  );

  // scp lama meneruskan path ke shell remote.
  static final _scpUnsafe = RegExp(r'''[\s;&|$`"'\\<>(){}*?!]''');

  static String _sftpQuote(String s) =>
      '"${s.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';

  Future<List<String>> _buildArgv({
    required String protocol,
    required String mode,
    required String host,
    required int port,
    required String remotePath,
    required String localPath,
    required bool acceptNew,
  }) async {
    final hostKeyOption = acceptNew
        ? 'StrictHostKeyChecking=accept-new'
        : 'StrictHostKeyChecking=yes';
    final common = <String>['-o', 'BatchMode=yes', '-o', hostKeyOption];
    final key = (_effectiveEnv['TIKO_SSH_KEY'] ?? '').trim();
    if (key.isNotEmpty) {
      common.addAll(['-i', key, '-o', 'IdentitiesOnly=yes']);
    }
    if (protocol == 'sftp') {
      return ['sftp', ...common, '-P', '$port', '-b', '-', host];
    }
    return [
      'scp',
      ...common,
      '-P',
      '$port',
      if (mode == 'download') '$host:$remotePath' else localPath,
      if (mode == 'download') localPath else '$host:$remotePath',
    ];
  }

  Future<SshProcessResult> _runPlain(List<String> argv) async {
    final result = await Process.run(
      argv.first,
      argv.sublist(1),
    ).timeout(timeout);
    return (
      exitCode: result.exitCode,
      stdout: '${result.stdout}',
      stderr: '${result.stderr}',
    );
  }

  /// sftp `-b -` membaca batch dari stdin; proses di-kill bila timeout.
  Future<SshProcessResult> _runWithStdin(
    List<String> argv, {
    required String stdin,
  }) async {
    final proc = await Process.start(argv.first, argv.sublist(1));
    final stdoutBuf = StringBuffer();
    final stderrBuf = StringBuffer();
    final outDone = proc.stdout
        .transform(utf8.decoder)
        .listen(stdoutBuf.write)
        .asFuture<void>();
    final errDone = proc.stderr
        .transform(utf8.decoder)
        .listen(stderrBuf.write)
        .asFuture<void>();
    try {
      proc.stdin.write(stdin);
      await proc.stdin.flush();
      await proc.stdin.close();
    } on Object {
      // best-effort — proses tetap dijalankan sampai exit
    }
    var exitCode = -1;
    try {
      exitCode = await proc.exitCode.timeout(timeout);
    } on TimeoutException {
      proc.kill();
      await outDone.catchError((Object _) {});
      await errDone.catchError((Object _) {});
      rethrow;
    }
    await outDone.catchError((Object _) {});
    await errDone.catchError((Object _) {});
    return (
      exitCode: exitCode,
      stdout: stdoutBuf.toString(),
      stderr: stderrBuf.toString(),
    );
  }

  Future<bool> _binaryExists(String binary) async {
    try {
      final r = await Process.run('which', [binary]);
      return r.exitCode == 0;
    } on Object {
      // best-effort — anggap binari tidak ada bila `which` gagal
      return false;
    }
  }

  static String _clip(String s) =>
      s.length > 300 ? '${s.substring(0, 300)}…' : s;
}
