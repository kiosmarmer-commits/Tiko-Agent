import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Hasil satu pemanggilan tool di sisi server MCP.
class McpToolResult {
  const McpToolResult({
    required this.text,
    this.isError = false,
    this.structured,
    this.inputRequests,
  });

  final String text;
  final bool isError;

  /// Output terstruktur (spesifikasi MCP 2025-06-18): disertakan di result
  /// sebagai `structuredContent` bila non-null.
  final Map<String, dynamic>? structured;

  /// SEP-2322/SEP-2663: bila non-null, tools/call dijawab
  /// `resultType: "input_required"` + `inputRequests`; klien membalas via
  /// `tasks/update` (task asinkron) atau retry MRTR (request sinkron).
  final Map<String, dynamic>? inputRequests;
}

/// Satu prompt template yang diekspos server MCP (primitive `prompts`).
/// Placeholder `{{key}}` di [template] diganti nilai argumen saat `prompts/get`.
class McpAgentPrompt {
  const McpAgentPrompt({
    required this.name,
    required this.description,
    required this.template,
    this.argumentsSchema = const {},
  });

  final String name;
  final String description;
  final String template;

  /// Skema argumen gaya MCP: {"nama": {"description": "..."}}.
  final Map<String, dynamic> argumentsSchema;

  /// Render template dengan substitusi `{{key}}`; key tak dikenal dibiarkan.
  String render(Map<String, dynamic> args) {
    var out = template;
    args.forEach((key, value) {
      out = out.replaceAll('{{$key}}', value.toString());
    });
    return out;
  }
}

/// Satu tool yang diekspos server MCP ke klien (AI agent lain).
class McpAgentTool {
  const McpAgentTool({
    required this.name,
    required this.description,
    required this.inputSchema,
    required this.handler,
    this.category = '',
  });

  final String name;
  final String description;
  final Map<String, dynamic> inputSchema;
  final Future<McpToolResult> Function(Map<String, dynamic> arguments) handler;

  /// Kategori opsional untuk deferred tool loading (R2): klien bisa meminta
  /// subset via `tools/list {params: {category: "..."}}` alih-alih menerima
  /// semua schema sekaligus. Kosong = tanpa kategori (selalu ikut list penuh).
  final String category;
}

/// Model Context Protocol (MCP) server side — JSON-RPC 2.0 newline-delimited
/// stdio, kebalikan dari MCP client yang sudah ada di `src/mcp/*_client.dart`.
///
/// AI agent lain (Claude Desktop, Hermes, keduanya via klien MCP) menjalankan
/// `tiko mcp` sebagai subprocess dan mengendalikan Tiko sepenuhnya: chat
/// ReAct penuh dengan seluruh tool + gate approval, daftar tool internal,
/// daftar sesi, dan status runtime.
///
/// Method yang didukung:
/// - `initialize` → protocolVersion (echo dari klien bila valid) +
///   capabilities `{tools: {}}` + serverInfo `{name, version}`.
/// - `notifications/initialized`, `notifications/cancelled` → diabaikan
///   (tanpa respons).
/// - `tools/list` → daftar [McpAgentTool].
/// - `tools/call {name, arguments}` → handler tool; kegagalan handler
///   menjadi result `isError: true` (fail-closed, server tetap hidup).
/// - `ping` → result `{}`.
///
/// Log apa pun harus ke stderr — stdout murni untuk framing JSON-RPC.
/// Seperti LineSplitter, tetapi baris di atas [maxBytes] dibuang tanpa ditampung.
Stream<String> boundedLines(
  Stream<List<int>> input, {
  int maxBytes = 4 * 1024 * 1024,
}) {
  final buffer = BytesBuilder();
  var dropping = false;
  void flush(EventSink<String> sink) {
    var line = utf8.decode(buffer.takeBytes(), allowMalformed: true);
    if (line.endsWith('\r')) line = line.substring(0, line.length - 1);
    sink.add(line);
  }

  return input.transform(
    StreamTransformer<List<int>, String>.fromHandlers(
      handleData: (chunk, sink) {
        for (final byte in chunk) {
          if (byte == 0x0A) {
            if (!dropping) flush(sink);
            dropping = false;
          } else if (!dropping) {
            if (buffer.length >= maxBytes) {
              dropping = true;
              buffer.clear();
              sink.add('{terlalu-besar'); // dibalas Parse error
            } else {
              buffer.addByte(byte);
            }
          }
        }
      },
      handleDone: (sink) {
        if (buffer.isNotEmpty) flush(sink);
        sink.close();
      },
    ),
  );
}

class McpAgent {
  McpAgent({
    required this.serverName,
    required this.serverVersion,
    required this.tools,
    this.prompts = const [],
    Stream<String>? input,
    void Function(String line)? output,
    this.onNotification,
  })  : _input = input ??
            // stdin must be line-delimited: utf8.decoder alone emits decoded
            // chunks (possibly several JSON messages at once), so a
            // LineSplitter is required for real stdio pipes.
            boundedLines(stdin),
        _output = output ?? ((line) => stdout.writeln(line));

  static const _defaultProtocolVersion = '2024-11-05';
  static const _supportedProtocolVersions = {
    '2024-11-05',
    '2025-03-26',
    '2025-06-18',
    '2026-07-28',
  };

  final String serverName;
  final String serverVersion;
  final List<McpAgentTool> tools;

  /// Prompt templates yang terekspos via `prompts/list` + `prompts/get`.
  final List<McpAgentPrompt> prompts;
  final Stream<String> _input;
  final void Function(String line) _output;

  /// Hook notifikasi server → client (mis. `notifications/progress`).
  /// Default stdio: notifikasi ditulis langsung ke output. Transport lain
  /// (HTTP) dapat menyuntik hook sendiri.
  void Function(Map<String, dynamic> notification)? onNotification;

  StreamSubscription<String>? _subscription;
  int _inFlight = 0;

  bool get isServing => _subscription != null;

  /// Menangani satu pesan JSON-RPC dan mengembalikan balasan (null untuk
  /// notifikasi). Dipakai transport stdio maupun Streamable HTTP server.
  Future<Map<String, dynamic>?> handleMessage(Map<String, dynamic> message) =>
      _dispatch(message);

  /// Starts serving requests until the input stream closes.
  Future<void> serve() async {
    if (isServing) return;
    final completer = Completer<void>();
    _subscription = _input.listen(
      (line) => _handleLine(line),
      onDone: () => completer.complete(),
      onError: (Object _) => completer.complete(),
    );
    await completer.future;
    _subscription = null;
  }

  Future<void> stop() async {
    await _subscription?.cancel();
    _subscription = null;
  }

  void _handleLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return;
    Map<String, dynamic>? message;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) message = decoded;
    } catch (_) {} // best-effort
    if (message == null) {
      _output(jsonEncode(_error(null, -32700, 'Parse error: JSON tidak valid')));
      return;
    }
    if (message['id'] != null && _inFlight >= 64) {
      _output(jsonEncode(_error(message['id'], -32000, 'Server sibuk')));
      return;
    }
    _inFlight++;
    unawaited(
      _dispatch(message).then((response) {
        if (response != null) _output(jsonEncode(response));
      }).whenComplete(() => _inFlight--),
    );
  }

  Future<Map<String, dynamic>?> _dispatch(Map<String, dynamic> message) async {
    final method = message['method'] as String?;
    final id = message['id'];
    final params = message['params'];
    if (method == null) {
      return _error(id, -32600, 'Invalid Request: method hilang');
    }
    // Notification: tanpa field `id` — tidak boleh dibalas.
    if (id == null) {
      switch (method) {
        case 'notifications/initialized':
        case 'notifications/cancelled':
          return null;
        default:
          return null;
      }
    }
    switch (method) {
      case 'initialize':
        final map = params is Map<String, dynamic> ? params : const {};
        final requested = map['protocolVersion'];
        return {
          'jsonrpc': '2.0',
          'id': id,
          'result': {
            'protocolVersion': requested is String &&
                    _supportedProtocolVersions.contains(requested)
                ? requested
                : _defaultProtocolVersion,
            'capabilities': {
              'tools': {'listChanged': false},
              if (prompts.isNotEmpty) 'prompts': {'listChanged': false},
              'completions': {},
              'logging': {},
            },
            'serverInfo': {
              'name': serverName,
              'version': serverVersion,
            },
          },
        };
      case 'ping':
        return {'jsonrpc': '2.0', 'id': id, 'result': {}};
      case 'tools/list':
        final listResult = _toolsListResult(params);
        if (listResult.containsKey('error')) {
          return {'jsonrpc': '2.0', 'id': id, 'error': listResult['error']};
        }
        return {'jsonrpc': '2.0', 'id': id, 'result': listResult};
      case 'tools/call':
        return {
          'jsonrpc': '2.0',
          'id': id,
          'result': await _callTool(params),
        };
      case 'prompts/list':
        return {
          'jsonrpc': '2.0',
          'id': id,
          'result': {
            'prompts': [
              for (final prompt in prompts)
                {
                  'name': prompt.name,
                  'description': prompt.description,
                  if (prompt.argumentsSchema.isNotEmpty)
                    'arguments': [
                      for (final e in prompt.argumentsSchema.entries)
                        {
                          'name': e.key,
                          ...?e.value is Map
                              ? Map<String, dynamic>.from(e.value as Map)
                              : null,
                        },
                    ],
                },
            ],
          },
        };
      case 'prompts/get':
        return {'jsonrpc': '2.0', 'id': id, ..._promptGet(params)};
      case 'completion/complete': {
        final payload = _completionComplete(params);
        if (payload.containsKey('error')) {
          return {'jsonrpc': '2.0', 'id': id, 'error': payload['error']};
        }
        return {'jsonrpc': '2.0', 'id': id, 'result': payload};
      }
      case 'logging/setLevel': {
        final payload = _loggingSetLevel(params);
        if (payload.containsKey('error')) {
          return {'jsonrpc': '2.0', 'id': id, 'error': payload['error']};
        }
        return {'jsonrpc': '2.0', 'id': id, 'result': payload['result']};
      }
      default:
        return _error(id, -32601, 'Method not found: $method');
    }
  }

  /// Return `result` map, atau map `{'error': {...}}` bila params invalid
  /// (id request dilampirkan pemanggil).
  ///
  /// Deferred tool loading (R2): `tools/list` opsional mendukung pagination
  /// (`cursor` + `limit`) dan filter `category`. Tanpa params, perilaku
  /// default TIDAK berubah (list penuh) agar klien lama tetap kompatibel.
  ///
  /// - `limit` (int > 0, maks [_maxToolsListPage]) → respons menyertakan
  ///   `nextCursor` bila masih ada tool tersisa.
  /// - `cursor` (opaque, hasil [encodeToolsListCursor]) → offset halaman
  ///   berikutnya; cursor tidak valid → error JSON-RPC -32602 (fail-closed).
  /// - `category` (String) → hanya tool dengan kategori persis sama.
  Map<String, dynamic> _toolsListResult(dynamic params) {
    final map = params is Map<String, dynamic> ? params : const {};
    final categoryRaw = map['category'];
    final category = categoryRaw is String ? categoryRaw.trim() : '';
    final selected = category.isEmpty
        ? tools
        : [
            for (final tool in tools)
              if (tool.category == category) tool,
          ];

    final limitRaw = map['limit'];
    final limit = limitRaw is int && limitRaw > 0
        ? limitRaw.clamp(1, _maxToolsListPage)
        : _maxToolsListPage;
    var offset = 0;
    final cursorRaw = map['cursor'];
    if (cursorRaw is String && cursorRaw.isNotEmpty) {
      final decoded = decodeToolsListCursor(cursorRaw);
      if (decoded == null) {
        return _errorToolList(
          'Invalid params: cursor tidak valid '
          '(gunakan nextCursor dari respons sebelumnya)',
        );
      }
      offset = decoded;
      if (offset < 0 || offset > selected.length) {
        return _errorToolList(
          'Invalid params: cursor di luar jangkauan (offset $offset)',
        );
      }
    }

    final pageEnd = (offset + limit).clamp(offset, selected.length);
    final page = selected.sublist(offset, pageEnd);
    final hasMore = pageEnd < selected.length;
    return {
      'tools': [
        for (final tool in page)
          {
            'name': tool.name,
            'description': tool.description,
            'inputSchema': tool.inputSchema,
            if (tool.category.isNotEmpty) 'category': tool.category,
          },
      ],
      if (hasMore) 'nextCursor': encodeToolsListCursor(pageEnd),
    };
  }

  static const _maxToolsListPage = 1000;

  Map<String, dynamic> _errorToolList(String message) =>
      {'error': {'code': -32602, 'message': message}};

  Future<Map<String, dynamic>> _callTool(dynamic params) async {
    final map = params is Map<String, dynamic> ? params : const {};
    final name = map['name'] as String?;
    final tool = name == null ? null : _tool(name);
    if (tool == null) {
      return _toolResult(
        'Tool tidak dikenal: ${name ?? '<kosong>'}. '
        'Gunakan tools/list untuk melihat daftar tool yang tersedia.',
        isError: true,
      );
    }
    final rawArgs = map['arguments'] ?? const {};
    final args = rawArgs is Map<String, dynamic>
        ? rawArgs
        : Map<String, dynamic>.from(rawArgs as Map);
    final meta = map['_meta'];
    final progressToken = meta is Map ? meta['progressToken'] : null;
    if (progressToken is String && progressToken.isNotEmpty) {
      _emitProgress(progressToken, 0, 1, 'eksekusi $name dimulai');
    }
    try {
      final result = await tool.handler(args);
      if (progressToken is String && progressToken.isNotEmpty) {
        _emitProgress(progressToken, 1, 1, 'eksekusi $name selesai');
      }
      return _toolResult(result.text,
          isError: result.isError,
          structured: result.structured,
          inputRequests: result.inputRequests);
    } catch (e) {
      return _toolResult('Tool $name gagal: $e', isError: true);
    }
  }

  void _emitProgress(String token, int progress, int total, String message) {
    final sink = onNotification;
    if (sink == null) return;
    sink({
      'jsonrpc': '2.0',
      'method': 'notifications/progress',
      'params': {
        'progressToken': token,
        'progress': progress,
        'total': total,
        'message': message,
      },
    });
  }

  /// `prompts/get` — render template dengan argumen; error -32602 bila
  /// nama tidak dikenal (fail-closed).
  Map<String, dynamic> _promptGet(dynamic params) {
    final map = params is Map<String, dynamic> ? params : const {};
    final name = map['name'];
    for (final prompt in prompts) {
      if (prompt.name == name) {
        final rawArgs = map['arguments'] ?? const {};
        final args = rawArgs is Map<String, dynamic>
            ? rawArgs
            : Map<String, dynamic>.from(rawArgs as Map);
        return {
          'result': {
            'description': prompt.description,
            'messages': [
              {
                'role': 'user',
                'content': {'type': 'text', 'text': prompt.render(args)},
              },
            ],
          },
        };
      }
    }
    return _error(null, -32602, 'Invalid params: prompt tidak dikenal: $name');
  }

  McpAgentTool? _tool(String name) {
    for (final tool in tools) {
      if (tool.name == name) return tool;
    }
    return null;
  }

  Map<String, dynamic> _toolResult(
    String text, {
    required bool isError,
    Map<String, dynamic>? structured,
    Map<String, dynamic>? inputRequests,
  }) =>
      {
        if (inputRequests != null) ...{
          'resultType': 'input_required',
          'inputRequests': inputRequests,
        },
        'content': [
          {'type': 'text', 'text': text},
        ],
        'isError': isError,
        if (structured != null) 'structuredContent': structured,
      };

  /// Level logging yang sah (spec MCP — logging capability).
  static const _logLevels = {
    'debug', 'info', 'notice', 'warning', 'error', 'critical', 'alert',
    'emergency',
  };
  String _currentLogLevel = 'info';

  /// Level logging aktif (terakhir diset client; default `info`).
  String get logLevel => _currentLogLevel;

  /// `logging/setLevel` (docs/35 §4): client set level logging minimum.
  /// Level divalidasi fail-closed; level tersimpan untuk kepatuhan status
  /// (server ini tidak memancarkan notifications/message — di luar scope).
  Map<String, dynamic> _loggingSetLevel(dynamic params) {
    final map = params is Map<String, dynamic> ? params : const {};
    final level = map['level']?.toString();
    if (level == null || !_logLevels.contains(level)) {
      return {
        'error': {
          'code': -32602,
          'message':
              'Invalid params: level harus salah satu dari $_logLevels',
        },
      };
    }
    _currentLogLevel = level;
    return {'result': <String, dynamic>{}};
  }

  /// `completion/complete` (docs/35 §4): pelengkapan argumen deterministik
  /// tanpa LLM — untuk ref tool/prompt, kandidat = nama; untuk argumen tool
  /// dengan schema `enum`, kandidat = nilai enum. Prefix case-insensitive,
  /// maks 100 nilai (spec), `hasMore` jujur.
  Map<String, dynamic> _completionComplete(dynamic params) {
    final map = params is Map<String, dynamic> ? params : const {};
    final ref = map['ref'];
    final argument = map['argument'];
    if (ref is! Map<String, dynamic> || argument is! Map<String, dynamic>) {
      return {
        'error': {
          'code': -32602,
          'message': 'Invalid params: ref dan argument (object) wajib diisi',
        },
      };
    }
    final refType = ref['type']?.toString();
    final refName = ref['name']?.toString() ?? '';
    final prefix = (argument['value']?.toString() ?? '').toLowerCase();

    final candidates = <String>[];
    if (refType == 'ref/tool') {
      final tool = tools.where((t) => t.name == refName).toList();
      if (tool.isEmpty) {
        return {
          'error': {'code': -32602, 'message': 'Invalid params: tool tidak dikenal'},
        };
      }
      final schema = tool.first.inputSchema;
      final argName = argument['name']?.toString() ?? '';
      final props = schema['properties'];
      final prop = props is Map<String, dynamic> ? props[argName] : null;
      if (prop['enum'] is List) {
        candidates.addAll(
            [for (final v in prop['enum'] as List) v.toString()]);
      }
    } else if (refType == 'ref/prompt') {
      final prompt = prompts.where((p) => p.name == refName).toList();
      if (prompt.isEmpty) {
        return {
          'error': {
            'code': -32602,
            'message': 'Invalid params: prompt tidak dikenal',
          },
        };
      }
      final argsSchema = prompt.first.argumentsSchema;
      final argName = argument['name']?.toString() ?? '';
      final schema = argsSchema[argName];
      if (schema is Map && schema['enum'] is List) {
        candidates
            .addAll([for (final v in schema['enum'] as List) v.toString()]);
      }
    } else {
      return {
        'error': {
          'code': -32602,
          'message': 'Invalid params: ref.type harus ref/tool atau ref/prompt',
        },
      };
    }
    final values = [
      for (final c in candidates)
        if (prefix.isEmpty || c.toLowerCase().startsWith(prefix)) c,
    ];
    const cap = 100;
    final hasMore = values.length > cap;
    return {
      'completion': {
        'values': values.take(cap).toList(),
        'hasMore': hasMore,
        'total': values.length,
      },
    };
  }

  Map<String, dynamic> _error(dynamic id, int code, String message) => {
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': code, 'message': message},
      };
}

/// Cursor opaque pagination `tools/list`: offset halaman dikodekan base64
/// ber-prefix versi agar klien memperlakukannya sebagai token gelap.
/// Return null bila payload tidak valid (fail-closed).
int? decodeToolsListCursor(String cursor) {
  try {
    final raw = utf8.decode(base64.decode(cursor));
    if (!raw.startsWith(_toolsListCursorPrefix)) return null;
    return int.tryParse(raw.substring(_toolsListCursorPrefix.length));
  } catch (_) {
    return null;
  }
}

String encodeToolsListCursor(int offset) =>
    base64.encode(utf8.encode('$_toolsListCursorPrefix$offset'));

const _toolsListCursorPrefix = 'v1:';
