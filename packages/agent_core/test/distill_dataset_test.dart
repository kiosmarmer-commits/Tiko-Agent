import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  String line({
    String instruction = 'tugas A',
    String response = 'hasil A',
    List<String>? tools,
    String harness = 'tiko',
    String tag = 'harness-aware-stepwise-v1',
  }) =>
      jsonEncode({
        'instruction': instruction,
        'response': response,
        'tools_used': tools ?? const ['write_file'],
        'harness': harness,
        'distillation': tag,
      });

  group('validateDistillDataset (DD-1..DD-6)', () {
    test('DD-1: dataset valid — statistik dan per-harness benar', () {
      final v = validateDistillDataset([
        line(instruction: 'a' * 10, response: 'b' * 20, harness: 'tiko'),
        line(instruction: 'c' * 30, response: 'd' * 40, harness: 'other'),
        line(instruction: 'e' * 20, response: 'f' * 10, harness: 'tiko'),
      ]);
      expect(v.ok, isTrue);
      expect(v.total, 3);
      expect(v.valid, 3);
      expect(v.invalid, 0);
      expect(v.perHarness, {'tiko': 2, 'other': 1});
      expect(v.instructionChars.min, 10);
      expect(v.instructionChars.median, 20);
      expect(v.instructionChars.max, 30);
      expect(v.responseChars.min, 10);
      expect(v.responseChars.max, 40);
    });

    test('DD-2: baris korup dan bukan-objek dihitung invalid beralasan', () {
      final v = validateDistillDataset([
        '{ korup',
        '[1, 2]',
        line(),
      ]);
      expect(v.ok, isFalse);
      expect(v.invalid, 2);
      expect(v.issues, hasLength(2));
      expect(v.issues[0].line, 0);
      expect(v.issues[0].error, contains('JSON korup'));
      expect(v.issues[1].line, 1);
      expect(v.issues[1].error, contains('bukan objek'));
    });

    test('DD-3: field wajib kosong / salah tipe → invalid per baris', () {
      final v = validateDistillDataset([
        line(instruction: '   '),
        line(response: ''),
        jsonEncode({
          'instruction': 'x',
          'response': 'y',
          'tools_used': 'bukan-list',
          'harness': 'tiko',
          'distillation': 'harness-aware-stepwise-v1',
        }),
        line(harness: ''),
        line(tag: 'v0-lain'),
      ]);
      expect(v.invalid, 5);
      expect(v.valid, 0);
      expect(v.issues.map((i) => i.error),
          containsAll(['instruction kosong/tipe salah', 'response kosong/tipe salah']));
    });

    test('DD-4: duplikat dihitung terpisah dari valid', () {
      final v = validateDistillDataset([
        line(),
        line(),
        line(),
      ]);
      expect(v.total, 3);
      expect(v.valid, 1);
      expect(v.duplicates, 2);
      expect(v.invalid, 0);
      expect(v.ok, isTrue);
    });

    test('DD-5: dataset kosong → laporan nol, ok', () {
      final v = validateDistillDataset(const []);
      expect(v.total, 0);
      expect(v.ok, isTrue);
      expect(v.instructionChars.min, 0);
    });

    test('DD-6: toJson membawa semua kunci laporan', () {
      final json = validateDistillDataset([line()]).toJson();
      expect(json.keys, containsAll([
        'total',
        'valid',
        'invalid',
        'duplicates',
        'per_harness',
        'instruction_chars',
        'response_chars',
        'issues',
        'ok',
      ]));
    });
  });

  group('splitDistillDatasetLines (DD-7..DD-9)', () {
    test('DD-7: deterministik — hasil sama dipanggil dua kali', () {
      final lines = List.generate(
          50, (i) => line(instruction: 'tugas unik ke-$i'));
      final a = splitDistillDatasetLines(lines, valRatio: 0.2);
      final b = splitDistillDatasetLines(lines, valRatio: 0.2);
      expect(a.train, b.train);
      expect(a.val, b.val);
      expect(a.train.length + a.val.length, 50);
    });

    test('DD-8: valRatio 0 → semua train; baris korup aman di train', () {
      final lines = ['{ korup', line(), line(instruction: 'z')];
      final r = splitDistillDatasetLines(lines, valRatio: 0.0);
      expect(r.val, isEmpty);
      expect(r.train, hasLength(3));
    });

    test('DD-9: valRatio kecil tetap menghasilkan val pada dataset besar', () {
      final lines = List.generate(
          500, (i) => line(instruction: 'instruksi nomor $i'));
      final r = splitDistillDatasetLines(lines, valRatio: 0.1);
      expect(r.val, isNotEmpty);
      expect(r.train.length + r.val.length, 500);
      expect(r.val.length, lessThan(r.train.length));
    });

    test('fnv1a32 deterministik dan sensitif isi', () {
      expect(fnv1a32('abc'), fnv1a32('abc'));
      expect(fnv1a32('abc'), isNot(fnv1a32('abd')));
    });
  });
}
