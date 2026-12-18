import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

void main() {
  test('holographic: skor search stabil antar proses (hash token FNV-1a, bukan String.hashCode)', () async {
    final dir = await Directory.systemTemp.createTemp('holo_stabil');
    final p = HolographicMemoryProvider(path: '${dir.path}/h.json');
    await p.upsert(const MemoryRecord(id: 'r1', text: 'kucing oren tidur'));
    final hasil = await p.search('kucing oren');

    expect(hasil, isNotEmpty);
    expect(hasil.first.id, 'r1');
    expect(
      hasil.first.score,
      closeTo(0.8141736840986642, 1e-9),
      reason:
          'Skor harus deterministik lintas proses. String.hashCode Dart '
          'berubah tiap run, jadi nilai ini memastikan seed vektor token '
          'memakai hash yang stabil (FNV-1a).',
    );

    await dir.delete(recursive: true);
  });
}
