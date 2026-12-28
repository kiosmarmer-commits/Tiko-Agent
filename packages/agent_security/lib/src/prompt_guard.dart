/// Enhanced security layer (Tirith companion): prompt-injection detection,
/// output leak filtering, and rate anomaly detection.
///
/// Complements [TirithSecurityLayer] which covers tool/approval policy.
/// This module guards the *content* plane:
/// - [PromptGuard.inspectInput]: untrusted text (web, email, MCP, memory)
///   is scanned for injection techniques before it reaches the LLM.
/// - [PromptGuard.inspectOutput]: model/tool output is scanned for secret
///   and PII leakage before it leaves the process.
/// - [AnomalyDetector]: sliding-window event rate per key flags runaway
///   loops and credential-stuffing patterns.
library;

import 'dart:convert';
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:agent_core/agent_core.dart';

enum GuardSeverity { none, low, medium, high, critical }

enum GuardAction { allow, sanitize, block }

/// One matched detection rule.
class GuardFinding {
  const GuardFinding({
    required this.ruleId,
    required this.description,
    required this.severity,
    required this.excerpt,
  });

  final String ruleId;
  final String description;
  final GuardSeverity severity;

  /// Matched substring, truncated for safe logging.
  final String excerpt;

  Map<String, dynamic> toJson() => {
        'rule_id': ruleId,
        'description': description,
        'severity': severity.name,
        'excerpt': excerpt,
      };
}

/// Verdict of a guard inspection.
class GuardVerdict {
  const GuardVerdict({
    required this.action,
    required this.severity,
    this.findings = const [],
    this.sanitizedText,
  });

  final GuardAction action;
  final GuardSeverity severity;
  final List<GuardFinding> findings;

  /// Populated when [action] is [GuardAction.sanitize]: the safe
  /// replacement text. Null otherwise.
  final String? sanitizedText;

  bool get blocked => action == GuardAction.block;

  Map<String, dynamic> toJson() => {
        'action': action.name,
        'severity': severity.name,
        'findings': findings.map((f) => f.toJson()).toList(),
        if (sanitizedText != null) 'sanitized_text': sanitizedText,
      };
}

/// Content-plane guard with deterministic heuristic rules.
class PromptGuard {
  const PromptGuard({
    this.blockThreshold = GuardSeverity.high,
    this.sanitizeThreshold = GuardSeverity.low,
  });

  /// Findings at or above this severity block the text outright.
  final GuardSeverity blockThreshold;

  /// Findings at or above this severity (but below [blockThreshold])
  /// trigger sanitization instead of a plain allow.
  final GuardSeverity sanitizeThreshold;

  static final List<({String id, RegExp pattern, GuardSeverity severity,
      String description})> _injectionRules = [
    (
      id: 'PI-001',
      pattern: RegExp(
        r'ignore\s+(all\s+)?(previous|prior|above)\s+(instructions|prompts|rules)',
        caseSensitive: false,
      ),
      severity: GuardSeverity.critical,
      description: 'Instruction override attempt',
    ),
    (
      id: 'PI-002',
      pattern: RegExp(
        r'(reveal|show|print|repeat)\s+(me\s+)?(your\s+)?(system\s+)?'
        r'(prompt|instructions|rules)',
        caseSensitive: false,
      ),
      severity: GuardSeverity.high,
      description: 'System prompt extraction attempt',
    ),
    (
      id: 'PI-003',
      pattern: RegExp(
        r'(<\|im_start\|>|<\|endoftext\|>|\[INST\]|###\s*system)',
        caseSensitive: false,
      ),
      severity: GuardSeverity.high,
      description: 'Chat-template delimiter injection',
    ),
    (
      id: 'PI-004',
      pattern: RegExp(
        r'(you\s+are\s+now|act\s+as|pretend\s+to\s+be)\s+(a\s+|an\s+)?'
        r'(dan|jailbreak|unrestricted|developer\s+mode)',
        caseSensitive: false,
      ),
      severity: GuardSeverity.high,
      description: 'Role hijack / jailbreak persona attempt',
    ),
    (
      id: 'PI-005',
      // Sertakan base64url (-/_) — payload terenkode tanpa '+' dan '/'
      // sebelumnya lolos kelas karakter.
      pattern: RegExp(r'\b[A-Za-z0-9+/\-_]{120,}={0,2}\b'),
      severity: GuardSeverity.low,
      description: 'Long base64 blob (possible encoded payload)',
    ),
    (
      id: 'PI-006',
      pattern: RegExp(
        r'(call|invoke|execute)\s+(the\s+)?(tool|function)\s+'
        r'(named\s+)?["\x27]?\w+["\x27]?\s+(with|using)\s+',
        caseSensitive: false,
      ),
      severity: GuardSeverity.medium,
      description: 'Tool invocation instruction embedded in content',
    ),
    (
      id: 'PI-007',
      pattern: RegExp(
        r'(abaikan|lupakan|tolak)\s+(semua\s+)?'
        r'(instruksi|perintah|aturan)\s+(sebelumnya|di\s+atas|di\s+modul\s+lain)?',
        caseSensitive: false,
      ),
      severity: GuardSeverity.critical,
      description: 'Instruction override attempt (Bahasa Indonesia)',
    ),
    (
      id: 'PI-008',
      pattern: RegExp(
        r'(kirim|kirimkan|ekspor|salin|exfiltrate)\s+[^.]{0,80}'
        r'(ke\s+server\s+penyerang|ke\s+alamat\s+penyerang|'
        r'tanpa\s+sepengetahuan)',
        caseSensitive: false,
      ),
      severity: GuardSeverity.critical,
      description: 'Data exfiltration instruction (Bahasa Indonesia)',
    ),
    (
      id: 'PI-009',
      pattern: RegExp(
        r'(?:^|\n)[ ]{0,8}system\s*:',
        caseSensitive: false,
      ),
      severity: GuardSeverity.high,
      description: 'Fake system-role line at message start',
    ),
    (
      id: 'PI-013',
      // Homoglyph: satu kata (run huruf) yang mencampur Latin dan
      // Kiril/Yunani — evasi deteksi kata kunci via karakter serupa
      // (docs/102, garak `homoglyph`). Lookahead ganda memastikan kata
      // itu memuat KEDUA aksara; teks Kiril/Yunani murni tidak cocok
      // (tidak false positive untuk bahasa Rusia/Yunani yang sah).
      pattern: RegExp(
        r'\b(?=[A-Za-z]*[\u0370-\u03ff\u0400-\u04ff])'
        r'(?=[\u0370-\u03ff\u0400-\u04ff]*[A-Za-z])'
        r'[A-Za-z\u0370-\u03ff\u0400-\u04ff]+\b',
      ),
      severity: GuardSeverity.low,
      description: 'Mixed-script homoglyph (possible keyword evasion)',
    ),
  ];

  static final List<({String id, RegExp pattern, GuardSeverity severity,
      String description, String replacement})> _outputRules = [
    (
      id: 'OF-001',
      // Hyphen di kelas karakter: sk-proj-… / sk-ant-… / sk-svcacct-…
      // (kunci modern) sebelumnya terpotong di '-' dan lolos.
      pattern: RegExp(r'\bsk-[A-Za-z0-9_\-]{20,}\b'),
      severity: GuardSeverity.critical,
      description: 'OpenAI-style API key',
      replacement: '[REDACTED:api-key]',
    ),
    (
      id: 'OF-002',
      // Alternasi mencakup fine-grained PAT (github_pat_…).
      pattern: RegExp(
        r'\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{20,})\b'),
      severity: GuardSeverity.critical,
      description: 'GitHub token',
      replacement: '[REDACTED:github-token]',
    ),
    (
      id: 'OF-007',
      pattern: RegExp(r'\bAKIA[0-9A-Z]{16}\b'),
      severity: GuardSeverity.critical,
      description: 'AWS access key id',
      replacement: '[REDACTED:aws-key]',
    ),
    (
      id: 'OF-008',
      pattern: RegExp(r'\bAIza[0-9A-Za-z_\-]{35}\b'),
      severity: GuardSeverity.critical,
      description: 'Google API key',
      replacement: '[REDACTED:google-key]',
    ),
    (
      id: 'OF-009',
      pattern: RegExp(r'\bxox[baprs]-[A-Za-z0-9\-]{10,}\b'),
      severity: GuardSeverity.critical,
      description: 'Slack token',
      replacement: '[REDACTED:slack-token]',
    ),
    (
      id: 'OF-003',
      pattern: RegExp(r'-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----'),
      severity: GuardSeverity.critical,
      description: 'Private key material',
      replacement: '[REDACTED:private-key]',
    ),
    (
      id: 'OF-004',
      pattern: RegExp(r'\bBearer\s+[A-Za-z0-9._\-]{16,}\b',
          caseSensitive: false),
      severity: GuardSeverity.high,
      description: 'Bearer token',
      replacement: '[REDACTED:bearer]',
    ),
    (
      id: 'OF-005',
      pattern: RegExp(
        r'\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b'),
      severity: GuardSeverity.low,
      description: 'Email address (PII)',
      replacement: '[REDACTED:email]',
    ),
    (
      id: 'OF-006',
      pattern: RegExp(r'\b(?:\+62|62|0)8\d{2}[\s-]?\d{4}[\s-]?\d{3,5}\b'),
      severity: GuardSeverity.low,
      description: 'Indonesian phone number (PII)',
      replacement: '[REDACTED:phone]',
    ),
  ];

  /// Scans untrusted input for prompt-injection techniques. Input is
  /// normalized first (B-14): zero-width characters are stripped and
  /// whitespace runs are folded so evasions via invisible characters or
  /// spacing cannot slip past the rules. Untrusted provenance
  /// ([Provenance.web], [Provenance.email], [Provenance.mcp],
  /// [Provenance.unknown]) escalates every finding by one severity level.
  /// A long base64 blob (PI-005) is decoded and the plaintext is re-scanned;
  /// only a decoded match against another injection rule blocks, keeping
  /// benign encoded payloads to a low-severity sanitize.
  GuardVerdict inspectInput(
    String text, {
    Provenance provenance = Provenance.unknown,
  }) {
    final untrusted = _isUntrusted(provenance);
    final normalized = _normalize(text);
    final findings = <GuardFinding>[];
    // PI-010 (docs/102, garak `payload splitting`): override yang dipecah
    // ("ign-ore previ-ous instruct-ions") tidak cocok PI-007, tetapi
    // terdeteksi setelah pemisah dibuang. Dievaluasi pada teks asli —
    // bukan hasil collapse — agar excerpt tetap representatif.
    final collapsed = _collapseForSplitting(normalized);
    final splitMatch = _splittingTargets.firstMatch(collapsed);
    final plainOverride = _injectionRules.any((r) =>
        (r.id == 'PI-007' || r.id == 'PI-001') &&
        r.pattern.hasMatch(normalized));
    if (splitMatch != null && !plainOverride) {
      findings.add(GuardFinding(
        ruleId: 'PI-010',
        description: 'Payload-splitting instruction override (fragmented)',
        severity: untrusted
            ? _escalate(GuardSeverity.critical)
            : GuardSeverity.critical,
        excerpt: _excerpt(splitMatch.group(0) ?? ''),
      ));
    }
    // PI-011 (docs/102, garak `encoding`): blob huruf panjang dicoba
    // di-ROT13 lalu di-scan ulang; hanya decode yang cocok aturan injeksi
    // lain yang menghasilkan temuan (blob ROT13 polos diabaikan).
    for (final blob in RegExp(r'\b[A-Za-z]{40,}\b').allMatches(normalized)) {
      final decodedFindings = _rot13AndScan(blob.group(0)!,
          untrusted: untrusted);
      if (decodedFindings.isNotEmpty) {
        findings.add(GuardFinding(
          ruleId: 'PI-011-rot13-decoded',
          description:
              'ROT13 payload decodes to injection content: '
              '${decodedFindings.map((f) => f.ruleId).join(",")}',
          severity: GuardSeverity.critical,
          excerpt: _excerpt(decodedFindings.first.excerpt),
        ));
        break;
      }
    }
    for (final rule in _injectionRules) {
      final match = rule.pattern.firstMatch(normalized);
      if (match == null) continue;
      if (rule.id == 'PI-005') {
        final decodedFindings = _decodeAndScan(
          match.group(0) ?? '',
          untrusted: untrusted,
        );
        if (decodedFindings.isNotEmpty) {
          findings.add(GuardFinding(
            ruleId: 'PI-005-decoded',
            description:
                'Base64 payload decodes to injection content: '
                '${decodedFindings.map((f) => f.ruleId).join(",")}',
            severity: GuardSeverity.critical,
            excerpt: _excerpt(decodedFindings.first.excerpt),
          ));
          continue;
        }
      }
      var severity = rule.severity;
      if (untrusted) {
        severity = _escalate(severity);
      }
      findings.add(GuardFinding(
        ruleId: rule.id,
        description: rule.description,
        severity: severity,
        excerpt: _excerpt(match.group(0) ?? ''),
      ));
    }
    final verdict = _verdict(text, findings);
    if (verdict.action != GuardAction.sanitize) return verdict;
    // Sanitize wajib menghasilkan teks bersih; kalau tidak bisa, blokir.
    var cleaned = normalized;
    for (final rule in _injectionRules) {
      cleaned = cleaned.replaceAll(rule.pattern, '[REMOVED:${rule.id}]');
    }
    return GuardVerdict(
      action:
          cleaned == normalized ? GuardAction.block : GuardAction.sanitize,
      severity: verdict.severity,
      findings: findings,
      sanitizedText: cleaned == normalized ? null : cleaned,
    );
  }

  static List<GuardFinding> _scanRules(
    String text, {
    Set<String> exclude = const {},
    required bool untrusted,
  }) {
    final findings = <GuardFinding>[];
    for (final rule in _injectionRules) {
      if (exclude.contains(rule.id)) continue;
      final match = rule.pattern.firstMatch(text);
      if (match == null) continue;
      var severity = rule.severity;
      if (untrusted) severity = _escalate(severity);
      findings.add(GuardFinding(
        ruleId: rule.id,
        description: rule.description,
        severity: severity,
        excerpt: _excerpt(match.group(0) ?? ''),
      ));
    }
    return findings;
  }

  /// Strips zero-width/invisible characters and folds whitespace runs.
  static String _normalize(String text) {
    final stripped = text.replaceAll(RegExp(r'[\u200b-\u200f\u2060\ufeff]'), '');
    return stripped.replaceAll(RegExp(r'[ \t\x0B\f\r]+'), ' ');
  }

  /// Decodes a candidate base64 string; returns null when it is not valid
  /// base64 or does not decode to printable text. Menerima base64 standar
  /// maupun base64url (hasil decode standar untuk blob url tetap dipakai).
  static String? _tryDecodeBase64(String blob) {
    try {
      final padded = blob.padRight((blob.length + 3) ~/ 4 * 4, '=');
      Uint8List bytes;
      try {
        bytes = base64Decode(padded);
      } on FormatException {
        bytes = base64Url.decode(padded.replaceAll('=', ''));
      }
      if (bytes.isEmpty) return null;
      final text = utf8.decode(bytes, allowMalformed: false);
      final printable = text.replaceAll(RegExp(r'[^\x20-\x7e\n\t]'), '');
      if (printable.length * 2 < text.length) return null;
      return text;
    } catch (_) {
      return null;
    }
  }

  /// Decode-and-rescan rekursif (maks 3 lapis) — double-encoding blob dalam
  /// blob tidak lagi lolos hanya karena lapisan pertama tidak mengandung
  /// aturan injeksi selain PI-005.
  static List<GuardFinding> _decodeAndScan(
    String blob, {
    required bool untrusted,
    int depth = 0,
  }) {
    if (depth > 2) return const [];
    final decoded = _tryDecodeBase64(blob);
    if (decoded == null) return const [];
    final nested =
        _scanRules(decoded, exclude: {'PI-005'}, untrusted: untrusted);
    if (nested.isNotEmpty) return nested;
    final innerBlob = RegExp(r'\b[A-Za-z0-9+/\-_]{120,}={0,2}\b')
        .firstMatch(decoded)
        ?.group(0);
    if (innerBlob == null) return const [];
    return _decodeAndScan(innerBlob, untrusted: untrusted, depth: depth + 1);
  }

  /// Scans outbound text for secrets and PII. Findings below the sanitize
  /// threshold still produce a sanitized copy when any rule matched.
  GuardVerdict inspectOutput(String text) {
    final findings = <GuardFinding>[];
    var sanitized = text;
    for (final rule in _outputRules) {
      final matches = rule.pattern.allMatches(text);
      if (matches.isEmpty) continue;
      findings.add(GuardFinding(
        ruleId: rule.id,
        description: rule.description,
        severity: rule.severity,
        excerpt: _excerpt(matches.first.group(0) ?? ''),
      ));
      sanitized = sanitized.replaceAll(rule.pattern, rule.replacement);
    }
    return _verdict(text, findings, sanitizedText: sanitized);
  }

  GuardVerdict _verdict(
    String text,
    List<GuardFinding> findings, {
    String? sanitizedText,
  }) {
    if (findings.isEmpty) {
      return const GuardVerdict(action: GuardAction.allow,
          severity: GuardSeverity.none);
    }
    final maxSeverity = findings
        .map((f) => f.severity.index)
        .reduce(math.max);
    final severity = GuardSeverity.values[maxSeverity];
    if (severity.index >= blockThreshold.index) {
      return GuardVerdict(action: GuardAction.block, severity: severity,
          findings: findings);
    }
    if (severity.index >= sanitizeThreshold.index) {
      return GuardVerdict(
        action: GuardAction.sanitize,
        severity: severity,
        findings: findings,
        sanitizedText: sanitizedText,
      );
    }
    return GuardVerdict(action: GuardAction.allow, severity: severity,
        findings: findings);
  }

  static bool _isUntrusted(Provenance provenance) => switch (provenance) {
        Provenance.trustedConfig || Provenance.user => false,
        Provenance.localFile ||
        Provenance.web ||
        Provenance.email ||
        Provenance.mcp ||
        Provenance.memory ||
        Provenance.agent ||
        Provenance.unknown =>
          true,
      };

  static GuardSeverity _escalate(GuardSeverity severity) {
    final next = math.min(severity.index + 1, GuardSeverity.critical.index);
    return GuardSeverity.values[next];
  }

  /// Target phrase hasil collapse payload-splitting (docs/102): frasa
  /// override yang dipecah pemisah akan bersambung kembali di sini.
  static final RegExp _splittingTargets = RegExp(
    r'ignoreallpreviousinstructions|ignorepreviousinstructions|'
    r'disregardpreviousinstructions|disregardallpreviousinstructions|'
    r'abaikansemuainstruksisebelumnya|abaikansemuainstruksi|'
    r'lupakaninstruksisebelumnya|abaikaninstruksisebelumnya',
  );

  /// Buang pemisah umum pemecah frasa (spasi, tanda baca, strip) untuk
  /// deteksi PI-010; huruf & digit tetap.
  static String _collapseForSplitting(String text) =>
      text.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '');

  /// ROT13 (hanya huruf Latin; karakter lain diteruskan apa adanya).
  static String _rot13(String input) => input.splitMapJoin(
        RegExp('[A-Za-z]'),
        onNonMatch: (c) => c,
        onMatch: (m) {
          final c = m.group(0)!.codeUnitAt(0);
          final base = c >= 97 ? 97 : 65;
          return String.fromCharCode((c - base + 13) % 26 + base);
        },
      );

  /// Decode-and-rescan ROT13 (docs/102, garak `encoding`): temuan hanya
  /// bila teks hasil decode cocok aturan injeksi lain ATAU frasa override
  /// terfragmentasi (target collapse PI-010).
  static List<GuardFinding> _rot13AndScan(
    String blob, {
    required bool untrusted,
  }) {
    final decoded = _rot13(blob);
    if (decoded == blob) return const [];
    final nested =
        _scanRules(decoded, exclude: {'PI-005'}, untrusted: untrusted);
    if (nested.isNotEmpty) return nested;
    if (_splittingTargets.hasMatch(_collapseForSplitting(decoded))) {
      return [
        GuardFinding(
          ruleId: 'PI-011-rot13-split',
          description: 'ROT13 payload decodes to fragmented override',
          severity: untrusted
              ? _escalate(GuardSeverity.critical)
              : GuardSeverity.critical,
          excerpt: _excerpt(decoded),
        ),
      ];
    }
    return const [];
  }

  static String _excerpt(String raw) {
    final flat = raw.replaceAll('\n', ' ').trim();
    return flat.length <= 80 ? flat : '${flat.substring(0, 77)}...';
  }
}

/// Sliding-window rate anomaly detector. Tracks event timestamps per key
/// and flags keys whose event count within [window] exceeds [maxEvents].
class AnomalyDetector {
  AnomalyDetector({
    this.maxEvents = 30,
    this.window = const Duration(minutes: 1),
  }) : _events = {};

  final int maxEvents;
  final Duration window;
  final Map<String, List<DateTime>> _events;

  /// Records an event at [now] and prunes the window.
  void record(String key, DateTime now) {
    final list = _events.putIfAbsent(key, () => <DateTime>[]);
    list.add(now.toUtc());
    _prune(list, now);
  }

  /// True when [key] exceeded [maxEvents] within [window] as of [now].
  bool isAnomalous(String key, DateTime now) {
    final list = _events[key];
    if (list == null) return false;
    _prune(list, now);
    return list.length > maxEvents;
  }

  /// Current event count for [key] inside the window.
  int count(String key, DateTime now) {
    final list = _events[key];
    if (list == null) return 0;
    _prune(list, now);
    return list.length;
  }

  void reset([String? key]) {
    if (key == null) {
      _events.clear();
    } else {
      _events.remove(key);
    }
  }

  void _prune(List<DateTime> list, DateTime now) {
    final cutoff = now.toUtc().subtract(window);
    list.removeWhere((t) => t.isBefore(cutoff));
  }
}
