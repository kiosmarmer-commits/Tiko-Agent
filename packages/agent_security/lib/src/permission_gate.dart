import 'shell_policy.dart';
import 'dart:math';

import 'package:agent_core/agent_core.dart';
import 'taint.dart';

/// Permission modes (AGD-03 §2 + F8 profiles docs/15 §9).
///
/// `guided` — mode standar untuk pengembang lokal (profil `standard` /
/// `trusted_workspace`): tool medium/low berjalan tanpa konfirmasi, tool
/// high tetap selalu lewat konfirmasi (never auto), kecuali perintah shell
/// yang tercantum di allowlist tematik. Fail-closed: tanpa callback
/// konfirmasi, tool high ditolak — bukan dijalankan.
enum PermissionMode { auto, guided, ask, deny }

/// Matriks izin berdasarkan risiko tool + mode global.
class MatrixPermissionGate implements PermissionGate {
  MatrixPermissionGate({
    this.mode = PermissionMode.ask,
    this.highRiskAuto = false,
    this.shellAllowlist = const ['ls', 'cat', 'git status', 'pwd', 'echo'],
    this.requireConfirm = const [
      'write_file',
      'patch_file',
      'delete_file',
      'move_copy',
      'shell',
      'http_post',
      'http_request',
    ],
    this.taint,
    this.onConfirmRequest,
    this.riskResolver,
    this.riskOverrides = const {},
  });

  /// Resolves the declared risk of a tool (normally `ToolSpec.risk` from the
  /// registry). Return null when the tool is unknown. When provided, the gate
  /// uses the *stricter* of the declared risk and the built-in name table, and
  /// treats unknown tools as `high` (fail-closed, PRD §9.1).
  final String? Function(ToolCall call)? riskResolver;

  /// F8 — koreksi risiko per-tool yang diatur operator melalui config
  /// (`security.risk_overrides`), mis. `verify_project: medium` agar loop
  /// build/test tidak menanyakan berulang. Konfigurasi adalah milik operator
  /// (diluar jangkauan jail workspace agent), jadi penurunan ini tersurat
  /// dan diaudit, bukan jalan pintas model.
  final Map<String, String> riskOverrides;

  PermissionMode mode;
  final List<String> shellAllowlist;
  final List<String> requireConfirm;
  final TaintTracker? taint;

  /// docs/60 — sub-knob operator-only (`autonomy.godmode: true`, hanya bisa
  /// diset lewat config operator, tidak lewat REST/tool): tool high-risk
  /// berjalan tanpa konfirmasi. Dua batas keras yang tidak bisa dinegosiasi
  /// knob ini:
  /// - [_neverAuto] — tool kredensial/secret TIDAK PERNAH auto (deny);
  /// - risk `critical` tetap selalu konfirmasi dua langkah.
  /// Setiap aksi high-risk yang di-auto dicatat via [highRiskAutoAllowed]
  /// (counter untuk audit/test) dan reason hasil memuat penanda 'godmode'.
  final bool highRiskAuto;

  /// Tool yang TIDAK PERNAH di-auto walau godmode — jalur kredensial.
  static const Set<String> _neverAuto = {'secret_broker'};

  /// Counter audit: berapa kali tool high-risk diizinkan otomatis oleh
  /// godmode (tidak termasuk deny-list).
  int highRiskAutoAllowed = 0;

  /// Callback untuk minta konfirmasi user (CLI prompt / Telegram button).
  /// Harus mengembalikan true jika user setuju.
  final Future<bool> Function(ToolCall call, Session session)? onConfirmRequest;

  @override
  Future<PermissionResult> check(ToolCall call, Session session) async {
    final risk = _riskOf(call);

    // docs/60 — godmode: tool high (dan medium+) berjalan auto meski
    // sesi tainted — KECUALI deny-list kredensial. Ter-audit via counter
    // + reason; risk critical tetap selalu konfirmasi dua langkah.
    // Shell allowlist operator TETAP berlaku: perintah di luar allowlist
    // atau ber-metacharacter tidak pernah di-auto.
    final shellCmd = _shellCommand(call);
    final shellOk = call.name != 'shell' ||
        (!shellCmd.isEmpty &&
            !ShellPolicy.hasMetachar(shellCmd) &&
            _shellAllowed(call));
    // Mode `deny` eksplisit operator tidak pernah dikalahkan godmode.
    // Risk `critical` juga tidak: konfirmasi dua langkah tak bisa dilewati
    // godmode walau sesi tainted (invarian docs/60 §4).
    final godmodeAuto = mode != PermissionMode.deny &&
        highRiskAuto &&
        risk != 'critical' &&
        !_neverAuto.contains(call.name) &&
        shellOk;

    // C-03: after untrusted data, medium+ needs confirm even in auto
    if (taint != null && taint!.isTainted(session.id) && risk != 'low') {
      if (godmodeAuto) {
        highRiskAutoAllowed++;
        return const PermissionResult(
          PermissionVerdict.allowed,
          reason: 'godmode: auto meski sesi tainted (ter-audit)',
        );
      }
      if (mode != PermissionMode.deny) {
        return await _confirmOrDeny(
          call,
          session,
          'session tainted — confirm required for ${call.name}',
        );
      }
    }

    // Critical/high never auto-run.
    if (mode == PermissionMode.deny) {
      return const PermissionResult(
        PermissionVerdict.denied,
        reason: 'mode deny',
      );
    }

    if (risk == 'critical') {
      return await _confirmOrDeny(
        call,
        session,
        'critical risk — konfirmasi dua langkah diperlukan',
      );
    }

    if (risk == 'high') {
      // docs/60 — godmode: high-risk auto (kecuali deny-list kredensial).
      if (godmodeAuto) {
        highRiskAutoAllowed++;
        return const PermissionResult(
          PermissionVerdict.allowed,
          reason: 'godmode: high-risk auto (ter-audit)',
        );
      }
      if (mode == PermissionMode.auto) {
        return const PermissionResult(
          PermissionVerdict.denied,
          reason: 'high risk tidak boleh auto',
        );
      }
      // guided: tool high tetap dikonfirmasi (never auto) — kecuali
      // perintah shell yang eksplisit berada di allowlist tematik operator;
      // jail workspace dan guard lain tetap berjalan di implementasi tool.
      if (mode == PermissionMode.guided) {
        if (call.name == 'shell') return _guidedShell(call, session);
        return await _confirmOrDeny(call, session, 'high risk: ${call.name}');
      }
      // Extra: shell allowlist
      if (call.name == 'shell') {
        final cmd = _shellCommand(call);
        if (!_shellAllowed(call)) {
          return PermissionResult(
            PermissionVerdict.denied,
            reason: 'perintah shell di luar allowlist: $cmd',
          );
        }
      }
      return await _confirmOrDeny(call, session, 'high risk: ${call.name}');
    }

    if (risk == 'medium') {
      if (mode == PermissionMode.auto || mode == PermissionMode.guided) {
        return const PermissionResult(PermissionVerdict.allowed);
      }
      if (requireConfirm.contains(call.name) || mode == PermissionMode.ask) {
        return await _confirmOrDeny(call, session, 'medium risk: ${call.name}');
      }
      return const PermissionResult(PermissionVerdict.allowed);
    }

    // low
    return const PermissionResult(PermissionVerdict.allowed);
  }

  Future<PermissionResult> _confirmOrDeny(
    ToolCall call,
    Session session,
    String reason,
  ) async {
    if (onConfirmRequest == null) {
      return PermissionResult(
        PermissionVerdict.needsConfirm,
        reason: reason,
        confirmId: _id(),
      );
    }
    final ok = await onConfirmRequest!(call, session);
    if (ok) {
      return const PermissionResult(PermissionVerdict.allowed);
    }
    return PermissionResult(
      PermissionVerdict.denied,
      reason: 'user rejected: $reason',
    );
  }

  static const _riskOrder = ['low', 'medium', 'high', 'critical'];

  static String stricterRisk(String a, String b) {
    final ia = _riskOrder.indexOf(a);
    final ib = _riskOrder.indexOf(b);
    return (ia < 0 ? 3 : ia) >= (ib < 0 ? 3 : ib) ? a : b;
  }

  String _riskOf(ToolCall call) {
    // F8: override operator diterapkan setelah resolver — digunakan hanya
    // bila labelnya valid; tanpa override, aturan stricter-of tetap berlaku.
    final override = riskOverrides[call.name];
    if (override != null && _riskOrder.contains(override)) {
      return override;
    }
    final byName = _riskByName(call);
    final resolver = riskResolver;
    if (resolver == null) return byName;
    final declared = resolver(call);
    // Unknown tool, or an unrecognised risk label, is treated as high.
    if (declared == null || !_riskOrder.contains(declared)) {
      return stricterRisk('high', byName);
    }
    return stricterRisk(declared, byName);
  }

  /// F8 guided — shell di dalam allowlist lolos; di luar allowlist
  /// dikonfirmasi (bukan ditolak seperti ask); metacharacter/expansion
  /// tetap ditolak keras — bukan interaksi yang pantas diingat-kan.
  Future<PermissionResult> _guidedShell(ToolCall call, Session session) async {
    final cmd = _shellCommand(call);
    if (cmd.isEmpty || ShellPolicy.hasMetachar(cmd)) {
      return PermissionResult(
        PermissionVerdict.denied,
        reason: 'shell tidak aman (metacharacter/expansion): $cmd',
      );
    }
    if (_shellAllowed(call)) {
      return const PermissionResult(PermissionVerdict.allowed);
    }
    return _confirmOrDeny(call, session, 'shell di luar allowlist: $cmd');
  }

  String _riskByName(ToolCall call) {
    const high = {'shell', 'http_request', 'http_post', 'delete_file'};
    const medium = {
      'write_file',
      'patch_file',
      'move_copy',
      'schedule_job',
      'cancel_job',
      'memory_add',
      'plan_task',
      'spawn_subagent',
    };
    const low = {
      'datetime',
      'calc',
      'list_dir',
      'read_file',
      'web_search',
      'web_fetch',
      'memory_search',
      'list_jobs',
    };
    const Set<String> critical = {}; // reserved for explicitly classified tools
    if (critical.contains(call.name)) return 'critical';
    if (high.contains(call.name)) return 'high';
    if (medium.contains(call.name)) return 'medium';
    if (low.contains(call.name)) return 'low';
    // Unknown names are not harmless merely because their spec resolver was
    // omitted by a legacy CLI or a test harness.
    return 'high';
  }

  /// Yang dievaluasi harus sama dengan yang dieksekusi ShellTool (`cmd`).
  /// Bila `command` juga ada dan berbeda, kembalikan kosong (fail-closed).
  String _shellCommand(ToolCall call) {
    final cmd = call.args['cmd'];
    final command = call.args['command'];
    if (cmd != null && command != null && '$cmd'.trim() != '$command'.trim()) {
      return '';
    }
    return '${cmd ?? command ?? ''}'.trim();
  }

  bool _shellAllowed(ToolCall call) {
    final cmd = _shellCommand(call);
    final policy = ShellPolicy(
      allowlist: ShellPolicy.fromStringList(shellAllowlist),
    );
    return policy.check(cmd) == null;
  }

  String _id() {
    final r = Random.secure();
    return List.generate(12, (_) => r.nextInt(16).toRadixString(16)).join();
  }
}
