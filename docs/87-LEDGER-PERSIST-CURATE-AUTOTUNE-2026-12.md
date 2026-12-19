# 87 — Buku Besar Tim Lintas-Run, Kurasi Opsional & Auto-Tune — 2026-12

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Melanjutkan docs/85: menutup tiga item backlog §2.3 buku besar tim
(task/progress ledger ala Magentic-One, arXiv:2407.01478). Semua additive,
default off, fail-closed terhadap config operator dan fail-open terhadap
kegagalan filesystem/LLM (run tim tidak pernah gagal karena fitur ini).

## 1. Persistensi lintas-run (`agent.team_ledger_persist`, default off)

| Aspek | Desain |
|---|---|
| Store | `TeamLedgerStore` — satu file JSON di `$dataDir/team_ledger_store.json`, tulis atomik (tmp+rename), operasi never-raises (file korup → load kosong) |
| Seed | Awal run: maks 10 fakta + 5 kegagalan + 200 id selesai dari run sebelumnya; entri lama diberi penanda jujur `[run sebelumnya]` agar agen tahu ini konteks lintas-run, bukan hasil run ini; prefix dilepas dulu saat re-seed agar tidak menumpuk |
| Simpan | Akhir run puncak: `ledger.export()` → save atomik (best-effort) |
| Syarat | Hanya aktif bila `agent.team_ledger` (atau profil autopilot) juga on; nested run tidak persist |

Batasan jujur: store tunggal global (bukan per-tim/per-goal) — konteks
lintas-run bersifat memori kerja jendela-bergeser, bukan arsip proyek.

## 2. Kurasi opsional sebelum re-plan (`agent.team_ledger_curate`, default off)

Seam `ledgerCurator` di `BotTeamRunner`: sebelum prompt re-plan disusun, blok
buku besar mentah dikirim ke **satu panggilan LLM murah tanpa tool** (wiring
host memakai `chatWithStatus`, maxIterations 1, budget token kecil) untuk
diringkas maksimal 10 baris. Hasil non-kosong menggantikan blok mentah di
prompt re-plan + event `team.ledger_curated` (bebas-konten: hanya `run_id` +
`chars`). **Gagal/throw → blok mentah tetap dipakai (fail-open)** — kurasi
tidak pernah menghilangkan konteks kegagalan.

## 3. Kandidat auto-tune (`autotune.team_ledger`, default off)

`AutoFeature.teamLedger` (wire-format `team_ledger`) ditambahkan ke tuner
(docs/59):

- Heuristik deterministik: sinyal yang sama dengan `team_replan` — run tim
  sebelumnya gagal, atau goal panjang (>600 char) / multi-tahap (≥2 sinyal
  langkah). Perilaku lama `team_replan` tidak berubah.
- Tunduk pada master switch + sub-whitelist + budget sesi + cooldown; fitur
  yang sudah on via config/profil autopilot tidak dikandidatkan (operator
  selalu menang).
- Tool `autotune` kini menerima permintaan elevasi `team_ledger`.

## 4. Test

`packages/tiko_runtime/test/bot_team_ledger_persist_test.dart` (10):

1. Run pertama menyimpan store atomik; run kedua prompt berisi
   `[run sebelumnya]` + fakta lama.
2. Persist off → tidak ada file store.
3. Store korup → run tetap sukses, store ditulis ulang valid (fail-open).
4. Seed berulang tidak menumpuk penanda.
5. `TeamLedgerStore`: file absen → load kosong; save → load balik (buat dir
   rekursif).
6. Kurator sukses → blok terkurasi menggantikan blok mentah + event
   `team.ledger_curated`.
7. Kurator throw → blok mentah (fail-open).
8. Autotune: run gagal → kandidat + elevate bila whitelist.
9. Tanpa whitelist → diblokir jujur.
10. Goal multi-tahap → kandidat (teamReplan tidak berubah); sudah-on tidak
    dikandidatkan; `autoFeatureByName('team_ledger')` benar.

## 5. Status backlog docs/85 §2.3 setelah gelombang ini

| Item backlog (docs/85) | Status |
|---|---|
| Ledger lintas-run/persisten | **Implemented** (opt-in, docs §1) — arsip proyek jangka panjang tetap tugas memori utama |
| Ledger-updater agent LLM | **Implemented** bentuk kurasi re-plan (opt-in, docs §2) — bukan updater per-node ala Magentic-One penuh (biaya token; jujur didokumentasikan) |
| Kandidat auto-tune | **Implemented** (opt-in whitelist, docs §3) |

## 6. Referensi

- docs/85 (buku besar tim), docs/58 (orkestra lanjutan), docs/59 (auto-tune),
  docs/60 (profil autopilot).
- Magentic-One (arXiv:2407.01478) — task/progress ledger.
