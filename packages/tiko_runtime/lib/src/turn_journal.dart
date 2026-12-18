import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

int _tmpSeq = 0;

/// Jurnal eksekusi tool yang durabel (A1, docs/35 §2): append-only JSONL
/// per tool-call dengan pasangan `begin`/`end` ala durable execution
/// (Temporal/Inngest, 2025–2026). Bila daemon crash di tengah eksekusi tool,
/// entri `begin` tanpa pasangan `end` tetap ada di disk dan terdeteksi saat
/// restart — agent (atau operator) bisa melihat aksi mana yang terputus.
///
/// Prinsip (AGENTS.md):
/// - **Bebas-konten**: jurnal TIDAK menyimpan argumen maupun hasil tool —
///   hanya nama tool, hash args pendek, session/turn id, status, durasi.
/// - **Never-raises**: kegagalan disk/I/O tidak pernah mengubah hasil turn;
///   penulisan best-effort dan pembacaan file korup menghasilkan daftar
///   kosong (fail-closed), bukan exception.
/// - **Append-only + rotasi**: entri tidak pernah ditulis ulang; rotasi
///   memotong file dari depan (rewrite atomik tmp+rename) bila melebihi batas.
class TurnJournal {
  TurnJournal({required this.path, this.maxBytes = 1 << 20});

  final String path;
  final int maxBytes;

  bool _rotating = false;

  /// Entri jurnal hasil pembacaan file.
  static TurnJournalEntry _parseLine(String line) {
    final raw = jsonDecode(line) as Map<String, dynamic>;
    return TurnJournalEntry(
      id: raw['id'] as String? ?? '',
      kind: raw['type'] as String? ?? '',
      sessionId: raw['session'] as String?,
      turnId: raw['turn'] as String?,
      tool: raw['tool'] as String?,
      argsHash: raw['args_hash'] as String?,
      ok: raw['ok'] as bool?,
      durationMs: raw['duration_ms'] as int?,
      errorKind: raw['error_kind'] as String?,
      resumedIds: (raw['resumed'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      ts: raw['ts'] as String? ?? '',
    );
  }

  List<TurnJournalEntry> _readAll() {
    final file = File(path);
    if (!file.existsSync()) return const [];
    try {
      final lines = file
          .readAsLinesSync()
          .where((l) => l.trim().isNotEmpty)
          .toList(growable: false);
      final parsed = <TurnJournalEntry>[];
      for (final line in lines) {
        // best-effort — baris korup (tulis setengah saat crash) dilewati.
        final entry = _parseLineOrNull(line);
        if (entry != null) parsed.add(entry);
      }
      return parsed;
    } catch (_) {
      return const []; // best-effort — file tak terbaca = jurnal kosong.
    }
  }

  /// Null bila baris korup — pemanggil melewatinya.
  static TurnJournalEntry? _parseLineOrNull(String line) {
    try {
      return _parseLine(line);
    } catch (_) {
      return null;
    }
  }

  void _append(Map<String, dynamic> record) {
    if (_rotating) return; // best-effort — rotasi sedang berjalan.
    try {
      final file = File(path);
      file.parent.createSync(recursive: true);
      final line = jsonEncode(record..['ts'] = _nowIso());
      var mode = FileMode.append;
      if (file.existsSync() && file.lengthSync() >= maxBytes) {
        _rotate();
        mode = FileMode.write;
      }
      File(path).writeAsStringSync('$line\n', mode: mode, flush: true);
    } catch (_) {
      // best-effort — jurnal tidak pernah menggagalkan eksekusi tool.
    }
  }

  /// Rotasi: simpan maksimal setengah kapasitas entri terakhir via rewrite
  /// atomik (tmp + rename). Never-raises.
  void _rotate() {
    _rotating = true;
    try {
      final keep =
          _readAll().skip(_readAll().length ~/ 2).toList(growable: false);
      final tmp =
        '$path.${DateTime.now().microsecondsSinceEpoch}.${_tmpSeq++}.tmp';
      File(tmp).writeAsStringSync(
        [for (final e in keep) jsonEncode(e.toJson())].join('\n'),
        flush: true,
      );
      File(tmp).renameSync(path);
    } catch (_) {
      // best-effort — bila rewrite gagal, file lama tetap utuh.
    } finally {
      _rotating = false;
    }
  }

  static String _nowIso() => DateTime.now().toUtc().toIso8601String();

  /// Tulis entri `begin` sebelum tool dieksekusi; kembalikan id jurnal.
  String beginTool({
    required String sessionId,
    required String turnId,
    required ToolCall call,
  }) {
    final id = 'j${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
        '${call.id.hashCode.toRadixString(36)}';
    _append({
      'type': 'begin',
      'id': id,
      'session': sessionId,
      'turn': turnId,
      'tool': call.name,
      'args_hash': call.argsHash,
    });
    return id;
  }

  /// Tulis entri `end` setelah tool selesai (sukses, gagal, atau lempar).
  void endTool({
    required String id,
    required bool ok,
    required int durationMs,
    String? errorKind,
  }) {
    _append({
      'type': 'end',
      'id': id,
      'ok': ok,
      'duration_ms': durationMs,
      if (errorKind != null) 'error_kind': errorKind,
    });
  }

  /// Tandai entri terputus sebagai sudah ditinjau/dilanjutkan (append-only:
  /// menulis rekaman `resume`, bukan mengubah entri lama).
  void markResumed(List<String> ids) {
    if (ids.isEmpty) return;
    _append({'type': 'resume', 'id': 'r$_nowIso()', 'resumed': ids});
  }

  /// Semua entri `begin` tanpa pasangan `end` — aksi yang terputus akibat
  /// crash/restart. Hasil selalu konsisten walau file korup sebagian.
  List<TurnJournalEntry> unfinished() {
    final entries = _readAll();
    final begun = <String, TurnJournalEntry>{};
    final ended = <String>{};
    final resumed = <String>{};
    for (final e in entries) {
      switch (e.kind) {
        case 'begin':
          begun[e.id] = e;
        case 'end':
          ended.add(e.id);
        case 'resume':
          resumed.addAll(e.resumedIds);
      }
    }
    return [
      for (final entry in begun.values)
        if (!ended.contains(entry.id) && !resumed.contains(entry.id)) entry
    ];
  }

  /// N entri terakhir (terbaru duluan) untuk tampilan status/tool.
  List<TurnJournalEntry> recent([int limit = 20]) {
    final entries = _readAll().toList(growable: false);
    final out = <TurnJournalEntry>[];
    for (var i = entries.length - 1; i >= 0 && out.length < limit; i--) {
      out.add(entries[i]);
    }
    return out;
  }
}

/// Satu baris jurnal (bebas-konten).
class TurnJournalEntry {
  const TurnJournalEntry({
    required this.id,
    required this.kind,
    required this.ts,
    this.sessionId,
    this.turnId,
    this.tool,
    this.argsHash,
    this.ok,
    this.durationMs,
    this.errorKind,
    this.resumedIds = const [],
  });

  final String id;
  final String kind; // begin | end | resume
  final String ts;
  final String? sessionId;
  final String? turnId;
  final String? tool;
  final String? argsHash;
  final bool? ok;
  final int? durationMs;
  final String? errorKind;
  final List<String> resumedIds;

  Map<String, dynamic> toJson() => {
        'type': kind,
        'id': id,
        'ts': ts,
        if (sessionId != null) 'session': sessionId,
        if (turnId != null) 'turn': turnId,
        if (tool != null) 'tool': tool,
        if (argsHash != null) 'args_hash': argsHash,
        if (ok != null) 'ok': ok,
        if (durationMs != null) 'duration_ms': durationMs,
        if (errorKind != null) 'error_kind': errorKind,
        if (resumedIds.isNotEmpty) 'resumed': resumedIds,
      };

  Map<String, dynamic> toStatusJson() => {
        'id': id,
        'type': kind,
        'ts': ts,
        if (tool != null) 'tool': tool,
        if (sessionId != null) 'session': sessionId,
        if (turnId != null) 'turn': turnId,
        if (ok != null) 'ok': ok,
        if (durationMs != null) 'duration_ms': durationMs,
        if (errorKind != null) 'error_kind': errorKind,
        if (resumedIds.isNotEmpty) 'resumed': resumedIds,
      };
}
