# 124 — Memory Fase 3: Ringkasan Rekursif, Token Budget, Cache Semantik

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-18 · Status: **Fase 3 terimplementasi** · Branch: vibe/memory-fase3-e9e0c9

Lanjutan `docs/123-SEARCH-PROVIDER-KEYLESS-RESMI-2026-12-18.md` (rencana 6 fase di
`docs/122`). Fase 3 menambahkan tiga kemampuan memori/konteks baru di
`packages/agent_memory`, semuanya deterministik tanpa jaringan, fail-closed, tanpa
dependensi baru. Graf entitas ala HippoRAG **sudah ada** sejak F29
(`entity_graph.dart` — PPR multi-hop) sehingga tidak diimplementasikan ulang.

## Yang sudah diimplementasikan (Fase 3)

| # | Fitur | Referensi | Lokasi |
|---|---|---|---|
| 1 | **Ringkasan rekursif sesi panjang**: transkrip dipecah per chunk (`chunkTokenBudget`), tiap chunk diringkas, hasil digabung + dipecah ulang per pass (menyusut geometris) sampai ≤ `targetTokenBudget` atau `maxDepth`; penjepit ekstraktif akhir menjamin output ringkas. `SummaryFn` opsional (LLM kecil) — bila null/melempar → fallback **ekstraktif TF-salience** deterministik (urutan kalimat asli dipertahankan). | arXiv 2308.15022 (Recursively Summarizing) | `recursive_summary.dart` — `RecursiveSummarizer`, `RecursiveSummaryReport` |
| 2 | **Token budget per bagian prompt + kompresi adaptif**: alokasi kuota per section berbobot prioritas² via `TokenCounter` (BPE bila aktif), defisit dialokasikan greedily ke prioritas tinggi, bagian tidak boleh di bawah `compressionFloor`; pemangkasan deterministik kepala+ekor (60/40) dengan penanda `…[dipangkas]…`. | LLMLingua Prioritized; pola ContextBudget 2024–2025 | `context_budget.dart` — `ContextBudget`, `ContextSection`, `clipToTokens` |
| 3 | **Cache semantik jawaban read-only ala GPTCache**: `put` eksplisit, `lookup` exact (kunci token tersortir) lalu Jaccard ≥ ambang (default 0.6); TTL + eviksi LRU deterministik; persist atomik (tmp+rename) best-effort; file korup → kosong tanpa melempar; tanpa auto-inject — hit selalu ditandai "jawaban cache, verifikasi bila konteks berubah". | arXiv 2303.02096 (GPTCache) | `semantic_cache.dart` — `SemanticAnswerCache`, `SemanticCacheHit` |

## Wiring (model-facing)

Tool baru di `memory_phase3_tools.dart`, diregistrasi di `tiko_runtime.dart`
(setelah `MemoryPageTool`; path data `dataDir`):

| Tool | Aksi | Catatan |
|---|---|---|
| `session_digest` | `summarize` (`limit` 1–500 default 120, `save`) | ringkasan rekursif sejarah sesi dari `FileSessionStore`; `save=true` menyimpan digest ke memori episodic bertag `digest` + `session:<id>` |
| `answer_cache` | `lookup`/`put`/`stats`/`clear` | cache jawaban; hit memuat `similarity`, `exact`, dan catatan verifikasi |
| `context_budget` | — | `total_tokens` + `sections` (name/priority/text/compression_floor) → teks per bagian hasil kuota |

Wiring contract lain tidak berubah; tidak ada tool duplikat; `pubspec.lock` tidak berubah.

## Debugging yang dilakukan selama implementasi

- Konvergensi rekursi: versi awal hanya menggabung ulang node bila total ≤
  chunk-budget → tidak konvergen untuk transkrip repetitif (output 2999 token >
  target 200). Diperbaiki: **re-chunk gabungan layer sebelum tiap pass** + penjepit
  ekstraktif akhir; teruji menyusut dan deterministik.
- Ambang Jaccard 0.72 terlalu ketat untuk pertanyaan parafrase sederhana (0.67) →
  default diturunkan ke 0.6 dengan far-query tetap miss.
- Lint: `StringBuffer.insert` tidak ada (dart:core) → list `tailWords` + join;
  string repetisi tidak bisa `const` → konstruksi non-const di test; `prefer_final_locals`
  dan `prefer_const_constructors` di file baru dirapikan.

## Verifikasi

- `dart format` bersih; `dart analyze` agent_memory: 0 error/warning (3 info pra-ada
  di main: `entity_graph.dart` 1, `ragas_metrics_test.dart` 2); tiko_runtime: 27 info
  pra-ada, tidak ada yang menyentuh file baru.
- `dart test` agent_memory: **332 lulus** (baseline 312 + 20 baru
  `test/phase3_context_test.dart`); `dart test` tiko_runtime: **1527 lulus + 1 skip**
  (baseline sama — wiring tool baru tidak merusak apa pun).
- Test baru: RS-1..5 (kosong, pass-through, penyusutan+determinisme, fallback LLM
  error, LLM sehat), CB-1..5 (utuh, prioritas, determinisme, budget nol, clip), SC-1..5
  (exact, mirip/miss, persist/korup, LRU cap, TTL), W1..5 (wiring 3 tool termasuk
  error anggun).
- `python3 scripts/audit_empty_catch.py .` → PASS. `python3 scripts/audit_docs_index.py .` → PASS.

## Status penutupan

Sisa Fase 3 telah ditutup: `Compactor` menerima backend ringkasan rekursif via
knob `agent.compactor_recursive_summary` (default off), dan
`SemanticAnswerCache` dapat memakai embedder untuk cosine dengan fallback
leksikal. Fase 4–6 juga telah diimplementasikan di source level; rincian dan
audit OWASP ada di [docs/125](125-GAP-CLOSURE-2026-12-18.md).

Validasi embedder/provider nyata, staging, dan dataset produksi tetap menjadi
pekerjaan host, bukan klaim selesai dari sandbox.
