/// R1 plan-execute runtime (docs/26 §3): helper murni untuk menutup
/// eksperimen/khusus-pustaka PlanExecuteOrchestrator (packages/agent_core
/// orchestrator.dart, doc P1.2) menjadi jalur eksekusi nyata via perintah
/// `/plan-execute <tujuan>` di TikoRuntime.chatWithStatus.
///
/// Desain (fail-closed, mengikuti preseden docs/19 §3.1):
/// - Plan diminta dari model chat dengan format terstruktur
///   `N. langkah :: kriteria penerimaan` dan diparse ketat; jawaban yang
///   tidak menghasilkan langkah valid → gagal sebelum eksekusi.
/// - Setiap langkah dieksekusi sebagai turn chat per-sesi terisolasi
///   (`<sesi>/plan/<i>`) sehingga gate kebijakan/approval penuh berlaku —
///   tidak ada eksekusi di luar jalur produksi.
/// - Langkah gagal di-retry SEKALI dengan konteks kegagalannya; gagal lagi
///   → dilompati (skipped) dan dilaporkan, bukan menggagalkan seluruh rencana.
/// - Setelah semua langkah, verifikasi akhir membandingkan hasil terhadap
///   tujuan sebelum laporan final dirakit.
library;

/// Satu langkah rencana hasil parse jawaban model.
class PlanStep {
  const PlanStep({
    required this.index,
    required this.text,
    this.criteria,
  });

  final int index;
  final String text;

  /// Kriteria penerimaan yang bisa diverifikasi (null bila model tidak
  /// menyediakan `:: kriteria`).
  final String? criteria;

  Map<String, dynamic> toJson() => {
        'index': index,
        'text': text,
        if (criteria != null) 'criteria': criteria,
      };

  factory PlanStep.fromJson(Map<String, dynamic> json) => PlanStep(
        index: (json['index'] as num?)?.toInt() ?? 1,
        text: json['text']?.toString() ?? '',
        criteria: json['criteria']?.toString(),
      );
}

/// Hasil eksekusi satu langkah rencana.
class PlanStepOutcome {
  const PlanStepOutcome({
    required this.step,
    required this.done,
    required this.skipped,
    this.notes,
    this.verified,
  });

  final PlanStep step;

  /// true bila langkah selesai (attempt terakhir sukses).
  final bool done;

  /// true bila langkah dilompati setelah retry gagal.
  final bool skipped;

  final String? notes;

  /// Fase 51 — S2 kontrak subgoal: hasil verifikasi mesin kriteria
  /// terstruktur; null = tanpa kriteria terstruktur (kriteria bebas →
  /// perilaku lama, dilaporkan jujur sebagai tidak diverifikasi mesin).
  final bool? verified;

  Map<String, dynamic> toJson() => {
        'step': step.toJson(),
        'done': done,
        'skipped': skipped,
        if (notes != null) 'notes': notes,
        if (verified != null) 'verified': verified,
      };

  factory PlanStepOutcome.fromJson(Map<String, dynamic> json) {
    final rawStep = json['step'];
    return PlanStepOutcome(
      step: rawStep is Map
          ? PlanStep.fromJson(Map<String, dynamic>.from(rawStep))
          : const PlanStep(index: 1, text: ''),
      done: json['done'] as bool? ?? false,
      skipped: json['skipped'] as bool? ?? false,
      notes: json['notes']?.toString(),
      verified: json['verified'] as bool?,
    );
  }
}

/// Prompt penyusunan rencana — format jawaban dipatok agar [parsePlanSteps]
/// deterministik.
String buildPlanExecutePrompt(String goal, {required int maxSteps}) => 'Pecah tujuan '
    'berikut menjadi rencana langkah eksekusi (maks $maxSteps langkah).\n\n'
    'Tujuan: $goal\n\n'
    'Format jawaban WAJIB persis seperti ini (satu langkah per baris, tanpa '
    'teks lain):\n'
    '1. langkah ringkas :: kriteria penerimaan yang bisa diverifikasi\n'
    '2. langkah berikutnya :: kriteria penerimaan\n\n'
    'Gunakan kriteria TERSTRUKTUR bila memungkinkan (diverifikasi mesin): '
    '`file_ada: <path relatif>`, `output_cocok: <regex>`, atau '
    '`test_lulus: <argumen command tanpa shell>`. Kriteria bebas tetap '
    'diterima tapi tidak diverifikasi mesin.\n';

/// Parse jawaban rencana model: baris `N. teks :: kriteria` (atau `N) teks`).
/// Baris non-langkah diabaikan; maks [maxSteps] langkah diambil.
List<PlanStep> parsePlanExecuteSteps(String reply, {required int maxSteps}) {
  final steps = <PlanStep>[];
  for (final line in reply.split('\n')) {
    final m = RegExp(r'^\s*(\d+)[.)]\s*(.+)$').firstMatch(line);
    if (m == null) continue;
    final body = m.group(2)!.trim();
    var text = body;
    String? criteria;
    final sep = body.indexOf('::');
    if (sep >= 0) {
      text = body.substring(0, sep).trim();
      final c = body.substring(sep + 2).trim();
      if (c.isNotEmpty) criteria = c;
    }
    if (text.isEmpty) continue;
    steps.add(PlanStep(index: steps.length + 1, text: text, criteria: criteria));
    if (steps.length >= maxSteps) break;
  }
  return steps;
}

/// Prompt eksekusi satu langkah — dikirim sebagai turn chat per-sesi terisolasi.
String buildPlanExecuteStepPrompt({
  required String goal,
  required PlanStep step,
  required int total,
  String? priorFailure,
}) {
  final criteria = step.criteria == null
      ? ''
      : '\nKriteria penerimaan: ${step.criteria}';
  final failure = priorFailure == null
      ? ''
      : '\n\nCATATAN: percobaan pertama untuk langkah ini gagal:\n'
          '$priorFailure\n'
          'Perbaiki pendekatan pada percobaan kedua ini.';
  return 'Kamu sedang menjalankan SATU langkah dari rencana.\n'
      'Tujuan akhir: $goal\n'
      'Langkah ${step.index}/$total: ${step.text}$criteria$failure\n\n'
      'Kerjakan langkah ini saja secara langsung (pakai tool bila perlu), '
      'lalu laporkan hasilnya singkat.';
}

/// Prompt verifikasi akhir: bandingkan hasil seluruh langkah terhadap tujuan.
String buildPlanExecuteVerifyPrompt({
  required String goal,
  required List<PlanStepOutcome> outcomes,
}) {
  final buf = StringBuffer()
    ..writeln('Verifikasi hasil eksekusi rencana terhadap tujuan.')
    ..writeln()
    ..writeln('Tujuan: $goal')
    ..writeln()
    ..writeln('Status langkah:');
  for (final o in outcomes) {
    buf.writeln(
      '- [${o.done ? 'x' : ' '}] ${o.step.index}. ${o.step.text}'
      '${o.skipped ? ' (dilompati)' : ''}',
    );
  }
  buf
    ..writeln()
    ..writeln(
      'Jawab ringkas: apakah tujuan sudah tercapai? Sebutkan gap (jika ada) '
      'dan langkah lanjutan yang disarankan.',
    );
  return buf.toString();
}

String buildPlanExecuteReplanPrompt({
  required String goal,
  required List<PlanStepOutcome> outcomes,
  required String verification,
}) {
  final buf = StringBuffer()
    ..writeln('Verifikasi menemukan gap. Susun SATU rencana perbaikan terbatas.')
    ..writeln()
    ..writeln('Tujuan: $goal')
    ..writeln()
    ..writeln('Hasil langkah yang sudah selesai tidak boleh diulang:');
  for (final outcome in outcomes) {
    buf.writeln(
      '- [${outcome.done ? 'x' : ' '}] ${outcome.step.index}. ${outcome.step.text}',
    );
  }
  buf
    ..writeln()
    ..writeln('Verifikasi: $verification')
    ..writeln()
    ..writeln(
      'Output HANYA langkah yang belum selesai atau langkah baru yang diperlukan, '
      'dalam format `N. langkah :: kriteria`. Jangan ulang langkah bertanda [x].',
    );
  return buf.toString();
}

/// Laporan akhir untuk user (markdown) — jujur soal langkah dilompati/gagal.
String buildPlanExecuteReport({
  required String goal,
  required List<PlanStepOutcome> outcomes,
  required String verification,
}) {
  final done = outcomes.where((o) => o.done).length;
  final skipped = outcomes.where((o) => o.skipped).length;
  final buf = StringBuffer()
    ..writeln('## Rencana selesai: $goal')
    ..writeln();
  for (final o in outcomes) {
    final mark = o.done ? 'x' : ' ';
    buf.write('- [$mark] ${o.step.index}. ${o.step.text}');
    if (o.step.criteria != null) buf.write(' — *kriteria: ${o.step.criteria}*');
    if (o.verified != null) {
      buf.write(o.verified! ? ' ✓ terverifikasi mesin' : ' ✗ kriteria gagal');
    } else if (o.step.criteria != null) {
      buf.write(' — kriteria bebas (tidak diverifikasi mesin)');
    }
    if (o.skipped) buf.write(' (dilompati setelah retry gagal)');
    buf.writeln();
    if (o.notes != null && o.notes!.trim().isNotEmpty) {
      buf.writeln('  - ${o.notes!.trim().split('\n').first}');
    }
  }
  buf
    ..writeln()
    ..writeln('**Ringkasan:** $done/${outcomes.length} langkah selesai, '
        '$skipped dilompati.')
    ..writeln()
    ..writeln('### Verifikasi akhir')
    ..writeln(verification.trim().isEmpty ? '(tidak tersedia)' : verification.trim());
  return buf.toString();
}
