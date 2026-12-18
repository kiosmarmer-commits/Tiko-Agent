import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// `email` tool — server IMAP palsu di loopback (tanpa jaringan nyata).
/// Server menjawab per perintah dengan tag-echo; literal `{n}` didukung
/// untuk respons FETCH. Kredensial dari injeksi map env TIKO_IMAP_*.
class _FakeImapServer {
  _FakeImapServer(this._handler);

  final void Function(String tag, String cmd, _FakeImapServer self) _handler;
  ServerSocket? _server;
  Socket? _client;
  final List<String> commands = [];

  Future<int> start() async {
    _server = await ServerSocket.bind('127.0.0.1', 0);
    _server!.listen((socket) {
      _client = socket;
      socket.writeln('* OK fake IMAP siap');
      final buffer = <int>[];
      socket.listen((data) {
        buffer.addAll(data);
        while (true) {
          final idx = buffer.indexOf(10);
          if (idx < 0) break;
          final line = utf8
              .decode(buffer.sublist(0, idx), allowMalformed: true)
              .trim();
          buffer.removeRange(0, idx + 1);
          if (line.isEmpty) continue;
          if (line.startsWith('Tlogout')) {
            socket.writeln('Tlogout OK bye');
            socket.flush().then((_) => socket.close());
            continue;
          }
          final space = line.indexOf(' ');
          final tag = space < 0 ? line : line.substring(0, space);
          final cmd = space < 0 ? '' : line.substring(space + 1);
          commands.add(cmd);
          _handler(tag, cmd, this);
        }
      });
    });
    return _server!.port;
  }

  void reply(String tag, String text) {
    _client?.writeln('$tag $text');
  }

  void untagged(String line) {
    _client?.writeln(line);
  }

  /// Kirim baris untagged + literal `{n}` + penutup, lalu tagged OK.
  void replyFetchLiteral(String tag, String untaggedPrefix, List<int> body) {
    final c = _client;
    if (c == null) return;
    c.write('$untaggedPrefix {${body.length}}\r\n');
    c.add(body);
    c.writeln();
    c.writeln('$tag OK selesai');
  }

  Future<void> stop() async {
    _client?.destroy();
    await _server?.close();
  }

  String lastCommandStartingWith(String prefix) => commands.firstWhere(
    (c) => c.startsWith(prefix),
    orElse: () => '<tidak ada>',
  );
}

Session _session() => Session(id: 's', channel: 'cli', userKey: 'u');

EmailReadTool _tool(Map<String, String> env, int port) => EmailReadTool(
  env: {
    ...env,
    'TIKO_IMAP_HOST': '127.0.0.1',
    'TIKO_IMAP_PORT': '$port',
    'TIKO_IMAP_TLS': '0',
    'TIKO_IMAP_USER': 'budi',
    'TIKO_IMAP_PASS': 'rahasia',
  },
  connector: (host, port, tls) => Socket.connect(host, port),
);

/// Pesan MIME multipart sederhana dengan satu attachment base64.
List<int> _multipartMessage() {
  const text =
      'Content-Type: multipart/mixed; '
      'boundary="BND"\r\n'
      'From: a@contoh.id\r\n'
      'To: b@contoh.id\r\n'
      'Subject: Laporan uji\r\n'
      'Date: Mon, 01 Dec 2025 10:00:00 +0700\r\n'
      '\r\n'
      '--BND\r\n'
      'Content-Type: text/plain; charset=utf-8\r\n'
      '\r\n'
      'Halo isi pesan.\r\n'
      '--BND\r\n'
      'Content-Type: application/pdf; name="laporan.pdf"\r\n'
      'Content-Disposition: attachment; filename="laporan.pdf"\r\n'
      'Content-Transfer-Encoding: base64\r\n'
      '\r\n'
      'UERGLURBVEEtMTIz\r\n'
      '--BND--\r\n';
  return utf8.encode(text);
}

void main() {
  late Directory tmp;
  late Session session;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('tiko_email_');
    session = _session();
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  ToolContext ctx() => ToolContext(session: session, workspacePath: tmp.path);

  group('EmailReadTool', () {
    test('tanpa kredensial env → fail-closed tanpa koneksi', () async {
      final tool = EmailReadTool(env: const {});
      final res = await tool.run({'action': 'list'}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('fail-closed'));
    });

    test('action tidak dikenal → error jujur', () async {
      final tool = EmailReadTool(
        env: const {
          'TIKO_IMAP_HOST': '127.0.0.1',
          'TIKO_IMAP_USER': 'budi',
          'TIKO_IMAP_PASS': 'rahasia',
        },
      );
      final res = await tool.run({'action': 'delete_all'}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('list|read|attachment|mark_seen'));
    });

    test('list all → SEARCH + FETCH header per uid', () async {
      final server = _FakeImapServer((tag, cmd, s) {
        if (cmd.startsWith('UID SEARCH')) {
          s.untagged('* SEARCH 101 102');
          s.reply(tag, 'OK selesai');
        } else if (cmd.startsWith('UID FETCH')) {
          final uid = RegExp(r'UID FETCH (\d+)').firstMatch(cmd)!.group(1);
          const header = 'From: a@contoh.id\r\nSubject: Halo\r\n\r\n';
          s.replyFetchLiteral(
            tag,
            '* 1 FETCH (UID $uid RFC822.SIZE 240 FLAGS (\\Seen) '
            'BODY[HEADER.FIELDS (FROM TO SUBJECT DATE)]',
            utf8.encode(header),
          );
        } else {
          s.reply(tag, 'OK');
        }
      });
      final port = await server.start();
      try {
        final res = await _tool(const {}, port).run({'action': 'list'}, ctx());
        expect(res.isError, isFalse, reason: res.content);
        expect(res.content, contains('2 dari 2 pesan'));
        expect(res.content, contains('uid=101'));
        expect(res.content, contains('uid=102'));
        expect(res.content, contains('Subject: Halo'));
        expect(server.lastCommandStartingWith('UID SEARCH'), 'UID SEARCH ALL');
        expect(
          server.commands.where((c) => c.startsWith('LOGIN')),
          hasLength(1),
        );
      } finally {
        await server.stop();
      }
    });

    test('list query tidak valid + from: kosong → error jujur', () async {
      final server = _FakeImapServer((tag, cmd, s) {
        s.reply(tag, 'OK');
      });
      final port = await server.start();
      try {
        final tool = _tool(const {}, port);
        final r1 = await tool.run({'action': 'list', 'query': 'wat'}, ctx());
        expect(r1.isError, isTrue);
        expect(r1.content, contains('all|unseen|from:<teks>|subject:<teks>'));
        final r2 = await tool.run({'action': 'list', 'query': 'from:'}, ctx());
        expect(r2.isError, isTrue);
        expect(r2.content, contains('from: butuh teks'));
      } finally {
        await server.stop();
      }
    });

    test('read → body text/plain + daftar attachment', () async {
      final server = _FakeImapServer((tag, cmd, s) {
        if (cmd.startsWith('UID FETCH')) {
          s.replyFetchLiteral(
            tag,
            '* 101 FETCH (UID 101 FLAGS () BODY[] ',
            _multipartMessage(),
          );
        } else {
          s.reply(tag, 'OK');
        }
      });
      final port = await server.start();
      try {
        final res = await _tool(
          const {},
          port,
        ).run({'action': 'read', 'uid': 101}, ctx());
        expect(res.isError, isFalse, reason: res.content);
        expect(res.content, contains('Subject: Laporan uji'));
        expect(res.content, contains('Halo isi pesan.'));
        expect(res.content, contains('laporan.pdf'));
      } finally {
        await server.stop();
      }
    });

    test('read tanpa uid → error; pesan kosong → error', () async {
      final server = _FakeImapServer((tag, cmd, s) {
        if (cmd.startsWith('UID FETCH')) {
          s.reply(tag, '* 101 FETCH (UID 101 FLAGS ())');
          s.reply(tag, 'OK selesai');
        } else {
          s.reply(tag, 'OK');
        }
      });
      final port = await server.start();
      try {
        final tool = _tool(const {}, port);
        final r1 = await tool.run({'action': 'read'}, ctx());
        expect(r1.isError, isTrue);
        expect(r1.content, contains('uid wajib'));
        final r2 = await tool.run({'action': 'read', 'uid': 101}, ctx());
        expect(r2.isError, isTrue);
        expect(r2.content, contains('tidak ditemukan atau kosong'));
      } finally {
        await server.stop();
      }
    });

    test('attachment → base64 ter-decode, tersimpan di data/email', () async {
      final server = _FakeImapServer((tag, cmd, s) {
        if (cmd.startsWith('UID FETCH')) {
          s.replyFetchLiteral(
            tag,
            '* 101 FETCH (UID 101 BODY[] ',
            _multipartMessage(),
          );
        } else {
          s.reply(tag, 'OK');
        }
      });
      final port = await server.start();
      try {
        final res = await _tool(const {}, port).run({
          'action': 'attachment',
          'uid': 101,
          'filename': 'laporan.pdf',
        }, ctx());
        expect(res.isError, isFalse, reason: res.content);
        final f = File('${tmp.path}/data/email/laporan.pdf');
        expect(f.existsSync(), isTrue);
        expect(utf8.decode(f.readAsBytesSync()), 'PDF-DATA-123');
        expect(res.content, contains('data/email/laporan.pdf'));
      } finally {
        await server.stop();
      }
    });

    test(
      'attachment nama berbahaya di-sanitize; tanpa attachment → error',
      () async {
        final server = _FakeImapServer((tag, cmd, s) {
          if (cmd.startsWith('UID FETCH 101')) {
            final raw = utf8.encode(
              'Content-Type: text/plain\r\n'
              'Content-Disposition: attachment; filename="../../x.csv"\r\n'
              '\r\n'
              'a,b\r\n',
            );
            s.replyFetchLiteral(tag, '* 101 FETCH (UID 101 BODY[] ', raw);
          } else if (cmd.startsWith('UID FETCH')) {
            final raw = utf8.encode(
              'Content-Type: text/plain\r\n\r\ntanpa lampiran\r\n',
            );
            s.replyFetchLiteral(tag, '* 999 FETCH (UID 999 BODY[] ', raw);
          } else {
            s.reply(tag, 'OK');
          }
        });
        final port = await server.start();
        try {
          final res = await _tool(
            const {},
            port,
          ).run({'action': 'attachment', 'uid': 101}, ctx());
          expect(res.isError, isFalse, reason: res.content);
          expect(res.content, contains('data/email/_.._x.csv'));
          expect(File('${tmp.path}/data/email/_.._x.csv').existsSync(), isTrue);

          final r2 = await _tool(
            const {},
            port,
          ).run({'action': 'attachment', 'uid': 999}, ctx());
          expect(r2.isError, isTrue);
          expect(r2.content, contains('tidak ada attachment'));
        } finally {
          await server.stop();
        }
      },
    );

    test('mark_seen → UID STORE +FLAGS (\\Seen)', () async {
      final server = _FakeImapServer((tag, cmd, s) {
        if (cmd.startsWith('UID STORE')) {
          s.untagged('* 101 FETCH (FLAGS (\\Seen))');
          s.reply(tag, 'OK selesai');
        } else {
          s.reply(tag, 'OK');
        }
      });
      final port = await server.start();
      try {
        final res = await _tool(
          const {},
          port,
        ).run({'action': 'mark_seen', 'uid': 101}, ctx());
        expect(res.isError, isFalse, reason: res.content);
        expect(res.content, contains('ditandai'));
        expect(
          server.lastCommandStartingWith('UID STORE'),
          'UID STORE 101 +FLAGS (\\Seen)',
        );
      } finally {
        await server.stop();
      }
    });

    test('label → UID STORE +FLAGS keyword, remove → -FLAGS', () async {
      final server = _FakeImapServer((tag, cmd, s) {
        if (cmd.startsWith('UID STORE')) {
          s.untagged('* 101 FETCH (FLAGS (penting arsip))');
          s.reply(tag, 'OK selesai');
        } else {
          s.reply(tag, 'OK');
        }
      });
      final port = await server.start();
      try {
        final res = await _tool(const {}, port).run({
          'action': 'label',
          'uid': 101,
          'labels': 'penting, arsip',
        }, ctx());
        expect(res.isError, isFalse, reason: res.content);
        expect(res.content, contains('tambah'));
        expect(
          server.lastCommandStartingWith('UID STORE'),
          'UID STORE 101 +FLAGS (penting arsip)',
        );

        final res2 = await _tool(const {}, port).run({
          'action': 'label',
          'uid': 101,
          'labels': 'penting',
          'remove': true,
        }, ctx());
        expect(res2.isError, isFalse, reason: res2.content);
        expect(res2.content, contains('hapus'));
        expect(server.commands.last, 'UID STORE 101 -FLAGS (penting)');
      } finally {
        await server.stop();
      }
    });

    test('label: system flag backslash ditolak (kecuali \\Seen), keyword '
        'invalid ditolak', () async {
      final server = _FakeImapServer((tag, cmd, s) {
        s.reply(tag, 'OK');
      });
      final port = await server.start();
      try {
        final res = await _tool(
          const {},
          port,
        ).run({'action': 'label', 'uid': 101, 'labels': r'\Deleted'}, ctx());
        expect(res.isError, isTrue);
        expect(res.content, contains('tidak valid'));
        expect(server.commands.any((c) => c.startsWith('UID STORE')), isFalse);

        final res2 = await _tool(const {}, port).run({
          'action': 'label',
          'uid': 101,
          'labels': 'label;injeksi',
        }, ctx());
        expect(res2.isError, isTrue);
        expect(server.commands.any((c) => c.startsWith('UID STORE')), isFalse);

        final res3 = await _tool(
          const {},
          port,
        ).run({'action': 'label', 'uid': 101, 'labels': r'\Seen'}, ctx());
        expect(res3.isError, isFalse, reason: res3.content);
        expect(
          server.lastCommandStartingWith('UID STORE'),
          r'UID STORE 101 +FLAGS (\Seen)',
        );
      } finally {
        await server.stop();
      }
    });

    test('login gagal → error jujur, tanpa SELECT', () async {
      final server = _FakeImapServer((tag, cmd, s) {
        if (cmd.startsWith('LOGIN')) {
          s.reply(tag, 'NO [AUTHENTICATIONFAILED] salah');
        } else {
          s.reply(tag, 'OK');
        }
      });
      final port = await server.start();
      try {
        final res = await _tool(const {}, port).run({'action': 'list'}, ctx());
        expect(res.isError, isTrue);
        expect(res.content, contains('login gagal'));
        expect(server.commands.any((c) => c.startsWith('SELECT')), isFalse);
      } finally {
        await server.stop();
      }
    });

    test('koneksi terputus tanpa greeting → error jujur', () async {
      final server = ServerSocket.bind('127.0.0.1', 0).then((s) {
        s.listen((socket) {
          socket.destroy();
        });
        return s;
      });
      final srv = await server;
      try {
        final res = await _tool(
          const {},
          srv.port,
        ).run({'action': 'list'}, ctx());
        expect(res.isError, isTrue);
        expect(
          res.content,
          anyOf(
            contains('greeting'),
            contains('terputus'),
            contains('koneksi'),
          ),
        );
      } finally {
        await srv.close();
      }
    });

    test('pesan melebihi cap → ditolak', () async {
      final server = _FakeImapServer((tag, cmd, s) {
        if (cmd.startsWith('UID FETCH')) {
          s.replyFetchLiteral(
            tag,
            '* 101 FETCH (UID 101 BODY[] ',
            List.filled(2048, 65),
          );
        } else {
          s.reply(tag, 'OK');
        }
      });
      final port = await server.start();
      try {
        final tool = EmailReadTool(
          env: {
            'TIKO_IMAP_HOST': '127.0.0.1',
            'TIKO_IMAP_PORT': '$port',
            'TIKO_IMAP_TLS': '0',
            'TIKO_IMAP_USER': 'budi',
            'TIKO_IMAP_PASS': 'rahasia',
          },
          maxMessageBytes: 1024,
          connector: (host, port, tls) => Socket.connect(host, port),
        );
        final res = await tool.run({'action': 'read', 'uid': 101}, ctx());
        expect(res.isError, isTrue);
        expect(res.content, contains('terlalu besar'));
      } finally {
        await server.stop();
      }
    });

    test('literal IMAP raksasa dari server → ditolak fail-closed', () async {
      final server = _FakeImapServer((tag, cmd, s) {
        if (cmd.startsWith('UID FETCH')) {
          s.untagged('* 101 FETCH (UID 101 BODY[] {50000000}');
        } else {
          s.reply(tag, 'OK');
        }
      });
      final port = await server.start();
      try {
        final res = await _tool(
          const {},
          port,
        ).run({'action': 'read', 'uid': 101}, ctx());
        expect(res.isError, isTrue);
        expect(res.content, contains('terlalu besar'));
      } finally {
        await server.stop();
      }
    });
  });
}
