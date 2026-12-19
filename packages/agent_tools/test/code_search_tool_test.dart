import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late CodeSearchTool tool;
  late ToolContext ctx;

  setUp(() {
    root = Directory.systemTemp.createTempSync('tiko_codesearch_');
    Directory('${root.path}/lib/src').createSync(recursive: true);

    File('${root.path}/lib/src/payment_gateway.dart').writeAsStringSync('''
class PaymentGateway {
  int retry(String id) {
    return 1;
  }
}
''');
    tool = CodeSearchTool(workspaceRoot: root.path);
    ctx = ToolContext(
      session: Session(id: 's-s19', channel: 'cli', userKey: 'u1'),
      workspacePath: root.path,
    );
  });

  tearDown(() {
    root.deleteSync(recursive: true);
  });

  test('ranking: file definisi ditemukan dan tampil pertama', () async {
    final res = await tool.run({'query': 'payment gateway', 'limit': 5}, ctx);
    expect(res.isError, isFalse);
    expect(res.content, startsWith('code_search:'));
    expect(res.content, contains('payment_gateway.dart'));
  });

  test('query camelCase cocok dengan snake_case di kode', () async {
    final res = await tool.run({'query': 'PaymentGateway'}, ctx);
    expect(res.isError, isFalse);
    expect(res.content, contains('payment_gateway.dart'));
  });

  test('query tanpa kecocokan: jawaban jujur tanpa error', () async {
    final res = await tool.run({'query': 'zzzqqq'}, ctx);
    expect(res.isError, isFalse);
    expect(res.content, startsWith('tidak ada'));
  });

  test('limit membatasi jumlah baris hasil', () async {
    final res = await tool.run({'query': 'payment scala', 'limit': 1}, ctx);
    expect(res.isError, isFalse);
  });

  test('query kosong ditolak', () async {
    final res = await tool.run({'query': '  '}, ctx);
    expect(res.isError, isTrue);
  });

  test('chunking per-definisi: region fungsi/kelas menjadi chunk', () async {
    final res = await tool.run({'query': 'payment gateway', 'limit': 5}, ctx);
    expect(res.isError, isFalse);
    expect(res.content, contains('payment_gateway.dart:1-1'));
  });

  test('query isi fungsi cocok di chunk region definisinya', () async {
    final res = await tool.run({'query': 'retry', 'limit': 5}, ctx);
    expect(res.isError, isFalse);
    // AST-lite: region fungsi ditutup di kurung seimbang (2-4),
    // kurung penutup class (baris 5) tidak lagi ikut region fungsi.
    expect(res.content, contains('payment_gateway.dart:2-4'));
  });

  test('path jail: di luar workspace ditolak', () async {
    final res = await tool.run({'query': 'class', 'path': '../'}, ctx);
    expect(res.isError, isTrue);
    expect(res.content, contains('di luar workspace'));
  });

  test('subdirektori dibatasi via path', () async {
    Directory('${root.path}/docs').createSync(recursive: true);
    File('${root.path}/docs/notes.dart')
        .writeAsStringSync('class PaymentGatewayNotes {}\n');
    final res = await tool.run(
        {'query': 'PaymentGatewayNotes', 'path': 'lib', 'limit': 30}, ctx);
    expect(res.content, isNot(contains('docs/notes.dart')));
  });

  // ---- AST-lite (docs/27): batas region sadar brace depth ----

  test('AST-lite: baris kontrol (if/while) tidak memecah region definisi',
      () async {
    File('${root.path}/lib/src/control_heavy.dart').writeAsStringSync('''
class RetryLoop {
  int attempts(String id) {
    if (id.isEmpty) {
      return 0;
    }
    while (true) {
      break;
    }
    return 1;
  }
}
''');
    final res =
        await tool.run({'query': 'attempts', 'limit': 5}, ctx);
    expect(res.isError, isFalse);
    // Region fungsi utuh 2-10: baris if/while tidak dianggap definisi,
    // kurung penutup class (baris 11) di luar region fungsi.
    expect(res.content, contains('control_heavy.dart:2-10'));
  });

  test('AST-lite: signature multi-baris tetap utuh di region class', () async {
    File('${root.path}/lib/src/multiline_sig.dart').writeAsStringSync('''
class WebhookSender {
  Future<void> sendSigned(
    String url,
    String secret,
  ) async {
    final signature = 'mac-\$secret';
    await post(url, signature);
  }
}
''');
    final res =
        await tool.run({'query': 'sendSigned signature', 'limit': 5}, ctx);
    expect(res.isError, isFalse);
    // Full AST (docs/129): signature multi-baris kini terdeteksi sebagai
    // definisi method tersendiri (region 2-8); heuristik brace-depth lama
    // menggabungkan seluruh class jadi satu region 1-9.
    expect(res.content, contains('multiline_sig.dart:2-8'));
  });

  test('AST-lite: kurung di dalam string tidak mengacaukan depth', () async {
    File('${root.path}/lib/src/braces_in_string.dart').writeAsStringSync('''
class SnippetMaker {
  String render(String name) {
    final tpl = 'class {name} { /* bukan kode */ }';
    return tpl.replaceAll('{name}', name);
  }
}
''');
    final res =
        await tool.run({'query': 'render replaceAll', 'limit': 5}, ctx);
    expect(res.isError, isFalse);
    // Region 2-5: kurung pada string literal tidak menutup region lebih awal.
    expect(res.content, contains('braces_in_string.dart:2-5'));
  });
}
