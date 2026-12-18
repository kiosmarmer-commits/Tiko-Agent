import 'dart:async';

import 'sampling_tools.dart';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

import '../sandbox.dart';
import 'transport.dart';
import 'mcp_guard.dart';

/// Hasil terperinci `tools/call`: teks gabungan + structuredContent (opsional)
/// sesuai spesifikasi MCP 2025-06-18 (structured tool output).
class McpCallResult {
  const McpCallResult({required this.text, this.structured});

  final String text;

  /// Objek `structuredContent` dari server; null bila server tidak
  /// mengembalikan output terstruktur.
  final Map<String, dynamic>? structured;
}

/// Entri `resources/list`: URI + nama + deskripsi + mimeType (sumber tak
/// tepercaya — divalidasi ketat sebelum dipakai).
class McpResourceInfo {
  const McpResourceInfo({
    required this.uri,
    required this.name,
    this.description = '',
    this.mimeType,
  });

  final String uri;
  final String name;
  final String description;
  final String? mimeType;
}

/// Satu konten teks dari `resources/read`.
class McpResourceText {
  const McpResourceText({required this.uri, this.mimeType, required this.text});

  final String uri;
  final String? mimeType;
  final String text;
}

/// Hasil `resources/read`: URI + konten teks termoderasi kap.
class McpResourceReadResult {
  const McpResourceReadResult({required this.uri, required this.contents});

  final String uri;
  final List<McpResourceText> contents;
}

/// Parser bersama respons kapabilitas prompts/resources MCP. Fail-closed:
/// respons tak valid -> FormatException, tidak pernah sebagian dipakai.
/// Dipakai StdioMcpClient dan HttpMcpClient agar validasi identik antar
/// transport.
abstract final class McpCapabilityParser {
  static final RegExp _promptName =
      RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.\-/]{0,95}$');

  /// `prompts/list`: cap 32 entri, nama validasi ketat.
  static List<McpPromptInfo> parsePromptsList(Map<String, dynamic> res) {
    final raw = res['prompts'];
    if (raw is! List || raw.length > 32) {
      throw const FormatException('invalid MCP prompts/list response');
    }
    return raw.map((item) {
      if (item is! Map) throw const FormatException('invalid MCP prompt entry');
      final name = item['name'];
      final description = item['description'];
      if (name is! String || !_promptName.hasMatch(name)) {
        throw const FormatException('invalid MCP prompt name');
      }
      if (description != null && description is! String) {
        throw const FormatException('invalid MCP prompt description');
      }
      final argsRaw = item['arguments'];
      final args = <Map<String, dynamic>>[];
      if (argsRaw != null) {
        if (argsRaw is! List || argsRaw.length > 32) {
          throw const FormatException('invalid MCP prompt arguments');
        }
        for (final arg in argsRaw) {
          if (arg is Map) args.add(Map<String, dynamic>.from(arg));
        }
      }
      final descText = description as String? ?? '';
      return McpPromptInfo(
        name: name,
        description: descText.length > 2000
            ? descText.substring(0, 2000)
            : descText,
        arguments: args,
      );
    }).toList(growable: false);
  }

  /// `prompts/get`: pesan divalidasi (role string, konten teks/JSON-encode)
  /// dan di-cap 64 pesan / 100.000 karakter total.
  static McpPromptResult parsePromptGet(Map<String, dynamic> res) {
    final description = res['description'];
    if (description != null && description is! String) {
      throw const FormatException('invalid MCP prompt description');
    }
    final raw = res['messages'];
    if (raw is! List || raw.length > 64) {
      throw const FormatException('invalid MCP prompts/get response');
    }
    final messages = <McpPromptMessage>[];
    var totalChars = 0;
    for (final item in raw) {
      if (item is! Map) continue;
      final role = item['role'];
      if (role is! String) {
        throw const FormatException('invalid MCP prompt message role');
      }
      final content = item['content'];
      String text;
      if (content is Map && content['type'] == 'text') {
        final t = content['text'];
        if (t is! String) {
          throw const FormatException('invalid MCP prompt text content');
        }
        text = t;
      } else if (content != null) {
        text = jsonEncode(content);
      } else {
        throw const FormatException('invalid MCP prompt message content');
      }
      totalChars += text.length;
      if (totalChars > 100000) {
        throw const FormatException('MCP prompt too large');
      }
      messages.add(McpPromptMessage(role: role, text: text));
    }
    return McpPromptResult(
      description: description is String ? description : '',
      messages: messages,
    );
  }

  static final RegExp _resourceUri =
      RegExp(r'^[A-Za-z][A-Za-z0-9+.\-]{0,63}:');

  /// `resources/list`: cap 64 entri, URI harus punya scheme valid.
  static List<McpResourceInfo> parseResourcesList(Map<String, dynamic> res) {
    final raw = res['resources'];
    if (raw is! List || raw.length > 64) {
      throw const FormatException('invalid MCP resources/list response');
    }
    return raw.map((item) {
      if (item is! Map) {
        throw const FormatException('invalid MCP resource entry');
      }
      final uri = item['uri'];
      final name = item['name'];
      final description = item['description'];
      final mimeType = item['mimeType'];
      if (uri is! String ||
          uri.isEmpty ||
          uri.length > 2048 ||
          !_resourceUri.hasMatch(uri)) {
        throw const FormatException('invalid MCP resource uri');
      }
      if (name is! String || name.isEmpty || name.length > 256) {
        throw const FormatException('invalid MCP resource name');
      }
      if (description != null && description is! String) {
        throw const FormatException('invalid MCP resource description');
      }
      if (mimeType != null &&
          (mimeType is! String ||
              !RegExp(r'^[A-Za-z0-9][A-Za-z0-9!#$&^_.+-]{0,126}/'
                      r'[A-Za-z0-9][A-Za-z0-9!#$&^_.+-]{0,126}$')
                  .hasMatch(mimeType))) {
        throw const FormatException('invalid MCP resource mimeType');
      }
      final descText = description as String? ?? '';
      return McpResourceInfo(
        uri: uri,
        name: name,
        description:
            descText.length > 2000 ? descText.substring(0, 2000) : descText,
        mimeType: mimeType as String?,
      );
    }).toList(growable: false);
  }

  /// `resources/read`: konten teks di-cap 100.000 karakter total (konsisten
  /// cap output tools/call); konten non-teks di-encode JSON.
  static McpResourceReadResult parseResourceRead(
    Map<String, dynamic> res,
    String uri,
  ) {
    final raw = res['contents'];
    if (raw is! List || raw.isEmpty || raw.length > 16) {
      throw const FormatException('invalid MCP resources/read response');
    }
    final contents = <McpResourceText>[];
    var totalChars = 0;
    for (final item in raw) {
      if (item is! Map) {
        throw const FormatException('invalid MCP resource content entry');
      }
      final contentUri = item['uri'];
      if (contentUri is! String ||
          contentUri.isEmpty ||
          contentUri.length > 2048) {
        throw const FormatException('invalid MCP resource content uri');
      }
      final mimeType = item['mimeType'];
      if (mimeType != null && mimeType is! String) {
        throw const FormatException('invalid MCP resource content mimeType');
      }
      String text;
      final textValue = item['text'];
      if (textValue is String) {
        text = textValue;
      } else if (item['blob'] != null) {
        text = jsonEncode({
          'type': 'blob',
          'mimeType': mimeType ?? 'application/octet-stream',
        });
      } else {
        throw const FormatException('invalid MCP resource content body');
      }
      totalChars += text.length;
      if (totalChars > 100000) {
        throw const FormatException('MCP resource too large');
      }
      contents.add(McpResourceText(
        uri: contentUri,
        mimeType: mimeType is String ? mimeType : null,
        text: text,
      ));
    }
    return McpResourceReadResult(uri: uri, contents: contents);
  }
}

/// Entri `prompts/list`: nama + deskripsi + template argumen ( mentah,
/// dibatasi server ). Nama validasi ketat (sumber tak tepercaya).
class McpPromptInfo {
  const McpPromptInfo({
    required this.name,
    required this.description,
    this.arguments = const [],
  });

  final String name;
  final String description;

  /// Daftar argumen mentah dari server (masing-masing dipetakan ke
  /// `Map<String, dynamic>`; entri non-Map dibuang).
  final List<Map<String, dynamic>> arguments;
}

/// Pesan hasil `prompts/get`: role + teks konten (content non-teks
/// di-encode JSON, konsisten pola tools/call).
class McpPromptMessage {
  const McpPromptMessage({required this.role, required this.text});

  final String role;
  final String text;
}

/// Hasil `prompts/get`: deskripsi opsional + pesan termoderasi kap.
class McpPromptResult {
  const McpPromptResult({this.description = '', required this.messages});

  final String description;
  final List<McpPromptMessage> messages;
}

/// Hasil `tools/call` mode task (ekstensi Tasks MCP): hasil call + taskId
/// opsional bila server mengeksekusi asinkron.
class McpTaskCall {
  const McpTaskCall({required this.result, this.taskId});

  final McpCallResult result;

  /// Id task dari respons; null bila server menyelesaikan sinkron.
  final String? taskId;
}

/// Minimal client contract shared by stdio and HTTP MCP clients so the
/// loader and proxy tool can be transport-agnostic.
abstract class McpToolServer {
  Future<void> start();
  Future<List<McpToolInfo>> listTools();
  Future<String> callTool(String name, Map<String, dynamic> arguments);

  /// Versi terperinci [callTool]: teks + structuredContent + notifikasi
  /// progress yang diterima selama pemanggilan. Default memakai [callTool].
  Future<McpCallResult> callToolDetailed(
    String name,
    Map<String, dynamic> arguments,
  ) async =>
      McpCallResult(text: await callTool(name, arguments));

  Future<void> close();
}

/// Kapabilitas opsional di luar tools (prompts/resources). Default-safe:
/// mengembalikan null bila transport tidak mengimplementasikan kapabilitas
/// atau server menolak — loader memakai null sebagai sinyal "tidak terekspos"
/// alih-alih gagal memuat server. Terpisah dari [McpToolServer] agar fake
/// tool server di test tidak wajib menyediakan keempat metode ini.
abstract class McpCapabilityServer implements McpToolServer {
  Future<List<McpPromptInfo>?> listPromptsSafe() async => null;

  Future<McpPromptResult?> getPromptSafe(
    String name,
    Map<String, String> arguments,
  ) async =>
      null;

  Future<List<McpResourceInfo>?> listResourcesSafe() async => null;

  Future<McpResourceReadResult?> readResourceSafe(String uri) async => null;
}

/// MCP JSON-RPC client over stdio. Child processes must run in an OS sandbox;
/// only tests may explicitly opt into unsandboxed fixture processes.
class StdioMcpClient implements McpTransport, McpCapabilityServer {
  StdioMcpClient({
    required this.command,
    this.args = const [],
    this.environment,
    this.workingDirectory,
    this.protocolVersion = '2025-11-25',
    this.preferredModernProtocolVersion = '2026-07-28',
    this.sandbox,
    this.allowUnsandboxedForTesting = false,
    this.maxMessageBytes = 1024 * 1024,
    this.roots = const [],
    this.onElicitation,
    this.onSampling,
  });

  final String command;
  final List<String> args;
  final Map<String, String>? environment;
  final String? workingDirectory;
  /// Protocol version offered during the legacy initialize handshake.
  final String protocolVersion;
  /// Preferred stateless protocol version used by server/discover.
  final String preferredModernProtocolVersion;
  final SandboxRunner? sandbox;
  final bool allowUnsandboxedForTesting;
  final int maxMessageBytes;

  /// MCP roots (spesifikasi 2025-06-18+): daftar root filesystem/URI yang
  /// diekspos ke server. Non-kosong → klien mendeklarasikan capability
  /// `roots` saat initialize dan menjawab `roots/list` dari server.
  final List<McpRoot> roots;

  /// Handler permintaan `elicitation/create` dari server (opsional). Null =
  /// fail-closed: server selalu menerima jawaban `{action: 'decline'}`.
  /// Permintaan server lain dijawab error -32601 (method tidak didukung).
  Future<Map<String, dynamic>> Function(Map<String, dynamic> params)?
      onElicitation;

  /// Handler `sampling/createMessage` dari server (SEP-1577; docs/35 §4).
  /// Null = capability sampling tidak dideklarasikan dan request dari server
  /// dijawab -32601 (fail-closed).
  Future<Map<String, dynamic>> Function(Map<String, dynamic> params)?
      onSampling;

  Process? _proc;
  final _pending = <Object, Completer<Map<String, dynamic>>>{};
  final _progressBuffers = <String, StringBuffer>{};
  final _buf = <int>[];
  int _nextId = 1;
  StreamSubscription<List<int>>? _sub;
  StreamSubscription<List<int>>? _stderrSub;
  bool _started = false;
  bool _closed = false;
  bool _modernProtocol = false;
  bool _negotiated = false;
  Object? _terminalError;
  String? serverName;
  Set<String> allowedTools = const {};

  @override
  Future<void> start() async {
    if (_started) return;
    if (_closed) throw StateError('MCP client is closed');
    if (command.trim().isEmpty || command.contains('\u0000') ||
        args.length > 32 || args.any((arg) => arg.contains('\u0000'))) {
      throw ArgumentError('invalid MCP process command');
    }

    final runner = sandbox;
    if (runner == null || runner.kind == SandboxKind.none) {
      if (!allowUnsandboxedForTesting) {
        throw UnsupportedError('MCP server disabled: OS sandbox unavailable');
      }
      _proc = await Process.start(
        command,
        args,
        workingDirectory: workingDirectory,
        environment: {
          'PATH': '/usr/local/bin:/usr/bin:/bin',
          'LANG': 'C.UTF-8',
          ...?environment,
        },
        includeParentEnvironment: false,
        runInShell: false,
      );
    } else {
      _proc = await runner.startProcess(
        [command, ...args],
        workingDirectory: workingDirectory,
        environment: environment,
      );
    }

    _sub = _proc!.stdout.listen(
      _onData,
      onError: (Object error, StackTrace stack) {
        _terminalError = error;
        _started = false;
        _failPending(error);
      },
      onDone: () {
        if (!_closed) {
          _terminalError = StateError('MCP server stdout closed');
          _started = false;
          _failPending(_terminalError!);
        }
      },
      cancelOnError: true,
    );
    _stderrSub = _proc!.stderr.listen((_) {}, onError: (_) {});
    _started = true;
    unawaited(_proc!.exitCode.then((code) {
      if (!_closed) {
        _terminalError = StateError('MCP server exited with code $code');
        _started = false;
        _failPending(_terminalError!);
      }
    }));

    await _negotiateProtocol();
  }

  /// List tools exposed by the server. Names and schemas are untrusted config
  /// inputs; malformed entries abort loading instead of being partially used.
  @override
  Future<List<McpToolInfo>> listTools() async {
    final res = await request('tools/list');
    final raw = res['tools'];
    if (raw is! List || raw.length > 128) {
      throw const FormatException('invalid MCP tools/list response');
    }
    return raw.map((item) {
      if (item is! Map) throw const FormatException('invalid MCP tool entry');
      final name = item['name'];
      final description = item['description'];
      final schema = item['inputSchema'];
      if (name is! String || !RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$').hasMatch(name)) {
        throw const FormatException('invalid MCP tool name');
      }
      if (description != null && description is! String) {
        throw const FormatException('invalid MCP tool description');
      }
      if (schema != null && schema is! Map) {
        throw const FormatException('invalid MCP input schema');
      }
      final descriptionText = description as String? ?? '';
      final outputSchema = item['outputSchema'];
      if (outputSchema != null && outputSchema is! Map) {
        throw const FormatException('invalid MCP output schema');
      }
      return McpToolInfo(
        name: name,
        description: descriptionText.length > 2000
            ? descriptionText.substring(0, 2000)
            : descriptionText,
        inputSchema: schema is Map ? Map<String, dynamic>.from(schema) : const {
          'type': 'object',
          'properties': <String, dynamic>{},
        },
        outputSchema: outputSchema is Map
            ? Map<String, dynamic>.from(outputSchema)
            : null,
      );
    }).toList(growable: false);
  }

  /// Call only an explicitly allowlisted server tool. Output is untrusted.
  @override
  Future<String> callTool(String name, Map<String, dynamic> arguments) async {
    final detailed = await callToolDetailed(name, arguments);
    return detailed.text;
  }

  /// Versi terperinci: teks + structuredContent + progress yang masuk
  /// selama pemanggilan (progressToken dipasang di `_meta` tools/call).
  @override
  Future<McpCallResult> callToolDetailed(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    if (!allowedTools.contains(name)) {
      throw StateError('MCP tool is not allowlisted: $name');
    }
    final progressToken = 'tiko-progress-$_nextId';
    final progressBuffer = _progressBuffers[progressToken] = StringBuffer();
    Map<String, dynamic> res;
    try {
      res = await request('tools/call', {
        'name': name,
        'arguments': arguments,
        '_meta': {'progressToken': progressToken},
      });
      // Beri kesempatan notifikasi in-flight terbaca sebelum dibaca.
      await Future<void>.delayed(const Duration(milliseconds: 10));
    } finally {
      // Rilis buffer di jalur sukses maupun error — tanpa ini, tiap
      // tools/call yang gagal (timeout, server mati) meninggalkan
      // StringBuffer yang tak pernah dibersihkan (bocor memori).
      _progressBuffers.remove(progressToken);
    }
    final progressText = progressBuffer.toString();
    final structured = res['structuredContent'];
    if (structured != null && structured is! Map) {
      throw const FormatException('invalid MCP structuredContent');
    }
    final content = res['content'];
    if (content == null) {
      return McpCallResult(
        text: jsonEncode(res),
        structured: structured is Map ? Map<String, dynamic>.from(structured) : null,
      );
    }
    if (content is! List || content.length > 128) {
      throw const FormatException('invalid MCP tool result content');
    }
    final texts = <String>[];
    var totalChars = 0;
    for (final item in content) {
      if (item is! Map) continue;
      if (item['type'] == 'text') {
        final text = item['text'];
        if (text is String) {
          totalChars += text.length;
          if (totalChars > 100000) throw const FormatException('MCP output too large');
          texts.add(text);
        }
      } else {
        final encoded = jsonEncode(item);
        totalChars += encoded.length;
        if (totalChars > 100000) throw const FormatException('MCP output too large');
        texts.add(encoded);
      }
    }
    final body = texts.join('\n');
    final progressSuffix =
        (progressText == null || progressText.isEmpty) ? '' : '\n[progress] $progressText';
    if (res['isError'] == true) {
      return McpCallResult(text: 'MCP error: $body$progressSuffix');
    }
    final safeSource = (serverName ?? 'server').replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    final safeBody = body
        .replaceAll('</untrusted_data', '<\\/untrusted_data')
        .replaceAll('<untrusted_data', '<\\untrusted_data');
    return McpCallResult(
      text: '<untrusted_data source="mcp:$safeSource">\n$safeBody\n'
          '</untrusted_data>$progressSuffix',
      structured: structured is Map ? Map<String, dynamic>.from(structured) : null,
    );
  }

  /// Fase 55 — ekstensi Tasks & Prompts (sisi client). Fail-closed:
  /// respons tak valid → FormatException, tidak pernah sebagian dipakai.

  /// `prompts/list`: nama validasi ketat, cap 32 entri (konsisten cap
  /// listTools 128 tapi lebih hemat — prompt jarang banyak).
  Future<List<McpPromptInfo>> listPrompts() async {
    return McpCapabilityParser.parsePromptsList(await request('prompts/list'));
  }

  /// `prompts/get`: ambil template prompt dengan argumen opsional. Pesan
  /// divalidasi dan di-cap oleh parser bersama.
  Future<McpPromptResult> getPrompt(
    String name, {
    Map<String, String>? arguments,
  }) async {
    if (name.isEmpty || name.length > 96) {
      throw ArgumentError('invalid MCP prompt name');
    }
    final res = await request('prompts/get', {
      'name': name,
      if (arguments != null && arguments.isNotEmpty)
        'arguments': arguments,
    });
    return McpCapabilityParser.parsePromptGet(res);
  }

  /// `resources/list`: cap 64 entri, URI harus punya scheme valid.
  Future<List<McpResourceInfo>> listResources() async {
    return McpCapabilityParser.parseResourcesList(
      await request('resources/list'),
    );
  }

  /// `resources/read`: konten teks di-cap oleh parser bersama.
  Future<McpResourceReadResult> readResource(String uri) async {
    if (uri.isEmpty || uri.length > 2048) {
      throw ArgumentError('invalid MCP resource uri');
    }
    return McpCapabilityParser.parseResourceRead(
      await request('resources/read', {'uri': uri}),
      uri,
    );
  }

  @override
  Future<List<McpPromptInfo>?> listPromptsSafe() async {
    try {
      return await listPrompts();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<McpPromptResult?> getPromptSafe(
    String name,
    Map<String, String> arguments,
  ) async {
    try {
      return await getPrompt(name, arguments: arguments);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<McpResourceInfo>?> listResourcesSafe() async {
    try {
      return await listResources();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<McpResourceReadResult?> readResourceSafe(String uri) async {
    try {
      return await readResource(uri);
    } catch (_) {
      return null;
    }
  }

  /// `tools/call` mode task (ekstensi Tasks MCP, spesifikasi 2025-11-25):
  /// kirim params `task` agar server boleh mengeksekusi asinkron; taskId
  /// dibaca dari `task.taskId` / `taskId` / structuredContent. Fail-closed:
  /// field task tak valid → FormatException.
  Future<McpTaskCall> callToolAsTask(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    if (!allowedTools.contains(name)) {
      throw StateError('MCP tool is not allowlisted: $name');
    }
    final res = await request('tools/call', {
      'name': name,
      'arguments': arguments,
      'task': <String, dynamic>{},
    });
    final structured = res['structuredContent'];
    String? taskId;
    final taskRaw = res['task'];
    if (taskRaw != null) {
      if (taskRaw is! Map) {
        throw const FormatException('invalid MCP task field');
      }
      final id = taskRaw['taskId'];
      if (id is String && id.isNotEmpty) taskId = id;
    }
    if (taskId == null && res['taskId'] is String) {
      taskId = res['taskId'] as String;
    }
    if (taskId == null &&
        structured is Map &&
        structured['taskId'] is String) {
      taskId = structured['taskId'] as String;
    }
    final detailed = McpCallResult(
      text: res['content'] == null ? jsonEncode(res) : '',
    );
    if (res['content'] == null) return McpTaskCall(result: detailed, taskId: taskId);
    final text = await _textFromCallResponse(res);
    return McpTaskCall(
      result: McpCallResult(
        text: text,
        structured: structured is Map
            ? Map<String, dynamic>.from(structured)
            : null,
      ),
      taskId: taskId,
    );
  }

  /// `tasks/get`: status task asinkron. Respons divalidasi minimal (map);
  /// isi dipercaya sebagai metadata bebas-konten yang tampil terbungkus.
  Future<Map<String, dynamic>> getTask(String taskId) async {
    if (taskId.isEmpty || taskId.length > 256) {
      throw ArgumentError('invalid MCP task id');
    }
    final res = await request('tasks/get', {'taskId': taskId});
    return Map<String, dynamic>.from(res);
  }

  /// Ekstraksi teks + untrusted-wrap yang sama dengan [callToolDetailed]
  /// (dipakai ulang agar sanitasi konsisten).
  Future<String> _textFromCallResponse(Map<String, dynamic> res) async {
    final content = res['content'];
    if (content is! List || content.length > 128) {
      throw const FormatException('invalid MCP tool result content');
    }
    final texts = <String>[];
    var totalChars = 0;
    for (final item in content) {
      if (item is! Map) continue;
      if (item['type'] == 'text') {
        final text = item['text'];
        if (text is String) {
          totalChars += text.length;
          if (totalChars > 100000) {
            throw const FormatException('MCP output too large');
          }
          texts.add(text);
        }
      } else {
        final encoded = jsonEncode(item);
        totalChars += encoded.length;
        if (totalChars > 100000) {
          throw const FormatException('MCP output too large');
        }
        texts.add(encoded);
      }
    }
    final body = texts.join('\n');
    final safeSource =
        (serverName ?? 'server').replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    final safeBody = body
        .replaceAll('</untrusted_data', '<\\/untrusted_data')
        .replaceAll('<untrusted_data', '<\\untrusted_data');
    return '<untrusted_data source="mcp:$safeSource">\n$safeBody\n'
        '</untrusted_data>';
  }

  @override
  Future<Map<String, dynamic>> request(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    await _ensureStarted();
    return _sendRpc(
      method,
      params,
      includeMeta: _modernProtocol,
      timeout: const Duration(seconds: 30),
    );
  }

  Future<Map<String, dynamic>> _sendRpc(
    String method,
    Map<String, dynamic>? params, {
    required bool includeMeta,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (_pending.length >= 128) {
      throw StateError('too many concurrent MCP requests');
    }
    final id = _nextId++;
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;
    final requestParams = <String, dynamic>{...?params};
    if (includeMeta) {
      // _meta dari pemanggil (mis. progressToken) digabung, bukan ditimpa.
      final callerMeta = requestParams['_meta'];
      requestParams['_meta'] = {
        ..._requestMeta(),
        ...?callerMeta is Map<String, dynamic> ? callerMeta : null,
      };
    }
    final message = <String, dynamic>{
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      if (params != null || includeMeta) 'params': requestParams,
    };
    try {
      _write(message);
    } catch (error) {
      _pending.remove(id);
      if (!completer.isCompleted) completer.completeError(error);
    }
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        throw TimeoutException('MCP request timeout: $method');
      },
    );
  }

  Map<String, dynamic> _requestMeta() => {
    'io.modelcontextprotocol/protocolVersion': preferredModernProtocolVersion,
    'io.modelcontextprotocol/clientInfo': {
      'name': 'tiko',
      'version': '0.1.0',
    },
    'io.modelcontextprotocol/clientCapabilities': <String, dynamic>{},
  };

  Future<void> _negotiateProtocol() async {
    if (_negotiated) return;
    _negotiated = true;
    try {
      final discovered = await _sendRpc(
        'server/discover',
        null,
        includeMeta: true,
        timeout: const Duration(seconds: 4),
      );
      final versions = discovered['supportedVersions'];
      if (versions is! List || versions.any((v) => v is! String)) {
        throw const FormatException('invalid MCP server/discover result');
      }
      if (!versions.contains(preferredModernProtocolVersion)) {
        throw UnsupportedError(
          'MCP server supports ${versions.join(', ')}, but Tiko requires '
          '$preferredModernProtocolVersion for stateless mode.',
        );
      }
      _modernProtocol = true;
      final meta = discovered['_meta'];
      if (meta is Map) {
        final info = meta['io.modelcontextprotocol/serverInfo'];
        if (info is Map && info['name'] is String) {
          serverName = info['name'] as String;
        }
      }
      return;
    } on _McpRpcException catch (error) {
      if (error.code == -32022) {
        final supported = error.data?['supported'];
        if (supported is List && supported.contains(preferredModernProtocolVersion)) {
          _modernProtocol = true;
          return;
        }
        throw UnsupportedError(
          'MCP server rejected $preferredModernProtocolVersion; '
          'supported versions: ${supported is List ? supported.join(', ') : 'not advertised'}.',
        );
      }
      // Per MCP stdio backward compatibility, every other JSON-RPC error
      // identifies a legacy handshake-based server.
    } on TimeoutException {
      // Legacy implementations commonly ignore the pre-initialize probe.
    }

    final init = await _sendRpc('initialize', {
      'protocolVersion': protocolVersion,
      'capabilities': {
        'tools': {},
        if (roots.isNotEmpty)
          'roots': {'listChanged': true},
        if (onSampling != null) 'sampling': {'tools': {}},
      },
      'clientInfo': {'name': 'tiko', 'version': '0.1.0'},
    }, includeMeta: false);
    serverName = (init['serverInfo'] as Map?)?['name'] as String?;
    _modernProtocol = false;
    await notify('notifications/initialized');
  }

  Future<void> _ensureStarted() async {
    if (_terminalError != null) throw StateError('MCP server terminated: $_terminalError');
    if (!_started) await start();
    if (_terminalError != null) throw StateError('MCP server terminated: $_terminalError');
  }

  @override
  Future<void> notify(String method, [Map<String, dynamic>? params]) async {
    await _ensureStarted();
    final notificationParams = <String, dynamic>{...?params};
    if (_modernProtocol) notificationParams['_meta'] = _requestMeta();
    _write({
      'jsonrpc': '2.0',
      'method': method,
      if (params != null || _modernProtocol) 'params': notificationParams,
    });
  }

  /// Notifikasi `notifications/roots/list_changed` — klien memberi tahu
  /// server bahwa daftar root berubah (wajib dipanggil setelah perubahan
  /// bila capability `roots` dideklarasikan).
  Future<void> notifyRootsListChanged() =>
      notify('notifications/roots/list_changed');

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _sub?.cancel();
    await _stderrSub?.cancel();
    final proc = _proc;
    _proc = null;
    if (proc != null) {
      final runner = sandbox;
      if (runner != null && runner.kind != SandboxKind.none) {
        await runner.stopProcess(proc);
      } else {
        proc.kill(ProcessSignal.sigkill);
      }
    }
    _started = false;
    _failPending(StateError('MCP client closed'));
  }

  void _write(Map<String, dynamic> message) {
    final process = _proc;
    if (process == null || _closed) throw StateError('MCP process unavailable');
    final body = utf8.encode(jsonEncode(message));
    if (body.length > maxMessageBytes) throw ArgumentError('MCP request too large');
    // MCP stdio uses one JSON-RPC message per line (UTF-8 JSONL).
    process.stdin.add([...body, 10]);
  }

  void _onData(List<int> chunk) {
    _buf.addAll(chunk);
    while (_buf.isNotEmpty) {
      // Read legacy Content-Length framed responses for compatibility with
      // older non-standard servers, while sending standard JSONL requests.
      if (_looksLikeContentLengthPrefix()) {
        if (_buf.length < 'Content-Length:'.length) return;
        if (!_readContentLengthMessage()) return;
        continue;
      }
      final newline = _buf.indexOf(10);
      if (newline < 0) {
        if (_buf.length > maxMessageBytes) {
          _failPending(const FormatException('MCP JSONL message too large'));
          _killProcess();
        }
        return;
      }
      var end = newline;
      if (end > 0 && _buf[end - 1] == 13) end--;
      final bytes = _buf.sublist(0, end);
      _buf.removeRange(0, newline + 1);
      if (bytes.isEmpty) continue;
      if (bytes.length > maxMessageBytes) {
        _failPending(const FormatException('MCP JSONL message too large'));
        _killProcess();
        return;
      }
      _decodeMessage(bytes);
      if (_terminalError != null) return;
    }
  }

  bool _looksLikeContentLengthPrefix() {
    const prefix = 'Content-Length:';
    final count = _buf.length < prefix.length ? _buf.length : prefix.length;
    for (var i = 0; i < count; i++) {
      final actual = _buf[i] >= 65 && _buf[i] <= 90 ? _buf[i] + 32 : _buf[i];
      final expected = prefix.codeUnitAt(i) >= 65 && prefix.codeUnitAt(i) <= 90
          ? prefix.codeUnitAt(i) + 32
          : prefix.codeUnitAt(i);
      if (actual != expected) return false;
    }
    return true;
  }

  bool _readContentLengthMessage() {
    final headerEnd = _indexOfHeaderEnd(_buf);
    if (headerEnd < 0) {
      if (_buf.length > 8192) {
        _failPending(const FormatException('MCP header too large'));
        _killProcess();
      }
      return false;
    }
    final String header;
    try {
      header = utf8.decode(_buf.sublist(0, headerEnd), allowMalformed: false);
    } catch (error) {
      _failPending(FormatException('MCP response header is not UTF-8: $error'));
      _killProcess();
      return false;
    }
    final lengthHeaders = header.split('\r\n').where((line) =>
        RegExp(r'^Content-Length:\s*\d+\s*$', caseSensitive: false).hasMatch(line.trim())).toList();
    final match = lengthHeaders.length == 1
        ? RegExp(r'^Content-Length:\s*(\d+)\s*$', caseSensitive: false)
            .firstMatch(lengthHeaders.single.trim())
        : null;
    if (match == null) {
      _failPending(const FormatException('MCP response has invalid Content-Length'));
      _killProcess();
      return false;
    }
    final length = int.tryParse(match.group(1)!);
    if (length == null || length < 0 || length > maxMessageBytes) {
      _failPending(const FormatException('MCP response length is invalid'));
      _killProcess();
      return false;
    }
    final bodyStart = headerEnd + 4;
    if (_buf.length < bodyStart + length) return false;
    final bodyBytes = _buf.sublist(bodyStart, bodyStart + length);
    _buf.removeRange(0, bodyStart + length);
    _decodeMessage(bodyBytes);
    return true;
  }

  void _decodeMessage(List<int> bytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bytes, allowMalformed: false));
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('MCP JSON-RPC response must be an object');
      }
      _handleMessage(decoded);
    } catch (error) {
      _terminalError = error;
      _failPending(error);
      _killProcess();
    }
  }

  int _indexOfHeaderEnd(List<int> buffer) {
    for (var i = 0; i + 3 < buffer.length; i++) {
      if (buffer[i] == 13 && buffer[i + 1] == 10 && buffer[i + 2] == 13 && buffer[i + 3] == 10) {
        return i;
      }
    }
    return -1;
  }

  void _handleMessage(Map<String, dynamic> json) {
    final method = json['method'];
    final id = json['id'];
    if (id == null) {
      // Notifikasi server → client: progress dicatat per progressToken;
      // notifikasi lain diabaikan (tidak boleh dibalas).
      if (method == 'notifications/progress') {
        _recordProgress(json['params']);
      }
      return;
    }
    final completer = _pending.remove(id);
    if (completer == null) {
      // Request ber-ID yang bukan balasan → diinisiasi server.
      if (method is String) unawaited(_answerServerRequest(id, method, json['params']));
      return;
    }
    if (completer.isCompleted) return;
    if (json.containsKey('error')) {
      final rawError = json['error'];
      if (rawError is Map) {
        completer.completeError(_McpRpcException(
          code: rawError['code'] is int ? rawError['code'] as int : null,
          message: rawError['message'] is String ? rawError['message'] as String : 'MCP RPC error',
          data: rawError['data'] is Map
              ? Map<String, dynamic>.from(rawError['data'] as Map)
              : null,
        ));
      } else {
        completer.completeError(FormatException('invalid MCP RPC error: $rawError'));
      }
    } else {
      final result = json['result'];
      if (result is Map<String, dynamic>) {
        completer.complete(result);
      } else {
        completer.completeError(const FormatException('invalid MCP result object'));
      }
    }
  }

  /// Notifikasi progress: params {progressToken, progress, total?, message?}.
  void _recordProgress(Object? params) {
    if (params is! Map) return;
    final token = params['progressToken'];
    if (token is! String) return;
    final buffer = _progressBuffers[token];
    if (buffer == null) return;
    if (buffer.length > 2000) return; // cap buffer progress
    final progress = params['progress'];
    final total = params['total'];
    final message = params['message'];
    buffer.writeln(
      '${total is num ? '$progress/$total' : '$progress'}'
      '${message is String && message.isNotEmpty ? ' $message' : ''}',
    );
  }

  /// Jawab request yang diinisiasi server. `elicitation/create` dijawab
  /// sesuai [onElicitation] (null → `{action: 'decline'}`, fail-closed);
  /// method lain dijawab error -32601 agar server tidak menggantung.
  Future<void> _answerServerRequest(
    Object id,
    String method,
    Object? params,
  ) async {
    Map<String, dynamic> response;
    if (method == 'roots/list') {
      response = {
        'jsonrpc': '2.0',
        'id': id,
        'result': {
          'roots': [for (final r in roots) r.toJson()],
        },
      };
    } else if (method == 'sampling/createMessage') {
      Map<String, dynamic>? result;
      String? validationError;
      if (onSampling == null) {
        validationError = 'sampling tidak didukung klien Tiko';
      } else if (params is Map) {
        final pmap = Map<String, dynamic>.from(params);
        final err = SamplingToolsValidation.validate(pmap);
        if (err != null) {
          validationError = err;
        } else {
          try {
            result = await onSampling!(pmap);
          } on Object {
            // best-effort: callback gagal → error JSON-RPC, bukan hang.
            result = null;
            validationError = 'sampling callback gagal';
          }
        }
      } else {
        validationError = 'params sampling harus object';
      }
      response = (result != null && validationError == null)
          ? {
              'jsonrpc': '2.0',
              'id': id,
              'result': result,
            }
          : {
              'jsonrpc': '2.0',
              'id': id,
              'error': {
                'code': validationError != null &&
                        validationError.startsWith('sampling tidak')
                    ? -32601
                    : -32602,
                'message': validationError ?? 'sampling gagal',
              },
            };
    } else if (method == 'elicitation/create') {
      Map<String, dynamic>? result;
      if (onElicitation != null && params is Map) {
        try {
          result = await onElicitation!(Map<String, dynamic>.from(params));
        } on Object {
          result = const {'action': 'decline'}; // best-effort: gagal → decline
        }
      }
      response = {
        'jsonrpc': '2.0',
        'id': id,
        'result': result ?? const {'action': 'decline'},
      };
    } else {
      response = {
        'jsonrpc': '2.0',
        'id': id,
        'error': {
          'code': -32601,
          'message': 'method tidak didukung klien Tiko: $method',
        },
      };
    }
    try {
      _write(response);
    } on Object {
      // best-effort: klien sedang menutup — response tak dapat dikirim
    }
  }

  void _killProcess() {
    final process = _proc;
    if (process == null) return;
    final runner = sandbox;
    if (runner != null && runner.kind != SandboxKind.none) {
      unawaited(runner.stopProcess(process));
    } else {
      process.kill(ProcessSignal.sigkill);
    }
  }

  void _failPending(Object error) {
    for (final completer in _pending.values) {
      if (!completer.isCompleted) completer.completeError(error);
    }
    _pending.clear();
  }
}

class _McpRpcException implements Exception {
  const _McpRpcException({required this.code, required this.message, this.data});

  final int? code;
  final String message;
  final Map<String, dynamic>? data;

  @override
  String toString() => 'MCP RPC error ${code ?? ''}: $message';
}

/// Satu root MCP yang diekspos klien ke server (spesifikasi `roots`).
class McpRoot {
  const McpRoot({required this.uri, this.name});

  /// URI root, mis. `file:///home/user/project`.
  final String uri;

  /// Nama opsional yang dapat ditampilkan server.
  final String? name;

  Map<String, dynamic> toJson() => {
        'uri': uri,
        if (name != null) 'name': name,
      };
}

class McpToolInfo {
  const McpToolInfo({
    required this.name,
    required this.description,
    required this.inputSchema,
    this.outputSchema,
  });
  final String name;
  final String description;
  final Map<String, dynamic> inputSchema;

  /// Output schema terstruktur (spesifikasi 2025-06-18); null bila server
  /// tidak mendeklarasikannya.
  final Map<String, dynamic>? outputSchema;
}

/// Adapter for an allowlisted MCP tool; namespaced per server to avoid clash.
class McpProxyTool implements Tool {
  McpProxyTool({
    required this.client,
    required this.info,
    required this.serverId,
    this.risk = 'high',
    this.lazySchema = false,
    this.auditLog,
  });

  /// Audit log opsional (T4 hardening): setiap pemanggilan dicatat dengan
  /// digest argumen, bukan isi mentah.
  final McpAuditLog? auditLog;

  final McpToolServer client;
  final McpToolInfo info;
  final String serverId;
  final String risk;

  /// Mode lazy (MCP-Zero-style): schema penuh TIDAK disuntik ke prompt;
  /// deskripsi ringkas + argumen bebas diteruskan apa adanya — server
  /// tetap memvalidasi skema penuh dan menolak argumen salah.
  final bool lazySchema;

  static const JsonEncoder _prettyJson = JsonEncoder.withIndent('  ');

  static String _escapeEnvelope(String text) => text
      .replaceAll('</untrusted_data', '<\\/untrusted_data')
      .replaceAll('<untrusted_data', '<\\untrusted_data');

  /// Defense-in-depth: bila impl [McpToolServer] sembarangan sudah membungkus
  /// output dengan envelope sendiri (tanpa menetralkan isi), tag pembuka dan
  /// penutup asli dipertahankan, semua occurrence envelope tambahan di bagian
  /// isi dinetralkan agar tidak bisa memicu penutupan envelope palsu.
  static String _neutralizeInnerForgeries(String content) {
    final nl = content.indexOf('\n');
    final opening = nl < 0 ? '' : content.substring(0, nl + 1);
    final rest = nl < 0 ? content : content.substring(nl + 1);
    final close = rest.lastIndexOf('</untrusted_data>');
    if (close < 0) return '$opening${_escapeEnvelope(rest)}';
    final body = rest.substring(0, close);
    final closing = rest.substring(close);
    return '$opening${_escapeEnvelope(body)}$closing';
  }

  @override
  ToolSpec get spec {
    if (lazySchema) {
      final summary = info.description.trim().split('\n').first;
      return ToolSpec(
        name: 'mcp_${serverId}_${info.name}',
        description: '[MCP:$serverId] $summary '
            '(mode lazy — argumen JSON bebas diteruskan ke server; server '
            'memvalidasi skema penuh)',
        inputSchema: const {
          'type': 'object',
          'additionalProperties': true,
        },
        risk: risk,
        timeoutSec: 45,
      );
    }
    return ToolSpec(
      name: 'mcp_${serverId}_${info.name}',
      description: '[MCP:$serverId] ${info.description}',
      inputSchema: info.inputSchema,
      risk: risk,
      timeoutSec: 45,
    );
  }

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final sw = Stopwatch()..start();
    var ok = false;
    try {
      final result = await client.callToolDetailed(info.name, args);
      var content = result.text;
      if (result.structured != null) {
        content = '$content\n--- structuredContent ---\n'
            '${const JsonEncoder.withIndent('  ').convert(result.structured)}';
      }
      ok = !content.contains('MCP call failed');
      // T4 hardening: keluaran server MCP tidak tepercaya. Transport
      // (StdioMcpClient.callToolDetailed) sudah membungkus + menetralkan
      // forge envelope; proxy menjamin penyelimutan juga untuk impl
      // [McpToolServer] lain (output mentah -> bungkus + escape; output
      // yang sudah ber-envelope tetap dinetralkan bagian isinya), dan
      // structuredContent selalu diselimuti envelope terpisah.
      final mainBody = content.startsWith('<untrusted_data ')
          ? _neutralizeInnerForgeries(content)
          : '<untrusted_data source="mcp:$serverId/${info.name}">\n'
              '${_escapeEnvelope(content)}\n</untrusted_data>';
      final structuredSection = result.structured == null
          ? ''
          : '\n<untrusted_data source="mcp:$serverId/${info.name}#structured">\n'
              '${_escapeEnvelope(_prettyJson.convert(result.structured!))}'
              '\n</untrusted_data>';
      return ToolResult(callId: '', content: '$mainBody$structuredSection');
    } catch (error) {
      return ToolResult(callId: '', content: 'MCP call failed: $error', isError: true);
    } finally {
      sw.stop();
      auditLog?.append({
        'event': 'tool_call',
        'server': serverId,
        'tool': info.name,
        'ok': ok,
        'durationMs': sw.elapsedMilliseconds,
        'argsDigest': McpAuditLog.argsDigest(args),
      });
    }
  }
}
