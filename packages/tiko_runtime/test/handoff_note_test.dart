import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

void main() {
  group('HandoffNote (S7)', () {
    test('parse format 4 field lengkap', () {
      final note = HandoffNote.parse('[HANDOFF]\n'
          'STATE: build masih merah di paket agent_core\n'
          'TRIED: pub upgrade, gagal karena konflik sqlite3\n'
          'DOUBT: asumsi lockfile lama masih valid\n'
          'NEXT: jalankan dart pub get di root workspace');
      expect(note, isNotNull);
      expect(note!.worldState, contains('build masih merah'));
      expect(note.triedAndFailed, contains('pub upgrade'));
      expect(note.doubtfulAssumptions, contains('lockfile'));
      expect(note.nextStep, contains('dart pub get'));
    });

    test('field kosong → null (fail-closed, setengah jadi ditolak)', () {
      expect(
        HandoffNote.parse('STATE: a\nTRIED: b\nDOUBT: c\nNEXT: '),
        isNull,
      );
      expect(
        HandoffNote.parse('TRIED: b\nDOUBT: c\nNEXT: d'),
        isNull,
      );
    });

    test('field lebih dari cap diklam (clamp, bukan tolak)', () {
      final long = 'x' * 1000;
      final note = HandoffNote.parse(
          'STATE: $long\nTRIED: t\nDOUBT: d\nNEXT: n');
      expect(note!.worldState.length, handoffFieldMaxChars);
    });

    test('promptBlock membawa header anti-replay trajectory', () {
      const note = HandoffNote(
        worldState: 's',
        triedAndFailed: 't',
        doubtfulAssumptions: 'd',
        nextStep: 'n',
      );
      expect(note.promptBlock(), contains('[HANDOFF SESI SEBELUMNYA'));
      expect(note.promptBlock(), contains('jangan ulangi'));
    });
  });

  group('HandoffNoteStore (S7)', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('handoff_test');
    });

    tearDown(() async {
      await tmp.delete(recursive: true);
    });

    test('save + load bolak-balik per sesi', () async {
      final store = HandoffNoteStore(persistDir: tmp.path);
      await store.save(
        'sess-1',
        const HandoffNote(
          worldState: 'server jalan',
          triedAndFailed: 'restart gagal 2x',
          doubtfulAssumptions: 'healthcheck endpoint baru',
          nextStep: 'cek log daemon',
        ),
      );
      final loaded = await store.load('sess-1');
      expect(loaded, isNotNull);
      expect(loaded!.nextStep, 'cek log daemon');
      expect(await store.load('sess-lain'), isNull);
    });

    test('sessionId berbahaya disanitasi (tanpa path escape)', () async {
      final store = HandoffNoteStore(persistDir: tmp.path);
      await store.save(
        '../../etc/passwd',
        const HandoffNote(
          worldState: 's',
          triedAndFailed: 't',
          doubtfulAssumptions: 'd',
          nextStep: 'n',
        ),
      );
      // File tetap di dalam persistDir, tidak menembus /etc.
      final files = tmp.listSync().map((f) => f.path).toList();
      expect(files.length, 1);
      expect(files.single.startsWith(tmp.path), isTrue);
      expect(await store.load('../../etc/passwd'), isNotNull);
    });

    test('file korup → null, bukan exception', () async {
      final store = HandoffNoteStore(persistDir: tmp.path);
      final f = File('${tmp.path}/handoff_korup.json')
        ..writeAsStringSync('{ tidak valid');
      expect(f.existsSync(), isTrue);
      expect(await store.load('korup'), isNull);
    });
  });

  group('HandoffNoteTool (S7)', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('handoff_tool_test');
    });

    tearDown(() async {
      await tmp.delete(recursive: true);
    });

    test('simpan 4 field valid untuk sesi tool context', () async {
      final store = HandoffNoteStore(persistDir: tmp.path);
      final tool = HandoffNoteTool(store: store);
      final result = await tool.run({
        'world_state': 'test merah',
        'tried_and_failed': 'fix A gagal',
        'doubtful_assumptions': 'asumsi B',
        'next_step': 'coba fix C',
      }, _ctx('sess-tool'));
      expect(result.isError, isFalse);
      final loaded = await store.load('sess-tool');
      expect(loaded!.nextStep, 'coba fix C');
    });

    test('field kosong ditolak fail-closed', () async {
      final tool = HandoffNoteTool(
          store: HandoffNoteStore(persistDir: tmp.path));
      final result = await tool.run({
        'world_state': '',
        'tried_and_failed': 't',
        'doubtful_assumptions': 'd',
        'next_step': 'n',
      }, _ctx('sess-tool-2'));
      expect(result.isError, isTrue);
      expect(result.content, contains('wajib'));
    });
  });
}

ToolContext _ctx(String sessionId) => ToolContext(
      session: Session(id: sessionId, channel: 'cli', userKey: 'u'),
      workspacePath: Directory.systemTemp.path,
    );
