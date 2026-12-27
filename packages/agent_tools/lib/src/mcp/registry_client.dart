import 'dart:async';
import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' as io;

/// Klien read-only untuk MCP Registry resmi
/// (https://registry.modelcontextprotocol.io) — katalog kanon server MCP
/// publik. Menutup gap audit #1: sebelumnya Tiko hanya bisa konfigurasi
/// server MCP manual, tanpa discovery dari registry.
///
/// Perilaku fail-closed:
/// - Hanya `https` yang diterima untuk base URL (registry resmi).
/// - Redirect ditolak (anti-SSRF): endpoint harus merespons langsung.
/// - Body respons dibatasi (default 1 MiB) dan harus JSON valid.
/// - Tanpa jaringan / registry mati → hasil `ok: false` dengan pesan jujur,
///   tidak pernah melempar exception ke pemanggil.
///
/// Referensi: API registry MCP (spec 2025-09-08 preview, dipakai luas 2026).
class McpRegistryClient {
  McpRegistryClient({
    http.Client? client,
    this.baseUrl = 'https://registry.modelcontextprotocol.io',
    this.timeout = const Duration(seconds: 15),
    this.maxResponseBytes = 1 << 20,
    this.allowInsecureBase = false,
  }) : client = client ?? io.IOClient();

  final http.Client client;

  /// Base URL registry. Selain `https` ditolak di semua method.
  final String baseUrl;
  final Duration timeout;
  final int maxResponseBytes;

  /// Hanya untuk test/lingkungan terkendali: mengizinkan base `http`
  /// (mis. server registry tiruan di loopback). Default false.
  final bool allowInsecureBase;

  Uri _uri(String path, Map<String, String> query) {
    final base = baseUrl.trim();
    if (!base.startsWith('https://') && !(allowInsecureBase && base.startsWith('http://'))) {
      throw const McpRegistryException('base URL registry wajib https');
    }
    final cleaned = base.endsWith('/')
        ? base.substring(0, base.length - 1)
        : base;
    return Uri.parse('$cleaned$path').replace(queryParameters: query);
  }

  Future<McpRegistryResult> _get(Uri uri) async {
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..maxRedirects = 0
      ..headers['accept'] = 'application/json';

    http.Response response;
    try {
      final streamed = await client.send(request).timeout(timeout);
      final bytes = <int>[];
      await for (final chunk in streamed.stream.timeout(timeout)) {
        bytes.addAll(chunk);
        if (bytes.length > maxResponseBytes) {
          return const McpRegistryResult(
            ok: false,
            error: 'respons registry melebihi batas ukuran',
          );
        }
      }
      response = http.Response.bytes(
        bytes,
        streamed.statusCode,
        headers: streamed.headers,
      );
    } on TimeoutException {
      return const McpRegistryResult(
        ok: false,
        error: 'timeout menghubungi MCP registry',
      );
    } catch (e) {
      return McpRegistryResult(ok: false, error: 'request gagal: $e');
    }

    if (response.statusCode >= 300 && response.statusCode < 400) {
      return const McpRegistryResult(
        ok: false,
        error: 'redirect ditolak (SSRF): registry harus merespons langsung',
      );
    }
    if (response.statusCode == 404) {
      return const McpRegistryResult(ok: true, servers: []);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return McpRegistryResult(
        ok: false,
        error: 'HTTP ${response.statusCode} dari registry',
      );
    }
    if (response.bodyBytes.length > maxResponseBytes) {
      return const McpRegistryResult(
        ok: false,
        error: 'respons registry melebihi batas ukuran',
      );
    }

    Map<String, dynamic> decoded;
    try {
      decoded = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      return const McpRegistryResult(
        ok: false,
        error: 'respons registry bukan JSON valid',
      );
    }

    final raw = decoded['servers'];
    final entries = raw is List
        ? raw
        : (decoded['server'] is Map ? [decoded['server']] : const []);
    final servers = <McpRegistryServer>[];
    for (final entry in entries) {
      final parsed = McpRegistryServer.fromEntry(entry);
      if (parsed != null) servers.add(parsed);
    }
    return McpRegistryResult(ok: true, servers: servers);
  }

  /// Cari server di registry berdasarkan kata kunci.
  Future<McpRegistryResult> search(String query, {int limit = 10}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const McpRegistryResult(ok: false, error: 'query wajib diisi');
    }
    final capped = limit < 1 ? 1 : (limit > 25 ? 25 : limit);
    try {
      return await _get(_uri('/v0/servers', {
        'search': trimmed,
        'version': 'latest',
        'limit': '$capped',
      }));
    } on McpRegistryException catch (e) {
      return McpRegistryResult(ok: false, error: e.message);
    }
  }

  /// Ambil detail satu server berdasarkan nama uniknya
  /// (mis. `io.github.user/server-name`).
  Future<McpRegistryResult> get(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.contains('/../') || trimmed.contains('//')) {
      return const McpRegistryResult(ok: false, error: 'nama server tidak valid');
    }
    try {
      return await _get(_uri('/v0/servers/${Uri.encodeComponent(trimmed)}', {
        'version': 'latest',
      }));
    } on McpRegistryException catch (e) {
      return McpRegistryResult(ok: false, error: e.message);
    }
  }
}

class McpRegistryException implements Exception {
  const McpRegistryException(this.message);
  final String message;
}

class McpRegistryServer {
  const McpRegistryServer({
    required this.name,
    required this.description,
    required this.version,
    required this.repositoryUrl,
    required this.packages,
    this.remotes = const [],
  });

  final String name;
  final String description;
  final String version;
  final String repositoryUrl;

  /// Paket instalasi yang dideklarasikan registry
  /// (mis. `[{registryType: npm, identifier: @scope/pkg, version: 1.2.0}]`).
  final List<Map<String, String>> packages;

  /// Endpoint remote yang dideklarasikan registry
  /// (mis. `[{type: http, url: https://...}]`) — untuk server tanpa paket.
  final List<Map<String, String>> remotes;

  /// Toleran terhadap dua bentuk entri API: `{server: {...}}` (registry
  /// resmi) atau objek server langsung.
  static McpRegistryServer? fromEntry(Object? entry) {
    final map = entry is Map
        ? Map<String, dynamic>.from(entry)
        : const <String, dynamic>{};
    final serverRaw = map['server'] is Map ? map['server'] : map;
    if (serverRaw is! Map) return null;
    final server = Map<String, dynamic>.from(serverRaw);
    final name = server['name']?.toString() ?? '';
    if (name.isEmpty) return null;

    final packages = <Map<String, String>>[];
    final rawPackages = server['packages'];
    if (rawPackages is List) {
      for (final pkg in rawPackages) {
        if (pkg is! Map) continue;
        final p = Map<String, dynamic>.from(pkg);
        packages.add({
          'registry_type': p['registryType']?.toString() ?? '',
          'identifier': p['identifier']?.toString() ?? '',
          'version': p['version']?.toString() ?? '',
        });
      }
    }

    final repo = server['repository'];
    String repositoryUrl = '';
    if (repo is Map) {
      repositoryUrl = Map<String, dynamic>.from(repo)['url']?.toString() ?? '';
    } else if (repo is String) {
      repositoryUrl = repo;
    }

    final remotes = <Map<String, String>>[];
    final rawRemotes = server['remotes'];
    if (rawRemotes is List) {
      for (final remote in rawRemotes) {
        if (remote is! Map) continue;
        final r = Map<String, dynamic>.from(remote);
        remotes.add({
          'type': r['type']?.toString() ?? '',
          'url': r['url']?.toString() ?? '',
        });
      }
    }

    return McpRegistryServer(
      name: name,
      description: server['description']?.toString() ?? '',
      version: server['version']?.toString() ?? '',
      repositoryUrl: repositoryUrl,
      packages: packages,
      remotes: remotes,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'description': description,
    'version': version,
    if (repositoryUrl.isNotEmpty) 'repository': repositoryUrl,
    if (packages.isNotEmpty)
      'packages': [for (final p in packages) p],
    if (remotes.isNotEmpty) 'remotes': [for (final r in remotes) r],
  };
}

class McpRegistryResult {
  const McpRegistryResult({required this.ok, this.error, this.servers = const []});

  final bool ok;
  final String? error;
  final List<McpRegistryServer> servers;
}

/// `mcp_registry_search` — pencarian read-only di MCP Registry resmi.
/// Risk `medium` karena cross network boundary; read-only (tanpa eksekusi
/// server, tanpa penulisan config — instalasi tetap lewat config operator).
class McpRegistrySearchTool implements Tool {
  McpRegistrySearchTool({McpRegistryClient? client}) : client = client ?? McpRegistryClient();

  final McpRegistryClient client;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'mcp_registry_search',
    description: 'Cari server MCP di registry resmi '
        '(registry.modelcontextprotocol.io). Argumen: query, limit (1-25, '
        'default 10), name (opsional — ambil detail satu server). Read-only: '
        'hasilnya informasi, bukan instalasi; pemasangan server tetap lewat '
        'config mcp operator.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'query': {'type': 'string', 'description': 'Kata kunci pencarian.'},
        'name': {
          'type': 'string',
          'description': 'Nama unik server (mis. io.github.user/pkg) untuk '
              'mengambil detail satu server.',
        },
        'limit': {
          'type': 'integer',
          'description': 'Maks hasil 1-25 (default 10).',
        },
      },
      'required': ['query'],
    },
    risk: 'medium',
    timeoutSec: 30,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final name = (args['name'] as String?)?.trim() ?? '';
    final query = (args['query'] as String?)?.trim() ?? '';
    if (name.isEmpty && query.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'query atau name wajib diisi',
        isError: true,
      );
    }
    final limit = (args['limit'] as num?)?.toInt() ?? 10;
    final result = name.isNotEmpty
        ? await client.get(name)
        : await client.search(query, limit: limit);

    if (!result.ok) {
      return ToolResult(callId: '', content: 'MCP registry: ${result.error}', isError: true);
    }
    if (result.servers.isEmpty) {
      return const ToolResult(callId: '', content: 'Tidak ada server MCP yang cocok.');
    }
    final payload = {
      'count': result.servers.length,
      'servers': [for (final s in result.servers) s.toJson()],
    };
    return ToolResult(callId: '', content: const JsonEncoder.withIndent('  ').convert(payload));
  }
}

/// `mcp_registry_preview` — "auto-install bertahap" yang jujur: Tiko TIDAK
/// menulis config otomatis. Tool ini mengambil detail satu server dari MCP
/// Registry dan menghasilkan snippet YAML `mcp.servers` siap-tempel yang
/// cocok dengan skema config Tiko (`tiko_config.dart`): id `[a-z][a-z0-9_-]{0,31}`,
/// `allow` wajib non-empty, `risk` minimal medium. Operator yang mereview
/// dan memasang snippet ke `config/agent.yaml` secara manual (fail-closed).
class McpRegistryPreviewTool implements Tool {
  McpRegistryPreviewTool({McpRegistryClient? client})
    : client = client ?? McpRegistryClient();

  final McpRegistryClient client;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'mcp_registry_preview',
    description: 'Ambil detail satu server MCP dari registry resmi dan '
        'hasilkan snippet YAML mcp.servers siap-tempel (stdio npx/uvx untuk '
        'paket npm/pypi, http untuk remote). Wajib argumen allow (allowlist '
        'nama tool, non-empty). Tiko TIDAK menulis config — operator review '
        'dan pasang manual ke config/agent.yaml.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'name': {
          'type': 'string',
          'description': 'Nama unik server di registry (mis. io.github.user/pkg).',
        },
        'allow': {
          'type': 'array',
          'items': {'type': 'string'},
          'description': 'Allowlist nama tool yang diizinkan (wajib non-empty).',
        },
        'risk': {
          'type': 'string',
          'description': 'Label risiko: medium | high (default medium).',
        },
        'enabled': {
          'type': 'boolean',
          'description': 'Server aktif saat dipasang (default true).',
        },
      },
      'required': ['name', 'allow'],
    },
    risk: 'medium',
    timeoutSec: 30,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final name = (args['name'] as String?)?.trim() ?? '';
    if (name.isEmpty) {
      return const ToolResult(callId: '', content: 'name wajib diisi', isError: true);
    }
    final rawAllow = args['allow'];
    final allow = <String>[];
    if (rawAllow is List) {
      for (final item in rawAllow) {
        if (item is! String || item.trim().isEmpty) {
          return const ToolResult(
            callId: '',
            content: 'allow wajib berupa daftar nama tool non-kosong',
            isError: true,
          );
        }
        allow.add(item.trim());
      }
    }
    if (allow.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'allow wajib non-empty — tanpa allowlist, server tidak boleh dipasang',
        isError: true,
      );
    }
    if (allow.length > 128) {
      return const ToolResult(
        callId: '',
        content: 'allow maksimal 128 tool (sesuai skema config Tiko)',
        isError: true,
      );
    }
    final risk = ((args['risk'] as String?)?.trim() ?? 'medium').toLowerCase();
    if (!const {'medium', 'high'}.contains(risk)) {
      return const ToolResult(
        callId: '',
        content: "risk harus 'medium' atau 'high' (sesuai skema config Tiko)",
        isError: true,
      );
    }
    final enabled = args['enabled'] != false;

    final result = await client.get(name);
    if (!result.ok) {
      return ToolResult(callId: '', content: 'MCP registry: ${result.error}', isError: true);
    }
    if (result.servers.isEmpty) {
      return ToolResult(
        callId: '',
        content: 'Server "$name" tidak ditemukan di MCP registry.',
        isError: true,
      );
    }
    final server = result.servers.first;
    final id = _sanitizeId(server.name);
    if (id == null) {
      return ToolResult(
        callId: '',
        content: 'Nama server "${server.name}" tidak bisa disanitasi menjadi '
            'id config Tiko ([a-z][a-z0-9_-]{0,31}) — pilih id manual.',
        isError: true,
      );
    }

    final entry = _buildEntry(server, id);
    if (entry == null) {
      return ToolResult(
        callId: '',
        content: 'Server "${server.name}" tidak mendeklarasikan packages '
            '(npm/pypi) maupun remotes — snippet config tidak bisa dibuat. '
            'Cek repository: ${server.repositoryUrl.isEmpty ? '(tidak ada)' : server.repositoryUrl}',
        isError: true,
      );
    }

    final yaml = _renderYaml(entry, allow, risk, enabled);
    final payload = {
      'registry_name': server.name,
      'description': server.description,
      'version': server.version,
      'config_id': id,
      // Entry config terstruktur (GUI marketplace memakai ini untuk
      // POST /v1/mcp/config — tanpa parsing YAML).
      'entry': entry['__id__'] == null
          ? null
          : {
              'type': entry['type'],
              if (entry['type'] == 'stdio') ...{
                'command': entry['command'],
                'args': [entry['args']],
              } else
                'url': entry['url'],
            },
      'snippet': yaml,
      'catatan': [
        'Review & pasang manual — Tiko tidak menulis config otomatis.',
        'Tempel ke mcp.servers di config/agent.yaml (maks 8 server).',
        'Secret lewat env:VAR (headers/env), bukan nilai mentah.',
        if (entry['type'] == 'stdio')
          'Server stdio dieksekusi lokal (npx/uvx) — pastikan command terpercaya.',
      ],
    };
    return ToolResult(
      callId: '',
      content: const JsonEncoder.withIndent('  ').convert(payload),
    );
  }

  /// Entry config mentah: `type` + `command`/`args` (stdio) atau `url` (http).
  Map<String, String>? _buildEntry(McpRegistryServer server, String id) {
    for (final pkg in server.packages) {
      final registryType = pkg['registry_type']?.toLowerCase() ?? '';
      final identifier = pkg['identifier'] ?? '';
      final version = pkg['version'] ?? '';
      if (identifier.isEmpty) continue;
      if (registryType == 'npm') {
        return {
          '__id__': id,
          'type': 'stdio',
          'command': 'npx',
          'args': version.isEmpty ? identifier : '$identifier@$version',
        };
      }
      if (registryType == 'pypi') {
        return {
          '__id__': id,
          'type': 'stdio',
          'command': 'uvx',
          'args': version.isEmpty ? identifier : '$identifier==$version',
        };
      }
    }
    for (final remote in server.remotes) {
      final url = remote['url'] ?? '';
      if (url.startsWith('https://')) {
        return {'__id__': id, 'type': 'http', 'url': url};
      }
    }
    return null;
  }

  /// Sanitasi nama registry (`io.github.user/pkg`) menjadi id config Tiko:
  /// huruf kecil, digit, `_`, `-`; wajib mulai huruf; maks 32 karakter.
  String? _sanitizeId(String name) {
    final lowered = name.toLowerCase();
    final buffer = StringBuffer();
    for (final rune in lowered.runes) {
      final ch = String.fromCharCode(rune);
      if (RegExp(r'[a-z0-9_-]').hasMatch(ch)) {
        buffer.write(ch);
      } else {
        buffer.write('_');
      }
    }
    var id = buffer.toString();
    id = id.replaceFirst(RegExp(r'^[^a-z]+'), '');
    id = id.replaceAll(RegExp('_+'), '_');
    if (id.length > 32) id = id.substring(0, 32);
    if (id.length < 2) return null;
    return id;
  }

  String _quote(String value) => "'${value.replaceAll("'", "''")}'";

  String _renderYaml(
    Map<String, String> entry,
    List<String> allow,
    String risk,
    bool enabled,
  ) {
    final buffer = StringBuffer('mcp:\n  servers:\n    - id: ${_quote(entry['__id__']!)}\n');
    final lines = <String>[];
    if (entry['type'] == 'stdio') {
      lines.add('      type: stdio');
      lines.add('      command: ${_quote(entry['command']!)}');
      lines.add('      args:');
      lines.add('        - ${_quote('-y')}');
      lines.add('        - ${_quote(entry['args']!)}');
    } else {
      lines.add('      type: http');
      lines.add('      url: ${_quote(entry['url']!)}');
    }
    lines.add('      allow:');
    for (final tool in allow) {
      lines.add('        - ${_quote(tool)}');
    }
    lines.add('      risk: $risk');
    lines.add('      enabled: $enabled');
    buffer.write(lines.join('\n'));
    buffer.write('\n');
    return buffer.toString();
  }
}
