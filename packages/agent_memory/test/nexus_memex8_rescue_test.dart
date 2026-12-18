import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

void main() {
  group('NexusMemoryProvider.forget', () {
    late Directory dir;
    late NexusMemoryProvider p;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('nexus_test');
      p = NexusMemoryProvider(path: '${dir.path}/nexus.json');
      await p.upsert(const MemoryRecord(
          id: 'f1', text: 'alice -> kerja_dengan -> bob'));
      await p.upsert(
          const MemoryRecord(id: 'f2', text: 'alice -> kelola -> bob'));
    });

    tearDown(() => dir.deleteSync(recursive: true));

    test('menghapus satu fakta tidak menghapus fakta lain dengan entitas sama', () async {
      await p.forget('f1');
      final hasil = await p.search('alice');
      expect(hasil.map((r) => r.id), contains('f2'));
      expect(hasil.map((r) => r.text), contains('alice -> kelola -> bob'));
    });

    test('node entitas tetap terindeks dari fakta lain yang tersisa', () async {
      await p.upsert(
          const MemoryRecord(id: 'f3', text: 'carol -> kenal -> alice'));
      await p.forget('f1');
      final hasil = await p.search('alice');
      expect(hasil.map((r) => r.id), contains('f2'));
      expect(hasil.map((r) => r.id), contains('f3'));
    });
  });

  group('Memex8MemoryProvider evict tahan state tidak sinkron', () {
    late Directory dir;
    late File f;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('memex8_test');
      f = File('${dir.path}/m8.json');
    });

    tearDown(() => dir.deleteSync(recursive: true));

    test('slots melebihi slotCount dengan lru kosong tidak crash saat upsert',
        () async {
      await f.writeAsString(jsonEncode({
        'slots': {
          for (var i = 0; i < 3; i++)
            'r$i': {
              'text': 'catatan $i',
              'tags': <String>[],
              'created_at': '2026-01-0${i + 1}T00:00:00.000Z',
              'last_access': '2026-01-0${i + 1}T00:00:00.000Z',
            },
        },
        'archive': {},
        'lru': <String>[],
      }));

      final p = Memex8MemoryProvider(path: f.path, slotCount: 2);
      await p.upsert(const MemoryRecord(id: 'baru', text: 'rekaman baru'));

      expect(p.slotIds.length, lessThanOrEqualTo(2));
      final hasil = await p.search('rekaman baru');
      expect(hasil.map((r) => r.id), contains('baru'));
    });
  });
}
