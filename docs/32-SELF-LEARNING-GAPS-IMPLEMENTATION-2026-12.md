# 32 — Implementasi Gap Self-Learning (G1–G5)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


**Terakhir diperbarui:** Desember 2026.
**Status:** G1–G5 **IMPLEMENTED** (bukti test deterministik di PR ini).

## 0. Konteks

Analisis kapabilitas self-learning/auto-tool (56 sumber eksternal — lihat
laporan analisis sesi; rujukan utama: LATM 2305.17126, GEPA 2507.19457,
AutoGuide 2403.08978, SkillWeaver 2504.07079, Voyager 2305.16291, Agent
Workflow Memory 2409.07429, Reflexion 2303.11366, ExpeL 2308.10144)
menghasilkan lima gap terhadap fondasi yang sudah ada (ToolMakerPipeline
fase 37, AbSkillTrial, harvestGoldenEvals, SkillPackage). Dokumen ini
mengikat implementasinya; prinsip warisan tetap berlaku: fail-closed, tanpa
dependensi pub baru, never-raises pada API modul, test deterministik tanpa
jaringan, dan fitur LLM-heavy default OFF.

## 1. Ringkasan status

| # | Gap | Status | Lokasi utama |
|---|-----|--------|--------------|
| G1 | Pemicu otonom ToolMakerPipeline | Implemented | `packages/tiko_runtime/lib/src/tool_maker_trigger.dart`, wiring `tiko_runtime.dart` (Fase 37/50) |
| G2 | Evolusi prompt reflektif (GEPA/AutoGuide-style) | Implemented | `packages/tiko_runtime/lib/src/prompt_evolution.dart`, tool `prompt_evolve`, wiring `tiko_runtime.dart` + `tiko_runtime_internals.dart` |
| G3 | Harvest eval regresi dari kegagalan | Implemented | `harvestFailureEvals` di `benchmark_replay.dart`, CLI `tiko eval harvest --failures` |
| G4 | Distilasi/transfer skill antar-agent | Implemented | `packages/agent_core/lib/src/skill_distill.dart`, CLI `tiko skills distill` |
| G5 | Cache lintas-instansi forged tools | Implemented | `packages/tiko_runtime/lib/src/forged_tool_cache.dart`, wiring saat boot |

## 2. G1 — Pemicu otonom tool maker (LATM-style)

- `ToolMakerAutoTrigger.observe({toolName, toolExists, isError, errorDetail})`
  dipanggil dari audit callback turn chat (setelah `postMortem.observe`).
  Signature kegagalan: `missed:<nama>` (tool tidak ada di registry) dan
  `error:<nama>` (call tool bermasalah); nama berawalan `made_` diabaikan.
- Threshold tercapai → `_maybeFire` memeriksa cooldown per signature
  (default 360 menit), budget harian (default 2/hari, injectable clock),
  dan dedupe attempt aktif sebelum menjalankan pipeline `make` secara
  unawaited; detail error direduksi satu baris (maks 200 char).
- Event: `tool_maker.auto_trigger` (dipicu), `tool_maker.auto_result`
  (laporan `ToolMakerReport`), `tool_maker.auto_skipped` (dibatasi
  cooldown/budget).
- Config `tool_maker:`: `auto_enabled` (default **false**),
  `auto_missed_threshold` (3), `auto_error_threshold` (5),
  `auto_cooldown_minutes` (360), `auto_max_per_day` (2); clamp fail-open.

## 3. G2 — Evolusi prompt reflektif (GEPA/AutoGuide-style)

- `PromptEvolutionEngine.runCycle({focus, tasks, reflect, evaluate,
  failureSummary})`: reflect (LLM menghasilkan kandidat guideline dari
  ringkasan kegagalan) → evaluasi interleaved incumbent vs kandidat pada
  tugas golden (`repeats` putaran per tugas, shuffle deterministik
  `math.Random(round)`) → promosi fail-closed: kandidat hanya aktif bila
  weighted-rate kandidat > incumbent + `min_improvement` (default 0.05);
  verdict selain `promoted` (`kept`/`inconclusive`) tidak mengubah
  guideline aktif.
- Guideline aktif disuntik ke system prompt turn chat sebagai
  `[GUIDELINE EVOLUSI]` (RuntimeContext `evolvedGuideline`); ledger siklus
  (maks 50 entri) persist ke `<data_dir>/prompt_evolution.json`
  (korup → dimulai kosong); event `prompt_evolution.cycle`.
- Tool `prompt_evolve` (risk high, timeout 600s) menjalankan satu siklus
  via `runPromptEvolutionCycle`; tugas dari `<golden_dir>/prompt_evolution.yaml`,
  fallback `skills_smoke.yaml`; ringkasan kegagalan otomatis dari
  trajectory (5 prompt gagal terakhir, fail-soft).
- Config `prompt_evolution:`: `enabled` (default **false**), `repeats` (2),
  `max_tasks` (12), `min_improvement` (0.05), `max_guideline_chars` (1200),
  `max_ledger_entries` (50).

## 4. G3 — Harvest eval regresi dari kegagalan

- `harvestFailureEvals({trajectoryDir, outPath, requireTools, limit})`
  memilih sesi trajectory dengan `expect_success == false`, skip prompt
  internal `/`, dedupe, dan menulis JSONL `expect_success: false` —
  kegagalan nyata menjadi kasus regresi (Reflexion/ExpeL-style).
  Anti-timpa: `outPath` yang sudah ada → `ArgumentError`.
- CLI: `tiko eval harvest --failures` (jalur lama `harvestGoldenEvals`
  tidak berubah).

## 5. G4 — Distilasi/transfer skill antar-agent (SkillWeaver-style)

- `SkillDistiller.distill({source: SkillPackage, targetProfile, llmTurn?})`
  mengubah skill paket eksternal (format `tiko-skill-package`, parse
  fail-closed) menjadi draft skill lokal: slug `distilled-<source-slug>`,
  selalu status `draft` (butuh review), header provenance, badan hasil
  kondensasi heuristik (pertahankan heading + baris imperatif, buang code
  block setelah yang pertama) atau LLM (`llmTurn` ter-inject; gagal →
  fallback heuristik), lalu lolos `SkillValidator.validate` (maks 4096
  byte, tanpa pola secret) sebelum `ok: true`.
- CLI: `tiko skills distill <package.json> [--profile name]` menyimpan
  draft via `SkillDraftBuilder.saveDraft` ke `skillsDir` profil.

## 6. G5 — Cache lintas-instansi forged tools

- `ForgedToolCache` menyimpan def tool `made_*` (regex `^made_[a-z0-9_]{1,40}$`)
  ke `<data_dir>/forged_tool_cache/manifest.json` — manifest ber-checksum
  sha256 kanonik via `ToolPackager.export`, atomic write (tmp+rename),
  hanya saat pipeline maker sukses register di instance tsb
  (`tool_maker.cache_enabled`, default true).
- Saat boot, `loadInto` memuat manifest dan meng-install ulang hanya def
  yang lolos contract tests ulang via `ToolForge` (fail-closed: sandbox
  tidak ada / test gagal → skip, bukan install; nama sudah terdaftar →
  skipped). Manifest korup/checksum salah → ditolak.
- Laporan `ForgedToolCacheLoadReport` membedakan `missing: true` (manifest
  belum ada — kondisi normal instance baru, tanpa checksumError) dari
  `checksum_error` (korup/tamper). Event `tool_maker.cache_load` hanya
  di-emit bila ada instalasi nyata atau checksum error.

## 7. Batasan

- G1 dan G2 default OFF (pola gating fitur LLM-heavy: group_chat, routine,
  swe); keduanya butuh LLM auxiliar aktif (fail-closed tanpa provider).
- G5 hanya meng-cache tool yang lolos contract tests; sandbox wajib untuk
  reinstalasi — cache tanpa sandbox valid tidak pernah meng-install.
- G4 menghasilkan draft, bukan skill aktif; review user tetap wajib.
- Budget/daemon G1 in-memory per instance (tidak persist antar restart).

## 8. Validasi

- `dart analyze --fatal-warnings`: tiko_runtime, agent_core (lib), apps/tiko,
  apps/agentd, apps/agent_cli — No issues (sisa info lint nonfatal
  prae-eksisting di test agent_core/agent_tools).
- `dart test`: tiko_runtime 1067 (+1 skipped), agent_core 627,
  agent_tools 880, agent_security 156, agent_memory 259, apps/tiko 94 —
  semua lulus, termasuk test baru AUTO-1..6, EVOLVE-1..7, CACHE-1..7,
  DISTILL-1..6, harvest-failure S21, dan config tool_maker auto/cache.
- `python3 scripts/audit_empty_catch.py` PASS;
  `python3 scripts/audit_docs_index.py` PASS (paritas H3).
