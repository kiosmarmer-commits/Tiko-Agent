import 'dart:async';
import 'dart:convert';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// Drives [AcpAgent] with an in-memory line stream and captures output.
class _Harness {
  _Harness(AcpPromptHandler handler, {AcpSessionLoader? sessionLoader}) {
    final input = StreamController<String>();
    agent = AcpAgent(
      handler: handler,
      sessionLoader: sessionLoader,
      input: input.stream,
      output: (line) => outputs.add(line),
    );
    this.input = input;
  }

  late final AcpAgent agent;
  late final StreamController<String> input;
  final List<String> outputs = [];

  void send(Map<String, dynamic> message) =>
      input.add(jsonEncode(message));

  List<Map<String, dynamic>> get decoded => [
        for (final line in outputs)
          jsonDecode(line) as Map<String, dynamic>,
      ];

  Map<String, dynamic>? findResult(Object id) {
    for (final m in decoded) {
      if (m['id'] == id && m.containsKey('result')) {
        return m['result'] as Map<String, dynamic>;
      }
    }
    return null;
  }

  List<Map<String, dynamic>> updates(String sessionId) => [
        for (final m in decoded)
          if (m['method'] == 'session/update' &&
              (m['params'] as Map)['sessionId'] == sessionId)
            ((m['params'] as Map)['update'] as Map)
                .cast<String, dynamic>(),
      ];

  Future<void> close() async {
    // Subscribe before closing the input: awaiting close() first would
    // deadlock because the done event needs a listener to be delivered.
    final serving = agent.serve();
    await input.close();
    await serving;
  }
}

void main() {
  test('initialize returns protocol version and capabilities', () async {
    final h = _Harness((sessionId, prompt) async => 'ok');
    h.send({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'initialize',
      'params': {'clientProtocolVersion': 1},
    });
    await h.close();
    final result = h.findResult(1)!;
    expect(result['protocolVersion'], 1);
    expect((result['agentCapabilities'] as Map)['loadSession'], false);
    expect((result['agentInfo'] as Map)['name'], 'tiko-agent');
  });

  test('initialize advertises loadSession when a loader is injected', () async {
    final h = _Harness(
      (sessionId, prompt) async => 'ok',
      sessionLoader: (_) async => null,
    );
    h.send({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'initialize',
      'params': {},
    });
    await h.close();
    expect((h.findResult(1)!['agentCapabilities'] as Map)['loadSession'], true);
  });

  test('session/load replays stored history', () async {
    final h = _Harness(
      (sessionId, prompt) async => 'ok',
      sessionLoader: (_) async => const [
        AcpHistoryEntry(role: 'user', text: 'halo'),
        AcpHistoryEntry(role: 'assistant', text: 'hai!'),
      ],
    );
    h.send({
      'jsonrpc': '2.0',
      'id': 7,
      'method': 'session/load',
      'params': {'sessionId': 'abc'},
    });
    await h.close();
    expect(h.findResult(7)!['sessionId'], 'abc');
    final updates = h.updates('abc');
    expect(updates.length, 2);
    expect(updates[0]['sessionUpdate'], 'user_message_chunk');
    expect(updates[1]['sessionUpdate'], 'agent_message_chunk');
  });

  test('session/load without a loader returns -32601', () async {
    final h = _Harness((sessionId, prompt) async => 'ok');
    h.send({
      'jsonrpc': '2.0',
      'id': 8,
      'method': 'session/load',
      'params': {'sessionId': 'abc'},
    });
    await h.close();
    final err = h.decoded.firstWhere((m) => m['id'] == 8)['error'];
    expect(err['code'], -32601);
  });

  test('session/new returns a session id', () async {
    final h = _Harness((sessionId, prompt) async => 'ok');
    h.send({
      'jsonrpc': '2.0',
      'id': 2,
      'method': 'session/new',
      'params': {'cwd': '/tmp'},
    });
    await h.close();
    final result = h.findResult(2)!;
    expect((result['sessionId'] as String).length, 16);
  });

  test('session/prompt streams chunks and ends with end_turn', () async {
    final received = <String>[];
    final h = _Harness((sessionId, prompt) async {
      received.add(prompt);
      return 'jawaban lengkap';
    });
    h.send({
      'jsonrpc': '2.0',
      'id': 3,
      'method': 'session/new',
    });
    h.send({
      'jsonrpc': '2.0',
      'id': 4,
      'method': 'session/prompt',
      'params': {
        'sessionId': 'abc',
        'prompt': [
          {'type': 'text', 'text': 'halo agent'},
        ],
      },
    });
    await h.close();

    expect(received, ['halo agent']);
    final result = h.findResult(4)!;
    expect(result['stopReason'], 'end_turn');

    final updates = h.updates('abc');
    expect(updates, isNotEmpty);
    expect(updates.first['sessionUpdate'], 'agent_message_chunk');
    final text = updates
        .map((u) => ((u['content'] as Map)['text'] as String? ?? ''))
        .join();
    expect(text, 'jawaban lengkap');
  });

  test('string prompt content is accepted', () async {
    var seen = '';
    final h = _Harness((sessionId, prompt) async {
      seen = prompt;
      return 'ok';
    });
    h.send({
      'jsonrpc': '2.0',
      'id': 5,
      'method': 'session/prompt',
      'params': {'sessionId': 's', 'prompt': 'prompt polos'},
    });
    await h.close();
    expect(seen, 'prompt polos');
  });

  test('session/cancel before prompt completes yields cancelled',
      () async {
    final h = _Harness((sessionId, prompt) async {
      return 'jawaban';
    });
    h.send({
      'jsonrpc': '2.0',
      'method': 'session/cancel',
      'params': {'sessionId': 's9'},
    });
    h.send({
      'jsonrpc': '2.0',
      'id': 6,
      'method': 'session/prompt',
      'params': {'sessionId': 's9', 'prompt': 'x'},
    });
    await h.close();
    expect(h.findResult(6)!['stopReason'], 'cancelled');
  });

  test('handler failure reports error update and stopReason error',
      () async {
    final h = _Harness((sessionId, prompt) async => throw StateError('boom'));
    h.send({
      'jsonrpc': '2.0',
      'id': 7,
      'method': 'session/prompt',
      'params': {'sessionId': 'se', 'prompt': 'x'},
    });
    await h.close();
    expect(h.findResult(7)!['stopReason'], 'error');
    final updates = h.updates('se');
    expect(updates.last['sessionUpdate'], 'error');
  });

  test('unknown method returns -32601', () async {
    final h = _Harness((sessionId, prompt) async => 'ok');
    h.send({
      'jsonrpc': '2.0',
      'id': 8,
      'method': 'does/not/exist',
    });
    await h.close();
    final error = h.decoded
        .firstWhere((m) => m['id'] == 8 && m.containsKey('error'));
    expect(error['error']['code'], -32601);
  });

  group('AcpClientBridge (O4: request agent -> klien)', () {
    test('gating fail-closed: tanpa initialize, call bridge ditolak', () async {
      final emitted = <Map<String, dynamic>>[];
      final dispatcher = AcpDispatcher(
        handler: (s, p) async => 'ok',
        emit: emitted.add,
      );
      final bridge = AcpClientBridge(
        request: dispatcher.requestClient,
        capabilities: () => dispatcher.clientCapabilities,
      );
      await expectLater(
        bridge.fsReadTextFile('s1', '/tmp/a.txt'),
        throwsUnsupportedError,
      );
      expect(emitted, isEmpty,
          reason: 'tidak boleh ada request terkirim tanpa kapabilitas');
    });

    test('initialize mencatat clientCapabilities dari params', () async {
      final emitted = <Map<String, dynamic>>[];
      final dispatcher = AcpDispatcher(
        handler: (s, p) async => 'ok',
        emit: emitted.add,
      );
      await dispatcher.dispatch({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {
          'clientCapabilities': {
            'fs': {'readTextFile': true, 'writeTextFile': true},
            'terminal': true,
          },
        },
      });
      expect(dispatcher.clientCapabilities.fsRead, isTrue);
      expect(dispatcher.clientCapabilities.fsWrite, isTrue);
      expect(dispatcher.clientCapabilities.terminal, isTrue);
    });

    test('fsReadTextFile roundtrip: request terkirim, isi file kembali',
        () async {
      final emitted = <Map<String, dynamic>>[];
      final dispatcher = AcpDispatcher(
        handler: (s, p) async => 'ok',
        emit: emitted.add,
      );
      await dispatcher.dispatch({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {
          'clientCapabilities': {
            'fs': {'readTextFile': true},
          },
        },
      });
      final bridge = AcpClientBridge(
        request: dispatcher.requestClient,
        capabilities: () => dispatcher.clientCapabilities,
      );
      final future = bridge.fsReadTextFile('s1', '/tmp/a.txt', limit: 10);
      await Future<void>.delayed(Duration.zero);
      final req = emitted.last;
      expect(req['method'], 'fs/read_text_file');
      expect((req['params'] as Map)['sessionId'], 's1');
      expect((req['params'] as Map)['path'], '/tmp/a.txt');
      expect((req['params'] as Map)['limit'], 10);
      expect(req['id'], isNotNull);
      unawaited(dispatcher.dispatch({
        'jsonrpc': '2.0',
        'id': req['id'],
        'result': {'content': 'isi file'},
      }));
      expect(await future, 'isi file');
    });

    test('fsWriteTextFile mengirim path + content', () async {
      final emitted = <Map<String, dynamic>>[];
      final dispatcher = AcpDispatcher(
        handler: (s, p) async => 'ok',
        emit: emitted.add,
      );
      await dispatcher.dispatch({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {
          'clientCapabilities': {
            'fs': {'writeTextFile': true},
          },
        },
      });
      final bridge = AcpClientBridge(
        request: dispatcher.requestClient,
        capabilities: () => dispatcher.clientCapabilities,
      );
      final future = bridge.fsWriteTextFile('s1', '/tmp/b.txt', 'halo');
      await Future<void>.delayed(Duration.zero);
      final req = emitted.last;
      expect(req['method'], 'fs/write_text_file');
      expect((req['params'] as Map)['content'], 'halo');
      unawaited(dispatcher.dispatch({
        'jsonrpc': '2.0',
        'id': req['id'],
        'result': <String, dynamic>{},
      }));
      await future;
    });

    test('respons error klien -> AcpClientRequestException', () async {
      final emitted = <Map<String, dynamic>>[];
      final dispatcher = AcpDispatcher(
        handler: (s, p) async => 'ok',
        emit: emitted.add,
      );
      await dispatcher.dispatch({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {
          'clientCapabilities': {
            'fs': {'readTextFile': true},
          },
        },
      });
      final bridge = AcpClientBridge(
        request: dispatcher.requestClient,
        capabilities: () => dispatcher.clientCapabilities,
      );
      final future = bridge.fsReadTextFile('s1', '/tidak/ada');
      await Future<void>.delayed(Duration.zero);
      final req = emitted.last;
      unawaited(dispatcher.dispatch({
        'jsonrpc': '2.0',
        'id': req['id'],
        'error': {'code': -32000, 'message': 'file tidak ditemukan'},
      }));
      await expectLater(future, throwsA(isA<AcpClientRequestException>()));
    });

    test('session/request_permission: selected dan cancelled', () async {
      final emitted = <Map<String, dynamic>>[];
      final dispatcher = AcpDispatcher(
        handler: (s, p) async => 'ok',
        emit: emitted.add,
      );
      final bridge = AcpClientBridge(
        request: dispatcher.requestClient,
        capabilities: () => dispatcher.clientCapabilities,
      );
      // request_permission tidak butuh kapabilitas khusus (selalu tersedia).
      final selected = bridge.requestPermission(
        sessionId: 's1',
        options: [
          {'optionId': 'allow', 'name': 'Izinkan', 'kind': 'allow_once'},
          {'optionId': 'reject', 'name': 'Tolak', 'kind': 'reject_once'},
        ],
      );
      await Future<void>.delayed(Duration.zero);
      var req = emitted.last;
      expect(req['method'], 'session/request_permission');
      unawaited(dispatcher.dispatch({
        'jsonrpc': '2.0',
        'id': req['id'],
        'result': {
          'outcome': {'outcome': 'selected', 'optionId': 'allow'},
        },
      }));
      final outcome = await selected;
      expect(outcome!.selected, isTrue);
      expect(outcome.optionId, 'allow');

      final cancelled = bridge.requestPermission(
        sessionId: 's1',
        options: [
          {'optionId': 'allow', 'name': 'Izinkan', 'kind': 'allow_once'},
        ],
      );
      await Future<void>.delayed(Duration.zero);
      req = emitted.last;
      unawaited(dispatcher.dispatch({
        'jsonrpc': '2.0',
        'id': req['id'],
        'result': {
          'outcome': {'outcome': 'cancelled'},
        },
      }));
      final c = await cancelled;
      expect(c!.selected, isFalse);
    });

    test('terminal create/wait_for_exit roundtrip (terminal kapabilitas)',
        () async {
      final emitted = <Map<String, dynamic>>[];
      final dispatcher = AcpDispatcher(
        handler: (s, p) async => 'ok',
        emit: emitted.add,
      );
      await dispatcher.dispatch({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {
          'clientCapabilities': {'terminal': true},
        },
      });
      final bridge = AcpClientBridge(
        request: dispatcher.requestClient,
        capabilities: () => dispatcher.clientCapabilities,
      );
      final created = bridge.terminalCreate(
        's1',
        'ls',
        args: ['-la'],
        env: {'FOO': 'bar'},
      );
      await Future<void>.delayed(Duration.zero);
      var req = emitted.last;
      expect(req['method'], 'terminal/create');
      expect((req['params'] as Map)['command'], 'ls');
      expect((req['params'] as Map)['args'], ['-la']);
      expect((req['params'] as Map)['env'], [
        {'name': 'FOO', 'value': 'bar'},
      ]);
      unawaited(dispatcher.dispatch({
        'jsonrpc': '2.0',
        'id': req['id'],
        'result': {'terminalId': 'term-1'},
      }));
      expect(await created, 'term-1');

      final exited = bridge.terminalWaitForExit('s1', 'term-1');
      await Future<void>.delayed(Duration.zero);
      req = emitted.last;
      expect(req['method'], 'terminal/wait_for_exit');
      unawaited(dispatcher.dispatch({
        'jsonrpc': '2.0',
        'id': req['id'],
        'result': {'exitCode': 0},
      }));
      expect((await exited)['exitCode'], 0);
    });

    test('terminal tanpa kapabilitas -> ditolak fail-closed', () async {
      final emitted = <Map<String, dynamic>>[];
      final dispatcher = AcpDispatcher(
        handler: (s, p) async => 'ok',
        emit: emitted.add,
      );
      await dispatcher.dispatch({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {
          'clientCapabilities': {
            'fs': {'readTextFile': true},
          },
        },
      });
      final bridge = AcpClientBridge(
        request: dispatcher.requestClient,
        capabilities: () => dispatcher.clientCapabilities,
      );
      await expectLater(
        bridge.terminalCreate('s1', 'ls'),
        throwsUnsupportedError,
      );
      expect(emitted, isEmpty,
          reason: 'tidak ada request terkirim; response initialize '
              'dikembalikan sebagai return value, bukan emit');
    });
  });

  test('malformed line yields parse error', () async {
    final input = StreamController<String>();
    final outputs = <String>[];
    final agent = AcpAgent(
      handler: (s, p) async => 'ok',
      input: input.stream,
      output: (line) => outputs.add(line),
    );
    input.add('{broken json');
    final serving = agent.serve();
    await input.close();
    await serving;
    final error = jsonDecode(outputs.single) as Map<String, dynamic>;
    expect(error['error']['code'], -32700);
  });
}
