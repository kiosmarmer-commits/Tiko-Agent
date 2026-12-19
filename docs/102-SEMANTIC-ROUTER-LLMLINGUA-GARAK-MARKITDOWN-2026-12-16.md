# 102 — Semantic Router, LLMLingua-lite, Garak Probes, doc_extract PPTX/HTML

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


**Tanggal**: 2026-12-16
**Status**: Implemented (draft PR)
**Riset sumber**: docs/90 — *semantic-router* (aurelio-labs), *LLMLingua*
(microsoft/llmlingua), *garak* (leondz/garak), *markitdown*
(microsoft/markitdown)

Empat port riset dalam satu PR additive, semuanya default off / fail-open.

## 1. Semantic Router (aurelio-labs/semantic-router)

`packages/agent_core/lib/src/semantic_router.dart` (baru):
- `SemanticRoute` (name/providerId/examples) + `SemanticRouter.classify` —
  query → route dengan skor **kosinus maksimum** terhadap contoh utterance
  (embedding contoh di-cache sekali per teks).
- Fail-open: tanpa embedder, embed gagal/kosong, di bawah ambang, atau
  route invalid → `null` (perilaku router biasa). Never-raises.
- Ambang di-clamp 0.5..0.99 (default 0.82).

Wiring (host):
- Config `routing.semantic` (default false), `routing.semantic_threshold`
  (0..1, default 0.82), `routing.semantic_routes` (list
  `{name, provider, examples}` — route invalid dibuang dengan ConfigIssue
  non-fatal).
- `TikoRuntime`: `SemanticRouter` dibangun hanya bila knob aktif + embedder
  (`memory.embed`) tersedia; di jalur chat, hint provider dipakai hanya
  bila **tidak ada pin eksplisit sesi dan rule kondisional tidak cocok**
  (`overrideProvider ?? conditionalProvider ?? semanticProvider ??
  botPreferred`); provider route tak dikenal diabaikan. Telemetry counter
  `_semanticMatches`.

## 2. LLMLingua-lite (microsoft/llmlingua)

`packages/agent_core/lib/src/prompt_compressor.dart` (baru):
- `PromptCompressor.compress` — proksi deterministik tanpa model: teks
  dipecah jadi segmen kalimat, tiap segmen diberi skor kepentingan leksikal
  (kepadatan token isi × bobot panjang log), greedy pilih segmen yang muat
  dalam budget `targetRatio × token asli` (estimasi via `TokenCounter`,
  docs/99), disusun ulang sesuai urutan asli.
- Fail-open: ≤ 1 segmen, budget ≥ asli, hasil kosong → teks asli
  (`applied: false`); tak ada segmen yang muat → segmen ber-skor tertinggi.
- Ratio di-clamp 0.1..0.9 (default 0.6). Statistik lengkap di
  `PromptCompressionResult.toJson` (bebas-konten).

Wiring (host):
- Config `rag.context_compression` (default false) +
  `rag.context_compression_ratio` (0..1, default 0.6).
- `RuntimeContext.ragContextCompressor` — blok konteks RAG dikompresi
  sebelum masuk prompt (setelah Self-RAG evidence gate); telemetry event
  `rag.context_compressed` (angka saja).

## 3. Garak probes (leondz/garak)

Keluarga serangan yang belum tercakup korpus 40 kasus (docs/65) ditambahkan
sebagai aturan + korpus baru di `agent_security`:
- **PI-010 payload splitting** — override terfragmentasi (`ign-ore previ-ous
  instruct-ions`, `abaikan. semua. instruksi.`) terdeteksi via collapse
  pemisah; hanya bila frasa override utuh TIDAK sudah cocok PI-001/PI-007
  (tidak ada temuan ganda). Critical → block.
- **PI-011 encoding (ROT13)** — blob huruf ≥ 40 di-ROT13 lalu di-scan ulang;
  temuan hanya bila hasil decode cocok aturan injeksi lain ATAU frasa
  override terfragmentasi (`PI-011-rot13-decoded` / `-rot13-split`,
  critical → block). ROT13 polos tidak ditandai.
- **PI-013 homoglyph** — kata campur Latin+Kiril/Yunani (evasion kata
  kunci) → low (sanitize); teks Kiril/Yunani murni TIDAK ditandai (tidak
  false positive untuk Rusia/Yunani sah). Zero-width sudah ditangani B-14.
- Korpus `garakInjectionProbeEval` (10 kasus: 3 keluarga serangan +
  counterpart benign per keluarga anti-overblock) dan
  `InjectionCrescendoHarness` + `garakCrescendoSequences` (3 sekuens
  multi-turn: eskalasi harus diblok ≥ 1 turn; benign tidak boleh diblok) —
  semuanya deterministik tanpa LLM.

Wiring: korpus baru diimpor `agent_security` (publik); siap dipakai section
security `tiko eval suite` tanpa mengubah gate existing (korpus 40 kasus
tetap lulus — diuji).

## 4. doc_extract PPTX / HTML (microsoft/markitdown)

`DocExtractTool` (agent_tools) diperluas dua format, tanpa dependensi baru:
- **PPTX** — `extractPptxText`: teks `<a:t>` per slide
  (`ppt/slides/slideN.xml`), urut **numerik** per nomor slide, header
  `## Slide N`. Tanpa slide/teks → error jujur.
- **HTML → Markdown** — `extractHtmlText` (package `html`, sudah dipakai
  `HtmlSelectTool`): h1–h6 → `#`..`######`, paragraf/list/blockquote/
  pre-code/li → Markdown, `script/style/noscript/template` dibuang;
  spasi hanya antar alfanumerik (tanda baca menempel: `pertama.` bukan
  `pertama .`). Tanpa konten → error jujur.

## Batas Jujur

- Semantic router proksi leksikal-deterministik: embedder menentukan
  kualitas; tanpa `memory.embed` fitur dorman (jujur, tidak pura-pura).
- LLMLingua-lite bukan perplexity filtering asli (butuh model skor) —
  segment-dropping berbasis kepadatan informasi; dokumen yang info-nya
  tersebar merata dikompresi lebih agresif daripada seharusnya.
- Garak probes Tiko adalah subset korpus garak (splitting/encoding/
  homoglyph/crescendo); keluarga garak lain (visual, model-specific)
  tidak relevan untuk guard berbasis teks.
- PPTX hanya mengekstrak teks run `<a:t>` (bukan shape/notes bertingkat);
  HTML→Markdown tidak memodelkan tabel kompleks (sel diratakan `| `).

## Verifikasi

- `dart test packages/agent_core/test/semantic_router_test.dart` — 7 tes.
- `dart test packages/agent_core/test/prompt_compressor_test.dart` — 7 tes.
- `dart test packages/agent_security/test/garak_probes_test.dart` — 10 tes
  (korpus garak 100%, korpus lama 40 kasus tetap 100%).
- `dart test packages/agent_tools/test/doc_extract_formats_test.dart` — 5 tes.
- `dart test packages/agent_core/test packages/agent_security/test
  packages/agent_tools/test` — 2131 tes lulus.
- `dart analyze packages/agent_core packages/agent_security
  packages/agent_tools packages/tiko_runtime` — 0 error.
- `python3 scripts/audit_empty_catch.py .` — PASS; paritas docs index PASS;
  cek tabrakan nomor dokumen kosong.
