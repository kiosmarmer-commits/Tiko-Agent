import 'dart:io';

import 'package:agent_memory/agent_memory.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

/// VerifyPostMortem.observe: kegagalan persist layered memory (path tidak
/// valid, disk penuh) tidak boleh menjadi unhandled async error —
/// sebelumnya `unawaited(memory.save(path))` tanpa handler.
void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('postmortem_');
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  test('observe tidak melempar unhandled error saat save gagal', () async {
    // Parent "direktori" adalah file biasa → parent.create() gagal saat save.
    final blocker = File('${tmp.path}/blocker')..writeAsStringSync('x');
    final memory = LayeredMemory();
    final postMortem = VerifyPostMortem(
      memory: memory,
      memoryPath: '${blocker.path}/memory.json',
    );

    postMortem.observe('verify_project', true, detail: 'gagal A');
    postMortem.observe('verify_project', true, detail: 'gagal B');
    // Sukses setelah 2 kegagalan → trigger save yang pasti error.
    postMortem.observe('verify_project', false);

    // Beri kesempakan future save berjalan; tanpa catchError, unhandled
    // async error akan menggagalkan test ini.
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });

  test('observe dengan memoryPath valid tetap menyimpan', () async {
    final memory = LayeredMemory();
    final path = '${tmp.path}/memory.json';
    final postMortem = VerifyPostMortem(memory: memory, memoryPath: path);

    postMortem.observe('verify_project', true, detail: 'gagal A');
    postMortem.observe('verify_project', true, detail: 'gagal B');
    postMortem.observe('verify_project', false);

    // Save bersifat fire-and-forget (unawaited) — poll hingga file muncul
    // agar deterministik di CI (jangan mengandalkan delay tetap).
    var saved = false;
    for (var i = 0; i < 100 && !saved; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      saved = File(path).existsSync();
    }
    expect(saved, isTrue);
    expect(File(path).readAsStringSync(), contains('post-mortem'));
  });

  test('tool lain diabaikan', () {
    final memory = LayeredMemory();
    final postMortem = VerifyPostMortem(
      memory: memory,
      memoryPath: '${tmp.path}/memory.json',
    );
    postMortem.observe('other_tool', true, detail: 'x');
    postMortem.observe('other_tool', true, detail: 'y');
    postMortem.observe('other_tool', false);
    expect(
      tmp.listSync().whereType<File>().length,
      0,
      reason: 'tidak boleh ada file memory ditulis untuk tool lain',
    );
  });
}
