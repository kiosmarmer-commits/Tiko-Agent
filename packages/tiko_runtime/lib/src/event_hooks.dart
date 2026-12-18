import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'event_bus.dart';
import 'tiko_config.dart';

/// Hermes-parity event hooks (P1): menjalankan webhook/script pada titik
/// lifecycle runtime berdasarkan config `hooks:` di agent.yaml.
///
/// Keamanan (fail-closed):
/// - Preferensi dibaca dari config operator; runtime tidak pernah
///   mengeksekusi script di luar workspace (path relatif, tanpa `..` —
///   divalidasi ulang saat fire).
/// - Script dipanggil via `sh <script>` dengan env MINIMAL:
///   `TIKO_EVENT`, `TIKO_EVENT_DATA_JSON`, plus `env:` rule — bukan
///   seluruh environment proses.
/// - Timeout 1..120 detik per rule; kegagalan tidak pernah menggagalkan
///   turn chat (fire-and-forget).
/// - Event `hook.*` hasil sendiri tidak pernah memicu hook (anti-loop).
/// Signature runner tool untuk handler hook tipe `mcp_tool`: host memasang
/// jembatan ke registry (RegistryToolExecutor) sehingga hook dapat memanggil
/// tool MCP/registry tanpa dependensi langsung ke registry di sini.
typedef HookToolRunner = Future<Map<String, dynamic>> Function(
  String tool,
  Map<String, dynamic> args,
);

/// Hasil gate lifecycle (F1, docs/36 — paritas Claude Code
/// UserPromptSubmit/SessionStart): [blocked] menolak aksi dengan alasan;
/// [additionalContext] di-inject sebagai blok konteks turn.
class HookGateResult {
  const HookGateResult({
    this.blocked = false,
    this.reason,
    this.additionalContext,
  });

  /// True = tolak aksi (prompt/user prompt) dengan [reason].
  final bool blocked;

  /// Alasan penolakan dari field `reason`/`message` stdout JSON.
  final String? reason;

  /// Konteks tambahan dari `hookSpecificOutput.additionalContext`,
  /// `additional_context`, atau stdout plain non-kosong (maks 4000 char).
  final String? additionalContext;
}

class HookExecutor {

  final EventBus events;
  final String workspace;

  List<HookRuleConfig> _rules;

  StreamSubscription<TikoEvent>? _sub;
  final Map<String, Map<String, dynamic>> _stats = {};

  /// Handler tipe `mcp_tool` (P1, docs/26): null = handler tool dilewati
  /// dengan observasi `hook.executed` outcome=skipped (tanpa crash).
  final HookToolRunner? toolRunner;

  /// Antrean prompt hasil handler `prompt` per sesi (P1): di-drain runtime
  /// per turn dan di-inject sebagai blok `[HOOK PROMPT]` ke system prompt.
  final Map<String, List<String>> _prompts = {};

  HookExecutor({
    required this.events,
    required List<HookRuleConfig> rules,
    required this.workspace,
    this.toolRunner,
  }) : _rules = List.unmodifiable(rules);

  /// Aturan aktif saat ini (snapshot read-only).
  List<HookRuleConfig> get rules => _rules;

  /// Ganti seluruh daftar aturan secara atomik (config + GUI):
  /// event yang sedang dievaluasi memakai snapshot lama atau baru,
  /// tidak pernah campuran.
  void updateRules(List<HookRuleConfig> next) {
    _rules = List.unmodifiable(next);
  }

  void start() {
    _sub ??= events.stream.listen(_onEvent);
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
  }

  Map<String, dynamic> snapshot() {
    final stats = <String, Map<String, dynamic>>{};
    _stats.forEach((key, value) {
      stats[key] = Map<String, dynamic>.from(value);
    });
    return {
      'rules': <Map<String, dynamic>>[for (final r in rules) r.toJson()],
      'stats': stats,
    };
  }

  /// Gate lifecycle sinkron (F1, docs/36): jalankan aturan script yang cocok
  /// dengan [event] secara berurutan; stdout script diparse sebagai kontrak
  /// gate — `{"decision":"block","reason":...}` = tolak (langsung return,
  /// aturan berikutnya tidak dijalankan), `hookSpecificOutput.additionalContext`
  /// / `additional_context` / stdout plain non-kosong = konteks tambahan.
  /// Fail-open: script gagal (exit non-0, timeout, hilang) TIDAK pernah
  /// menolak — diobservasi via stat + event `hook.gate_error`. Aturan tanpa
  /// target script (webhook/prompt/mcp_tool) dilewati gate.
  Future<HookGateResult> runGate(String event, Map<String, dynamic> data) async {
    final matching = <int, HookRuleConfig>{
      for (var i = 0; i < _rules.length; i++)
        if (_rules[i].event == '*' || _rules[i].event == event) i: _rules[i],
    };
    if (matching.isEmpty) return const HookGateResult();
    final contexts = <String>[];
    for (final entry in matching.entries) {
      final rule = entry.value;
      if (rule.script == null || rule.script!.trim().isEmpty) continue;
      final statKey = 'gate[$event]:${entry.key}';
      try {
        final (code, stdout) = await _runScript(rule, TikoEvent(event, data));
        if (code != 0) {
          _record(statKey, ok: false, error: 'exit $code');
          events.emit('hook.gate_error', {
            'event': event,
            'rule': entry.key,
            'error': 'exit $code',
          });
          continue;
        }
        _record(statKey, ok: true);
        final parsed = parseGateOutput(stdout);
        if (parsed.blocked) return parsed;
        if (parsed.additionalContext != null) {
          contexts.add(parsed.additionalContext!);
        }
      } catch (error) {
        _record(statKey, ok: false, error: '$error');
        events.emit('hook.gate_error', {
          'event': event,
          'rule': entry.key,
          'error': '$error',
        });
      }
    }
    if (contexts.isEmpty) return const HookGateResult();
    return HookGateResult(additionalContext: contexts.join('\n'));
  }

  /// Uji satu aturan dengan event sintetis `hook.test` (GUI SETTINGS-HOOKS):
  /// target dieksekusi langsung tanpa lewat EventBus (aturan `*` tidak ikut
  /// memicu aturan lain) dan hasil tiap target dikembalikan eksplisit.
  Future<Map<String, dynamic>> testRule(int index) async {
    if (index < 0 || index >= _rules.length) {
      throw RangeError.index(index, _rules, 'index');
    }
    final rule = _rules[index];
    final ev = TikoEvent('hook.test', {
      'test': true,
      'rule_index': index,
      'rule_event': rule.event,
      'sent_at': DateTime.now().toUtc().toIso8601String(),
    });
    final results = <Map<String, dynamic>>[];
    if (rule.webhookUrl != null) {
      try {
        await _callWebhook(rule, ev);
        _record('hooks[$index]:webhook', ok: true);
        results.add({'target': 'webhook', 'ok': true});
      } catch (error) {
        final message = '$error';
        _record('hooks[$index]:webhook', ok: false, error: message);
        results.add({'target': 'webhook', 'ok': false, 'error': message});
      }
    }
    if (rule.script != null) {
      try {
        await _runScript(rule, ev);
        _record('hooks[$index]:script', ok: true);
        results.add({'target': 'script', 'ok': true});
      } catch (error) {
        final message = '$error';
        _record('hooks[$index]:script', ok: false, error: message);
        results.add({'target': 'script', 'ok': false, 'error': message});
      }
    }
    if (rule.prompt != null) {
      _queuePrompt(rule, ev);
      _record('hooks[$index]:prompt', ok: true);
      results.add({'target': 'prompt', 'ok': true, 'queued': true});
    }
    if (rule.mcpTool != null) {
      try {
        await _runTool(rule);
        _record('hooks[$index]:tool', ok: true);
        results.add({'target': 'tool', 'ok': true});
      } catch (error) {
        final message = '$error';
        _record('hooks[$index]:tool', ok: false, error: message);
        results.add({'target': 'tool', 'ok': false, 'error': message});
      }
    }
    return {'index': index, 'results': results};
  }

  void _onEvent(TikoEvent ev) {
    if (ev.type.startsWith('hook.')) return;
    for (var i = 0; i < rules.length; i++) {
      final rule = rules[i];
      if (rule.event != '*' && rule.event != ev.type) continue;
      unawaited(_fire(i, rule, ev));
    }
  }

  /// Ambil dan hapus antrean prompt hook untuk [sessionId] + antrean global
  /// (`_global`, hasil event tanpa `session_id` — berlaku untuk semua sesi);
  /// return blok siap-inject atau null bila kosong. Dipanggil runtime sekali
  /// per turn; global dikonsumsi sekali oleh sesi yang men-drain lebih dulu
  /// (atomik sekali-baca, tanpa dobel di turn berikutnya).
  String? drainPromptBlock(String sessionId) {
    final global = _prompts.remove('_global');
    final queue = _prompts.remove(sessionId);
    final merged = <String>[...?global, ...?queue];
    if (merged.isEmpty) return null;
    final buf = StringBuffer('[HOOK PROMPT] Instruksi dari hook runtime:')
      ..writeln();
    for (final p in merged) {
      buf.writeln('- $p');
    }
    return buf.toString().trim();
  }

  Future<void> _fire(int index, HookRuleConfig rule, TikoEvent ev) async {
    final targets = <String, Future<void> Function()>{
      if (rule.webhookUrl != null)
        'hooks[$index]:webhook': () => _callWebhook(rule, ev),
      if (rule.script != null)
        'hooks[$index]:script': () => _runScript(rule, ev),
      if (rule.prompt != null)
        'hooks[$index]:prompt': () async => _queuePrompt(rule, ev),
      if (rule.mcpTool != null)
        'hooks[$index]:tool': () => _runTool(rule),
    };
    for (final entry in targets.entries) {
      try {
        await entry.value();
        _record(entry.key, ok: true);
        events.emit('hook.executed', {
          'rule': entry.key,
          'trigger': ev.type,
          'outcome': 'ok',
        });
      } catch (error) {
        final message = '$error';
        _record(entry.key, ok: false, error: message);
        events.emit('hook.executed', {
          'rule': entry.key,
          'trigger': ev.type,
          'outcome': 'error',
          'error': message.length > 300
              ? '${message.substring(0, 300)}…'
              : message,
        });
      }
    }
  }

  /// Handler `prompt`: antrekan teks untuk sesi pemicu (key `session` atau
  /// `session_id` di data event; fallback `_global` berlaku untuk semua).
  void _queuePrompt(HookRuleConfig rule, TikoEvent ev) {
    final data = ev.data;
    final sessionKey = (data['session'] ?? data['session_id'] ?? '_global')
        .toString();
    final text = (rule.prompt ?? '').trim();
    if (text.isEmpty) return;
    final clamped = text.length > 4000
        ? '${text.substring(0, 4000)}…'
        : text;
    _prompts.putIfAbsent(sessionKey, () => []).add(clamped);
    // Cap antrian per sesi — paling lama dibuang, hook prompt tidak boleh
    // menumbuhkan memori tanpa batas.
    final queue = _prompts[sessionKey]!;
    while (queue.length > 10) {
      queue.removeAt(0);
    }
  }

  /// Handler `mcp_tool`: panggil tool registry via [toolRunner]. Bila
  /// runner tidak terpasang, lempar supaya tercatat sebagai error hook
  /// (fail-closed observability, bukan keheningan).
  Future<void> _runTool(HookRuleConfig rule) async {
    final runner = toolRunner;
    if (runner == null) {
      throw StateError('handler mcp_tool dipakai tanpa toolRunner host');
    }
    await runner(rule.mcpTool!, Map<String, dynamic>.from(rule.args));
  }

  void _record(String key, {required bool ok, String? error}) {
    final s = _stats.putIfAbsent(key, () => {
          'fires': 0,
          'failures': 0,
          'last_error': null,
          'last_at': null,
        });
    s['fires'] = (s['fires'] as int) + 1;
    if (!ok) {
      s['failures'] = (s['failures'] as int) + 1;
      s['last_error'] = error;
    }
    s['last_at'] = DateTime.now().toUtc().toIso8601String();
  }

  Future<void> _callWebhook(HookRuleConfig rule, TikoEvent ev) async {
    final client = HttpClient();
    try {
      final req = await client
          .postUrl(Uri.parse(rule.webhookUrl!))
          .timeout(Duration(seconds: rule.timeoutSec));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'event': ev.type,
        'at': ev.at.toIso8601String(),
        'data': ev.data,
      }));
      final res = await req.close().timeout(Duration(seconds: rule.timeoutSec));
      await res.drain<void>();
      if (res.statusCode >= 400) {
        throw StateError('webhook merespons ${res.statusCode}');
      }
    } finally {
      client.close(force: true);
    }
  }

  /// Return `(exitCode, stdout)` — stdout dipakai kontrak gate (F1) dan
  /// tetap diabaikan untuk handler hook fire-and-forget biasa.
  Future<(int, String)> _runScript(HookRuleConfig rule, TikoEvent ev) async {
    final scriptPath = rule.script!;
    final workspaceAbs = p.normalize(p.absolute(workspace));
    final abs = p.normalize(p.join(workspaceAbs, scriptPath));
    if (!p.isWithin(workspaceAbs, abs)) {
      throw StateError('path hook di luar workspace: $scriptPath');
    }
    final file = File(abs);
    if (!file.existsSync()) {
      throw StateError('script hook tidak ditemukan: $scriptPath');
    }
    final proc = await Process.start(
      'sh',
      [abs],
      workingDirectory: workspaceAbs,
      environment: {
        // PATH ikut supaya `sh` dan tool dasar script dapat di-resolve;
        // variabel lain dari proses daemon TIDAK disuntikkan.
        'PATH': Platform.environment['PATH'] ?? '',
        'TIKO_EVENT': ev.type,
        'TIKO_EVENT_DATA_JSON': jsonEncode(ev.data),
        ...rule.env,
      },
    );
    unawaited(proc.stderr.drain<void>().catchError((Object _) {}));
    // allowMalformed: stdout script tak tepercaya — decode error tidak
    // boleh menjadi error async tak tertangani. Kumpulan via subscription
    // (bukan join) agar data yang sudah masuk tetap terpakai bila pipa
    // ditahan proses anak latar (EOF tak pernah datang).
    final stdoutBuf = StringBuffer();
    final stdoutDone = Completer<void>();
    void completeStdout() {
      if (!stdoutDone.isCompleted) stdoutDone.complete();
    }

    final stdoutSub = proc.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen(
          stdoutBuf.write,
          onDone: completeStdout,
          onError: (Object _) => completeStdout(),
        );
    int code;
    try {
      code = await proc.exitCode.timeout(Duration(seconds: rule.timeoutSec));
    } on TimeoutException {
      proc.kill(ProcessSignal.sigkill);
      unawaited(stdoutSub.cancel());
      completeStdout();
      throw StateError('hook melebihi timeout ${rule.timeoutSec}s');
    }
    // Script yang spawn anak latar (mis. `something &`) membuat stdout
    // tetap terbuka setelah sh selesai — beri grace pendek lalu pakai data
    // yang sudah masuk; jangan menggantung hook selamanya.
    await stdoutDone.future
        .timeout(const Duration(milliseconds: 500), onTimeout: () {});
    unawaited(stdoutSub.cancel());
    final stdout = stdoutBuf.toString();
    if (code != 0) {
      throw StateError('script hook exit code $code');
    }
    return (code, stdout);
  }
}

/// Parse stdout gate lifecycle (F1, docs/36) menjadi [HookGateResult]:
/// JSON `decision` block/deny = tolak; JSON `hookSpecificOutput.additionalContext`
/// atau `additional_context` = konteks; stdout plain non-kosong = konteks
/// (paritas Claude Code UserPromptSubmit, di-clamp 4000 char).
HookGateResult parseGateOutput(String stdout) {
  final trimmed = stdout.trim();
  if (trimmed.isEmpty) return const HookGateResult();
  if (trimmed.startsWith('{')) {
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        final decision = decoded['decision'];
        if (decision == 'block' || decision == 'deny') {
          return HookGateResult(
            blocked: true,
            reason: (decoded['reason'] ?? decoded['message'])?.toString(),
          );
        }
        final spec = decoded['hookSpecificOutput'];
        final ctx = spec is Map
            ? spec['additionalContext']
            : decoded['additional_context'];
        if (ctx is String && ctx.trim().isNotEmpty) {
          return HookGateResult(additionalContext: ctx.trim());
        }
        return const HookGateResult();
      }
    } catch (_) {
      // bukan JSON valid — jatuh ke perlakuan plain-text di bawah.
    }
  }
  final clamped = trimmed.length > 4000
      ? '${trimmed.substring(0, 4000)}…'
      : trimmed;
  return HookGateResult(additionalContext: clamped);
}
