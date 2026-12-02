import 'dart:async';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'email_gateway.dart';
import 'messaging_gateways.dart';

/// Tool user-facing untuk kirim pesan/file via gateway channel yang sudah
/// ada (mengikuti pola F6 smart-home: provider/kredensial hanya dari env,
/// tanpa env yang lengkap tool fail-closed per channel).
///
/// Env yang dikenali (semua opsional; channel tanpa kredensial dilaporkan
/// jujur, bukan fallback diam-diam):
/// - telegram : TIKO_TELEGRAM_BOT_TOKEN
/// - discord  : TIKO_DISCORD_WEBHOOK_URL
/// - slack    : TIKO_SLACK_WEBHOOK_URL
/// - whatsapp : TIKO_WHATSAPP_PHONE_ID + TIKO_WHATSAPP_TOKEN
/// - email    : TIKO_SMTP_HOST + TIKO_SMTP_FROM (+ TIKO_SMTP_PORT,
///              TIKO_SMTP_USER, TIKO_SMTP_PASS, TIKO_SMTP_STARTTLS,
///              TIKO_SMTP_ALLOWLIST)
/// - email_sendgrid : TIKO_SENDGRID_API_KEY + TIKO_SENDGRID_FROM
///
/// Semua pengiriman risk=high (network + efek keluar) sehingga selalu
/// melewati approval gate runtime; `dry_run=true` merender pesan tanpa kirim.
class SendMessageTool implements Tool {
  SendMessageTool({Map<String, String>? env, this.gateways = const {}})
      : _env = env;

  final Map<String, String>? _env;

  /// Override channel → gateway (injeksi untuk test). Key = nama channel.
  final Map<String, MessagingGateway> gateways;

  Map<String, String> get env => _env ?? Platform.environment;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'send_message',
        description:
            'Kirim pesan teks ke channel (telegram/discord/slack/whatsapp/'
            'email/email_sendgrid). Kredensial dari env TIKO_*; tanpa '
            'kredensial channel ditolak fail-closed. dry_run=true hanya '
            'merender tanpa mengirim.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'channel': {
              'type': 'string',
              'enum': [
                'telegram',
                'discord',
                'slack',
                'whatsapp',
                'email',
                'email_sendgrid',
              ],
            },
            'chat_id': {
              'type': 'string',
              'description':
                  'ID tujuan: chat id / alamat email. Untuk email tanpa '
                  'allowlist, wajib diisi penerima.',
            },
            'text': {
              'type': 'string',
              'description': 'Isi pesan (maks 4096 karakter).',
              'maxLength': 4096,
            },
            'subject': {
              'type': 'string',
              'description': 'Subjek (khusus email).',
            },
            'dry_run': {
              'type': 'boolean',
              'description': 'true = render saja, tidak kirim (default false).',
            },
          },
          'required': ['channel', 'chat_id', 'text'],
        },
        risk: 'high',
        timeoutSec: 60,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final channel = ((args['channel'] as String?) ?? '').trim().toLowerCase();
    final chatId = ((args['chat_id'] as String?) ?? '').trim();
    final text = ((args['text'] as String?) ?? '');
    if (channel.isEmpty || chatId.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'error: channel dan chat_id wajib',
        isError: true,
      );
    }
    if (text.trim().isEmpty) {
      return const ToolResult(
          callId: '', content: 'error: text tidak boleh kosong', isError: true);
    }
    if (text.length > 4096) {
      return const ToolResult(
          callId: '', content: 'error: text maksimal 4096 karakter', isError: true);
    }
    final dryRun = args['dry_run'] == true;
    final subject = ((args['subject'] as String?) ?? '').trim();

    if (dryRun) {
      return ToolResult(
        callId: '',
        content: 'DRY RUN — pesan tidak dikirim.\nchannel: $channel\nto: $chatId\n'
            '${subject.isEmpty ? '' : 'subject: $subject\n'}'
            '---\n$text',
      );
    }

    final injected = gateways[channel];
    if (injected != null) {
      final ok = await injected.sendMessage(chatId, text);
      return ToolResult(
        callId: '',
        content: ok ? 'terkirim via $channel' : 'gagal kirim via $channel',
        isError: !ok,
      );
    }

    switch (channel) {
      case 'telegram':
        final token = env['TIKO_TELEGRAM_BOT_TOKEN'];
        if (_missing(token)) return _noCredentials('telegram', 'TIKO_TELEGRAM_BOT_TOKEN');
        return _send(TelegramGateway(botToken: token!), chatId, text, channel);
      case 'discord':
        final hook = env['TIKO_DISCORD_WEBHOOK_URL'];
        if (_missing(hook)) return _noCredentials('discord', 'TIKO_DISCORD_WEBHOOK_URL');
        return _send(DiscordGateway(webhookUrl: hook!), chatId, text, channel);
      case 'slack':
        final hook = env['TIKO_SLACK_WEBHOOK_URL'];
        if (_missing(hook)) return _noCredentials('slack', 'TIKO_SLACK_WEBHOOK_URL');
        return _send(SlackGateway(webhookUrl: hook!), chatId, text, channel);
      case 'whatsapp':
        final phoneId = env['TIKO_WHATSAPP_PHONE_ID'];
        final token = env['TIKO_WHATSAPP_TOKEN'];
        if (_missing(phoneId) || _missing(token)) {
          return _noCredentials('whatsapp', 'TIKO_WHATSAPP_PHONE_ID + TIKO_WHATSAPP_TOKEN');
        }
        return _send(
          WhatsAppGateway(phoneNumberId: phoneId!, accessToken: token!),
          chatId,
          text,
          channel,
        );
      case 'email_sendgrid':
        final key = env['TIKO_SENDGRID_API_KEY'];
        final from = env['TIKO_SENDGRID_FROM'];
        if (_missing(key) || _missing(from)) {
          return _noCredentials('email_sendgrid', 'TIKO_SENDGRID_API_KEY + TIKO_SENDGRID_FROM');
        }
        return _send(
          SendGridEmailGateway(apiKey: key!, fromEmail: from!),
          chatId,
          text,
          channel,
        );
      case 'email':
        final host = env['TIKO_SMTP_HOST'];
        final from = env['TIKO_SMTP_FROM'];
        if (_missing(host) || _missing(from)) {
          return _noCredentials('email', 'TIKO_SMTP_HOST + TIKO_SMTP_FROM');
        }
        final allowlistRaw = env['TIKO_SMTP_ALLOWLIST'] ?? '';
        final allowlist = allowlistRaw
            .split(',')
            .map((s) => s.trim().toLowerCase())
            .where((s) => s.isNotEmpty)
            .toSet();
        final toAddr = chatId.toLowerCase();
        if (allowlist.isNotEmpty && !allowlist.contains(toAddr)) {
          return ToolResult(
            callId: '',
            content: 'penerima $toAddr tidak ada di TIKO_SMTP_ALLOWLIST (fail-closed)',
            isError: true,
          );
        }
        final gw = EmailGateway(
          from: from!,
          host: host!,
          port: int.tryParse(env['TIKO_SMTP_PORT'] ?? '') ?? 25,
          toAllowlist: allowlist,
          defaultTo: chatId,
          useStartTls: (env['TIKO_SMTP_STARTTLS'] ?? '') == 'true',
          username: _blank(env['TIKO_SMTP_USER']) ? null : env['TIKO_SMTP_USER'],
          password: _blank(env['TIKO_SMTP_PASS']) ? null : env['TIKO_SMTP_PASS'],
        );
        try {
          await gw.send(OutboundMessage(
            sessionKey: 'tool:email:$chatId',
            text: subject.isEmpty ? text : 'Subject: $subject\n\n$text',
            markdown: false,
          ));
          return ToolResult(callId: '', content: 'terkirim via email ke $chatId');
        } catch (e) {
          return ToolResult(
              callId: '', content: 'gagal kirim email: $e', isError: true);
        }
      default:
        return ToolResult(
          callId: '',
          content: 'channel tidak dikenal: $channel',
          isError: true,
        );
    }
  }

  Future<ToolResult> _send(
    MessagingGateway gw,
    String chatId,
    String text,
    String channel,
  ) async {
    final ok = await gw.sendMessage(chatId, text);
    return ToolResult(
      callId: '',
      content: ok ? 'terkirim via $channel' : 'gagal kirim via $channel (lihat log)',
      isError: !ok,
    );
  }

  ToolResult _noCredentials(String channel, String envNames) => ToolResult(
        callId: '',
        content: 'channel $channel tidak aktif: env $envNames belum diset '
            '(fail-closed — tidak ada fallback)',
        isError: true,
      );

  static bool _missing(String? v) => v == null || v.trim().isEmpty;
  static bool _blank(String? v) => v == null || v.trim().isEmpty;
}

/// `send_file` — kirim file dari workspace via channel. Saat ini didukung:
/// telegram (sendDocument multipart). Channel lain fail-closed jujur.
/// Path dijail workspace; ukuran dibatasi 50 MB.
class SendFileTool implements Tool {
  SendFileTool({required this.workspaceRoot, Map<String, String>? env})
      : _env = env;

  final String workspaceRoot;
  final Map<String, String>? _env;

  Map<String, String> get env => _env ?? Platform.environment;

  static const maxFileBytes = 50 * 1024 * 1024;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'send_file',
        description:
            'Kirim file dari workspace ke channel. Saat ini hanya telegram '
            '(sendDocument). Ukuran maks 50 MB; path dijail workspace.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'channel': {
              'type': 'string',
              'enum': ['telegram'],
            },
            'chat_id': {'type': 'string'},
            'path': {'type': 'string', 'description': 'Path file relatif workspace.'},
            'caption': {'type': 'string', 'description': 'Caption opsional.'},
          },
          'required': ['channel', 'chat_id', 'path'],
        },
        risk: 'high',
        timeoutSec: 120,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final channel = ((args['channel'] as String?) ?? '').trim().toLowerCase();
    final chatId = ((args['chat_id'] as String?) ?? '').trim();
    final rel = ((args['path'] as String?) ?? '').trim();
    if (channel.isEmpty || chatId.isEmpty || rel.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'error: channel, chat_id, dan path wajib',
        isError: true,
      );
    }
    if (channel != 'telegram') {
      return ToolResult(
        callId: '',
        content: 'kirim file via $channel belum didukung '
            '(didukung: telegram) — fail-closed',
        isError: true,
      );
    }
    final token = env['TIKO_TELEGRAM_BOT_TOKEN'];
    if (token == null || token.trim().isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'channel telegram tidak aktif: env TIKO_TELEGRAM_BOT_TOKEN '
            'belum diset (fail-closed)',
        isError: true,
      );
    }
    final resolved = _resolve(rel);
    if (resolved == null) {
      return ToolResult(
          callId: '', content: 'error: path di luar workspace: $rel', isError: true);
    }
    final f = File(resolved);
    if (!f.existsSync()) {
      return ToolResult(
          callId: '', content: 'error: file tidak ditemukan: $rel', isError: true);
    }
    if (f.lengthSync() > maxFileBytes) {
      return const ToolResult(
          callId: '', content: 'error: file > 50 MB', isError: true);
    }
    final client = http.Client();
    try {
      final req = http.MultipartRequest(
        'POST',
        Uri.parse('https://api.telegram.org/bot$token/sendDocument'),
      )
        ..fields['chat_id'] = chatId
        ..files.add(await http.MultipartFile.fromPath('document', resolved));
      final caption = ((args['caption'] as String?) ?? '').trim();
      if (caption.isNotEmpty) req.fields['caption'] = caption;
      final streamed = await client.send(req).timeout(const Duration(seconds: 90));
      final body = await streamed.stream.bytesToString();
      final ok = streamed.statusCode >= 200 && streamed.statusCode < 300;
      return ToolResult(
        callId: '',
        content: ok
            ? 'file terkirim ke $chatId (${f.lengthSync()} bytes)'
            : 'gagal kirim: HTTP ${streamed.statusCode} $body',
        isError: !ok,
      );
    } on TimeoutException {
      return const ToolResult(
          callId: '', content: 'error: timeout kirim file', isError: true);
    } catch (e) {
      return ToolResult(callId: '', content: 'error: $e', isError: true);
    } finally {
      client.close();
    }
  }

  String? _resolve(String rel) {
    final root = p.normalize(Directory(workspaceRoot).absolute.path);
    final resolved = p.normalize(p.join(root, rel));
    if (resolved != root && !p.isWithin(root, resolved)) return null;
    return resolved;
  }
}

