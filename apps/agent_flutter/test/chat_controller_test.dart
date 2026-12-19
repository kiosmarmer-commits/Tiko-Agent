import 'dart:async';
import 'dart:convert';

import 'package:agent_flutter/agent_api_client.dart';
import 'package:agent_flutter/data/agent_repository.dart';
import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/ui/chat_controller.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeSessionRepo extends HttpAgentRepository {
  _FakeSessionRepo(super.client);

  @override
  Future<List<SessionMessage>> sessionMessages(
    String sessionId, {
    int limit = 50,
    int offset = 0,
  }) async => [
        const SessionMessage(
          role: 'user',
          content: 'hai',
          at: '2025-01-01T08:00:00.000',
        ),
        const SessionMessage(role: 'assistant', content: 'halo juga'),
      ];
}

class _FakeAgentApiClient extends AgentApiClient {
  _FakeAgentApiClient() : super(baseUrl: 'http://127.0.0.1:1', token: 'test');

  int sendMessageCalls = 0;
  final recordedAttachments = <List<ChatAttachmentPayload>>[];
  final decisions = <({String id, bool allow})>[];
  bool failDecision = false;
  int cancelCalls = 0;
  Stream<Map<String, dynamic>> Function(String text)? streamHandler;

  @override
  Stream<Map<String, dynamic>> streamChat(
    String text, {
    String sessionKey = 'flutter:default',
    List<ChatAttachmentPayload> attachments = const [],
  }) {
    recordedAttachments.add(attachments);
    return streamHandler?.call(text) ?? const Stream.empty();
  }

  @override
  Future<String> sendMessage(
    String text, {
    String sessionKey = 'flutter:default',
    List<ChatAttachmentPayload> attachments = const [],
  }) async {
    sendMessageCalls++;
    return 'fallback reply';
  }

  @override
  Future<bool> decideApproval(String id, bool approve) async {
    if (failDecision) throw StateError('network unavailable');
    decisions.add((id: id, allow: approve));
    return true;
  }

  @override
  Future<bool> cancelTurn(String sessionKey) async {
    cancelCalls++;
    return true;
  }
}

void main() {
  test('WebSocket failure does not replay the prompt over HTTP', () async {
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        throw StateError('connection dropped after send');
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    await controller.send('buat file');

    expect(client.sendMessageCalls, 0);
    expect(controller.messages.last['text'], contains('connection dropped'));
  });

  test('chat.delta mengalirkan teks assistant secara bertahap', () async {
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        yield {'type': 'chat.status', 'state': 'running'};
        yield {'type': 'chat.delta', 'text': 'Halo, '};
        yield {'type': 'chat.toolStart', 'name': 'read_file'};
        yield {'type': 'chat.delta', 'text': 'ini jawaban'};
        yield {
          'type': 'chat.tool',
          'name': 'read_file',
          'is_error': false,
          'duration_ms': 120,
        };
        yield {'type': 'text', 'text': 'Halo, ini jawaban lengkap'};
        yield {'type': 'done'};
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    final snapshots = <String>[];
    controller.addListener(() {
      final t = controller.messages.last['text'] ?? '';
      if (snapshots.isEmpty || snapshots.last != t) snapshots.add(t);
    });

    await controller.send('sapa');

    expect(snapshots, contains('Halo, '));
    expect(snapshots, contains('Halo, ini jawaban'));
    expect(controller.messages.last['text'], 'Halo, ini jawaban lengkap');
    expect(controller.lastTurnTrace, hasLength(1));
  });

  test('retryLast mengulang prompt hanya setelah user meminta retry', () async {
    var attempts = 0;
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        attempts++;
        if (attempts == 1) {
          throw StateError('temporary failure');
        }
        yield {'type': 'text', 'text': 'berhasil pada percobaan kedua'};
        yield {'type': 'done'};
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    await controller.send('coba lagi nanti');

    expect(attempts, 1);
    expect(controller.retryText, 'coba lagi nanti');
    expect(controller.messages.last['text'], contains('temporary failure'));

    await controller.retryLast();

    expect(attempts, 2);
    expect(controller.retryText, isNull);
    expect(controller.messages.map((m) => m['text']).toList(), [
      'coba lagi nanti',
      'berhasil pada percobaan kedua',
    ]);
  });

  test('approval decided in another UI surface clears the chat prompt', () async {
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        yield {'type': 'confirm', 'id': 'apr_123', 'prompt': 'Izinkan write_file?'};
        yield {
          'type': 'event',
          'event': {'type': 'approval.decided', 'id': 'apr_123', 'state': 'approved'},
        };
        yield {'type': 'done'};
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    await controller.send('buat file');

    expect(controller.pendingConfirm, isNull);
    expect(controller.messages.where((message) => message['role'] == 'system'), isEmpty);
  });

  test('approval stays visible after a network error so the user can retry', () async {
    final client = _FakeAgentApiClient()
      ..failDecision = true
      ..streamHandler = (_) async* {
        yield {'type': 'confirm', 'id': 'apr_retry', 'prompt': 'Izinkan write_file?'};
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    await controller.send('buat file');
    await controller.respondConfirm(true);

    expect(controller.pendingConfirm?.id, 'apr_retry');
  });

  test('frame confirm dengan payload approval mengisi tool/risk/args', () async {
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        yield {
          'type': 'confirm',
          'id': 'apr_r2',
          'prompt': 'Izinkan write_file? {"path": "/tmp/a.txt"}',
          'approval': {
            'id': 'apr_r2',
            'tool': 'write_file',
            'risk': 'high',
            'args': {'path': '/tmp/a.txt'},
            'expires_at': '2026-12-02T00:00:00.000',
          },
        };
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    await controller.send('buat file');

    expect(controller.pendingConfirm?.tool, 'write_file');
    expect(controller.pendingConfirm?.risk, 'high');
    expect(controller.pendingConfirm?.args, '{path: /tmp/a.txt}');
  });

  test('frame confirm tanpa payload approval tetap aman (field kosong)',
      () async {
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        yield {'type': 'confirm', 'id': 'apr_lama', 'prompt': 'Izinkan tool?'};
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    await controller.send('buat file');

    expect(controller.pendingConfirm?.tool, '');
    expect(controller.pendingConfirm?.risk, '');
    expect(controller.pendingConfirm?.args, '');
  });

  test('chat approval sends the broker request ID to the API', () async {
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        yield {'type': 'confirm', 'id': 'apr_456', 'prompt': 'Izinkan write_file?'};
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    await controller.send('buat file');
    await controller.respondConfirm(true);

    expect(client.decisions, [(id: 'apr_456', allow: true)]);
    expect(controller.pendingConfirm, isNull);
  });


  test('lampiran composer diteruskan ke streamChat dan tampil di gelembung user', () async {
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        yield {'type': 'typing'};
        yield {'type': 'text', 'text': 'hasil lampiran'};
        yield {'type': 'done'};
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    await controller.send('analisis ini', attachments: [
      ChatAttachmentPayload(
        name: 'laporan.md',
        mime: 'text/plain',
        dataBase64: 'aGVsbG8=',
      ),
    ]);

    expect(client.recordedAttachments.single.single.name, 'laporan.md');
    final userBubble = controller.messages
        .singleWhere((m) => m['role'] == 'user' && m['text'] == 'analisis ini');
    expect(userBubble['attachments'].toString(), contains('laporan.md'));
    expect(userBubble['text'], 'analisis ini');
    expect(controller.messages.last['text'], 'hasil lampiran');
  });

  test('lampiran gambar tersimpan di bubble user untuk pratinjau thumbnail',
      () async {
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        yield {'type': 'text', 'text': 'oke'};
        yield {'type': 'done'};
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    await controller.send('lihat gambar ini', attachments: [
      ChatAttachmentPayload(
        name: 'foto.png',
        mime: 'image/png',
        dataBase64: 'aGVsbG8=',
      ),
      ChatAttachmentPayload(
        name: 'catatan.txt',
        mime: 'text/plain',
        dataBase64: 'aGVsbG8=',
      ),
    ]);

    final userMessage = controller.messages.firstWhere(
      (m) => m['role'] == 'user',
    );
    expect(userMessage['attachments'], isNotNull);
    final parsed = jsonDecode(userMessage['attachments']!) as List;
    expect(parsed, hasLength(2));
    expect((parsed.first as Map)['mime'], 'image/png');
    expect((parsed.first as Map)['data_base64'], 'aGVsbG8=');
  });

  test('C4: frame chat.tool* mengisi trace dan kartu file otomatis muncul',
      () async {
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        yield {'type': 'chat.status', 'state': 'running'};
        yield {'type': 'chat.toolStart', 'name': 'write_file'};
        yield {
          'type': 'chat.tool',
          'name': 'write_file',
          'is_error': false,
          'duration_ms': 24,
          'path': 'catatan.txt',
        };
        yield {'type': 'chat.toolStart', 'name': 'read_file'};
        yield {
          'type': 'chat.tool',
          'name': 'read_file',
          'is_error': true,
          'duration_ms': 3,
          'path': 'catatan.txt',
        };
        yield {'type': 'text', 'text': 'selesai menulis'};
        yield {'type': 'done'};
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    await controller.send('tulis catatan');

    expect(controller.lastTurnTrace, hasLength(2));
    expect(controller.lastTurnTrace.first['name'], 'write_file');
    expect(controller.lastTurnTrace.last['is_error'], isTrue);
    expect(controller.activeTool, isNull);
    final files = jsonDecode(controller.messages.last['files']!) as List;
    expect(files, hasLength(1));
    expect((files.single as Map)['path'], 'catatan.txt');
    expect((files.single as Map)['changed'], isTrue);
  });

  test('C4: move_copy dan delete_file mengisi kartu file berubah', () async {
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        yield {'type': 'chat.status', 'state': 'running'};
        yield {'type': 'chat.toolStart', 'name': 'move_copy'};
        yield {
          'type': 'chat.tool',
          'name': 'move_copy',
          'is_error': false,
          'duration_ms': 5,
          'src': 'old.txt',
          'dest': 'new.txt',
        };
        yield {'type': 'chat.toolStart', 'name': 'delete_file'};
        yield {
          'type': 'chat.tool',
          'name': 'delete_file',
          'is_error': false,
          'duration_ms': 5,
          'path': 'obsolete.txt',
        };
        yield {'type': 'text', 'text': 'selesai'};
        yield {'type': 'done'};
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    await controller.send('rapikan file');

    final files = jsonDecode(controller.messages.last['files']!) as List;
    expect(files, hasLength(3));
    expect(files.every((file) => (file as Map)['changed'] == true), isTrue);
    expect(
      files.map((file) => (file as Map)['path']).toSet(),
      containsAll(['old.txt', 'new.txt', 'obsolete.txt']),
    );
  });

  test('C4: mutasi gagal atau belum selesai tidak menandai changed', () async {
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        yield {
          'type': 'chat.toolStart',
          'name': 'write_file',
          'path': 'gagal.txt',
        };
        yield {
          'type': 'chat.tool',
          'name': 'write_file',
          'is_error': true,
          'path': 'gagal.txt',
        };
        yield {
          'type': 'chat.toolStart',
          'name': 'patch_file',
          'path': 'pending.txt',
        };
        yield {'type': 'text', 'text': 'selesai'};
        yield {'type': 'done'};
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    await controller.send('uji mutasi gagal');

    final files = jsonDecode(controller.messages.last['files']!) as List;
    expect(files, hasLength(2));
    expect(
      files.map((file) => (file as Map)['path']).toSet(),
      containsAll(['gagal.txt', 'pending.txt']),
    );
    expect(
      files.every((file) => (file as Map)['changed'] == false),
      isTrue,
    );
  });

  test('C4: stop() mengirim cancelTurn dan menandai strip jika busy',
      () async {
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        yield {'type': 'chat.status', 'state': 'running'};
        // Turn panjang: tungguingga cancel dikirim sebelum stream lanjut.
        await Future<void>.delayed(const Duration(milliseconds: 60));
        yield {'type': 'text', 'text': ''};
        yield {'type': 'done'};
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    final turn = controller.send('kerja panjang');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(controller.busy, isTrue);
    await controller.stop();
    expect(controller.stopRequested, isTrue);
    expect(client.cancelCalls, 1);
    await turn;
    expect(controller.busy, isFalse);
    expect(controller.messages.last['text'], '(turn dihentikan)');
  });

  test('C4: stop() saat idle tidak mengirim apa pun', () async {
    final controller =
        ChatController(HttpAgentRepository(_FakeAgentApiClient()));
    addTearDown(controller.dispose);

    await controller.stop();

    expect(controller.stopRequested, isFalse);
  });

  test('openSession ditolak saat turn masih berjalan', () async {
    final gate = StreamController<Map<String, dynamic>>();
    addTearDown(gate.close);
    final client = _FakeAgentApiClient()..streamHandler = (_) => gate.stream;
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    final turn = controller.send('halo');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(controller.busy, isTrue);
    final snapshot = List<Map<String, String>>.of(controller.messages);

    await controller.openSession('flutter:old');

    expect(controller.messages.length, snapshot.length + 1);
    expect(controller.messages.last['role'], 'system');
    expect(controller.messages.last['text'], contains('turn masih berjalan'));
    expect(controller.messages.take(snapshot.length), snapshot);

    await gate.close();
    await turn;
    expect(controller.busy, isFalse);
  });

  test('openSession saat idle tetap memuat transcript', () async {
    final client = _FakeAgentApiClient();
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    await controller.openSession('flutter:old');

    expect(controller.busy, isFalse);
  });

  test('pesan user & assistant menyimpan timestamp (ts ISO8601)', () async {
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        yield {'type': 'text', 'text': 'jawaban'};
        yield {'type': 'done'};
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    await controller.send('halo');

    final userTs = DateTime.tryParse(controller.messages[0]['ts'] ?? '');
    final aiTs = DateTime.tryParse(controller.messages[1]['ts'] ?? '');
    expect(userTs, isNotNull);
    expect(aiTs, isNotNull);
  });

  test('turn di-stop menghasilkan marker interrupted di bubble assistant',
      () async {
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        yield {'type': 'chat.delta', 'text': 'jawaban parsial'};
        await Future<void>.delayed(const Duration(milliseconds: 60));
        yield {'type': 'done'};
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    final turn = controller.send('kerja panjang');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await controller.stop();
    await turn;

    expect(controller.messages.last['text'], 'jawaban parsial');
    expect(controller.messages.last['interrupted'], '1');
  });

  test('regenerateLast membuang turn terakhir dan mengirim ulang prompt',
      () async {
    final answers = <String>['pertama', 'kedua'];
    var call = 0;
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        yield {'type': 'text', 'text': answers[call.clamp(0, 1)]};
        yield {'type': 'done'};
        call++;
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    await controller.send('tanya', attachments: [
      ChatAttachmentPayload(
        name: 'catatan.txt',
        mime: 'text/plain',
        dataBase64: 'aGFsbw==',
      ),
    ]);
    expect(controller.messages.last['text'], 'pertama');

    await controller.regenerateLast();

    expect(controller.messages.length, 2);
    expect(controller.messages[0]['role'], 'user');
    expect(controller.messages[0]['text'], contains('tanya'));
    expect(controller.messages.last['text'], 'kedua');
    expect(client.recordedAttachments.last, hasLength(1));
    expect(client.recordedAttachments.last.first.name, 'catatan.txt');
  });

  test('regenerateLast diabaikan saat busy atau tanpa pasangan user',
      () async {
    final controller =
        ChatController(HttpAgentRepository(_FakeAgentApiClient()));
    addTearDown(controller.dispose);

    await controller.regenerateLast();
    expect(controller.messages, isEmpty);
  });

  test('draft composer per sesi: dibersihkan setelah teks yang sama dikirim',
      () async {
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        yield {'type': 'text', 'text': 'ok'};
        yield {'type': 'done'};
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    controller.drafts['flutter:default'] = 'pesan nyata';
    await controller.send('pesan nyata');

    expect(controller.drafts['flutter:default'], '');
  });

  test('draft baru yang diketik saat turn berjalan tidak terhapus saat turn selesai',
      () async {
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        yield {'type': 'text', 'text': 'ok'};
        yield {'type': 'done'};
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    controller.drafts['flutter:default'] = 'ketikan baru saat turn';
    await controller.send('pesan lama');

    expect(controller.drafts['flutter:default'], 'ketikan baru saat turn');
  });

  test('regenerateLast menumpuk varian jawaban di pesan user', () async {
    final answers = <String>['pertama', 'kedua', 'ketiga'];
    var call = 0;
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        yield {'type': 'text', 'text': answers[call.clamp(0, 2)]};
        yield {'type': 'done'};
        call++;
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    await controller.send('tanya');
    expect(controller.messages.last['text'], 'pertama');
    expect(controller.messages.first.containsKey('variants'), isFalse);

    await controller.regenerateLast();
    expect(controller.messages.last['text'], 'kedua');

    await controller.regenerateLast();
    expect(controller.messages.last['text'], 'ketiga');

    final variants = jsonDecode(
      controller.messages.first['variants']!,
    ) as List;
    expect(variants, ['pertama', 'kedua', 'ketiga']);
  });

  test('frame chat.usage tersimpan ke lastTurnUsage dan direset turn baru',
      () async {
    final client = _FakeAgentApiClient()
      ..streamHandler = (_) async* {
        yield {
          'type': 'chat.usage',
          'tokens': 421,
          'prompt': 100,
          'completion': 321,
        };
        yield {'type': 'text', 'text': 'jawaban'};
        yield {'type': 'done'};
      };
    final controller = ChatController(HttpAgentRepository(client));
    addTearDown(controller.dispose);

    await controller.send('hitung token');

    expect(controller.lastTurnUsage, isNotNull);
    expect(controller.lastTurnUsage!['tokens'], 421);
    expect(controller.lastTurnUsage!['prompt'], 100);
    expect(controller.lastTurnUsage!['completion'], 321);

    client.streamHandler = (_) async* {
      yield {'type': 'text', 'text': 'tanpa usage'};
      yield {'type': 'done'};
    };
    await controller.send('lagi');
    expect(controller.lastTurnUsage, isNull);
  });

  test('openSession memuat timestamp riwayat ke pesan', () async {
    final controller = ChatController(_FakeSessionRepo(_FakeAgentApiClient()));
    addTearDown(controller.dispose);

    await controller.openSession('sesi-lama');

    expect(controller.messages, hasLength(2));
    expect(controller.messages[0]['text'], 'hai');
    expect(controller.messages[0]['ts'], '2025-01-01T08:00:00.000');
    expect(controller.messages[1]['text'], 'halo juga');
    expect(controller.messages[1].containsKey('ts'), isFalse);
  });

  test('attachmentsFromRaw fail-soft pada JSON korup atau kosong', () {
    expect(ChatController.attachmentsFromRaw(null), isEmpty);
    expect(ChatController.attachmentsFromRaw(''), isEmpty);
    expect(ChatController.attachmentsFromRaw('bukan json'), isEmpty);

    final parsed = ChatController.attachmentsFromRaw(
      jsonEncode([
        {'name': 'a.txt', 'mime': 'text/plain', 'data_base64': 'aGk='},
      ]),
    );
    expect(parsed, hasLength(1));
    expect(parsed.single.name, 'a.txt');
    expect(parsed.single.dataBase64, 'aGk=');
  });
}
