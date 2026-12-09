/// Kebijakan egress jaringan per-tool (fail-closed, opt-in).
///
/// Operator mendefinisikan aturan di `security.egress` pada config:
/// per-tool boleh dibatasi ke daftar host (allowlist), diblokir penuh,
/// atau mengikuti mode default. Tanpa config, [EgressPolicy.isEmpty]
/// true dan TIDAK ada perubahan perilaku (kompatibel additive).
///
/// Semantik pencocokan host (lowercase, port diabaikan):
/// - `example.com`     → cocok `example.com` dan semua subdomainnya
/// - `.example.com`    → sama dengan `example.com` (apex + subdomain)
/// - `*.example.com`   → hanya subdomain `example.com` (bukan apex)
///
/// Urutan evaluasi: URL invalid / skema non-HTTP → tolak; host kena
/// `globalDenyHosts` → tolak; rule tool (`*` berlaku untuk semua tool):
/// `blockAll` → tolak; ada allowlist → host harus cocok salah satu; tanpa
/// rule → ikut [defaultMode] (`deny` berarti semua tool tanpa rule
/// diblokir dari jaringan).
library;

/// Mode default untuk tool tanpa rule eksplisit.
enum EgressMode { allow, deny }

/// Aturan egress untuk satu tool.
class EgressToolRule {
  const EgressToolRule({this.blockAll = false, this.allowHosts = const []});

  /// true = tool ini diblokir dari seluruh jaringan.
  final bool blockAll;

  /// Allowlist host (pola lihat doc library). Kosong + !blockAll berarti
  /// tool mengikuti evaluasi global saja (semua host diizinkan).
  final List<String> allowHosts;
}

class EgressPolicy {
  const EgressPolicy({
    this.defaultMode = EgressMode.allow,
    this.rules = const {},
    this.globalDenyHosts = const [],
  });

  final EgressMode defaultMode;

  /// Rule per nama tool; kunci `*` berlaku untuk semua tool tanpa rule.
  final Map<String, EgressToolRule> rules;

  /// Host yang selalu diblokir untuk semua tool (mis. metadata internal).
  final List<String> globalDenyHosts;

  /// true bila tidak ada konfigurasi sama sekali → pemanggil boleh lewati
  /// pemeriksaan (nol overhead, nol perubahan perilaku).
  bool get isEmpty =>
      defaultMode == EgressMode.allow &&
      rules.isEmpty &&
      globalDenyHosts.isEmpty;

  /// null = diizinkan; String = alasan penolakan (bahasa Indonesia).
  String? check(String tool, String url) {
    Uri uri;
    try {
      uri = Uri.parse(url.trim());
    } on FormatException {
      return 'Egress: URL tidak valid';
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      return 'Egress: skema tidak diizinkan: ${uri.scheme}';
    }
    final host = uri.host.toLowerCase();
    if (host.isEmpty) return 'Egress: host kosong';

    for (final pattern in globalDenyHosts) {
      if (_hostMatches(host, pattern)) {
        return 'Egress: host $host ada di daftar blokir global';
      }
    }

    final rule = rules[tool] ?? rules['*'];
    if (rule == null) {
      if (defaultMode == EgressMode.deny) {
        return 'Egress: tool "$tool" tidak punya rule dan default=deny';
      }
      return null;
    }
    if (rule.blockAll) {
      return 'Egress: tool "$tool" diblokir penuh oleh kebijakan';
    }
    if (rule.allowHosts.isEmpty) return null;
    final ok = rule.allowHosts.any((p) => _hostMatches(host, p));
    if (!ok) {
      return 'Egress: host $host tidak ada allowlist tool "$tool"';
    }
    return null;
  }

  /// Pencocokan host terhadap satu pola (sudah lowercase).
  static bool _hostMatches(String host, String rawPattern) {
    var pattern = rawPattern.trim().toLowerCase();
    if (pattern.startsWith('*.')) {
      final base = pattern.substring(2);
      return host.endsWith('.$base') && host != base;
    }
    if (pattern.startsWith('.')) {
      final base = pattern.substring(1);
      return host == base || host.endsWith('.$base');
    }
    return host == pattern || host.endsWith('.$pattern');
  }
}
