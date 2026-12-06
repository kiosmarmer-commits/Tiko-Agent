import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// Server MCP in-memory deterministik untuk harness (M2, docs/35 §5).
/// Skenario per tool didefinisikan via map [responses]; bila handler null,
/// pemanggilan melempar exception (kasus gagal jujur).
class _FakeMcpServer implements McpToolServer {
  _FakeMcpServer({this.responses = const {}, this.throwOn = const {}});

  final Map<String, String> responses;
  final Set<String> throwOn;
  var started = false;
  var closed = false;
  final calls = <({String tool, Map<String, dynamic> args})>[];

  @override
  Future<void> start() async => started = true;

  @override
  Future<void> close() async => closed = true;

  @override
  Future<List<McpToolInfo>> listTools() async => const [];

  @override
  Future<String> callTool(String name, Map<String, dynamic> arguments) async {
    throw UnimplementedError();
  }

  @override
  Future<McpCallResult> callToolDetailed(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    calls.add((tool: name, args: arguments));
    if (throwOn.contains(name)) {
      throw StateError('server meledak: $name');
    }
    return McpCallResult(text: responses[name] ?? '');
  }
}

void main() {
  group('McpEvalCase.verify — path dot JSON', () {
    const json = '{"status":"ok","items":[{"name":"alpha","n":3}],"meta":{}}';

    test('MH-1: path nested + index list', () {
      const kase = McpEvalCase(
        id: 'a',
        tool: 't',
        expect: {
          'status': 'ok',
          'items.0.name': 'alpha',
          'items.0.n': 3,
        },
      );
      expect(kase.verify(json), isNull);
    });

    test('MH-2: path tidak ada → gagal dengan pesan', () {
      const kase = McpEvalCase(
        id: 'b',
        tool: 't',
        expect: {'items.5.name': 'alpha'},
      );
      expect(kase.verify(json), contains('path tidak ditemukan'));
    });

    test('MH-3: nilai tidak cocok → gagal', () {
      const kase = McpEvalCase(id: 'c', tool: 't', expect: {'status': 'err'});
      final detail = kase.verify(json);
      expect(detail, isNotNull);
      expect(detail, contains('got=ok'));
      expect(detail, contains('want=err'));
    });
  });

  group('McpEvalCase.verify — contains', () {
    test('MH-4: contains pada string dan elemen list', () {
      const json =
          '{"msg":"hasil pencarian ada alpha di sini","tags":["beta","gamma"]}';
      const kase = McpEvalCase(
        id: 'd',
        tool: 't',
        expect: {'msg~': 'alpha', 'tags~': 'gamma'},
      );
      expect(kase.verify(json), isNull);
    });

    test('MH-5: output~ raw text tanpa jsonDecode', () {
      const kase = McpEvalCase(
        id: 'e',
        tool: 't',
        expect: {'output~': 'selesai'},
      );
      expect(kase.verify('langkah 1 selesai, langkah 2 gagal'), isNull);
      expect(
        kase.verify('belum kelar'),
        contains('teks output tidak cocok'),
      );
    });

    test('MH-6: output persis (trim)', () {
      const kase = McpEvalCase(id: 'f', tool: 't', expect: {'output': 'OK'});
      expect(kase.verify('  OK\n'), isNull);
      expect(kase.verify('OKK'), isNotNull);
    });

    test('MH-7: JSON invalid → gagal jujur', () {
      const kase = McpEvalCase(id: 'g', tool: 't', expect: {'a': '1'});
      expect(kase.verify('bukan json'), contains('bukan JSON valid'));
    });

    test('MH-8: expect kosong = selalu lulus', () {
      const kase = McpEvalCase(id: 'h', tool: 't');
      expect(kase.verify(''), isNull);
    });
  });

  group('parseCorpus / loadCorpus', () {
    test('MH-9: parse korpus lengkap dengan default aman', () {
      const raw = '''
      [
        {"id":"c1","tool":"search","args":{"q":"x"},"expect":{"a":"1"}},
        {"id":"c2","tool":"noop"},
        {"tool":"noid"}
      ]
      ''';
      final cases = McpEvalHarness.parseCorpus(raw);
      expect(cases, hasLength(3));
      expect(cases[0].id, 'c1');
      expect(cases[0].args, {'q': 'x'});
      expect(cases[0].expect, {'a': '1'});
      expect(cases[1].args, isEmpty);
      expect(cases[1].expect, isEmpty);
      expect(cases[2].id, 'case');
    });

    test('MH-10: loadCorpus membaca file JSON nyata', () async {
      final dir = await Directory.systemTemp.createTemp('mcp_eval_corpus');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = File('${dir.path}/corpus.json');
      await f.writeAsString('''
      [{"id":"s1","tool":"echo","args":{"k":"v"},"expect":{"echoed.k":"v"}}]
      ''');
      final cases = McpEvalHarness.loadCorpus(f.path);
      expect(cases, hasLength(1));
      expect(cases.single.tool, 'echo');
    });
  });

  group('McpEvalHarness.evaluate — fake server in-memory', () {
    test('MH-11: end-to-end 2 lulus 1 gagal → ringkasan benar', () async {
      final server = _FakeMcpServer(responses: {
        'echo': jsonEncode({'echoed': {'q': 'halo'}}),
        'list': jsonEncode({'items': ['a', 'b']}),
        'bad': '{"status": "err"}',
      });
      final summary = await McpEvalHarness(server: server).evaluate([
        const McpEvalCase(
          id: 'ok-echo',
          tool: 'echo',
          args: {'q': 'halo'},
          expect: {'echoed.q': 'halo'},
        ),
        const McpEvalCase(
          id: 'ok-list',
          tool: 'list',
          expect: {'items~': 'b'},
        ),
        const McpEvalCase(
          id: 'fail-status',
          tool: 'bad',
          expect: {'status': 'ok'},
        ),
      ]);
      expect(summary.total, 3);
      expect(summary.passed, 2);
      expect(summary.failed, 1);
      expect(summary.allPassed, isFalse);
      expect(summary.cases.map((c) => c.ok), [true, true, false]);
      expect(summary.cases.last.detail, isNotNull);
      expect(server.started, isTrue);
      expect(server.closed, isTrue);
      expect(server.calls.first.args, {'q': 'halo'});
      expect(jsonDecode(jsonEncode(summary.toJson()))['passed'], 2);
    });

    test('MH-12: tool exception → kasus gagal tanpa melempar', () async {
      final server = _FakeMcpServer(throwOn: {'boom'});
      final summary = await McpEvalHarness(server: server).evaluate([
        const McpEvalCase(id: 'crash', tool: 'boom', expect: {'x': '1'}),
        const McpEvalCase(id: 'missing', tool: 'tidak-ada', expect: {'x': '1'}),
      ]);
      expect(summary.total, 2);
      expect(summary.passed, 0);
      expect(summary.failed, 2);
      expect(summary.cases[0].detail, contains('exception: StateError'));
      expect(summary.cases[1].detail, contains('bukan JSON valid'));
    });

    test('MH-13: start gagal → semua kasus gagal, harness tetap selesai',
        () async {
      final server = _FakeMcpServer();
      var started = false;
      final failingServer = _FailingStartServer(inner: server);
      failingServer.onStart = () {
        started = true;
        throw StateError('gagal start');
      };
      final summary =
          await McpEvalHarness(server: failingServer).evaluate(const []);
      expect(summary.total, 0);
      expect(summary.allPassed, isTrue);
      expect(started, isTrue);
    });

    test('MH-14: korpus file dijalankan end-to-end', () async {
      final dir = await Directory.systemTemp.createTemp('mcp_eval_e2e');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = File('${dir.path}/corpus.json');
      await f.writeAsString('''
      [
        {"id":"e1","tool":"echo","args":{"k":"v"},"expect":{"echoed.k":"v"}},
        {"id":"e2","tool":"echo","expect":{"output~":"halo dunia"}}
      ]
      ''');
      final server = _FakeMcpServer(responses: {
        'echo': jsonEncode({
          'echoed': {'k': 'v'},
          'output': 'halo dunia',
        }),
      });
      final summary =
          await McpEvalHarness(server: server).evaluate(McpEvalHarness
              .loadCorpus(f.path));
      expect(summary.allPassed, isTrue);
      expect(summary.passed, 2);
    });
  });
}

class _FailingStartServer implements McpToolServer {
  _FailingStartServer({required this.inner});

  final _FakeMcpServer inner;
  void Function()? onStart;

  @override
  Future<void> start() async {
    onStart!();
  }

  @override
  Future<void> close() async {}

  @override
  Future<List<McpToolInfo>> listTools() async => const [];

  @override
  Future<String> callTool(String name, Map<String, dynamic> arguments) async =>
      '';

  @override
  Future<McpCallResult> callToolDetailed(
    String name,
    Map<String, dynamic> arguments,
  ) async =>
      const McpCallResult(text: '');
}
