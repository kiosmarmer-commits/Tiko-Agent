import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late Session session;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('calt_');
    session = Session(id: 's', channel: 'cli', userKey: 'u');
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  ToolContext ctx() => ToolContext(session: session, workspacePath: tmp.path);

  group('calendar_ics_write', () {
    test('buat file .ics baru dengan event valid', () async {
      const tool = CalendarIcsWriteTool();
      final r = await tool.run({
        'path': 'kalender.ics',
        'events': [
          {
            'summary': 'Standup; tim',
            'start': '2026-03-01T09:00:00Z',
            'end': '2026-03-01T09:15:00Z',
            'location': 'Ruang A',
          },
        ],
      }, ctx());
      expect(r.isError, isFalse, reason: r.content);
      final content = File('${tmp.path}/kalender.ics').readAsStringSync();
      expect(content, contains('BEGIN:VCALENDAR'));
      expect(content, contains('SUMMARY:Standup\\; tim'));
      expect(content, contains('DTSTART:20260301T090000Z'));
      expect(content, contains('END:VEVENT'));
    });

    test('gabung ke file .ics yang sudah ada', () async {
      const tool = CalendarIcsWriteTool();
      final r1 = await tool.run({
        'path': 'k.ics',
        'events': [
          {'summary': 'Satu', 'start': '2026-03-01T09:00:00Z'},
        ],
      }, ctx());
      expect(r1.isError, isFalse);
      final r2 = await tool.run({
        'path': 'k.ics',
        'events': [
          {'summary': 'Dua', 'start': '2026-03-02T09:00:00Z'},
        ],
      }, ctx());
      expect(r2.isError, isFalse);
      expect(r2.content, contains('total file 2 event'));
      final content = File('${tmp.path}/k.ics').readAsStringSync();
      expect(RegExp('END:VCALENDAR').allMatches(content).length, 1);
    });

    test('fail-closed: path luar workspace, event kosong, end < start',
        () async {
      const tool = CalendarIcsWriteTool();
      final r1 = await tool.run({
        'path': '../keluar.ics',
        'events': [
          {'summary': 'x', 'start': '2026-03-01T09:00:00Z'},
        ],
      }, ctx());
      expect(r1.isError, isTrue);
      expect(r1.content, contains('di luar workspace'));

      final r2 = await tool.run({
        'path': 'k.ics',
        'events': [
          {'summary': '', 'start': '2026-03-01T09:00:00Z'},
        ],
      }, ctx());
      expect(r2.isError, isTrue);

      final r3 = await tool.run({
        'path': 'k.ics',
        'events': [
          {
            'summary': 'x',
            'start': '2026-03-02T09:00:00Z',
            'end': '2026-03-01T09:00:00Z',
          },
        ],
      }, ctx());
      expect(r3.isError, isTrue);
      expect(r3.content, contains('end harus setelah start'));
    });
  });

  group('calendar_gcal', () {
    test('token wajib env:VAR dan env harus ada (fail-closed)', () async {
      const tool = CalendarGcalTool();
      final r1 = await tool.run({
        'action': 'list',
        'token_env': 'GTOKEN',
      }, ctx());
      expect(r1.isError, isTrue);
      expect(r1.content, contains('env:VAR'));
    });

    test('list memanggil REST v3 dengan Bearer token', () async {
      String? auth;
      Uri? url;
      final tool = CalendarGcalTool(
        env: const {'GTOKEN': 'tok123'},
        transport: (method, u, headers, body) async {
          auth = headers['Authorization'];
          url = u;
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'summary': 'Rapat rutin',
                  'start': {'dateTime': '2026-03-01T09:00:00Z'},
                },
              ],
            }),
            200,
          );
        },
      );
      final r = await tool.run({
        'action': 'list',
        'token_env': 'env:GTOKEN',
      }, ctx());
      expect(r.isError, isFalse, reason: r.content);
      expect(r.content, contains('Rapat rutin'));
      expect(auth, 'Bearer tok123');
      expect(url!.host, 'www.googleapis.com');
    });

    test('create mengirim payload event JSON', () async {
      String? sentBody;
      final tool = CalendarGcalTool(
        env: const {'GTOKEN': 'tok123'},
        transport: (method, u, headers, body) async {
          sentBody = body;
          return http.Response(
            jsonEncode({'id': 'e1', 'htmlLink': 'https://cal/x'}),
            200,
          );
        },
      );
      final r = await tool.run({
        'action': 'create',
        'token_env': 'env:GTOKEN',
        'summary': 'Demo',
        'start': '2026-03-05T10:00:00Z',
      }, ctx());
      expect(r.isError, isFalse, reason: r.content);
      final payload = jsonDecode(sentBody!) as Map<String, dynamic>;
      expect(payload['summary'], 'Demo');
      expect((payload['end'] as Map)['dateTime'], contains('11:00'));
    });
  });
}
