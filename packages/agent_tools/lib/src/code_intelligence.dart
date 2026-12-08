import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

/// Integrasi "code intelligence" ala OpenCode (docs/39):
///
/// - **G1 — LSP client**: server Language Server Protocol per bahasa
///   di-spawn dari config operator (`lsp:`), komunikasi stdio JSON-RPC
///   dengan framing `Content-Length`. Diagnostics hasil edit dikembalikan
///   ke model (tool `lsp` + hook otomatis pasca edit) sehingga iterasi
///   kecil tidak perlu build/test penuh seperti `verify_project`.
/// - **G2 — formatter engine**: perintah format per ekstensi
///   (`formatter:`), dijalankan otomatis setelah `write_file`/`patch_file`
///   berhasil — fail-open (kegagalan format tidak menggagalkan edit).
///
/// Keamanan: command hanya dari config operator (argv array, TANPA shell),
/// fail-closed bila binary tidak ditemukan, semua output dibatasi.

/// Konfigurasi satu LSP server dari config `lsp:<id>`.
class LspServerConfig {
  const LspServerConfig({
    required this.id,
    required this.command,
    required this.extensions,
  });

  final String id;
  final List<String> command;
  final List<String> extensions;

  bool handlesPath(String path) {
    final lower = path.toLowerCase();
    return extensions.any((e) => lower.endsWith(e.toLowerCase()));
  }
}

/// Transport satu server LSP (dipisahkan agar test bisa memakai channel
/// in-memory deterministik).
abstract class LspChannel {
  Future<void> send(Object json);
  Stream<Object> get messages;
  Future<void> close();
}

/// Channel stdio nyata dengan framing LSP (`Content-Length` header +
/// CRLF, body JSON UTF-8).
class StdioLspChannel implements LspChannel {
  StdioLspChannel._(this._process, this._controller) {
    _messages = _controller.stream;
    _process.stderr
        .transform(utf8.decoder)
        .listen((_) {}, onDone: () {}, cancelOnError: true); // best-effort
    _stdoutDone = _process.stdout.listen(_onStdoutChunk).asFuture<void>();
  }

  /// Spawn proses server LSP; gagal (binary tidak ada) melempar
  /// [ProcessException] — pemanggil wajib fail-closed.
  static Future<StdioLspChannel> start(
    String command,
    List<String> args,
  ) async {
    final process = await Process.start(command, args);
    return StdioLspChannel._(
      process,
      StreamController<Object>.broadcast(),
    );
  }

  late final Stream<Object> _messages;
  final StreamController<Object> _controller;
  final Process _process;
  late final Future<void> _stdoutDone;
  final StringBuffer _buffer = StringBuffer();

  void _onStdoutChunk(List<int> chunk) {
    _buffer.write(utf8.decode(chunk, allowMalformed: true));
    // Frame LSP: header diakhiri \r\n\r\n, body sepanjang Content-Length.
    while (true) {
      final text = _buffer.toString();
      final headerEnd = text.indexOf('\r\n\r\n');
      if (headerEnd < 0) return;
      final header = text.substring(0, headerEnd);
      final lengthMatch =
          RegExp(r'Content-Length:\s*(\d+)', caseSensitive: false)
              .firstMatch(header);
      if (lengthMatch == null) {
        // Header rusak — buang satu baris agar tidak macet selamanya.
        final nl = text.indexOf('\n');
        if (nl < 0) return;
        _buffer.clear();
        _buffer.write(text.substring(nl + 1));
        continue;
      }
      final length = int.tryParse(lengthMatch.group(1)!) ?? 0;
      final bodyStart = headerEnd + 4;
      if (text.length < bodyStart + length) return;
      final body = text.substring(bodyStart, bodyStart + length);
      _buffer.clear();
      _buffer.write(text.substring(bodyStart + length));
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map) _controller.add(decoded);
      } catch (_) {
        // Body tidak valid — lewati, jangan matikan server.
      }
    }
  }

  @override
  Future<void> send(Object json) async {
    final body = utf8.encode(jsonEncode(json));
    final frame = utf8.encode('Content-Length: ${body.length}\r\n\r\n');
    _process.stdin.add(frame);
    _process.stdin.add(body);
    await _process.stdin.flush();
  }

  @override
  Stream<Object> get messages => _messages;

  @override
  Future<void> close() async {
    try {
      await _process.stdin.close();
    } catch (_) {
      // best-effort — server mungkin sudah mati.
    }
    _process.kill();
    await _controller.close();
    try {
      await _stdoutDone.timeout(const Duration(seconds: 2));
    } catch (_) {
      // best-effort
    }
  }
}

/// Satu diagnostic dari server LSP.
class LspDiagnostic {
  const LspDiagnostic({
    required this.severity,
    required this.message,
    required this.line,
    required this.column,
    this.source,
  });

  final int severity; // 1=error 2=warning 3=info 4=hint
  final String message;
  final int line; // 0-based dari LSP, ditampilkan 1-based
  final int column;
  final String? source;

  @override
  String toString() =>
      'L${line + 1}:C${column + 1} $severityLabel: $message'
      '${source == null ? '' : ' ($source)'}';

  String get severityLabel =>
      const {1: 'error', 2: 'warning', 3: 'info', 4: 'hint'}[severity] ??
      'severity:$severity';
}

/// Handle satu server LSP yang sudah berjalan (handshake initialize
/// selesai). Tidak thread-safe: dipakai berurutan oleh tool call.
class LspServerHandle {
  LspServerHandle._(this.config, this._channel, this._messages);

  final LspServerConfig config;
  final LspChannel _channel;
  final Stream<Object> _messages;
  int _nextId = 1;
  final Map<String, String> _opened = {}; // uri -> text terakhir
  final Map<String, int> _versions = {}; // uri -> version
  bool _initialized = false;
  Future<void> _initFuture = Future.value();

  /// Batas tunggu respons server (diagnostics bisa butuh analisis penuh).
  Duration timeout = const Duration(seconds: 10);

  static const _maxDiagnostics = 40;

  Future<void> _ensureInitialized() {
    if (_initialized) return _initFuture;
    _initialized = true;
    _initFuture = () async {
      await _request('initialize', {
        'processId': null,
        'rootUri': _fileUri(Directory.current.path),
        'capabilities': {},
      });
      await _channel.send({'jsonrpc': '2.0', 'method': 'initialized'});
    }();
    return _initFuture;
  }

  Future<Map<String, dynamic>?> _request(String method, Object? params) async {
    final id = _nextId++;
    final completer = Completer<Map<String, dynamic>?>();
    late final StreamSubscription<Object> sub;
    sub = _messages.listen((msg) {
      if (completer.isCompleted) return;
      if (msg is Map && msg['id'] == id) {
        sub.cancel();
        final result = msg['result'];
        completer.complete(
          result is Map<String, dynamic> ? result : null,
        );
      }
      // Notifikasi lain (publishDiagnostics) diabaikan di sini.
    });
    await _channel.send({
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      if (params != null) 'params': params,
    });
    try {
      return await completer.future.timeout(timeout);
    } on TimeoutException {
      return null;
    } finally {
      await sub.cancel();
    }
  }

  Future<void> didOpen(String absPath, String text) async {
    await _ensureInitialized();
    final uri = _fileUri(absPath);
    _opened[uri] = text;
    _versions[uri] = 1;
    await _channel.send({
      'jsonrpc': '2.0',
      'method': 'textDocument/didOpen',
      'params': {
        'textDocument': {
          'uri': uri,
          'languageId': config.id,
          'version': 1,
          'text': text,
        },
      },
    });
  }

  Future<void> didChange(String absPath, String text) async {
    await _ensureInitialized();
    final uri = _fileUri(absPath);
    final version = (_versions[uri] ?? 0) + 1;
    _opened[uri] = text;
    _versions[uri] = version;
    if (!_opened.containsKey(uri)) {
      await didOpen(absPath, text);
      return;
    }
    await _channel.send({
      'jsonrpc': '2.0',
      'method': 'textDocument/didChange',
      'params': {
        'textDocument': {'uri': uri, 'version': version},
        'contentChanges': [
          {'text': text},
        ],
      },
    });
  }

  /// Minta diagnostik terkini: sinkronkan versi file (didChange bila teks
  /// diberikan) lalu tunggu notifikasi `textDocument/publishDiagnostics`
  /// untuk URI tersebut.
  Future<List<LspDiagnostic>> diagnostics(String absPath, {String? text}) async {
    await _ensureInitialized();
    final uri = _fileUri(absPath);
    if (text != null) {
      if (_opened.containsKey(uri)) {
        await didChange(absPath, text);
      } else {
        await didOpen(absPath, text);
      }
    }
    List<LspDiagnostic>? result;
    try {
      await for (final msg in _messages.timeout(timeout)) {
        if (msg is Map &&
            msg['method'] == 'textDocument/publishDiagnostics' &&
            msg['params'] is Map &&
            (msg['params'] as Map)['uri'] == uri) {
          final diagsRaw = (msg['params'] as Map)['diagnostics'];
          result = [
            if (diagsRaw is List)
              for (final d in diagsRaw.take(_maxDiagnostics))
                if (d is Map) _parseDiagnostic(d),
          ];
          break;
        }
      }
    } on TimeoutException {
      result = const [];
    }
    return result ?? const [];
  }

  Future<String?> hover(String absPath, int line, int character) async {
    await _ensureInitialized();
    final result = await _request('textDocument/hover', {
      'textDocument': {'uri': _fileUri(absPath)},
      'position': {'line': line, 'character': character},
    });
    if (result == null) return null;
    final contents = result['contents'];
    if (contents is Map) {
      final value = contents['value'];
      if (value is String && value.isNotEmpty) return value;
      return contents.toString();
    }
    if (contents is String && contents.isNotEmpty) return contents;
    return null;
  }

  LspDiagnostic _parseDiagnostic(Map d) {
    final range = d['range'] is Map ? d['range'] as Map : const {};
    final start = range['start'] is Map ? range['start'] as Map : const {};
    final severityRaw = d['severity'];
    return LspDiagnostic(
      severity: severityRaw is int ? severityRaw : 3,
      message: d['message']?.toString() ?? '',
      line: start['line'] is int ? start['line'] as int : 0,
      column: start['character'] is int ? start['character'] as int : 0,
      source: d['source']?.toString(),
    );
  }

  Future<void> close() async {
    try {
      await _channel
          .send({'jsonrpc': '2.0', 'method': 'shutdown'})
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      // best-effort
    }
    await _channel.close();
  }
}

String _fileUri(String path) {
  final normalized = File(path).absolute.path.replaceAll('\\', '/');
  return 'file://$normalized';
}

/// Manager LSP: spawn server per config (lazily, fail-closed), dipakai
/// [LspTool] dan hook pasca-edit di runtime.
class LspManager {
  LspManager({
    required this.servers,
    this.channelFactory = StdioLspChannel.start,
    this.binaryResolver = _defaultBinaryResolver,
  }) {
    for (final s in servers) {
      for (final ext in s.extensions) {
        _byExtension[ext.toLowerCase()] = s;
      }
    }
  }

  final List<LspServerConfig> servers;
  final Future<LspChannel> Function(String command, List<String> args)
      channelFactory;
  final Future<bool> Function(String binary) binaryResolver;
  final Map<String, LspServerConfig> _byExtension = {};
  final Map<String, LspServerHandle?> _handles = {};

  static Future<bool> _defaultBinaryResolver(String binary) async {
    if (binary.contains('/') || binary.contains(r'\') || binary == '.') {
      return File(binary).existsSync();
    }
    try {
      final result = await Process.run('which', [binary])
          .timeout(const Duration(seconds: 5));
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  bool get isEmpty => servers.isEmpty;
  List<LspServerConfig> get all => servers;

  LspServerConfig? configForPath(String path) =>
      _byExtension[_extensionOf(path)];

  String _extensionOf(String path) {
    final base = path.split(Platform.pathSeparator).last;
    final dot = base.lastIndexOf('.');
    return dot < 0 ? '' : base.substring(dot).toLowerCase();
  }

  /// Ambil (atau spawn) handle server untuk path; null bila tidak ada
  /// config/binary (fail-closed: pemanggil melapor jujur ke model).
  Future<LspServerHandle?> handleForPath(String path) async {
    final cfg = configForPath(path);
    if (cfg == null) return null;
    if (_handles.containsKey(cfg.id)) return _handles[cfg.id];
    LspServerHandle? handle;
    try {
      if (cfg.command.isEmpty ||
          !await binaryResolver(cfg.command.first)) {
        handle = null;
      } else {
        final channel = await channelFactory(
          cfg.command.first,
          cfg.command.sublist(1),
        );
        handle = LspServerHandle._(cfg, channel, channel.messages);
      }
    } catch (_) {
      handle = null; // spawn gagal — fail-closed per server.
    }
    _handles[cfg.id] = handle;
    return handle;
  }

  Future<void> close() async {
    for (final handle in _handles.values) {
      try {
        await handle?.close();
      } catch (_) {
        // best-effort
      }
    }
    _handles.clear();
  }
}

/// Tool model-facing: `lsp` — diagnostics/hover/status. Terdaftar hanya
/// bila ada config `lsp:`; tanpa server, run() menjawab jujur.
class LspTool implements Tool {
  LspTool(this._manager);
  final LspManager _manager;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'lsp',
        description:
            'Kode pintar via LSP: ambil diagnostics/hover untuk file di '
            'workspace. Server per bahasa dikonfigurasi operator (lsp:).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': ['diagnostics', 'hover', 'servers'],
            },
            'path': {'type': 'string'},
            'line': {
              'type': 'integer',
              'description': 'Baris 1-based untuk hover',
            },
            'column': {'type': 'integer'},
          },
          'required': ['action'],
        },
        risk: 'low',
        timeoutSec: 30,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = (args['action'] as String?)?.trim() ?? '';
    switch (action) {
      case 'servers':
        if (_manager.isEmpty) {
          return const ToolResult(
            callId: '',
            content: 'Tidak ada LSP server dikonfigurasi (section lsp:).',
          );
        }
        final lines = [
          for (final s in _manager.all)
            '${s.id}\t${s.extensions.join(",")}\t${s.command.join(" ")}',
        ];
        return ToolResult(callId: '', content: lines.join('\n'));
      case 'diagnostics':
      case 'hover':
        final rel = (args['path'] as String?)?.trim() ?? '';
        if (rel.isEmpty) {
          return ToolResult(
            callId: '',
            content: 'path wajib untuk action $action',
            isError: true,
          );
        }
        final resolved = _resolve(ctx.workspacePath, rel);
        if (resolved == null) {
          return const ToolResult(
            callId: '',
            content: 'path di luar workspace',
            isError: true,
          );
        }
        final cfg = _manager.configForPath(resolved);
        if (cfg == null) {
          return const ToolResult(
            callId: '',
            content: 'Tidak ada LSP server untuk ekstensi file ini.',
          );
        }
        final handle = await _manager.handleForPath(resolved);
        if (handle == null) {
          return ToolResult(
            callId: '',
            content:
                'LSP server "${cfg.id}" tidak dapat dijalankan (binary '
                'tidak ditemukan / gagal start).',
            isError: true,
          );
        }
        if (action == 'hover') {
          final line = (args['line'] as int?) ?? 0;
          final col = (args['column'] as int?) ?? 0;
          final info =
              await handle.hover(resolved, line < 1 ? 0 : line - 1, col);
          return ToolResult(
            callId: '',
            content: info ?? '(tidak ada info hover)',
          );
        }
        final diags = await handle.diagnostics(resolved);
        if (diags.isEmpty) {
          return const ToolResult(
            callId: '',
            content: 'Tidak ada diagnostic (bersih).',
          );
        }
        final errorCount =
            diags.where((d) => d.severity == 1).length;
        final body = [
          'Diagnostics: ${diags.length} ($errorCount error)',
          for (final d in diags) '- $d',
        ];
        return ToolResult(callId: '', content: body.join('\n'));
      default:
        return ToolResult(
          callId: '',
          content:
              'action tidak dikenal: "$action" (pakai diagnostics|hover|servers)',
          isError: true,
        );
    }
  }

  String? _resolve(String workspace, String rel) {
    final abs = File(rel).absolute.path;
    final root = Directory(workspace).absolute.path;
    if (abs == root || abs.startsWith('$root/')) return abs;
    final joined = File('$root/$rel').absolute.path;
    if (File(joined).existsSync()) return joined;
    return File(abs).existsSync() ? abs : null;
  }
}

/// G2 — formatter engine: rule argv per ekstensi, placeholder `{file}`.
class FormatterEngine {
  /// Rule argv wajib memuat placeholder `{file}` — divalidasi dengan throw
  /// eksplisit (bukan assert) agar gagal di semua mode kompilasi.
  FormatterEngine(Map<String, List<String>> rules)
      : rules = _validated(rules);

  static Map<String, List<String>> _validated(
    Map<String, List<String>> rules,
  ) {
    for (final entry in rules.entries) {
      if (!entry.value.contains('{file}')) {
        throw ArgumentError(
          'rule formatter "${entry.key}" wajib memuat placeholder {file}',
        );
      }
    }
    return Map.unmodifiable(rules);
  }

  /// Ekstensi (lowercase, berawalan '.') -> argv template dengan `{file}`.
  final Map<String, List<String>> rules;

  /// Timeout per file.
  Duration timeout = const Duration(seconds: 30);

  bool handlesPath(String path) => rules.containsKey(_extensionOf(path));

  /// Jalankan formatter; mengembalikan pesan siap-append (kosong bila
  /// tidak ada rule). Fail-open: error hanya dilaporkan.
  Future<String> formatFile(String absPath) async {
    final argv = rules[_extensionOf(absPath)];
    if (argv == null || argv.isEmpty) return '';
    final resolvedArgv =
        argv.map((a) => a == '{file}' ? absPath : a).toList();
    try {
      final result = await Process.run(resolvedArgv.first,
          resolvedArgv.sublist(1),
          stdoutEncoding: utf8,
          stderrEncoding: utf8).timeout(timeout);
      if (result.exitCode == 0) {
        return 'formatted via ${resolvedArgv.first}';
      }
      final err = (result.stderr as String).trim();
      return 'formatter ${resolvedArgv.first} gagal '
          '(exit ${result.exitCode})${err.isEmpty ? '' : ': ${_clip(err)}'}';
    } catch (e) {
      return 'formatter ${resolvedArgv.first} tidak dijalankan: $e';
    }
  }

  static String _extensionOf(String path) {
    final base = path.split(Platform.pathSeparator).last;
    final dot = base.lastIndexOf('.');
    return dot < 0 ? '' : base.substring(dot).toLowerCase();
  }

  static String _clip(String s) =>
      s.length > 300 ? '${s.substring(0, 300)}…' : s;
}

/// Hook pasca-edit yang menggabungkan formatter (G2) + diagnostics LSP
/// (G1): dipasang pada `write_file`/`patch_file` oleh runtime. Null bila
/// keduanya tidak dikonfigurasi — perilaku lama 100% terjaga.
Future<String?> Function(String absPath)? makeAfterEditHook({
  LspManager? lsp,
  FormatterEngine? formatter,
}) {
  if (lsp == null && formatter == null) return null;
  return (absPath) async {
    final notes = <String>[];
    if (formatter != null && formatter.handlesPath(absPath)) {
      final note = await formatter.formatFile(absPath);
      if (note.isNotEmpty) notes.add(note);
    }
    if (lsp != null && lsp.configForPath(absPath) != null) {
      final handle = await lsp.handleForPath(absPath);
      if (handle != null) {
        try {
          final text = await File(absPath).readAsString();
          final diags = await handle.diagnostics(absPath, text: text);
          if (diags.isNotEmpty) {
            notes.add('lsp diagnostics (${diags.length}):');
            for (final d in diags.take(10)) {
              notes.add('  - $d');
            }
          }
        } catch (_) {
          // best-effort — file mungkin dihapus setelah edit.
        }
      }
    }
    return notes.isEmpty ? null : notes.join('\n');
  };
}
