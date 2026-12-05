import 'dart:io';

import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// Fase 51 — S3 self-model lintas domain (docs/33 §3): pola gagal→sukses
/// per tool → memori prosedural + blok prompt.
void main() {
  late Directory temp;
  late String path;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('tiko_self_model_');
    path = '${temp.path}/layered_memory.json';
  });
  tearDown(() {
    temp.deleteSync(recursive: true);
  });

  test('SM-1: gagal >=2x lalu sukses → entri + event + blok prompt', () {
    final memory = LayeredMemory();
    final events = <Map<String, dynamic>>[];
    final m = SelfModelMaintainer(
      memory: memory,
      memoryPath: path,
      emitEvent: events.add,
    );
    m.promptBlock();
    expect(m.promptBlock(), isNull);
    m.observe('db_query', true, detail: 'kredensial tidak ada');
    m.observe('db_query', true, detail: 'kredensial tidak ada');
    expect(m.promptBlock(), isNull);
    m.observe('db_query', false);
    expect(memory.countLayer(MemoryLayerType.procedural), 1);
    expect(events, hasLength(1));
    expect(events.first['tool'], 'db_query');
    final block = m.promptBlock();
    expect(block, isNotNull);
    expect(block!, contains('[MODEL DIRI'));
    expect(block, contains('gagal 2x berturut-turut'));
    expect(block, contains('db_query'));
  });

  test('SM-2: satu kegagalan lalu sukses → tidak ada entri', () {
    final memory = LayeredMemory();
    final m = SelfModelMaintainer(
      memory: memory,
      memoryPath: path,
      emitEvent: (_) {},
    );
    m.observe('shell', true, detail: 'exit 1');
    m.observe('shell', false);
    expect(memory.countLayer(MemoryLayerType.procedural), 0);
  });

  test('SM-3: cap entri per hari (maxEntriesPerDay)', () {
    final memory = LayeredMemory();
    final m = SelfModelMaintainer(
      memory: memory,
      memoryPath: path,
      maxEntriesPerDay: 1,
      emitEvent: (_) {},
    );
    m.observe('a_tool', true, detail: 'x');
    m.observe('a_tool', true, detail: 'x');
    m.observe('a_tool', false);
    m.observe('b_tool', true, detail: 'y');
    m.observe('b_tool', true, detail: 'y');
    m.observe('b_tool', false);
    expect(memory.countLayer(MemoryLayerType.procedural), 1);
  });

  test('SM-4: cap baris prompt (maxPromptLines)', () {
    final memory = LayeredMemory();
    final m = SelfModelMaintainer(
      memory: memory,
      memoryPath: path,
      maxPromptLines: 2,
      emitEvent: (_) {},
    );
    for (final tool in ['t1', 't2', 't3']) {
      m.observe(tool, true, detail: 'gagal');
      m.observe(tool, true, detail: 'gagal');
      m.observe(tool, false);
    }
    final block = m.promptBlock()!;
    expect('- self-model '.allMatches(block).length, 2);
    expect(block, contains('t3'));
    expect(block, isNot(contains('t1')));
  });

  test('SM-5: seedFromMemory — pulihkan pelajaran dari memori persist', () {
    final memory = LayeredMemory();
    final m = SelfModelMaintainer(
      memory: memory,
      memoryPath: path,
      emitEvent: (_) {},
    );
    m.observe('cal_gcal', true, detail: 'token tidak ada');
    m.observe('cal_gcal', true, detail: 'token tidak ada');
    m.observe('cal_gcal', false);
    final second = SelfModelMaintainer(
      memory: memory,
      memoryPath: path,
    )..seedFromMemory();
    final block = second.promptBlock();
    expect(block, isNotNull);
    expect(block!, contains('cal_gcal'));
  });

  test('SM-6: never-raises — detail null & tool made_ diabaikan', () {
    final memory = LayeredMemory();
    final m = SelfModelMaintainer(
      memory: memory,
      memoryPath: path,
      emitEvent: (_) {},
    );
    m.observe('made_thing', true, detail: null);
    m.observe('made_thing', true, detail: null);
    m.observe('made_thing', false);
    expect(memory.countLayer(MemoryLayerType.procedural), 0);
    m.observe('', true);
    m.observe('', false);
    expect(memory.countLayer(MemoryLayerType.procedural), 0);
  });
}
