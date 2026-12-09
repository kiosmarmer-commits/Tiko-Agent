import 'dart:convert';

import 'package:agent_core/agent_core.dart';

import 'bot_mode.dart';

/// Tool `bot_manage` — kelola profil bot langsung dari model lewat
/// [BotStore] yang sama dengan REST `/v1/bots`.
///
/// Kontrak fail-closed:
/// - id wajib pola `[a-z0-9][a-z0-9_-]{0,63}`, name wajib 1..128 char.
/// - `tool_allowlist` divalidasi terhadap registry runtime; satu nama
///   yang tidak terdaftar menggagalkan seluruh aksi.
/// - Allowlist kosong berarti bot belum boleh memakai tool apa pun
///   (semantik B1: turn tool ditolak, bukan mewarisi tool host).
/// - Bind/unbind sengaja tidak diekspos — itu operasi sesi via REST/CLI.
///
/// Risk `high`: setiap aksi melewati konfirmasi approval sesuai profil
/// security; jangan menurunkan risk-nya tanpa mengubah docs/07.
class BotManageTool implements Tool {
  BotManageTool({
    required BotStore store,
    required bool Function(String) hasTool,
    bool Function(String)? providerExists,
  })  : _store = store,
        _hasTool = hasTool,
        _providerExists = providerExists;

  final BotStore _store;
  final bool Function(String) _hasTool;

  /// Validasi id provider saat set `model` bot (fail-closed): tanpa ini,
  /// nilai yang bukan id provider diabaikan diam-diam oleh router.
  final bool Function(String)? _providerExists;

  ToolResult? _validateModel(dynamic value) {
    final model = _optionalString(value);
    if (model == null) return null;
    final exists = _providerExists;
    if (exists == null || exists(model)) return null;
    return ToolResult(
      callId: '',
      content: 'provider tidak dikenal: "$model" — model bot harus id '
          'provider terkonfigurasi (bukan nama model LLM); lihat '
          'GET /v1/providers untuk daftar yang valid.',
      isError: true,
    );
  }

  static const int _maxAllowlist = 64;
  static const int _maxNameLength = 128;
  static const int _maxTextField = 4000;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'bot_manage',
        description:
            'Kelola profil bot: list, get, create, update, pause, resume, '
            'delete. Bot adalah persona + allowlist tool yang dapat di-bind ke '
            'sesi channel atau menjalankan job terjadwal. tool_allowlist '
            'divalidasi terhadap registry (fail-closed); allowlist kosong '
            'berarti bot belum boleh memakai tool apa pun. daily_credit_limit_usd '
            'membatasi biaya harian bot (0 = tanpa limit bot).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': [
                'list', 'get', 'create', 'update', 'pause', 'resume', 'delete'
              ],
            },
            'id': {
              'type': 'string',
              'description': 'Id bot [a-z0-9][a-z0-9_-]{0,63}; wajib kecuali action=list.',
            },
            'name': {'type': 'string'},
            'persona': {'type': 'string'},
            'model': {
              'type': 'string',
              'description':
                  'Id provider terkonfigurasi (mis. "fake", "anthropic-cloud") '
                  '— BUKAN nama model LLM. Divalidasi terhadap daftar provider '
                  'runtime; provider tidak dikenal menolak aksi (fail-closed).',
            },
            'greeting': {'type': 'string'},
            'owner': {'type': 'string'},
            'tool_allowlist': {
              'type': 'array',
              'items': {'type': 'string'},
              'description':
                  'Nama tool yang boleh dipakai bot; setiap nama wajib terdaftar di registry.',
            },
            'daily_credit_limit_usd': {
              'type': 'number',
              'description':
                  'Limit biaya harian bot dalam USD (>= 0); 0 = tanpa limit bot. '
                  'Turn ditolak fail-closed saat limit terlampaui.',
            },
          },
          'required': ['action'],
        },
        risk: 'high',
        timeoutSec: 30,
        maxOutputChars: 20000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = (args['action'] as String?)?.trim() ?? '';
    switch (action) {
      case 'list':
        final bots = _store
            .list()
            .map((b) => {
                  'id': b.id,
                  'name': b.name,
                  'model': b.model,
                  'tool_allowlist': b.toolAllowlist,
                  'owner': b.owner,
                })
            .toList();
        return ToolResult(
          callId: '',
          content: const JsonEncoder.withIndent('  ')
              .convert({'count': bots.length, 'bots': bots}),
        );
      case 'get':
        return _get(args);
      case 'create':
        return _create(args);
      case 'update':
        return _update(args);
      case 'pause':
        return _setPaused(args, true);
      case 'resume':
        return _setPaused(args, false);
      case 'delete':
        return _delete(args);
      default:
        return const ToolResult(
          callId: '',
          content: 'action tidak dikenal; pakai list | get | create | update | '
              'pause | resume | delete.',
          isError: true,
        );
    }
  }

  ToolResult _get(Map<String, dynamic> args) {
    final idError = _requireId(args);
    if (idError != null) return idError;
    final profile = _store.get((args['id'] as String).trim());
    if (profile == null) {
      return ToolResult(
        callId: '',
        content: 'bot tidak ditemukan: ${args['id']}',
        isError: true,
      );
    }
    return ToolResult(
      callId: '',
      content: const JsonEncoder.withIndent('  ').convert(profile.toJson()),
    );
  }

  Future<ToolResult> _create(Map<String, dynamic> args) async {
    final idError = _requireId(args);
    if (idError != null) return idError;
    final id = (args['id'] as String).trim();
    if (!BotProfile.isValidId(id)) {
      return const ToolResult(
        callId: '',
        content: 'id bot wajib [a-z0-9][a-z0-9_-]{0,63}',
        isError: true,
      );
    }
    final name = (args['name'] as String?)?.trim() ?? '';
    if (name.isEmpty || name.length > _maxNameLength) {
      return const ToolResult(
        callId: '',
        content: 'name wajib string non-kosong maks $_maxNameLength karakter.',
        isError: true,
      );
    }
    if (_store.get(id) != null) {
      return ToolResult(
        callId: '',
        content: 'bot "$id" sudah ada; gunakan action=update.',
        isError: true,
      );
    }
    final fields = _validateTextFields(args);
    if (fields != null) return fields;
    final allowlist = _validateAllowlist(args);
    if (allowlist.error != null) return allowlist.error!;
    final budget = _validateBudget(args);
    if (budget != null) return budget;
    final modelError = _validateModel(args['model']);
    if (modelError != null) return modelError;
    final profile = await _store.create(
      id: id,
      name: name,
      persona: _optionalString(args['persona']) ?? '',
      model: _optionalString(args['model']),
      greeting: _optionalString(args['greeting']) ?? '',
      owner: _optionalString(args['owner']) ?? '',
    );
    var saved = profile;
    if (allowlist.names != null) {
      saved = await _store.update(
        id,
        (b) => b.copyWith(toolAllowlist: allowlist.names),
      );
    }
    if (args['daily_credit_limit_usd'] != null) {
      saved = await _store.update(
        id,
        (b) => b.copyWith(
          dailyCreditLimitUsd: (args['daily_credit_limit_usd'] as num).toDouble(),
        ),
      );
    }
    return ToolResult(
      callId: '',
      content: const JsonEncoder.withIndent('  ').convert(saved.toJson()),
    );
  }

  Future<ToolResult> _update(Map<String, dynamic> args) async {
    final idError = _requireId(args);
    if (idError != null) return idError;
    final id = (args['id'] as String).trim();
    final current = _store.get(id);
    if (current == null) {
      return ToolResult(
        callId: '',
        content: 'bot tidak ditemukan: $id',
        isError: true,
      );
    }
    final fields = _validateTextFields(args);
    if (fields != null) return fields;
    final allowlist = _validateAllowlist(args);
    if (allowlist.error != null) return allowlist.error!;
    final modelError = _validateModel(args['model']);
    if (modelError != null) return modelError;
    final name = (args['name'] as String?)?.trim();
    if (name != null && (name.isEmpty || name.length > _maxNameLength)) {
      return const ToolResult(
        callId: '',
        content: 'name wajib string non-kosong maks $_maxNameLength karakter.',
        isError: true,
      );
    }
    final owner = args.containsKey('owner')
        ? (args['owner'] as String?)?.trim()
        : null;
    final updated = await _store.update(id, (b) {
      var next = b.copyWith(
        name: name,
        persona: args.containsKey('persona')
            ? _optionalString(args['persona'])
            : null,
        model: _optionalString(args['model']),
        clearModel: args.containsKey('model') && args['model'] == null,
        greeting: args.containsKey('greeting')
            ? _optionalString(args['greeting'])
            : null,
        owner: owner,
        clearOwner: owner != null && owner.isEmpty,
      );
      if (allowlist.names != null) {
        next = next.copyWith(toolAllowlist: allowlist.names);
      }
      if (args['daily_credit_limit_usd'] is num) {
        next = next.copyWith(
          dailyCreditLimitUsd: (args['daily_credit_limit_usd'] as num).toDouble(),
          clearDailyCreditLimitUsd:
              args.containsKey('daily_credit_limit_usd') &&
                  (args['daily_credit_limit_usd'] as num) == 0,
        );
      }
      return next;
    });
    return ToolResult(
      callId: '',
      content: const JsonEncoder.withIndent('  ').convert(updated.toJson()),
    );
  }

  /// F15 — pause/resume bot: binding sengaja tidak diubah sehingga resume
  /// mengembalikan perilaku persis; turn selama pause ditolak fail-closed.
  Future<ToolResult> _setPaused(Map<String, dynamic> args, bool paused) async {
    final idError = _requireId(args);
    if (idError != null) return idError;
    final id = (args['id'] as String).trim();
    final current = _store.get(id);
    if (current == null) {
      return ToolResult(
        callId: '',
        content: 'bot tidak ditemukan: $id',
        isError: true,
      );
    }
    if (current.paused == paused) {
      return ToolResult(
        callId: '',
        content: 'bot "$id" ${paused ? 'sudah pause' : 'memang tidak pause'}.',
      );
    }
    final updated = await _store.update(
      id,
      (b) => b.copyWith(paused: paused),
    );
    return ToolResult(
      callId: '',
      content: const JsonEncoder.withIndent('  ').convert(updated.toJson()),
    );
  }

  /// Validasi daily_credit_limit_usd: num >= 0 finite, atau null/tidak ada.
  ToolResult? _validateBudget(Map<String, dynamic> args) {
    final v = args['daily_credit_limit_usd'];
    if (v == null) return null;
    if (v is! num || v.isNaN || v < 0 || !v.isFinite) {
      return const ToolResult(
        callId: '',
        content: 'daily_credit_limit_usd wajib angka >= 0 (0 = tanpa limit).',
        isError: true,
      );
    }
    return null;
  }

  Future<ToolResult> _delete(Map<String, dynamic> args) async {
    final idError = _requireId(args);
    if (idError != null) return idError;
    final id = (args['id'] as String).trim();
    if (_store.get(id) == null) {
      return ToolResult(
        callId: '',
        content: 'bot tidak ditemukan: $id',
        isError: true,
      );
    }
    await _store.delete(id);
    return ToolResult(callId: '', content: 'bot "$id" dihapus.');
  }

  ToolResult? _requireId(Map<String, dynamic> args) {
    final id = (args['id'] as String?)?.trim() ?? '';
    if (id.isEmpty || id.contains('/') || !BotProfile.isValidId(id)) {
      return const ToolResult(
        callId: '',
        content: 'id wajib diisi dengan pola [a-z0-9][a-z0-9_-]{0,63}.',
        isError: true,
      );
    }
    return null;
  }

  ToolResult? _validateTextFields(Map<String, dynamic> args) {
    const limits = {
      'name': _maxNameLength,
      'persona': _maxTextField,
      'greeting': _maxTextField,
      'owner': _maxTextField,
      'model': _maxTextField,
    };
    for (final entry in limits.entries) {
      final value = args[entry.key];
      if (value == null) continue;
      if (value is! String) {
        return ToolResult(
          callId: '',
          content: '${entry.key} wajib berupa string.',
          isError: true,
        );
      }
      if (value.length > entry.value) {
        return ToolResult(
          callId: '',
          content: '${entry.key} melebihi ${entry.value} karakter.',
          isError: true,
        );
      }
    }
    return null;
  }

  _AllowlistCheck _validateAllowlist(Map<String, dynamic> args) {
    if (!args.containsKey('tool_allowlist')) return const _AllowlistCheck();
    final raw = args['tool_allowlist'];
    if (raw is! List || raw.any((e) => e is! String)) {
      return const _AllowlistCheck(
        error: ToolResult(
          callId: '',
          content: 'tool_allowlist wajib berupa daftar string.',
          isError: true,
        ),
      );
    }
    final names = <String>[];
    for (final item in raw) {
      final name = (item as String).trim();
      if (name.isEmpty || names.contains(name)) continue;
      if (!_hasTool(name)) {
        return _AllowlistCheck(
          error: ToolResult(
            callId: '',
            content:
                'tool_allowlist ditolak (fail-closed): tool "$name" tidak '
                'terdaftar di registry runtime.',
            isError: true,
          ),
        );
      }
      names.add(name);
      if (names.length > _maxAllowlist) {
        return const _AllowlistCheck(
          error: ToolResult(
            callId: '',
            content: 'tool_allowlist maks $_maxAllowlist tool.',
            isError: true,
          ),
        );
      }
    }
    return _AllowlistCheck(names: List.unmodifiable(names));
  }

  String? _optionalString(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

class _AllowlistCheck {
  const _AllowlistCheck({this.error, this.names});

  final ToolResult? error;
  final List<String>? names;
}
