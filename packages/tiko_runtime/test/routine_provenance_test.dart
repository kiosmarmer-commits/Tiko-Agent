import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

ToolContext _ctx() => ToolContext(
      session: Session(id: 's-prov', channel: 'test', userKey: 'u'),
      workspacePath: Directory.systemTemp.path,
    );

RoutineRunner _runner(
  RoutineStore store,
  List<(String, bool)> executed, {
  String? Function(String tool)? specHashOf,
  bool requireSchemaMatch = false,
}) {
  return RoutineRunner(
    store: store,
    specHashOf: specHashOf,
    requireSchemaMatch: requireSchemaMatch,
    executeStep: (step, ctx) async {
      final fails = step.args['fail'] == true;
      executed.add((step.tool, !fails));
      return ToolResult(
        callId: '',
        content: fails ? 'simulasi gagal' : 'ok',
        isError: fails,
      );
    },
  );
}

Tool _echoTool() => _EchoTool();

class _EchoTool implements Tool {
  @override
  ToolSpec get spec => const ToolSpec(
        name: 'echo',
        description: 'echo test',
        inputSchema: {'type': 'object', 'properties': {}},
        risk: 'low',
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async =>
      const ToolResult(callId: '', content: 'ok');
}

void main() {
  late String dataDir;
  setUp(() async {
    dataDir =
        await Directory.systemTemp.createTemp('routine_prov_test').then((d) => d.path);
  });

  tearDown(() async {
    await Directory(dataDir).delete(recursive: true);
  });

  test('ROUTINE-PROV-1: resep membawa provenance creator + schema hash', () async {
    final store = RoutineStore(dataDir: dataDir);
    final hash = routineSpecHash(_echoTool().spec);
    await store.save(RoutineRecipe(
      id: 'prov-1',
      name: 'prov-1',
      steps: [
        RoutineStep(
          tool: 'echo',
          args: {'text': 'x'},
          schemaHash: hash,
        ),
      ],
      createdAt: DateTime.now().toUtc(),
      updatedAt: DateTime.now().toUtc(),
      creatorSession: 'cli:s1',
      creatorChannel: 'cli',
      creatorUser: 'alice',
    ));
    final loaded = store.get('prov-1');
    expect(loaded, isNotNull);
    expect(loaded!.creatorSession, 'cli:s1');
    expect(loaded.creatorChannel, 'cli');
    expect(loaded.creatorUser, 'alice');
    expect(loaded.steps.single.schemaHash, hash);

    final persisted = RoutineRecipe.fromJson(
        jsonDecode(jsonEncode(loaded.toJson())) as Map<String, dynamic>);
    expect(persisted, isNotNull);
    expect(persisted!.creatorUser, 'alice');
    expect(persisted.steps.single.schemaHash, hash);
  });

  test('ROUTINE-PROV-2: replay menandai schema tool yang berubah', () async {
    final store = RoutineStore(dataDir: dataDir);
    final hash = routineSpecHash(_echoTool().spec);
    await store.save(RoutineRecipe(
      id: 'prov-2',
      name: 'prov-2',
      steps: [
        RoutineStep(tool: 'echo', args: {'text': 'a'}, schemaHash: hash),
        RoutineStep(
            tool: 'echo',
            args: {'text': 'b'},
            schemaHash: 'hash-lama-berubah'),
      ],
      createdAt: DateTime.now().toUtc(),
      updatedAt: DateTime.now().toUtc(),
    ));
    final executed = <(String, bool)>[];
    final runner = _runner(
      store,
      executed,
      specHashOf: (tool) => tool == 'echo' ? hash : null,
    );
    final report = await runner.run('prov-2', ctx: _ctx());
    expect(report.ok, isTrue);
    expect(report.steps[0].schemaWarning, isEmpty);
    expect(report.steps[1].schemaWarning, contains('berubah sejak resep direkam'));
    expect(executed.length, 2);

    final dry = await runner.run('prov-2', ctx: _ctx(), dryRun: true);
    expect(dry.steps[1].schemaWarning, contains('berubah sejak resep direkam'));
    expect(executed.length, 2);

    final strict = _runner(
      store,
      executed,
      specHashOf: (tool) => tool == 'echo' ? hash : null,
      requireSchemaMatch: true,
    );
    final strictReport = await strict.run('prov-2', ctx: _ctx());
    expect(strictReport.ok, isFalse);
    expect(strictReport.error, contains('ditolak'));
    expect(strictReport.steps.length, 2);
    expect(strictReport.steps[0].ok, isTrue);
    expect(strictReport.steps[1].ok, isFalse);
  });

  test('ROUTINE-PROV-3: preview action — verdict per langkah + fail-closed',
      () async {
    final store = RoutineStore(dataDir: dataDir);
    final recorder = RoutineRecorder();
    final executed = <(String, bool)>[];
    final runner = _runner(store, executed);
    final tool = RoutineTool(
      store: store,
      recorder: recorder,
      runner: runner,
      previewPolicy: (step, ctx) async {
        if (ctx.session.id != 's-prov') return null;
        if (step.tool == 'shell') {
          return {'verdict': 'denied', 'reason': 'shell dilarang sesi ini'};
        }
        return {'verdict': 'allowed'};
      },
    );
    recorder.start('s-prov');
    recorder.record('s-prov', 'echo', {'text': 'x'}, isError: false);
    recorder.record('s-prov', 'shell', {'cmd': 'x'}, isError: false);
    recorder.stop('s-prov');
    await store.save(RoutineRecipe(
      id: 'prov-3',
      name: 'prov-3',
      steps: [
        RoutineStep(tool: 'echo', args: {'text': 'x'}),
        RoutineStep(tool: 'shell', args: {'cmd': 'x'}),
      ],
      createdAt: DateTime.now().toUtc(),
      updatedAt: DateTime.now().toUtc(),
    ));

    final denied = await tool.run(
        {'action': 'preview', 'name': 'prov-3'}, _ctx());
    expect(denied.isError, isTrue);
    final deniedReport = jsonDecode(denied.content) as Map<String, dynamic>;
    expect(deniedReport['ok'], isFalse);
    expect((deniedReport['steps'] as List)[1]['verdict'], 'denied');

    final unknown = await tool.run(
        {
          'action': 'preview',
          'name': 'prov-3',
        },
        ToolContext(
          session: Session(id: 's-lain', channel: 'test', userKey: 'u'),
          workspacePath: Directory.systemTemp.path,
        ));
    expect(unknown.isError, isTrue);
    final unknownReport = jsonDecode(unknown.content) as Map<String, dynamic>;
    expect((unknownReport['steps'] as List)[0]['verdict'], 'unknown');
    expect(
        (unknownReport['steps'] as List)[0]['reason'], contains('jalur policy'));
    expect(executed, isEmpty);
  });

  test('ROUTINE-PROV-4: record menyimpan schemaHash dari spec tool', () {
    final recorder = RoutineRecorder();
    recorder.start('s-1');
    final hash = routineSpecHash(_echoTool().spec);
    recorder.record('s-1', 'echo', {'text': 'x'},
        isError: false, schemaHash: hash);
    recorder.record('s-1', 'shell', {'cmd': 'x'}, isError: false);
    final steps = recorder.stop('s-1');
    expect(steps[0].schemaHash, hash);
    expect(steps[1].schemaHash, isEmpty);
  });
}
