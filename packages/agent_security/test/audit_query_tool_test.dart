import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_security/agent_security.dart';
import 'package:test/test.dart';

/// `audit_log` — query JSONL audit harian. Test deterministik: JSONL ditulis
/// manual; `since` hanya diuji via ISO 8601 (tanpa bergantung jam dinding).
void main() {
  late Directory tmp;
  late Directory auditDir;
  late Session session;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('tiko_audit_');
    auditDir = Directory('${tmp.path}/logs')..createSync(recursive: true);
    session = Session(id: 's', channel: 'cli', userKey: 'u');
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  ToolContext ctx() => ToolContext(session: session, workspacePath: tmp.path);

  AuditQueryTool tool() => AuditQueryTool(directory: auditDir.path);

  Map<String, dynamic> entry({
    required String ts,
    String tool = 'shell',
    String session_ = 's1',
    String verdict = 'allow',
  }) =>
      {'ts': ts, 'tool': tool, 'session': session_, 'verdict': verdict};

  void writeDay(String yyyymmdd, List<Map<String, dynamic>> entries) {
    final lines = entries.map(jsonEncode).join('\n');
    File('${auditDir.path}/audit-$yyyymmdd.jsonl').writeAsStringSync('$lines\n');
  }

  test('belum ada log → pesan jujur tanpa error', () async {
    final res = await tool().run({}, ctx());
    expect(res.isError, isFalse);
    expect(res.content, contains('belum ada audit log'));
  });

  test('baca entri terbaru dulu, urutan file desc', () async {
    writeDay('20250101', [
      entry(ts: '2025-01-01T10:00:00Z', tool: 'shell'),
      entry(ts: '2025-01-01T11:00:00Z', tool: 'read_file'),
    ]);
    writeDay('20250102', [
      entry(ts: '2025-01-02T10:00:00Z', tool: 'web_fetch'),
    ]);
    final res = await tool().run({}, ctx());
    final decoded = jsonDecode(res.content) as Map<String, dynamic>;
    expect(decoded['count'], 3);
    final tools =
        (decoded['entries'] as List).map((e) => e['tool']).toList();
    expect(tools, ['web_fetch', 'read_file', 'shell']);
  });

  test('filter tool (substring) dan session', () async {
    writeDay('20250101', [
      entry(ts: '2025-01-01T10:00:00Z', tool: 'shell'),
      entry(ts: '2025-01-01T11:00:00Z', tool: 'shell_host_exec'),
      entry(ts: '2025-01-01T12:00:00Z', tool: 'read_file', session_: 's2'),
    ]);
    final byTool = await tool().run({'tool': 'shell'}, ctx());
    expect((jsonDecode(byTool.content) as Map<String, dynamic>)['count'], 2);
    final bySession = await tool().run({'session': 's2'}, ctx());
    final decoded = jsonDecode(bySession.content) as Map<String, dynamic>;
    expect(decoded['count'], 1);
    expect((decoded['entries'] as List).first['tool'], 'read_file');
  });

  test('filter verdict persis', () async {
    writeDay('20250101', [
      entry(ts: '2025-01-01T10:00:00Z', verdict: 'allow'),
      entry(ts: '2025-01-01T11:00:00Z', verdict: 'deny'),
      entry(ts: '2025-01-01T12:00:00Z', verdict: 'allow'),
    ]);
    final res = await tool().run({'verdict': 'deny'}, ctx());
    final decoded = jsonDecode(res.content) as Map<String, dynamic>;
    expect(decoded['count'], 1);
    expect((decoded['entries'] as List).first['verdict'], 'deny');
  });

  test('since ISO 8601 dan limit', () async {
    writeDay('20250101', [
      entry(ts: '2025-01-01T10:00:00Z'),
      entry(ts: '2025-01-01T11:00:00Z'),
      entry(ts: '2025-01-01T12:00:00Z'),
    ]);
    final since = await tool().run({'since': '2025-01-01T10:30:00Z'}, ctx());
    expect((jsonDecode(since.content) as Map<String, dynamic>)['count'], 2);
    final limited = await tool().run({'limit': 1}, ctx());
    expect((jsonDecode(limited.content) as Map<String, dynamic>)['count'], 1);
  });

  test('baris korup dilewati, bukan gagal', () async {
    File('${auditDir.path}/audit-20250101.jsonl').writeAsStringSync(
      '{ini bukan json}\n'
      '${jsonEncode(entry(ts: '2025-01-01T10:00:00Z'))}\n',
    );
    final res = await tool().run({}, ctx());
    expect(res.isError, isFalse);
    expect((jsonDecode(res.content) as Map<String, dynamic>)['count'], 1);
  });

  test('since tidak valid → error jelas', () async {
    final res = await tool().run({'since': 'kemarin'}, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('since tidak valid'));
  });
}
