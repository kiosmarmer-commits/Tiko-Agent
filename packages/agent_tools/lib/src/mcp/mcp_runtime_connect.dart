import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

import '../registry.dart';
import '../sandbox.dart';
import '../ssrf.dart';
import 'registry_mcp.dart';

/// Katalog persisten server MCP yang dihubungkan agent saat runtime
/// (docs/56): daftar config map (skema sama dengan `mcp.servers`) yang
/// di-reconnect otomatis saat `startMcp()` berikutnya (boot/lazy start).
class McpRuntimeCatalog {
  McpRuntimeCatalog(this.path);

  final String path;

  List<Map<String, dynamic>> load() {
    try {
      final raw = jsonDecode(File(path).readAsStringSync());
      if (raw is! List) return const [];
      return [
        for (final item in raw)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    } catch (_) {
      // best-effort: katalog rusak = mulai kosong (fail-open untuk katalog,
      // bukan untuk koneksi — tiap koneksi tetap divalidasi loader).
      return const [];
    }
  }

  void save(List<Map<String, dynamic>> servers) {
    final file = File(path);
    file.parent.createSync(recursive: true);
    // Simpan salinan katalog rusak sebelum ditimpa.
    if (file.existsSync()) {
      try {
        jsonDecode(file.readAsStringSync());
      } on FormatException {
        file.copySync('$path.corrupt');
      }
    }
    final tmp = File('$path.${DateTime.now().microsecondsSinceEpoch}.tmp')
      ..createSync(exclusive: true)
      ..writeAsStringSync(jsonEncode(servers), flush: true);
    tmp.renameSync(path);
  }

  bool remove(String id) {
    final servers = load();
    final kept = servers.where((s) => s['id'] != id).toList();
    if (kept.length == servers.length) return false;
    save(kept);
    return true;
  }

  void add(Map<String, dynamic> cfg) {
    // Copy eksplisit: load() bisa mengembalikan list unmodifiable (const [])
    // saat katalog belum ada.
    final servers = [...load()]..removeWhere((s) => s['id'] == cfg['id']);
    servers.add(cfg);
    save(servers);
  }
}

/// `mcp_connect` (docs/56): biarkan agent menghubungkan server MCP baru
/// SAAT RUNTIME — sebelumnya hanya lewat config + restart. Kontrak
/// keamanan tidak berubah: loader yang sama memvalidasi (allowlist
/// eksplisit wajib, risk floor, screening poisoning, anti rug-pull),
/// koneksi tersimpan di katalog runtime agar reconnect saat startup,
/// dan disconnect mencabut proxy tool dari registry.
class McpConnectTool implements Tool {
  McpConnectTool({
    required this.loader,
    required this.registry,
    required this.catalog,
    required this.sandboxKind,
  });

  final McpToolLoader loader;
  final ToolRegistry registry;
  final McpRuntimeCatalog catalog;
  final SandboxKind sandboxKind;

  static final _idPattern = RegExp(r'^[a-z][a-z0-9_-]{0,31}$');
  static final _toolPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$');

  ToolResult _err(String message) =>
      ToolResult(callId: '', content: message, isError: true);

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'mcp_connect',
        description:
            'Hubungkan/cabut server MCP saat runtime. action=connect '
            '(type=stdio: command+args; type=http: url; allow wajib '
            'daftar nama tool eksplisit — kosong ditolak), action=disconnect '
            '(id), action=list (status semua server MCP). Koneksi tersimpan '
            'dan di-reconnect otomatis saat startup berikutnya.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': ['connect', 'disconnect', 'list'],
            },
            'id': {
              'type': 'string',
              'description': 'Id server: [a-z][a-z0-9_-] maks 32 karakter.',
            },
            'type': {
              'type': 'string',
              'enum': ['stdio', 'http'],
            },
            'command': {
              'type': 'string',
              'description': 'Untuk stdio: executable (dijalankan sandboxed).',
            },
            'args': {
              'type': 'array',
              'items': {'type': 'string'},
            },
            'url': {
              'type': 'string',
              'description': 'Untuk http: endpoint Streamable HTTP.',
            },
            'allow': {
              'type': 'array',
              'items': {'type': 'string'},
              'description':
                  'WAJIB: nama tool server yang diizinkan (allowlist '
                  'eksplisit, bukan allow-all).',
            },
            'risk': {
              'type': 'string',
              'enum': ['medium', 'high', 'critical'],
            },
          },
          'required': ['action'],
        },
        risk: 'high',
        timeoutSec: 120,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = (args['action'] as String?)?.trim() ?? '';
    switch (action) {
      case 'list':
        return ToolResult(
          callId: '',
          content: jsonEncode({
            'loader': loader.statuses,
            'runtime_catalog': catalog.load(),
          }),
        );
      case 'disconnect':
        return _disconnect(args);
      case 'connect':
        return _connect(args);
      default:
        return _err('action harus connect|disconnect|list');
    }
  }

  Future<ToolResult> _connect(Map<String, dynamic> args) async {
    final id = (args['id'] as String?)?.trim() ?? '';
    final type = (args['type'] as String?)?.trim() ?? 'stdio';
    final rawAllow = args['allow'];
    final risk = (args['risk'] as String?)?.trim() ?? 'high';
    if (!_idPattern.hasMatch(id)) {
      return _err('id harus cocok ^[a-z][a-z0-9_-]{0,31}\$');
    }
    if (type != 'stdio' && type != 'http') {
      return _err('type harus stdio atau http');
    }
    if (rawAllow is! List ||
        rawAllow.isEmpty ||
        rawAllow.length > 128 ||
        rawAllow.any((v) => v is! String || !_toolPattern.hasMatch(v))) {
      return _err(
        'allow wajib array 1-128 nama tool eksplisit (fail-closed: '
        'tanpa allowlist tidak ada koneksi)',
      );
    }
    if (!const {'medium', 'high', 'critical'}.contains(risk)) {
      return _err('risk harus medium|high|critical');
    }
    // Bentrok id dengan config/plugin = tolak (sumber config menang).
    final cfgMap = <String, dynamic>{
      'id': id,
      'type': type,
      'allow': rawAllow,
      'risk': risk,
      'enabled': true,
      'source': 'runtime',
    };
    if (type == 'stdio') {
      final command = (args['command'] as String?)?.trim() ?? '';
      final rawArgs = args['args'];
      if (command.isEmpty || command.contains('\u0000')) {
        return _err('stdio memerlukan command (executable)');
      }
      if (sandboxKind == SandboxKind.none) {
        return _err(
          'sandbox OS tidak tersedia — koneksi stdio ditolak (fail-closed)',
        );
      }
      if (rawArgs != null &&
          (rawArgs is! List ||
              rawArgs.length > 32 ||
              rawArgs.any((v) => v is! String))) {
        return _err('args wajib array string maks 32');
      }
      cfgMap['command'] = command;
      cfgMap['args'] = rawArgs ?? const <String>[];
    } else {
      final url = (args['url'] as String?)?.trim() ?? '';
      final uri = Uri.tryParse(url);
      if (uri == null || !uri.isAbsolute || !(uri.scheme == 'https')) {
        return _err(
          'http memerlukan url https:// absolut (http:// ditolak — '
          'koneksi runtime hanya endpoint terenkripsi)',
        );
      }
      final blocked = await SsrfGuard().checkUrl(url);
      if (blocked != null) return _err('url ditolak: $blocked');
      cfgMap['url'] = url;
    }
    final before = loader.statuses.length;
    await loader.loadServers([cfgMap]);
    final statuses = loader.statuses.skip(before).toList();
    final status = statuses.isEmpty
        ? <String, dynamic>{'status': 'unknown'}
        : statuses.last;
    if (status['status'] != 'ready') {
      // Gagal koneksi = tidak persisten; status jujur dikembalikan.
      return ToolResult(
        callId: '',
        content: 'koneksi gagal — server TIDAK disimpan: '
            '${jsonEncode(statuses.isEmpty ? status : statuses)}',
        isError: true,
      );
    }
    catalog.add(cfgMap);
    return ToolResult(
      callId: '',
      content: 'server MCP "$id" terhubung dan tersimpan untuk reconnect '
          'otomatis (${jsonEncode(status)}). Tools terdaftar dengan prefix '
          'mcp_${id}_*.',
    );
  }

  Future<ToolResult> _disconnect(Map<String, dynamic> args) async {
    final id = (args['id'] as String?)?.trim() ?? '';
    if (!_idPattern.hasMatch(id)) {
      return _err('id harus cocok ^[a-z][a-z0-9_-]{0,31}\$');
    }
    final removed = catalog.remove(id)
        ? 'dihapus dari katalog (tidak di-reconnect)'
        : 'tidak ada di katalog runtime';
    final closed = await loader.closeById(id);
    final unregistered = registry.unregisterWhere(
      (name) => name == 'mcp_${id}_prompts_list' ||
          name == 'mcp_${id}_prompt_get' ||
          name == 'mcp_${id}_resources_list' ||
          name == 'mcp_${id}_resource_read' ||
          name.startsWith('mcp_${id}_'),
    );
    if (!closed && unregistered.isEmpty) {
      return ToolResult(
        callId: '',
        content: 'server "$id" tidak aktif ($removed)',
        isError: true,
      );
    }
    return ToolResult(
      callId: '',
      content: 'server "$id" diputus: klien ${closed ? 'ditutup' : 'tidak '
          'aktif'}, ${unregistered.length} tool dicabut '
          '(${unregistered.take(10).join(", ")}${unregistered.length > 10 ? ", ..." : ""}), '
          '$removed.',
    );
  }
}
