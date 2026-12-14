/// Routing kondisional rule-based (docs/67, parity Portkey
/// `strategy.mode: conditional`): aturan deterministik yang memetakan teks
/// turn ke provider tertentu sebelum router biasa bekerja.
///
/// Prinsip additive (pola docs/64–66):
/// - Default off — tanpa aturan di config, modul tidak dipakai sama sekali.
/// - Fail-open — aturan invalid (regex rusak, tipe salah) diabaikan saat
///   parsing; hasil match yang menunjuk provider tak dikenal ditolak host.
/// - Tanpa pin eksplisit — pin model per sesi/bot selalu menang atas rule.
///
/// Never-raises: [ConditionalRule.matches] dan [ConditionalRouter.match]
/// tidak pernah melempar.
library;

/// Satu aturan kondisional. Semua kriteria bersifat AND; kriteria yang
/// tidak diset dianggap lolos. Rule tanpa kriteria apa pun cocok dengan
/// semuanya (catch-all) — urutan rule menentukan kepastian.
class ConditionalRule {
  ConditionalRule({
    this.id,
    required this.provider,
    this.contains = const [],
    String? regex,
    this.minLen,
    this.maxLen,
  }) : _regex = _compile(regex);

  /// Id opsional untuk observability; null diperbolehkan.
  final String? id;

  /// Id provider tujuan bila rule cocok (divalidasi host sebelum dipakai).
  final String provider;

  /// Semua frasa (case-insensitive) yang wajib ada di teks.
  final List<String> contains;

  /// Pola regex opsional; pola invalid membuat rule tak pernah cocok
  /// (fail-open) alih-alih melempar.
  final RegExp? _regex;

  /// Panjang teks minimum/maximum (inklusif) bila diset.
  final int? minLen;
  final int? maxLen;

  static RegExp? _compile(String? pattern) {
    if (pattern == null || pattern.trim().isEmpty) return null;
    try {
      final re = RegExp(pattern, caseSensitive: false);
      // Paksa kompilasi sekarang (sebagian pattern invalid baru terdeteksi
      // saat eksekusi, bukan saat konstruksi).
      re.hasMatch('');
      return re;
    } catch (_) {
      return null;
    }
  }

  /// True bila teks memenuhi semua kriteria rule. Never-raises: eksekusi
  /// regex yang melempar (pattern eksotis) diperlakukan tidak cocok
  /// (fail-open).
  bool matches(String text) {
    if (minLen != null && text.length < minLen!) return false;
    if (maxLen != null && text.length > maxLen!) return false;
    for (final phrase in contains) {
      if (phrase.trim().isEmpty) continue;
      if (!text.toLowerCase().contains(phrase.toLowerCase())) return false;
    }
    final re = _regex;
    if (re != null) {
      try {
        if (!re.hasMatch(text)) return false;
      } catch (_) {
        return false;
      }
    }
    return true;
  }
}

/// Daftar rule berurutan: rule pertama yang cocok menang.
class ConditionalRouter {
  const ConditionalRouter(this.rules);

  final List<ConditionalRule> rules;

  /// Id provider rule pertama yang cocok, atau null bila tidak ada rule
  /// yang cocok. Never-raises.
  String? match(String text) {
    for (final rule in rules) {
      if (rule.matches(text)) return rule.provider;
    }
    return null;
  }
}
