import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

import 'stt.dart';
import 'tts.dart';

/// Discord gateway: webhook outbound + Bot Gateway WebSocket inbound (AGD-05).
class DiscordGateway implements Gateway {
  DiscordGateway({
    this.webhookUrl,
    this.botToken,
    this.allowedUserIds = const {},
    this.applicationId,
    this.registerSlash = true,
    this.stt,
    this.tts,
    this.replyVoice = false,
    this.replyVoiceMaxChars = 1000,
    http.Client? httpClient,
  }) : _client = httpClient;

  final String? webhookUrl;
  final String? botToken;
  final Set<String> allowedUserIds;
  final String? applicationId;
  final bool registerSlash;
  final SttClient? stt;

  /// Balasan suara per-channel (docs/86, docs/89) — provider TTS opsional.
  /// Null = audio reply off (perilaku lama: balasan selalu teks).
  final TtsProvider? tts;

  /// Bila true + [tts] terpasang, balasan ke channel yang pesan
  /// terakhirnya suara dikirim sebagai attachment audio via Bot API;
  /// gagal jatuh balik ke teks (fail-open). Default off. Jalur webhook
  /// tetap teks (scope jujur docs/89 §4).
  final bool replyVoice;

  /// Cap karakter teks untuk jalur audio (docs/89); teks lebih panjang
  /// dikirim sebagai teks biasa.
  final int replyVoiceMaxChars;

  final http.Client? _client;

  final _inbound = StreamController<InboundMessage>.broadcast();
  /// Channel id -> pesan terakhir dari channel itu berupa suara/audio?
  /// (docs/89). Bounded LRU (cap 512).
  final _lastVoiceChat = <String, bool>{};
  WebSocket? _ws;
  Timer? _heartbeat;
  int? _heartbeatIntervalMs;
  int? _seq;
  bool _running = false;
  String? _applicationId;

  @override
  String get channel => 'discord';

  @override
  Stream<InboundMessage> get inbound => _inbound.stream;

  /// Start Discord Gateway WS (requires botToken).
  Future<void> start() async {
    if (botToken == null || botToken!.isEmpty) return;
    if (_running) return;
    _running = true;
    await _connect();
  }

  Future<void> _connect() async {
    // Get gateway URL
    final client = _client ?? http.Client();
    String url;
    try {
      final res = await client.get(
        Uri.parse('https://discord.com/api/v10/gateway'),
        headers: {'Authorization': 'Bot $botToken'},
      );
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      url = '${json['url']}?v=10&encoding=json';
    } finally {
      if (_client == null) client.close();
    }

    _ws = await WebSocket.connect(url);
    _ws!.listen(_onEvent, onDone: _onDone, onError: (_) => _onDone());
  }

  void _onEvent(dynamic data) {
    try {
      final msg = jsonDecode(data as String) as Map<String, dynamic>;
      final op = msg['op'] as int?;
      final t = msg['t'] as String?;
      final s = msg['s'] as int?;
      if (s != null) _seq = s;
      final d = msg['d'];

      switch (op) {
        case 10: // Hello
          final interval = (d as Map)['heartbeat_interval'] as int;
          _heartbeatIntervalMs = interval;
          _startHeartbeat();
          _identify();
          break;
        case 0: // Dispatch
          if (t == 'READY') {
            final dm = d as Map;
            _applicationId =
                applicationId ?? (dm['application'] as Map?)?['id']?.toString();
            if (registerSlash && _applicationId != null) {
              // ignore: discarded_futures
              _registerSlashCommands();
            }
          } else if (t == 'MESSAGE_CREATE') {
            unawaited(_onMessageCreate(d as Map<String, dynamic>));
          } else if (t == 'INTERACTION_CREATE') {
            _onInteraction(d as Map<String, dynamic>);
          }
          break;
        case 11: // Heartbeat ACK
          break;
        case 7: // Reconnect
          _reconnect();
          break;
        case 9: // Invalid session
          Future.delayed(const Duration(seconds: 3), _identify);
          break;
      }
    } catch (e) {
      stderr.writeln('discord: dispatch pesan gateway gagal: $e');
    }
  }

  void _identify() {
    _ws?.add(
      jsonEncode({
        'op': 2,
        'd': {
          'token': botToken,
          'intents':
              1 | 512 | 32768, // GUILDS | GUILD_MESSAGES | MESSAGE_CONTENT
          'properties': {
            'os': Platform.operatingSystem,
            'browser': 'agent_dart',
            'device': 'agent_dart',
          },
        },
      }),
    );
  }

  void _startHeartbeat() {
    _heartbeat?.cancel();
    final ms = _heartbeatIntervalMs ?? 41250;
    _heartbeat = Timer.periodic(Duration(milliseconds: ms), (_) {
      _ws?.add(jsonEncode({'op': 1, 'd': _seq}));
    });
  }

  /// docs/89 — catat status "pesan terakhir dari channel ini adalah
  /// suara". Bounded LRU (cap 512). Publik agar adapter host/test bisa
  /// mengisi tanpa WebSocket sungguhan.
  void rememberVoiceChat(String channelId, bool wasVoice) {
    _lastVoiceChat.remove(channelId);
    _lastVoiceChat[channelId] = wasVoice;
    while (_lastVoiceChat.length > 512) {
      _lastVoiceChat.remove(_lastVoiceChat.keys.first);
    }
  }

  /// Apakah pesan terakhir dari [channelId] berupa suara/audio (docs/89)?
  bool lastMessageWasVoice(String channelId) =>
      _lastVoiceChat[channelId] == true;

  /// docs/89 — pemroses dispatch `MESSAGE_CREATE`. Publik agar test bisa
  /// mensimulasikan event gateway tanpa WebSocket sungguhan; dipanggil
  /// `_onEvent` untuk `t == 'MESSAGE_CREATE'`.
  Future<void> handleMessageCreate(Map<String, dynamic> d) =>
      _onMessageCreate(d);

  Future<void> _onMessageCreate(Map<String, dynamic> d) async {
    if (d['author'] is Map && (d['author'] as Map)['bot'] == true) return;
    final author = d['author'] as Map<String, dynamic>? ?? {};
    final uid = '${author['id']}';
    if (allowedUserIds.isNotEmpty && !allowedUserIds.contains(uid)) return;
    var content = d['content'] as String? ?? '';
    final channelId = '${d['channel_id']}';
    // docs/89 — deteksi pesan suara: attachment dengan content_type
    // audio/* (Discord voice note) SEBELUM filter content kosong, karena
    // pesan suara punya content kosong. Chat teks menghapus status suara.
    final attachments = d['attachments'] as List<dynamic>? ?? const [];
    final hasVoice = attachments.any(
      (a) =>
          a is Map &&
          (a['content_type']?.toString() ?? '').startsWith('audio/'),
    );
    if (hasVoice) {
      rememberVoiceChat(channelId, true);
    } else if (content.isNotEmpty) {
      rememberVoiceChat(channelId, false);
    }
    if (content.isEmpty && hasVoice && stt != null) {
      for (final attachment in attachments) {
        if (attachment is! Map ||
            !(attachment['content_type']?.toString() ?? '')
                .startsWith('audio/')) {
          continue;
        }
        final url = attachment['url']?.toString() ?? '';
        if (url.isEmpty) continue;
        final transcript = (await _downloadAndStt(url))?.trim() ?? '';
        if (transcript.isNotEmpty) {
          content = transcript;
          break;
        }
      }
    }
    if (content.isEmpty) return;
    _inbound.add(
      InboundMessage(
        channel: channel,
        userKey: uid,
        sessionKey: 'discord:$channelId',
        text: content,
        meta: {
          'username': author['username'],
          'channel_id': channelId,
          'message_id': '${d['id']}',
        },
      ),
    );
  }

  Future<String?> _downloadAndStt(String url) async {
    final transcriber = stt;
    if (transcriber == null) return null;
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        !{'cdn.discordapp.com', 'media.discordapp.net'}.contains(uri.host)) {
      return null;
    }
    final client = _client ?? http.Client();
    Directory? temp;
    try {
      final headers = <String, String>{
        if (botToken != null && botToken!.isNotEmpty)
          'Authorization': 'Bot $botToken',
      };
      final response = await client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 60));
      if (response.statusCode != 200 ||
          response.bodyBytes.length > 25 * 1024 * 1024) {
        return null;
      }
      temp = await Directory.systemTemp.createTemp('tiko-discord-stt-');
      final name = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
      final dot = name.lastIndexOf('.');
      final rawExtension = dot >= 0 ? name.substring(dot) : '';
      final extension = RegExp(r'^\.[A-Za-z0-9]{1,10}$')
              .hasMatch(rawExtension)
          ? rawExtension
          : '.audio';
      final file = File('${temp.path}/audio$extension');
      await file.writeAsBytes(response.bodyBytes, flush: true);
      return await transcriber.transcribeFile(file.path);
    } catch (_) {
      return null;
    } finally {
      if (temp != null) {
        try {
          await temp.delete(recursive: true);
        } catch (_) {} // best-effort: cleanup direktori temporer
      }
      if (_client == null) client.close();
    }
  }

  void _onDone() {
    _heartbeat?.cancel();
    if (_running) {
      Future.delayed(const Duration(seconds: 5), () {
        if (_running) _connect();
      });
    }
  }

  Future<void> _reconnect() async {
    await _ws?.close();
    await _connect();
  }

  void pushMessage({
    required String userId,
    required String text,
    String? channelId,
    String? username,
  }) {
    if (allowedUserIds.isNotEmpty && !allowedUserIds.contains(userId)) return;
    _inbound.add(
      InboundMessage(
        channel: channel,
        userKey: userId,
        sessionKey: 'discord:${channelId ?? userId}',
        text: text,
        meta: {'username': username, 'channel_id': channelId},
      ),
    );
  }

  Future<void> _registerSlashCommands() async {
    final appId = _applicationId ?? applicationId;
    if (botToken == null || appId == null || appId.isEmpty) return;
    final client = _client ?? http.Client();
    try {
      await client.put(
        Uri.parse('https://discord.com/api/v10/applications/$appId/commands'),
        headers: {
          'Authorization': 'Bot $botToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode([
          {
            'name': 'agent',
            'description': 'Kirim pesan ke agent',
            'type': 1,
            'options': [
              {
                'name': 'message',
                'description': 'Pesan untuk agent',
                'type': 3,
                'required': true,
              },
            ],
          },
        ]),
      );
    } catch (_) {
      // Registration is best effort; normal message events remain usable.
    } finally {
      if (_client == null) client.close();
    }
  }

  void _onInteraction(Map<String, dynamic> d) {
    final user =
        (d['member'] as Map?)?['user'] as Map? ?? d['user'] as Map? ?? {};
    final userId = '${user['id'] ?? ''}';
    if (userId.isEmpty ||
        (allowedUserIds.isNotEmpty && !allowedUserIds.contains(userId))) {
      return;
    }
    final data = d['data'] as Map<String, dynamic>? ?? {};
    final name = data['name'] as String? ?? 'agent';
    final options = data['options'] as List<dynamic>? ?? [];
    final message = options
        .whereType<Map>()
        .where((o) => o['name'] == 'message')
        .map((o) => o['value']?.toString() ?? '')
        .firstWhere((value) => value.isNotEmpty, orElse: () => '/$name');
    final channelId = '${d['channel_id'] ?? userId}';
    _inbound.add(
      InboundMessage(
        channel: channel,
        userKey: userId,
        sessionKey: 'discord:$channelId',
        text: message,
        meta: {
          'username': user['username'],
          'channel_id': channelId,
          'interaction_id': d['id'],
        },
      ),
    );
  }

  @override
  Future<void> send(OutboundMessage m) async {
    final text = m.text.length > 1900
        ? '${m.text.substring(0, 1900)}…'
        : m.text;

    // Prefer channel message via Bot API if channel_id in session
    final channelId = m.sessionKey.startsWith('discord:')
        ? m.sessionKey.substring('discord:'.length)
        : null;

    if (botToken != null && channelId != null && channelId.isNotEmpty) {
      final client = _client ?? http.Client();
      try {
        // docs/89 — balasan suara per-channel: bila knob aktif, provider
        // TTS terpasang, pesan terakhir channel ini suara, teks pendek,
        // dan tanpa tombol, kirim sebagai attachment audio (multipart).
        // Gagal apa pun jatuh balik ke jalur teks JSON di bawah
        // (fail-open — balasan tidak pernah hilang).
        if (replyVoice &&
            tts != null &&
            _lastVoiceChat[channelId] == true &&
            m.buttons.isEmpty &&
            m.text.trim().isNotEmpty &&
            m.text.trim().length <= replyVoiceMaxChars) {
          try {
            final bytes = await tts!.synthesize(m.text);
            final req = http.MultipartRequest(
              'POST',
              Uri.parse(
                'https://discord.com/api/v10/channels/$channelId/messages',
              ),
            )
              ..headers['Authorization'] = 'Bot $botToken'
              ..files.add(
                http.MultipartFile.fromBytes(
                  'files[0]',
                  bytes,
                  filename: 'reply.mp3',
                ),
              )
              ..fields['payload_json'] = jsonEncode({
                'content': m.text.length <= 1024 ? m.text : '',
              });
            final res = await client
                .send(req)
                .timeout(const Duration(seconds: 60));
            if (res.statusCode < 400) return;
            // Status tidak sehat → jatuh balik ke teks (fail-open),
            // jangan diam-diam anggap sukses.
            final body = await res.stream.bytesToString();
            stderr.writeln(
              'discord: kirim audio gagal (HTTP ${res.statusCode}): '
              '${body.length > 200 ? body.substring(0, 200) : body} — '
              'jatuh balik ke teks',
            );
          } catch (_) {
            // fail-open: lanjut ke jalur teks biasa.
          }
        }
        await client.post(
          Uri.parse('https://discord.com/api/v10/channels/$channelId/messages'),
          headers: {
            'Authorization': 'Bot $botToken',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'content': text}),
        );
        return;
      } finally {
        if (_client == null) client.close();
      }
    }

    if (webhookUrl != null && webhookUrl!.isNotEmpty) {
      final client = _client ?? http.Client();
      try {
        await client.post(
          Uri.parse(webhookUrl!),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'content': text}),
        );
      } finally {
        if (_client == null) client.close();
      }
    }
  }

  @override
  Future<void> sendTyping(String sessionKey) async {
    final channelId = sessionKey.startsWith('discord:')
        ? sessionKey.substring('discord:'.length)
        : null;
    if (botToken == null || channelId == null) return;
    final client = _client ?? http.Client();
    try {
      await client.post(
        Uri.parse('https://discord.com/api/v10/channels/$channelId/typing'),
        headers: {'Authorization': 'Bot $botToken'},
      );
    } catch (_) {
      // best-effort
    } finally {
      if (_client == null) client.close();
    }
  }


  @override

  Future<void> close() async {
    _running = false;
    _heartbeat?.cancel();
    await _ws?.close();
    await _inbound.close();
  }
}
