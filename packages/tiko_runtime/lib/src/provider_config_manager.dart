import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_providers/agent_providers.dart' show findProviderPreset, providerPresets;
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'config_store.dart';
import 'onboarding.dart';
import 'tiko_config.dart';

/// Manager konfigurasi provider (GUI-P0): tambah/ubah/hapus entry
/// `providers.chat.<id>` di config YAML secara atomik + tersimpan revisi.
///
/// Konvensi fail-closed dipertahankan:
/// - Secret TIDAK PERNAH ditulis ke config; API key plaintext dari GUI
///   disimpan ke env file 0600 (`gateway.env`) dan config hanya memegang
///   SecretRef `env:VAR`.
/// - Setiap commit tervalidasi penuh oleh [TikoConfig.load] sebelum
///   menimpa file (pola [ConfigStore]).
/// - Perubahan config berlaku setelah restart daemon (jujur: tidak ada
///   hot-reload router); respons selalu membawa `restart_required`.
class ProviderConfigManager {
  ProviderConfigManager({required this.configPath, required this.dataDir});

  final String configPath;
  final String dataDir;

  static final _idRe = RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$');

  /// Snapshot konfigurasi provider (tanpa secret): daftar entry
  /// `providers.chat` + status ketersediaan secret + preset katalog.
  Map<String, dynamic> snapshot({Map<String, String>? env}) {
    final chat = _readChatMap();
    final defaultId = _readDefaultChat();
    return {
      'default': defaultId,
      'config_path': configPath,
      'env_file': p.join(dataDir, OnboardingWizard.envFileName),
      'restart_required': true,
      'providers': [
        for (final e in chat.entries) _entryJson(e.key, e.value, env),
      ],
      'presets': presets(),
    };
  }

  /// Katalog preset provider (Hermes-parity) untuk wizard GUI: id, base URL,
  /// model default, transport, dan context length.
  List<Map<String, dynamic>> presets() => [
        for (final preset in providerPresets.values)
          {
            'id': preset.id,
            'base_url': preset.baseUrl,
            if (preset.defaultModel != null) 'default_model': preset.defaultModel,
            'transport': preset.transport,
            'context_length': preset.contextLength,
          },
      ];

  /// Tambah / update satu entry provider. Body GUI:
  /// `{id, type, base_url?, model?, api_key?, api_key_ref?, enabled?,
  /// discover_models?, context_length?}`. `api_key` plaintext ditulis ke
  /// env file; `api_key_ref` eksplisit dipakai apa adanya (harus env:VAR).
  Future<Map<String, dynamic>> upsert(
    Map<String, dynamic> body, {
    Map<String, String>? env,
  }) async {
    final id = (body['id'] as String?)?.trim() ?? '';
    if (!_idRe.hasMatch(id)) {
      throw ArgumentError(
        "id provider wajib lowercase/huruf-angka/dash (mis. 'openai-utama')",
      );
    }
    final type = (body['type'] as String?)?.trim() ?? '';
    if (type.isEmpty ||
        (!TikoConfig.knownProviderTypes.contains(type) &&
            findProviderPreset(type) == null)) {
      throw ArgumentError(
        "tipe '$type' tidak didukung (tipe bawaan atau id preset, "
        "mis. 'openai', 'anthropic', 'ollama_native')",
      );
    }

    final baseUrlRaw = (body['base_url'] as String?)?.trim() ?? '';
    if (baseUrlRaw.isNotEmpty) {
      final uri = Uri.tryParse(baseUrlRaw);
      if (uri == null ||
          !const {'http', 'https'}.contains(uri.scheme) ||
          uri.host.isEmpty) {
        throw ArgumentError('base_url harus URL HTTP/HTTPS yang valid');
      }
    }
    final model = (body['model'] as String?)?.trim() ?? '';
    final enabled = body['enabled'] is bool ? body['enabled'] as bool : true;
    final contextLength = body['context_length'] is int
        ? body['context_length'] as int
        : null;

    // Secret: plaintext dari GUI -> env file 0600 + SecretRef. Ref eksplisit
    // dipakai tanpa sentuh env file (validasi tetap env:VAR).
    String? apiKeyRef = (body['api_key_ref'] as String?)?.trim();
    String? envVar;
    if (apiKeyRef != null && apiKeyRef.isNotEmpty) {
      if (!apiKeyRef.startsWith('env:') || apiKeyRef.length <= 4) {
        throw ArgumentError(
          "api_key_ref harus SecretRef 'env:NAMA_VAR' — secret tidak boleh "
          'ditulis di file config',
        );
      }
    } else {
      final plaintext = (body['api_key'] as String?)?.trim() ?? '';
      if (plaintext.isNotEmpty) {
        envVar = 'TIKO_PROVIDER_${id.toUpperCase()}_API_KEY';
        await OnboardingWizard.upsertEnvFileEntries(dataDir, {envVar: plaintext});
        apiKeyRef = 'env:$envVar';
      } else {
        apiKeyRef = null;
      }
    }

    final existingEntry = _readChatMap()[id];
    final effectiveBaseUrl = baseUrlRaw.isNotEmpty
        ? baseUrlRaw
        : (existingEntry is Map ? '${existingEntry['base_url'] ?? ''}' : '');
    // Provider dengan base_url loopback/private (Ollama/LM Studio lokal)
    // tidak wajib API key — banyak endpoint lokal memang tanpa autentikasi.
    final needsKey =
        !_noKeyTypes.contains(type) && !_isLocalBaseUrl(effectiveBaseUrl);
    if (needsKey && (apiKeyRef == null || apiKeyRef.isEmpty)) {
      final existing = _existingRef(existingEntry);
      if (existing == null || existing.isEmpty) {
        throw ArgumentError(
          "provider '$type' butuh API key — isi kolom API key atau set "
          'env var lalu pakai api_key_ref',
        );
      }
      apiKeyRef = existing;
    }

    final discover =
        body['discover_models'] is bool ? body['discover_models'] as bool : baseUrlRaw.isNotEmpty;
    final entry = <String, dynamic>{
      'type': type,
      if (baseUrlRaw.isNotEmpty) 'base_url': baseUrlRaw,
      if (model.isNotEmpty) 'model': model,
      if (apiKeyRef != null && apiKeyRef.isNotEmpty) 'api_key': apiKeyRef,
      'enabled': enabled,
      if (discover) 'discover_models': true,
      if (contextLength != null) 'context_length': contextLength,
    };

    final chat = _readChatMap();
    chat[id] = entry;
    final revision = await _commitChat(chat, note: 'upsert provider $id');
    return {
      'ok': true,
      'id': id,
      'revision': revision,
      if (envVar != null) 'secret_env_var': envVar,
      'restart_required': true,
      'hot_reload_endpoint': '/v1/providers/config/reload',
      'note':
          'Config tersimpan. Bisa diaktifkan tanpa restart via endpoint hot-reload.',
    };
  }

  /// Hapus entry provider. Provider default ditolak (fail-closed) — ganti
  /// `providers.default_chat` dulu lewat config.
  Future<Map<String, dynamic>> remove(String id) async {
    final clean = id.trim();
    if (!_idRe.hasMatch(clean)) {
      throw ArgumentError('id provider tidak valid');
    }
    if (_readDefaultChat() == clean) {
      throw StateError(
        "provider '$clean' adalah default_chat — set default lain dulu "
        'sebelum menghapus',
      );
    }
    final chat = _readChatMap();
    if (!chat.containsKey(clean)) {
      throw StateError("provider '$clean' tidak ditemukan di config");
    }
    chat.remove(clean);
    final revision = await _commitChat(chat, note: 'remove provider $clean');
    return {
      'ok': true,
      'id': clean,
      'revision': revision,
      'restart_required': true,
      'hot_reload_endpoint': '/v1/providers/config/reload',
    };
  }

  /// Jadikan provider sebagai `providers.default_chat`. Target harus sudah
  /// terdefinisi di `providers.chat` dan enabled. Perubahan tersimpan atomik
  /// dengan revisi; berlaku setelah hot-reload/restart daemon.
  Future<Map<String, dynamic>> setDefault(String id) async {
    final clean = id.trim();
    if (!_idRe.hasMatch(clean)) {
      throw ArgumentError('id provider tidak valid');
    }
    final entry = _readChatMap()[clean];
    if (entry == null) {
      throw StateError("provider '$clean' tidak ditemukan di config");
    }
    if (entry['enabled'] == false) {
      throw StateError(
        "provider '$clean' disabled — aktifkan dulu sebelum jadi default",
      );
    }
    final store = ConfigStore(
      configPath: configPath,
      revisionsDir: p.join(dataDir, 'config_revisions'),
    );
    final (:revision, :issues) = await store.replacePath(
      'providers.default_chat',
      clean,
      actor: 'gui',
      note: 'set default provider $clean',
    );
    final fatal = issues.where((i) => i.fatal).toList();
    if (fatal.isNotEmpty) {
      throw StateError('config hasil perubahan tidak valid: $fatal');
    }
    return {
      'ok': true,
      'id': clean,
      'revision': revision,
      'restart_required': true,
      'hot_reload_endpoint': '/v1/providers/config/reload',
    };
  }

  /// Riwayat revisi config (GUI): daftar commit dari ConfigStore, terbaru
  /// dulu. Meta memuat revision, actor, note, at, parent.
  Future<List<Map<String, dynamic>>> history({int limit = 30}) =>
      ConfigStore(
        configPath: configPath,
        revisionsDir: p.join(dataDir, 'config_revisions'),
      ).history(limit: limit);

  /// Rollback config ke revisi tertentu. Commit baru dibuat dengan actor
  /// 'rollback' (riwayat tetap append-only, tidak menghapus sejarah).
  Future<Map<String, dynamic>> rollback(int revision) async {
    if (revision <= 0) {
      throw ArgumentError('revision harus berupa bilangan positif');
    }
    final store = ConfigStore(
      configPath: configPath,
      revisionsDir: p.join(dataDir, 'config_revisions'),
    );
    if (!await File(p.join(store.revisionsDir, 'r$revision.yaml')).exists()) {
      throw StateError('revision r$revision tidak ditemukan');
    }
    final result = await store.rollback(revision);
    final fatal = result.issues.where((i) => i.fatal).toList();
    if (fatal.isNotEmpty) {
      throw StateError('config hasil rollback tidak valid: $fatal');
    }
    return {
      'ok': true,
      'revision': result.revision,
      'rolled_back_to': revision,
      'restart_required': true,
      'hot_reload_endpoint': '/v1/providers/config/reload',
    };
  }

  /// Probe koneksi provider sebelum disimpan (GUI "Test koneksi"): GET
  /// endpoint model catalog dengan key yang diketik user. Tanpa side effect.
  Future<Map<String, dynamic>> testConnection(
    Map<String, dynamic> body, {
    Map<String, String>? env,
  }) async {
    final type = (body['type'] as String?)?.trim() ?? '';
    final baseUrl = ((body['base_url'] as String?) ?? '').trim();
    if (const {'mock', 'llamacpp', 'moa'}.contains(type)) {
      return {
        'ok': true,
        'skipped': true,
        'note': 'Tipe $type tidak butuh koneksi jaringan.',
      };
    }
    if (type == 'ollama_native') {
      return _probeOllama(baseUrl.isEmpty ? 'http://127.0.0.1:11434' : baseUrl);
    }
    if (baseUrl.isEmpty) {
      final preset = findProviderPreset(type);
      if (preset == null || preset.baseUrl.isEmpty) {
        throw ArgumentError('base_url wajib diisi untuk tipe $type');
      }
      // base_url di sini hanya untuk probe; tidak ditulis ke config.
      return _probeOpenAiCompat(preset.baseUrl, null);
    }
    String? key;
    final ref = (body['api_key_ref'] as String?)?.trim();
    if (ref != null && ref.isNotEmpty) {
      key = TikoConfig.resolveSecretRef(ref, env: env);
    } else {
      key = ((body['api_key'] as String?) ?? '').trim();
      if (key.isEmpty) key = null;
    }
    final preset = findProviderPreset(type);
    if (type == 'anthropic' || preset?.transport == 'anthropic_messages') {
      return _probeAnthropic(baseUrl, key);
    }
    return _probeOpenAiCompat(baseUrl, key);
  }

  static const _noKeyTypes = {'mock', 'ollama_native', 'llamacpp', 'moa'};

  /// True untuk base URL loopback/private (Ollama, LM Studio, gateway LAN).
  static bool _isLocalBaseUrl(String raw) {
    if (raw.isEmpty) return false;
    final host = Uri.tryParse(raw)?.host.toLowerCase() ?? '';
    if (host.isEmpty) return false;
    if (host == 'localhost' ||
        host == '::1' ||
        host == '[::1]' ||
        host.startsWith('127.')) {
      return true;
    }
    if (host.startsWith('10.') ||
        host.startsWith('192.168.') ||
        host.startsWith('169.254.')) {
      return true;
    }
    if (host.startsWith('172.')) {
      final second = int.tryParse(host.split('.')[1]);
      if (second != null && second >= 16 && second <= 31) return true;
    }
    return false;
  }

  Map<String, dynamic> _entryJson(
    String id,
    dynamic raw,
    Map<String, String>? env,
  ) {
    final m = raw is Map ? raw : const {};
    final ref = _existingRef(m);
    final resolved = TikoConfig.resolveSecretRef(ref, env: env);
    return {
      'id': id,
      'type': '${m['type'] ?? ''}',
      if (m['base_url'] != null) 'base_url': '${m['base_url']}',
      if (m['model'] != null) 'model': '${m['model']}',
      if (ref != null && ref.startsWith('env:')) 'secret_env_var': ref.substring(4),
      'secret_present': resolved != null && resolved.isNotEmpty,
      'enabled': m['enabled'] is bool ? m['enabled'] as bool : true,
      'discover_models': m['discover_models'] == true,
    };
  }

  String? _existingRef(dynamic m) {
    if (m is! Map) return null;
    final v = m['api_key'];
    return v is String && v.isNotEmpty ? v : null;
  }

  Map<String, dynamic> _readChatMap() {
    final file = File(configPath);
    if (!file.existsSync()) return {};
    final doc = loadYaml(file.readAsStringSync());
    if (doc is! YamlMap) return {};
    final providers = doc['providers'];
    if (providers is! YamlMap) return {};
    final chat = providers['chat'];
    if (chat is! YamlMap) return {};
    return {
      for (final e in chat.entries)
        if (e.value is YamlMap)
          '${e.key}': {
            for (final f in (e.value as YamlMap).entries) '${f.key}': f.value,
          },
    };
  }

  String? _readDefaultChat() {
    final file = File(configPath);
    if (!file.existsSync()) return null;
    final doc = loadYaml(file.readAsStringSync());
    if (doc is! YamlMap) return null;
    final providers = doc['providers'];
    if (providers is! YamlMap) return null;
    final v = providers['default_chat'];
    return v == null ? null : '$v';
  }

  Future<int> _commitChat(Map<String, dynamic> chat, {required String note}) async {
    final store = ConfigStore(
      configPath: configPath,
      revisionsDir: p.join(dataDir, 'config_revisions'),
    );
    final (:revision, :issues) = await store.replacePath(
      'providers.chat',
      chat,
      actor: 'gui',
      note: note,
    );
    final fatal = issues.where((i) => i.fatal).toList();
    if (fatal.isNotEmpty) {
      throw StateError('config hasil perubahan tidak valid: $fatal');
    }
    return revision;
  }

  Future<Map<String, dynamic>> _probeOpenAiCompat(String baseUrl, String? key) =>
      _probe(
        url: _joinUrl(baseUrl, 'models'),
        headers: {
          if (key != null && key.isNotEmpty) 'Authorization': 'Bearer $key',
        },
      );

  Future<Map<String, dynamic>> _probeAnthropic(String baseUrl, String? key) =>
      _probe(
        url: _joinUrl(baseUrl, 'v1/models'),
        headers: {
          'anthropic-version': '2023-06-01',
          if (key != null && key.isNotEmpty) 'x-api-key': key,
        },
      );

  Future<Map<String, dynamic>> _probeOllama(String baseUrl) => _probe(
        url: _joinUrl(baseUrl, 'api/tags'),
        headers: const {},
      );

  Future<Map<String, dynamic>> _probe({
    required String url,
    required Map<String, String> headers,
  }) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(Uri.parse(url));
      headers.forEach(req.headers.set);
      final res = await req.close().timeout(const Duration(seconds: 12));
      final body = await utf8.decoder.bind(res).join();
      if (res.statusCode >= 200 && res.statusCode < 300) {
        var models = 0;
        try {
          final decoded = jsonDecode(body);
          final list = decoded is Map
              ? (decoded['data'] ?? decoded['models'])
              : decoded;
          if (list is List) models = list.length;
        } catch (_) {} // best-effort
        return {
          'ok': true,
          'status': res.statusCode,
          'models': models,
          'note': 'Koneksi berhasil.',
        };
      }
      return {
        'ok': false,
        'status': res.statusCode,
        'note': res.statusCode == 401 || res.statusCode == 403
            ? 'API key ditolak (HTTP ${res.statusCode}).'
            : 'Server menjawab HTTP ${res.statusCode}.',
      };
    } on TimeoutException {
      return {
        'ok': false,
        'status': 0,
        'note': 'Timeout — endpoint tidak merespons dalam 12 detik.',
      };
    } on SocketException catch (e) {
      return {'ok': false, 'status': 0, 'note': 'Koneksi gagal: ${e.message}'};
    } on HandshakeException catch (e) {
      return {'ok': false, 'status': 0, 'note': 'TLS gagal: ${e.message}'};
    } catch (e) {
      return {'ok': false, 'status': 0, 'note': 'Gagal: $e'};
    } finally {
      client.close(force: true);
    }
  }

  static String _joinUrl(String base, String path) {
    final clean = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    return '$clean/$path';
  }
}
