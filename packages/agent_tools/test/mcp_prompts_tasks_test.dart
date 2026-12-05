import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// Fase 55 — ekstensi Tasks & Prompts sisi client (`StdioMcpClient`):
/// `prompts/list`, `prompts/get`, `tools/call` mode task, `tasks/get`.
/// Fixture proses lokal (tanpa jaringan); pola sama dengan mcp_roots_test.
void main() {
  final serverPath = [
    'tools/mock_mcp_server/server.py',
    '../../tools/mock_mcp_server/server.py',
    '../../../tools/mock_mcp_server/server.py',
  ].firstWhere((p) => File(p).existsSync(), orElse: () => '');

  Future<(StdioMcpClient, String)> startClient() async {
    if (serverPath.isEmpty) return throw StateError('fixture tidak ada');
    final c = StdioMcpClient(
      command: 'python3',
      args: [serverPath],
      allowUnsandboxedForTesting: true,
    );
    await c.start();
    c.allowedTools = {'echo', 'now'};
    return (c, serverPath);
  }

  test('prompts/list mengembalikan entri tervalidasi', () async {
    if (serverPath.isEmpty) return;
    final (c, _) = await startClient();
    try {
      final prompts = await c.listPrompts();
      expect(prompts, hasLength(2));
      expect(prompts[0].name, 'greet');
      expect(prompts[0].description, 'Sapa user');
      expect(prompts[0].arguments, hasLength(1));
      expect(prompts[0].arguments.first['name'], 'who');
      expect(prompts[1].name, 'plain');
      expect(prompts[1].arguments, isEmpty);
    } finally {
      await c.close();
    }
  });

  test('prompts/get mengembalikan pesan role + teks', () async {
    if (serverPath.isEmpty) return;
    final (c, _) = await startClient();
    try {
      final res = await c.getPrompt('greet', arguments: {'who': 'Tiko'});
      expect(res.description, 'Sapa user');
      expect(res.messages, hasLength(1));
      expect(res.messages.first.role, 'user');
      expect(res.messages.first.text, 'Halo Tiko');

      final plain = await c.getPrompt('plain');
      expect(plain.description, isEmpty);
      expect(plain.messages.first.role, 'assistant');
      expect(plain.messages.first.text, 'Halo juga');
    } finally {
      await c.close();
    }
  });

  test('getPrompt fail-closed pada nama prompt tidak dikenal', () async {
    if (serverPath.isEmpty) return;
    final (c, _) = await startClient();
    try {
      await expectLater(c.getPrompt('tidak_ada'), throwsA(anything));
    } finally {
      await c.close();
    }
  });

  test('callToolAsTask mengekstrak taskId dari respons task', () async {
    if (serverPath.isEmpty) return;
    final (c, _) = await startClient();
    try {
      final call = await c.callToolAsTask('echo', {'text': 'hai'});
      expect(call.taskId, 'task-123');
      expect(call.result.text, contains('queued'));
    } finally {
      await c.close();
    }
  });

  test('callToolAsTask tanpa taskId (selesai sinkron) → taskId null',
      () async {
    if (serverPath.isEmpty) return;
    final (c, _) = await startClient();
    try {
      final call = await c.callToolAsTask('now', {});
      expect(call.taskId, isNull);
      expect(call.result.text, contains('done'));
      expect(call.result.structured, isNotNull);
    } finally {
      await c.close();
    }
  });

  test('callToolAsTask fail-closed untuk tool di luar allowlist', () async {
    if (serverPath.isEmpty) return;
    final (c, _) = await startClient();
    try {
      await expectLater(
        c.callToolAsTask('roots_probe', {}),
        throwsA(isA<StateError>()),
      );
    } finally {
      await c.close();
    }
  });

  test('getTask mengembalikan status task', () async {
    if (serverPath.isEmpty) return;
    final (c, _) = await startClient();
    try {
      final status = await c.getTask('task-123');
      expect(status['taskId'], 'task-123');
      expect(status['status'], 'completed');
    } finally {
      await c.close();
    }
  });
}
