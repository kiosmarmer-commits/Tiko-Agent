# 103 — MinHash Dedup, LangExtract Grounding, DSPy Bootstrap Few-Shot, CAMEL Role-Play

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-16 · Status: Implemented (PR B dari pembagian 8 opsi docs/90) · Bahasa: Indonesia

Empat port riset additive dari docs/90 (datasketch, langextract, dspy, camel-ai) — semua
deterministik, default-off/fail-open, tanpa dependensi baru (pure Dart).

## 1. Dedup MinHash + LSH (parity datasketch)

`MinHashDedup` (`packages/agent_memory/lib/src/minhash_dedup.dart`): dedup dokumen untuk
ingest RAG — shingle word 3-gram, hash FNV-1a, 64 permutasi af `(a·h+b) mod p` (p prima
> 2^32), LSH banding `rowsPerBand=4` (16 band). Estimasi kemiripan Jaccard dari signature;
keputusan duplikat pada `jaccardThreshold` (default 0.9).

- Deterministik: kandidat dinilai lewat skor maksimum eksplisit, urutan map tidak
  memengaruhi hasil; signature kosong (dokumen pendek) → fail-open bukan duplikat.
- API: `add/remove/findDuplicate/stats` + `MinHashResult{isDuplicate, duplicateOf, similarity}`.
- **Wiring**: `RagPipeline(dedup: ...)` — knob YAML `agent.rag_dedup` (default **false**;
  true → `MinHashDedup()` dipakai di awal `ingest()`, dokumen duplikat dilewati seluruhnya,
  hasil tersimpan di `lastDedupSkip`).

Batas jujur: MinHash adalah estimasi Jaccard (false positive/negative mungkin pada
threshold batas); shingle kata saja (tanpa karakter).

## 2. Grounded entity extraction (parity langextract)

`packages/agent_memory/lib/src/langextract.dart`: ekstraksi entitas ter-grounding tanpa
LLM — kalimat dipecah dengan offset awal (`groundedSentences`, batas `.!?;` + baris baru,
offset menunjuk awal teks ter-trim), entitas = rangkaian token berkapital + nama berkutip
(`extractGroundedEntities`), semua offset karakter `[start, end)` valid
(`text.substring(start, end) == entity`).

- **Wiring**: `EntityGraphMemory.ingestText(text, {source})` — kalimat dengan ≥2 entitas
  diindeks sebagai fakta id `<source>#<sentenceId>` (relasi ko-okurensi butuh dua simpul);
  idempoten per source, dipertahankan `save()` atomic bila dirty.

Batas jujur: heuristik kapital/kutip saja (langextract asli memakai LLM + schema); teks
Indonesia tanpa kapital tidak terekstrak.

## 3. Bootstrap few-shot (parity DSPy)

`packages/agent_core/lib/src/bootstrap_few_shot.dart`: optimasi prompt ala DSPy —
zero-shot baseline → kasus dengan skor ≥ `demoThreshold` jadi kandidat demo (sort skor
desc, tie-break indeks → deterministik) → prompt terkompilasi (instruksi + `maxDemos`
blok `Input:/Output:`) → re-run → bandingkan skor. Fail-open: tanpa kandidat →
`optimizedScore = baselineScore`.

- `call` dan `score` disuntik host; modul tidak pernah memanggil LLM sendiri.
- **Wiring CLI**: `tiko eval prompt-optimize --cases c.jsonl [--max-demos N]
  [--threshold F] [--instruction S] [--scorer contains|exact] [--out report.json]` —
  kasus JSONL `{input, reference?}`, pemanggilan via `TikoRuntime.chatWithStatus`
  (sessionId deterministik `eval:prompt-optimize:<fnv1a>`), scorer `contains` (default)
  atau `exact` (normalisasi spasi+case); tanpa reference → skor 0.

Batas jujur: bukan compiler DSPy penuh (tanpa teleprompter/multi-step metric); satu
strategi bootstrap dengan proksi scorer leksikal.

## 4. Role-play dua persona (parity CAMEL)

`packages/agent_core/lib/src/role_play.dart`: inception prompting ala CAMEL — dua persona
(task-setting & task-executing) berdialog bergantian sampai stop phrase `TASK DONE`
(case-insensitive) atau `maxTurns` (2..30). Fail-closed: jawaban kosong → stopReason
`empty` (tidak berputar tanpa progres).

- **Wiring CLI**: `tiko eval roleplay --task T [--max-turns N] [--a-name N --a-prompt P]
  [--b-name N --b-prompt P] [--out transcript.json]` — dua sessionId terpisah
  (`eval:roleplay:<persona>:<fnv1a-task>`), transcript JSON berisi `turns/completed/
  stop_reason`.

Batas jujur: transkrip tidak menyimpan token usage per turn; stop phrase tunggal
(CAMEL asli mendukung protokol lebih kaya).

## Verifikasi

- `dart test packages/agent_core/test packages/agent_memory/test` — lulus (termasuk
  25+ test baru: minhash_dedup, langextract, bootstrap_few_shot, role_play).
- `dart test packages/tiko_runtime/test` — lulus (1 kegagalan pre-existing
  `DaemonManager.start proses mati awal` di sandbox, tidak terkait).
- `dart analyze apps/tiko packages/agent_core packages/agent_memory packages/tiko_runtime`
  — 0 error, 0 warning.
- `python3 scripts/audit_empty_catch.py .` PASS; `python3 scripts/audit_docs_index.py .` PASS.
