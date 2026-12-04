import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/// Tool kategori deferred (docs/23): notify_push, ocr_local, calendar_ics,
/// upload_webdav. Tanpa jaringan nyata (MockClient) dan tanpa binary riil
/// (skrip tesseract palsu); SSRF di-stub agar test deterministik.
class _NoopSsrf extends SsrfGuard {
  @override
  Future<String?> checkUrl(String url) async => null;
}

void main() {
  late Directory tmp;
  late Session session;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('tiko_deferred_');
    session = Session(id: 's', channel: 'cli', userKey: 'u');
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  ToolContext ctx() => ToolContext(session: session, workspacePath: tmp.path);

  group('NotifyPushTool', () {
    test('tanpa TIKO_NOTIFY_PUSH_URL → fail-closed', () async {
      final tool = NotifyPushTool(env: const {});
      final res = await tool.run({'message': 'halo'}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('fail-closed'));
    });

    test('POST sukses: body JSON + Bearer token', () async {
      http.Request? captured;
      final client = MockClient((req) async {
        captured = req;
        return http.Response('', 200);
      });
      final tool = NotifyPushTool(
        env: const {
          'TIKO_NOTIFY_PUSH_URL': 'https://push.example.test/notify',
          'TIKO_NOTIFY_PUSH_TOKEN': 'tok-rahasia',
        },
        client: client,
        ssrf: _NoopSsrf(),
      );
      final res = await tool.run(
          {'title': 'Judul', 'message': 'isi pesan', 'priority': 'high'}, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('HTTP 200'));
      final body = jsonDecode(captured!.body) as Map<String, dynamic>;
      expect(body['title'], 'Judul');
      expect(body['message'], 'isi pesan');
      expect(body['priority'], 'high');
      expect(captured!.headers['Authorization'], 'Bearer tok-rahasia');
    });

    test('message kosong → error; non-2xx → error jujur', () async {
      final client = MockClient((req) async => http.Response('nope', 503));
      final tool = NotifyPushTool(
        env: const {
          'TIKO_NOTIFY_PUSH_URL': 'https://push.example.test/notify',
        },
        client: client,
        ssrf: _NoopSsrf(),
      );
      final r1 = await tool.run({'message': '  '}, ctx());
      expect(r1.isError, isTrue);
      expect(r1.content, contains('message wajib'));
      final r2 = await tool.run({'message': 'x'}, ctx());
      expect(r2.isError, isTrue);
      expect(r2.content, contains('503'));
    });
  });

  group('OcrLocalTool', () {
    test('binary tidak ada → error jujur (fail-closed)', () async {
      File('${tmp.path}/page.png').writeAsBytesSync([137, 80, 78, 71]);
      final tool = OcrLocalTool(env: const {
        'TIKO_OCR_BIN': '/tiko-tidak-ada/tesseract-palsu',
      });
      final res = await tool.run({'path': 'page.png'}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('tidak tersedia'));
      expect(res.content, contains('TIKO_OCR_BIN'));
    });

    test('path di luar workspace / ekstensi tak didukung → ditolak',
        () async {
      final tool = OcrLocalTool(env: const {});
      final r1 = await tool.run({'path': '../luar.png'}, ctx());
      expect(r1.isError, isTrue);
      expect(r1.content, contains('di luar workspace'));
      File('${tmp.path}/doc.txt').writeAsStringSync('bukan gambar');
      final r2 = await tool.run({'path': 'doc.txt'}, ctx());
      expect(r2.isError, isTrue);
      expect(r2.content, contains('ekstensi'));
    });

    test('skrip tesseract palsu → teks OCR dikembalikan', () async {
      final fakeBin = File('${tmp.path}/fake-tesseract.sh');
      fakeBin.writeAsStringSync('#!/bin/sh\necho -n "Teks hasil OCR"\n');
      await Process.run('chmod', ['+x', fakeBin.path]);
      File('${tmp.path}/page.png').writeAsBytesSync([137, 80, 78, 71]);
      final tool = OcrLocalTool(env: {
        'TIKO_OCR_BIN': fakeBin.path,
      });
      final res = await tool.run({'path': 'page.png', 'lang': 'eng'}, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, 'Teks hasil OCR');
    });

    test('exit non-zero → error dengan stderr', () async {
      final fakeBin = File('${tmp.path}/fake-tesseract-fail.sh');
      fakeBin.writeAsStringSync('#!/bin/sh\necho "rusak" >&2\nexit 1\n');
      await Process.run('chmod', ['+x', fakeBin.path]);
      File('${tmp.path}/page.png').writeAsBytesSync([137, 80, 78, 71]);
      final tool = OcrLocalTool(env: {'TIKO_OCR_BIN': fakeBin.path});
      final res = await tool.run({'path': 'page.png'}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('exit=1'));
    });
  });

  group('CalendarIcsTool', () {
    test('parse VEVENT: unfold + escape + filter + limit', () async {
      File('${tmp.path}/kal.ics').writeAsStringSync(
          'BEGIN:VCALENDAR\r\n'
          'BEGIN:VEVENT\r\n'
          'SUMMARY:Rapat tim\\, mingguan\r\n'
          'DTSTART:20261207T090000Z\r\n'
          'DTEND:20261207T100000Z\r\n'
          'LOCATION:Ruang A\r\n'
          'DESCRIPTION:Agenda:\\n- review\\n- plan\r\n'
          'END:VEVENT\r\n'
          'BEGIN:VEVENT\r\n'
          'SUMMARY:One-on-one\r\n'
          'DTSTART:20261208T140000Z\r\n'
          'END:VEVENT\r\n'
          'BEGIN:VEVENT\r\n'
          'SUMMARY:Rapat klien\r\n'
          'DTSTART:20261209T020000Z\r\n'
          'END:VEVENT\r\n'
          'END:VCALENDAR\r\n');
      final tool = const CalendarIcsTool();
      final res = await tool.run({'path': 'kal.ics'}, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('3 dari 3 event'));
      expect(res.content, contains('Rapat tim, mingguan'));
      expect(res.content, contains('Agenda:\n- review'));
      expect(res.content, contains('One-on-one'));

      final r2 = await tool.run(
          {'path': 'kal.ics', 'query': 'rapat', 'limit': 1}, ctx());
      expect(r2.isError, isFalse, reason: r2.content);
      expect(r2.content, contains('1 dari 2 event'));
    });

    test('path jail + file absen + tanpa VEVENT', () async {
      final tool = const CalendarIcsTool();
      final r1 = await tool.run({'path': '../luar.ics'}, ctx());
      expect(r1.isError, isTrue);
      expect(r1.content, contains('di luar workspace'));
      final r2 = await tool.run({'path': 'absen.ics'}, ctx());
      expect(r2.isError, isTrue);
      expect(r2.content, contains('tidak ada'));
      File('${tmp.path}/kosong.ics').writeAsStringSync('BEGIN:VCALENDAR\n');
      final r3 = await tool.run({'path': 'kosong.ics'}, ctx());
      expect(r3.isError, isFalse);
      expect(r3.content, contains('tidak ada VEVENT'));
    });
  });

  group('UploadWebdavTool', () {
    test('PUT sukses: isi file + basic auth + content-type', () async {
      http.Request? captured;
      final client = MockClient((req) async {
        captured = req;
        return http.Response('', 201);
      });
      File('${tmp.path}/laporan.pdf').writeAsBytesSync([1, 2, 3, 4]);
      final tool = UploadWebdavTool(
        env: const {
          'TIKO_WEBDAV_USER': 'budi',
          'TIKO_WEBDAV_PASS': 'rahasia',
        },
        client: client,
        ssrf: _NoopSsrf(),
      );
      final res = await tool.run(
          {'url': 'https://dav.example.test/dir/laporan.pdf', 'path': 'laporan.pdf'},
          ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('HTTP 201'));
      expect(captured!.method, 'PUT');
      expect(captured!.bodyBytes, [1, 2, 3, 4]);
      expect(captured!.headers['Authorization'],
          'Basic ${base64Encode(utf8.encode('budi:rahasia'))}');
      expect(captured!.headers['Content-Type'], 'application/pdf');
    });

    test('hanya satu kredensial → fail-closed; path jail', () async {
      final tool = UploadWebdavTool(
        env: const {'TIKO_WEBDAV_USER': 'budi'},
        client: MockClient((req) async => http.Response('', 200)),
        ssrf: _NoopSsrf(),
      );
      File('${tmp.path}/a.txt').writeAsStringSync('x');
      final r1 = await tool.run(
          {'url': 'https://dav.example.test/a.txt', 'path': 'a.txt'}, ctx());
      expect(r1.isError, isTrue);
      expect(r1.content, contains('berdua'));
      final r2 = await tool.run(
          {'url': 'https://dav.example.test/a.txt', 'path': '../a.txt'}, ctx());
      expect(r2.isError, isTrue);
      expect(r2.content, contains('di luar workspace'));
    });

    test('WebDAV menolak (4xx) → error jujur', () async {
      final client = MockClient((req) async => http.Response('locked', 423));
      final tool = UploadWebdavTool(
        env: const {},
        client: client,
        ssrf: _NoopSsrf(),
      );
      File('${tmp.path}/a.txt').writeAsStringSync('x');
      final res = await tool.run(
          {'url': 'https://dav.example.test/a.txt', 'path': 'a.txt'}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('423'));
    });
  });
}
