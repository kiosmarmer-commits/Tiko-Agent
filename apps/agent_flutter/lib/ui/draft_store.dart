import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Persistensi draft composer lintas restart (shared_preferences).
/// Fail-soft: kegagalan storage tidak pernah menggagalkan chat; draft
/// terbatas (jumlah sesi + panjang teks) agar tidak tumbuh tanpa batas.
class DraftStore {
  DraftStore(this._prefs);

  final SharedPreferences _prefs;
  static const _kDrafts = 'chat.drafts';
  static const _maxSessions = 20;
  static const _maxChars = 10000;

  Map<String, String> load() {
    final raw = _prefs.getString(_kDrafts);
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const {};
      return {
        for (final e in decoded.entries)
          if (e.value is String && (e.value as String).isNotEmpty)
            e.key: e.value as String,
      };
    } catch (_) {
      // best-effort
      return const {};
    }
  }

  Future<void> save(Map<String, String> drafts) async {
    try {
      final entries = [
        for (final e in drafts.entries)
          if (e.value.isNotEmpty)
            MapEntry(
              e.key,
              e.value.length > _maxChars
                  ? e.value.substring(0, _maxChars)
                  : e.value,
            ),
      ];
      final limited = entries.length > _maxSessions
          ? entries.sublist(entries.length - _maxSessions)
          : entries;
      await _prefs.setString(_kDrafts, jsonEncode(Map.fromEntries(limited)));
    } catch (_) {
      // best-effort
    }
  }
}
