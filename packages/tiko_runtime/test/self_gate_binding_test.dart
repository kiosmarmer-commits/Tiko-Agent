import 'package:agent_core/agent_core.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

/// Gate dalaman palsu: verdict tetap yang dapat diatur per skenario uji.
class _FixedGate implements PermissionGate {
  _FixedGate(this.verdict);

  PermissionVerdict verdict;
  int checks = 0;

  @override
  Future<PermissionResult> check(ToolCall call, Session session) async {
    checks++;
    return PermissionResult(verdict, reason: 'fixed');
  }
}

PermissionGate _denyGate() => _FixedGate(PermissionVerdict.denied);

ToolCall call(String name, [Map<String, dynamic> args = const {}]) =>
    ToolCall(id: 'call-$name-${_seq++}', name: name, args: args);

int _seq = 0;

Session session() => Session(id: 's', channel: 'test', userKey: 'u');

DomainCalibration badDomain(String tool, {int samples = 5}) {
  final cal = DomainCalibration();
  for (var i = 0; i < samples; i++) {
    cal.observe(tool, true);
  }
  return cal;
}

void main() {
  group('DomainCalibrationGate (fase 54 — keterikatan S10)', () {
    test('domain buruk: allowed dieskalasi menjadi needsConfirm', () async {
      final cal = badDomain('web_fetch');
      final gate = DomainCalibrationGate(
        inner: _FixedGate(PermissionVerdict.allowed),
        calibration: cal,
      );
      final verdict = await gate.check(call('web_fetch'), session());
      expect(verdict.verdict, PermissionVerdict.needsConfirm);
      expect(verdict.reason, contains('[KALIBRASI DOMAIN]'));
      expect(verdict.reason, contains('web_fetch'));
    });

    test('re-check pasca-approval (call.id sama) tidak mengulang eskalasi',
        () async {
      final cal = badDomain('web_fetch');
      final gate = DomainCalibrationGate(
        inner: _FixedGate(PermissionVerdict.allowed),
        calibration: cal,
      );
      final c = call('web_fetch');
      final first = await gate.check(c, session());
      expect(first.verdict, PermissionVerdict.needsConfirm);
      final again = await gate.check(c, session());
      expect(again.verdict, PermissionVerdict.allowed);
    });

    test('call.id berbeda pada domain yang sama tetap dieskalasi', () async {
      final cal = badDomain('web_fetch');
      final gate = DomainCalibrationGate(
        inner: _FixedGate(PermissionVerdict.allowed),
        calibration: cal,
      );
      expect(
        (await gate.check(call('web_fetch'), session())).verdict,
        PermissionVerdict.needsConfirm,
      );
      expect(
        (await gate.check(call('web_fetch'), session())).verdict,
        PermissionVerdict.needsConfirm,
      );
    });

    test('domain andal / tanpa sampel: passthrough (tidak pernah mengetat)',
        () async {
      final cal = DomainCalibration();
      for (var i = 0; i < 5; i++) {
        cal.observe('shell_run', false);
      }
      final gate = DomainCalibrationGate(
        inner: _FixedGate(PermissionVerdict.allowed),
        calibration: cal,
      );
      expect(
        (await gate.check(call('shell_run'), session())).verdict,
        PermissionVerdict.allowed,
      );
      expect(
        (await gate.check(call('web_fetch'), session())).verdict,
        PermissionVerdict.allowed,
      );
    });

    test('verdict needsConfirm/denied dari gate dalam tidak disentuh',
        () async {
      final cal = badDomain('web_fetch');
      final confirmGate = DomainCalibrationGate(
        inner: _FixedGate(PermissionVerdict.needsConfirm),
        calibration: cal,
      );
      expect(
        (await confirmGate.check(call('web_fetch'), session())).verdict,
        PermissionVerdict.needsConfirm,
      );
      final denyGate = DomainCalibrationGate(
        inner: _denyGate(),
        calibration: cal,
      );
      expect(
        (await denyGate.check(call('web_fetch'), session())).verdict,
        PermissionVerdict.denied,
      );
    });

    test('disabled: passthrough penuh meski domain buruk', () async {
      final gate = DomainCalibrationGate(
        inner: _FixedGate(PermissionVerdict.allowed),
        calibration: badDomain('web_fetch'),
        enabled: false,
      );
      expect(
        (await gate.check(call('web_fetch'), session())).verdict,
        PermissionVerdict.allowed,
      );
    });

    test('event calibration.gate_escalated bebas-konten tercatat', () async {
      final events = <(String, Map<String, dynamic>)>[];
      final gate = DomainCalibrationGate(
        inner: _FixedGate(PermissionVerdict.allowed),
        calibration: badDomain('web_fetch'),
        onEvent: (type, data) => events.add((type, data)),
      );
      await gate.check(call('web_fetch'), session());
      expect(events, hasLength(1));
      expect(events.single.$1, 'calibration.gate_escalated');
      expect(events.single.$2['tool'], 'web_fetch');
      expect(events.single.$2.containsKey('args'), isFalse);
    });
  });

  group('VoiEnforceGate (fase 54 — keterikatan S11)', () {
    test('di bawah limit beruntun: passthrough (tetap dieksekusi)', () async {
      final gate = VoiEnforceGate(
        inner: _FixedGate(PermissionVerdict.allowed),
        voi: VoiGate(),
        enabled: true,
        consecutiveLimit: 3,
      );
      final s = session();
      for (var i = 0; i < 2; i++) {
        final verdict = await gate.check(call('read_file'), s);
        expect(verdict.verdict, PermissionVerdict.allowed);
      }
    });

    test('panggilan ke-N tanpa deklarasi ditolak fail-closed dengan instruksi',
        () async {
      final gate = VoiEnforceGate(
        inner: _FixedGate(PermissionVerdict.allowed),
        voi: VoiGate(),
        enabled: true,
        consecutiveLimit: 3,
      );
      final s = session();
      await gate.check(call('read_file'), s);
      await gate.check(call('web_search'), s);
      final verdict = await gate.check(call('list_dir'), s);
      expect(verdict.verdict, PermissionVerdict.denied);
      expect(verdict.reason, contains('[VOI GATE]'));
      expect(verdict.reason, contains('deklarasi'));
    });

    test('counter reset setelah blok — panggilan berikutnya lewat lagi',
        () async {
      final gate = VoiEnforceGate(
        inner: _FixedGate(PermissionVerdict.allowed),
        voi: VoiGate(),
        enabled: true,
        consecutiveLimit: 2,
      );
      final s = session();
      await gate.check(call('read_file'), s);
      final blocked = await gate.check(call('read_file'), s);
      expect(blocked.verdict, PermissionVerdict.denied);
      final next = await gate.check(call('read_file'), s);
      expect(next.verdict, PermissionVerdict.allowed);
    });

    test('deklarasi VOI mereset streak beruntun', () async {
      final gate = VoiEnforceGate(
        inner: _FixedGate(PermissionVerdict.allowed),
        voi: VoiGate(),
        enabled: true,
        consecutiveLimit: 2,
      );
      final s = session();
      await gate.check(call('read_file'), s);
      final declared = await gate.check(
        call('read_file', {'voi': 'memutuskan skema penyimpanan utama'}),
        s,
      );
      expect(declared.verdict, PermissionVerdict.allowed);
      final next = await gate.check(call('read_file'), s);
      expect(next.verdict, PermissionVerdict.allowed);
    });

    test('tool non-eksplorasi tidak dihitung', () async {
      final gate = VoiEnforceGate(
        inner: _FixedGate(PermissionVerdict.allowed),
        voi: VoiGate(),
        enabled: true,
        consecutiveLimit: 2,
      );
      final s = session();
      await gate.check(call('shell_run'), s);
      await gate.check(call('shell_run'), s);
      await gate.check(call('write_file'), s);
      expect(
        (await gate.check(call('read_file'), s)).verdict,
        PermissionVerdict.allowed,
      );
    });

    test('streak per sesi terpisah (isolasi antar sesi)', () async {
      final gate = VoiEnforceGate(
        inner: _FixedGate(PermissionVerdict.allowed),
        voi: VoiGate(),
        enabled: true,
        consecutiveLimit: 2,
      );
      await gate.check(
        call('read_file'),
        Session(id: 's1', channel: 'test', userKey: 'u'),
      );
      final s2 = Session(id: 's2', channel: 'test', userKey: 'u');
      expect(
        (await gate.check(call('read_file'), s2)).verdict,
        PermissionVerdict.allowed,
      );
    });

    test('verdict denied dari gate dalam tidak pernah dilonggarkan', () async {
      final gate = VoiEnforceGate(
        inner: _denyGate(),
        voi: VoiGate(),
        enabled: true,
        consecutiveLimit: 2,
      );
      final s = session();
      await gate.check(call('read_file'), s);
      expect(
        (await gate.check(call('read_file', {'voi': 'deklarasi cukup panjang'}),
                s))
            .verdict,
        PermissionVerdict.denied,
      );
    });

    test('disabled (default config): passthrough penuh', () async {
      final gate = VoiEnforceGate(
        inner: _FixedGate(PermissionVerdict.allowed),
        voi: VoiGate(),
      );
      final s = session();
      for (var i = 0; i < 10; i++) {
        expect(
          (await gate.check(call('read_file'), s)).verdict,
          PermissionVerdict.allowed,
        );
      }
    });

    test('event voi.blocked tercatat sekali per blok', () async {
      final events = <String>[];
      final gate = VoiEnforceGate(
        inner: _FixedGate(PermissionVerdict.allowed),
        voi: VoiGate(),
        enabled: true,
        consecutiveLimit: 2,
        onEvent: (type, data) => events.add(type),
      );
      final s = session();
      await gate.check(call('read_file'), s);
      await gate.check(call('read_file'), s);
      await gate.check(call('read_file'), s);
      expect(events, ['voi.blocked']);
    });
  });

  group('Komposisi gate (fase 54)', () {
    test('kalibrasi mengetatkan dulu, VOI memotong di luar', () async {
      final cal = badDomain('web_fetch');
      final voi = VoiGate();
      final composed = VoiEnforceGate(
        inner: DomainCalibrationGate(
          inner: _FixedGate(PermissionVerdict.allowed),
          calibration: cal,
        ),
        voi: voi,
        enabled: true,
        consecutiveLimit: 2,
      );
      final s = session();
      final first = await composed.check(call('web_fetch'), s);
      expect(first.verdict, PermissionVerdict.needsConfirm);
      final second = await composed.check(call('web_fetch'), s);
      expect(second.verdict, PermissionVerdict.denied);
      final approvedCall = call(
        'web_fetch',
        {'reason': 'membandingkan dua endpoint kandidat'},
      );
      final declared = await composed.check(approvedCall, s);
      // Deklarasi mereset streak VOI, tapi kalibrasi tetap mengetatkan
      // (domain buruk) — allowed baru setelah approval user (call.id sama).
      expect(declared.verdict, PermissionVerdict.needsConfirm);
      final recheck = await composed.check(approvedCall, s);
      expect(recheck.verdict, PermissionVerdict.allowed);
    });
  });
}
