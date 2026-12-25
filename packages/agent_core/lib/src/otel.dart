import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// OpenTelemetry-compatible trace export (P2): turns agent turns into OTLP
/// JSON spans over HTTP, with privacy-by-default.
///
/// - Opt-in: the exporter is a no-op unless an endpoint is configured
///   (`OTEL_EXPORTER_OTLP_ENDPOINT` at the host, or an explicit value).
/// - Privacy-by-default: prompt/answer content is never exported. Only
///   allow-listed attributes (durations, token counts, status, tool names)
///   leave the process.
/// - Best-effort: export failures are swallowed (a down collector must never
///   break the agent turn). Batched with a simple flush-on-size policy.

/// One finished span ready for export.
class OtelSpan {
  OtelSpan({
    required this.traceId,
    required this.spanId,
    required this.parentSpanId,
    required this.name,
    required this.startEpochMs,
    required this.endEpochMs,
    this.attributes = const {},
    this.statusError = false,
  });

  /// 32 hex chars (16 bytes), per W3C trace-id.
  final String traceId;

  /// 16 hex chars (8 bytes), per W3C span-id.
  final String spanId;
  final String parentSpanId;
  final String name;
  final int startEpochMs;
  final int endEpochMs;

  /// Allow-listed, non-sensitive attributes only.
  final Map<String, Object?> attributes;
  final bool statusError;

  Map<String, dynamic> toOtlpJson() => {
        'traceId': traceId,
        'spanId': spanId,
        'parentSpanId': parentSpanId,
        'name': name,
        'kind': 'SPAN_KIND_INTERNAL',
        'startTimeUnixNano': '${startEpochMs * 1000000}',
        'endTimeUnixNano': '${endEpochMs * 1000000}',
        'attributes': [
          for (final e in attributes.entries)
            {
              'key': e.key,
              'value': _attrValue(e.value),
            },
        ],
        'status': {
          'code': statusError ? 'STATUS_CODE_ERROR' : 'STATUS_CODE_OK',
        },
      };

  static Map<String, dynamic> _attrValue(Object? v) => switch (v) {
        final int i => {'intValue': '$i'},
        final double d => {'doubleValue': d},
        final bool b => {'boolValue': b},
        _ => {'stringValue': v?.toString() ?? ''},
      };
}

/// Attribute keys that may leave the process. Everything else recorded on a
/// span is dropped before export (privacy-by-default).
///
/// Selain key `tiko.*` historis, key `gen_ai.*` (OpenTelemetry GenAI
/// semantic conventions) juga diizinkan agar trace Tiko dapat dibaca
/// langsung oleh backend observability yang mendukung konvensi tersebut
/// (span `invoke_agent`/`execute_tool`, usage token, nama tool).
const otelAllowedAttributeKeys = {
  'tiko.session_id',
  'tiko.channel',
  'tiko.provider',
  'tiko.model',
  'tiko.tokens_used',
  'tiko.tool_call_count',
  'tiko.success',
  'tiko.duration_ms',
  'tiko.tool_name',
  'tiko.tool_error',
  'gen_ai.system',
  'gen_ai.operation.name',
  'gen_ai.agent.name',
  'gen_ai.conversation.id',
  'gen_ai.request.model',
  'gen_ai.response.model',
  'gen_ai.usage.input_tokens',
  'gen_ai.usage.output_tokens',
  'gen_ai.usage.total_tokens',
  'gen_ai.tool.name',
  'gen_ai.tool.call.error',
  'gen_ai.tool.call.duration_ms',
};

/// Filters span attributes down to the allow-list.
Map<String, Object?> otelFilterAttributes(Map<String, Object?> attributes) => {
      for (final e in attributes.entries)
        if (otelAllowedAttributeKeys.contains(e.key)) e.key: e.value,
    };

/// Posts OTLP/JSON trace batches to an OTLP/HTTP endpoint.
class OtlpHttpTraceExporter {
  OtlpHttpTraceExporter({
    required this.endpoint,
    this.serviceName = 'tiko-agent',
    this.batchSize = 32,
    this.maxAttempts = 3,
    this.retryBackoff = const Duration(milliseconds: 100),
    this.maxPending = 256,
    this.requestTimeout = const Duration(seconds: 10),
    Map<String, String>? headers,
  }) : assert(batchSize > 0),
       assert(maxAttempts > 0),
       assert(maxPending > 0),
       assert(requestTimeout > Duration.zero),
       _headers = headers ?? const {};

  /// OTLP/HTTP endpoint, e.g. `http://127.0.0.1:4318/v1/traces`.
  final String endpoint;
  final String serviceName;
  final int batchSize;
  final int maxAttempts;
  final Duration retryBackoff;
  final int maxPending;

  /// Total wall-clock cap for POST setup, response headers and body drain.
  /// A collector that sends headers but never closes its body must not hang
  /// telemetry flush or process shutdown.
  final Duration requestTimeout;
  final Map<String, String> _headers;

  final List<OtelSpan> _pending = [];
  HttpClient? _client;
  Future<void> _flushTail = Future<void>.value();
  bool _closed = false;
  int _droppedSpans = 0;
  int _exportAttempts = 0;
  int _exportFailures = 0;

  int get pendingSpans => _pending.length;
  int get droppedSpans => _droppedSpans;
  int get exportAttempts => _exportAttempts;
  int get exportFailures => _exportFailures;
  Map<String, int> get stats => {
    'pending_spans': pendingSpans,
    'dropped_spans': droppedSpans,
    'export_attempts': exportAttempts,
    'export_failures': exportFailures,
  };

  /// Buffers a span; flushes when the batch is full. Never throws.
  Future<void> export(OtelSpan span) async {
    if (_closed) return;
    _pending.add(span);
    if (_pending.length > maxPending) {
      final overflow = _pending.length - maxPending;
      _pending.removeRange(0, overflow);
      _droppedSpans += overflow;
    }
    if (_pending.length >= batchSize) {
      await flush();
    }
  }

  /// Sends all pending spans. Failures are retained for bounded retry.
  Future<void> flush() async {
    final batch = List<OtelSpan>.of(_pending);
    if (batch.isNotEmpty) {
      _pending.removeRange(0, batch.length);
    }
    final previous = _flushTail;
    final done = Completer<void>();
    _flushTail = done.future;
    await previous;
    try {
      if (batch.isNotEmpty) await _flushBatch(batch);
    } finally {
      done.complete();
    }
  }

  Future<void> _flushBatch(List<OtelSpan> batch) async {
    var delivered = false;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      _exportAttempts++;
      try {
        await _post(batch);
        delivered = true;
        break;
      } catch (_) {
        _exportFailures++;
        if (attempt < maxAttempts && retryBackoff > Duration.zero) {
          await Future<void>.delayed(retryBackoff * attempt);
        }
      }
    }
    if (delivered) return;
    final available = maxPending - _pending.length;
    if (available <= 0) {
      _droppedSpans += batch.length;
      return;
    }
    final retained = batch.take(available).toList();
    _pending.insertAll(0, retained);
    _droppedSpans += batch.length - retained.length;
  }

  Future<void> _post(List<OtelSpan> batch) async {
    final client = _client ??= HttpClient()
      ..connectionTimeout = const Duration(seconds: 5);
    final watch = Stopwatch()..start();
    final request = await client
        .postUrl(Uri.parse(endpoint))
        .timeout(requestTimeout);
    request.headers.contentType = ContentType('application', 'json');
    _headers.forEach(request.headers.set);
    request.write(
      jsonEncode({
        'resourceSpans': [
          {
            'resource': {
              'attributes': [
                {
                  'key': 'service.name',
                  'value': {'stringValue': serviceName},
                },
              ],
            },
            'scopeSpans': [
              {
                'scope': {'name': 'tiko.agent'},
                'spans': [for (final s in batch) s.toOtlpJson()],
              },
            ],
          },
        ],
      }),
    );
    try {
      final remaining = requestTimeout - watch.elapsed;
      if (remaining <= Duration.zero) {
        throw TimeoutException('OTLP request timed out before response headers');
      }
      final response = await request.close().timeout(remaining);
      final bodyTimeout = requestTimeout - watch.elapsed;
      if (bodyTimeout <= Duration.zero) {
        throw TimeoutException('OTLP response body timed out');
      }
      await _drainResponse(response, bodyTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('OTLP collector returned ${response.statusCode}');
      }
    } on TimeoutException {
      request.abort();
      rethrow;
    }
  }

  /// Drain the collector response under one wall-clock deadline. Waiting only
  /// for request.close() is insufficient: it completes after headers arrive,
  /// while a collector can keep the response body open forever.
  Future<void> _drainResponse(
    HttpClientResponse response,
    Duration timeout,
  ) async {
    final iterator = StreamIterator<List<int>>(response);
    final watch = Stopwatch()..start();
    try {
      while (true) {
        final remaining = timeout - watch.elapsed;
        if (remaining <= Duration.zero) {
          throw TimeoutException('OTLP response body timed out');
        }
        if (!await iterator.moveNext().timeout(remaining)) break;
      }
    } finally {
      // In particular, detach from a response that has stopped sending data.
      await iterator.cancel();
    }
  }

  Future<void> close() async {
    _closed = true;
    await flush();
    _client?.close(force: true);
    _client = null;
  }
}

/// Records agent-turn spans and forwards them to an optional exporter.
/// With a null exporter everything is a cheap no-op.
class SpanRecorder {
  SpanRecorder({OtlpHttpTraceExporter? exporter}) : _exporter = exporter;

  final OtlpHttpTraceExporter? _exporter;
  final Set<Future<void>> _inFlight = {};

  bool get isEnabled => _exporter != null;
  Map<String, int> get stats => _exporter?.stats ?? const <String, int>{};

  /// Records one agent turn as a span. [attributes] are filtered through the
  /// privacy allow-list before export.
  ///
  /// Nama span default mengikuti OTel GenAI semconv (`invoke_agent`);
  /// pemanggil lama yang tidak mengoper [spanName] otomatis memakai nama
  /// tersebut. Key `tiko.*` tetap diekspor untuk kompatibilitas.
  ///
  /// Return: spanId span turn ini (string kosong bila exporter tidak aktif)
  /// — dipakai sebagai `parentSpanId` span `execute_tool` agar tool call
  /// bersarang di bawah span agent (hirarki trace OTel yang benar).
  String recordTurn({
    required String traceId,
    required Map<String, Object?> attributes,
    required int startEpochMs,
    required int endEpochMs,
    required bool success,
    String spanName = 'invoke_agent',
  }) {
    final exporter = _exporter;
    if (exporter == null) return '';
    final spanId = _randomHex(8);
    final span = OtelSpan(
      traceId: traceId,
      spanId: spanId,
      parentSpanId: '0' * 16,
      name: spanName,
      startEpochMs: startEpochMs,
      endEpochMs: endEpochMs,
      attributes: otelFilterAttributes(attributes),
      statusError: !success,
    );
    final future = exporter.export(span);
    _inFlight.add(future);
    unawaited(future.whenComplete(() => _inFlight.remove(future)));
    return spanId;
  }

  /// Records one tool call as an `execute_tool` span (OTel GenAI semconv).
  /// Dipanggil host per entri `toolCallTraces` hasil turn.
  ///
  /// [parentSpanId] = spanId span `invoke_agent` turn terkait (hasil
  /// [recordTurn]) — span tool menjadi anak span agent, bukan root.
  Future<void> recordToolCall({
    required String traceId,
    required String toolName,
    required bool isError,
    required int durationMs,
    required int startEpochMs,
    required int endEpochMs,
    String parentSpanId = '0000000000000000',
  }) async {
    final exporter = _exporter;
    if (exporter == null) return;
    final span = OtelSpan(
      traceId: traceId,
      spanId: _randomHex(8),
      parentSpanId: parentSpanId,
      name: 'execute_tool',
      startEpochMs: startEpochMs,
      endEpochMs: endEpochMs,
      attributes: otelFilterAttributes({
        'gen_ai.operation.name': 'execute_tool',
        'gen_ai.tool.name': toolName,
        'gen_ai.tool.call.error': isError,
        'gen_ai.tool.call.duration_ms': durationMs,
        'tiko.tool_name': toolName,
        'tiko.tool_error': isError,
        'tiko.duration_ms': durationMs,
      }),
      statusError: isError,
    );
    final future = exporter.export(span);
    _inFlight.add(future);
    unawaited(future.whenComplete(() => _inFlight.remove(future)));
  }

  Future<void> close() async {
    if (_inFlight.isNotEmpty) {
      await Future.wait(_inFlight).timeout(const Duration(seconds: 2), onTimeout: () => []);
    }
    await _exporter?.close();
  }
}

final _hexRandom = Random.secure();

String _randomHex(int bytes) => [
      for (var i = 0; i < bytes * 2; i++)
        '0123456789abcdef'[_hexRandom.nextInt(16)],
    ].join();
