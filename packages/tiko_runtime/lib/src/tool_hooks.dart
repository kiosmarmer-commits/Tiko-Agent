import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;

import 'event_bus.dart';
import 'tiko_config.dart';

/// R3 tool hooks (paritas Claude Code PreToolUse/PostToolUse — docs/26 §4):
/// membungkus [ToolExecutor] produksi dengan aturan `tool_hooks:` dari
/// agent.yaml. Fase `pre` dapat MENOLAK tool call (script exit 2), fase
/// `post` bersifat observasional.
///
/// Keamanan (fail-closed, konsisten dengan HookExecutor di event_hooks.dart):
/// - Script harus path relatif di dalam workspace (tanpa `..`, tanpa
///   absolut, tanpa `~`) — divalidasi ulang saat fire.
/// - Script dipanggil via `sh <script>` dengan env MINIMAL (`TIKO_TOOL`,
///   `TIKO_TOOL_ARGS_JSON`, `TIKO_HOOK_PHASE`, plus `TIKO_TOOL_OK` +
///   `TIKO_TOOL_DURATION_MS` pada fase post) — bukan environment proses
///   daemon. Isi argumen tool tidak pernah dikirim pada fase post dan hasil
///   tool tidak pernah diekspos ke script (mencegah kebocoran konten ke
///   hook pihak operator).
/// - Kegagalan script (exit non-2, timeout, file hilang) pada fase pre
///   bersifat fail-open (tool diizinkan, kegagalan diobservasi via event
///   `tool.hook_error`) — hanya exit 2 yang eksplisit menolak.
/// - Setiap fase juga memancarkan event `tool.pre_use`/`tool.post_use` ke
///   EventBus sehingga aturan `hooks:` (webhook) yang sudah ada dapat
///   mengobservasi aktivitas tool. Event hanya memuat nama tool + kunci
///   argumen (bukan nilai) untuk menghindari kebocoran secret.
class HookedToolExecutor implements ToolExecutor {
  HookedToolExecutor({
    required this.inner,
    required List<ToolHookRuleConfig> rules,
    required this.events,
    required this.workspace,
  }) : _rules = List.unmodifiable(rules);

  final ToolExecutor inner;
  final EventBus events;
  final String workspace;

  List<ToolHookRuleConfig> _rules;

  /// Aturan aktif saat ini (snapshot read-only untuk CRUD/GUI).
  List<ToolHookRuleConfig> get rules => _rules;

  /// Ganti daftar aturan secara atomik (config reload / CRUD).
  void updateRules(List<ToolHookRuleConfig> next) {
    _rules = List.unmodifiable(next);
  }

  List<ToolHookRuleConfig> _match(String phase, String tool) => [
        for (final r in _rules)
          if (r.phase == phase && (r.tool == '*' || r.tool == tool)) r,
      ];

  @override
  Future<ToolResult> run(ToolCall call, ToolContext ctx) async {
    final preRules = _match('pre', call.name);
    if (preRules.isNotEmpty) {
      events.emit('tool.pre_use', {
        'tool': call.name,
        'arg_keys': (call.args.keys.toList()..sort()),
      });
      for (final rule in preRules) {
        final deny = await _runHook(
          rule,
          call,
          phase: 'pre',
        );
        if (deny != null) return deny;
      }
    }
    final sw = Stopwatch()..start();
    final result = await inner.run(call, ctx);
    sw.stop();
    final postRules = _match('post', call.name);
    if (postRules.isNotEmpty) {
      events.emit('tool.post_use', {
        'tool': call.name,
        'ok': !result.isError,
        'duration_ms': sw.elapsedMilliseconds,
      });
      for (final rule in postRules) {
        await _runHook(
          rule,
          call,
          phase: 'post',
          ok: !result.isError,
          durationMs: sw.elapsedMilliseconds,
        );
      }
    }
    return result;
  }

  /// Null = lanjutkan; non-null = tolak (fase pre: kontrak stdout JSON
  /// F1/docs/36, atau legacy exit 2).
  Future<ToolResult?> _runHook(
    ToolHookRuleConfig rule,
    ToolCall call, {
    required String phase,
    bool? ok,
    int? durationMs,
  }) async {
    try {
      final (code, stdout) = await _runScript(
        rule,
        call,
        phase: phase,
        ok: ok,
        durationMs: durationMs,
      );
      if (phase == 'pre') {
        // F1 (docs/36) — kontrak stdout JSON (paritas Claude Code):
        // `{"decision":"deny","reason":...}` menolak dengan alasan;
        // `{"decision":"allow"}` mengizinkan eksplisit. Tanpa JSON,
        // perilaku legacy exit 2 tetap berlaku.
        final decision = parseHookDecision(stdout);
        if (decision != null) {
          if (decision.deny) {
            return ToolResult(
              callId: call.id,
              content: 'Tool call ditolak oleh tool hook (${rule.script}): '
                  '${decision.reason ?? "alasan tidak diberikan"}',
              isError: true,
            );
          }
          return null;
        }
        if (code == 2) {
          return ToolResult(
            callId: call.id,
            content: 'Tool call ditolak oleh tool hook (exit 2): ${rule.script}',
            isError: true,
          );
        }
      }
    } catch (error) {
      events.emit('tool.hook_error', {
        'phase': phase,
        'tool': call.name,
        'error': '$error',
      });
    }
    return null;
  }

  /// Return `(exitCode, stdout)` — stdout fase pre dipakai untuk kontrak
  /// keputusan JSON (paritas Claude Code); fase post tetap mengabaikannya.
  Future<(int, String)> _runScript(
    ToolHookRuleConfig rule,
    ToolCall call, {
    required String phase,
    bool? ok,
    int? durationMs,
  }) async {
    final scriptPath = rule.script;
    final workspaceAbs = p.normalize(p.absolute(workspace));
    final abs = p.normalize(p.join(workspaceAbs, scriptPath));
    if (!p.isWithin(workspaceAbs, abs)) {
      throw StateError('path tool hook di luar workspace: $scriptPath');
    }
    final file = File(abs);
    if (!file.existsSync()) {
      throw StateError('script tool hook tidak ditemukan: $scriptPath');
    }
    final proc = await Process.start(
      'sh',
      [abs],
      workingDirectory: workspaceAbs,
      environment: {
        // PATH ikut supaya `sh` dan tool dasar script dapat di-resolve;
        // variabel lain dari proses daemon TIDAK disuntikkan.
        'PATH': Platform.environment['PATH'] ?? '',
        'TIKO_HOOK_PHASE': phase,
        'TIKO_TOOL': call.name,
        'TIKO_TOOL_ARGS_JSON': jsonEncode(call.args),
        if (phase == 'post') 'TIKO_TOOL_OK': '$ok',
        if (phase == 'post') 'TIKO_TOOL_DURATION_MS': '$durationMs',
        ...rule.env,
      },
    );
    unawaited(proc.stderr.drain<void>());
    final stdoutFuture = proc.stdout.transform(utf8.decoder).join();
    try {
      final code =
          await proc.exitCode.timeout(Duration(seconds: rule.timeoutSec));
      final stdout = await stdoutFuture;
      return (code, stdout);
    } on TimeoutException {
      proc.kill();
      await stdoutFuture.catchError((Object _) => '');
      throw StateError('tool hook melebihi timeout ${rule.timeoutSec}s');
    }
  }
}

/// Keputusan hook fase pre dari stdout JSON (F1, docs/36).
class HookDecision {
  const HookDecision({required this.deny, this.reason});

  /// True = tolak tool call; false = izinkan eksplisit.
  final bool deny;

  /// Alasan penolakan (dari field `reason`/`message`).
  final String? reason;
}

/// Parse stdout hook fase pre sebagai kontrak keputusan (paritas Claude
/// Code PreToolUse): `{"decision":"deny"|"block","reason":...}` menolak,
/// `{"decision":"allow"|"approve"}` mengizinkan eksplisit. Return null bila
/// stdout kosong, bukan JSON object, atau `decision` tidak dikenal —
/// pemanggil kemudian memakai perilaku legacy exit-code.
HookDecision? parseHookDecision(String stdout) {
  final trimmed = stdout.trim();
  if (trimmed.isEmpty || !trimmed.startsWith('{')) return null;
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is! Map) return null;
    final decision = decoded['decision'];
    if (decision is! String) return null;
    switch (decision) {
      case 'deny':
      case 'block':
        return HookDecision(
          deny: true,
          reason: (decoded['reason'] ?? decoded['message'])?.toString(),
        );
      case 'allow':
      case 'approve':
        return const HookDecision(deny: false);
      default:
        return null;
    }
  } catch (_) {
    // stdout bukan JSON valid — fallback ke perilaku legacy exit-code.
    return null; // best-effort
  }
}
