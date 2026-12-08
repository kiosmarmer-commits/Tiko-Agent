import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// F1 (docs/36) — gate lifecycle (paritas Claude Code
/// UserPromptSubmit/SessionStart) + kontrak stdout JSON tool hook
/// (PreToolUse deny/allow).
void main() {
  late Directory temp;
  late EventBus events;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('lifecycle-gate-');
    events = EventBus();
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  HookRuleConfig rule(String script, {String event = 'user_prompt_submit'}) =>
      HookRuleConfig(event: event, script: script, timeoutSec: 10);

  group('HookExecutor.runGate', () {
    test('stdout plain non-kosong → additionalContext (UserPromptSubmit)',
        () async {
      await File('${temp.path}/ctx.sh').writeAsString(
        'printf "Gunakan gaya penulisan formal"\n',
      );
      final exec = HookExecutor(
        events: events,
        rules: [rule('ctx.sh')],
        workspace: temp.path,
      );
      final res = await exec.runGate('user_prompt_submit', {
        'session': 's1',
        'prompt': 'halo',
      });
      expect(res.blocked, isFalse);
      expect(res.additionalContext, 'Gunakan gaya penulisan formal');
    });

    test('JSON decision block → blocked dengan reason', () async {
      await File('${temp.path}/block.sh').writeAsString(
        'printf \'{"decision":"block","reason":"prompt terlarang"}\'\n',
      );
      final exec = HookExecutor(
        events: events,
        rules: [rule('block.sh')],
        workspace: temp.path,
      );
      final res = await exec.runGate('user_prompt_submit', {'session': 's1'});
      expect(res.blocked, isTrue);
      expect(res.reason, 'prompt terlarang');
    });

    test('hookSpecificOutput.additionalContext → konteks', () async {
      await File('${temp.path}/spec.sh').writeAsString(
        'printf \'{"hookSpecificOutput":{"additionalContext":"konteks-123"}}\'\n',
      );
      final exec = HookExecutor(
        events: events,
        rules: [rule('spec.sh', event: 'session_start')],
        workspace: temp.path,
      );
      final res = await exec.runGate('session_start', {'session': 's1'});
      expect(res.blocked, isFalse);
      expect(res.additionalContext, 'konteks-123');
    });

    test('script gagal (exit 3) → fail-open, tidak menolak', () async {
      await File('${temp.path}/fail.sh').writeAsString('exit 3\n');
      final exec = HookExecutor(
        events: events,
        rules: [rule('fail.sh')],
        workspace: temp.path,
      );
      final res = await exec.runGate('user_prompt_submit', {'session': 's1'});
      expect(res.blocked, isFalse);
      expect(res.additionalContext, isNull);
    });

    test('tanpa aturan cocok → hasil netral', () async {
      await File('${temp.path}/ctx.sh').writeAsString('printf "x"\n');
      final exec = HookExecutor(
        events: events,
        rules: [rule('ctx.sh', event: 'session_start')],
        workspace: temp.path,
      );
      final res =
          await exec.runGate('user_prompt_submit', {'session': 's1'});
      expect(res.blocked, isFalse);
      expect(res.additionalContext, isNull);
    });

    test('aturan tanpa target script dilewati gate', () async {
      final exec = HookExecutor(
        events: events,
        rules: [
          const HookRuleConfig(
              event: 'user_prompt_submit',
              prompt: 'ini handler prompt, bukan gate'),
        ],
        workspace: temp.path,
      );
      final res = await exec.runGate('user_prompt_submit', {'session': 's1'});
      expect(res.blocked, isFalse);
      expect(res.additionalContext, isNull);
    });
  });

  group('HookedToolExecutor kontrak JSON (PreToolUse)', () {
    ToolCall call([String name = 'shell']) =>
        ToolCall(id: 'call-1', name: name, args: {'cmd': 'ls'});

    ToolContext ctx() => ToolContext(
          session: Session(id: 's1', channel: 'cli', userKey: 'local'),
          workspacePath: temp.path,
        );

    HookedToolExecutor build(
      ToolHookRuleConfig rule,
      _StubExecutor inner,
    ) =>
        HookedToolExecutor(
          inner: inner,
          rules: [rule],
          events: events,
          workspace: temp.path,
        );

    test('deny JSON → tool call ditolak dengan reason, inner tidak dipanggil',
        () async {
      await File('${temp.path}/deny.sh').writeAsString(
        'printf \'{"decision":"deny","reason":"rm tidak diizinkan"}\'\n',
      );
      var innerCalls = 0;
      final exec = build(
        const ToolHookRuleConfig(phase: 'pre', tool: '*', script: 'deny.sh'),
        _StubExecutor(() {
          innerCalls++;
          return const ToolResult(callId: 'call-1', content: 'ok');
        }),
      );
      final res = await exec.run(call(), ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('rm tidak diizinkan'));
      expect(innerCalls, 0);
    });

    test('allow JSON eksplisit → lanjut walau exit non-2', () async {
      await File('${temp.path}/allow.sh').writeAsString(
        'printf \'{"decision":"allow"}\'\nexit 1\n',
      );
      var innerCalls = 0;
      final exec = build(
        const ToolHookRuleConfig(phase: 'pre', tool: '*', script: 'allow.sh'),
        _StubExecutor(() {
          innerCalls++;
          return const ToolResult(callId: 'call-1', content: 'ok');
        }),
      );
      final res = await exec.run(call(), ctx());
      expect(res.isError, isFalse);
      expect(innerCalls, 1);
    });

    test('parseHookDecision: non-JSON / decision tak dikenal → null',
        () async {
      expect(parseHookDecision(''), isNull);
      expect(parseHookDecision('plain text'), isNull);
      expect(parseHookDecision('[1,2,3]'), isNull);
      expect(parseHookDecision('{"decision":"wat"}'), isNull);
      expect(parseHookDecision('{"decision":"deny"}'), isNotNull);
    });
  });

  group('parseGateOutput', () {
    test('stdout kosong → netral', () {
      final res = parseGateOutput('');
      expect(res.blocked, isFalse);
      expect(res.additionalContext, isNull);
    });

    test('JSON tanpa konteks → netral (tidak dianggap plain text)', () {
      final res = parseGateOutput('{"decision":"approve"}');
      expect(res.blocked, isFalse);
      expect(res.additionalContext, isNull);
    });

    test('plain text panjang di-clamp 4000', () {
      final res = parseGateOutput('x' * 5000);
      expect(res.additionalContext!.length, 4001); // 4000 + ellipsis
    });

    test('JSON additional_context (snake_case) → konteks', () {
      final res = parseGateOutput('{"additional_context":"snake"}');
      expect(res.additionalContext, 'snake');
    });
  });
}

class _StubExecutor implements ToolExecutor {
  _StubExecutor(this.fn);

  final ToolResult Function() fn;

  @override
  Future<ToolResult> run(ToolCall call, ToolContext ctx) async => fn();
}
