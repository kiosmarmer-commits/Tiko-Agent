import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

const _validDef = '''
```json
{"name":"made_fizzbuzz","description":"Cetak fizzbuzz untuk angka input",
 "command":["cat"],
 "tests":[
   {"input":{"n":3},"expect_contains":"fizz"}
 ]}
```
''';

ToolMakerPipeline _pipeline({
  required List<Tool> registered,
  required String? Function(String prompt) reply,
  ToolForge? forge,
  void Function(String, Map<String, dynamic>)? emitEvent,
}) {
  final f = forge ??
      ToolForge(commandRunner: (parts) async {
        final json = parts.last;
        final n = (jsonDecode(json) as Map)['n'] as int;
        return ProcessResult(0, 0, n % 3 == 0 ? 'fizz' : 'ok', '');
      });
  return ToolMakerPipeline(
    forge: f,
    makerTurn: (prompt) async => reply(prompt),
    hasTool: (name) => registered.any((t) => t.spec.name == name),
    registerTool: registered.add,
    emitEvent: emitEvent,
  );
}

void main() {
  test('AUTO-1: missed tool mencapai threshold → auto make terpanggil', () async {
    final registered = <Tool>[];
    final makerCalls = <String>[];
    final events = <String>[];
    final bus = EventBus();
    bus.stream.listen((e) => events.add(e.type));
    final trigger = ToolMakerAutoTrigger(
      pipeline: _pipeline(
        registered: registered,
        reply: (prompt) {
          makerCalls.add(prompt);
          return _validDef;
        },
      ),
      config: const ToolMakerAutoConfig(
        enabled: true,
        missedToolThreshold: 3,
        cooldownMinutes: 60,
        maxPerDay: 5,
      ),
      events: bus,
    );

    for (var i = 0; i < 3; i++) {
      trigger.observe(
        toolName: 'word_counter_pro',
        toolExists: false,
        isError: true,
        errorDetail: 'tool tidak terdaftar',
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(makerCalls, hasLength(1));
    expect(makerCalls.first, contains('word_counter_pro'));
    expect(registered.map((t) => t.spec.name), contains('made_fizzbuzz'));
    expect(events, contains('tool_maker.auto_trigger'));
    expect(events, contains('tool_maker.auto_result'));
    expect(trigger.attempts.single.report!.ok, isTrue);
  });

  test('AUTO-2: di bawah threshold → tidak ada pemicuan', () async {
    final registered = <Tool>[];
    var makerCalled = 0;
    final trigger = ToolMakerAutoTrigger(
      pipeline: _pipeline(registered: registered, reply: (_) {
        makerCalled++;
        return _validDef;
      }),
      config: const ToolMakerAutoConfig(
        enabled: true,
        missedToolThreshold: 3,
      ),
    );
    trigger.observe(toolName: 'foo_bar', toolExists: false, isError: true);
    trigger.observe(toolName: 'foo_bar', toolExists: false, isError: true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(makerCalled, 0);
    expect(trigger.counts['missed:foo_bar'], 2);
  });

  test('AUTO-3: cooldown mencegah percobaan ganda per signature', () async {
    final registered = <Tool>[];
    var makerCalled = 0;
    final trigger = ToolMakerAutoTrigger(
      pipeline: _pipeline(registered: registered, reply: (_) {
        makerCalled++;
        return _validDef;
      }),
      config: const ToolMakerAutoConfig(
        enabled: true,
        missedToolThreshold: 2,
        cooldownMinutes: 60,
        maxPerDay: 5,
      ),
    );
    trigger.observe(toolName: 'fizz_buzz', toolExists: false, isError: false);
    trigger.observe(toolName: 'fizz_buzz', toolExists: false, isError: false);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(makerCalled, 1);
    trigger.observe(toolName: 'fizz_buzz', toolExists: false, isError: false);
    trigger.observe(toolName: 'fizz_buzz', toolExists: false, isError: false);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(makerCalled, 1);
  });

  test('AUTO-4: budget harian membatasi instalasi otonom', () async {
    final registered = <Tool>[];
    var makerCalled = 0;
    final trigger = ToolMakerAutoTrigger(
      pipeline: _pipeline(registered: registered, reply: (_) {
        makerCalled++;
        return _validDef;
      }),
      config: const ToolMakerAutoConfig(
        enabled: true,
        missedToolThreshold: 2,
        maxPerDay: 1,
      ),
    );
    trigger.observe(toolName: 'alpha_tool', toolExists: false, isError: false);
    trigger.observe(toolName: 'alpha_tool', toolExists: false, isError: false);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(makerCalled, 1);
    trigger.observe(toolName: 'beta_tool', toolExists: false, isError: false);
    trigger.observe(toolName: 'beta_tool', toolExists: false, isError: false);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(makerCalled, 1);
    expect(trigger.counts['missed:beta_tool'], 2);
  });

  test('AUTO-5: tool error berulang pada tool terdaftar → pemicuan kind=error',
      () async {
    final registered = <Tool>[];
    final kinds = <String>[];
    final trigger = ToolMakerAutoTrigger(
      pipeline: _pipeline(registered: registered, reply: (_) => _validDef),
      config: const ToolMakerAutoConfig(
        enabled: true,
        toolErrorThreshold: 2,
      ),
    );
    trigger.observe(
      toolName: 'shell_exec',
      toolExists: true,
      isError: true,
      errorDetail: 'exit code 1\nbaris kedua',
    );
    trigger.observe(toolName: 'shell_exec', toolExists: true, isError: true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(trigger.attempts.single.kind, 'error');
    kinds.add(trigger.attempts.single.signature);
    expect(kinds.single, 'error:shell_exec');
  });

  test('AUTO-6: disabled → observe tidak melakukan apa pun', () async {
    final registered = <Tool>[];
    var makerCalled = 0;
    final trigger = ToolMakerAutoTrigger(
      pipeline: _pipeline(registered: registered, reply: (_) {
        makerCalled++;
        return _validDef;
      }),
    );
    for (var i = 0; i < 10; i++) {
      trigger.observe(toolName: 'foo', toolExists: false, isError: true);
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(makerCalled, 0);
    expect(trigger.counts, isEmpty);
  });
}
