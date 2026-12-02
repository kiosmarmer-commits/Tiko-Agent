import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

/// Traceverse OTel tool (plugin Hermes-parity): exporter OTLP/HTTP JSON.
///
/// Span dicatat di buffer in-memory lalu diekspor ke collector OTLP di
/// [endpoint] (env `TIKO_OTLP_ENDPOINT`, default `http://127.0.0.1:4318`)
/// via POST `{endpoint}/v1/traces` dengan payload `resourceSpans`
/// (OTLP/HTTP JSON Protobuf-style). Actions: `record` (tambah span),
/// `export` (kirim buffer), `status` (jumlah buffer + endpoint).
class TraceverseOtelTool implements Tool {
  TraceverseOtelTool({
    String? endpoint,
    this.httpClient,
    this.timeout = const Duration(seconds: 30),
    this.maxBufferedSpans = 512,
  }) : endpoint = endpoint ??
            Platform.environment['TIKO_OTLP_ENDPOINT'] ??
            'http://127.0.0.1:4318';

  final String endpoint;
  final http.Client? httpClient;
  final Duration timeout;
  final int maxBufferedSpans;

  final List<Map<String, dynamic>> _spans = [];

  String get name => 'traceverse_otel';

  String get description =>
      'OTLP/HTTP JSON trace exporter: record spans in a buffer and export '
      'them to any OTLP-compatible collector (e.g. Traceverse).';

  @override
  ToolSpec get spec => ToolSpec(
        name: name,
        description: description,
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': ['record', 'export', 'status'],
            },
            'name': {
              'type': 'string',
              'description': 'Nama span (untuk action record)',
            },
            'attributes': {
              'type': 'object',
              'description': 'Atribut span (untuk action record)',
            },
            'duration_ms': {
              'type': 'integer',
              'description': 'Durasi span (untuk action record)',
            },
            'status': {
              'type': 'string',
              'description': 'Status span: ok | error (untuk action record)',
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

  /// Payload OTLP/HTTP JSON: resourceSpans -> scopeSpans -> spans.
  Map<String, dynamic> _otlpPayload(List<Map<String, dynamic>> spans) {
    return {
      'resourceSpans': [
        {
          'resource': {
            'attributes': [
              {
                'key': 'service.name',
                'value': {'stringValue': 'tiko-agent'},
              },
            ],
          },
          'scopeSpans': [
            {
              'scope': {'name': 'tiko.agent_tools.traceverse'},
              'spans': spans,
            },
          ],
        },
      ],
    };
  }

  Map<String, dynamic> _recordToOtlpSpan(Map<String, dynamic> span) {
    final attrs = span['attributes'] as Map<String, dynamic>? ?? {};
    return {
      'traceId': span['traceId'],
      'spanId': span['spanId'],
      'name': span['name'],
      'kind': 'SPAN_KIND_INTERNAL',
      'startTimeUnixNano': span['startTimeUnixNano'],
      'endTimeUnixNano': span['endTimeUnixNano'],
      'attributes': [
        for (final e in attrs.entries)
          {
            'key': e.key,
            'value': {'stringValue': '${e.value}'},
          },
      ],
      'status': {
        'code': span['status'] == 'error' ? 'STATUS_CODE_ERROR' : 'STATUS_CODE_OK',
      },
    };
  }

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = args['action'] as String?;
    switch (action) {
      case 'record':
        final spanName = args['name'] as String?;
        if (spanName == null || spanName.isEmpty) {
          return _err('name is required untuk action record');
        }
        if (_spans.length >= maxBufferedSpans) {
          return _err('Buffer penuh ($maxBufferedSpans span); export dulu');
        }
        final now = DateTime.now().toUtc().microsecondsSinceEpoch * 1000;
        final durationMs = args['duration_ms'] as int? ?? 0;
        final span = <String, dynamic>{
          'traceId': (now & 0xFFFFFFFFFFFFFFFF).toRadixString(16)
              .padLeft(16, '0'),
          'spanId': (now & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0'),
          'name': spanName,
          'startTimeUnixNano': '$now',
          'endTimeUnixNano': '${now + durationMs * 1000000}',
          'status': args['status'] as String? ?? 'ok',
          if (args['attributes'] is Map<String, dynamic>)
            'attributes': args['attributes'] as Map<String, dynamic>,
        };
        _spans.add(span);
        return ToolResult(
          callId: '',
          content: jsonEncode({
            'recorded': true,
            'buffered': _spans.length,
          }),
          isError: false,
        );
      case 'status':
        return ToolResult(
          callId: '',
          content: jsonEncode({
            'endpoint': endpoint,
            'buffered': _spans.length,
            'max_buffered': maxBufferedSpans,
          }),
          isError: false,
        );
      case 'export':
        if (_spans.isEmpty) {
          return ToolResult(
            callId: '',
            content: jsonEncode({'exported': 0, 'message': 'buffer kosong'}),
            isError: false,
          );
        }
        final client = httpClient ?? http.Client();
        try {
          final payload = _otlpPayload(
              _spans.map(_recordToOtlpSpan).toList());
          final res = await client
              .post(
                Uri.parse('$endpoint/v1/traces'),
                headers: {
                  'Content-Type': 'application/json',
                },
                body: jsonEncode(payload),
              )
              .timeout(timeout);
          if (res.statusCode >= 400) {
            return _err('OTLP export failed: HTTP ${res.statusCode}');
          }
          final exported = _spans.length;
          _spans.clear();
          return ToolResult(
            callId: '',
            content: jsonEncode({
              'exported': exported,
              'endpoint': endpoint,
            }),
            isError: false,
          );
        } catch (e) {
          return _err('OTLP export error: $e');
        } finally {
          if (httpClient == null) client.close();
        }
      default:
        return _err('Unknown action: $action');
    }
  }
}
