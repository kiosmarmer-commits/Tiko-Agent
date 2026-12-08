import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:crypto/crypto.dart' as crypto;

/// Cross-session messaging dua arah (paritas Claude Code; docs/26 §P4):
/// sesi aktif dapat mengirim pesan ke sesi lain yang masih berjalan, dan
/// pesan masuk di-inject otomatis ke konteks turn berikutnya sesi target.
///
/// Kontrak:
/// - Persist JSONL per sesi target di `<dataDir>/session_messages/`; nama
///   file disanitasi (hanya [A-Za-z0-9._-], selain itu di-hash) untuk
///   mencegah path escape — pola sama dengan HandoffNoteStore.
/// - Pesan di-clamp ke [maxMessageChars] (terpotong, tidak melempar) dan
///   antrian per sesi dibatasi [maxQueue] (paling lama dibuang).
/// - [drain] atomik per pemanggil: pesan yang sudah diambil tidak muncul
///   lagi (file dihapus setelah dibaca) — pesan tidak pernah dobel.
/// - Sesi mengirim ke dirinya sendiri ditolak (anti-loop).
class SessionMessageBus {
  SessionMessageBus({required this.dir, this.maxMessageChars = 2000})
      : maxQueue = 20;

  final String dir;
  final int maxMessageChars;

  /// Batas antrian per sesi target; kelebihan dibuang dari depan (terlama).
  final int maxQueue;

  /// Kirim pesan lintas sesi. Return ringkasan {delivered, queue}.
  Map<String, dynamic> send({
    required String fromSession,
    required String toSession,
    required String message,
  }) {
    final from = fromSession.trim();
    final to = toSession.trim();
    final text = message.trim();
    if (to.isEmpty) {
      throw ArgumentError('sesi target wajib diisi');
    }
    if (text.isEmpty) {
      throw ArgumentError('pesan wajib diisi');
    }
    if (from == to) {
      throw ArgumentError('pesan lintas sesi tidak boleh ke sesi sendiri');
    }
    final clamped = text.length > maxMessageChars
        ? '${text.substring(0, maxMessageChars)}…'
        : text;
    final file = File('${dir.isNotEmpty ? dir : '.'}/${_fileName(to)}');
    file.parent.createSync(recursive: true);
    final lines = file.existsSync()
        ? file.readAsLinesSync().where((l) => l.trim().isNotEmpty).toList()
        : <String>[];
    final entry = jsonEncode({
      'from': from,
      'message': clamped,
      'sent_at': DateTime.now().toUtc().toIso8601String(),
    });
    lines.add(entry);
    while (lines.length > maxQueue) {
      lines.removeAt(0);
    }
    file.writeAsStringSync('${lines.join('\n')}\n');
    return {'delivered': true, 'to_session': to, 'queue': lines.length};
  }

  /// Ambil dan HAPUS semua pesan untuk [sessionId] (atomik sekali baca).
  List<SessionInboxMessage> drain(String sessionId) {
    final file = File('${dir.isNotEmpty ? dir : '.'}/${_fileName(sessionId)}');
    if (!file.existsSync()) return const [];
    final messages = <SessionInboxMessage>[];
    for (final line in file.readAsLinesSync()) {
      if (line.trim().isEmpty) continue;
      try {
        final raw = jsonDecode(line) as Map<String, dynamic>;
        messages.add(SessionInboxMessage(
          fromSession: '${raw['from'] ?? ''}',
          message: '${raw['message'] ?? ''}',
          sentAt: DateTime.tryParse('${raw['sent_at'] ?? ''}'),
        ));
      } on FormatException {
        // Baris korup dilewati — pesan lain tetap terkirim.
      }
    }
    // Drain = hapus file agar pesan tidak dobel di turn berikutnya.
    try {
      file.deleteSync();
    } on FileSystemException {
      // best-effort: pesan bisa dobel bila delete gagal, lebih baik dari
      // kehilangan pesan.
    }
    return messages;
  }

  /// Blok prompt inbox untuk sesi; null bila kosong.
  String? inboxBlock(String sessionId) {
    final messages = drain(sessionId);
    if (messages.isEmpty) return null;
    final buf = StringBuffer()
      ..writeln('[PESAN ANTAR-SESI] Pesan berikut dikirim sesi lain untukmu:');
    for (final m in messages) {
      buf.writeln('- (dari ${m.fromSession}) ${m.message}');
    }
    return buf.toString();
  }

  /// Nama file disanitasi: hanya [A-Za-z0-9._-], selain itu di-hash.
  String _fileName(String sessionId) {
    final safe = sessionId.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '');
    if (safe == sessionId && safe.isNotEmpty) return 'msg-$safe.jsonl';
    return 'msg-${crypto.sha256.convert(utf8.encode(sessionId)).toString().substring(0, 16)}.jsonl';
  }
}

/// Satu pesan lintas sesi yang sudah di-drain.
class SessionInboxMessage {
  const SessionInboxMessage({
    required this.fromSession,
    required this.message,
    this.sentAt,
  });

  final String fromSession;
  final String message;
  final DateTime? sentAt;
}

/// `send_session_message` — kirim pesan dari sesi aktif ke sesi lain yang
/// masih berjalan (paritas Claude Code cross-session messaging).
class SendSessionMessageTool implements Tool {
  SendSessionMessageTool(this.bus);

  final SessionMessageBus bus;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'send_session_message',
        description:
            'Kirim pesan ke sesi Tiko lain yang masih berjalan (terlihat di '
            'turn berikutnya sesi target). Argumen: to_session (id sesi), '
            'message. Tidak bisa ke sesi sendiri.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'to_session': {'type': 'string'},
            'message': {'type': 'string', 'maxLength': 2000},
          },
          'required': ['to_session', 'message'],
        },
        risk: 'low',
        timeoutSec: 15,
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final to = (args['to_session'] as String?)?.trim() ?? '';
    final message = (args['message'] as String?)?.trim() ?? '';
    try {
      final result = bus.send(
        fromSession: ctx.session.id,
        toSession: to,
        message: message,
      );
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'success': true,
          ...result,
          'hint': 'Pesan akan tampil di turn berikutnya sesi target.',
        }),
      );
    } on ArgumentError catch (e) {
      return ToolResult(callId: '', content: '${e.message}', isError: true);
    }
  }
}
