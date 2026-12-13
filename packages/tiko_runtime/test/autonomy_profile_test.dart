import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// docs/60 — uji Autonomy Profile ("autopilot terjaga").
///
/// Kontrak yang diverifikasi:
/// - default off: profil 'off' → semua helper mengembalikan perilaku lama;
/// - profil autopilot menyalakan paket fitur otonom dengan budget profil;
/// - operator menang: fitur yang diset eksplisit tidak ditimpa profil;
/// - godmode butuh dua lapis: profil autopilot ANDA `godmode: true`;
/// - fail-closed: nilai config invalid → fallback default, tidak throw;
/// - section `autonomy.*` TIDAK ada di whitelist REST config (operator-only).
void main() {
  group('AutonomyProfile (config default)', () {
    final (cfg, issues) = TikoConfig.parse('''
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
''');
    test('default off dua lapis', () {
      expect(issues.where((i) => i.fatal), isEmpty);
      expect(cfg.autonomy.profile, 'off');
      expect(cfg.autonomy.godmode, isFalse);
      expect(AutonomyProfile.active(cfg), isFalse);
      expect(AutonomyProfile.highRiskAuto(cfg), isFalse);
    });

    test('helper mengembalikan perilaku lama saat profil off', () {
      expect(AutonomyProfile.missionAutopilotConfig(cfg).enabled, isFalse);
      expect(AutonomyProfile.autotuneSettings(cfg).enabled, isFalse);
      expect(AutonomyProfile.teamReplanMax(cfg), 0);
      expect(AutonomyProfile.toolMakerPerDay(cfg), 2); // default autoMaxPerDay
    });
  });

  group('AutonomyProfile (profil autopilot)', () {
    final (cfg, issues) = TikoConfig.parse('''
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
autonomy:
  profile: autopilot
  godmode: true
  report_channel: "telegram:ops"
  max_missions_per_cycle: 3
  tool_maker_per_day: 8
  team_replan_max: 2
''');
    test('parse profil + budget', () {
      expect(issues.where((i) => i.fatal), isEmpty);
      expect(cfg.autonomy.profile, 'autopilot');
      expect(cfg.autonomy.godmode, isTrue);
      expect(cfg.autonomy.reportChannel, 'telegram:ops');
      expect(cfg.autonomy.maxMissionsPerCycle, 3);
      expect(cfg.autonomy.toolMakerPerDay, 8);
      expect(cfg.autonomy.teamReplanMax, 2);
      expect(AutonomyProfile.active(cfg), isTrue);
      expect(AutonomyProfile.highRiskAuto(cfg), isTrue);
    });

    test('autopilot menyalakan autopilot misi dengan budget profil', () {
      final m = AutonomyProfile.missionAutopilotConfig(cfg);
      expect(m.enabled, isTrue);
      expect(m.maxMissionsPerCycle, 3);
      expect(m.scanFirst, isTrue);
    });

    test('autopilot menyalakan autotune whitelist penuh', () {
      final s = AutonomyProfile.autotuneSettings(cfg);
      expect(s.enabled, isTrue);
      expect(s.teamReplan, isTrue);
      expect(s.teamMailbox, isTrue);
      expect(s.teamNested, isTrue);
      expect(s.teamVerifyConcurrent, isTrue);
      expect(s.planExecute, isTrue);
    });

    test('knob orkestra efektif naik via profil', () {
      expect(AutonomyProfile.teamReplanMax(cfg), 2);
      expect(AutonomyProfile.toolMakerPerDay(cfg), 8);
    });
  });

  group('AutonomyProfile (operator menang)', () {
    final (cfg, _) = TikoConfig.parse('''
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
autonomy:
  profile: autopilot
  godmode: true
autotune:
  enabled: true
  team_mailbox: false
agent:
  team_replan_max: 1
mission_autopilot:
  enabled: true
  max_missions_per_cycle: 5
tool_maker:
  auto_enabled: true
  auto_max_per_day: 4
''');
    test('mission_autopilot eksplisit menang atas profil', () {
      final m = AutonomyProfile.missionAutopilotConfig(cfg);
      expect(m.enabled, isTrue);
      expect(m.maxMissionsPerCycle, 5); // operator, bukan budget profil (2)
    });

    test('autotune eksplisit menang (team_mailbox false tetap false)', () {
      final s = AutonomyProfile.autotuneSettings(cfg);
      expect(s.enabled, isTrue);
      expect(s.teamMailbox, isFalse); // operator whitelist dipertahankan
      expect(s.teamReplan, isFalse);
    });

    test('team_replan_max operator menang', () {
      expect(AutonomyProfile.teamReplanMax(cfg), 1);
    });

    test('tool_maker auto eksplisit menang', () {
      expect(AutonomyProfile.toolMakerPerDay(cfg), 4);
    });
  });

  group('AutonomyProfile (fail-closed)', () {
    test('profile tidak dikenal → off; godmode tanpa profil → tidak aktif',
        () {
      final (cfg, _) = TikoConfig.parse('''
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
autonomy:
  profile: full_power
  godmode: true
''');
      expect(cfg.autonomy.profile, 'off');
      expect(AutonomyProfile.active(cfg), isFalse);
      // godmode butuh profil aktif — dua lapis.
      expect(AutonomyProfile.highRiskAuto(cfg), isFalse);
    });

    test('budget invalid → fallback default', () {
      final (cfg, _) = TikoConfig.parse('''
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
autonomy:
  profile: autopilot
  max_missions_per_cycle: 99
  tool_maker_per_day: -3
  team_replan_max: 7
''');
      expect(cfg.autonomy.maxMissionsPerCycle, 2);
      expect(cfg.autonomy.toolMakerPerDay, 6);
      expect(cfg.autonomy.teamReplanMax, 2);
    });

    test('section autonomy kosong → default', () {
      final (cfg, _) = TikoConfig.parse('''
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
autonomy:
''');
      expect(cfg.autonomy.profile, 'off');
      expect(cfg.autonomy.maxMissionsPerCycle, 2);
    });
  });

  group('AutonomyProfile (operator-only)', () {
    test('section autonomy.* TIDAK ada di whitelist REST config', () {
      // Kontrak keamanan docs/60: LLM/REST tidak boleh punya jalur
      // menaikkan otonomi sendiri — hanya file config operator.
      expect(
        AgentConfigApi.whitelist.keys.any((k) => k.startsWith('autonomy.')),
        isFalse,
      );
    });
  });
}
