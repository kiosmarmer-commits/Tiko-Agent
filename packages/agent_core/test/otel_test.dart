import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  test('response body yang tidak selesai dibatasi dan subscription dibatalkan',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final neverFinish = Completer<void>();
    var requests = 0;
    server.listen((req) async {
      requests++;
      await req.drain<void>();
      req.response.statusCode = 200;
      req.response.write('headers already sent; body remains open');
      await req.response.flush();
      await neverFinish.future;
    });
    addTearDown(() => server.close(force: true));

    final exporter = OtlpHttpTraceExporter(
      endpoint: 'http://127.0.0.1:${server.port}/v1/traces',
      batchSize: 1,
      maxAttempts: 1,
      retryBackoff: Duration.zero,
      requestTimeout: const Duration(milliseconds: 80),
    );

    await exporter.export(
      OtelSpan(
        traceId: 't',
        spanId: 'b' * 16,
        parentSpanId: '0' * 16,
        name: 'stalled_response',
        startEpochMs: 0,
        endEpochMs: 1,
      ),
    );
    expect(requests, 1);
    expect(exporter.exportFailures, 1);
    expect(exporter.pendingSpans, 1);

    // close() retries the retained batch once, but must remain bounded too.
    await exporter.close();
    expect(requests, 2);
    expect(exporter.exportFailures, 2);
  });


  test('otelFilterAttributes drops everything outside the allow-list', () {
    final filtered = otelFilterAttributes({
      'tiko.session_id': 's1',
      'tiko.tokens_used': 42,
      'tiko.success': true,
      'prompt.text': 'RAHASIA',
      'answer.text': 'JUGA RAHASIA',
      'tiko.tool_name': 'read_file',
    });
    expect(filtered.keys.toSet(), {'tiko.session_id', 'tiko.tokens_used', 'tiko.success', 'tiko.tool_name'});
    expect(jsonEncode(filtered), isNot(contains('RAHASIA')));
  });

  test('OtlpHttpTraceExporter posts OTLP JSON to the endpoint', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final bodies = <Map<String, dynamic>>[];
    server.listen(
      (req) async {
        final body = await utf8.decoder.bind(req).join();
        bodies.add(jsonDecode(body) as Map<String, dynamic>);
        req.response.statusCode = 200;
        await req.response.close();
      },
      onError: (Object _) {},
    );
    addTearDown(() => server.close(force: true));

    final exporter = OtlpHttpTraceExporter(
      endpoint: 'http://127.0.0.1:${server.port}/v1/traces',
      batchSize: 1,
    );
    final recorder = SpanRecorder(exporter: exporter);
    recorder.recordTurn(
      traceId: 'abc123',
      attributes: {
        'tiko.session_id': 's1',
        'tiko.tokens_used': 99,
        'prompt.text': 'JANGAN IKUT',
      },
      startEpochMs: 1700000000000,
      endEpochMs: 1700000001500,
      success: true,
    );
    await recorder.close();

    expect(bodies, hasLength(1));
    final resourceSpans = bodies.single['resourceSpans'] as List;
    final spans = ((resourceSpans.first as Map)['scopeSpans'] as List)
        .first['spans'] as List;
    final span = spans.first as Map;
    expect(span['traceId'], 'abc123');
    expect(span['name'], 'invoke_agent');
    final attrs = {
      for (final a in span['attributes'] as List) a['key']: a['value'],
    };
    expect(attrs['tiko.tokens_used'], {'intValue': '99'});
    expect(attrs.containsKey('prompt.text'), isFalse);
    expect(jsonEncode(bodies.single), isNot(contains('JANGAN IKUT')));
  });

  test('hirarki span: execute_tool menjadi anak invoke_agent', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final bodies = <Map<String, dynamic>>[];
    server.listen(
      (req) async {
        final body = await utf8.decoder.bind(req).join();
        bodies.add(jsonDecode(body) as Map<String, dynamic>);
        req.response.statusCode = 200;
        await req.response.close();
      },
      onError: (Object _) {},
    );
    addTearDown(() => server.close(force: true));

    final exporter = OtlpHttpTraceExporter(
      endpoint: 'http://127.0.0.1:${server.port}/v1/traces',
      batchSize: 1,
    );
    final recorder = SpanRecorder(exporter: exporter);
    final turnSpanId = recorder.recordTurn(
      traceId: 'trace-hirarki',
      attributes: {
        'tiko.session_id': 's1',
        'gen_ai.operation.name': 'invoke_agent',
        'gen_ai.agent.name': 'tiko-agent',
        'gen_ai.conversation.id': 's1',
      },
      startEpochMs: 1700000000000,
      endEpochMs: 1700000001500,
      success: true,
    );
    expect(turnSpanId, isNotEmpty);
    expect(turnSpanId.length, 16);
    await recorder.recordToolCall(
      traceId: 'trace-hirarki',
      toolName: 'read_file',
      isError: false,
      durationMs: 12,
      startEpochMs: 1700000001488,
      endEpochMs: 1700000001500,
      parentSpanId: turnSpanId,
    );
    await recorder.close();

    expect(bodies, hasLength(2));
    final spans = [
      for (final b in bodies)
        (((b['resourceSpans'] as List).first
            as Map)['scopeSpans'] as List).first['spans'].first as Map,
    ];
    final agentSpan = spans.singleWhere((s) => s['name'] == 'invoke_agent');
    final toolSpan = spans.singleWhere((s) => s['name'] == 'execute_tool');
    expect(toolSpan['parentSpanId'], agentSpan['spanId']);
    expect(toolSpan['traceId'], agentSpan['traceId']);
    final toolAttrs = {
      for (final a in toolSpan['attributes'] as List) a['key']: a['value'],
    };
    expect(toolAttrs['gen_ai.tool.name'], {'stringValue': 'read_file'});
    final agentAttrs = {
      for (final a in agentSpan['attributes'] as List) a['key']: a['value'],
    };
    expect(agentAttrs['gen_ai.conversation.id'], {'stringValue': 's1'});
  });

  test('recordTurn tanpa exporter mengembalikan spanId kosong', () {
    final recorder = SpanRecorder();
    expect(recorder.recordTurn(
      traceId: 't',
      attributes: const {},
      startEpochMs: 0,
      endEpochMs: 1,
      success: true,
    ), isEmpty);
  });

  test('SpanRecorder without an exporter is a no-op', () async {
    final recorder = SpanRecorder();
    expect(recorder.isEnabled, isFalse);
    recorder.recordTurn(
      traceId: 't',
      attributes: const {},
      startEpochMs: 0,
      endEpochMs: 1,
      success: true,
    );
    await recorder.close();
  });

  test('export failures never throw and never break the caller', () async {
    final exporter = OtlpHttpTraceExporter(
      endpoint: 'http://127.0.0.1:1/v1/traces',
      batchSize: 1,
      maxAttempts: 1,
      retryBackoff: Duration.zero,
    );
    await exporter.export(
      OtelSpan(
        traceId: 't',
        spanId: 'a' * 16,
        parentSpanId: '0' * 16,
        name: 'x',
        startEpochMs: 0,
        endEpochMs: 1,
      ),
    );
    expect(exporter.pendingSpans, 1);
    expect(exporter.exportFailures, 1);
    await exporter.close();
  });

  test(
    'HTTP errors are retried and recovered without losing the batch',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var requests = 0;
      server.listen((req) async {
        requests++;
        await req.drain<void>();
        req.response.statusCode = requests == 1 ? 500 : 200;
        await req.response.close();
      });
      addTearDown(() => server.close(force: true));
      final exporter = OtlpHttpTraceExporter(
        endpoint: 'http://127.0.0.1:${server.port}/v1/traces',
        batchSize: 1,
        maxAttempts: 2,
        retryBackoff: Duration.zero,
      );

      await exporter.export(
        OtelSpan(
          traceId: 't',
          spanId: 'a' * 16,
          parentSpanId: '0' * 16,
          name: 'x',
          startEpochMs: 0,
          endEpochMs: 1,
        ),
      );

      expect(requests, 2);
      expect(exporter.exportAttempts, 2);
      expect(exporter.exportFailures, 1);
      expect(exporter.pendingSpans, 0);
      expect(exporter.droppedSpans, 0);
      await exporter.close();
    },
  );
}
