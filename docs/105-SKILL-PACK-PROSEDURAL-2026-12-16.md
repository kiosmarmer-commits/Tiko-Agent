# 105 — Paket Skill Prosedural (14 skill, format SKILL.md Tiko)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-16 · Status: Implemented · Bahasa: Indonesia

Menambah 14 skill prosedural ke `skills/` — adaptasi dari riset referensi
(anthropics/superpowers, awesome-claude-skills, marketplace SKILL.md) yang dipilih
karena **murni prosedural** (tanpa tool/API baru), sehingga langsung kompatibel
dengan format, lifecycle, dan validator Tiko.

## Daftar skill (semua `status: draft`, `version: 1`)

| # | Skill | Sumber parity | Inti |
|---|---|---|---|
| 1 | `test-driven-development` | superpowers | RED → GREEN → REFACTOR, satu test per siklus |
| 2 | `systematic-debugging` | superpowers | Reproduksi → hipotesis falsifiable → perbaiki akar |
| 3 | `verification-before-completion` | superpowers | Tanpa bukti eksekusi nyata, tanpa klaim "selesai" |
| 4 | `writing-plans` | superpowers | Spesifikasi → rencana bertahap + kriteria selesai |
| 5 | `executing-plans` | superpowers | Satu langkah + verifikasi, baru lanjut |
| 6 | `brainstorming` | superpowers | Gali kebutuhan: satu pertanyaan kunci per waktu |
| 7 | `using-git-worktrees` | superpowers | Isolasi kerja per tugas via worktree |
| 8 | `requesting-code-review` | superpowers | Review request dengan diff + area berisiko |
| 9 | `receiving-code-review` | superpowers | Evaluasi komentar: valid → perbaiki, keliru → bukti |
| 10 | `finishing-a-development-branch` | superpowers | Integrasi rapi, tanpa force-push |
| 11 | `pr-review` | community | Temuan berdampak: file:line + saran konkret |
| 12 | `session-handoff` | community | Handoff note: status, keputusan, sisa, perangkap |
| 13 | `what-could-break` | community | Telusuri consumer/data/aturan duplikat + cek kritis |
| 14 | `planning-with-files` | community | Memori kerja di file, tahan pemadatan konteks |

## Format & lifecycle

- Identik skill existing: frontmatter `name/description/triggers/tools/version/status`
  + section `## Tujuan / ## Kapan dipakai / ## Langkah / ## Kegagalan umum`,
  seluruhnya bahasa Indonesia.
- `tools:` hanya merujuk tool bawaan yang sudah ada (`shell`, `read_file`,
  `write_file`, `grep`, `web_fetch`) — tanpa dependensi baru.
- Semua `status: draft`: aktivasi lewat jalur resmi
  `tiko skills evaluate <slug> [--promote]` + approval (golden eval terisolasi),
  konsisten docs/26 dan SkillPromotionGate.

## Perbaikan ikutan

- `skills/agent-ops/SKILL.md` **tidak punya pembuka `---`** sehingga frontmatter-
  nya tidak pernah ter-parse (`SkillParser.parse` return null) — skill agent-ops
  nyaris mati di registry. Diperbaiki (bug pre-existing).

## Verifikasi

- Test baru `packages/agent_core/test/workspace_skills_pack_test.dart`: 14 skill
  ada, semua SKILL.md parse valid + lolos `SkillValidator`, semua draft + punya
  trigger, `SkillRegistry.loadFromDirectory` memuat 17 skill dan trigger-match
  bekerja (dijalankan dari root repo maupun root package).
- `dart test packages/agent_core/test` — lulus semua.
- `dart analyze packages/agent_core` — 0 error, 0 warning.
