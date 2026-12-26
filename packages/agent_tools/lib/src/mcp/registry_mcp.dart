import 'dart:io';

import 'package:agent_core/agent_core.dart' show Tool;
import 'package:path/path.dart' as p;

import '../registry.dart';
import '../sandbox.dart';
import 'device_code.dart';
import 'extras_tools.dart';
import 'http_client.dart';
import 'http_server_handler.dart';
import 'legacy_sse_client.dart';
import 'mcp_guard.dart';
import 'oauth.dart';
import 'oauth_authcode.dart';
import 'oauth_xaa.dart';
import 'stdio_client.dart';

/// Sinyal internal: konfigurasi MCP ditolak validasi (pesannya jadi status
/// detail). Terpisah dari error transport agar fallback legacy tidak salah
/// memicu.
class _McpConfigInvalid implements Exception {
  const _McpConfigInvalid(this.detail);
  final String detail;

  @override
  String toString() => detail;
}

/// Hasil resolusi konfigurasi transport http: URL + headers tervalidasi +
/// oauth. Dipakai bersama oleh [HttpMcpClient] dan fallback legacy SSE.
class _ResolvedHttpConfig {
  const _ResolvedHttpConfig({
    required this.url,
    required this.headers,
    required this.protocolVersion,
    required this.maxReadRetries,
    required this.oauth,
  });

  final String url;
  final Map<String, String> headers;
  final String protocolVersion;
  final int maxReadRetries;
  final McpOAuthTokenSource? oauth;
}

/// Loads only explicitly allowlisted MCP tools. No configuration means no
/// tools; an empty allowlist is never interpreted as allow-all.
///
/// Two transports are supported (DEC-06):
/// - `stdio`: local child process, sandboxed, private per-server workspace;
/// - `http`: remote Streamable HTTP endpoint (admin-configured URL + header
///   SecretRefs). Remote endpoints are administrator-declared, so the SSRF
/// guard is intentionally not applied here; the tool allowlist and risk
///   floor remain mandatory.
class McpToolLoader {
  McpToolLoader(
    this.registry, {
    required this.sandbox,
    this.answerServerRequests = false,
    this.fingerprintPath,
    this.lazySchemas = false,
    this.allowFlaggedTools = false,
    this.auditLogPath,
  });

  final ToolRegistry registry;
  final SandboxRunner sandbox;

  /// Opt-in (C2): saat aktif, klien HTTP MCP memakai [EnhancedHttpMcpClient]
  /// sehingga request ber-ID yang diinisiasi server dijawab (tools/list,
  /// tools/call, sampling, dsb.) lewat [McpServerRequestHandler] dengan batas
  /// ketat: hanya tool berisiko `low` yang terekspos, plus concurrency,
  /// timeout, dan rate-limit bawaan handler. Default `false`: request server
  /// hanya dicatat (fail-closed).
  final bool answerServerRequests;

  /// Path file persistensi fingerprint tool per server (anti rug-pull).
  /// Null = rug-pull detection nonaktif (perilaku lama).
  final String? fingerprintPath;

  /// Opt-in (MCP-Zero-style): schema penuh proxy tool tidak disuntik ke
  /// prompt — deskripsi ringkas + argumen bebas; server tetap memvalidasi.
  final bool lazySchemas;

  /// Bila true, tool yang terindikasi poisoning oleh screening tetap
  /// dimuat (operator menanggung risiko). Default false = fail-closed.
  final bool allowFlaggedTools;

  /// T4 hardening: path audit log append-only JSONL (pemanggilan tool MCP
  /// dicatat dengan digest argumen). Null = audit hanya ring buffer memori.
  final String? auditLogPath;

  McpAuditLog? _audit;

  ToolRegistry? _cachedServerRequestTools;

  /// Registry terfilter berisi hanya tool berisiko `low` yang boleh
  /// dipanggil oleh server MCP. Dibangun sekali per loader.
  ToolRegistry _serverRequestTools() {
    return _cachedServerRequestTools ??= () {
      final filtered = ToolRegistry();
      for (final spec in registry.specs) {
        if (spec.risk != 'low') continue;
        final tool = registry.get(spec.name);
        if (tool != null) filtered.register(tool);
      }
      return filtered;
    }();
  }
  final List<McpToolServer> _clients = [];
  final Map<String, McpToolServer> _clientsById = {};
  final List<Map<String, dynamic>> _statuses = [];

  /// Klien aktif per server id (status `ready`) — dipakai tooling seperti
  /// `tiko eval mcp` untuk menjalankan harness di atas klien produksi
  /// (oauth, fallback legacy, dan validasi sudah ditangani loader).
  /// Null bila server gagal dimuat, dinonaktifkan, atau belum dimuat.
  McpToolServer? clientById(String id) => _clientsById[id];

  List<Map<String, dynamic>> get statuses => _statuses.map((status) => Map<String, dynamic>.unmodifiable(status)).toList();

  /// Config entry: id, type (stdio|http), command+args (stdio) or
  /// url+headers (http), allow (required non-empty), risk, enabled.
  /// Risk is at least medium because MCP crosses a process/trust boundary.
  Future<int> loadServers(List<Map<String, dynamic>> servers) async {
    var count = 0;
    final seenIds = <String>{};
    for (final cfg in servers.take(8)) {
      final id = cfg['id'];
      final type = cfg['type'] is String ? cfg['type'] as String : 'stdio';
      final rawAllow = cfg['allow'];
      final risk = cfg['risk'] ?? 'high';
      final enabled = cfg['enabled'] ?? true;

      if (enabled is! bool) {
        _statuses.add({'id': '$id', 'status': 'invalid', 'detail': 'enabled must be boolean'});
        continue;
      }
      if (!enabled) {
        _statuses.add({'id': '$id', 'status': 'disabled', 'detail': cfg['disabled_reason'] ?? 'disabled by configuration'});
        continue;
      }
      if (id is! String || !RegExp(r'^[a-z][a-z0-9_-]{0,31}$').hasMatch(id) ||
          !seenIds.add(id)) {
        _statuses.add({'id': '$id', 'status': 'invalid', 'detail': 'server id invalid/duplicate'});
        continue;
      }
      if (rawAllow is! List || rawAllow.isEmpty || rawAllow.length > 128 ||
          rawAllow.any((v) => v is! String || !RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$').hasMatch(v))) {
        _statuses.add({'id': id, 'status': 'disabled', 'detail': 'explicit non-empty allowlist required'});
        continue;
      }
      if (risk is! String || !const {'medium', 'high', 'critical'}.contains(risk)) {
        _statuses.add({'id': id, 'status': 'invalid', 'detail': 'MCP risk must be medium/high/critical'});
        continue;
      }

      final allow = rawAllow.cast<String>().toSet();
      final exposePrompts = cfg['expose_prompts'] ?? true;
      final exposeResources = cfg['expose_resources'] ?? true;
      if (exposePrompts is! bool || exposeResources is! bool) {
        _statuses.add({
          'id': id,
          'status': 'invalid',
          'detail': 'expose_prompts/expose_resources must be booleans',
        });
        continue;
      }
      final McpToolServer? client = type == 'http'
          ? _httpClient(id, cfg)
          : await _stdioClient(id, cfg);
      if (client == null) continue;

      var activeClient = client;
      var transport = type;
      try {
        try {
          await activeClient.start();
        } catch (error) {
          // Fallback transport legacy (spec 2024-11-05): endpoint yang
          // menolak Streamable HTTP dicoba ulang lewat HTTP+SSE terpisah.
          if (type == 'http' &&
              activeClient is HttpMcpClient &&
              HttpMcpClient.isLegacyRequired(error)) {
            final fallback = _legacySseClient(id, cfg);
            if (fallback == null) rethrow;
            try {
              await fallback.start();
            } catch (_) {
              await fallback.close();
              rethrow;
            }
            try {
              await activeClient.close();
            } catch (_) {} // best-effort
            activeClient = fallback;
            transport = 'legacy-sse';
          } else {
            rethrow;
          }
        }
        final tools = await activeClient.listTools();
        var selected = tools.where((tool) => allow.contains(tool.name)).toList();
        if (selected.isEmpty) {
          await client.close();
          _statuses.add({'id': id, 'status': 'empty', 'detail': 'no returned tool matched the allowlist'});
          continue;
        }

        // Screening deskripsi (tool poisoning): tool terindikasi ditahan
        // kecuali operator menyetel allowFlaggedTools.
        final flagged = McpToolGuard.screenAll(selected);
        if (flagged.isNotEmpty && !allowFlaggedTools) {
          selected = selected.where((tool) => !flagged.containsKey(tool.name)).toList();
        }

        // Anti rug-pull: bandingkan fingerprint dengan snapshot sebelumnya.
        var changed = const <String>[];
        final store = fingerprintPath == null ? null : McpFingerprintStore(fingerprintPath!);
        if (store != null) {
          changed = store.changedTools(id, selected);
          if (changed.isNotEmpty) {
            selected = selected.where((tool) => !changed.contains(tool.name)).toList();
          }
        }

        if (selected.isEmpty) {
          await client.close();
          _statuses.add({
            'id': id,
            'status': 'empty',
            'detail': flagged.isNotEmpty || changed.isNotEmpty
                ? 'semua kandidat ditahan (flagged: ${flagged.keys.toList()}, '
                    'berubah: $changed) — tinjau lalu set allowFlaggedTools / '
                    'hapus snapshot fingerprint bila perubahan disetujui'
                : 'no returned tool matched the allowlist',
          });
          continue;
        }
        if (activeClient is StdioMcpClient) {
          activeClient.allowedTools = selected.map((tool) => tool.name).toSet();
        }
        final proxies = selected.map((tool) => McpProxyTool(
          client: activeClient,
          info: tool,
          serverId: id,
          risk: risk,
          lazySchema: lazySchemas,
          auditLog: _audit ??= McpAuditLog(auditLogPath),
        )).toList();
        final extras = await _extrasTools(
          id: id,
          client: activeClient,
          allow: allow,
          risk: risk,
          exposePrompts: exposePrompts,
          exposeResources: exposeResources,
        );
        final registered = [...proxies, ...extras];
        final registeredNames =
            registered.map((tool) => tool.spec.name).toList();
        if (registeredNames.toSet().length != registeredNames.length) {
          await activeClient.close();
          _statuses.add({
            'id': id,
            'status': 'failed',
            'detail': 'MCP server returned duplicate tool names after namespacing',
          });
          continue;
        }
        // Registry registration also preflights the whole batch atomically.
        final collisions =
            registered.where((tool) => registry.get(tool.spec.name) != null).toList();
        if (collisions.isNotEmpty) {
          await activeClient.close();
          _statuses.add({'id': id, 'status': 'failed', 'detail': 'tool name collision'});
          continue;
        }
        registry.registerAll(registered);
        (_audit ??= McpAuditLog(auditLogPath)).append({
          'event': 'tool_registration',
          'server': id,
          'tools': registeredNames,
          if (flagged.isNotEmpty) 'flagged': flagged.keys.toList(),
          if (changed.isNotEmpty) 'fingerprint_changed': changed,
        });
        _clients.add(activeClient);
        _clientsById[id] = activeClient;
        count += registered.length;
        if (store != null) store.commit(id, selected);
        _statuses.add({
          'id': id,
          'status': 'ready',
          'transport': transport,
          'tools': proxies.length,
          if (extras.isNotEmpty) 'extras': extras.length,
          if (flagged.isNotEmpty)
            'screened': flagged.keys.toList(),
          if (changed.isNotEmpty)
            'fingerprint_changed': changed,
        });
      } catch (error) {
        await activeClient.close();
        _statuses.add({'id': id, 'status': 'failed', 'detail': '$error'});
      }
    }
    if (servers.length > 8) {
      _statuses.add({'id': '*', 'status': 'limited', 'detail': 'maximum 8 MCP servers per runtime'});
    }
    return count;
  }

  /// stdio transport: sandboxed local child process with a private
  /// per-server workspace. Never mounts the user's project root or
  /// credential files into an extension process.
  Future<McpToolServer?> _stdioClient(String id, Map<String, dynamic> cfg) async {
    final command = cfg['command'];
    final rawArgs = cfg['args'] ?? const <String>[];
    if (command is! String || command.trim().isEmpty || command.contains('\u0000')) {
      _statuses.add({'id': id, 'status': 'invalid', 'detail': 'command invalid'});
      return null;
    }
    if (rawArgs is! List || rawArgs.length > 32 || rawArgs.any((v) => v is! String || v.length > 2048 || v.contains('\u0000'))) {
      _statuses.add({'id': id, 'status': 'invalid', 'detail': 'args invalid'});
      return null;
    }
    if (sandbox.kind == SandboxKind.none) {
      _statuses.add({'id': id, 'status': 'disabled', 'detail': 'OS sandbox unavailable'});
      return null;
    }
    final rawEnvironment = cfg['environment'] ?? const <String, String>{};
    if (rawEnvironment is! Map || rawEnvironment.entries.any((entry) => entry.key is! String || entry.value is! String)) {
      _statuses.add({'id': id, 'status': 'invalid', 'detail': 'environment must be a string mapping'});
      return null;
    }
    final privateWorkspace = await _privateWorkspace(id);
    if (privateWorkspace == null) {
      _statuses.add({'id': id, 'status': 'disabled', 'detail': 'private MCP workspace is unsafe'});
      return null;
    }
    final serverSandbox = SandboxRunner(
      kind: sandbox.kind,
      dockerImage: sandbox.dockerImage,
      workspacePath: privateWorkspace,
    );
    return StdioMcpClient(
      command: command,
      args: rawArgs.cast<String>(),
      environment: Map<String, String>.from(rawEnvironment),
      sandbox: serverSandbox,
    );
  }

  /// http transport: remote Streamable HTTP endpoint. Requires a validated
  /// http(s) URL; optional headers are pre-resolved SecretRefs.
  McpToolServer? _httpClient(String id, Map<String, dynamic> cfg) {
    final resolved = _resolveHttpConfig(id, cfg);
    if (resolved == null) return null;
    if (cfg['source'] == 'runtime') {
      HttpMcpClient.pinnedUrls.add(resolved.url);
    }
    if (answerServerRequests) {
      return EnhancedHttpMcpClient(
        baseUrl: resolved.url,
        headers: resolved.headers,
        protocolVersion: resolved.protocolVersion,
        maxReadRetries: resolved.maxReadRetries,
        oauth: resolved.oauth,
        toolRegistry: _serverRequestTools(),
      );
    }
    return HttpMcpClient(
      baseUrl: resolved.url,
      headers: resolved.headers,
      protocolVersion: resolved.protocolVersion,
      maxReadRetries: resolved.maxReadRetries,
      oauth: resolved.oauth,
    );
  }

  /// Fallback transport legacy HTTP+SSE (spec 2024-11-05). Memakai resolusi
  /// konfigurasi yang sama dengan [HttpMcpClient] sehingga validasi URL,
  /// headers, dan oauth identik.
  LegacySseMcpClient? _legacySseClient(String id, Map<String, dynamic> cfg) {
    // Klien legacy belum bisa dikunci ke IP: tidak dipakai untuk runtime.
    if (cfg['source'] == 'runtime') return null;
    final resolved = _resolveHttpConfig(id, cfg);
    if (resolved == null) return null;
    return LegacySseMcpClient(
      baseUrl: resolved.url,
      headers: resolved.headers,
      protocolVersion: resolved.protocolVersion,
      oauth: resolved.oauth,
    );
  }

  /// Validasi konfigurasi transport http (URL, headers, protocol_version,
  /// max_read_retries, oauth). Konfigurasi tidak valid -> status 'invalid'
  /// dan null; kegagalan jaringan BUKAN bagian dari metode ini.
  _ResolvedHttpConfig? _resolveHttpConfig(String id, Map<String, dynamic> cfg) {
    final url = cfg['url'];
    if (url is! String || url.trim().isEmpty) {
      _statuses.add({'id': id, 'status': 'invalid', 'detail': 'url required for http MCP server'});
      return null;
    }
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !const {'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        RegExp(r'[\x00-\x20\x7F]').hasMatch(url)) {
      _statuses.add({
        'id': id,
        'status': 'invalid',
        'detail': 'url must be a valid http(s) URL without user-info, fragment, or control characters',
      });
      return null;
    }
    final rawHeaders = cfg['headers'] ?? const <String, String>{};
    const reservedHeaders = {
      'content-type',
      'accept',
      'mcp-session-id',
      'mcp-protocol-version',
    };
    if (rawHeaders is! Map ||
        rawHeaders.length > 32 ||
        rawHeaders.entries.any((entry) {
          if (entry.key is! String || entry.value is! String) return true;
          final key = entry.key as String;
          final value = entry.value as String;
          return !RegExp(r'^[A-Za-z0-9-]{1,64}$').hasMatch(key) ||
              reservedHeaders.contains(key.toLowerCase()) ||
              value.length > 8192 ||
              RegExp(r'[\x00-\x1F\x7F]').hasMatch(value);
        })) {
      _statuses.add({
        'id': id,
        'status': 'invalid',
        'detail': 'headers must be a safe string mapping (max 32 headers)',
      });
      return null;
    }
    final protocolVersion = cfg['protocol_version'] ?? '2025-11-25';
    if (protocolVersion is! String ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(protocolVersion)) {
      _statuses.add({'id': id, 'status': 'invalid', 'detail': 'protocol_version must use YYYY-MM-DD'});
      return null;
    }
    final maxReadRetries = cfg['max_read_retries'] ?? 2;
    if (maxReadRetries is! int || maxReadRetries < 0 || maxReadRetries > 3) {
      _statuses.add({'id': id, 'status': 'invalid', 'detail': 'max_read_retries must be an integer from 0 to 3'});
      return null;
    }
    McpOAuthTokenSource? oauth;
    final rawOauth = cfg['oauth'];
    if (rawOauth != null) {
      if (rawOauth is! Map) {
        _statuses.add({'id': id, 'status': 'invalid', 'detail': 'oauth must be a mapping'});
        return null;
      }
      try {
        oauth = _oauthFromCfg(
          Map<String, dynamic>.from(rawOauth),
          id,
          url,
        );
      } on _McpConfigInvalid catch (error) {
        _statuses.add({'id': id, 'status': 'invalid', 'detail': error.detail});
        return null;
      } catch (error) {
        _statuses.add({'id': id, 'status': 'invalid', 'detail': 'oauth config invalid: $error'});
        return null;
      }
    }
    return _ResolvedHttpConfig(
      url: url,
      headers: Map<String, String>.from(rawHeaders),
      protocolVersion: protocolVersion,
      maxReadRetries: maxReadRetries,
      oauth: oauth,
    );
  }

  /// Membangun sumber token OAuth dari cfg['oauth']. Mendukung tiga grant:
  /// client_credentials, authorization_code (PKCE + DCR), dan device_code
  /// (RFC 8628, host headless). Konfigurasi salah -> [_McpConfigInvalid].
  McpOAuthTokenSource? _oauthFromCfg(
    Map<String, dynamic> rawOauth,
    String id,
    String url,
  ) {
    final grantType = rawOauth['grant_type'] ?? 'client_credentials';
    if (grantType is! String ||
        !const {
          'client_credentials',
          'authorization_code',
          'device_code',
          'id_jag',
        }.contains(grantType)) {
      throw const _McpConfigInvalid(
        'oauth.grant_type must be client_credentials, authorization_code, '
        'device_code, or id_jag',
      );
    }
    final scopes = rawOauth['scopes'] ?? const <String>[];
    if (scopes is! List || scopes.any((s) => s is! String)) {
      throw const _McpConfigInvalid('oauth.scopes must be a list of strings');
    }
    if (grantType == 'client_credentials') {
      final tokenUrl = rawOauth['token_url'];
      final clientId = rawOauth['client_id'];
      final clientSecret = rawOauth['client_secret'];
      if (tokenUrl is! String ||
          clientId is! String ||
          clientSecret is! String) {
        throw const _McpConfigInvalid(
          'oauth (client_credentials) requires token_url, client_id, client_secret (resolved)',
        );
      }
      return McpOAuthClientCredentials(McpOAuthConfig(
        tokenUrl: tokenUrl,
        clientId: clientId,
        clientSecret: clientSecret,
        scopes: scopes.cast<String>(),
      ));
    }
    if (grantType == 'id_jag') {
      // XAA leg-2 (draft-ietf-oauth-cross-app-access): ID-JAG dari IdP
      // enterprise (SecretRef ter-resolve) ditukar di resource AS.
      final tokenUrl = rawOauth['token_url'];
      final clientId = rawOauth['client_id'];
      final idJag = rawOauth['id_jag'];
      if (tokenUrl is! String || tokenUrl.isEmpty) {
        throw const _McpConfigInvalid(
          'oauth (id_jag) requires token_url (resource AS)',
        );
      }
      if (clientId is! String || clientId.isEmpty) {
        throw const _McpConfigInvalid(
          'oauth (id_jag) requires client_id',
        );
      }
      if (idJag is! String) {
        throw const _McpConfigInvalid(
          'oauth (id_jag) requires id_jag (SecretRef resolved string)',
        );
      }
      final clientSecret = rawOauth['client_secret'] ?? '';
      final authMethod = rawOauth['auth_method'] ?? 'none';
      if (clientSecret is! String || authMethod is! String) {
        throw const _McpConfigInvalid(
          'oauth client_secret/auth_method must be strings (resolved)',
        );
      }
      return McpOAuthXaa(McpOAuthXaaConfig(
        tokenUrl: tokenUrl,
        clientId: clientId,
        resource: url,
        idJag: idJag,
        scopes: scopes.cast<String>(),
        authMethod: authMethod,
        clientSecret: clientSecret,
      ));
    }
    if (grantType == 'device_code') {
      // RFC 8628: klien meminta device_code dari device endpoint lalu poll
      // token endpoint sampai operator menyetujui user_code. Secret tetap
      // opsional (confidential client boleh, public client tanpa secret).
      final deviceAuthUrl = rawOauth['device_auth_url'];
      final tokenUrl = rawOauth['token_url'];
      final clientId = rawOauth['client_id'];
      if (deviceAuthUrl is! String || deviceAuthUrl.isEmpty) {
        throw const _McpConfigInvalid(
          'oauth (device_code) requires device_auth_url',
        );
      }
      if (tokenUrl is! String || tokenUrl.isEmpty) {
        throw const _McpConfigInvalid('oauth (device_code) requires token_url');
      }
      if (clientId is! String || clientId.isEmpty) {
        throw const _McpConfigInvalid('oauth (device_code) requires client_id');
      }
      final clientSecret = rawOauth['client_secret'] ?? '';
      if (clientSecret is! String) {
        throw const _McpConfigInvalid(
          'oauth client_secret must be a string (resolved)',
        );
      }
      return McpOAuthDeviceCode(McpOAuthDeviceCodeConfig(
        deviceAuthUrl: deviceAuthUrl,
        tokenUrl: tokenUrl,
        clientId: clientId,
        clientSecret: clientSecret,
        scopes: scopes.cast<String>(),
      ));
    }
    // authorization_code: login browser + PKCE. client_id/secret
    // opsional (public client + DCR). Secret tetap lewat SecretRef.
    final serverUrl = rawOauth['server_url'] ?? url;
    if (serverUrl is! String || serverUrl.isEmpty) {
      throw const _McpConfigInvalid(
        'oauth (authorization_code) requires server_url (default: server url)',
      );
    }
    final clientId = rawOauth['client_id'] ?? '';
    final clientSecret = rawOauth['client_secret'] ?? '';
    if (clientId is! String || clientSecret is! String) {
      throw const _McpConfigInvalid(
        'oauth client_id/client_secret must be strings (resolved)',
      );
    }
    final redirectPort = rawOauth['redirect_port'] ?? 0;
    if (redirectPort is! int || redirectPort < 0 || redirectPort > 65535) {
      throw const _McpConfigInvalid(
        'oauth.redirect_port must be an integer 0-65535',
      );
    }
    final authMethod = rawOauth['auth_method'] ?? 'auto';
    if (authMethod is! String ||
        !const {'auto', 'basic', 'post', 'none'}.contains(authMethod)) {
      throw const _McpConfigInvalid(
        'oauth.auth_method must be auto|basic|post|none',
      );
    }
    final useDiscovery = rawOauth['use_discovery'] ?? true;
    final usePkce = rawOauth['use_pkce'] ?? true;
    if (useDiscovery is! bool || usePkce is! bool) {
      throw const _McpConfigInvalid(
        'oauth.use_discovery / use_pkce must be booleans',
      );
    }
    final tokenStorePath = rawOauth['token_store'];
    if (tokenStorePath != null && tokenStorePath is! String) {
      throw const _McpConfigInvalid(
        'oauth.token_store must be a file path string',
      );
    }
    return McpOAuthAuthorizationCode(
      McpOAuthAuthorizationCodeConfig(
        serverUrl: serverUrl,
        authorizationUrl: rawOauth['authorization_url'] as String?,
        tokenUrl: rawOauth['token_url'] as String?,
        registrationUrl: rawOauth['registration_url'] as String?,
        clientId: clientId,
        clientSecret: clientSecret,
        scopes: scopes.cast<String>(),
        redirectPort: redirectPort,
        authMethod: authMethod,
        useDiscovery: useDiscovery,
        usePkce: usePkce,
        tokenStorePath: tokenStorePath as String?,
      ),
    );
  }

  /// Kapabilitas prompts/resources sebagai tool agent. Fail-closed tiga
  /// lapis: (1) flag expose (default true), (2) nama derived wajib ada di
  /// allowlist operator, (3) probe kapabilitas saat load — null berarti
  /// server tidak mendukung dan tidak ada tool hantu yang teregistrasi.
  Future<List<Tool>> _extrasTools({
    required String id,
    required McpToolServer client,
    required Set<String> allow,
    required String risk,
    required bool exposePrompts,
    required bool exposeResources,
  }) async {
    final extras = <Tool>[];
    final capability =
        client is McpCapabilityServer ? client : null;
    final promptsNameList = 'mcp_${id}_prompts_list';
    final promptsNameGet = 'mcp_${id}_prompt_get';
    final resourcesNameList = 'mcp_${id}_resources_list';
    final resourcesNameRead = 'mcp_${id}_resource_read';
    if (exposePrompts &&
        (allow.contains(promptsNameList) || allow.contains(promptsNameGet))) {
      final promptsAvailable = await capability?.listPromptsSafe() != null;
      if (promptsAvailable) {
        if (allow.contains(promptsNameList)) {
          extras.add(McpPromptsListTool(
            client: capability!,
            serverId: id,
            risk: risk,
          ));
        }
        if (allow.contains(promptsNameGet)) {
          extras.add(McpPromptGetTool(
            client: capability!,
            serverId: id,
            risk: risk,
          ));
        }
      }
    }
    if (exposeResources &&
        (allow.contains(resourcesNameList) ||
            allow.contains(resourcesNameRead))) {
      final resourcesAvailable = await capability?.listResourcesSafe() != null;
      if (resourcesAvailable) {
        if (allow.contains(resourcesNameList)) {
          extras.add(McpResourcesListTool(
            client: capability!,
            serverId: id,
            risk: risk,
          ));
        }
        if (allow.contains(resourcesNameRead)) {
          extras.add(McpResourceReadTool(
            client: capability!,
            serverId: id,
            risk: risk,
          ));
        }
      }
    }
    return extras;
  }


  Future<String?> _privateWorkspace(String id) async {
    try {
      // SandboxRunner normally creates this directory at process launch, but
      // the private MCP workspace is prepared before launch. Create and
      // canonicalize the root here so a fresh workspace does not silently
      // disable every configured server.
      final requestedRoot = Directory(sandbox.workspacePath).absolute;
      await requestedRoot.create(recursive: true);
      final root = await requestedRoot.resolveSymbolicLinks();
      var current = root;
      for (final segment in ['.tiko', 'mcp', id]) {
        current = p.join(current, segment);
        final entityType = FileSystemEntity.typeSync(current, followLinks: false);
        if (entityType == FileSystemEntityType.link || entityType == FileSystemEntityType.file) {
          return null;
        }
        if (entityType == FileSystemEntityType.notFound) {
          await Directory(current).create();
        }
        final resolved = await Directory(current).resolveSymbolicLinks();
        if (resolved != root && !p.isWithin(root, resolved)) return null;
        current = resolved;
      }
      return current;
    } catch (_) {
      return null;
    }
  }

  /// Tutup satu server runtime (docs/56 `mcp_disconnect`): klien ditutup,
  /// status ditandai `disconnected`, dan dipakai bersama
  /// `ToolRegistry.unregisterWhere` untuk mencabut proxy tool `mcp_<id>_*`.
  /// Mengembalikan false bila server tidak aktif/tidak dikenal.
  Future<bool> closeById(String id) async {
    final client = _clientsById.remove(id);
    if (client == null) return false;
    _clients.remove(client);
    _statuses.add({
      'id': id,
      'status': 'disconnected',
      'detail': 'ditutup via mcp_disconnect (runtime)',
    });
    try {
      await client.close();
    } catch (_) {
      // best-effort: klien child process mungkin sudah mati.
    }
    return true;
  }

  Future<void> closeAll() async {
    final clients = List<McpToolServer>.from(_clients);
    _clients.clear();
    _clientsById.clear();
    for (final client in clients) {
      try {
        await client.close();
      } catch (_) {
        // Continue shutting down all child processes.
      }
    }
  }
}
