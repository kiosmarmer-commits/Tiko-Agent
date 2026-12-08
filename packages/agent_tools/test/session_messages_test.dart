import 'dart:io';

import 'package:agent_tools/src/session_messages.dart';
import 'package:test/test.dart';

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('tiko-sessmsg-test');
  });

  tearDown(() {
    temp.deleteSync(recursive: true);
  });

  test('send → drain: pesan tampil sekali lalu antrian kosong', () {
    final bus = SessionMessageBus(dir: temp.path);
    bus.send(
      fromSession: 'sesi-a',
      toSession: 'sesi-b',
      message: 'halo dari A',
    );

    final first = bus.drain('sesi-b');
    expect(first, hasLength(1));
    expect(first.single.fromSession, 'sesi-a');
    expect(first.single.message, 'halo dari A');

    // Drain kedua kosong — pesan tidak dobel.
    expect(bus.drain('sesi-b'), isEmpty);
  });

  test('inboxBlock format dan null bila kosong', () {
    final bus = SessionMessageBus(dir: temp.path);
    expect(bus.inboxBlock('sesi-x'), isNull);

    bus.send(
      fromSession: 's-1',
      toSession: 's-2',
      message: 'jangan lupa run test',
    );
    final block = bus.inboxBlock('s-2')!;
    expect(block, contains('[PESAN ANTAR-SESI]'));
    expect(block, contains('(dari s-1)'));
    expect(bus.inboxBlock('s-2'), isNull);
  });

  test('kirim ke sesi sendiri dan pesan kosong ditolak', () {
    final bus = SessionMessageBus(dir: temp.path);
    expect(
      () => bus.send(fromSession: 's-1', toSession: 's-1', message: 'x'),
      throwsArgumentError,
    );
    expect(
      () => bus.send(fromSession: 's-1', toSession: 's-2', message: '  '),
      throwsArgumentError,
    );
  });

  test('pesan di-clamp dan antrian dibatasi maxQueue', () {
    final bus = SessionMessageBus(dir: temp.path);
    final long = 'x' * 5000;
    final result = bus.send(
      fromSession: 's-1',
      toSession: 's-2',
      message: long,
    );
    expect(result['delivered'], isTrue);

    for (var i = 0; i < 25; i++) {
      bus.send(fromSession: 's-1', toSession: 's-3', message: 'm$i');
    }
    final drained = bus.drain('s-3');
    expect(drained.length, 20); // maxQueue default
    expect(drained.last.message, 'm24'); // paling lama dibuang
  });

  test('nama file sesi berbahaya disanitasi (path escape)', () {
    final bus = SessionMessageBus(dir: temp.path);
    bus.send(
      fromSession: 's-1',
      toSession: '../../escape',
      message: 'x',
    );
    // Tidak ada file di luar dir antrian.
    final files = temp.listSync().whereType<File>().map((f) => f.path);
    expect(
      files.any((f) => f.contains('..')),
      isFalse,
      reason: 'path escape harus di-hash, bukan ditulis literal',
    );
  });
}
