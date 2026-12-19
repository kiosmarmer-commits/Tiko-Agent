import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  final events = <({String type, Map<String, dynamic>? data})>[];

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('tiko-a2ui-test');
    events.clear();
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  List<A2uiMessage> messages() => parseA2uiMessages({
        'version': '1.0',
        'createSurface': {
          'surfaceId': 's-ui-1',
          'components': [
            {
              'id': 'root',
              'component': 'Column',
              'children': ['m1'],
            },
            {'id': 'm1', 'component': 'Metric', 'label': 'CPU', 'value': '87%'},
          ],
        },
      });

  test('ingest menyimpan snapshot + memancarkan event surface.created',
      () async {
    final bridge = A2uiToolBridge(
        dataDir: tmp.path,
        onEvent: (type, [data]) => events.add((type: type, data: data)),
      );
    final changes = bridge.ingest('web:abc', messages());
    expect(changes.single.event, 'surface.created');
    expect(
      events.single.type,
      'surface.created',
    );
    final file = File(
        '${tmp.path}${Platform.pathSeparator}surfaces${Platform.pathSeparator}'
        'web_abc${Platform.pathSeparator}s-ui-1.json');
    expect(file.existsSync(), isTrue);
    final body = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(body['surfaceId'], 's-ui-1');
    expect((body['components'] as List), hasLength(2));
  });

  test('list & get membaca snapshot tersimpan', () async {
    final bridge = A2uiToolBridge(
        dataDir: tmp.path,
        onEvent: (type, [data]) => events.add((type: type, data: data)),
      );
    bridge.ingest('web:abc', messages());
    expect(bridge.list(), hasLength(1));
    expect(bridge.list('web:abc'), hasLength(1));
    expect(bridge.list('web:other'), isEmpty);
    final got = bridge.get('s-ui-1');
    expect(got, isNotNull);
    expect(got!['sessionKey'], 'web:abc');
    expect(got['dataModel'], isA<Map>());
  });

  test('update memperbarui snapshot + event surface.updated', () {
    final bridge = A2uiToolBridge(
        dataDir: tmp.path,
        onEvent: (type, [data]) => events.add((type: type, data: data)),
      );
    bridge.ingest('web:abc', messages());
    bridge.ingest('web:abc', parseA2uiMessages({
      'version': '1.0',
      'updateDataModel': {
        'surfaceId': 's-ui-1',
        'path': '/cpu/load',
        'value': 91,
      },
    }));
    expect(
      [events[0].type, events[1].type],
      ['surface.created', 'surface.updated'],
    );
    expect(bridge.get('s-ui-1')!['dataModel']['cpu'], {'load': 91});
  });

  test('urutan tidak valid → surface.rejected dan tidak mengunci turn', () {
    final bridge = A2uiToolBridge(
        dataDir: tmp.path,
        onEvent: (type, [data]) => events.add((type: type, data: data)),
      );
    expect(
      () => bridge.ingest('web:abc', parseA2uiMessages({
        'version': '1.0',
        'deleteSurface': {'surfaceId': 'ghost'},
      })),
      throwsA(isA<FormatException>()),
    );
    expect(events.single.data!['reason'], isNotEmpty);
    expect(bridge.get('ghost'), isNull);
  });

  test('delete menghapus file + event surface.deleted', () async {
    final bridge = A2uiToolBridge(
        dataDir: tmp.path,
        onEvent: (type, [data]) => events.add((type: type, data: data)),
      );
    bridge.ingest('web:abc', messages());
    expect(await bridge.delete('s-ui-1'), isTrue);
    expect(await bridge.delete('s-ui-1'), isFalse);
    expect(bridge.list(), isEmpty);
    expect(bridge.sessionSet('web:abc').surface('s-ui-1'), isNull);
    expect(events.last.type, 'surface.deleted');
  });

  test('aksi: register lewat ingest lalu consumeAction anti-replay', () {
    final bridge = A2uiToolBridge(
        dataDir: tmp.path,
        onEvent: (type, [data]) => events.add((type: type, data: data)),
      );
    bridge.ingest('web:abc', parseA2uiMessages({
      'version': '1.0',
      'createSurface': {
        'surfaceId': 's-btn',
        'components': [
          {
            'id': 'root',
            'component': 'Button',
            'label': 'Jalankan',
            'action': {'name': 'run_diag'},
          },
        ],
      },
    }));
    expect(bridge.consumeAction('web:abc', 's-btn', 'run_diag'), isTrue);
    expect(bridge.consumeAction('web:abc', 's-btn', 'run_diag'), isFalse);
  });

  test('TTL: snapshot kadaluarsa dihapus saat prune', () {
    final bridge = A2uiToolBridge(
      dataDir: tmp.path,
      onEvent: (type, [data]) => events.add((type: type, data: data)),
      ttl: const Duration(microseconds: 1),
    );
    bridge.ingest('web:abc', messages());
    // Prune berjalan pada list berikutnya.
    sleep(const Duration(milliseconds: 5));
    expect(bridge.list(), isEmpty);
    expect(bridge.sessionSet('web:abc').surface('s-ui-1'), isNull);
  });

  test('LRU: snapshot lebih dari maksimum terbuang (tertua dulu)', () {
    final bridge = A2uiToolBridge(
      dataDir: tmp.path,
      onEvent: (type, [data]) => events.add((type: type, data: data)),
      maxStored: 2,
    );
    for (var i = 0; i < 3; i++) {
      bridge.ingest('web:abc', parseA2uiMessages({
        'version': '1.0',
        'createSurface': {
          'surfaceId': 's$i',
          'components': [
            {'id': 'root', 'component': 'Divider'},
          ],
        },
      }));
    }
    final ids = bridge.list().map((e) => e['surfaceId']).toSet();
    expect(ids, {'s1', 's2'});
  });

  test('restart memulihkan snapshot dan state sesi dari disk', () async {
    final bridge = A2uiToolBridge(dataDir: tmp.path);
    bridge.ingest('web:abc', messages());

    final reloaded = A2uiToolBridge(dataDir: tmp.path);
    final snapshot = reloaded.get('s-ui-1');
    expect(snapshot, isNotNull);
    expect(snapshot!['components'], hasLength(2));
    expect(snapshot['sessionKey'], 'web:abc');

    reloaded.ingest(
      'web:abc',
      parseA2uiMessages({
        'version': '1.0',
        'updateDataModel': {
          'surfaceId': 's-ui-1',
          'path': '/cpu/load',
          'value': 92,
        },
      }),
    );
    expect(reloaded.get('s-ui-1')!['dataModel']['cpu'], {'load': 92});
  });

  test('host create menerima record surface dan update envelope', () async {
    final bridge = A2uiToolBridge(dataDir: tmp.path);
    final created = await bridge.create({
      'sessionKey': 'web:host',
      'surfaceId': 's-host',
      'components': [
        {'id': 'root', 'component': 'Divider'},
      ],
      'dataModel': {'cpu': {}},
    });
    expect(created['exists'], isFalse);
    expect(created['surfaceId'], 's-host');
    expect(bridge.get('s-host')!['sessionKey'], 'web:host');

    final updated = await bridge.create({
      'sessionKey': 'web:host',
      'version': '1.0',
      'updateDataModel': {
        'surfaceId': 's-host',
        'path': '/cpu/load',
        'value': 91,
      },
    });
    expect(updated['exists'], isTrue);
    expect(bridge.get('s-host')!['dataModel']['cpu'], {'load': 91});
  });

  test('host create mewajibkan sessionKey dan ownership sesi', () async {
    final bridge = A2uiToolBridge(dataDir: tmp.path);
    await expectLater(
      bridge.create({'surfaceId': 's-host', 'components': []}),
      throwsA(isA<FormatException>()),
    );
    await bridge.create({
      'sessionKey': 'web:one',
      'surfaceId': 's-host',
      'components': [
        {'id': 'root', 'component': 'Divider'},
      ],
    });
    await expectLater(
      bridge.create({
        'sessionKey': 'web:two',
        'surfaceId': 's-host',
        'components': [
          {'id': 'root', 'component': 'Divider'},
        ],
      }),
      throwsA(isA<FormatException>()),
    );
  });

  group('applyInput (Fase E6)', () {
    List<A2uiMessage> formMessages() => parseA2uiMessages({
          'version': '1.0',
          'createSurface': {
            'surfaceId': 's-form',
            'components': [
              {
                'id': 'root',
                'component': 'Column',
                'children': ['f1'],
              },
              {
                'id': 'f1',
                'component': 'TextField',
                'label': 'Nama',
                'value': {'@path': '/form/name'},
                'action': {'name': 'form_changed'},
              },
            ],
          },
        });

    test('tulis data model + snapshot + event origin input', () {
      final bridge = A2uiToolBridge(
          dataDir: tmp.path,
          onEvent: (type, [data]) => events.add((type: type, data: data)),
        );
      bridge.ingest('web:form', formMessages());
      final result = bridge.applyInput('web:form', 's-form', 'f1', 'Budi');
      expect(result.action, 'form_changed');
      expect(result.path, '/form/name');
      final body = bridge.get('s-form')!;
      expect((body['dataModel'] as Map)['form'], {'name': 'Budi'});
      final last = events.last;
      expect(last.type, 'surface.updated');
      expect(last.data?['origin'], 'input');
    });

    test('surface asing / komponen asing ditolak', () {
      final bridge = A2uiToolBridge(dataDir: tmp.path);
      bridge.ingest('web:form', formMessages());
      expect(
        () => bridge.applyInput('web:lain', 's-form', 'f1', 'x'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => bridge.applyInput('web:form', 's-form', 'tidak-ada', 'x'),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
