# 106 — Aktivasi Skill Golden Eval + Metrik use_skill + Katalog Hub Offline

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-16 · Status: Implemented · Bahasa: Indonesia

Menutup tiga celah lanjutan dari docs/104 dan docs/105: (1) mekanisme aktivasi
14 skill draft menjadi `trial` lewat golden eval, (2) metrik pemakaian skill
yang dimuat model secara eksplisit via tool `use_skill`, dan (3) katalog
referensi skill eksternal (Skills Hub) yang bisa dijelajahi offline.

## 1. Aktivasi golden eval + kandidat terisolasi

**Masalah**: skill berstatus `draft` tidak pernah di-inject context_builder,
sehingga golden task yang mengandalkan body skill tidak pernah bisa teruji —
skill draft tidak akan pernah lolos ke `trial`.

**Solusi** (fail-closed, registry produksi tidak disentuh):
- `buildGoldenEvaluator` (tiko_runtime) mendaftarkan **salinan** skill ke
  registry evaluasi terisolasi dengan `status: SkillStatus.trial`, sehingga
  body ter-inject saat eval golden berjalan.
- 14 file golden baru `test/golden/<slug>.yaml` (satu per skill docs/105),
  kategori `skill-smoke`: input memuat trigger pertama skill (agar body
  ter-inject), kriteria `answer_contains`/`answer_regex`, `allowed_tools`
  dari builtin yang sudah ada.

**Cara pakai** (butuh provider LLM terkonfigurasi):
```bash
tiko skills evaluate <slug> --promote   # lolos golden → status trial
tiko skills approve <slug> --actor <nama>  # trial → approved
```

**Batasan jujur**: golden smoke ini memverifikasi injection + kriteria
jawaban, bukan kualitas prosedural mendalam; kriteria tetap heuristik
substring/regex tanpa LLM-judge.

## 2. Metrik `use_skill` eksplisit

**Masalah**: `SkillRegistry.recordUse` hanya dihitung dari trigger-match
teks user. Saat model memilih skill eksplisit via tool `use_skill`
(docs/104) tanpa trigger substring di teks, pemakaian tidak tercatat —
metrik uses/successRate bias terhadap skill ber-trigger lebar.

**Solusi**: akhir turn di `AgentLoop.handle`, trace tool `_lastToolTraces`
dengan `name == 'use_skill'` diekstrak slug-nya, di-dedup terhadap
trigger-match, dan `recordUse` dipanggil hanya untuk skill non-draft/non-
retired (fail-closed terhadap lifecycle sama seperti auto-match).

**Batasan jujur**: metrik lokal per-proses; tidak ada agregasi lintas
mesin. Slug diambil dari argumen trace yang sudah disanitasi.

## 3. Katalog hub offline

**Masalah**: `skills hub` butuh jaringan ke TIKO_SKILLS_HUB_URL; tidak ada
cara menelusuri referensi skill eksternal saat offline.

**Solusi** (default-off terhadap runtime, read-only):
- `packages/agent_core/lib/src/skill_hub_catalog.dart`: `HubCatalogEntry`,
  `loadHubCatalog(path)` — parser YAML list yang fail-closed (slug regex,
  slug unik, source wajib https, else `FormatException`).
- `skills/hub_catalog.yaml`: 24 skill kurasi dari riset
  (anthropics/skills, awesome-claude-skills, kodustech) — katalog referensi,
  bukan skill aktif.
- CLI: `tiko skills hub catalog [query]` mencetak `slug\tkategori\tdeskripsi\tsource`.

**Batasan jujur**: entri katalog adalah pointer ke sumber eksternal (https),
bukan salinan isi; instalasi tetap lewat alur skill normal dan
`disable_model_invocation`/lifecycle tetap berlaku setelah di-install.
