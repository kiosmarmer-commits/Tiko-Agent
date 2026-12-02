import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

import 'cdp_browser.dart';

/// Lightpanda browser tool (plugin Hermes-parity).
///
/// Lightpanda adalah headless browser native-CDP (bukan Chromium): tool ini
/// menyambung ke endpoint CDP-nya lewat [CdpSession] dengan `wsEndpoint`
/// eksplisit sehingga tidak meluncurkan browser lokal. Endpoint diambil
/// dari param [wsEndpoint], env `TIKO_LIGHTPANDA_WS`, atau default
/// `ws://127.0.0.1:9222`. Fail-closed: bila endpoint tidak tersedia, open()
/// melempar dan dikembalikan sebagai [ToolResult] error.
class LightpandaBrowserTool implements Tool {
  LightpandaBrowserTool({
    String? wsEndpoint,
    this.timeout = const Duration(seconds: 30),
    this.maxResultBytes = 64 * 1024,
  }) : wsEndpoint = (wsEndpoint ??
            Platform.environment['TIKO_LIGHTPANDA_WS'] ??
            'ws://127.0.0.1:9222');

  final String wsEndpoint;
  final Duration timeout;
  final int maxResultBytes;

  CdpSession? _session;

  String get name => 'lightpanda_browser';

  String get description =>
      'Headless browser via Lightpanda (native CDP). '
      'Connects to a Lightpanda CDP endpoint instead of launching Chromium.';

  @override
  ToolSpec get spec => ToolSpec(
        name: name,
        description: description,
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': [
                'open',
                'navigate',
                'get_content',
                'evaluate',
                'screenshot',
                'close',
              ],
            },
            'url': {'type': 'string'},
            'expression': {'type': 'string'},
          },
          'required': ['action'],
        },
        risk: 'medium',
        timeoutSec: 60,
      );

  ToolResult _err(String message) => ToolResult(
        callId: '',
        content: jsonEncode({'error': message}),
        isError: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    try {
      final action = args['action'] as String?;
      switch (action) {
        case 'open':
          _session ??= CdpSession(
            timeout: timeout,
            maxResultBytes: maxResultBytes,
            wsEndpoint: wsEndpoint,
          );
          await _session!.open();
          return ToolResult(
            callId: '',
            content: jsonEncode({
              'status': 'opened',
              'endpoint': wsEndpoint,
              'session_id': _session!.sessionId,
            }),
            isError: false,
          );
        case 'close':
          if (_session != null) {
            await _session!.close();
            _session = null;
          }
          return ToolResult(
            callId: '',
            content: jsonEncode({'status': 'closed'}),
            isError: false,
          );
        case 'navigate':
          if (_session == null || !_session!.isOpen) {
            return _err('Session not opened. Call open first.');
          }
          final url = args['url'] as String?;
          if (url == null || url.isEmpty) return _err('url is required');
          await _session!.navigate(url);
          return ToolResult(
            callId: '',
            content: jsonEncode({'status': 'navigated', 'url': url}),
            isError: false,
          );
        case 'get_content':
          if (_session == null || !_session!.isOpen) {
            return _err('Session not opened. Call open first.');
          }
          final content = await _session!.getContent();
          return ToolResult(
            callId: '',
            content: jsonEncode({'content': content}),
            isError: false,
          );
        case 'evaluate':
          if (_session == null || !_session!.isOpen) {
            return _err('Session not opened. Call open first.');
          }
          final expression = args['expression'] as String?;
          if (expression == null || expression.isEmpty) {
            return _err('expression is required');
          }
          final result = await _session!.evaluate(expression);
          return ToolResult(
            callId: '',
            content: jsonEncode({'result': result}),
            isError: false,
          );
        case 'screenshot':
          if (_session == null || !_session!.isOpen) {
            return _err('Session not opened. Call open first.');
          }
          final screenshot = await _session!.screenshot();
          return ToolResult(
            callId: '',
            content: jsonEncode({'screenshot': screenshot}),
            isError: false,
          );
        default:
          return _err('Unknown action: $action');
      }
    } catch (e) {
      return ToolResult(
        callId: '',
        content: jsonEncode({'error': e.toString()}),
        isError: true,
      );
    }
  }
}
