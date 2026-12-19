import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

class _NoopSsrf extends SsrfGuard {
  @override
  Future<String?> checkUrl(String url) async => null;
}

class _FakeHttp extends http.BaseClient {
  _FakeHttp(this.onRequest);

  final void Function(http.Request request) onRequest;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final req = request as http.Request;
    onRequest(req);
    return http.StreamedResponse(
      Stream.value(utf8.encode('ok')),
      200,
    );
  }
}

void main() {
  late Directory tmp;
  late Session session;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('tiko_ext_');
    session = Session(id: 's', channel: 'cli', userKey: 'u');
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  ToolContext ctx() => ToolContext(session: session, workspacePath: tmp.path);

  group('HtmlSelectTool', () {
    const html = '''
      <html><body>
        <a href="https://a.example">Link A</a>
        <a href="https://b.example" class="ext">Link B</a>
        <p>Paragraf satu</p>
      </body></html>
    ''';

    test('selector + attr → href terurut', () async {
      final res = await const HtmlSelectTool().run({
        'html': html,
        'selector': 'a',
        'attr': 'href',
      }, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('1. https://a.example'));
      expect(res.content, contains('2. https://b.example'));
    });

    test('selector teks elemen', () async {
      final res = await const HtmlSelectTool().run({
        'html': html,
        'selector': 'p',
      }, ctx());
      expect(res.content, contains('Paragraf satu'));
    });

    test('sumber dari path file workspace', () async {
      final f = File('${tmp.path}/page.html');
      f.writeAsStringSync(html);
      final res = await const HtmlSelectTool().run({
        'path': 'page.html',
        'selector': 'a.ext',
        'attr': 'href',
      }, ctx());
      expect(res.content, contains('https://b.example'));
      expect(res.content, isNot(contains('https://a.example')));
    });

    test('path di luar workspace ditolak', () async {
      final res = await const HtmlSelectTool().run({
        'path': '../../etc/passwd',
        'selector': 'a',
      }, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('di luar workspace'));
    });

    test('selector wajib', () async {
      final res = await const HtmlSelectTool().run({'html': html}, ctx());
      expect(res.isError, isTrue);
    });
  });

  group('DocExtractTool', () {
    test('DOCX → paragraf w:p/w:t', () async {
      final encoder = ZipEncoder();
      final ar = Archive()
        ..addFile(ArchiveFile.string(
            'word/document.xml',
            '<?xml version="1.0"?><w:document xmlns:w="urn:x"><w:body>'
            '<w:p><w:r><w:t>Halo </w:t><w:t>dunia</w:t></w:r></w:p>'
            '<w:p><w:r><w:t>Baris kedua &amp; lebih</w:t></w:r></w:p>'
            '</w:body></w:document>'));
      final zip = encoder.encode(ar);
      File('${tmp.path}/doc.docx').writeAsBytesSync(zip);

      final res = await const DocExtractTool()
          .run({'path': 'doc.docx'}, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('Halo dunia'));
      expect(res.content, contains('Baris kedua & lebih'));
    });

    test('XLSX → sharedStrings + nilai sel', () async {
      final encoder = ZipEncoder();
      final ar = Archive()
        ..addFile(ArchiveFile.string('xl/sharedStrings.xml',
            '<sst><si><t>Nama</t></si><si><t>Kota</t></si></sst>'))
        ..addFile(ArchiveFile.string(
            'xl/worksheets/sheet1.xml',
            '<worksheet><rows>'
            '<row><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c></row>'
            '<row><c r="A2"><v>42</v></c></row>'
            '</rows></worksheet>'));
      File('${tmp.path}/sheet.xlsx')
          .writeAsBytesSync(encoder.encode(ar));

      final res = await const DocExtractTool()
          .run({'path': 'sheet.xlsx'}, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('# xl/worksheets/sheet1.xml'));
      expect(res.content, contains('A1: Nama'));
      expect(res.content, contains('B1: Kota'));
      expect(res.content, contains('A2: 42'));
    });

    test('PDF → teks dari stream FlateDecode + Tj', () async {
      final content = 'BT /F1 12 Tf (Halo PDF) Tj ET';
      final compressed = const ZLibEncoder().encode(utf8.encode(content));
      final head = utf8.encode(
          '%PDF-1.4\n1 0 obj\n<< /Length ${compressed.length} /Filter /FlateDecode >>\nstream\n');
      final tail = utf8.encode('\nendstream\nendobj\n%%EOF\n');
      final pdfBytes = <int>[...head, ...compressed, ...tail];
      File('${tmp.path}/doc.pdf').writeAsBytesSync(pdfBytes);

      final res = await const DocExtractTool()
          .run({'path': 'doc.pdf'}, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('Halo PDF'));
    });

    test('PDF terenkripsi → error jujur', () async {
      File('${tmp.path}/enc.pdf').writeAsStringSync(
          '%PDF-1.4\n/Encrypt 2 0 R\n%%EOF\n');
      final res = await const DocExtractTool()
          .run({'path': 'enc.pdf'}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('terenkripsi'));
    });

    test('ekstensi tak didukung → error jujur', () async {
      File('${tmp.path}/x.txt').writeAsStringSync('hai');
      final res = await const DocExtractTool().run({'path': 'x.txt'}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('tidak didukung'));
    });

    test('path di luar workspace ditolak', () async {
      final res =
          await const DocExtractTool().run({'path': '../secrets.docx'}, ctx());
      expect(res.isError, isTrue);
    });
  });

  group('UploadS3Tool (SigV4)', () {
    test('vektor resmi AWS SigV4 get-vanilla', () {
      final headers = buildSigV4Headers(
        method: 'GET',
        uriPath: '/',
        host: 'example.amazonaws.com',
        payload: const [],
        accessKey: 'AKIDEXAMPLE',
        secretKey: 'wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY',
        region: 'us-east-1',
        service: 'service',
        now: DateTime.utc(2015, 8, 30, 12, 36),
        s3: false,
      );
      expect(headers['Authorization'], contains('Credential=AKIDEXAMPLE/20150830/us-east-1/service/aws4_request'));
      expect(headers['Authorization'], contains('SignedHeaders=host'));
      expect(headers['Authorization'],
          contains('Signature=5fa00fa31553b73ebf1942676e86291e8372ff2a2260956d9b8aae1d763fbf31'));
      expect(headers['x-amz-date'], '20150830T123600Z');
    });

    test('tanpa kredensial env → fail-closed', () async {
      final res = await UploadS3Tool(env: const {}).run(
          {'key': 'x', 'data': 'y'}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('fail-closed'));
    });

    test('PUT ke fake server: signature konsisten + payload utuh', () async {
      String? seenAuth;
      String? seenBody;
      Uri? seenUri;
      final client = _FakeHttp((req) {
        seenAuth = req.headers['authorization'];
        seenBody = utf8.decode(req.bodyBytes);
        seenUri = req.url;
      });
      // Waktu tanda tangan di-pin: x-amz-date bergranularitas menit, tanpa
      // pin signature bisa meleset bila eksekusi melewati batas menit.
      final pinnedNow = DateTime.utc(2026, 12, 4, 12, 0);
      final tool = UploadS3Tool(
        env: const {
          'TIKO_S3_BUCKET': 'my-bucket',
          'TIKO_S3_REGION': 'ap-southeast-1',
          'TIKO_S3_ACCESS_KEY_ID': 'AKIDEXAMPLE',
          'TIKO_S3_SECRET_ACCESS_KEY': 'wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY',
          'TIKO_S3_ENDPOINT': 'http://127.0.0.1:9000',
        },
        ssrf: _NoopSsrf(),
        client: client,
        now: pinnedNow,
      );
      final res = await tool.run({
        'key': 'backup/data.json',
        'data': '{"hello": "dunia"}',
        'content_type': 'application/json',
      }, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(seenUri!.path, '/my-bucket/backup/data.json');
      expect(seenBody, '{"hello": "dunia"}');
      expect(seenAuth, isNotNull);

      final expected = buildSigV4Headers(
        method: 'PUT',
        uriPath: seenUri!.path,
        host: '127.0.0.1:9000',
        payload: utf8.encode('{"hello": "dunia"}'),
        contentType: 'application/json',
        accessKey: 'AKIDEXAMPLE',
        secretKey: 'wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY',
        region: 'ap-southeast-1',
        service: 's3',
        now: pinnedNow,
      );
      expect(seenAuth, expected['Authorization']);
    });

    test('key traversal ditolak', () async {
      final tool = UploadS3Tool(env: const {
        'TIKO_S3_BUCKET': 'b',
        'TIKO_S3_ACCESS_KEY_ID': 'ak',
        'TIKO_S3_SECRET_ACCESS_KEY': 'sk',
      }, ssrf: _NoopSsrf(), client: _FakeHttp((_) {}));
      final res = await tool.run({'key': '../evil', 'data': 'x'}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('tidak valid'));
    });
  });

  group('MlxConvertTool', () {
    test('binary absen → error jujur', () async {
      final res = await MlxConvertTool(env: const {
        'TIKO_MLX_BIN': 'mlx_lm.convert-tidak-ada-xyz',
      }).run({'model': 'model.mlx'}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('tidak tersedia'));
    });

    test('binary fake sukses → output gguf tercatat', () async {
      final script = File('${tmp.path}/fake_mlx.sh');
      script.writeAsStringSync('#!/bin/sh\necho "convert ok"\nexit 0\n');
      await Process.run('chmod', ['+x', script.path]);

      final res = await MlxConvertTool(env: {
        'TIKO_MLX_BIN': script.path,
      }).run({'model': 'model-mlx'}, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('.gguf'));
      expect(res.content, contains('convert ok'));
    });

    test('konversi hang dibunuh saat timeout (bukan orphan)', () async {
      final script = File('${tmp.path}/fake_mlx_hang.sh');
      script.writeAsStringSync('#!/bin/sh\nsleep 30\n');
      await Process.run('chmod', ['+x', script.path]);

      final stopwatch = Stopwatch()..start();
      final res = await MlxConvertTool(env: {
        'TIKO_MLX_BIN': script.path,
      }, timeoutSec: 1).run({'model': 'model-mlx'}, ctx());
      stopwatch.stop();

      expect(res.isError, isTrue);
      expect(res.content, contains('timeout'));
      expect(stopwatch.elapsed.inSeconds, lessThan(10));
    });

    test('binary exit != 0 → error dengan stderr', () async {
      final script = File('${tmp.path}/fake_mlx_fail.sh');
      script.writeAsStringSync('#!/bin/sh\necho "gagal konversi" >&2\nexit 3\n');
      await Process.run('chmod', ['+x', script.path]);

      final res = await MlxConvertTool(env: {
        'TIKO_MLX_BIN': script.path,
      }).run({'model': 'model-mlx'}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('exit=3'));
      expect(res.content, contains('gagal konversi'));
    });

    test('HF repo id tidak diubah menjadi path workspace', () async {
      final script = File('${tmp.path}/fake_mlx_args.sh');
      script.writeAsStringSync('#!/bin/sh\nprintf "%s\\n" "\$@"\n');
      await Process.run('chmod', ['+x', script.path]);

      final res = await MlxConvertTool(env: {
        'TIKO_MLX_BIN': script.path,
      }).run({'model': 'owner/model'}, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('owner/model'));
      expect(res.content, isNot(contains('${tmp.path}/owner/model')));
    });

    test('path relatif yang sudah ada tetap dijail', () async {
      final script = File('${tmp.path}/fake_mlx_args.sh');
      script.writeAsStringSync('#!/bin/sh\nprintf "%s\\n" "\$@"\n');
      await Process.run('chmod', ['+x', script.path]);
      Directory('${tmp.path}/models/demo').createSync(recursive: true);

      final res = await MlxConvertTool(env: {
        'TIKO_MLX_BIN': script.path,
      }).run({'model': 'models/demo'}, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('${tmp.path}/models/demo'));
    });
  });
}
