# 77 — Jembatan "Lessons → Skills" (Desain & Implementasi)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12 · Status: implemented · Scope: tiko_runtime, agent_gateway, agentd, tiko (TUI)

## 1. Masalah

Loop refleksi (docs `reflection_loop`) sudah menghasilkan lesson — pola
`{id, trigger, insight, action, timesReinforced, isSuccessful}` yang
disimpan di `dataDir/lessons.json` dan diinjeksi ke prompt. Namun lesson
tidak pernah menjadi **skill**: pola yang sudah terbukti berulang tetap
harus "dipelajari ulang" setiap sesi melalui injeksi prompt, dan tidak
pernah melewati pipeline promosi skill (golden → trial → approved) yang
sudah ada.

## 2. Desain

### 2.1 Komponen: `LessonSkillBridge` (tiko_runtime)

- **Input**: daftar lesson dari `ReflectionEngine.all`.
- **Filter**: `timesReinforced >= minReinforce` (default 1 = pola
  berulang minimal dua kali). `onlyIds` memaksa distilasi lesson
  tertentu tanpa filter.
- **Output**: satu file `skillsRoot/lesson-<id>/SKILL.md` per lesson +
  registrasi draft ke `SkillRegistry`.
- **Deterministik, tanpa LLM**: body skill ditemplate dari field lesson
  (Pemicu / Insight / Aksi + provenance). Murah, teruji, tanpa biaya
  model.
- **Slug**: `lessonSlug(id)` → `lesson-l12` (id lesson persisten di
  lessons.json, jadi slug stabil lintas restart; id tak-standar
  disanitasi, id kosong jatuh ke hash 8 char).

### 2.2 Skema SKILL.md

```markdown
---
name: 'Lesson: <trigger (maks 48 char)>'
description: '<insight> → <action> (maks 160; lesson korektif diberi awalan "Hindari: ")'
triggers: [hingga 3 kata kunci >= 4 char]
---

# Lesson <id>

Didistilasi otomatis dari loop refleksi (docs/77); status
draft — aktivasi wajib lewat gate evaluate/approve.

- **Sumber**: sesi `<id>` (<ISO8601>), diperkuat Nx
- **Jenis**: pola berhasil | korektif (hindari)

## Pemicu / ## Insight / ## Aksi
```

### 2.3 Fail-closed

1. Tulis file → parse `SkillParser.parse` → `SkillValidator.validate`.
2. Gagal (frontmatter tidak valid, konten mencurigakan, terlalu besar)
   → file **dihapus**, lesson dilewati, temuan dilaporkan di
   `findings` — satu lesson buruk tidak pernah menggagalkan yang lain.
3. Exception tulis → ditangkap per-lesson, tidak pernah naik.
4. Cap `maxLessonSkills` (default 25) skill `lesson-*` — anti-nestle
   growth; kelebihan dilaporkan sebagai finding.
5. Dedup via slug: lesson yang sudah didistilasi dilewati.

### 2.4 Human-in-the-loop

Hasil distilasi **selalu** `SkillStatus.draft`. Aktivasi tetap melalui
alur existing: `rt.evaluateSkill(slug)` (scan + golden gate) →
`rt.approveSkill(slug)` dengan approval ledger. Skill draft dari disk
otomatis dimuat ulang saat restart
(`SkillRegistry.loadFromDirectory(abs('skills'))` di runtime).

## 3. Wiring

| Titik | Perilaku |
| --- | --- |
| `agent.lesson_skills: true` (config, default off) | Setelah `reflectOnTurn` selesai menyimpan lesson → `rt.distillLessonSkills()` best-effort (try/catch, error ke stderr, refleksi tidak pernah gagal karenanya) |
| `POST /v1/lessons/distill` | REST manual; body `{min_reinforce?: int}`; provider null → 501 fail-closed; `min_reinforce` non-int → 400 |
| `GET /v1/lessons` | Daftar lesson (`Lesson.toJson`); provider null → 501 |
| `/lessons [distill]` (TUI lokal) | `rt.reflectionEngine.all` / `rt.distillLessonSkills()` |
| `/lessons [distill]` (TUI remote) | `TikoRemoteClient.lessons()` / `distillLessons({minReinforce})` |

agentd menyuntikkan `lessonsProvider` (dari `rt.reflectionEngine?.all`)
dan `lessonDistillProvider` (ke `rt.distillLessonSkills`).

## 4. Format API

`GET /v1/lessons` → `{"lessons": [Lesson.toJson, ...]}`
`POST /v1/lessons/distill` →
`{"ok": bool, "distilled": [slug], "skipped": [alasan], "findings": [temuan], "considered": n}`

## 5. Konfigurasi

```yaml
agent:
  lesson_skills: true   # default false — opt-in
```

## 6. Test

- `packages/tiko_runtime/test/lesson_skill_bridge_test.dart`: distilasi
  membuat SKILL.md + register draft + roundtrip parser; filter
  minReinforce; dedup; cap; onlyIds; slug stabil; lesson korektif.
- `packages/agent_gateway/test/http_api_gui_parity_test.dart`: 200/400/501
  kedua endpoint.
- `packages/tiko_runtime/test/remote_cloud_test.dart`: `lessons()` +
  `distillLessons()` terhadap daemon stub.
- `apps/tiko/test/tiko_cli_test.dart`: formatter `formatLessonsLines` /
  `formatDistillLines`.

## 7. Follow-up (sengaja di luar batch ini)

- ~~Halaman GUI "Lessons" (daftar + tombol distill)~~ — **selesai** di
  docs/78 (`ui/lessons_view.dart`, route `AppRoute.lessons`).
- Distilasi grup lesson serupa menjadi satu skill (klastering lokal).
- Penghitungan otomatis `minReinforce` adaptif dari tingkat noise
  lesson.
