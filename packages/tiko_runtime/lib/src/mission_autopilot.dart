part of 'tiko_runtime.dart';

/// F18 (docs/15 §19) — mission autopilot: loop otonom periodik yang
/// menutup rantai sinyal → misi → eksekusi tanpa pemicu manual maupun
/// job terjadwal. Satu [Timer.periodic] runtime (pola [IdleCompaction]):
///
/// - **Fail-closed:** default `enabled: false`; tick kosong bila disabled.
/// - **Hormati ESTOP:** sentinel engaged → tick di-skip (pekerjaan latar
///   tidak boleh berjalan saat operator menahan sistem).
/// - **Single-flight:** tick yang tumpang tindih di-skip (turn eksekusi
///   bisa berjalan menit-menit).
/// - **Bounded:** maks [MissionAutopilotConfig.maxMissionsPerCycle] kartu
///   per tick; berhenti lebih awal bila tidak ada kartu yang bisa
///   diklaim/dikerjakan (`report.ok == false`).
/// - **Never-raises:** kegagalan scan/eksekusi jadi event dan counter,
///   tick berikutnya tetap berjalan.
class MissionAutopilotEngine {
  MissionAutopilotEngine({
    required this.config,
    required this.events,
    required this.scan,
    required this.execute,
    bool Function()? pausedOf,
  }) : _pausedOf = pausedOf ?? (() => false);

  final MissionAutopilotConfig config;
  final EventBus events;

  /// Mission scan (usulkan kartu misi baru dari sinyal).
  final Future<MissionScanReport> Function() scan;

  /// Eksekusi satu kartu misi (klaim atomik → turn → mutasi kartu).
  final Future<MissionExecuteReport> Function({String? cardId}) execute;

  /// True bila autopilot harus menahan diri (mis. ESTOP engaged).
  final bool Function() _pausedOf;

  Timer? _timer;
  bool _running = false;
  bool _closed = false;

  /// F19 — jeda manual dari operator (REST/tool), terpisah dari ESTOP:
  /// ESTOP menahan SEMUA pekerjaan latar, pause hanya loop autopilot.
  bool _userPaused = false;

  /// Jeda loop (tick di-skip sampai [resume]); idempotent.
  void pause() {
    _userPaused = true;
    events.emit('mission.autopilot_paused', {});
  }

  /// Lanjutkan loop; idempotent.
  void resume() {
    _userPaused = false;
    events.emit('mission.autopilot_resumed', {});
  }

  bool get paused => _userPaused;

  int ticks = 0;
  int skipped = 0;
  int scans = 0;
  int proposed = 0;
  int executed = 0;
  int failed = 0;

  void start() {
    if (_closed || _timer != null) return;
    if (!config.enabled || config.intervalSec <= 0) return;
    _timer = Timer.periodic(
      Duration(seconds: config.intervalSec.clamp(60, 86400)),
      (_) => unawaited(runTick()),
    );
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() {
    _closed = true;
    stop();
  }

  /// Jalankan satu siklus sekarang (uji + pemicu manual); aman dipanggil
  /// kapan pun — siklus ganda yang tumpang tindih di-skip.
  Future<Map<String, dynamic>> runTick() async {
    if (_running || _closed) {
      skipped++;
      return {'skipped': true, 'reason': 'busy'};
    }
    if (!config.enabled || config.intervalSec <= 0) {
      return {'skipped': true, 'reason': 'disabled'};
    }
    if (_userPaused) {
      skipped++;
      events.emit('mission.autopilot_tick', {
        'skipped': 'paused',
      });
      return {'skipped': true, 'reason': 'paused'};
    }
    if (_pausedOf()) {
      skipped++;
      events.emit('mission.autopilot_tick', {
        'skipped': 'estop_engaged',
      });
      return {'skipped': true, 'reason': 'estop_engaged'};
    }
    _running = true;
    ticks++;
    var executedThisTick = 0;
    var failedThisTick = 0;
    try {
      if (config.scanFirst) {
        try {
          final report = await scan();
          scans++;
          proposed += report.addedCardIds.length;
        } catch (e) {
          events.emit('mission.autopilot_tick', {
            'scan_error': '$e',
          });
        }
      }
      final cap = config.maxMissionsPerCycle.clamp(1, 5);
      for (var i = 0; i < cap; i++) {
        final MissionExecuteReport report;
        try {
          report = await execute();
        } catch (e) {
          failedThisTick++;
          failed++;
          events.emit('mission.autopilot_tick', {
            'execute_error': '$e',
          });
          break;
        }
        if (!report.ok) break; // tidak ada kartu / klaim gagal → berhenti
        if (report.success) {
          executedThisTick++;
          executed++;
        } else {
          failedThisTick++;
          failed++;
        }
      }
    } finally {
      _running = false;
    }
    events.emit('mission.autopilot_tick', {
      'executed': executedThisTick,
      'failed': failedThisTick,
    });
    return {
      'skipped': false,
      'executed': executedThisTick,
      'failed': failedThisTick,
    };
  }

  Map<String, dynamic> snapshot() => {
        'enabled': config.enabled,
        'interval_sec': config.intervalSec,
        'max_missions_per_cycle': config.maxMissionsPerCycle,
        'scan_first': config.scanFirst,
        'paused': _userPaused,
        'ticks': ticks,
        'skipped': skipped,
        'scans': scans,
        'proposed': proposed,
        'executed': executed,
        'failed': failed,
        'running': _running,
      };
}
