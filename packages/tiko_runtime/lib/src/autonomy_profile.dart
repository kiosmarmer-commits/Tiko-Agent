import 'feature_autotune.dart';
import 'tiko_config.dart';

/// docs/60 — Autonomy Profile ("autopilot terjaga").
///
/// Resolver murni atas [TikoConfig.autonomy]: satu keputusan operator
/// (`autonomy.profile: autopilot`) menentukan nilai efektif seluruh fitur
/// otonom tanpa memutasi config. Semua helper di sini adalah fungsi murni
/// (deterministik, tanpa state) sehingga mudah dites dan aman dipanggil
/// dari titik wiring mana pun.
///
/// Konvensi repo:
/// - **Fail-closed**: profil off → semua helper mengembalikan perilaku
///   lama persis (nol regresi); `godmode` hanya aktif bila profil aktif.
/// - **Operator menang**: fitur yang sudah diset eksplisit via config
///   tidak ditimpa (helper hanya mengisi yang masih off/default).
/// - **Bukan tak terbatas**: budget profil lebih longgar dari default
///   tapi tetap ter-clamp; ESTOP/cooldown/circuit breaker tak tersentuh.
/// - **Deny-list kredensial**: tool `secret_broker` TIDAK PERNAH auto
///   walau godmode (hard-coded di `MatrixPermissionGate`).
library;

class AutonomyProfile {
  AutonomyProfile._();

  /// True bila profil autopilot aktif (`autonomy.profile: autopilot`).
  static bool active(TikoConfig cfg) => cfg.autonomy.profile == 'autopilot';

  /// True bila tool high-risk boleh auto di gate izin. Butuh dua lapis:
  /// profil autopilot ANDA `autonomy.godmode: true` (operator-only).
  static bool highRiskAuto(TikoConfig cfg) => active(cfg) && cfg.autonomy.godmode;

  /// Config autopilot misi efektif: bila profil aktif dan operator tidak
  /// meng-enable eksplisit, profil menyalakannya dengan budget profil.
  /// Bila operator sudah enable (atau profil off) → config apa adanya.
  static MissionAutopilotConfig missionAutopilotConfig(TikoConfig cfg) {
    final base = cfg.missionAutopilot;
    if (base.enabled || !active(cfg)) return base;
    return MissionAutopilotConfig(
      enabled: true,
      intervalSec: base.intervalSec,
      maxMissionsPerCycle:
          cfg.autonomy.maxMissionsPerCycle.clamp(1, 5).toInt(),
      scanFirst: base.scanFirst,
    );
  }

  /// Auto-tune settings efektif: profil aktif → whitelist penuh fitur
  /// non-keamanan; operator yang sudah menyalakan auto-tune tetap menang
  /// (settings-nya dipakai apa adanya, termasuk budgetnya).
  static AutoTuneSettings autotuneSettings(TikoConfig cfg) {
    final base = AutoTuneSettings.fromCfg(cfg.autoTune);
    if (!active(cfg) || base.enabled) return base;
    return AutoTuneSettings(
      enabled: true,
      teamReplan: true,
      teamMailbox: true,
      teamNested: true,
      teamVerifyConcurrent: true,
      planExecute: true,
      maxActivationsPerSession: base.maxActivationsPerSession,
      cooldownSec: base.cooldownSec,
      teamReplanMaxElevated: base.teamReplanMaxElevated,
    );
  }

  /// `maxReplans` orkestra efektif: config operator menang bila > 0;
  /// bila 0 dan profil aktif → pakai budget profil (clamp 1..2).
  static int teamReplanMax(TikoConfig cfg) {
    if (cfg.teamReplanMax > 0) return cfg.teamReplanMax;
    return active(cfg) ? cfg.autonomy.teamReplanMax.clamp(1, 2).toInt() : 0;
  }

  /// Budget tool-maker auto per hari: config operator (bila auto_enabled
  /// eksplisit) menang; profil pakai budget profil.
  static int toolMakerPerDay(TikoConfig cfg) {
    if (cfg.toolMaker.autoEnabled) return cfg.toolMaker.autoMaxPerDay;
    return active(cfg)
        ? cfg.autonomy.toolMakerPerDay.clamp(1, 20).toInt()
        : cfg.toolMaker.autoMaxPerDay;
  }
}
