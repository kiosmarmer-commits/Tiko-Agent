import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;
import 'chat_moderation.dart';
import 'text_split.dart';
import 'stt.dart';
import 'tts.dart';

/// Telegram Bot API long-polling gateway (TASK-05-02).
/// Pure Dart (no televerse) so it runs on server/Termux without Flutter.
class TelegramGateway implements Gateway {
  TelegramGateway({
    required this.token,
    this.stt,
    this.tts,
    this.replyVoice = false,
    this.replyVoiceMaxChars = 1000,
    required this.allowedUserIds,
    this.httpClient,
    this.pollTimeoutSec = 25,
    this.offsetStatePath,
    this.moderator,
  });

  final String token;
  final SttClient? stt;

  /// Balasan suara (docs/86) — provider TTS opsional. Null = audio reply
  /// off (perilaku lama: balasan selalu teks).
  final TtsProvider? tts;

  /// Bila true + [tts] terpasang, balasan ke chat yang pesan terakhirnya
  /// suara/audio dikirim sebagai audio (`sendAudio`); gagal jatuh balik ke
  /// teks (fail-open). Default off.
  final bool replyVoice;

  /// Cap karakter teks untuk jalur audio (docs/86); teks lebih panjang
  /// dikirim sebagai teks biasa.
  final int replyVoiceMaxChars;

  final Set<int> allowedUserIds;
  final http.Client? httpClient;
  final int pollTimeoutSec;

  /// Moderasi chat (opsional). Dipasang SEBELUM filter allowlist sehingga
  /// pesan anggota grup non-allowlist ikut diperiksa; delete/warn hanya
  /// untuk chat di auto-delete allowlist moderator (fail-closed). User
  /// allowlist (operator) dikecualikan dari moderasi.
  final ChatModerator? moderator;

  /// File persistensi offset update (opsional). Bila diset, offset terakhir
  /// yang sudah diproses disimpan atomik (tmp+rename) SETELAH update
  /// selesai diproses, sehingga restart tidak memicu turn duplikat dan
  /// update yang diproses setengah jalan dikirim ulang Telegram (at-least-once).
  final String? offsetStatePath;

  final _inbound = StreamController<InboundMessage>.broadcast();
  final _pendingConfirm = <String, Completer<bool>>{};

  /// Chat id -> pesan terakhir dari chat itu berupa suara/audio? (docs/86).
  /// Bounded LRU (cap 512) — dipakai untuk memutuskan jalur balasan audio.
  final _lastVoiceChat = <String, bool>{};

  /// Button id -> userKey of whoever triggered the tool call.
  final _confirmOwner = <String, String>{};
  int _confirmSeq = 0;
  int _offset = 0;
  int _offsetSeq = 0;
  bool _running = false;
  Timer? _pollTimer;

  @override
  String get channel => 'telegram';

  @override
  Stream<InboundMessage> get inbound => _inbound.stream;

  Uri _api(String method) =>
      Uri.parse('https://api.telegram.org/bot$token/$method');

  Future<Map<String, dynamic>> _post(
    String method,
    Map<String, dynamic> body,
  ) async {
    final client = httpClient ?? http.Client();
    try {
      final res = await client.post(
        _api(method),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(body),
      );
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] != true) {
        throw StateError('Telegram API error: ${res.body}');
      }
      return json;
    } finally {
      if (httpClient == null) client.close();
    }
  }

  /// Start long-polling loop.
  Future<void> start() async {
    if (_running) return;
    _running = true;
    _loadOffset();
    unawaited(_pollLoop());
  }

  void _loadOffset() {
    final path = offsetStatePath;
    if (path == null || path.isEmpty) return;
    try {
      final raw = File(path).readAsStringSync().trim();
      final saved = int.tryParse(raw);
      if (saved != null && saved > _offset) _offset = saved;
    } catch (_) {
      // file belum ada / tidak terbaca: mulai dari offset default.
    }
  }

  void _persistOffset() {
    final path = offsetStatePath;
    if (path == null || path.isEmpty) return;
    try {
      final f = File(path);
      final tmp = File(
        '$path.${DateTime.now().microsecondsSinceEpoch}.${_offsetSeq++}.tmp',
      );
      tmp.writeAsStringSync('$_offset');
      tmp.renameSync(f.path);
    } catch (e) {
      stderr.writeln('telegram: persist offset gagal: $e');
    }
  }

  Future<void> stop() async {
    _running = false;
    _pollTimer?.cancel();
  }

  Future<void> _pollLoop() async {
    while (_running) {
      try {
        final client = httpClient ?? http.Client();
        try {
          final uri = _api('getUpdates').replace(
            queryParameters: {
              'offset': '$_offset',
              'timeout': '$pollTimeoutSec',
              'allowed_updates': jsonEncode(['message', 'callback_query']),
            },
          );
          final res = await client
              .get(uri)
              .timeout(Duration(seconds: pollTimeoutSec + 10));
          final json = jsonDecode(res.body) as Map<String, dynamic>;
          if (json['ok'] == true) {
            final updates = json['result'] as List<dynamic>? ?? [];
            for (final u in updates) {
              await _handleUpdate(u as Map<String, dynamic>);
            }
          }
        } finally {
          if (httpClient == null) client.close();
        }
      } catch (_) {
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
  }

  Future<void> _handleUpdate(Map<String, dynamic> update) async {
    final updateId = update['update_id'] as int? ?? 0;
    // Dedupe: update dengan id di bawah offset sudah pernah diproses
    // (redelivery pasca-restart) — jangan proses dua kali.
    if (updateId < _offset) return;
    _offset = updateId + 1;
    await _processUpdate(update);
    // Commit offset SETELAH proses: crash di tengah proses berarti update
    // dikirim ulang Telegram (at-least-once), bukan hilang.
    _persistOffset();
  }

  Future<void> _processUpdate(Map<String, dynamic> update) async {
    // Callback query (inline confirm buttons)
    final cb = update['callback_query'] as Map<String, dynamic>?;
    if (cb != null) {
      final from = cb['from'] as Map<String, dynamic>? ?? {};
      final uid = from['id'] as int? ?? 0;
      if (!_allowed(uid)) return;
      final data = cb['data'] as String? ?? '';
      // An allowlisted user must not approve someone else's tool call.
      final owner = _confirmOwner[data];
      if (owner != null && owner != '$uid') {
        final deniedCq = cb['id'] as String?;
        if (deniedCq != null) {
          try {
            await _post('answerCallbackQuery', {
              'callback_query_id': deniedCq,
              'text': 'Approval ini bukan milik Anda.',
            });
          } catch (e) {
            stderr.writeln('telegram: answerCallbackQuery (ditolak) gagal: $e');
          }
        }
        return;
      }
      _confirmOwner.remove(data);
      final completer = _pendingConfirm.remove(data);
      if (completer != null && !completer.isCompleted) {
        completer.complete(data.endsWith(':yes'));
      }
      final cqId = cb['id'] as String?;
      if (cqId != null) {
        try {
          await _post('answerCallbackQuery', {'callback_query_id': cqId});
        } catch (e) {
          stderr.writeln('telegram: answerCallbackQuery gagal: $e');
        }
      }
      return;
    }

    final msg = update['message'] as Map<String, dynamic>?;
    if (msg == null) return;
    final from = msg['from'] as Map<String, dynamic>? ?? {};
    final uid = from['id'] as int? ?? 0;
    final chat = msg['chat'] as Map<String, dynamic>? ?? {};
    final chatId = chat['id'];
    // Moderasi SEBELUM filter allowlist: pesan anggota grup non-allowlist
    // ikut diperiksa; delete/warn hanya di chat auto-delete (fail-closed);
    // user allowlist (operator) dikecualikan dari moderasi.
    final mod = moderator;
    if (mod != null && !_allowed(uid)) {
      final rawText = msg['text'] as String? ?? '';
      final decision = await mod.inspect(
        chatId: '$chatId',
        userId: '$uid',
        text: rawText,
      );
      if (decision.label != ModerationLabel.ok) {
        if (decision.action == ModerationAction.deleteAndWarn) {
          final mid = msg['message_id'];
          if (mid != null) {
            try {
              await _post('deleteMessage', {
                'chat_id': chatId,
                'message_id': mid,
              });
            } catch (_) {} // best-effort: pesan mungkin sudah terhapus
          }
          final warn = mod.config.warnText;
          if (warn.isNotEmpty) {
            try {
              await _post('sendMessage', {'chat_id': chatId, 'text': warn});
            } catch (_) {} // best-effort
          }
        }
        // Escalate maupun delete: pesan tidak pernah masuk antrean inbound.
        return;
      }
    }
    if (!_allowed(uid)) {
      // ignore silently + could log
      return;
    }
    var text = msg['text'] as String? ?? '';
    // Voice / audio STT
    final voice =
        msg['voice'] as Map<String, dynamic>? ??
        msg['audio'] as Map<String, dynamic>?;
    // docs/86: catat chat terakhirnya suara (terlepas dari hasil transkripsi)
    // agar balasan berikutnya bisa dikirim sebagai audio bila knob aktif.
    _rememberVoiceChat('$chatId', voice != null);
    if (text.isEmpty && stt != null) {
      if (voice != null) {
        final fileId = voice['file_id'] as String?;
        if (fileId != null) {
          final transcript = await _downloadAndStt(fileId);
          if (transcript != null && transcript.isNotEmpty) {
            text = transcript;
          }
        }
      }
    }
    if (text.isEmpty) return;

    _inbound.add(
      InboundMessage(
        channel: channel,
        userKey: '$uid',
        sessionKey: 'tg:$chatId',
        text: text,
        meta: {
          'chat_id': chatId,
          'message_id': msg['message_id'],
          'username': from['username'],
          // Bot Mode needs to tell group traffic from private chat.
          'chat_type': chat['type'],
        },
      ),
    );
  }

  bool _allowed(int uid) {
    if (allowedUserIds.isEmpty) return false; // default-deny
    return allowedUserIds.contains(uid);
  }

  /// docs/86 — catat status "pesan terakhir dari chat ini adalah suara".
  /// Bounded LRU (cap 512) supaya memori tidak tumbuh tanpa batas.
  void _rememberVoiceChat(String chatId, bool wasVoice) {
    _lastVoiceChat.remove(chatId);
    _lastVoiceChat[chatId] = wasVoice;
    while (_lastVoiceChat.length > 512) {
      _lastVoiceChat.remove(_lastVoiceChat.keys.first);
    }
  }

  /// docs/86 — POST multipart untuk upload media (sendAudio). Pola sama
  /// dengan [_post]: client injeksi tidak ditutup, client buatan ditutup.
  Future<void> _postMultipart(
    String method,
    Map<String, String> fields, {
    required String fileField,
    required List<int> bytes,
    required String filename,
  }) async {
    final client = httpClient ?? http.Client();
    try {
      final req = http.MultipartRequest('POST', _api(method))
        ..fields.addAll(fields)
        ..files.add(
          http.MultipartFile.fromBytes(fileField, bytes, filename: filename),
        );
      final res = await client.send(req).timeout(const Duration(seconds: 60));
      final body = await res.stream.bytesToString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      if (json['ok'] != true) {
        throw StateError('Telegram API error: $body');
      }
    } finally {
      if (httpClient == null) client.close();
    }
  }

  Future<String?> _downloadAndStt(String fileId) async {
    if (stt == null) return null;
    Directory? tempDir;
    try {
      final fileResponse = await _post('getFile', {'file_id': fileId});
      final filePath =
          (fileResponse['result'] as Map<String, dynamic>?)?['file_path']
              as String?;
      if (filePath == null || filePath.isEmpty) return null;

      tempDir = await Directory.systemTemp.createTemp('agent_dart_telegram_');
      final localPath = '${tempDir.path}/${filePath.split('/').last}';
      // Cap unduhan: file raksasa tidak boleh dibuffer utuh di memori (OOM).
      const maxVoiceBytes = 20 * 1024 * 1024; // batas Bot API Telegram.
      final client = httpClient ?? http.Client();
      try {
        final streamed = await client.send(
          http.Request(
            'GET',
            Uri.parse('https://api.telegram.org/file/bot$token/$filePath'),
          ),
        );
        if (streamed.statusCode >= 400 ||
            (streamed.contentLength ?? 0) > maxVoiceBytes) {
          await streamed.stream.drain<void>();
          return null;
        }
        final builder = BytesBuilder();
        var overCap = false;
        await for (final chunk in streamed.stream) {
          builder.add(chunk);
          if (builder.length > maxVoiceBytes) {
            overCap = true;
            break;
          }
        }
        if (overCap) return null;
        await File(localPath).writeAsBytes(builder.toBytes(), flush: true);
      } finally {
        if (httpClient == null) client.close();
      }
      return await stt!.transcribeFile(localPath);
    } catch (_) {
      return null;
    } finally {
      if (tempDir != null) {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {} // best-effort
      }
    }
  }

  @override
  Future<void> send(OutboundMessage m) async {
    final chatId = m.sessionKey.startsWith('tg:')
        ? m.sessionKey.substring(3)
        : m.sessionKey;

    // docs/86 — balasan suara per-channel: bila knob aktif, provider TTS
    // terpasang, pesan terakhir chat ini suara, teks pendek, dan tanpa
    // tombol, kirim sebagai audio. Gagal apa pun jatuh balik ke teks di
    // bawah (fail-open — balasan tidak pernah hilang).
    if (replyVoice &&
        tts != null &&
        _lastVoiceChat[chatId] == true &&
        m.buttons.isEmpty &&
        m.text.trim().isNotEmpty &&
        m.text.trim().length <= replyVoiceMaxChars) {
      try {
        final bytes = await tts!.synthesize(m.text);
        final fields = <String, String>{'chat_id': chatId};
        if (m.text.length <= 1024) fields['caption'] = m.text;
        await _postMultipart(
          'sendAudio',
          fields,
          fileField: 'audio',
          bytes: bytes,
          filename: 'reply.mp3',
        );
        return;
      } catch (_) {
        // fail-open: lanjut ke jalur teks biasa.
      }
    }

    final chunks = splitMessage(m.text, maxLen: 3500);
    for (var i = 0; i < chunks.length; i++) {
      final body = <String, dynamic>{
        'chat_id': chatId,
        'text': chunks[i],
        'parse_mode': m.markdown ? 'Markdown' : null,
      };
      body.removeWhere((k, v) => v == null);
      if (i == 0 && m.buttons.isNotEmpty) {
        body['reply_markup'] = {
          'inline_keyboard': [
            m.buttons
                .map((b) => {'text': b.label, 'callback_data': b.id})
                .toList(),
          ],
        };
      }
      try {
        await _post('sendMessage', body);
      } catch (e) {
        // Markdown legacy tanpa escaping sering gagal 400 "can't parse
        // entities" (_ atau * tak seimbang dari output agent). Kirim ulang
        // polos — balasan sampai, hanya tanpa formatting.
        if (body.containsKey('parse_mode') &&
            e.toString().toLowerCase().contains('parse')) {
          body.remove('parse_mode');
          await _post('sendMessage', body);
        } else {
          rethrow;
        }
      }
    }
  }

  @override
  Future<void> sendTyping(String sessionKey) async {
    final chatId = sessionKey.startsWith('tg:')
        ? sessionKey.substring(3)
        : sessionKey;
    try {
      await _post('sendChatAction', {'chat_id': chatId, 'action': 'typing'});
    } catch (_) {} // best-effort
  }

  /// Request confirmation via inline buttons; returns false on timeout (120s).
  Future<bool> requestConfirm({
    required String sessionKey,
    required String prompt,
    String? requesterKey,
    Duration timeout = const Duration(seconds: 120),
  }) async {
    // Millisecond alone collides when two confirmations are requested in
    // the same tick, which would let one button resolve another call.
    final id = 'c${DateTime.now().millisecondsSinceEpoch}-${_confirmSeq++}';
    final completer = Completer<bool>();
    _pendingConfirm['$id:yes'] = completer;
    // also track no as same completer path
    final noCompleter = Completer<bool>();
    _pendingConfirm['$id:no'] = noCompleter;
    if (requesterKey != null) {
      _confirmOwner['$id:yes'] = requesterKey;
      _confirmOwner['$id:no'] = requesterKey;
    }

    await send(
      OutboundMessage(
        sessionKey: sessionKey,
        text: prompt,
        buttons: [
          ConfirmButton(id: '$id:yes', label: '✅ Izinkan'),
          ConfirmButton(id: '$id:no', label: '❌ Tolak'),
        ],
      ),
    );

    // Timer timeout dibatalkan saat confirm selesai lebih cepat —
    // Future.delayed yang ditinggal hidup menahan resource sampai habis.
    final timeoutCompleter = Completer<bool>();
    final timer = Timer(timeout, () {
      if (!timeoutCompleter.isCompleted) timeoutCompleter.complete(false);
    });
    late bool result;
    try {
      result = await Future.any([
        completer.future,
        noCompleter.future.then((_) => false),
        timeoutCompleter.future,
      ]);
    } finally {
      timer.cancel();
    }
    _pendingConfirm.remove('$id:yes');
    _pendingConfirm.remove('$id:no');
    _confirmOwner.remove('$id:yes');
    _confirmOwner.remove('$id:no');
    return result;
  }

  @override
  Future<void> close() async {
    await stop();
    await _inbound.close();
  }
}
