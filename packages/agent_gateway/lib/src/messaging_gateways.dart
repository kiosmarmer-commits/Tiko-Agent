import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

String _attachmentName(String path) => path.split(RegExp(r'[\\/]')).last;

/// Antarmuka Gateway Pesan
abstract class MessagingGateway {
  String get name;
  Future<bool> sendMessage(String chatId, String text, {List<String>? attachments});
}

/// 1. Telegram Gateway (Bot API)
class TelegramGateway implements MessagingGateway {
  @override
  String get name => 'telegram';
  final String botToken;

  TelegramGateway({required this.botToken});

  @override
  Future<bool> sendMessage(String chatId, String text, {List<String>? attachments}) async {
    final client = http.Client();
    try {
      if (attachments != null && attachments.isNotEmpty) {
        final req = http.MultipartRequest(
          'POST',
          Uri.parse('https://api.telegram.org/bot$botToken/sendDocument'),
        )
          ..fields['chat_id'] = chatId
          ..files.add(
            await http.MultipartFile.fromPath(
              'document',
              attachments.first,
              filename: _attachmentName(attachments.first),
            ),
          );
        if (text.isNotEmpty) req.fields['caption'] = text;
        final response = await client.send(req);
        return response.statusCode >= 200 && response.statusCode < 300;
      }
      final uri = Uri.parse('https://api.telegram.org/bot$botToken/sendMessage');
      final response = await client.post(
        uri,
        body: {'chat_id': chatId, 'text': text, 'parse_mode': 'Markdown'},
      );
      return response.statusCode == 200;
    } finally {
      client.close();
    }
  }
}

/// 2. Discord Gateway (Bot API atau Webhook)
class DiscordGateway implements MessagingGateway {
  @override
  String get name => 'discord';
  final String? webhookUrl;
  final String? botToken;

  DiscordGateway({this.webhookUrl, this.botToken});

  @override
  Future<bool> sendMessage(String chatId, String text, {List<String>? attachments}) async {
    final client = http.Client();
    try {
      final useBot = botToken != null &&
          botToken!.isNotEmpty &&
          chatId.isNotEmpty;
      final hook = webhookUrl;
      if (!useBot && (hook == null || hook.isEmpty)) return false;
      final target = useBot
          ? Uri.parse('https://discord.com/api/v10/channels/$chatId/messages')
          : Uri.parse(hook!);
      final auth = useBot
          ? <String, String>{'Authorization': 'Bot $botToken'}
          : <String, String>{};
      if (attachments != null && attachments.isNotEmpty) {
        final req = http.MultipartRequest('POST', target)
          ..headers.addAll(auth)
          ..files.add(
            await http.MultipartFile.fromPath(
              'files[0]',
              attachments.first,
              filename: _attachmentName(attachments.first),
            ),
          )
          ..fields['payload_json'] = jsonEncode({'content': text});
        final response = await client.send(req);
        return response.statusCode >= 200 && response.statusCode < 300;
      }
      final response = await client.post(
        target,
        headers: {
          ...auth,
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'content': text}),
      );
      return response.statusCode >= 200 && response.statusCode < 300;
    } finally {
      client.close();
    }
  }
}

/// 3. Slack Gateway (Incoming Webhook)
class SlackGateway implements MessagingGateway {
  @override
  String get name => 'slack';
  final String webhookUrl;

  SlackGateway({required this.webhookUrl, this.botToken});

  final String? botToken;

  @override
  Future<bool> sendMessage(String chatId, String text, {List<String>? attachments}) async {
    final client = http.Client();
    try {
      if (attachments != null && attachments.isNotEmpty) {
        final token = botToken;
        if (token == null || token.isEmpty) return false;
        final req = http.MultipartRequest(
          'POST',
          Uri.parse('https://slack.com/api/files.upload'),
        )
          ..headers['Authorization'] = 'Bearer $token'
          ..fields['channels'] = chatId
          ..files.add(
            await http.MultipartFile.fromPath(
              'file',
              attachments.first,
              filename: _attachmentName(attachments.first),
            ),
          );
        if (text.isNotEmpty) req.fields['initial_comment'] = text;
        final response = await client.send(req);
        if (response.statusCode != 200) return false;
        final body = await response.stream.bytesToString();
        final decoded = jsonDecode(body);
        return decoded is Map && decoded['ok'] == true;
      }
      final response = await client.post(
        Uri.parse(webhookUrl),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'text': text}),
      );
      return response.statusCode == 200;
    } finally {
      client.close();
    }
  }
}

/// 4. WhatsApp Gateway (Meta Cloud API)
class WhatsAppGateway implements MessagingGateway {
  @override
  String get name => 'whatsapp';
  final String phoneNumberId;
  final String accessToken;
  final String apiVersion;

  WhatsAppGateway({
    required this.phoneNumberId,
    required this.accessToken,
    this.apiVersion = 'v17.0',
  });

  @override
  Future<bool> sendMessage(String chatId, String text, {List<String>? attachments}) async {
    final client = http.Client();
    try {
      if (attachments != null && attachments.isNotEmpty) {
        final mediaReq = http.MultipartRequest(
          'POST',
          Uri.parse(
            'https://graph.facebook.com/$apiVersion/$phoneNumberId/media',
          ),
        )
          ..headers['Authorization'] = 'Bearer $accessToken'
          ..fields['messaging_product'] = 'whatsapp'
          ..files.add(
            await http.MultipartFile.fromPath(
              'file',
              attachments.first,
              filename: _attachmentName(attachments.first),
            ),
          );
        final mediaResponse = await client.send(mediaReq);
        final mediaBody = await mediaResponse.stream.bytesToString();
        if (mediaResponse.statusCode != 200) return false;
        final media = jsonDecode(mediaBody);
        final mediaId = media is Map ? media['id']?.toString() : null;
        if (mediaId == null || mediaId.isEmpty) return false;
        final response = await client.post(
          Uri.parse(
            'https://graph.facebook.com/$apiVersion/$phoneNumberId/messages',
          ),
          headers: {
            'Authorization': 'Bearer $accessToken',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'messaging_product': 'whatsapp',
            'to': chatId,
            'type': 'document',
            'document': {
              'id': mediaId,
              'filename': _attachmentName(attachments.first),
              if (text.isNotEmpty) 'caption': text,
            },
          }),
        );
        return response.statusCode == 200;
      }
      final uri = Uri.parse('https://graph.facebook.com/$apiVersion/$phoneNumberId/messages');
      final response = await client.post(
        uri,
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'messaging_product': 'whatsapp',
          'to': chatId,
          'type': 'text',
          'text': {'body': text},
        }),
      );
      return response.statusCode == 200;
    } finally {
      client.close();
    }
  }
}

/// 5. Email Gateway (SendGrid API - lebih andal daripada SMTP murni di Dart tanpa dependensi berat)
class SendGridEmailGateway implements MessagingGateway {
  @override
  String get name => 'email_sendgrid';
  final String apiKey;
  final String fromEmail;

  SendGridEmailGateway({required this.apiKey, required this.fromEmail});

  @override
  Future<bool> sendMessage(String chatId, String text, {List<String>? attachments}) async {
    final client = http.Client();
    try {
      final attachmentPayload = <Map<String, dynamic>>[
        for (final path in attachments ?? const <String>[])
          {
            'content': base64Encode(await File(path).readAsBytes()),
            'filename': _attachmentName(path),
            'type': 'application/octet-stream',
            'disposition': 'attachment',
          },
      ];
      final uri = Uri.parse('https://api.sendgrid.com/v3/mail/send');
      final response = await client.post(
        uri,
        headers: {
          'Authorization': 'Bearer $apiKey',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'personalizations': [{'to': [{'email': chatId}]}],
          'from': {'email': fromEmail},
          'subject': 'Tiko Agent Message',
          'content': [{'type': 'text/plain', 'value': text}],
          if (attachmentPayload.isNotEmpty) 'attachments': attachmentPayload,
        }),
      );
      return response.statusCode >= 200 && response.statusCode < 300;
    } finally {
      client.close();
    }
  }
}
