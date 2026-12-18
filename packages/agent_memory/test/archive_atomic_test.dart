import 'dart:convert';
import 'dart:io';

import 'package:agent_memory/agent_memory.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('archive: facts.json ditulis atomik (tmp+rename), arsip JSONL terisi', () async {
    final dir = await Directory.systemTemp.createTemp('archiver_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final factsFile = File(p.join(dir.path, 'facts.json'));
    final lama = DateTime.now().toUtc().subtract(const Duration(days: 365));
    await factsFile.writeAsString(jsonEncode([
      {
        'id': 'f1',
        'text': 'fakta lama rendah',
        'importance': 0.2,
        'created_at': lama.toIso8601String(),
      },
      {
        'id': 'f2',
        'text': 'fakta lama penting',
        'importance': 0.9,
        'created_at': lama.toIso8601String(),
      },
      {
        'id': 'f3',
        'text': 'fakta baru',
        'importance': 0.2,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      },
    ]));

    final archiver = MemoryArchiver(dataDir: dir.path);
    final n = await archiver.archiveFactsFile();

    expect(n, 1);
    final tersisa = jsonDecode(await factsFile.readAsString()) as List<dynamic>;
    expect(tersisa.map((e) => e['id']), ['f2', 'f3']);
    final arsip = File(p.join(dir.path, 'facts-archive.jsonl'));
    final baris = arsip
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .toList();
    expect(baris, hasLength(1));
    expect((jsonDecode(baris.first) as Map<String, dynamic>)['id'], 'f1');
    expect(
      Directory(dir.path)
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.tmp')),
      isEmpty,
      reason: 'tidak boleh ada file sisa .tmp setelah rename',
    );
  });

  test('archive: tidak ada yang diarsipkan -> facts.json tak tersentuh', () async {
    final dir = await Directory.systemTemp.createTemp('archiver_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final factsFile = File(p.join(dir.path, 'facts.json'));
    const isi = '[{"id":"f1","text":"baru","importance":0.2,'
        '"created_at":"2099-01-01T00:00:00.000Z"}]';
    await factsFile.writeAsString(isi);

    final archiver = MemoryArchiver(dataDir: dir.path);
    expect(await archiver.archiveFactsFile(), 0);
    expect(await factsFile.readAsString(), isi);
    expect(File(p.join(dir.path, 'facts-archive.jsonl')).existsSync(), isFalse);
  });
}
