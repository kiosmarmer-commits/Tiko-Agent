part of 'tiko_runtime.dart';

/// F19 (docs/15 §20) — kebijakan retensi sinyal misi (anti-churn otonom).
///
/// Sinyal kegagalan lama (mis. kartu kanban `failed` yang tak kunjung
/// diperbaiki) di-scan ulang di setiap siklus; tanpa kebijakan, autopilot
/// (F18) bisa mengusulkan misi tindak lanjut tanpa batas untuk masalah yang
/// sama — churn yang membakar kredit. Store ini mencatat per sinyal
/// (`kind|source`): berapa kartu sudah ditambahkan saat sinyal hadir
/// (`added`) dan kapan terakhir (`last_add_ms`); scan memakainya untuk
/// memblokir sinyal yang over-cap atau sedang dalam cooldown.
///
/// Atribusi konservatif: SATU kartu ditambahkan → SEMUA sinyal yang hadir
/// pada scan itu dihitung. Over-count berarti lebih sedikit re-proposal —
/// arah yang aman untuk ekonomi kredit. Persist atomik (tmp+rename);
/// never-raises: file hilang/rusak → mulai kosong.
class MissionRetentionStore {
  MissionRetentionStore({
    required this.persistPath,
    required this.policy,
    EventBus? events,
  }) : _events = events;

  final String persistPath;
  final MissionRetentionCfg policy;
  final EventBus? _events;

  /// Entri tanpa aktivitas selama ini dianggap basi dan dibuang saat gate
  /// (self-healing: sumber yang sudah lama tidak menimbulkan sinyal →
  /// kebijakan mulai segar lagi bila suatu saat muncul kembali).
  static const staleAfterMs = 14 * 24 * 3600 * 1000;

  Map<String, Map<String, dynamic>> _state = {};
  bool _loaded = false;

  /// Kunci state per sinyal; source di-clamp agar kunci terkendali.
  static String keyOf(String kind, String source) {
    final s = source.trim().replaceAll('\n', ' ');
    return '$kind|${s.length > 120 ? s.substring(0, 120) : s}';
  }

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = await File(persistPath).readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        _state = decoded.map<String, Map<String, dynamic>>(
          (k, v) => MapEntry(
            '$k',
            v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{},
          ),
        );
      }
    } catch (_) {
      _state = {}; // best-effort — file belum ada / rusak → mulai kosong
    }
  }

  Future<void> _persist() async {
    try {
      final file = File(persistPath);
      await Directory(p.dirname(persistPath)).create(recursive: true);
      final tmp =
        '$persistPath.${DateTime.now().microsecondsSinceEpoch}.${_runtimeTmpSeq++}.tmp';
      await file.writeAsString(jsonEncode(_state), flush: true);
      await File(tmp).rename(persistPath);
    } catch (_) {
      // best-effort — kegagalan persist tidak boleh menggagalkan scan
    }
  }

  /// Saring sinyal: buang yang over-cap atau dalam cooldown. Sekaligus GC
  /// entri basi dan eskalasi sekali per sumber saat transisi ke over-cap.
  /// Returns (sinyal lolos, daftar kunci diblokir + alasan).
  Future<RetentionGate> gate(List<MissionSignal> signals) async {
    if (!policy.enabled) return RetentionGate(signals, const []);
    await _ensureLoaded();
    final cap = policy.maxFollowupsPerSource.clamp(0, 20);
    final cooldownMs = policy.cooldownSec.clamp(0, 604800) * 1000;
    final now = DateTime.now().millisecondsSinceEpoch;
    final allowed = <MissionSignal>[];
    final blocked = <String>[];
    var mutated = false;
    for (final s in signals) {
      final key = MissionRetentionStore.keyOf(s.kind, s.source);
      final entry = _state[key];
      final added = (entry?['added'] as num?)?.toInt() ?? 0;
      final lastAdd = (entry?['last_add_ms'] as num?)?.toInt() ?? 0;
      if (added >= cap) {
        blocked.add('$key: cap $cap tindak lanjut tercapai');
        if (entry != null && entry['notified_at_ms'] == null) {
          entry['notified_at_ms'] = now;
          mutated = true;
          _events?.emit('mission.quarantined', {
            'key': key,
            'kind': s.kind,
            'source': s.source,
            'added': added,
          });
        }
        continue;
      }
      if (cooldownMs > 0 && lastAdd > 0 && now - lastAdd < cooldownMs) {
        blocked.add('$key: cooldown ${policy.cooldownSec}s');
        continue;
      }
      allowed.add(s);
    }
    final staleKeys = _state.entries
        .where((e) {
          final lastAdd = (e.value['last_add_ms'] as num?)?.toInt() ?? 0;
          return lastAdd > 0 && now - lastAdd > staleAfterMs;
        })
        .map((e) => e.key)
        .toList();
    for (final k in staleKeys) {
      _state.remove(k);
      mutated = true;
    }
    if (mutated) await _persist();
    return RetentionGate(allowed, blocked);
  }

  /// Catat: scan menambahkan >= 1 kartu → semua [present] dihitung
  /// (atribusi konservatif, lihat doc class).
  Future<void> recordAdded(List<MissionSignal> present) async {
    if (!policy.enabled || present.isEmpty) return;
    await _ensureLoaded();
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final s in present) {
      final key = MissionRetentionStore.keyOf(s.kind, s.source);
      final entry = _state[key] ?? <String, dynamic>{'added': 0, 'last_add_ms': 0};
      entry['added'] = ((entry['added'] as num?)?.toInt() ?? 0) + 1;
      entry['last_add_ms'] = now;
      _state[key] = entry;
    }
    await _persist();
  }

  Map<String, dynamic> snapshot() => {
        'enabled': policy.enabled,
        'max_followups_per_source': policy.maxFollowupsPerSource,
        'cooldown_sec': policy.cooldownSec,
        'tracked': _state.length,
      };

  /// Daftar entri kebijakan (untuk tool/REST — observability), terbaru dulu.
  Future<List<Map<String, dynamic>>> entries() async {
    await _ensureLoaded();
    final out = _state.entries.map((e) {
      final v = e.value;
      return {
        'key': e.key,
        'added': (v['added'] as num?)?.toInt() ?? 0,
        'last_add_ms': (v['last_add_ms'] as num?)?.toInt() ?? 0,
        'notified': v['notified_at_ms'] != null,
      };
    }).toList();
    out.sort((a, b) =>
        (b['last_add_ms'] as int).compareTo(a['last_add_ms'] as int));
    return out;
  }

  /// Reset kebijakan: satu kunci atau semua; returns jumlah entri dihapus.
  Future<int> reset({String? key}) async {
    await _ensureLoaded();
    if (key == null || key.isEmpty) {
      final n = _state.length;
      _state = {};
      await _persist();
      return n;
    }
    final removed = _state.remove(key) != null ? 1 : 0;
    await _persist();
    return removed;
  }
}

/// Hasil gerbang retensi: sinyal yang lolos + kunci yang diblokir.
class RetentionGate {
  const RetentionGate(this.allowed, this.blocked);

  final List<MissionSignal> allowed;
  final List<String> blocked;
}
