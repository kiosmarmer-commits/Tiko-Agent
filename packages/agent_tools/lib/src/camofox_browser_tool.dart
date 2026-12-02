import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

/// Camoufox browser lifecycle tool (plugin Hermes-parity).
///
/// Camoufox adalah browser berbasis Firefox dengan fingerprint spoofing.
/// PENTING (jujur soal batas): Firefox TIDAK mendukung Chrome DevTools
/// Protocol, sehingga otomasi DOM penuh butuh bridge eksternal (mis. driver
/// Marionette/Playwright). Yang diimplementasikan tool ini hanyalah
/// LIFECYCLE proses: start (spawn binary camoufox dengan URL handoff),
/// stop, dan status — bukan otomasi DOM.
///
/// Binary dicari dari param [executablePath], env `TIKO_CAMOUFOX_PATH`,
/// lalu `camoufox` di PATH. Fail-closed: start tanpa binary yang valid
/// mengembalikan ToolResult error.
class CamofoxBrowserTool implements Tool {
  CamofoxBrowserTool({
    String? executablePath,
    this.startupTimeout = const Duration(seconds: 20),
  }) : executablePath = executablePath ??
            Platform.environment['TIKO_CAMOUFOX_PATH'] ??
            'camoufox';

  final String executablePath;
  final Duration startupTimeout;

  Process? _process;

  String get name => 'camoufox_browser';

  String get description =>
      'Lifecycle manager for the Camoufox (Firefox-based) browser: '
      'start/stop/status process management with URL handoff. '
      'DOM automation requires an external driver bridge.';

  @override
  ToolSpec get spec => ToolSpec(
        name: name,
        description: description,
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': ['start', 'stop', 'status'],
            },
            'url': {
              'type': 'string',
              'description': 'URL handoff yang dibuka saat start',
            },
            'args': {
              'type': 'array',
              'items': {'type': 'string'},
              'description': 'Argumen CLI tambahan untuk camoufox',
            },
          },
          'required': ['action'],
        },
        risk: 'medium',
        timeoutSec: 60,
      );

  ToolResult _err(String message) => ToolResult(
        callId: '',
        content: jsonEncode({'error': message}),
        isError: true,
      );

  /// Mencari binary camoufox: path eksplisit harus ada; nama polos
  /// dicari lewat PATH. Return null bila tidak ditemukan.
  String? _resolveBinary() {
    if (executablePath.contains(Platform.pathSeparator)) {
      return File(executablePath).existsSync() ? executablePath : null;
    }
    final pathEnv = Platform.environment['PATH'] ?? '';
    for (final dir in pathEnv.split(Platform.pathSeparator)) {
      if (dir.isEmpty) continue;
      final candidate = '$dir${Platform.pathSeparator}$executablePath';
      if (File(candidate).existsSync()) return candidate;
    }
    return null;
  }

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = args['action'] as String?;
    switch (action) {
      case 'start':
        if (_process != null) {
          return ToolResult(
            callId: '',
            content: jsonEncode({
              'status': 'already_running',
              'pid': _process!.pid,
            }),
            isError: false,
          );
        }
        final binary = _resolveBinary();
        if (binary == null) {
          return _err(
              'Camoufox binary tidak ditemukan (cari: $executablePath). '
              'Set TIKO_CAMOUFOX_PATH atau install camoufox di PATH.');
        }
        try {
          final url = args['url'] as String?;
          final extraArgs = (args['args'] as List<dynamic>?)
                  ?.map((e) => '$e')
                  .toList() ??
              const [];
          _process = await Process.start(binary, [
            ...extraArgs,
            if (url != null && url.isNotEmpty) url,
          ]);
          return ToolResult(
            callId: '',
            content: jsonEncode({
              'status': 'started',
              'pid': _process!.pid,
              'binary': binary,
              if (url != null && url.isNotEmpty) 'url': url,
            }),
            isError: false,
          );
        } catch (e) {
          _process = null;
          return _err('Gagal start camoufox: $e');
        }
      case 'stop':
        final p = _process;
        if (p == null) {
          return ToolResult(
            callId: '',
            content: jsonEncode({'status': 'not_running'}),
            isError: false,
          );
        }
        p.kill();
        _process = null;
        return ToolResult(
          callId: '',
          content: jsonEncode({'status': 'stopped', 'pid': p.pid}),
          isError: false,
        );
      case 'status':
        final p = _process;
        return ToolResult(
          callId: '',
          content: jsonEncode({
            'running': p != null,
            if (p != null) 'pid': p.pid,
            'binary': executablePath,
          }),
          isError: false,
        );
      default:
        return _err('Unknown action: $action');
    }
  }
}
