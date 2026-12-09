import 'dart:async';
import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' as io;

import 'egress.dart';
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
        'push_url': {
          'type': 'string',
          'description':
              'Callback URL push notification (opsional): agen tujuan '
              'akan POST status/hasil task ke URL ini.',
        },
        'push_token': {
          'type': 'string',
          'description': 'Token bearer untuk callback push_url (opsional).',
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

    final egressSendErr = egressCheck(this, ctx, url);
    if (egressSendErr != null) {
      return ToolResult(callId: '', content: egressSendErr, isError: true);
    }
    final ssrfError = await ssrf.checkUrl(url);
    if (ssrfError != null) {
      return ToolResult(callId: '', content: ssrfError, isError: true);
    }

    final pushUrl = (args['push_url'] as String?)?.trim() ?? '';
    final pushToken = (args['push_token'] as String?)?.trim() ?? '';
    if (pushUrl.isNotEmpty) {
      final pushEgressErr = egressCheck(this, ctx, pushUrl);
      if (pushEgressErr != null) {
        return ToolResult(
          callId: '',
          content: 'push_url ditolak: $pushEgressErr',
          isError: true,
        );
      }
      final pushSsrfError = await ssrf.checkUrl(pushUrl);
      if (pushSsrfError != null) {
        return ToolResult(
          callId: '',
          content: 'push_url ditolak: $pushSsrfError',
          isError: true,
        );
      }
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
        if (pushUrl.isNotEmpty)
          'configuration': {
            'pushNotification': {
              'url': pushUrl,
              if (pushToken.isNotEmpty) 'token': pushToken,
            },
          },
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

/// `a2a_agent_card` — ambil dan validasi Agent Card A2A dari agen eksternal
/// (discovery v1.0: `GET {base}/.well-known/agent-card.json`). Read-only;
/// SSRF guard tetap berlaku. Bermanfaat sebelum `a2a_send_task`: operator
/// dan agent bisa memverifikasi endpoint, capabilities, dan mode I/O agen
/// tujuan terlebih dahulu.
class A2aAgentCardTool implements Tool {
  A2aAgentCardTool({SsrfGuard? ssrf, http.Client? client})
    : ssrf = ssrf ?? SsrfGuard(),
      client = client ?? io.IOClient();

  final SsrfGuard ssrf;
  final http.Client client;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'a2a_agent_card',
    description: 'Ambil Agent Card A2A v1.0 dari agen eksternal '
        '(GET {base}/.well-known/agent-card.json) — nama, deskripsi, '
        'capabilities, mode input/output. Read-only; pakai sebelum '
        'a2a_send_task untuk memverifikasi agen tujuan.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'url': {
          'type': 'string',
          'description': 'Base URL agen A2A (tanpa path well-known).',
        },
        'timeout_sec': {
          'type': 'integer',
          'description': 'Timeout request 1-30 detik (default 15).',
        },
      },
      'required': ['url'],
    },
    risk: 'medium',
    timeoutSec: 30,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final url = (args['url'] as String?)?.trim() ?? '';
    if (url.isEmpty) {
      return const ToolResult(callId: '', content: 'url wajib', isError: true);
    }
    if (!url.startsWith('https://') && !url.startsWith('http://')) {
      return const ToolResult(
        callId: '',
        content: 'url wajib http(s)',
        isError: true,
      );
    }
    final egressErr = egressCheck(this, ctx, url);
    if (egressErr != null) {
      return ToolResult(callId: '', content: egressErr, isError: true);
    }
    final timeoutSec = (args['timeout_sec'] as num?)?.toInt() ?? 15;
    final timeout = Duration(seconds: timeoutSec < 1 ? 1 : (timeoutSec > 30 ? 30 : timeoutSec));

    final base = url.endsWith('/') ? url.substring(0, url.length - 1) : url;
    final cardUrl = '$base/.well-known/agent-card.json';

    final ssrfError = await ssrf.checkUrl(cardUrl);
    if (ssrfError != null) {
      return ToolResult(callId: '', content: ssrfError, isError: true);
    }

    http.Response response;
    try {
      response = await client
          .get(Uri.parse(cardUrl), headers: {'accept': 'application/json'})
          .timeout(timeout);
    } on TimeoutException {
      return ToolResult(callId: '', content: 'timeout setelah ${timeout.inSeconds}s', isError: true);
    } catch (e) {
      return ToolResult(callId: '', content: 'request gagal: $e', isError: true);
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      return ToolResult(
        callId: '',
        content: 'HTTP ${response.statusCode} saat mengambil agent card',
        isError: true,
      );
    }

    Map<String, dynamic> card;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) throw const FormatException('bukan objek');
      card = decoded;
    } catch (_) {
      return const ToolResult(
        callId: '',
        content: 'agent card bukan JSON objek valid',
        isError: true,
      );
    }

    final name = card['name']?.toString() ?? '';
    final agentUrl = card['url']?.toString() ?? '';
    if (name.isEmpty || agentUrl.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'agent card tidak valid: field name/url wajib ada',
        isError: true,
      );
    }
    final capabilities = card['capabilities'];
    final summary = {
      'name': name,
      'description': card['description']?.toString() ?? '',
      'protocol_version': card['protocolVersion']?.toString() ?? '',
      'url': agentUrl,
      'streaming': capabilities is Map
          ? (Map<String, dynamic>.from(capabilities)['streaming'] == true)
          : false,
      'default_input_modes': card['defaultInputModes'] is List
          ? List<String>.from(card['defaultInputModes'] as List)
          : const <String>[],
      'default_output_modes': card['defaultOutputModes'] is List
          ? List<String>.from(card['defaultOutputModes'] as List)
          : const <String>[],
    };
    return ToolResult(callId: '', content: jsonEncode(summary));
  }
}
