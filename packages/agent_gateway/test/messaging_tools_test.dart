import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_gateway/agent_gateway.dart';
import 'package:agent_gateway/src/messaging_gateways.dart';
import 'package:test/test.dart';

/// `send_message` / `send_file` — tanpa jaringan nyata: channel dikirim via
/// gateway palsu yang diinjeksi; kredensial dari env TIKO_* (injeksi map).
class _FakeGateway implements MessagingGateway {
  _FakeGateway(this.name, {this.ok = true});

  @override
  final String name;
  final bool ok;
  final List<(String, String)> calls = [];
  final List<List<String>?> attachmentCalls = [];

  @override
  Future<bool> sendMessage(String chatId, String text,
      {List<String>? attachments}) async {
    calls.add((chatId, text));
    attachmentCalls.add(attachments);
    return ok;
  }
}

void main() {
  late Directory tmp;
  late Session session;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('tiko_msg_');
    session = Session(id: 's', channel: 'cli', userKey: 'u');
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  ToolContext ctx() => ToolContext(session: session, workspacePath: tmp.path);

  group('SendMessageTool', () {
    test('tanpa kredensial → fail-closed per channel', () async {
      final tool = SendMessageTool(env: const {}, gateways: const {});
      for (final channel in [
        'telegram',
        'discord',
        'slack',
        'whatsapp',
        'email',
        'email_sendgrid',
      ]) {
        final res = await tool.run({
          'channel': channel,
          'chat_id': '123',
          'text': 'hai',
        }, ctx());
        expect(res.isError, isTrue, reason: 'channel $channel harus ditolak');
        expect(res.content, contains('fail-closed'));
      }
    });

    test('dry_run hanya merender, tidak memanggil gateway', () async {
      final gw = _FakeGateway('telegram');
      final tool = SendMessageTool(gateways: {'telegram': gw});
      final res = await tool.run({
        'channel': 'telegram',
        'chat_id': '42',
        'text': 'pesan uji',
        'dry_run': true,
      }, ctx());
      expect(res.isError, isFalse);
      expect(res.content, contains('DRY RUN'));
      expect(gw.calls, isEmpty);
    });

    test('kirim via gateway terinjeksi', () async {
      final gw = _FakeGateway('slack');
      final tool = SendMessageTool(env: const {}, gateways: {'slack': gw});
      final res = await tool.run({
        'channel': 'slack',
        'chat_id': 'C1',
        'text': 'deploy selesai',
      }, ctx());
      expect(res.isError, isFalse);
      expect(res.content, contains('terkirim via slack'));
      expect(gw.calls.single.$1, 'C1');
      expect(gw.calls.single.$2, 'deploy selesai');
    });

    test('gateway gagal → isError jujur', () async {
      final gw = _FakeGateway('telegram', ok: false);
      final tool = SendMessageTool(env: const {}, gateways: {'telegram': gw});
      final res = await tool.run({
        'channel': 'telegram',
        'chat_id': '42',
        'text': 'x',
      }, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('gagal kirim'));
    });

    test('email allowlist menolak penerima di luar daftar', () async {
      final tool = SendMessageTool(env: const {
        'TIKO_SMTP_HOST': 'smtp.example.test',
        'TIKO_SMTP_FROM': 'bot@example.test',
        'TIKO_SMTP_ALLOWLIST': 'bos@example.test',
      });
      final res = await tool.run({
        'channel': 'email',
        'chat_id': 'orang-lain@example.test',
        'text': 'hai',
      }, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('TIKO_SMTP_ALLOWLIST'));
    });

    test('validasi input: text kosong, panjang, channel tak dikenal', () async {
      final tool = SendMessageTool(env: const {}, gateways: const {});
      final kosong = await tool.run({
        'channel': 'telegram',
        'chat_id': '1',
        'text': '   ',
      }, ctx());
      expect(kosong.isError, isTrue);
      final panjang = await tool.run({
        'channel': 'telegram',
        'chat_id': '1',
        'text': 'a' * 4097,
      }, ctx());
      expect(panjang.isError, isTrue);
      final asing = await tool.run({
        'channel': 'irc',
        'chat_id': '1',
        'text': 'x',
      }, ctx());
      expect(asing.isError, isTrue);
    });
  });

  group('SendFileTool', () {
    test('path di luar workspace ditolak', () async {
      final tool = SendFileTool(workspaceRoot: tmp.path, env: const {
        'TIKO_TELEGRAM_BOT_TOKEN': 'token-uji',
      });
      final res = await tool.run({
        'channel': 'telegram',
        'chat_id': '42',
        'path': '../rahasia.txt',
      }, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('di luar workspace'));
    });

    test('channel tanpa kredensial fail-closed', () async {
      File('${tmp.path}/a.txt').writeAsStringSync('x');
      final tool = SendFileTool(workspaceRoot: tmp.path, env: const {});
      final res = await tool.run({
        'channel': 'discord',
        'chat_id': '42',
        'path': 'a.txt',
      }, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('fail-closed'));
    });

    test('attachment diteruskan ke gateway terinjeksi', () async {
      File('${tmp.path}/a.txt').writeAsStringSync('x');
      final gateway = _FakeGateway('discord');
      final tool = SendFileTool(
        workspaceRoot: tmp.path,
        env: const {},
        gateways: {'discord': gateway},
      );
      final res = await tool.run({
        'channel': 'discord',
        'chat_id': '42',
        'path': 'a.txt',
        'caption': 'laporan',
      }, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(gateway.calls.single.$2, 'laporan');
      expect(gateway.attachmentCalls.single, [
        '${tmp.path}/a.txt',
      ]);
    });
  });
}
