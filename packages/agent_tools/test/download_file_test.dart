import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/// download_file: unduh byte respons ke file workspace secara atomik,
/// fail-closed pada SSRF/egress/jail path/ukuran/redirect.
void main() {
  late Directory tmp;

  ToolContext ctx(String workspace) => ToolContext(
    session: Session(id: 's', channel: 'cli', userKey: 'u'),
    workspacePath: workspace,
  );

  /// SsrfGuard dengan DNS di-inject agar deterministik tanpa jaringan.
  SsrfGuard publicGuard() => SsrfGuard(
    resolver: (host) async => [
      InternetAddress('93.184.216.34', type: InternetAddressType.IPv4),
    ],
  );

  http.Client mockClient(List<int> body, {int status = 200}) {
    return MockClient.streaming((req, bodyStream) async {
      return http.StreamedResponse(
        Stream.value(Uint8List.fromList(body)),
        status,
        headers: {'content-length': '${body.length}'},
      );
    });
  }

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('tiko-download-test');
  });

  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  test('download sukses menulis file ke workspace', () async {
    final tool = DownloadFileTool(
      ssrf: publicGuard(),
      client: mockClient(utf8.encode('isi file')),
    );
    final res = await tool.run({
      'url': 'https://contoh.test/f.txt',
      'path': 'unduhan/f.txt',
    }, ctx(tmp.path));
    expect(res.isError, isFalse, reason: res.content);
    final f = File('${tmp.path}/unduhan/f.txt');
    expect(f.existsSync(), isTrue);
    expect(f.readAsStringSync(), 'isi file');
    expect(res.content, contains('8 byte'));
  });

  test('path di luar workspace ditolak', () async {
    final tool = DownloadFileTool(
      ssrf: publicGuard(),
      client: mockClient(utf8.encode('x')),
    );
    final res = await tool.run({
      'url': 'https://contoh.test/f',
      'path': '../keluar.txt',
    }, ctx(tmp.path));
    expect(res.isError, isTrue);
    expect(res.content, contains('di luar workspace'));
  });

  test('SSRF loopback ditolak', () async {
    final tool = DownloadFileTool(client: mockClient(utf8.encode('x')));
    final res = await tool.run({
      'url': 'http://127.0.0.1:9/f',
      'path': 'f',
    }, ctx(tmp.path));
    expect(res.isError, isTrue);
    expect(res.content, contains('SSRF blocked'));
  });

  test('domain di luar allowlist ditolak', () async {
    final tool = DownloadFileTool(
      domainAllowlist: ['boleh.example'],
      ssrf: publicGuard(),
      client: mockClient(utf8.encode('x')),
    );
    final res = await tool.run({
      'url': 'https://lain.test/f',
      'path': 'f',
    }, ctx(tmp.path));
    expect(res.isError, isTrue);
    expect(res.content, contains('allowlist'));
  });

  test('file tujuan yang sudah ada tidak ditimpa (fail-closed)', () async {
    File('${tmp.path}/ada.txt').writeAsStringSync('lama');
    final tool = DownloadFileTool(
      ssrf: publicGuard(),
      client: mockClient(utf8.encode('baru')),
    );
    final res = await tool.run({
      'url': 'https://contoh.test/f',
      'path': 'ada.txt',
    }, ctx(tmp.path));
    expect(res.isError, isTrue);
    expect(res.content, contains('sudah ada'));
    expect(File('${tmp.path}/ada.txt').readAsStringSync(), 'lama');
  });

  test(
    'ukuran melebihi batas dibatalkan dan tidak meninggalkan file',
    () async {
      final tool = DownloadFileTool(
        ssrf: publicGuard(),
        client: mockClient(List.filled(100, 0)),
      );
      final res = await tool.run({
        'url': 'https://contoh.test/f',
        'path': 'f.bin',
        'max_bytes': 10,
      }, ctx(tmp.path));
      expect(res.isError, isTrue);
      expect(res.content, contains('melebihi batas'));
      expect(File('${tmp.path}/f.bin').existsSync(), isFalse);
      expect(File('${tmp.path}/f.bin.part').existsSync(), isFalse);
    },
  );

  test('redirect ke skema lain ditolak', () async {
    final client = MockClient.streaming((req, bodyStream) async {
      return http.StreamedResponse(
        Stream.value(utf8.encode('')),
        302,
        headers: {'location': 'ftp://lain.test/f'},
      );
    });
    final tool = DownloadFileTool(ssrf: publicGuard(), client: client);
    final res = await tool.run({
      'url': 'https://contoh.test/f',
      'path': 'f',
    }, ctx(tmp.path));
    expect(res.isError, isTrue);
    expect(res.content, contains('skema tidak diizinkan'));
  });

  test('egress policy menolak sebelum request', () async {
    const egress = EgressPolicy(defaultMode: EgressMode.deny);
    final tool = DownloadFileTool(
      ssrf: publicGuard(),
      client: mockClient(utf8.encode('x')),
    );
    final res = await tool.run(
      {'url': 'https://contoh.test/f', 'path': 'f'},
      ToolContext(
        session: Session(id: 's', channel: 'cli', userKey: 'u'),
        workspacePath: tmp.path,
        egress: egress,
      ),
    );
    expect(res.isError, isTrue);
  });
}
