# 104 — Seleksi Skill: Menu "Skills Tersedia", Tool `use_skill`, Matching Semantik

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-16 · Status: Implemented · Bahasa: Indonesia

Perbaikan tiga celah pemilihan skill hasil audit docs/103-analisis (semua additive,
default aman, tanpa dependensi baru):

## 1. Celah 1 — Blok "Skills tersedia" mati di produksi

`ContextBuilder.skillDescriptions` tidak pernah diisi `RuntimeContext`, sehingga model
tidak pernah melihat daftar skill di sesi utama dan tidak bisa memilih secara sadar.

**Perbaikan** (`packages/agent_core/lib/src/context_builder.dart`): bila host tidak
menyuntik `skillDescriptions`, daftar diturunkan dari `SkillRegistry.active` — skill
aktif, **tanpa** yang `disable_model_invocation` (deskripsinya memang disembunyikan dari
model). Header blok kini menyertakan cara memuat:

```
Skills tersedia (muat isi skill dengan tool `use_skill` {slug}; skill bertanda
context=fork disarankan lewat `spawn_subagent` arg `skills`):
- <name>: <description> (status=..., triggers=...)
```

Kompresi `agent.skill_desc_max_chars` tetap berlaku; perilaku lama (host menyuntik
daftar eksplisit) tetap menang bila ada.

## 2. Celah 2 — Tidak ada jalur eksplisit model memilih skill di sesi utama

**Perbaikan**: tool baru **`use_skill`** (`packages/agent_tools/lib/src/skill_loader.dart`,
otomatis terdaftar di `createBuiltinTools` bila `skillRegistry` tersedia):

- Argumen `{slug}`; sukses → body SKILL.md penuh dikembalikan sebagai `[Skill:<slug>] ...`.
- **Fail-closed terhadap lifecycle**: slug tak dikenal → error + daftar slug tersedia
  (bebas body); `retired` → ditolak; `draft` → ditolak dengan arahan
  `tiko skills evaluate <slug> [--promote]`; `disable_model_invocation` → ditolak
  (hanya bisa dipicu user).
- Risk `low`, parallel-safe default.

Keterbatasan jujur: pemakaian via `use_skill` tidak tercatat di `SkillRegistry.recordUse`
(akuntansi uses/successes tetap lewat trigger-match pasca-turn di `AgentLoop`) — skill
yang hanya dimuat via tool ini belum mendapat metrik/feedback routing.

## 3. Celah 3 — Matching hanya substring trigger

**Perbaikan**: `SkillSemanticMatcher` (`packages/agent_core/lib/src/skill_semantic.dart`)
— fallback kosinus query vs deskriptor skill (`name — description — triggers`), vektor
deskriptor di-cache per slug (`clearCache()` saat reload skill), kandidat urut skor desc
tie-break slug, ambang di-clamp 0.5..0.99. Never-raises: kegagalan embedder → daftar
kosong (fail-open).

- **Wiring**: knob `agent.skill_semantic` (default **off**) + `agent.skill_semantic_threshold`
  (default 0.82); runtime membangun matcher hanya bila knob on DAN embedder tersedia
  (`memory.embed` atau fallback hashing offline) — tanpa embedder, dorman.
- Aturan inject sama dengan jalur trigger: draft/retired/disable-model-invocation tidak
  pernah di-inject; fallback hanya dicoba bila tidak ada trigger substring yang cocok.

## Verifikasi

- `dart test packages/agent_core/test packages/agent_tools/test packages/tiko_runtime/test`
  — lulus (828 + 1161 + 1512; satu-satunya kegagalan `DaemonManager.start proses mati
  awal` adalah pre-existing di sandbox, tidak terkait).
- Test baru: `skill_semantic_test.dart`, `context_builder_skills_test.dart` (menu,
  penyembunyian, fallback, regresi trigger), `skill_loader_test.dart` (fail-closed
  lifecycle), `skill_semantic_config_test.dart` (parse knob).
- `dart analyze` (agent_core, agent_tools, tiko_runtime, agent_gateway, apps/tiko)
  — 0 error, 0 warning.
