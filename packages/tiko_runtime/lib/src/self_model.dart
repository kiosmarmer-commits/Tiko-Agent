/// Fase 51 — S3 self-model lintas domain (docs/33 §3): generalisasi
/// `VerifyPostMortem` (yang hanya mengamati tool `verify_project`) ke SEMUA
/// tool call.
///
/// Motivasi: model dalam loop agent sering mengulang kesalahan karena
/// pelajaran dari kegagalan sebelumnya hilang saat context reset. Modul ini
/// merekam pola gagal→perbaikan per tool sebagai entri memori prosedural
/// ringkas, dan menyuntikkan ringkasan pola terakhir ke system prompt —
/// bukan log mentah.
///
/// Konvensi repo:
/// - Deterministik (tanpa LLM); entri ditulis ke `LayeredMemory` prosedural
///   bertag `self_model` sehingga tunduk pada decay/retensi memori.
/// - Never-raises: kegagalan disk save best-effort; observer tidak pernah
///   melempar.
/// - Cap anti-spam: maks [maxEntriesPerDay] entri per hari (UTC), detail
///   kegagalan dipotong satu baris pendek.
library;

import 'dart:async';

import 'package:agent_memory/agent_memory.dart';

/// Pengamat pola gagal→sukses per tool dan penjaga blok prompt self-model.
class SelfModelMaintainer {
  SelfModelMaintainer({
    required LayeredMemory memory,
    required String memoryPath,
    this.minFailures = 2,
    this.maxEntriesPerDay = 8,
    this.maxPromptLines = 5,
    this.maxPromptChars = 900,
    String Function()? dayKey,
    void Function(Map<String, dynamic> data)? emitEvent,
  })  : _memory = memory,
        _memoryPath = memoryPath,
        _dayKey = dayKey ?? _defaultDayKey,
        _emitEvent = emitEvent;

  final LayeredMemory _memory;
  final String _memoryPath;
  final int minFailures;
  final int maxEntriesPerDay;
  final int maxPromptLines;
  final int maxPromptChars;
  final String Function() _dayKey;
  final void Function(Map<String, dynamic> data)? _emitEvent;

  final Map<String, _ToolPattern> _patterns = {};
  final List<String> _recentLines = [];
  String _day = '';
  int _entriesToday = 0;

  static const int maxTrackedTools = 64;

  static String _defaultDayKey() =>
      DateTime.now().toUtc().toIso8601String().substring(0, 10);

  /// Catat hasil satu tool call; saat pola "gagal ≥ [minFailures]x lalu
  /// sukses" tercapai untuk tool tersebut, tulis pelajaran ke memori
  /// prosedural dan perbarui blok prompt. Never-raises.
  void observe(String tool, bool isError, {String? detail}) {
    try {
      if (tool.isEmpty || tool.startsWith('made_')) return;
      _rollover();
      final pattern = _patterns.putIfAbsent(tool, _ToolPattern.new);
      if (isError) {
        pattern.consecutiveFailures += 1;
        pattern.lastFailure = _oneLine(detail ?? '', 200);
        return;
      }
      if (pattern.consecutiveFailures >= minFailures &&
          _entriesToday < maxEntriesPerDay) {
        final line = 'self-model $tool: gagal '
            '${pattern.consecutiveFailures}x berturut-turut lalu sukses. '
            'Kegagalan terakhir: ${pattern.lastFailure.isEmpty ? '(tanpa detail)' : pattern.lastFailure} '
            '— pelajari pola perbaikan yang bekerja untuk kegagalan serupa.';
        _memory.add(
          MemoryLayerType.procedural,
          line,
          importance: 0.6,
          tags: ['self_model', 'self-model:$tool'],
        );
        unawaited(_saveBestEffort());
        _entriesToday += 1;
        _recentLines.add(line);
        while (_recentLines.length > maxPromptLines) {
          _recentLines.removeAt(0);
        }
        _emitEvent?.call({
          'tool': tool,
          'consecutive_failures': pattern.consecutiveFailures,
        });
      }
      pattern.consecutiveFailures = 0;
      pattern.lastFailure = '';
      while (_patterns.length > maxTrackedTools) {
        _patterns.remove(_patterns.keys.first);
      }
    } catch (_) {
      // best-effort — observasi tidak boleh menggagalkan turn.
    }
  }

  /// Blok prompt self-model; null bila belum ada pelajaran.
  String? promptBlock() {
    if (_recentLines.isEmpty) return null;
    final buf = StringBuffer('[MODEL DIRI — pelajaran dari kesalahan '
        'sebelumnya (prosedural, ringkas)]');
    var used = buf.length;
    for (final line in _recentLines) {
      if (used + line.length + 1 > maxPromptChars) break;
      buf.write('\n- ');
      buf.write(line);
      used += line.length + 2;
    }
    return buf.toString();
  }

  /// Pulihkan blok prompt dari entri memori yang sudah tersimpan (dipakai
  /// saat runtime boot; ring in-memory kosong setelah restart).
  void seedFromMemory() {
    try {
      final learned = _memory.all
          .where((e) => e.tags.contains('self_model'))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      for (final e in learned.take(maxPromptLines)) {
        _recentLines.insert(0, e.text);
      }
      while (_recentLines.length > maxPromptLines) {
        _recentLines.removeAt(0);
      }
    } catch (_) {
      // best-effort — tanpa entri, promptBlock() tetap null.
    }
  }

  void _rollover() {
    final day = _dayKey();
    if (day != _day) {
      _day = day;
      _entriesToday = 0;
    }
  }

  Future<void> _saveBestEffort() async {
    try {
      await _memory.save(_memoryPath);
    } catch (_) {
      // best-effort — kegagalan disk tidak boleh menggagalkan turn.
    }
  }
}

String _oneLine(String s, int max) {
  final flat = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return flat.length > max ? '${flat.substring(0, max)}…' : flat;
}

class _ToolPattern {
  int consecutiveFailures = 0;
  String lastFailure = '';
}
