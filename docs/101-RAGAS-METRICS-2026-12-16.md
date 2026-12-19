# 101 — Metrik RAG ala Ragas (Deterministik, Offline)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


**Tanggal**: 2026-12-16
**Status**: Implemented (draft PR)
**Riset sumber**: docs/90 §2.11 #73 — *Ragas* (vibrantlabsai/ragas, arXiv 2309.15217)

## Ringkasan

Empat metrik kualitas RAG gaya **Ragas** sebagai proksi **leksikal deterministik** —
tanpa LLM judge, tanpa jaringan, tanpa wall-clock — sehingga angka baseline bisa
direplay dan digate di CI (konvensi EVAL-01/docs/65). Additive di atas benchmark
yang sudah ada (`RagBenchmark`: precision/recall@k + evidence gate, docs/18):

| Metrik | Definisi proksi deterministik |
|---|---|
| `faithfulness` | Proporsi klaim (kalimat) jawaban yang containment token-nya di konteks ≥ ambang |
| `answer_relevancy` | F1 leksikal token pertanyaan ↔ token jawaban |
| `context_precision` | Average precision peringkat chunk relevan (relevansi = containment token ground-truth ≥ ambang) — menghargai chunk relevan di peringkat atas |
| `context_recall` | Proporsi kalimat ground-truth yang teratribusi ke konteks ter-retrieval |

Semua metrik 0..1 dan **fail-closed**: input kosong / tanpa token isi bernilai 0.0.

## Desain

- `packages/agent_memory/lib/src/ragas_metrics.dart` (baru):
  - `ragasTokens` — tokenisasi leksikal (lowercase, buang stopword set yang
    konsisten dengan `SelfRagController._stopwords` dan token < 3 char, pola
    kata-isi yang sama dengan QueryExpander).
  - `ragasSentences` — pemecah kalimat kasar (`.!?;\n`) untuk proksi klaim.
  - `RagasCase` (question/answer/ground_truth/contexts), `RagasScore`,
    `RagasAggregate.of()` (rata-rata, null untuk daftar kosong),
    `RagasEvaluator` + `RagasConfig` (ambang support default 0.5, di-clamp
    0.1–0.9).
- Wiring `RagBenchmark` (additive):
  - `RagBenchmarkCase` menerima field opsional `answer` + `ground_truth`
    (JSON: `answer`, `ground_truth`).
  - Kasus dengan kedua field lengkap ikut dinilai; skor per kasus masuk
    `per_case[].ragas`, agregat masuk `RagBenchmarkReport.ragas` dan
    `toJson()['ragas']`. Fixture lama tanpa field ini tetap valid **tanpa**
    ragas (null) — tidak ada perubahan perilaku.
- Wiring `benchmark_suite.dart` (`tiko eval suite`): summary JSON menambah
  `ragas_faithfulness`, `ragas_answer_relevancy`, `ragas_context_precision`,
  `ragas_context_recall` — hanya bila section RAG menghasilkan agregat ragas.

## Batas Jujur

- Proksi leksikal **lebih ketat** daripada judge semantik ragas asli: klaim
  yang diparafrase total tanpa token sama terbaca "tidak didukung" padahal
  semantik benar. Dokumentasi header library menyebut ini eksplisit.
- `answer_relevancy` F1 leksikal tidak menghargai jawaban benar yang tidak
  memakai kata pertanyaan (mis. "Ya" / angka murni) — dibaca 0.
- Ambang support (default 0.5) adalah knob konfigurasi, bukan kebenaran
  universal; nilai clamp 0.1–0.9 mencegah ambang degenerate.
- Ragas asli juga punya `answer_correctness` (butuh rubrik) — tidak diport.

## Verifikasi

- `dart test packages/agent_memory/test/ragas_metrics_test.dart` — 10 tes lulus
  (faithfulness sempurna/turun/fail-closed, ordering context precision,
  recall fail-closed, stopword, clamp ambang, agregat, wiring benchmark dengan
  dan tanpa field ragas).
- `dart test packages/agent_memory/test` — 276 tes lulus total.
- `dart analyze packages/agent_memory packages/tiko_runtime` — 0 error.
- `python3 scripts/audit_empty_catch.py .` — PASS; cek tabrakan nomor dokumen
  kosong.
