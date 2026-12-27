import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/src/mcp/agent_server.dart';
import 'package:agent_tools/src/mcp/mcp_guard.dart';
import 'package:agent_tools/src/mcp/mcp_runtime_connect.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('mcp_p2'));
  tearDown(() => dir.delete(recursive: true));

  test('fingerprint rusak tidak ditimpa diam-diam', () {
    final path = '${dir.path}/fp.json';
    File(path).writeAsStringSync('{rusak');
    expect(
      () => McpFingerprintStore(path).commit('s', const []),
      throwsA(isA<FileSystemException>()),
    );
    expect(File(path).readAsStringSync(), '{rusak');
  });

  test('katalog rusak disalin sebelum ditimpa', () {
    final path = '${dir.path}/catalog.json';
    File(path).writeAsStringSync('[rusak');
    McpRuntimeCatalog(path).save([
      {'id': 'a'},
    ]);
    expect(File('$path.corrupt').readAsStringSync(), '[rusak');
    expect(McpRuntimeCatalog(path).load().single['id'], 'a');
  });

  test('baris raksasa dibuang, baris berikutnya tetap terbaca', () async {
    final lines = await boundedLines(
      Stream.value(utf8.encode('${'x' * 50}\nok\r\n')),
      maxBytes: 10,
    ).toList();
    expect(lines, ['{terlalu-besar', 'ok']);
  });
}
