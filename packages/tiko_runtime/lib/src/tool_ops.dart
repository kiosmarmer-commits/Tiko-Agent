part of 'tiko_runtime.dart';

/// Administrasi & orkestrasi tool (fase 5 strangler): CRUD aturan tool
/// hook (GUI-PH), katalog + toggle enable/disable tool (GUI-P1), dan
/// start child process MCP — dipisah dari TikoRuntime tanpa perilaku
/// baru. Host wiring (agentd) memanggil via `rt.toolOps.*`; TikoRuntime
/// tetap satu-satunya composition root.
class ToolOps {
  ToolOps(this._rt);

  final TikoRuntime _rt;

  /// Snapshot aturan tool hook untuk REST/GUI (GUI-PH). Sumber kebenaran
  /// rules = executor bersama bila sudah dibuat; fallback _rt.config.
  Map<String, dynamic> toolHookSnapshot() {
    final rules = _rt.toolHookExecutor?.rules ?? _rt.config.toolHooks;
    return {
      'rules': <Map<String, dynamic>>[for (final r in rules) r.toJson()],
      'live': _rt.toolHookExecutor != null,
    };
  }

  /// Persist daftar aturan tool hook ke config `tool_hooks:` via
  /// [ConfigStore] — pola sama dengan `_hookPersist`.
  Future<String?> _toolHookPersist(List<ToolHookRuleConfig> rules) async {
    final configPath = _rt.configFilePath;
    if (configPath == null) return null;
    final file = File(configPath);
    if (!file.existsSync()) {
      return 'config tidak ditemukan: $configPath (aturan hanya berlaku live)';
    }
    final store = ConfigStore(
      configPath: configPath,
      revisionsDir: p.join(_rt.dataDir, 'config_revisions'),
    );
    final (:revision, :issues) = await store.replaceKey(
      'tool_hooks',
      [for (final r in rules) r.toJson()],
      actor: 'gui',
      note: 'tool hooks CRUD melalui API/GUI (${rules.length} aturan)',
    );
    final fatal = issues.where((i) => i.fatal).toList();
    if (fatal.isNotEmpty) {
      return fatal.map((i) => '${i.path}: ${i.message}').join('; ');
    }
    return null;
  }

  Future<void> _toolHookApply(List<ToolHookRuleConfig> rules) async {
    final persistError = await _toolHookPersist(rules);
    if (persistError != null) {
      throw StateError(persistError);
    }
    _rt.toolHookExecutor?.updateRules(rules);
  }

  /// POST /v1/tool-hooks: tambah aturan tool hook (GUI-PH). Aturan baru
  /// berlaku live dan dipersist ke config `tool_hooks:`.
  Future<Map<String, dynamic>> toolHookAddRule(
    Map<String, dynamic> body,
  ) async {
    final errors = ToolHookRuleConfig.validateJson(body);
    if (errors.isNotEmpty) {
      throw ArgumentError(errors.join('; '));
    }
    final rules = List<ToolHookRuleConfig>.of(
      _rt.toolHookExecutor?.rules ?? _rt.config.toolHooks,
    );
    final rule = ToolHookRuleConfig.fromJson(body);
    rules.add(rule);
    await _toolHookApply(rules);
    _rt.events.emit('tool_hook.updated', {'action': 'add', 'tool': rule.tool});
    return toolHookSnapshot();
  }

  /// PATCH `/v1/tool-hooks/{n}`: ganti aturan pada indeks.
  Future<Map<String, dynamic>> toolHookUpdateRule(
    int index,
    Map<String, dynamic> body,
  ) async {
    final errors = ToolHookRuleConfig.validateJson(body);
    if (errors.isNotEmpty) {
      throw ArgumentError(errors.join('; '));
    }
    final rules = List<ToolHookRuleConfig>.of(
      _rt.toolHookExecutor?.rules ?? _rt.config.toolHooks,
    );
    if (index < 0 || index >= rules.length) {
      throw RangeError.index(index, rules, 'index');
    }
    final rule = ToolHookRuleConfig.fromJson(body);
    rules[index] = rule;
    await _toolHookApply(rules);
    _rt.events.emit('tool_hook.updated', {'action': 'update', 'index': index});
    return toolHookSnapshot();
  }

  /// DELETE `/v1/tool-hooks/{n}`: hapus aturan pada indeks.
  Future<Map<String, dynamic>> toolHookRemoveRule(int index) async {
    final rules = List<ToolHookRuleConfig>.of(
      _rt.toolHookExecutor?.rules ?? _rt.config.toolHooks,
    );
    if (index < 0 || index >= rules.length) {
      throw RangeError.index(index, rules, 'index');
    }
    rules.removeAt(index);
    await _toolHookApply(rules);
    _rt.events.emit('tool_hook.updated', {'action': 'remove', 'index': index});
    return toolHookSnapshot();
  }
  /// Katalog tool terdaftar di registry host (GUI-P1-06): name/description/
  /// risk/timeout — paritas `/tools` — plus status disabled (GUI-P1 toggle).
  /// Tool disabled disembunyikan dari daftar aktif dan dilaporkan terpisah
  /// agar toggle GUI bisa menampilkannya kembali.
  List<Map<String, dynamic>> toolCatalog() {
    final disabled = _rt.registry.disabledNames;
    final items = <Map<String, dynamic>>[
      for (final spec in _rt.registry.specs)
        {
          'name': spec.name,
          'description': spec.description,
          'risk': spec.risk,
          'timeout_sec': spec.timeoutSec,
          'parallel_safe': spec.parallelSafe,
          'disabled': false,
        },
      for (final name in disabled)
        if (_rt.registry.get(name) != null)
          {
            'name': name,
            'description': _rt.registry.get(name)!.spec.description,
            'risk': _rt.registry.get(name)!.spec.risk,
            'timeout_sec': _rt.registry.get(name)!.spec.timeoutSec,
            'parallel_safe': _rt.registry.get(name)!.spec.parallelSafe,
            'disabled': true,
          },
    ];
    items.sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));
    return items;
  }

  /// Toggle enable/disable satu tool (GUI-P1): berlaku langsung (hot) di
  /// registry dan dipersist ke `tools.disabled` di config via ConfigStore.
  Future<Map<String, dynamic>> setToolDisabled(
    String name,
    bool disabled,
  ) async {
    final clean = name.trim();
    if (_rt.registry.get(clean) == null) {
      throw StateError("tool '$clean' tidak terdaftar di registry");
    }
    if (disabled) {
      _rt.registry.disableTool(clean);
    } else {
      _rt.registry.enableTool(clean);
    }
    final configPath = _rt.configFilePath;
    if (configPath == null) {
      return {
        'ok': true,
        'tool': clean,
        'disabled': disabled,
        'persisted': false,
        'restart_required': false,
        'note': 'Runtime tanpa file config — toggle hanya berlaku live.',
      };
    }
    final store = ConfigStore(
      configPath: configPath,
      revisionsDir: p.join(_rt.dataDir, 'config_revisions'),
    );
    final names = _rt.registry.disabledNames.toList()..sort();
    final (:revision, :issues) = await store.replacePath(
      'tools.disabled',
      names,
      actor: 'gui',
      note: '${disabled ? 'disable' : 'enable'} tool $clean',
    );
    final fatal = issues.where((i) => i.fatal).toList();
    if (fatal.isNotEmpty) {
      // Rollback live toggle agar state = config tersimpan.
      _rt.registry.setDisabledTools(names);
      throw StateError('config hasil perubahan tidak valid: $fatal');
    }
    return {
      'ok': true,
      'tool': clean,
      'disabled': disabled,
      'persisted': true,
      'revision': revision,
      'restart_required': false,
    };
  }
  /// Start configured MCP child processes after the daemon owns its instance
  /// lock. Creating a runtime/CLI client never launches extension processes.
  Future<int> startMcp() async {
    if (_rt._closed) throw StateError('runtime is closed');
    if (_rt._mcpStarted) return 0;
    _rt._mcpStarted = true;
    final servers = <Map<String, dynamic>>[];
    for (final server in _rt.config.mcpServers) {
      final resolvedEnvironment = <String, String>{};
      var missingSecret = false;
      for (final entry in server.environmentRefs.entries) {
        final value = TikoConfig.resolveSecretRef(entry.value, env: _rt.mcpEnvironment);
        if (value == null) {
          missingSecret = true;
        } else {
          resolvedEnvironment[entry.key] = value;
        }
      }
      final resolvedHeaders = <String, String>{};
      for (final entry in server.headerRefs.entries) {
        final value = TikoConfig.resolveSecretRef(entry.value, env: _rt.mcpEnvironment);
        if (value == null) {
          missingSecret = true;
        } else {
          resolvedHeaders[entry.key] = value;
        }
      }
      Map<String, dynamic>? resolvedOauth;
      if (server.hasOauth &&
          server.oauthGrantType == 'device_code') {
        // RFC 8628: device_auth_url + token_url + client_id wajib; secret
        // opsional (public client). Polling ditangani McpOAuthDeviceCode.
        String? resolvedSecret;
        if (server.oauthClientSecretRef != null) {
          resolvedSecret = TikoConfig.resolveSecretRef(
            server.oauthClientSecretRef!,
            env: _rt.mcpEnvironment,
          );
          if (resolvedSecret == null) missingSecret = true;
        }
        final deviceAuthUrl = server.oauthDeviceAuthUrl;
        final tokenUrl = server.oauthTokenUrl;
        final clientId = server.oauthClientId;
        if (deviceAuthUrl == null ||
            tokenUrl == null ||
            clientId == null) {
          missingSecret = true;
        } else {
          resolvedOauth = {
            'grant_type': 'device_code',
            'device_auth_url': deviceAuthUrl,
            'token_url': tokenUrl,
            'client_id': clientId,
            if (resolvedSecret != null) 'client_secret': resolvedSecret,
            if (server.oauthScopes.isNotEmpty) 'scopes': server.oauthScopes,
          };
        }
      } else if (server.hasOauth &&
          server.oauthGrantType == 'authorization_code') {
        // Public client + DCR: secret opsional; bila diisi wajib resolvable.
        String? resolvedSecret;
        if (server.oauthClientSecretRef != null) {
          resolvedSecret = TikoConfig.resolveSecretRef(
            server.oauthClientSecretRef!,
            env: _rt.mcpEnvironment,
          );
          if (resolvedSecret == null) missingSecret = true;
        }
        final serverUrl = server.oauthServerUrl ?? server.url ?? '';
        if (serverUrl.isEmpty) {
          missingSecret = true;
        } else {
          resolvedOauth = {
            'grant_type': 'authorization_code',
            'server_url': serverUrl,
            if (server.oauthAuthorizationUrl != null)
              'authorization_url': server.oauthAuthorizationUrl,
            if (server.oauthTokenUrl != null)
              'token_url': server.oauthTokenUrl,
            if (server.oauthRegistrationUrl != null)
              'registration_url': server.oauthRegistrationUrl,
            'client_id': server.oauthClientId ?? '',
            if (resolvedSecret != null) 'client_secret': resolvedSecret,
            if (server.oauthScopes.isNotEmpty) 'scopes': server.oauthScopes,
            'redirect_port': server.oauthRedirectPort,
            'auth_method': server.oauthAuthMethod,
            'use_discovery': server.oauthUseDiscovery,
            'use_pkce': server.oauthUsePkce,
            'token_store': server.oauthTokenStore ??
                p.join(_rt.dataDir, 'mcp_oauth_${server.id}.json'),
          };
        }
      } else if (server.hasOauth) {
        final secret = TikoConfig.resolveSecretRef(
          server.oauthClientSecretRef!,
          env: _rt.mcpEnvironment,
        );
        if (secret == null) {
          missingSecret = true;
        } else {
          resolvedOauth = {
            'grant_type': 'client_credentials',
            'token_url': server.oauthTokenUrl,
            'client_id': server.oauthClientId,
            'client_secret': secret,
            if (server.oauthScopes.isNotEmpty) 'scopes': server.oauthScopes,
          };
        }
      }
      servers.add({
        'id': server.id,
        'type': server.type,
        if (server.type == 'http') 'url': server.url,
        if (server.type == 'http') 'protocol_version': server.protocolVersion,
        if (server.type == 'http') 'max_read_retries': server.maxReadRetries,
        if (server.type == 'http')
          'allow_private_network': server.allowPrivateNetwork,
        if (server.type == 'stdio') 'command': server.command,
        'args': server.args,
        'allow': server.allow,
        'risk': server.risk,
        'enabled': server.enabled && !missingSecret,
        if (missingSecret) 'disabled_reason': 'one or more MCP SecretRefs are unset',
        'environment': resolvedEnvironment,
        'headers': resolvedHeaders,
        'expose_prompts': server.exposePrompts,
        'expose_resources': server.exposeResources,
        if (resolvedOauth != null) 'oauth': resolvedOauth,
      });
    }
    // F4 (docs/36): referensi MCP dari plugin bundle digabung di sini —
    // dedup by id (config menang), hanya id yang belum ada di config.
    final knownIds = <dynamic>{for (final s in servers) s['id']};
    for (final bundleServer in _rt.pluginBundleMcpServers) {
      if (knownIds.contains(bundleServer['id'])) continue;
      knownIds.add(bundleServer['id']);
      servers.add(bundleServer);
    }
    // docs/56: katalog server MCP yang dihubungkan agent saat runtime
    // (mcp_connect) di-reconnect otomatis — dedup by id, config menang.
    final runtimeCatalog = McpRuntimeCatalog(
      p.join(_rt.dataDir, 'mcp_runtime_servers.json'),
    );
    for (final runtimeServer in runtimeCatalog.load()) {
      if (knownIds.contains(runtimeServer['id'])) continue;
      knownIds.add(runtimeServer['id']);
      servers.add(runtimeServer);
    }
    return _rt.mcpLoader.loadServers(servers);
  }
}
