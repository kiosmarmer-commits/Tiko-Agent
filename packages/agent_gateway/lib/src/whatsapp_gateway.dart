import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'stt.dart';
import 'tts.dart';

/// FR-07 (Multi-Platform Gateway): WhatsApp Business Cloud API (Meta).
///
/// Two halves:
/// - outbound: [WhatsAppGateway.sendText]
/// - inbound:  [WhatsAppGateway.verifyWebhook] (GET handshake) and
///   [WhatsAppGateway.parseWebhook] (POST message extraction)
///
/// SECURITY NOTE: full payload authentication uses the `X-Hub-Signature-256`
/// HMAC-SHA256 header. HMAC verification requires `package:crypto` to be
/// added to agent_gateway's pubspec; until then callers can inject their
/// own verifier via [signatureVerifier] (implementations that already
/// depend on crypto can pass one). Without a verifier the webhook handler
/// MUST be treated as untrusted input.
class WhatsAppGateway {
  WhatsAppGateway({
    required this.phoneNumberId,
    required this.accessToken,
    required this.verifyToken,
    this.apiVersion = 'v20.0',
    this.client,
    this.signatureVerifier,
    this.stt,
    this.tts,
    this.replyVoice = false,
    this.replyVoiceMaxChars = 1000,
  });

  final String phoneNumberId;
  final String accessToken;
  final String verifyToken;
  final String apiVersion;
  final http.Client? client;

  /// `f(rawBody, headerValue) -> bool`; validates X-Hub-Signature-256.
  final bool Function(String rawBody, String headerValue)? signatureVerifier;
  final SttClient? stt;

  /// Balasan suara per-channel (docs/86, docs/89) — provider TTS opsional.
  /// Null = audio reply off (perilaku lama: balasan selalu teks).
  final TtsProvider? tts;

  /// Bila true + [tts] terpasang, balasan ke chat yang pesan terakhirnya
  /// suara/audio dikirim sebagai audio; gagal jatuh balik ke teks
  /// (fail-open). Default off. Keputusan jalur ada di adapter reply host
  /// (agentd) via [lastMessageWasVoice] + [sendAudio].
  final bool replyVoice;

  /// Cap karakter teks untuk jalur audio (docs/89); teks lebih panjang
  /// dikirim sebagai teks biasa.
  final int replyVoiceMaxChars;

  /// Nomor -> pesan terakhir dari nomor itu berupa suara/audio? (docs/89).
  /// Bounded LRU (cap 512) — dipakai untuk memutuskan jalur balasan audio.
  final _lastVoiceChat = <String, bool>{};

  /// Catat status "pesan terakhir dari nomor ini adalah suara" (docs/89).
  /// Dipanggil dari [parseWebhook] (pesan masuk bertipe voice/audio) dan
  /// bisa dipanggil adapter host. Bounded LRU (cap 512).
  void rememberVoiceChat(String from, bool wasVoice) {
    _lastVoiceChat.remove(from);
    _lastVoiceChat[from] = wasVoice;
    while (_lastVoiceChat.length > 512) {
      _lastVoiceChat.remove(_lastVoiceChat.keys.first);
    }
  }

  /// Apakah pesan terakhir dari [from] berupa suara/audio (docs/89)?
  bool lastMessageWasVoice(String from) => _lastVoiceChat[from] == true;

  http.Client get _client => client ?? http.Client();

  Uri get _messagesUri =>
      Uri.parse('https://graph.facebook.com/$apiVersion/$phoneNumberId/messages');

  /// Sends a plain text message. Returns the message id from Meta.
  Future<String> sendText(String to, String body) async {
    if (to.trim().isEmpty || body.trim().isEmpty) {
      throw ArgumentError('to dan body wajib');
    }
    if (body.length > 4096) {
      throw ArgumentError('body terlalu panjang (maks 4096 karakter)');
    }
    final resp = await _client.post(
      _messagesUri,
      headers: {
        'Authorization': 'Bearer $accessToken',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'messaging_product': 'whatsapp',
        'recipient_type': 'individual',
        'to': to,
        'type': 'text',
        'text': {'body': body},
      }),
    ).timeout(const Duration(seconds: 30));
    final map = jsonDecode(utf8.decode(resp.bodyBytes, allowMalformed: true));
    if (resp.statusCode >= 400) {
      final err = map is Map && map['error'] is Map
          ? map['error']['message']
          : map;
      throw StateError('WhatsApp send gagal (HTTP ${resp.statusCode}): $err');
    }
    return (map is Map && map['messages'] is List && (map['messages'] as List).isNotEmpty)
        ? (((map['messages'] as List).first as Map)['id'] ?? '').toString()
        : '';
  }

  /// Sends an audio message (docs/89 — balasan suara): upload media ke
  /// Cloud API (`POST /{phone-number-id}/media`, multipart, mimetype
  /// audio/mpeg) lalu kirim pesan bertipe `audio` dengan id media.
  /// Melempar bila gagal — pemanggil (adapter reply host) yang memutuskan
  /// fail-open ke teks.
  Future<String> sendAudio(
    String to,
    List<int> bytes, {
    String filename = 'reply.mp3',
  }) async {
    if (to.trim().isEmpty || bytes.isEmpty) {
      throw ArgumentError('to dan bytes wajib');
    }
    final client = this.client ?? http.Client();
    try {
      final mediaUri = Uri.parse(
        'https://graph.facebook.com/$apiVersion/$phoneNumberId/media',
      );
      final req = http.MultipartRequest('POST', mediaUri)
        ..headers['Authorization'] = 'Bearer $accessToken'
        ..fields['messaging_product'] = 'whatsapp'
        ..files.add(
          http.MultipartFile.fromBytes(
            'file',
            bytes,
            filename: filename,
          ),
        );
      final res = await client.send(req).timeout(const Duration(seconds: 60));
      final body = await res.stream.bytesToString();
      final map = jsonDecode(body);
      if (res.statusCode >= 400 || map is! Map || map['id'] == null) {
        throw StateError('WhatsApp upload media gagal (HTTP ${res.statusCode}): $body');
      }
      final mediaId = map['id'].toString();
      final resp = await client.post(
        _messagesUri,
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'messaging_product': 'whatsapp',
          'recipient_type': 'individual',
          'to': to,
          'type': 'audio',
          'audio': {'id': mediaId},
        }),
      ).timeout(const Duration(seconds: 30));
      final sentMap = jsonDecode(utf8.decode(resp.bodyBytes, allowMalformed: true));
      if (resp.statusCode >= 400) {
        throw StateError(
          'WhatsApp send audio gagal (HTTP ${resp.statusCode}): $sentMap',
        );
      }
      return mediaId;
    } finally {
      if (this.client == null) client.close();
    }
  }

  /// GET webhook handshake: Meta echoes [hub.challenge] when the verify
  /// token matches. Returns null when verification fails.
  String? verifyWebhook(Map<String, String> query) {
    final mode = query['hub.mode'] ?? '';
    final token = query['hub.verify_token'] ?? '';
    final challenge = query['hub.challenge'] ?? '';
    if (mode != 'subscribe' || token != verifyToken || challenge.isEmpty) {
      return null;
    }
    return challenge;
  }

  /// Validates the X-Hub-Signature-256 header against the raw body using
  /// the injected [signatureVerifier]. Without a verifier this returns
  /// false — fail-closed.
  bool verifySignature(String rawBody, String headerValue) {
    final v = signatureVerifier;
    if (v == null) return false;
    try {
      return v(rawBody, headerValue);
    } catch (_) {
      return false;
    }
  }

  /// Extracts inbound text messages from a webhook payload.
  /// Returns records: {from, text, messageId, timestamp}.
  List<Map<String, String>> parseWebhook(
    String rawJson, {
    bool includeVoice = false,
  }) {
    final out = <Map<String, String>>[];
    dynamic map;
    try {
      map = jsonDecode(rawJson);
    } catch (_) {
      return out;
    }
    if (map is! Map) return out;
    final entries = map['entry'];
    if (entries is! List) return out;
    for (final entry in entries) {
      if (entry is! Map) continue;
      final changes = entry['changes'];
      if (changes is! List) continue;
      for (final change in changes) {
        if (change is! Map) continue;
        final value = change['value'];
        if (value is! Map) continue;
        final messages = value['messages'];
        if (messages is! List) continue;
        for (final m in messages) {
          if (m is! Map) continue;
          final from = m['from']?.toString() ?? '';
          final mtype = m['type']?.toString() ?? '';
          final id = m['id']?.toString() ?? '';
          final ts = m['timestamp']?.toString() ?? '';
          if (mtype == 'voice' || mtype == 'audio') {
            if (from.isNotEmpty) {
              rememberVoiceChat(from, true);
              if (includeVoice) {
                final media = m[mtype];
                final mediaId = media is Map
                    ? (media['id']?.toString() ?? '')
                    : '';
                if (mediaId.isNotEmpty) {
                  out.add({
                    'from': from,
                    'text': '',
                    'messageId': id,
                    'timestamp': ts,
                    'mediaId': mediaId,
                    'mediaType': mtype,
                  });
                }
              }
            }
            continue;
          }
          if (mtype != 'text') continue;
          final text = m['text'] is Map
              ? (m['text']['body']?.toString() ?? '')
              : '';
          if (from.isEmpty || text.isEmpty) continue;
          // docs/89 — pesan teks menghapus status suara nomor ini.
          rememberVoiceChat(from, false);
          out.add({
            'from': from,
            'text': text,
            'messageId': id,
            'timestamp': ts,
          });
        }
      }
    }
    return out;
  }

  Future<List<Map<String, String>>> parseWebhookWithStt(
    String rawJson,
  ) async {
    final transcriber = stt;
    final records = parseWebhook(rawJson, includeVoice: transcriber != null);
    if (transcriber == null) return records;
    final out = <Map<String, String>>[];
    for (final record in records) {
      final mediaId = record['mediaId'];
      if (mediaId == null) {
        out.add(record);
        continue;
      }
      final text = (await _transcribeMedia(mediaId))?.trim() ?? '';
      if (text.isNotEmpty) {
        out.add({...record, 'text': text});
      }
    }
    return out;
  }

  Future<String?> _transcribeMedia(String mediaId) async {
    final transcriber = stt;
    if (transcriber == null || mediaId.isEmpty) return null;
    final client = this.client ?? http.Client();
    Directory? temp;
    try {
      final metadataResponse = await client
          .get(
            Uri.parse(
              'https://graph.facebook.com/$apiVersion/$mediaId',
            ),
            headers: {'Authorization': 'Bearer $accessToken'},
          )
          .timeout(const Duration(seconds: 30));
      if (metadataResponse.statusCode != 200) return null;
      final metadata = jsonDecode(metadataResponse.body);
      if (metadata is! Map) return null;
      final downloadUrl = metadata['url']?.toString() ?? '';
      final uri = Uri.tryParse(downloadUrl);
      if (uri == null ||
          uri.scheme != 'https' ||
          !{'graph.facebook.com', 'lookaside.fbsbx.com'}.contains(uri.host)) {
        return null;
      }
      final audioResponse = await client
          .get(
            uri,
            headers: {'Authorization': 'Bearer $accessToken'},
          )
          .timeout(const Duration(seconds: 60));
      if (audioResponse.statusCode != 200 ||
          audioResponse.bodyBytes.length > 25 * 1024 * 1024) {
        return null;
      }
      temp = await Directory.systemTemp.createTemp('tiko-wa-stt-');
      final mime = metadata['mime_type']?.toString() ?? '';
      final file = File('${temp.path}/audio${_audioExtension(mime)}');
      await file.writeAsBytes(audioResponse.bodyBytes, flush: true);
      return await transcriber.transcribeFile(file.path);
    } catch (_) {
      return null;
    } finally {
      if (temp != null) {
        try {
          await temp.delete(recursive: true);
        } catch (_) {} // best-effort: cleanup direktori temporer
      }
      if (this.client == null) client.close();
    }
  }

  String _audioExtension(String mime) {
    switch (mime.split(';').first.trim().toLowerCase()) {
      case 'audio/ogg':
      case 'audio/opus':
        return '.ogg';
      case 'audio/mpeg':
      case 'audio/mp3':
        return '.mp3';
      case 'audio/mp4':
      case 'audio/x-m4a':
        return '.m4a';
      case 'audio/wav':
      case 'audio/x-wav':
        return '.wav';
      case 'audio/webm':
        return '.webm';
      default:
        return '.audio';
    }
  }
}
