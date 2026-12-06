import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

/// R3 tool hooks (docs/26 §4): HookedToolExecutor — fase pre menolak dengan
/// exit 2 (fail-open untuk error lain), fase post observasional dengan env
/// TIKO_TOOL_OK/TIKO_TOOL_DURATION_MS, event tool.pre_use/tool.post_use.
void main() {
  late Directory ws;

  setUp(() async {
    ws = await Directory.systemTemp.createTemp('tool-hooks-');
  });

  tearDown(() async {
    await ws.delete(recursive: true);
  });

  ToolHookRuleConfig rule(
    String script, {
    String phase = 'pre',
    String tool = '*',
  }) =>
      ToolHookRuleConfig(phase: phase, tool: tool, script: script);

  HookedToolExecutor build({
    required ToolExecutor inner,
    required List<ToolHookRuleConfig> rules,
    EventBus? events,
  }) =>
      HookedToolExecutor(
        inner: inner,
        rules: rules,
        events: events ?? EventBus(),
        workspace: ws.path,
      );

  ToolCall call([String name = 'shell']) =>
      ToolCall(id: 'call-1', name: name, args: {'cmd': 'ls -la'});

  ToolContext ctx() => ToolContext(
        session: Session(id: 's1', channel: 'cli', userKey: 'local'),
        workspacePath: ws.path,
      );

  test('pre hook exit 2: tool call ditolak, inner tidak dipanggil', () async {
    await File('${ws.path}/deny.sh')
        .writeAsString('#!/bin/sh\nexit 2\n', mode: FileMode.write);
    var innerCalls = 0;
    final exec = build(
      inner: _StubExecutor(() {
        innerCalls++;
        return const ToolResult(callId: 'call-1', content: 'ok');
      }),
      rules: [rule('deny.sh')],
    );
    final res = await exec.run(call(), ctx());
    expect(res.isError, true);
    expect(res.content, contains('ditolak'));
    expect(innerCalls, 0);
  });

  test('pre hook exit 0: tool call berjalan', () async {
    await File('${ws.path}/allow.sh').writeAsString('#!/bin/sh\nexit 0\n');
    var innerCalls = 0;
    final exec = build(
      inner: _StubExecutor(() {
        innerCalls++;
        return const ToolResult(callId: 'call-1', content: 'ok');
      }),
      rules: [rule('allow.sh')],
    );
    final res = await exec.run(call(), ctx());
    expect(res.isError, false);
    expect(res.content, 'ok');
    expect(innerCalls, 1);
  });

  test('pre hook error (exit 1): fail-open — tool tetap berjalan', () async {
    await File('${ws.path}/fail.sh').writeAsString('#!/bin/sh\nexit 1\n');
    var innerCalls = 0;
    final exec = build(
      inner: _StubExecutor(() {
        innerCalls++;
        return const ToolResult(callId: 'call-1', content: 'ok');
      }),
      rules: [rule('fail.sh')],
    );
    final res = await exec.run(call(), ctx());
    expect(res.isError, false);
    expect(innerCalls, 1);
  });

  test('pre hook script hilang: fail-open', () async {
    var innerCalls = 0;
    final exec = build(
      inner: _StubExecutor(() {
        innerCalls++;
        return const ToolResult(callId: 'call-1', content: 'ok');
      }),
      rules: [rule('tidak-ada.sh')],
    );
    final res = await exec.run(call(), ctx());
    expect(res.isError, false);
    expect(innerCalls, 1);
  });

  test('post hook: menerima TIKO_TOOL_OK + TIKO_TOOL_DURATION_MS, tanpa isi hasil',
      () async {
    final envFile = File('${ws.path}/env.txt');
    await File('${ws.path}/post.sh').writeAsString(
      '#!/bin/sh\n'
      'echo "\$TIKO_TOOL \$TIKO_TOOL_OK \$TIKO_TOOL_DURATION_MS \$TIKO_HOOK_PHASE"'
      ' >> "${ws.path}/env.txt"\n'
      'echo "\$TIKO_TOOL_ARGS_JSON" >> "${ws.path}/env.txt"\n',
    );
    final exec = build(
      inner: _StubExecutor(
        () => const ToolResult(callId: 'call-1', content: 'hasil-rahasia'),
      ),
      rules: [rule('post.sh', phase: 'post')],
    );
    final res = await exec.run(call(), ctx());
    expect(res.content, 'hasil-rahasia');
    final lines = await envFile.readAsLines();
    expect(lines.length, 2);
    // Durasi tidak di-pin ke 0 — pada CI hook bisa selesai >1 ms.
    // Validasi struktur: <tool> <ok> <durasi-ms>=bilangan bulat >=0 <fase>.
    final fields = lines[0].split(' ');
    expect(fields.length, 4);
    expect(fields[0], 'shell');
    expect(fields[1], 'true');
    expect(int.parse(fields[2]), greaterThanOrEqualTo(0));
    expect(fields[3], 'post');
    expect(lines[1], jsonEncode({'cmd': 'ls -la'}));
    expect(lines.join('\n'), isNot(contains(res.content)));
  });

  test('tool matcher: aturan tool spesifik tidak menyentuh tool lain',
      () async {
    await File('${ws.path}/deny.sh').writeAsString('#!/bin/sh\nexit 2\n');
    var innerCalls = 0;
    final exec = build(
      inner: _StubExecutor(() {
        innerCalls++;
        return const ToolResult(callId: 'call-1', content: 'ok');
      }),
      rules: [rule('deny.sh', tool: 'browser_open')],
    );
    final res = await exec.run(call('shell'), ctx());
    expect(res.isError, false);
    expect(innerCalls, 1);
    final denied = await exec.run(call('browser_open'), ctx());
    expect(denied.isError, true);
  });

  test('event tool.pre_use/tool.post_use terpicu dengan arg_keys', () async {
    await File('${ws.path}/noop.sh').writeAsString('#!/bin/sh\nexit 0\n');
    final events = EventBus();
    final seen = <String>[];
    final sub = events.stream.listen((ev) => seen.add(ev.type));
    final exec = build(
      inner: _StubExecutor(
        () => const ToolResult(callId: 'call-1', content: 'ok'),
      ),
      rules: [
        rule('noop.sh'),
        rule('noop.sh', phase: 'post'),
      ],
      events: events,
    );
    await exec.run(call(), ctx());
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(seen, containsAll(<String>['tool.pre_use', 'tool.post_use']));
    await sub.cancel();
  });

  test('updateRules: aturan baru berlaku tanpa buat executor baru', () async {
    await File('${ws.path}/deny.sh').writeAsString('#!/bin/sh\nexit 2\n');
    final exec = build(
      inner: _StubExecutor(
        () => const ToolResult(callId: 'call-1', content: 'ok'),
      ),
      rules: const [],
    );
    final before = await exec.run(call(), ctx());
    expect(before.isError, false);
    exec.updateRules([rule('deny.sh')]);
    final after = await exec.run(call(), ctx());
    expect(after.isError, true);
  });

  test('config parse: tool_hooks valid diparse, invalid dilompati', () {
    final (cfg, issues) = TikoConfig.parse('''
tool_hooks:
  - phase: pre
    tool: shell
    script: hooks/deny.sh
    timeout_sec: 5
  - phase: pre
    tool: shell
    script: /etc/passwd
  - phase: sideways
    tool: shell
    script: hooks/x.sh
''');
    expect(cfg.toolHooks.length, 1);
    expect(cfg.toolHooks.first.phase, 'pre');
    expect(cfg.toolHooks.first.tool, 'shell');
    expect(cfg.toolHooks.first.script, 'hooks/deny.sh');
    expect(cfg.toolHooks.first.timeoutSec, 5);
    expect(issues.where((i) => !i.fatal), isNotEmpty);
  });

  test('ToolHookRuleConfig.validateJson: menolak phase/script/timeout invalid',
      () {
    expect(
      ToolHookRuleConfig.validateJson({
        'phase': 'pre',
        'tool': '*',
        'script': 'hooks/a.sh',
      }),
      isEmpty,
    );
    expect(
      ToolHookRuleConfig.validateJson({
        'phase': 'both',
        'tool': '',
        'script': '/abs/x.sh',
        'timeout_sec': 999,
      }),
      isNotEmpty,
    );
  });
}

class _StubExecutor implements ToolExecutor {
  _StubExecutor(this._fn);

  final ToolResult Function() _fn;

  @override
  Future<ToolResult> run(ToolCall call, ToolContext ctx) async => _fn();
}
