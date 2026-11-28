import 'dart:async';
import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' as io;

import 'ssrf.dart';

/// Klien minimal protokol A2A (Agent-to-Agent): mendelegasikan satu task
/// ke agen eksternal yang kompatibel via JSON-RPC `message/send` di atas
/// HTTP. URL endpoint adalah endpoint yang dideklarasikan operator
/// (allowlist admin) — SSRF guard tetap berlaku untuk blok host privat.
///
/// Referensi: spesifikasi A2A (a2a-protocol.org).
class A2aSendTaskTool implements Tool {
  A2aSendTaskTool({SsrfGuard? ssrf, http.Client? client, String? agentId})
    : ssrf = ssrf ?? SsrfGuard(),
      client = client ?? io.IOClient(),
      agentId = agentId ?? 'tiko-agent';

  final SsrfGuard ssrf;
  final http.Client client;
  final String agentId;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'a2a_send_task',
    description: 'Kirim satu task ke agen eksternal yang kompatibel A2A '
        '(JSON-RPC message/send over HTTP). URL harus endpoint A2A yang '
        'diizinkan operator. Gunakan untuk interop antar-agen, bukan '
        'pengganti spawn_subagent (internal).',
    inputSchema: {
      'type': 'object',
      'properties': {
        'url': {
          'type': 'string',
          'description': 'URL endpoint A2A agen tujuan.',
        },
        'message': {
          'type': 'string',
          'description': 'Teks task untuk agen tujuan.',
        },
        'task_id': {
          'type': 'string',
          'description': 'Id task lanjutan (opsional).',
        },
        'timeout_sec': {
          'type': 'integer',
          'description': 'Timeout request 1-60 detik (default 30).',
        },
      },
      'required': ['url', 'message'],
    },
    risk: 'medium',
    timeoutSec: 60,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final url = (args['url'] as String?)?.trim() ?? '';
    final message = (args['message'] as String?)?.trim() ?? '';
    if (url.isEmpty || message.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'url dan message wajib',
        isError: true,
      );
    }
    if (message.length > 20000) {
      return const ToolResult(
        callId: '',
        content: 'message terlalu panjang (maks 20000 karakter)',
        isError: true,
      );
    }
    final taskId = (args['task_id'] as String?)?.trim() ?? '';
    final timeoutSec = (args['timeout_sec'] as num?)?.toInt() ?? 30;
    final timeout = Duration(
      seconds: timeoutSec < 1 ? 1 : (timeoutSec > 60 ? 60 : timeoutSec),
    );

    final ssrfError = await ssrf.checkUrl(url);
    if (ssrfError != null) {
      return ToolResult(callId: '', content: ssrfError, isError: true);
    }

    final messageId =
        'msg-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
    final body = jsonEncode({
      'jsonrpc': '2.0',
      'id': messageId,
      'method': 'message/send',
      'params': {
        'message': {
          'role': 'user',
          'kind': 'message',
          'messageId': messageId,
          if (taskId.isNotEmpty) 'taskId': taskId,
          'parts': [
            {'kind': 'text', 'text': message},
          ],
        },
        'metadata': {'agent': agentId},
      },
    });

    final request =
        http.Request('POST', Uri.parse(url))
          ..followRedirects = false
          ..maxRedirects = 0
          ..headers['content-type'] = 'application/json'
          ..headers['accept'] = 'application/json'
          ..body = body;

    http.Response response;
    try {
      response = await http.Response.fromStream(
        await client.send(request).timeout(timeout),
      );
    } on TimeoutException {
      return ToolResult(
        callId: '',
        content: 'timeout setelah ${timeout.inSeconds}s',
        isError: true,
      );
    } catch (e) {
      return ToolResult(callId: '', content: 'request gagal: $e', isError: true);
    }

    if (response.statusCode >= 300 && response.statusCode < 400) {
      return const ToolResult(
        callId: '',
        content: 'redirect ditolak (SSRF): endpoint harus merespons langsung',
        isError: true,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return ToolResult(
        callId: '',
        content: 'HTTP ${response.statusCode}: '
            '${_truncate(response.body)}',
        isError: true,
      );
    }

    Map<String, dynamic> decoded;
    try {
      decoded = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      return ToolResult(
        callId: '',
        content: 'respons bukan JSON valid: ${_truncate(response.body)}',
        isError: true,
      );
    }

    final error = decoded['error'];
    if (error is Map) {
      return ToolResult(
        callId: '',
        content: 'A2A error: ${jsonEncode(error)}',
        isError: true,
      );
    }

    final result = decoded['result'];
    final output = <String, dynamic>{
      'ok': true,
      if (result is Map) ..._summarizeResult(Map<String, dynamic>.from(result)),
    };
    return ToolResult(callId: '', content: jsonEncode(output));
  }

  Map<String, dynamic> _summarizeResult(Map<String, dynamic> result) {
    final task = result['task'];
    if (task is Map) {
      final t = Map<String, dynamic>.from(task);
      final status = t['status'];
      final state = status is Map
          ? (Map<String, dynamic>.from(status)['state'] as String?)
          : null;
      return {
        'task_id': t['id'],
        'state': state ?? t['state'],
        'context_id': t['contextId'] ?? t['context_id'],
      };
    }
    return {'raw_excerpt': _truncate(jsonEncode(result))};
  }

  String _truncate(String s, {int limit = 300}) {
    final oneLine = s.replaceAll('\n', ' ');
    if (oneLine.length <= limit) return oneLine;
    return '${oneLine.substring(0, limit - 3)}...';
  }
}
