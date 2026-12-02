import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

/// Alibaba Cloud SLS Web Tracking tool (plugin Hermes-parity).
///
/// Mengirim log event ke Simple Log Service via endpoint Web Tracking:
/// POST `https://{project}.{endpoint}/logstores/{logstore}/track` dengan
/// body JSON `{ "__logs__": [ {...}, ... ] }`. Konfigurasi dari env
/// `TIKO_ALIBABA_SLS_PROJECT`, `TIKO_ALIBABA_SLS_ENDPOINT`,
/// `TIKO_ALIBABA_SLS_LOGSTORE` — fail-closed bila belum lengkap.
/// Actions: `track` (buffer event), `flush` (kirim batch), `status`.
class AlibabaObservabilityTool implements Tool {
  AlibabaObservabilityTool({
    String? project,
    String? endpoint,
    String? logstore,
    this.httpClient,
    this.timeout = const Duration(seconds: 30),
    this.maxBufferedEvents = 256,
  })  : project = project ?? Platform.environment['TIKO_ALIBABA_SLS_PROJECT'],
        endpoint = endpoint ?? Platform.environment['TIKO_ALIBABA_SLS_ENDPOINT'],
        logstore =
            logstore ?? Platform.environment['TIKO_ALIBABA_SLS_LOGSTORE'];

  final String? project;
  final String? endpoint;
  final String? logstore;
  final http.Client? httpClient;
  final Duration timeout;
  final int maxBufferedEvents;

  final List<Map<String, dynamic>> _buffer = [];

  String get name => 'alibaba_observability';

  String get description =>
      'Alibaba Cloud SLS Web Tracking: buffer log events and flush them to '
      'a Simple Log Service logstore (PUT via Web Tracking endpoint).';

  @override
  ToolSpec get spec => ToolSpec(
        name: name,
        description: description,
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': ['track', 'flush', 'status'],
            },
            'event': {
              'type': 'object',
              'description': 'Field log event (untuk action track)',
            },
          },
          'required': ['action'],
        },
        risk: 'low',
      );

  ToolResult _err(String message) => ToolResult(
        callId: '',
        content: jsonEncode({'error': message}),
        isError: true,
      );

  bool get _configured =>
      (project ?? '').trim().isNotEmpty &&
      (endpoint ?? '').trim().isNotEmpty &&
      (logstore ?? '').trim().isNotEmpty;

  String get _trackUrl =>
      'https://${project!}.${endpoint!}/logstores/${logstore!}/track';

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = args['action'] as String?;
    switch (action) {
      case 'track':
        final event = args['event'] as Map<String, dynamic>?;
        if (event == null || event.isEmpty) {
          return _err('event is required untuk action track');
        }
        if (_buffer.length >= maxBufferedEvents) {
          return _err('Buffer penuh ($maxBufferedEvents); flush dulu');
        }
        final withTs = <String, dynamic>{
          ...event,
          '__time__':
              (DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000)
                  .toString(),
        };
        _buffer.add(withTs);
        return ToolResult(
          callId: '',
          content: jsonEncode({'tracked': true, 'buffered': _buffer.length}),
          isError: false,
        );
      case 'status':
        return ToolResult(
          callId: '',
          content: jsonEncode({
            'configured': _configured,
            'project': project,
            'endpoint': endpoint,
            'logstore': logstore,
            'buffered': _buffer.length,
          }),
          isError: false,
        );
      case 'flush':
        if (!_configured) {
          return _err(
              'Konfigurasi belum lengkap. Set TIKO_ALIBABA_SLS_PROJECT, '
              'TIKO_ALIBABA_SLS_ENDPOINT, TIKO_ALIBABA_SLS_LOGSTORE (fail-closed).');
        }
        if (_buffer.isEmpty) {
          return ToolResult(
            callId: '',
            content: jsonEncode({'flushed': 0, 'message': 'buffer kosong'}),
            isError: false,
          );
        }
        final client = httpClient ?? http.Client();
        try {
          final res = await client
              .post(
                Uri.parse(_trackUrl),
                headers: {
                  'Content-Type': 'application/json',
                  'x-log-apiversion': '0.6.0',
                  'x-log-bodyrawsize': '10000',
                },
                body: jsonEncode({'__logs__': _buffer}),
              )
              .timeout(timeout);
          if (res.statusCode >= 400) {
            return _err('SLS flush failed: HTTP ${res.statusCode}');
          }
          final flushed = _buffer.length;
          _buffer.clear();
          return ToolResult(
            callId: '',
            content: jsonEncode({
              'flushed': flushed,
              'endpoint': _trackUrl,
            }),
            isError: false,
          );
        } catch (e) {
          return _err('SLS flush error: $e');
        } finally {
          if (httpClient == null) client.close();
        }
      default:
        return _err('Unknown action: $action');
    }
  }
}
