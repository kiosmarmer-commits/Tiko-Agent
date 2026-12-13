import 'package:agent_security/agent_security.dart';
import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

/// docs/60 — uji perilaku sub-knob godmode (`autonomy.godmode: true` yang
/// hanya bisa diset operator via config) pada MatrixPermissionGate.
///
/// Kontrak keras yang diverifikasi di sini:
/// - tool high-risk → auto (tanpa konfirmasi) bila godmode on;
/// - tool kredensial (`secret_broker`) TIDAK PERNAH auto;
/// - shell allowlist operator + metacharacter TETAP berlaku;
/// - risk critical tetap selalu konfirmasi dua langkah;
/// - tanpa godmode, perilaku lama 100% dipertahankan.
void main() {
  final session = Session(id: 's', channel: 'cli', userKey: 'u');

  test('tanpa godmode: high-risk di mode auto tetap ditolak (perilaku lama)', () async {
    final gate = MatrixPermissionGate(mode: PermissionMode.auto);
    final r = await gate.check(
      const ToolCall(id: '1', name: 'http_post', args: {}),
      session,
    );
    expect(r.verdict, PermissionVerdict.denied);
    expect(gate.highRiskAutoAllowed, 0);
  });

  test('godmode: high-risk di mode auto diizinkan + ter-audit', () async {
    final gate = MatrixPermissionGate(
      mode: PermissionMode.auto,
      highRiskAuto: true,
    );
    final r = await gate.check(
      const ToolCall(id: '1', name: 'http_post', args: {}),
      session,
    );
    expect(r.verdict, PermissionVerdict.allowed);
    expect(r.reason, contains('godmode'));
    expect(gate.highRiskAutoAllowed, 1);
  });

  test('godmode: deny-list kredensial (secret_broker) tidak pernah auto', () async {
    final gate = MatrixPermissionGate(
      mode: PermissionMode.auto,
      highRiskAuto: true,
    );
    final r = await gate.check(
      const ToolCall(id: '1', name: 'secret_broker', args: {}),
      session,
    );
    expect(r.verdict, isNot(PermissionVerdict.allowed));
    expect(gate.highRiskAutoAllowed, 0);
  });

  test('godmode: shell di dalam allowlist operator di-auto', () async {
    final gate = MatrixPermissionGate(
      mode: PermissionMode.auto,
      highRiskAuto: true,
    );
    final r = await gate.check(
      const ToolCall(id: '1', name: 'shell', args: {'cmd': 'ls'}),
      session,
    );
    expect(r.verdict, PermissionVerdict.allowed);
    expect(r.reason, contains('godmode'));
  });

  test('godmode: shell di luar allowlist operator TETAP ditolak', () async {
    final gate = MatrixPermissionGate(
      mode: PermissionMode.auto,
      highRiskAuto: true,
    );
    final r = await gate.check(
      const ToolCall(id: '1', name: 'shell', args: {'cmd': 'rm -rf /'}),
      session,
    );
    expect(r.verdict, PermissionVerdict.denied);
    expect(gate.highRiskAutoAllowed, 0);
  });

  test('godmode: shell ber-metacharacter TETAP ditolak', () async {
    final gate = MatrixPermissionGate(
      mode: PermissionMode.auto,
      highRiskAuto: true,
    );
    final r = await gate.check(
      const ToolCall(id: '1', name: 'shell', args: {'cmd': 'ls; cat x'}),
      session,
    );
    expect(r.verdict, PermissionVerdict.denied);
    expect(gate.highRiskAutoAllowed, 0);
  });

  test('godmode: sesi tainted + tool medium tetap auto (ter-audit)', () async {
    final taint = TaintTracker()..mark(session.id);
    final gate = MatrixPermissionGate(
      mode: PermissionMode.auto,
      highRiskAuto: true,
      taint: taint,
    );
    final r = await gate.check(
      const ToolCall(id: '1', name: 'write_file', args: {}),
      session,
    );
    expect(r.verdict, PermissionVerdict.allowed);
    expect(r.reason, contains('godmode'));
    expect(gate.highRiskAutoAllowed, 1);
  });

  test('godmode: sesi tainted tanpa godmode tetap konfirmasi (perilaku lama)', () async {
    final taint = TaintTracker()..mark(session.id);
    final gate = MatrixPermissionGate(
      mode: PermissionMode.auto,
      taint: taint,
      onConfirmRequest: (call, sess) async => false,
    );
    final r = await gate.check(
      const ToolCall(id: '1', name: 'write_file', args: {}),
      session,
    );
    expect(r.verdict, PermissionVerdict.denied);
  });

  test('godmode: mode deny eksplisit TIDAK dikalahkan godmode', () async {
    final gate = MatrixPermissionGate(
      mode: PermissionMode.deny,
      highRiskAuto: true,
    );
    final r = await gate.check(
      const ToolCall(id: '1', name: 'http_post', args: {}),
      session,
    );
    expect(r.verdict, PermissionVerdict.denied);
    expect(gate.highRiskAutoAllowed, 0);
  });

  test('godmode: sesi tainted + risk critical TIDAK pernah auto (regresi)', () async {
    final taint = TaintTracker()..mark(session.id);
    final gate = MatrixPermissionGate(
      mode: PermissionMode.auto,
      highRiskAuto: true,
      taint: taint,
      riskResolver: (call) => 'critical',
    );
    final r = await gate.check(
      const ToolCall(id: '1', name: 'anything', args: {}),
      session,
    );
    expect(r.verdict, isNot(PermissionVerdict.allowed));
    expect(gate.highRiskAutoAllowed, 0);
  });

  test('godmode: risk critical tetap konfirmasi dua langkah', () async {
    final gate = MatrixPermissionGate(
      mode: PermissionMode.auto,
      highRiskAuto: true,
      riskResolver: (call) => 'critical',
    );
    final r = await gate.check(
      const ToolCall(id: '1', name: 'anything', args: {}),
      session,
    );
    expect(r.verdict, isNot(PermissionVerdict.allowed));
    expect(r.reason, contains('critical'));
    expect(gate.highRiskAutoAllowed, 0);
  });
}
