// Moderasi chat (roadmap mandiri 2026-12) — dua lapis: (1) heuristik
// deterministik (flood, link-spam, banned words, caps, karakter berulang);
// (2) classifier LLM opsional (di-inject, opt-in, fail-soft). Kebijakan
// aksi fail-closed: delete otomatis HANYA untuk chat di allowlist
// auto-delete; di luar itu keputusan = escalate (dicatat, tidak dihapus).
// Ledger append-only JSONL untuk audit + digest harian.
import 'dart:convert';
import 'dart:io';

/// Label keputusan moderasi (terburuk menang saat menggabungkan dua lapis).
enum ModerationLabel { ok, warn, spam, toxic }

/// Aksi yang diminta moderator atas satu pesan.
enum ModerationAction { allow, delete, deleteAndWarn, escalate }

class ModerationDecision {
  const ModerationDecision({
    required this.label,
    required this.action,
    required this.reasons,
    this.note,
  });

  final ModerationLabel label;
  final ModerationAction action;
  final List<String> reasons;

  /// Catatan jujur (mis. classifier gagal → lapis-1 saja).
  final String? note;

  Map<String, dynamic> toJson() => {
        'label': label.name,
        'action': action.name,
        'reasons': reasons,
        if (note != null) 'note': note,
      };
}

class ChatModerationConfig {
  const ChatModerationConfig({
    this.bannedWords = const [],
    this.maxLinks = 3,
    this.floodWindow = const Duration(seconds: 10),
    this.floodMaxMessages = 5,
    this.autoDeleteChats = const [],
    this.warnText = '⚠️ Pesan Anda dihapus oleh moderasi otomatis.',
    this.maxTextChars = 8000,
  });

  /// Kata terlarang (pencocokan kata utuh, case-insensitive).
  final List<String> bannedWords;

  /// Maks tautan per pesan sebelum dianggap link-spam.
  final int maxLinks;

  /// Jendela flood: lebih dari [floodMaxMessages] pesan dalam jendela ini
  /// dari user yang sama di chat yang sama → spam.
  final Duration floodWindow;
  final int floodMaxMessages;

  /// Chat ID yang mengizinkan delete otomatis (fail-closed: kosong berarti
  /// moderasi hanya mencatat + escalate, tidak pernah menghapus).
  final List<String> autoDeleteChats;

  final String warnText;
  final int maxTextChars;
}

/// Moderator dua lapis. [classifier] (opsional) menerima teks dan
/// mengembalikan salah satu dari `ok|warn|spam|toxic` — di-inject runtime
/// (LLM auxiliar); error/label tak dikenal diabaikan fail-soft.
class ChatModerator {
  ChatModerator({
    this.config = const ChatModerationConfig(),
    Future<String?> Function(String text)? classifier,
    ModerationLedger? ledger,
    DateTime Function()? now,
  })  : _classifier = classifier,
        _ledger = ledger,
        _now = now ?? DateTime.now;

  final ChatModerationConfig config;
  final Future<String?> Function(String text)? _classifier;
  final ModerationLedger? _ledger;
  final DateTime Function() _now;

  /// Key flood: chat|user → timestamp epoch detik (in-memory; restart
  /// mengosongkan — dicatat jujur di digest, bukan klaim durable).
  final Map<String, List<int>> _flood = {};

  Future<ModerationDecision> inspect({
    required String chatId,
    required String userId,
    required String text,
  }) async {
    final reasons = <String>[];
    var label = ModerationLabel.ok;

    if (text.trim().isEmpty) {
      return const ModerationDecision(
          label: ModerationLabel.ok, action: ModerationAction.allow, reasons: []);
    }
    final clipped =
        text.length > config.maxTextChars ? text.substring(0, config.maxTextChars) : text;

    // Lapis 1 — deterministik.
    if (_floodCheck(chatId, userId)) {
      reasons.add('flood: >${config.floodMaxMessages} pesan/'
          '${config.floodWindow.inSeconds}s');
      label = ModerationLabel.spam;
    }
    final links = RegExp(r'https?://').allMatches(clipped).length;
    if (links > config.maxLinks) {
      reasons.add('link-spam: $links tautan (maks ${config.maxLinks})');
      if (label.index < ModerationLabel.spam.index) {
        label = ModerationLabel.spam;
      }
    }
    final lower = clipped.toLowerCase();
    for (final word in config.bannedWords) {
      final w = word.trim().toLowerCase();
      if (w.isEmpty) continue;
      if (RegExp('\\b${RegExp.escape(w)}\\b').hasMatch(lower)) {
        reasons.add('banned-word: $w');
        label = ModerationLabel.toxic;
        break;
      }
    }
    final letters = clipped.replaceAll(RegExp(r'[^A-Za-z]'), '');
    if (letters.length > 20 &&
        letters.replaceAll(RegExp(r'[^A-Z]'), '').length / letters.length > 0.8) {
      reasons.add('caps: >80% huruf besar');
      if (label.index < ModerationLabel.warn.index) {
        label = ModerationLabel.warn;
      }
    }
    if (RegExp(r'(.)\1{9,}').hasMatch(clipped)) {
      reasons.add('repeated: karakter berulang >10x');
      if (label.index < ModerationLabel.spam.index) {
        label = ModerationLabel.spam;
      }
    }

    // Lapis 2 — classifier LLM (opt-in, fail-soft). Dilewati bila lapis-1
    // sudah spam/toxic (label tak bisa lebih buruk — hemat panggilan LLM).
    String? note;
    if (_classifier != null && label.index < ModerationLabel.spam.index) {
      try {
        final raw = (await _classifier(clipped).timeout(
          const Duration(seconds: 15),
        ))?.trim().toLowerCase();
        final cLabel = switch (raw) {
          'ok' => ModerationLabel.ok,
          'warn' => ModerationLabel.warn,
          'spam' => ModerationLabel.spam,
          'toxic' => ModerationLabel.toxic,
          _ => null,
        };
        if (cLabel != null && cLabel.index > label.index) {
          label = cLabel;
          reasons.add('classifier: ${cLabel.name}');
        }
      } catch (e) {
        note = 'classifier gagal (fail-soft, lapis-1 saja): $e';
      }
    }

    // Kebijakan aksi — fail-closed.
    ModerationAction action;
    if (label == ModerationLabel.ok) {
      action = ModerationAction.allow;
    } else if ((label == ModerationLabel.spam || label == ModerationLabel.toxic) &&
        config.autoDeleteChats.contains(chatId)) {
      action = ModerationAction.deleteAndWarn;
    } else {
      action = ModerationAction.escalate;
    }

    final decision = ModerationDecision(
      label: label,
      action: action,
      reasons: reasons,
      note: note,
    );
    if (label != ModerationLabel.ok) {
      _ledger?.record({
        'ts': _now().toUtc().toIso8601String(),
        'chat_id': chatId,
        'user_id': userId,
        'label': label.name,
        'action': action.name,
        'reasons': reasons,
        'excerpt': clipped.length > 200 ? clipped.substring(0, 200) : clipped,
      });
    }
    return decision;
  }

  bool _floodCheck(String chatId, String userId) {
    final key = '$chatId|$userId';
    final nowSec = _now().millisecondsSinceEpoch ~/ 1000;
    final windowSec = config.floodWindow.inSeconds;
    final events = _flood.putIfAbsent(key, () => <int>[])..add(nowSec);
    events.retainWhere((t) => t > nowSec - windowSec);
    return events.length > config.floodMaxMessages;
  }
}

/// Ledger moderasi append-only JSONL (audit + digest). Korup di satu baris
/// tidak menggugurkan baris lain (fail-soft yang disengaja).
class ModerationLedger {
  ModerationLedger({required this.path, DateTime Function()? now})
      : _now = now ?? DateTime.now;

  final String path;

  /// Jam untuk jendela [digest] — dapat di-inject agar deterministik
  /// (pengujian/replay); default jam dinding riil.
  final DateTime Function() _now;

  void record(Map<String, dynamic> entry) {
    try {
      File(path).parent.createSync(recursive: true);
      File(path).writeAsStringSync(
        '${jsonEncode(entry)}\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      // best-effort: kegagalan tulis audit tidak boleh menjatuhkan gateway
    }
  }

  List<Map<String, dynamic>> recent({int limit = 50}) {
    final file = File(path);
    if (!file.existsSync()) return const [];
    final lines = file.readAsLinesSync();
    final out = <Map<String, dynamic>>[];
    for (final line in lines.reversed) {
      if (out.length >= limit) break;
      if (line.trim().isEmpty) continue;
      try {
        final decoded = jsonDecode(line);
        if (decoded is Map<String, dynamic>) out.add(decoded);
      } catch (_) {
        continue; // baris korup dilompati
      }
    }
    return out;
  }

  /// Ringkasan hitungan per label dalam [window] terakhir (untuk digest).
  Map<String, int> digest({Duration window = const Duration(hours: 24)}) {
    final cutoff = _now().toUtc().subtract(window);
    final counts = <String, int>{};
    for (final entry in recent(limit: 1000)) {
      final ts = entry['ts']?.toString();
      if (ts != null) {
        final at = DateTime.tryParse(ts);
        if (at != null && at.isBefore(cutoff)) continue;
      }
      final label = entry['label']?.toString() ?? 'unknown';
      counts[label] = (counts[label] ?? 0) + 1;
    }
    return counts;
  }
}
