/// Fase 50 — pemicu otonom ToolMakerPipeline (LATM auto-trigger).
///
/// Melengkapi pipeline tool_maker Fase 37 yang sampai sekarang hanya bisa
/// dipanggil manual (tool `tool_maker`). Gap audit 2026-12: tidak ada
/// mekanisme yang **memicu otomatis** pembuatan tool ketika agent berulang
/// kali membentur kebutuhan tool yang tidak ada (missed tool) atau error
/// tool yang sama — pola yang di litatur diatasi lewat tool creation
/// otonom (LATM, CREATOR, SkillWeaver).
///
/// Desain (konsisten konvensi repo):
/// - **Default off** (`tool_maker.auto_enabled: false`) — auto-trigger
///   memanggil LLM maker + meng-install tool nyata, sehingga sama seperti
///   fitur LLM-heavy lain (group_chat, routine) tidak menyala diam-diam.
/// - **Fail-closed terhadap pipeline**: pemicu hanya memanggil
///   [ToolMakerPipeline.make] yang sudah fail-closed (contract tests wajib
///   lulus sebelum install); kegagalan maker tidak pernah mematikan turn.
/// - **Budget & cooldown**: maksimum N instalasi otonom per hari dan
///   cooldown per-signature — satu signature hanya dicoba sekali per
///   cooldown, tanpa duplikasi percobaan.
/// - **Never-raises**: observe() sinkron dan tidak pernah melempar;
///   make() async dijalankan dalam guard try/catch penuh + event telemetry
///   bebas-konten (hanya nama tool/signature, tidak pernah isi error user).
library;

import 'dart:async';

import 'event_bus.dart';
import 'tool_maker_pipeline.dart';

/// Konfigurasi pemicu otonom tool maker.
class ToolMakerAutoConfig {
  const ToolMakerAutoConfig({
    this.enabled = false,
    this.missedToolThreshold = 3,
    this.toolErrorThreshold = 5,
    this.cooldownMinutes = 360,
    this.maxPerDay = 2,
    this.maxTaskChars = 600,
    this.maxTrackedSignatures = 64,
  })  : assert(missedToolThreshold >= 2 && missedToolThreshold <= 20),
        assert(toolErrorThreshold >= 2 && toolErrorThreshold <= 50),
        assert(cooldownMinutes >= 1 && cooldownMinutes <= 60 * 24 * 7),
        assert(maxPerDay >= 1 && maxPerDay <= 20),
        assert(maxTaskChars >= 100 && maxTaskChars <= 4000),
        assert(maxTrackedSignatures >= 8 && maxTrackedSignatures <= 512);

  /// Default off — sama dengan konvensi fitur LLM-heavy lain.
  final bool enabled;

  /// Berapa kali tool TIDAK TERDAFTAR dengan nama sama sebelum pemicu.
  final int missedToolThreshold;

  /// Berapa kali tool TERDAFTAR error dengan nama sama sebelum pemicu.
  final int toolErrorThreshold;

  /// Jeda minimum antara dua percobaan untuk signature yang sama.
  final int cooldownMinutes;

  /// Batas instalasi otonom per hari (kalender UTC).
  final int maxPerDay;

  /// Batas panjang deskripsi task yang dikirim ke maker.
  final int maxTaskChars;

  /// Batas jumlah signature yang dilacak (anti kebocoran memori).
  final int maxTrackedSignatures;
}

/// Laporan satu percobaan pemicu otonom (untuk telemetri/test).
class ToolMakerAutoAttempt {
  ToolMakerAutoAttempt({
    required this.signature,
    required this.kind,
    required this.startedAt,
  });

  /// `missed:<nama>` atau `error:<nama>`.
  final String signature;

  /// 'missed' (tool tidak terdaftar) atau 'error' (tool error berulang).
  final String kind;

  final DateTime startedAt;

  /// Laporan pipeline bila make() selesai; null bila sedang berjalan.
  ToolMakerReport? report;
}

/// Pemicu otonom: mengamati hasil tool call (dipanggil dari audit hook
/// runtime) dan memicu [ToolMakerPipeline.make] saat pola terpenuhi.
class ToolMakerAutoTrigger {
  ToolMakerAutoTrigger({
    required this.pipeline,
    this.config = const ToolMakerAutoConfig(),
    this.events,
    DateTime Function()? now,
  }) : _now = now ?? (() => DateTime.now().toUtc());

  final ToolMakerPipeline pipeline;
  final ToolMakerAutoConfig config;
  final EventBus? events;
  final DateTime Function() _now;

  final Map<String, int> _counts = {};
  final Map<String, String> _lastDetails = {};
  final Map<String, DateTime> _lastAttempt = {};
  final List<ToolMakerAutoAttempt> _attempts = [];
  DateTime _dayKey = DateTime.utc(0);
  int _madeToday = 0;

  /// Counter per signature (missed/error) — untuk introspeksi/test.
  Map<String, int> get counts => Map.unmodifiable(_counts);

  /// Semua percobaan yang pernah dimulai (tertua → terbaru).
  List<ToolMakerAutoAttempt> get attempts => List.unmodifiable(_attempts);

  /// Panggil untuk SETIAP tool call yang dieksekusi/ditolak di runtime.
  /// Tidak pernah melempar; sinyal hanya dihitung bila config enabled.
  void observe({
    required String toolName,
    required bool toolExists,
    required bool isError,
    String? errorDetail,
  }) {
    try {
      if (!config.enabled) return;
      final name = toolName.trim();
      if (name.isEmpty || name.length > 64) return;
      if (name.startsWith('made_')) return;
      final String signature;
      final int threshold;
      if (!toolExists) {
        signature = 'missed:$name';
        threshold = config.missedToolThreshold;
      } else if (isError) {
        signature = 'error:$name';
        threshold = config.toolErrorThreshold;
      } else {
        return;
      }
      _lastDetails[signature] = _redactDetail(errorDetail);
      final next = (_counts[signature] ?? 0) + 1;
      _counts[signature] = next;
      _trimSignatures();
      if (next < threshold) return;
      _maybeFire(signature, name, signature.startsWith('missed:') ? 'missed' : 'error');
    } catch (_) {
      // best-effort: pemicu tidak pernah mematikan turn agent.
    }
  }

  String _redactDetail(String? raw) {
    final detail = (raw ?? '').replaceAll('\n', ' ').trim();
    final cut = detail.length > 200 ? detail.substring(0, 200) : detail;
    return cut;
  }

  void _trimSignatures() {
    if (_counts.length <= config.maxTrackedSignatures) return;
    final oldest = _counts.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    for (final e in oldest.take(_counts.length - config.maxTrackedSignatures)) {
      _counts.remove(e.key);
      _lastDetails.remove(e.key);
    }
  }

  void _rollDay() {
    final day = DateTime.utc(_now().year, _now().month, _now().day);
    if (day != _dayKey) {
      _dayKey = day;
      _madeToday = 0;
    }
  }

  bool _coolingDown(String signature) {
    final last = _lastAttempt[signature];
    if (last == null) return false;
    return _now().difference(last) < Duration(minutes: config.cooldownMinutes);
  }

  void _maybeFire(String signature, String toolName, String kind) {
    if (_coolingDown(signature)) return;
    _rollDay();
    if (_madeToday >= config.maxPerDay) {
      events?.emit('tool_maker.auto_skipped', {
        'signature': signature,
        'reason': 'daily_budget',
      });
      return;
    }
    final detail = _lastDetails[signature] ?? '';
    final task = _taskPrompt(kind, toolName, detail);
    _lastAttempt[signature] = _now();
    _madeToday++;
    final attempt = ToolMakerAutoAttempt(
      signature: signature,
      kind: kind,
      startedAt: _now(),
    );
    _attempts.add(attempt);
    events?.emit('tool_maker.auto_trigger', {
      'signature': signature,
      'kind': kind,
    });
    unawaited(_runMake(attempt, task));
  }

  String _taskPrompt(String kind, String toolName, String detail) {
    final kindText = kind == 'missed'
        ? 'Agent berulang kali memanggil tool "$toolName" yang TIDAK terdaftar.'
        : 'Agent berulang kali memanggil tool "$toolName" dan selalu gagal.';
    final tail = detail.isEmpty
        ? ''
        : ' Contoh pesan error (terpotong): $detail';
    var task = '$kindText Rancang SATU tool reusable yang mengatasi kebutuhan '
        'tersebut secara aman (sandbox, tanpa rahasia).$tail';
    if (task.length > config.maxTaskChars) {
      task = task.substring(0, config.maxTaskChars);
    }
    return task;
  }

  Future<void> _runMake(ToolMakerAutoAttempt attempt, String task) async {
    ToolMakerReport? report;
    try {
      report = await pipeline.make(task: task);
    } catch (e) {
      report = ToolMakerReport(
        ok: false,
        task: task,
        error: 'auto trigger make gagal: $e',
        reason: 'auto',
      );
    }
    attempt.report = report;
    events?.emit('tool_maker.auto_result', {
      'signature': attempt.signature,
      'ok': report.ok,
      if (report.toolName != null) 'tool': report.toolName,
      'reason': report.reason ?? '',
    });
  }
}
