part of 'tiko_runtime.dart';

/// docs/20 §6 item 1 — consent ledger khusus data training AI lokal.
/// Berbeda dari [PluginConsentStore] (izin kapabilitas plugin), ledger ini
/// mengatur pemakaian data user (chat, memory, file) sebagai bahan dataset
/// training. Default **fail-closed**: scope yang belum diberi izin dianggap
/// ditolak. Setiap perubahan tercatat pada audit log (maks 500 entri
/// terakhir), dan persetujuan dapat ditarik kapan saja (docs/20 [27], [28]).
///
/// Store persisten (JSON, tulis atomik tmp+rename) di
/// `<dataDir>/training_consent.json`.
class TrainingConsentLedger {
  TrainingConsentLedger({required String path}) : _path = path;

  /// Sumber data yang dikenal: percakapan chat, memori agent, file user.
  static const Set<String> knownScopes = {'chat', 'memory', 'files'};

  /// Batas panjang audit log yang dipertahankan di file.
  static const int maxAuditEntries = 500;

  final String _path;
  final Map<String, bool> _scopes = {};
  final List<Map<String, String>> _audit = [];

  String get path => _path;

  /// Scope yang tidak dikenal ditolak (fail-closed), bukan diasumsikan off.
  void _checkScope(String scope) {
    if (!knownScopes.contains(scope)) {
      throw ArgumentError.value(
        scope,
        'scope',
        'scope tidak dikenal; yang valid: ${knownScopes.join(', ')}',
      );
    }
  }

  /// Muat store dari disk. Fail-soft: file korup dianggap tanpa consent
  /// (semua scope default ditolak) dan tidak melempar error.
  Future<void> load() async {
    _scopes.clear();
    _audit.clear();
    final file = File(_path);
    if (!await file.exists()) return;
    try {
      final json =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final scopes = json['scopes'];
      if (scopes is Map<String, dynamic>) {
        scopes.forEach((scope, value) {
          if (!knownScopes.contains(scope)) return;
          if (value is bool) _scopes[scope] = value;
        });
      }
      final audit = json['audit'];
      if (audit is List<dynamic>) {
        for (final item in audit) {
          if (item is! Map<String, dynamic>) continue;
          _audit.add({
            'ts': item['ts']?.toString() ?? '',
            'action': item['action']?.toString() ?? '',
            'scope': item['scope']?.toString() ?? '',
            'actor': item['actor']?.toString() ?? '',
          });
        }
        if (_audit.length > maxAuditEntries) {
          _audit.removeRange(0, _audit.length - maxAuditEntries);
        }
      }
    } on FormatException {
      _scopes.clear();
      _audit.clear();
    }
  }

  /// True hanya bila scope eksplisit diberi izin (default false).
  bool isAllowed(String scope) {
    _checkScope(scope);
    return _scopes[scope] == true;
  }

  /// Salinan status scope (read-only).
  Map<String, bool> get scopes => Map<String, bool>.unmodifiable(_scopes);

  /// Salinan audit log (read-only, urut kronologis).
  List<Map<String, String>> get audit =>
      List<Map<String, String>>.unmodifiable(_audit);

  /// Beri izin scope. [actor] mencatat siapa yang memberi izin.
  Future<void> grant(String scope, {String actor = 'user'}) =>
      _set(scope, true, actor);

  /// Tarik izin scope. Menarik izin tidak menghapus entri audit.
  Future<void> revoke(String scope, {String actor = 'user'}) =>
      _set(scope, false, actor);

  Future<void> _set(String scope, bool value, String actor) async {
    _checkScope(scope);
    _scopes[scope] = value;
    _audit.add({
      'ts': DateTime.now().toUtc().toIso8601String(),
      'action': value ? 'grant' : 'revoke',
      'scope': scope,
      'actor': actor,
    });
    if (_audit.length > maxAuditEntries) {
      _audit.removeRange(0, _audit.length - maxAuditEntries);
    }
    await _persist();
  }

  /// Ringkasan status untuk CLI/UI.
  Map<String, dynamic> status() {
    return {
      'path': _path,
      'scopes': Map<String, bool>.of(_scopes),
      'audit_tail': _audit.length > 10 ? _audit.sublist(_audit.length - 10) : _audit,
    };
  }

  Future<void> _persist() async {
    final file = File(_path);
    await file.parent.create(recursive: true);
    final tmp = File('$_path.${DateTime.now().microsecondsSinceEpoch}.${_runtimeTmpSeq++}.tmp');
    final orderedScopes = <String, bool>{
      for (final scope in knownScopes.toList()..sort())
        scope: _scopes[scope] == true,
    };
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ')
          .convert({'scopes': orderedScopes, 'audit': _audit}),
    );
    await tmp.rename(file.path);
  }
}
