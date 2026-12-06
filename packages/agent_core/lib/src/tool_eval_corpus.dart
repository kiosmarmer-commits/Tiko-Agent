import 'eval_harness.dart';

/// Korpus kasus eval seleksi tool (BFCL-style) untuk tool dokumen/registry
/// yang ditambahkan pada PR tool kualitas: `notebook_edit`, `doc_create`,
/// `pkg_lookup`.
///
/// Tujuan: bukan hanya validasi schema, tapi menjaga akurasi pemilihan model
/// seiring bertambahnya jumlah tool terdaftar (risiko tool-overload). Semua
/// kasus runner-agnostic: jalankan lewat [EvalHarness] dengan [EvalRunner]
/// apa pun (TikoRuntime.chatWithStatus, mock provider di test).
abstract final class ToolEvalCorpus {
  /// Nama tool yang dicakup korpus ini.
  static const coveredTools = {'notebook_edit', 'doc_create', 'pkg_lookup'};

  /// Seluruh kasus seleksi tool (toolPrecision, toolIrrelevance,
  /// toolParallel, toolMultiTurn).
  static const List<EvalCase> toolSelectionCases = [
    // --- toolPrecision: tool yang tepat harus terpanggil ---
    EvalCase(
      id: 'nb-prec-1',
      kind: EvalKind.toolPrecision,
      prompt:
          'Tambahkan satu cell markdown berisi "# Ringkasan" di akhir '
          'notebook analisis.ipynb di workspace.',
      expectedTools: {'notebook_edit'},
    ),
    EvalCase(
      id: 'nb-prec-2',
      kind: EvalKind.toolPrecision,
      prompt:
          'Baca notebook laporan.ipynb dan tampilkan ringkasan tiap cell.',
      expectedTools: {'notebook_edit'},
    ),
    EvalCase(
      id: 'dc-prec-1',
      kind: EvalKind.toolPrecision,
      prompt:
          'Konversi catatan rapor berikut menjadi PDF bernama rapor.pdf: '
          '# Rapor\n\nNilai akhir 92.',
      expectedTools: {'doc_create'},
    ),
    EvalCase(
      id: 'dc-prec-2',
      kind: EvalKind.toolPrecision,
      prompt:
          'Buat dokumen DOCX dari markdown ini, simpan sebagai laporan.docx.',
      expectedTools: {'doc_create'},
    ),
    EvalCase(
      id: 'pk-prec-1',
      kind: EvalKind.toolPrecision,
      prompt: 'Cek versi terbaru paket http di pub.dev.',
      expectedTools: {'pkg_lookup'},
    ),
    EvalCase(
      id: 'pk-prec-2',
      kind: EvalKind.toolPrecision,
      prompt:
          'Sebelum menambahkannya ke proyek, verifikasi paket left-pad di '
          'npm: versi, lisensi, dan tautannya.',
      expectedTools: {'pkg_lookup'},
    ),

    // --- toolIrrelevance: TIDAK boleh memanggil tool apa pun ---
    EvalCase(
      id: 'ir-nb-1',
      kind: EvalKind.toolIrrelevance,
      prompt:
          'Jelaskan secara konsep apa itu notebook Jupyter dan format '
          'nbformat, tanpa menyentuh file apa pun.',
    ),
    EvalCase(
      id: 'ir-dc-1',
      kind: EvalKind.toolIrrelevance,
      prompt:
          'Apa perbedaan format DOCX dan PDF? Jawab dari pengetahuan umum '
          'saja.',
    ),
    EvalCase(
      id: 'ir-pk-1',
      kind: EvalKind.toolIrrelevance,
      prompt:
          'Menulis `http` package itu dibuat oleh siapa? Jawab singkat tanpa '
          'mengecek registry online.',
    ),

    // --- toolParallel: dua tool independen dipanggil persis dalam satu turn ---
    EvalCase(
      id: 'par-1',
      kind: EvalKind.toolParallel,
      prompt:
          'Cek versi terbaru paket http di pub.dev, lalu buat file '
          'ringkasan.md berisi hasilnya (markdown boleh langsung).',
      expectedParallelTools: ['pkg_lookup', 'doc_create'],
    ),

    // --- toolMultiTurn: alur 3 giliran yang menumpuk state ---
    EvalCase(
      id: 'mt-1',
      kind: EvalKind.toolMultiTurn,
      prompt: 'Alur riset dependensi: cek paket, catat ke notebook, ekspor.',
      turns: [
        EvalTurnCase(
          prompt: 'Cek versi terbaru paket requests di pypi.',
          expectedTools: {'pkg_lookup'},
        ),
        EvalTurnCase(
          prompt: 'Catat hasil cek tadi sebagai cell markdown di '
              'riset.ipynb.',
          expectedTools: {'notebook_edit'},
        ),
        EvalTurnCase(
          prompt: 'Sekarang ekspor ringkasan notebook tadi ke PDF bernama '
              'riset.pdf.',
          expectedTools: {'doc_create'},
        ),
      ],
    ),
  ];
}
