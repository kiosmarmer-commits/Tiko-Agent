import 'dart:convert';

import 'package:agent_core/agent_core.dart';

import 'stdio_client.dart';

/// Tool agent di atas kapabilitas MCP **prompts** dan **resources** di luar
/// tools (spesifikasi 2025-06-18). Output server tidak tepercaya: selalu
/// dibungkus envelope `untrusted_data` dengan escaper identik [McpProxyTool].
///
/// Loader hanya meregistrasikan tool ini bila (1) nama derived-nya masuk
/// allowlist operator dan (2) probe kapabilitas saat load berhasil — server
/// tanpa kapabilitas tidak pernah mendapatkan tool hantu.
abstract class _McpExtrasToolBase implements Tool {
  _McpExtrasToolBase({
    required this.client,
    required this.serverId,
    this.risk = 'high',
  });

  final McpCapabilityServer client;
  final String serverId;
  final String risk;

  static const JsonEncoder _prettyJson = JsonEncoder.withIndent('  ');

  static String _escapeEnvelope(String text) => text
      .replaceAll('</untrusted_data', '<\\/untrusted_data')
      .replaceAll('<untrusted_data', '<\\untrusted_data');

  ToolSpec _spec(
    String suffix,
    String description,
    Map<String, dynamic> schema,
  ) =>
      ToolSpec(
        name: 'mcp_${serverId}_$suffix',
        description: '[MCP:$serverId] $description',
        inputSchema: schema,
        risk: risk,
        timeoutSec: 45,
      );

  ToolResult _wrap(String suffix, String body) => ToolResult(
        callId: '',
        content: '<untrusted_data source="mcp:$serverId/$suffix">\n'
            '${_escapeEnvelope(body)}\n'
            '</untrusted_data>',
      );

  ToolResult _failure(Object error) => ToolResult(
        callId: '',
        content: 'MCP call failed: $error',
        isError: true,
      );

  ToolResult _unavailable(String capability) => ToolResult(
        callId: '',
        content: 'MCP call failed: server $serverId tidak mengekspos '
            'kapabilitas $capability',
        isError: true,
      );

  static String? _requiredString(
    Map<String, dynamic> args,
    String key, {
    int maxLength = 2048,
  }) {
    final value = args[key];
    if (value is! String || value.isEmpty || value.length > maxLength) {
      return null;
    }
    return value;
  }
}

/// `mcp_<id>_prompts_list`: daftar prompt template yang disediakan server.
class McpPromptsListTool extends _McpExtrasToolBase {
  McpPromptsListTool({
    required super.client,
    required super.serverId,
    super.risk,
  });

  static const Map<String, dynamic> _schema = {
    'type': 'object',
    'properties': <String, dynamic>{},
    'additionalProperties': false,
  };

  @override
  ToolSpec get spec => _spec(
        'prompts_list',
        'Daftar prompt template MCP yang tersedia di server ini '
            '(nama, deskripsi, argumen template).',
        _schema,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    try {
      final prompts = await client.listPromptsSafe();
      if (prompts == null) return _unavailable('prompts');
      final body = _McpExtrasToolBase._prettyJson.convert([
        for (final prompt in prompts)
          {
            'name': prompt.name,
            'description': prompt.description,
            if (prompt.arguments.isNotEmpty) 'arguments': prompt.arguments,
          },
      ]);
      return _wrap('prompts_list', body);
    } catch (error) {
      return _failure(error);
    }
  }
}

/// `mcp_<id>_prompt_get`: ambil isi prompt template dengan argumen opsional.
class McpPromptGetTool extends _McpExtrasToolBase {
  McpPromptGetTool({
    required super.client,
    required super.serverId,
    super.risk,
  });

  static const Map<String, dynamic> _schema = {
    'type': 'object',
    'required': ['name'],
    'properties': {
      'name': {
        'type': 'string',
        'description': 'Nama prompt dari mcp_prompts_list.',
      },
      'arguments': {
        'type': 'object',
        'description': 'Argumen template string -> string (opsional).',
        'additionalProperties': {'type': 'string'},
      },
    },
    'additionalProperties': false,
  };

  @override
  ToolSpec get spec => _spec(
        'prompt_get',
        'Ambil isi prompt template MCP beserta pesan role-nya; argumen '
            'template diisi sebelum dikirim.',
        _schema,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final name = _McpExtrasToolBase._requiredString(args, 'name',
        maxLength: 96);
    if (name == null) {
      return const ToolResult(
        callId: '',
        content: 'MCP call failed: argumen "name" wajib string 1-96 karakter',
        isError: true,
      );
    }
    final rawArguments = args['arguments'];
    final arguments = <String, String>{};
    if (rawArguments != null) {
      if (rawArguments is! Map || rawArguments.length > 32) {
        return const ToolResult(
          callId: '',
          content: 'MCP call failed: argumen "arguments" harus mapping '
              'string -> string (maksimal 32 entri)',
          isError: true,
        );
      }
      for (final entry in rawArguments.entries) {
        if (entry.key is! String || entry.value is! String) {
          return const ToolResult(
            callId: '',
            content: 'MCP call failed: argumen "arguments" harus mapping '
                'string -> string',
            isError: true,
          );
        }
        arguments[entry.key as String] = entry.value as String;
      }
    }
    try {
      final result = await client.getPromptSafe(name, arguments);
      if (result == null) return _unavailable('prompts');
      final buffer = StringBuffer();
      if (result.description.isNotEmpty) {
        buffer.writeln(result.description);
      }
      for (final message in result.messages) {
        buffer.writeln('${message.role}: ${message.text}');
      }
      return _wrap('prompt_get/$name', buffer.toString().trimRight());
    } catch (error) {
      return _failure(error);
    }
  }
}

/// `mcp_<id>_resources_list`: daftar resource yang disediakan server.
class McpResourcesListTool extends _McpExtrasToolBase {
  McpResourcesListTool({
    required super.client,
    required super.serverId,
    super.risk,
  });

  static const Map<String, dynamic> _schema = {
    'type': 'object',
    'properties': <String, dynamic>{},
    'additionalProperties': false,
  };

  @override
  ToolSpec get spec => _spec(
        'resources_list',
        'Daftar resource MCP (URI, nama, deskripsi, mimeType) yang bisa '
            'dibaca dengan tool resource_read.',
        _schema,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    try {
      final resources = await client.listResourcesSafe();
      if (resources == null) return _unavailable('resources');
      final body = _McpExtrasToolBase._prettyJson.convert([
        for (final resource in resources)
          {
            'uri': resource.uri,
            'name': resource.name,
            if (resource.description.isNotEmpty)
              'description': resource.description,
            if (resource.mimeType != null) 'mimeType': resource.mimeType,
          },
      ]);
      return _wrap('resources_list', body);
    } catch (error) {
      return _failure(error);
    }
  }
}

/// `mcp_<id>_resource_read`: baca konten teks sebuah resource.
class McpResourceReadTool extends _McpExtrasToolBase {
  McpResourceReadTool({
    required super.client,
    required super.serverId,
    super.risk,
  });

  static const Map<String, dynamic> _schema = {
    'type': 'object',
    'required': ['uri'],
    'properties': {
      'uri': {
        'type': 'string',
        'description': 'URI resource dari mcp_resources_list.',
      },
    },
    'additionalProperties': false,
  };

  @override
  ToolSpec get spec => _spec(
        'resource_read',
        'Baca konten teks resource MCP berdasarkan URI (kap 100.000 '
            'karakter, konsisten cap output tools/call).',
        _schema,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final uri = _McpExtrasToolBase._requiredString(args, 'uri');
    if (uri == null) {
      return const ToolResult(
        callId: '',
        content: 'MCP call failed: argumen "uri" wajib string 1-2048 karakter',
        isError: true,
      );
    }
    try {
      final result = await client.readResourceSafe(uri);
      if (result == null) return _unavailable('resources');
      final buffer = StringBuffer();
      for (final content in result.contents) {
        if (content.mimeType != null) {
          buffer.writeln('[${content.mimeType}] ${content.uri}');
        } else {
          buffer.writeln(content.uri);
        }
        buffer.writeln(content.text);
      }
      return _wrap('resource_read/$uri', buffer.toString().trimRight());
    } catch (error) {
      return _failure(error);
    }
  }
}
