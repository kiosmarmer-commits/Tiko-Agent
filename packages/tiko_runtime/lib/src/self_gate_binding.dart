/// Fase 54 — keterikatan gate nyata untuk S10/S11 (docs/33 §5/§6): telemetri
/// self-model fase 53 kini ikut memengaruhi kebijakan approval/eksekusi,
/// bukan hanya blok prompt advisory.
///
/// - [DomainCalibrationGate] (S10): tool di domain dengan keandalan terukur
///   buruk (≥ [DomainCalibration.minSamples] sampel, keandalan < threshold)
///   dieskalasi `allowed` → `needsConfirm` — user wajib memverifikasi hasil
///   sebelum dijadikan dasar klaim. Hanya mengetatkan (never-never
///   melonggarkan verdict `needsConfirm`/`denied`); setelah satu eskalasi
///   per call, re-check gate membiarkan keputusan approval berlaku (anti
///   deadlock dengan alur konfirmasi agent loop).
/// - [VoiEnforceGate] (S11): setelah [consecutiveLimit] langkah eksplorasi
///   beruntun tanpa deklarasi VOI, panggilan eksplorasi berikutnya tanpa
///   deklarasi DITOLAK fail-closed dengan pesan instruksi; counter reset
///   setelah blok atau deklarasi — model dapat pulih dengan menyatakan
///   keputusan yang akan berubah. Opt-in (default off) karena mengubah
///   perilaku eksekusi.
///
/// Keduanya deterministik, additive-only (wrapper PermissionGate),
/// never-raises: kegagalan telemetri tidak pernah melonggarkan kebijakan.
library;

import 'package:agent_core/agent_core.dart';

import 'domain_calibration.dart';
import 'voi_gate.dart';

class DomainCalibrationGate implements PermissionGate {
  DomainCalibrationGate({
    required PermissionGate inner,
    required DomainCalibration calibration,
    this.enabled = true,
    this.onEvent,
  })  : _inner = inner,
        _calibration = calibration;

  final PermissionGate _inner;
  final DomainCalibration _calibration;
  final bool enabled;

  /// Callback event opsional (`calibration.gate_escalated`) — bebas-konten.
  final void Function(String type, Map<String, dynamic> data)? onEvent;

  /// Call.id yang pernah dieskalasi — re-check pasca-approval tidak boleh
  /// mengulang eskalasi (agent loop menuntut `allowed` setelah user setuju).
  final Set<String> _escalated = {};

  static const _maxEscalated = 512;

  @override
  Future<PermissionResult> check(ToolCall call, Session session) async {
    final verdict = await _inner.check(call, session);
    if (!enabled || verdict.verdict != PermissionVerdict.allowed) {
      return verdict;
    }
    if (_escalated.contains(call.id)) {
      return verdict;
    }
    if (!_calibration.requiresVerification(call.name)) {
      return verdict;
    }
    if (_escalated.length >= _maxEscalated) {
      _escalated.clear();
    }
    _escalated.add(call.id);
    final reliability =
        _calibration.reliability(call.name).toStringAsFixed(2);
    final data = {
      'tool': call.name,
      'session': session.id,
      'reliability': reliability,
    };
    try {
      onEvent?.call('calibration.gate_escalated', data);
    } catch (_) {} // best-effort
    return PermissionResult(
      PermissionVerdict.needsConfirm,
      reason: '[KALIBRASI DOMAIN] keandalan "${call.name}" terukur rendah '
          '($reliability) — verifikasi user wajib sebelum hasil dijadikan '
          'dasar klaim.',
    );
  }
}

class VoiEnforceGate implements PermissionGate {
  VoiEnforceGate({
    required PermissionGate inner,
    required VoiGate voi,
    this.enabled = false,
    this.consecutiveLimit = 6,
    this.onEvent,
  })  : _inner = inner,
        _voi = voi,
        _consecutiveLimit = consecutiveLimit < 2 ? 2 : consecutiveLimit;

  final PermissionGate _inner;
  final VoiGate _voi;
  final bool enabled;

  /// Jumlah langkah eksplorasi tanpa deklarasi VOI yang ditoleleransi
  /// beruntun sebelum panggilan berikutnya ditolak (clamp min 2).
  final int consecutiveLimit;

  /// Callback event opsional (`voi.blocked`) — bebas-konten.
  final void Function(String type, Map<String, dynamic> data)? onEvent;

  final int _consecutiveLimit;
  final Map<String, int> _undeclaredStreak = {};

  static const _maxTrackedSessions = 512;

  @override
  Future<PermissionResult> check(ToolCall call, Session session) async {
    final verdict = await _inner.check(call, session);
    if (!enabled || !_voi.isExploratory(call.name)) {
      return verdict;
    }
    if (verdict.verdict == PermissionVerdict.denied) {
      return verdict;
    }
    if (_voi.declaresVoi(call.args)) {
      _undeclaredStreak.remove(session.id);
      return verdict;
    }
    final streak = (_undeclaredStreak[session.id] ?? 0) + 1;
    if (_undeclaredStreak.length >= _maxTrackedSessions &&
        !_undeclaredStreak.containsKey(session.id)) {
      _undeclaredStreak.clear();
    }
    _undeclaredStreak[session.id] = streak;
    if (streak < _consecutiveLimit) {
      return verdict;
    }
    _undeclaredStreak.remove(session.id);
    final data = {
      'tool': call.name,
      'session': session.id,
      'consecutive_undeclared': streak,
    };
    try {
      onEvent?.call('voi.blocked', data);
    } catch (_) {} // best-effort
    return PermissionResult(
      PermissionVerdict.denied,
      reason: '[VOI GATE] $streak langkah eksplorasi beruntun tanpa '
          'deklarasi keputusan. Nyatakan dulu "keputusan apa yang berubah '
          'bila info ini didapat" (argumen voi/alasan_keputusan), lalu ulangi '
          'panggilan — mulai dari sumber yang paling mungkin mengubah '
          'keputusan itu.',
    );
  }
}
