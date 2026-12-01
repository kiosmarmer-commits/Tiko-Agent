// F17 (docs/15 §17) — mission executor: klaim kartu misi → kerjakan →
// mutasi kartu. End-to-end via runtime mock.
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

Future<String> _prepare(Directory temp) async {
  final configDir = await Directory(p.join(temp.path, 'config')).create();
  final config = File(p.join(configDir.path, 'agent.yaml'));
  await config.writeAsString('''
profile: default
workspace: ${temp.path}
storage:
  data_dir: ${p.join(temp.path, 'data')}
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
agent:
  max_iterations: 4
''');
  return config.path;
}

KanbanBoard _board(Directory temp) =>
    KanbanBoard(p.join(temp.path, 'data', 'kanban.json'));

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTempSync('mission-executor-test');
  });

  tearDown(() {
    temp.deleteSync(recursive: true);
  });

  test('tanpa kartu misi → ok:false dengan pesan jujur', () async {
    final rt = await TikoRuntime.create(configPath: await _prepare(temp));
    addTearDown(rt.close);
    final report = await rt.runMissionExecute();
    expect(report.ok, isFalse);
    expect(report.success, isFalse);
    expect(report.error, contains('tidak ada kartu misi'));
  });

  test('kartu backlog tanpa prefix Misi: tidak dipilih otomatis', () async {
    final rt = await TikoRuntime.create(configPath: await _prepare(temp));
    addTearDown(rt.close);
    await _board(temp).add('tugas biasa', createdBy: 'tester');
    final report = await rt.runMissionExecute();
    expect(report.ok, isFalse);
    expect(report.error, contains('tidak ada kartu misi'));
  });

  test('happy path: klaim → turn → kartu done dengan ringkasan', () async {
    final rt = await TikoRuntime.create(configPath: await _prepare(temp));
    addTearDown(rt.close);
    final card = await _board(temp).add(
      '$missionCardPrefix perbaiki build rusak',
      createdBy: 'mission-scan',
    );

    final report = await rt.runMissionExecute();
    expect(report.ok, isTrue);
    expect(report.success, isTrue);
    expect(report.cardId, card.id);
    expect(report.title, contains('perbaiki build rusak'));
    expect(report.summary, isNotEmpty);

    final after = await _board(temp).list();
    expect(after.single.state, KanbanState.done);
    expect(after.single.result, isNotEmpty);
    expect(after.single.claimedBy, 'mission-executor');
  });

  test('kartu bukan backlog (sudah diklaim) → ok:false, tidak menimpa', () async {
    final rt = await TikoRuntime.create(configPath: await _prepare(temp));
    addTearDown(rt.close);
    final card = await _board(temp).add('$missionCardPrefix evaluasi X', createdBy: 'tester');
    await _board(temp).claim(card.id, claimer: 'proses-lain');

    final report = await rt.runMissionExecute(cardId: card.id);
    expect(report.ok, isFalse);
    expect(report.error, contains('tidak bisa diklaim'));
    final after = await _board(temp).list();
    expect(after.single.state, KanbanState.doing);
    expect(after.single.claimedBy, 'proses-lain');
  });

  test('tool mission_board action=execute end-to-end', () async {
    final rt = await TikoRuntime.create(configPath: await _prepare(temp));
    addTearDown(rt.close);
    await _board(temp).add('$missionCardPrefix rapikan data', createdBy: 'mission-scan');
    final tool = rt.registry.get('mission_board');
    expect(tool, isNotNull);
    final result = await tool!.run(
      {'action': 'execute'},
      ToolContext(
        session: Session(id: 't', channel: 'test', userKey: 'tester'),
        workspacePath: temp.path,
      ),
    );
    expect(result.isError, isFalse);
    expect(result.content, contains('"success": true'));
    final after = await _board(temp).list();
    expect(after.single.state, KanbanState.done);
  });

  test('tool mission_board action=execute dengan card_id tak dikenal → error jujur', () async {
    final rt = await TikoRuntime.create(configPath: await _prepare(temp));
    addTearDown(rt.close);
    final tool = rt.registry.get('mission_board')!;
    final result = await tool.run(
      {'action': 'execute', 'card_id': 'tidak-ada'},
      ToolContext(
        session: Session(id: 't', channel: 'test', userKey: 'tester'),
        workspacePath: temp.path,
      ),
    );
    expect(result.isError, isTrue);
    expect(result.content, contains('tidak dikenal'));
  });
}
