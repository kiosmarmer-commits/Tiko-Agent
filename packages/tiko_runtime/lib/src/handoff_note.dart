/// Fase 52 — S7 handoff note terstruktur antar-instance (docs/33 §4): di
/// akhir sesi/compaction, ringkasan wajib 4 field — state dunia, sudah
/// dicoba + kenapa gagal, asumsi yang masih diragukan, langkah berikutnya
/// paling masuk akal — disimpan per sesi dan di-inject ke awal sesi
/// lanjutan (menggantikan replay trajectory mentah).
///
/// Kontrak deterministik:
/// - Format parse ketat dengan label `STATE:`/`TRIED:`/`DOUBT:`/`NEXT:`;
///   field kosong ditolak (fail-closed) oleh tool.
/// - Cap per field (clamp ala fase 50 — terpotong, tidak melempar).
/// - Persist JSON per sesi di `<dataDir>/handoff/`; nama file disanitasi
///   (hanya [A-Za-z0-9._-], selain itu di-hash) untuk mencegah path escape.
library;

import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

/// Cap karakter per field handoff note.
const int handoffFieldMaxChars = 400;

/// Satu handoff note 4 field.
class HandoffNote {
  const HandoffNote({
    required this.worldState,
    required this.triedAndFailed,
    required this.doubtfulAssumptions,
    required this.nextStep,
  });

  /// State dunia saat ini (fakta yang sudah terverifikasi).
  final String worldState;

  /// Sudah dicoba + kenapa gagal.
  final String triedAndFailed;

  /// Asumsi yang masih diragukan.
  final String doubtfulAssumptions;

  /// Langkah berikutnya paling masuk akal.
  final String nextStep;

  String get _raw =>
      '[HANDOFF]\n'
      'STATE: $worldState\n'
      'TRIED: $triedAndFailed\n'
      'DOUBT: $doubtfulAssumptions\n'
      'NEXT: $nextStep';

  Map<String, dynamic> toJson() => {
        'world_state': worldState,
        'tried_and_failed': triedAndFailed,
        'doubtful_assumptions': doubtfulAssumptions,
        'next_step': nextStep,
      };

  factory HandoffNote.fromJson(Map<String, dynamic> json) => HandoffNote(
        worldState: _clamp('${json['world_state'] ?? ''}'),
        triedAndFailed: _clamp('${json['tried_and_failed'] ?? ''}'),
        doubtfulAssumptions: _clamp('${json['doubtful_assumptions'] ?? ''}'),
        nextStep: _clamp('${json['next_step'] ?? ''}'),
      );

  /// Parse teks berformat label; mengembalikan null bila ada field yang
  /// kosong setelah dibersihkan (fail-closed — note setengah jadi tidak
  /// layak dipercaya sesi lanjutan).
  static HandoffNote? parse(String raw) {
    String field(String label) {
      final m = RegExp('^$label:(.*)\$', multiLine: true).firstMatch(raw);
      return m == null ? '' : m.group(1)!.trim();
    }

    final note = HandoffNote(
      worldState: _clamp(field('STATE')),
      triedAndFailed: _clamp(field('TRIED')),
      doubtfulAssumptions: _clamp(field('DOUBT')),
      nextStep: _clamp(field('NEXT')),
    );
    if (note.worldState.isEmpty ||
        note.triedAndFailed.isEmpty ||
        note.doubtfulAssumptions.isEmpty ||
        note.nextStep.isEmpty) {
      return null;
    }
    return note;
  }

  /// Blok prompt siap-inject di awal sesi lanjutan.
  String promptBlock() =>
      '[HANDOFF SESI SEBELUMNYA — lanjutkan dari sini, jangan ulangi '
      'trajectory]\n$_raw';
}

String _clamp(String s) {
  final flat = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return flat.length > handoffFieldMaxChars
      ? flat.substring(0, handoffFieldMaxChars)
      : flat;
}

/// Persist handoff note per sesi (JSON satu file per sesi).
class HandoffNoteStore {
  HandoffNoteStore({required this.persistDir});

  final String persistDir;

  File _fileFor(String sessionId) {
    final safe = sessionId.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final name = safe.length > 80 ? safe.substring(0, 80) : safe;
    return File('$persistDir/handoff_$name.json');
  }

  Future<void> save(String sessionId, HandoffNote note) async {
    final file = _fileFor(sessionId);
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(note.toJson()));
  }

  /// Null bila belum ada note (kondisi normal sesi baru) atau file korup.
  Future<HandoffNote?> load(String sessionId) async {
    try {
      final file = _fileFor(sessionId);
      if (!await file.exists()) return null;
      final data = jsonDecode(await file.readAsString());
      if (data is! Map<String, dynamic>) return null;
      final note = HandoffNote.fromJson(data);
      if (note.worldState.isEmpty ||
          note.triedAndFailed.isEmpty ||
          note.doubtfulAssumptions.isEmpty ||
          note.nextStep.isEmpty) {
        return null;
      }
      return note;
    } catch (_) {
      // File korup: sesi lanjutan berjalan tanpa handoff, bukan gagal.
      return null;
    }
  }
}

/// Tool `handoff_note` — model menyimpan ringkasan 4 field di akhir sesi.
/// Risk low: hanya menulis ke dir data runtime, tanpa eksekusi apa pun.
class HandoffNoteTool implements Tool {
  HandoffNoteTool({required this.store});

  final HandoffNoteStore store;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'handoff_note',
        description:
            'Simpan handoff note terstruktur 4 field untuk sesi lanjutan: '
            'state dunia, sudah dicoba + kenapa gagal, asumsi yang masih '
            'diragukan, langkah berikutnya paling masuk akal. Panggil di '
            'akhir sesi atau sebelum context compaction besar.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'world_state': {
              'type': 'string',
              'description': 'State dunia saat ini (fakta terverifikasi).',
            },
            'tried_and_failed': {
              'type': 'string',
              'description': 'Sudah dicoba + kenapa gagal.',
            },
            'doubtful_assumptions': {
              'type': 'string',
              'description': 'Asumsi yang masih diragukan.',
            },
            'next_step': {
              'type': 'string',
              'description': 'Langkah berikutnya paling masuk akal.',
            },
          },
          'required': [
            'world_state',
            'tried_and_failed',
            'doubtful_assumptions',
            'next_step',
          ],
        },
        risk: 'low',
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    String field(String key) =>
        '${args[key] ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
    final note = HandoffNote(
      worldState: _clamp(field('world_state')),
      triedAndFailed: _clamp(field('tried_and_failed')),
      doubtfulAssumptions: _clamp(field('doubtful_assumptions')),
      nextStep: _clamp(field('next_step')),
    );
    if (note.worldState.isEmpty ||
        note.triedAndFailed.isEmpty ||
        note.doubtfulAssumptions.isEmpty ||
        note.nextStep.isEmpty) {
      return const ToolResult(
        callId: '',
        content:
            'Semua 4 field wajib (world_state, tried_and_failed, '
            'doubtful_assumptions, next_step) — handoff setengah jadi '
            'ditolak fail-closed.',
        isError: true,
      );
    }
    await store.save(ctx.session.id, note);
    return const ToolResult(
      callId: '',
      content: 'OK handoff note tersimpan; sesi lanjutan akan memuatnya.',
    );
  }
}
