import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late Session session;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('browser_fix_');
    session = Session(id: 's', channel: 'cli', userKey: 'u');
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  ToolContext ctx() => ToolContext(session: session, workspacePath: tmp.path);

  group('BrowserTool.fillFormJs (regresi JS rusak)', () {
    test('key/value di-encode, tanpa braces literal', () {
      final js = BrowserTool.fillFormJs({
        'email': "o'brien",
        'name': 'bar\\baz',
      });
      // value ter-encode sebagai string JSON aman
      expect(js, contains(jsonEncode("o'brien")));
      expect(js, contains(jsonEncode('bar\\baz')));
      // tidak ada sisa pola lama '{key}': '{value}'
      expect(js, isNot(contains("'{")));
      expect(js, isNot(contains("}'")));
    });

    test('selector name attribute dibangun dengan escape kutipan', () {
      final js = BrowserTool.fillFormJs({'na"me': 'x'});
      final combined =
          r'[name="na\"me"], input[name="na\"me"], textarea[name="na\"me"]';
      // selector ter-encode sebagai string JSON aman di dalam `sel:`
      expect(js, contains(jsonEncode(combined)));
    });

    test('satu querySelector string per entri (bukan multi-argumen)', () {
      final js = BrowserTool.fillFormJs({'a': '1'});
      expect(js, contains('document.querySelector(entry.sel)'));
      expect(js, isNot(contains('document.querySelector([')));
    });
  });

  group('BrowserTool path output fail-closed', () {
    test(
      'screenshot_path di luar workspace ditolak sebelum sesi dibuka',
      () async {
        final tool = BrowserTool(chromePath: '/nonexistent/chrome');
        final out = await tool.execute({
          'action': 'screenshot',
          'screenshot_path': '/etc/evil.png',
        }, workspacePath: tmp.path);
        final decoded = jsonDecode(out) as Map<String, dynamic>;
        expect(decoded['success'], isFalse);
        expect(decoded['error'], contains('fail-closed'));
      },
    );

    test('pdf_path di luar workspace ditolak', () async {
      final tool = BrowserTool(chromePath: '/nonexistent/chrome');
      final out = await tool.execute({
        'action': 'pdf',
        'pdf_path': '${tmp.parent.path}/outside.pdf',
      }, workspacePath: tmp.path);
      final decoded = jsonDecode(out) as Map<String, dynamic>;
      expect(decoded['success'], isFalse);
      expect(decoded['error'], contains('fail-closed'));
    });

    test('run() menandai isError ketika eksekusi gagal', () async {
      final tool = BrowserTool(chromePath: '/nonexistent/chrome');
      final result = await tool.run({
        'action': 'navigate',
        'url': 'https://example.com',
      }, ctx());
      expect(result.isError, isTrue);
      final decoded = jsonDecode(result.content) as Map<String, dynamic>;
      expect(decoded['success'], isFalse);
    });

    test('penolakan permission tetap isError', () async {
      final tool = BrowserTool(
        chromePath: '/nonexistent/chrome',
        permissions: const BrowserPermissions(
          readUrl: false,
          executeUrl: false,
          downloadUrl: false,
        ),
      );
      final result = await tool.run({'action': 'navigate'}, ctx());
      expect(result.isError, isTrue);
    });
  });

  group('CdpSession.screenshot (regresi sarang JSON)', () {
    test('membaca result.data, bukan data mentah', () async {
      final server = await HttpServer.bind('127.0.0.1', 0);
      final expected = base64.encode(utf8.encode('png-bytes'));
      final sub = server.listen((request) async {
        final ws = await WebSocketTransformer.upgrade(request);
        ws.listen((raw) {
          final msg = jsonDecode(raw as String) as Map<String, dynamic>;
          final id = msg['id'];
          final method = msg['method'] as String?;
          final result = switch (method) {
            'Target.createTarget' => {'targetId': 't1'},
            'Target.attachToTarget' => {'sessionId': 's1'},
            'Page.captureScreenshot' => {'data': expected},
            _ => <String, dynamic>{},
          };
          ws.add(jsonEncode({'id': id, 'result': result}));
        });
      });
      try {
        final session = CdpSession(
          wsEndpoint: 'ws://127.0.0.1:${server.port}',
          timeout: const Duration(seconds: 5),
        );
        await session.open();
        final data = await session.screenshot();
        expect(data, expected);
        await session.close();
      } finally {
        await sub.cancel();
        await server.close(force: true);
      }
    });
  });
}
