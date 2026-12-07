import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'config_store.dart';
import 'onboarding.dart';

/// Manager konfigurasi server MCP (GUI-P1): tambah/ubah/hapus/aktifkan
/// entry `mcp.servers` di config YAML secara atomik + tersimpan revisi.
///
/// Konvensi fail-closed dipertahankan:
/// - Secret (header OAuth client secret) TIDAK PERNAH ditulis ke config;
///   nilai plaintext dari GUI disimpan ke env file 0600 (`gateway.env`)
///   dan config hanya memegang SecretRef `env:VAR`.
/// - Setiap commit tervalidasi penuh oleh [TikoConfig.load] sebelum
///   menimpa file (pola [ConfigStore]).
/// - Perubahan berlaku setelah restart daemon (loader MCP di-spawn saat
///   startup); respons selalu membawa `restart_required`.
class McpConfigManager {
  McpConfigManager({required this.configPath, required this.dataDir});

  final String configPath;
  final String dataDir;

  static final _idRe = RegExp(r'^[a-z][a-z0-9_-]{0,31}$');
  static final _allowRe = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$');
  static final _headerNameRe = RegExp(r'^[A-Za-z0-9-]{1,64}$');
  static final _envKeyRe = RegExp(r'^[A-Za-z_][A-Za-z0-9_]{0,127}$');
  static final _envRefRe = RegExp(r'^env:[A-Z_][A-Z0-9_]{0,127}$');

  /// Header protokol MCP tidak boleh ditimpa (paritas validasi config).
  static const _forbiddenHeaders = {
    'content-type',
    'accept',
    'mcp-session-id',
    'mcp-protocol-version',
  };

  static const _types = {'stdio', 'http'};
  static const _risks = {'medium', 'high', 'critical'};
  static const maxServers = 8;

  /// Snapshot konfigurasi server MCP (tanpa secret): daftar entry
  /// `mcp.servers` + nama env var secret (tanpa nilainya).
  Map<String, dynamic> snapshot() {
    final servers = _readServers();
    return {
      'config_path': configPath,
      'env_file': p.join(dataDir, OnboardingWizard.envFileName),
      'restart_required': true,
      'max_servers': maxServers,
      'servers': [
        for (final raw in servers) _entryJson(raw),
      ],
    };
  }

  /// Tambah / update satu server MCP. Body GUI:
  /// `{id, type, command?, args?, url?, risk?, allow?, enabled?,
  ///   headers?: {Nama: nilai}, env?: {KEY: nilai}, max_read_retries?,
  ///   protocol_version?, oauth_grant_type?, oauth_token_url?,
  ///   oauth_client_id?, oauth_client_secret?, oauth_scopes?,
  ///   oauth_server_url?, oauth_authorization_url?, oauth_registration_url?,
  ///   oauth_device_auth_url?, oauth_redirect_port?, oauth_auth_method?,
  ///   oauth_use_discovery?, oauth_use_pkce?, expose_prompts?,
  ///   expose_resources?}`.
  ///
  /// Grant `client_credentials` (default) butuh token_url + client_id;
  /// grant `authorization_code` (login browser + PKCE + DCR) membolehkan
  /// keduanya kosong (discovery RFC 9728 + registrasi dinamis RFC 7591);
  /// grant `device_code` (RFC 8628) butuh device_auth_url + token_url +
  /// client_id (secret opsional).
  ///
  /// Nilai header/env/secret plaintext otomatis dipindah ke env file 0600
  /// dan config hanya menyimpan SecretRef `env:VAR`.
  Future<Map<String, dynamic>> upsert(Map<String, dynamic> body) async {
    final id = (body['id'] as String?)?.trim() ?? '';
    if (!_idRe.hasMatch(id)) {
      throw ArgumentError(
        "id server MCP wajib cocok [a-z][a-z0-9_-]{0,31} "
        "(mis. 'github-remote')",
      );
    }
    final type = (body['type'] as String?)?.trim() ?? 'stdio';
    if (!_types.contains(type)) {
      throw ArgumentError("type harus 'stdio' atau 'http'");
    }

    final command = (body['command'] as String?)?.trim() ?? '';
    final url = (body['url'] as String?)?.trim() ?? '';
    if (type == 'stdio') {
      if (command.isEmpty) {
        throw ArgumentError('command wajib diisi untuk server stdio');
      }
      if (command.contains('\u0000')) {
        throw ArgumentError('command tidak boleh mengandung karakter kontrol');
      }
    } else {
      if (url.isEmpty) {
        throw ArgumentError('url wajib diisi untuk server http');
      }
      final uri = Uri.tryParse(url);
      if (uri == null ||
          !const {'http', 'https'}.contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.hasFragment ||
          RegExp(r'[\x00-\x20\x7F]').hasMatch(url)) {
        throw ArgumentError(
          'url harus URL HTTP/HTTPS tanpa user-info, fragment, atau '
          'karakter kontrol',
        );
      }
    }

    final argsRaw = body['args'];
    final args = <String>[
      if (argsRaw is List)
        for (final a in argsRaw) '$a',
    ];
    if (args.length > 32 || args.any((a) => a.length > 2048)) {
      throw ArgumentError('args maksimal 32 item, masing-masing <= 2048 karakter');
    }

    final allowRaw = body['allow'];
    final allow = <String>[
      if (allowRaw is List)
        for (final a in allowRaw) '$a'.trim(),
    ]..removeWhere((a) => a.isEmpty);
    if (allow.isEmpty || allow.length > 128 || allow.any((a) => !_allowRe.hasMatch(a))) {
      throw ArgumentError(
        'allow wajib berupa daftar nama tool yang tidak kosong '
        '(maksimal 128) — allowlist membatasi tool MCP yang boleh dipakai',
      );
    }

    final risk = (body['risk'] as String?)?.trim() ?? 'high';
    if (!_risks.contains(risk)) {
      throw ArgumentError("risk harus salah satu dari medium/high/critical");
    }
    final enabled = body['enabled'] is bool ? body['enabled'] as bool : true;

    final protocolVersionRaw = (body['protocol_version'] as String?)?.trim() ?? '';
    final maxReadRetriesRaw = body['max_read_retries'] is int
        ? body['max_read_retries'] as int
        : 2;
    var protocolVersion = protocolVersionRaw;
    final maxReadRetries = maxReadRetriesRaw;
    if (type == 'http') {
      if (protocolVersion.isEmpty) protocolVersion = '2025-11-25';
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(protocolVersion)) {
        throw ArgumentError('protocol_version harus berformat YYYY-MM-DD');
      }
      if (maxReadRetries < 0 || maxReadRetries > 3) {
        throw ArgumentError('max_read_retries harus 0-3');
      }
    }

    // Secret mapping: header + env var + OAuth client secret. Plaintext
    // dari GUI -> env file 0600; config hanya menyimpan SecretRef env:VAR.
    final headerSource = _stringMap(body['headers']);
    if (headerSource.length > 32) {
      throw ArgumentError('maksimal 32 header MCP');
    }
    final envEntries = <String, String>{};
    final headerRefs = <String, String>{};
    for (final e in headerSource.entries) {
      final name = e.key.trim();
      if (!_headerNameRe.hasMatch(name) ||
          _forbiddenHeaders.contains(name.toLowerCase())) {
        throw ArgumentError(
          'nama header "$name" tidak valid atau header protokol MCP '
          '(content-type/accept/mcp-*) tidak boleh ditimpa',
        );
      }
      headerRefs[name] = await _secretRef(
        id: id,
        kind: 'HEADER',
        name: name,
        value: e.value,
        envEntries: envEntries,
      );
    }
    final envRefs = <String, String>{};
    final envSource = _stringMap(body['env']);
    for (final e in envSource.entries) {
      final key = e.key.trim();
      if (!_envKeyRe.hasMatch(key)) {
        throw ArgumentError('nama env var tidak valid: "$key"');
      }
      envRefs[key] = await _secretRef(
        id: id,
        kind: 'ENV',
        name: key,
        value: e.value,
        envEntries: envEntries,
      );
    }
    if (envEntries.isNotEmpty) {
      await OnboardingWizard.upsertEnvFileEntries(dataDir, envEntries);
    }

    final oauthGrantType =
        (body['oauth_grant_type'] as String?)?.trim() ?? 'client_credentials';
    if (!const {'client_credentials', 'authorization_code', 'device_code'}
        .contains(oauthGrantType)) {
      throw ArgumentError(
        "oauth_grant_type harus 'client_credentials', 'authorization_code', "
        "atau 'device_code'",
      );
    }
    final isAuthCode = oauthGrantType == 'authorization_code';
    final isDeviceCode = oauthGrantType == 'device_code';
    final oauthDeviceAuthUrl =
        (body['oauth_device_auth_url'] as String?)?.trim() ?? '';
    final exposePrompts = body['expose_prompts'] is bool
        ? body['expose_prompts'] as bool
        : true;
    final exposeResources = body['expose_resources'] is bool
        ? body['expose_resources'] as bool
        : true;
    final oauthTokenUrl = (body['oauth_token_url'] as String?)?.trim() ?? '';
    final oauthClientId = (body['oauth_client_id'] as String?)?.trim() ?? '';
    var oauthSecretRef = (body['oauth_client_secret_ref'] as String?)?.trim() ?? '';
    final oauthSecretPlain =
        (body['oauth_client_secret'] as String?)?.trim() ?? '';
    final oauthScopes = <String>[
      if (body['oauth_scopes'] is List)
        for (final s in body['oauth_scopes'] as List) '$s'.trim(),
    ]..removeWhere((s) => s.isEmpty);
    final oauthServerUrl = (body['oauth_server_url'] as String?)?.trim() ?? '';
    final oauthAuthorizationUrl =
        (body['oauth_authorization_url'] as String?)?.trim() ?? '';
    final oauthRegistrationUrl =
        (body['oauth_registration_url'] as String?)?.trim() ?? '';
    final oauthRedirectPortRaw = body['oauth_redirect_port'];
    final oauthRedirectPort = oauthRedirectPortRaw is int ? oauthRedirectPortRaw : 0;
    final oauthAuthMethod =
        (body['oauth_auth_method'] as String?)?.trim() ?? 'auto';
    final oauthUseDiscovery = body['oauth_use_discovery'] is bool
        ? body['oauth_use_discovery'] as bool
        : true;
    final oauthUsePkce = body['oauth_use_pkce'] is bool
        ? body['oauth_use_pkce'] as bool
        : true;
    if (!const {'auto', 'basic', 'post', 'none'}.contains(oauthAuthMethod)) {
      throw ArgumentError(
        "oauth_auth_method harus 'auto', 'basic', 'post', atau 'none'",
      );
    }
    if (oauthRedirectPort < 0 || oauthRedirectPort > 65535) {
      throw ArgumentError('oauth_redirect_port harus bilangan bulat 0-65535');
    }
    final hasOauthInput = isAuthCode ||
        isDeviceCode ||
        oauthTokenUrl.isNotEmpty ||
        oauthClientId.isNotEmpty ||
        oauthScopes.isNotEmpty;
    if (isDeviceCode &&
        (oauthDeviceAuthUrl.isEmpty ||
            oauthTokenUrl.isEmpty ||
            oauthClientId.isEmpty)) {
      throw ArgumentError(
        'OAuth device_code butuh oauth_device_auth_url, oauth_token_url, '
        'dan oauth_client_id sekaligus',
      );
    }
    if (!isAuthCode &&
        !isDeviceCode &&
        hasOauthInput &&
        (oauthTokenUrl.isEmpty || oauthClientId.isEmpty)) {
      throw ArgumentError(
        'OAuth client_credentials butuh oauth_token_url dan oauth_client_id sekaligus',
      );
    }
    String? validateOptionalUrl(String value, String field) {
      if (value.isEmpty) return null;
      final parsed = Uri.tryParse(value);
      if (parsed == null ||
          !const {'http', 'https'}.contains(parsed.scheme) ||
          parsed.host.isEmpty ||
          parsed.userInfo.isNotEmpty ||
          parsed.hasFragment ||
          RegExp(r'[\x00-\x20\x7F]').hasMatch(value)) {
        throw ArgumentError(
          '$field harus URL HTTP/HTTPS tanpa user-info, fragment, atau karakter kontrol',
        );
      }
      return value;
    }
    if (isAuthCode && oauthServerUrl.isEmpty) {
      // Default: url server MCP (sudah divalidasi di atas).
    } else {
      validateOptionalUrl(oauthServerUrl, 'oauth_server_url');
    }
    validateOptionalUrl(oauthAuthorizationUrl, 'oauth_authorization_url');
    validateOptionalUrl(oauthRegistrationUrl, 'oauth_registration_url');
    validateOptionalUrl(oauthDeviceAuthUrl, 'oauth_device_auth_url');
    if (oauthTokenUrl.isNotEmpty) {
      final uri = Uri.tryParse(oauthTokenUrl);
      if (uri == null ||
          !const {'http', 'https'}.contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.hasFragment ||
          RegExp(r'[\x00-\x20\x7F]').hasMatch(oauthTokenUrl)) {
        throw ArgumentError(
          'oauth_token_url harus URL HTTP/HTTPS tanpa user-info, fragment, '
          'atau karakter kontrol',
        );
      }
    }
    final cimdClientId = isAuthCode && oauthClientId.startsWith('https://');
    if (oauthClientId.length > (cimdClientId ? 2048 : 128)) {
      throw ArgumentError(
        cimdClientId
            ? 'oauth_client_id URL CIMD maksimal 2048 karakter'
            : 'oauth_client_id maksimal 128 karakter',
      );
    }
    if (cimdClientId) {
      final parsed = Uri.tryParse(oauthClientId);
      if (parsed == null ||
          parsed.scheme != 'https' ||
          parsed.host.isEmpty ||
          parsed.userInfo.isNotEmpty ||
          parsed.hasFragment ||
          RegExp(r'[\x00-\x20\x7F]').hasMatch(oauthClientId)) {
        throw ArgumentError(
          'oauth_client_id CIMD harus URL HTTPS tanpa user-info, fragment, '
          'atau karakter kontrol',
        );
      }
    }
    if (oauthScopes.length > 32 || oauthScopes.any((s) => s.length > 128)) {
      throw ArgumentError(
        'oauth_scopes maksimal 32 item, masing-masing <= 128 karakter',
      );
    }
    if (oauthSecretPlain.isNotEmpty) {
      final envVar =
          'TIKO_MCP_${id.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9_]'), '_')}_OAUTH_SECRET';
      await OnboardingWizard.upsertEnvFileEntries(dataDir, {envVar: oauthSecretPlain});
      oauthSecretRef = 'env:$envVar';
    } else if (oauthSecretRef.isNotEmpty && !_envRefRe.hasMatch(oauthSecretRef)) {
      throw ArgumentError(
        "oauth_client_secret_ref harus SecretRef 'env:NAMA_VAR'",
      );
    }

    final entry = <String, dynamic>{
      'id': id,
      'type': type,
      if (type == 'stdio') 'command': command,
      if (type == 'stdio' && args.isNotEmpty) 'args': args,
      if (type == 'http') 'url': url,
      if (type == 'http') 'protocol_version': protocolVersion,
      if (type == 'http') 'max_read_retries': maxReadRetries,
      if (headerRefs.isNotEmpty) 'headers': headerRefs,
      if (envRefs.isNotEmpty) 'env': envRefs,
      'allow': allow,
      'risk': risk,
      'enabled': enabled,
      if (type == 'http' && hasOauthInput)
        'oauth': {
          if (isAuthCode) 'grant_type': 'authorization_code',
          if (isDeviceCode) 'grant_type': 'device_code',
          if (isAuthCode && oauthServerUrl.isNotEmpty)
            'server_url': oauthServerUrl,
          if (isAuthCode && oauthAuthorizationUrl.isNotEmpty)
            'authorization_url': oauthAuthorizationUrl,
          if (isAuthCode && oauthRegistrationUrl.isNotEmpty)
            'registration_url': oauthRegistrationUrl,
          if (isDeviceCode && oauthDeviceAuthUrl.isNotEmpty)
            'device_auth_url': oauthDeviceAuthUrl,
          if (oauthTokenUrl.isNotEmpty) 'token_url': oauthTokenUrl,
          if (oauthClientId.isNotEmpty) 'client_id': oauthClientId,
          if (oauthSecretRef.isNotEmpty) 'client_secret': oauthSecretRef,
          if (oauthScopes.isNotEmpty) 'scopes': oauthScopes,
          if (isAuthCode) 'redirect_port': oauthRedirectPort,
          if (isAuthCode) 'auth_method': oauthAuthMethod,
          if (isAuthCode && !oauthUseDiscovery) 'use_discovery': false,
          if (isAuthCode && !oauthUsePkce) 'use_pkce': false,
        },
      'expose_prompts': exposePrompts,
      'expose_resources': exposeResources,
    };

    final servers = _readServers();
    final existingIndex = servers.indexWhere((s) => '${s['id']}' == id);
    if (existingIndex >= 0) {
      servers[existingIndex] = entry;
    } else {
      if (servers.length >= maxServers) {
        throw StateError(
          'maksimal $maxServers server MCP — hapus salah satu dulu',
        );
      }
      servers.add(entry);
    }
    final revision =
        await _commitServers(servers, note: 'upsert mcp server $id');
    return {
      'ok': true,
      'id': id,
      'revision': revision,
      if (envEntries.isNotEmpty) 'secret_env_vars': envEntries.keys.toList(),
      'restart_required': true,
      'note': 'Config tersimpan. Restart daemon agar server MCP dimuat.',
    };
  }

  /// Hapus satu server MCP berdasarkan id.
  Future<Map<String, dynamic>> remove(String id) async {
    final clean = id.trim();
    if (!_idRe.hasMatch(clean)) {
      throw ArgumentError('id server MCP tidak valid');
    }
    final servers = _readServers();
    final existingIndex = servers.indexWhere((s) => '${s['id']}' == clean);
    if (existingIndex < 0) {
      throw StateError("server MCP '$clean' tidak ditemukan di config");
    }
    servers.removeAt(existingIndex);
    final revision =
        await _commitServers(servers, note: 'remove mcp server $clean');
    return {'ok': true, 'id': clean, 'revision': revision, 'restart_required': true};
  }

  /// Aktifkan / nonaktifkan satu server MCP (flag `enabled`).
  Future<Map<String, dynamic>> setEnabled(String id, bool enabled) async {
    final clean = id.trim();
    if (!_idRe.hasMatch(clean)) {
      throw ArgumentError('id server MCP tidak valid');
    }
    final servers = _readServers();
    final existingIndex = servers.indexWhere((s) => '${s['id']}' == clean);
    if (existingIndex < 0) {
      throw StateError("server MCP '$clean' tidak ditemukan di config");
    }
    final entry = Map<String, dynamic>.from(servers[existingIndex]);
    entry['enabled'] = enabled;
    servers[existingIndex] = entry;
    final revision = await _commitServers(
      servers,
      note: '${enabled ? 'enable' : 'disable'} mcp server $clean',
    );
    return {
      'ok': true,
      'id': clean,
      'enabled': enabled,
      'revision': revision,
      'restart_required': true,
    };
  }

  /// Nilai plaintext -> env file 0600, return SecretRef `env:VAR`.
  /// Nilai yang sudah `env:VAR` dipakai apa adanya.
  Future<String> _secretRef({
    required String id,
    required String kind,
    required String name,
    required String value,
    required Map<String, String> envEntries,
  }) async {
    final trimmed = value.trim();
    if (trimmed.startsWith('env:')) {
      if (trimmed.length <= 4) {
        throw ArgumentError('SecretRef $kind/$name tidak valid');
      }
      return trimmed;
    }
    if (trimmed.isEmpty) {
      throw ArgumentError('nilai $kind/$name tidak boleh kosong');
    }
    // Nama env var wajib [A-Z0-9_] — dash dari id server disanitasi
    // menjadi underscore agar SecretRef valid.
    final safeId = id.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9_]'), '_');
    final safeName = name.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9_]'), '_');
    final envVar = 'TIKO_MCP_${safeId}_${kind}_$safeName';
    if (!_envRefRe.hasMatch('env:$envVar')) {
      throw ArgumentError(
        'hasil env var "$envVar" tidak valid — gunakan id/header yang lebih pendek',
      );
    }
    envEntries[envVar] = trimmed;
    return 'env:$envVar';
  }

  Map<String, String> _stringMap(dynamic raw) {
    if (raw is! Map) return {};
    return {
      for (final e in raw.entries) '${e.key}': '${e.value ?? ''}',
    };
  }

  Map<String, dynamic> _entryJson(Map<String, dynamic> m) {
    final headers = m['headers'];
    final env = m['env'];
    return {
      'id': '${m['id']}',
      'type': '${m['type'] ?? 'stdio'}',
      if (m['command'] != null) 'command': '${m['command']}',
      if (m['args'] is List)
        'args': [for (final a in m['args'] as List) '$a'],
      if (m['url'] != null) 'url': '${m['url']}',
      if (m['protocol_version'] != null)
        'protocol_version': '${m['protocol_version']}',
      if (m['max_read_retries'] is int)
        'max_read_retries': m['max_read_retries'] as int,
      if (headers is Map)
        'headers': {
          for (final e in headers.entries)
            '${e.key}': '${e.value}'.startsWith('env:')
                ? 'env:${'${e.value}'.substring(4)}'
                : '${e.value}',
        },
      if (env is Map)
        'env': {
          for (final e in env.entries)
            '${e.key}': '${e.value}'.startsWith('env:')
                ? 'env:${'${e.value}'.substring(4)}'
                : '${e.value}',
        },
      'allow': [
        if (m['allow'] is List) for (final a in m['allow'] as List) '$a',
      ],
      'risk': '${m['risk'] ?? 'high'}',
      'enabled': m['enabled'] is bool ? m['enabled'] as bool : true,
      if (m['oauth'] is YamlMap)
        'oauth': {
          for (final e in (m['oauth'] as YamlMap).entries) '${e.key}': e.value,
        },
    };
  }

  List<Map<String, dynamic>> _readServers() {
    final file = File(configPath);
    if (!file.existsSync()) return [];
    final doc = loadYaml(file.readAsStringSync());
    if (doc is! YamlMap) return [];
    final mcp = doc['mcp'];
    if (mcp is! YamlMap) return [];
    final servers = mcp['servers'];
    if (servers is! YamlList) return [];
    return [
      for (final raw in servers)
        if (raw is YamlMap)
          {
            for (final e in raw.entries) '${e.key}': e.value,
          },
    ];
  }

  Future<int> _commitServers(
    List<Map<String, dynamic>> servers, {
    required String note,
  }) async {
    final store = ConfigStore(
      configPath: configPath,
      revisionsDir: p.join(dataDir, 'config_revisions'),
    );
    final (:revision, :issues) = await store.replacePath(
      'mcp.servers',
      servers,
      actor: 'gui',
      note: note,
    );
    final fatal = issues.where((i) => i.fatal).toList();
    if (fatal.isNotEmpty) {
      throw StateError('config hasil perubahan tidak valid: $fatal');
    }
    return revision;
  }
}
