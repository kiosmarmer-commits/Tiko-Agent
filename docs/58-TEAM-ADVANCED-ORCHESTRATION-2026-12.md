# 58 — Orkestra Tim Lanjutan: Re-plan, Mailbox Peer, Team of Teams, Verify Paralel (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


## Ringkasan

Empat peningkatan orkestra `BotTeamRunner` (Fase C) menjawab keterbatasan
multi-agent yang teridentifikasi saat audit "AI berjalan beriringan"
(coder + debugger + riset + auditor). Semua **additive, default-off**,
fail-closed, dan bounded. Referensi desain:

- AgentVerse (ICLR 2024, arXiv:2308.10848) — rekrutmen/pemanggilan ulang
  expert dinamis ketika solusi belum selesai (dasar re-plan).
- AutoGen (arXiv:2308.08155) — percakapan multi-agent terstruktur (dasar
  mailbox peer).
- MetaGPT (arXiv:2308.00352) — Shared Message Pool antar peran (dasar
  mailbox; kami pilih inbox per-node bounded, bukan pool global tak terbatas).
- "Why Do Multi-Agent LLM Systems Fail?" (arXiv:2503.13657) — kegagalan
  spesifikasi & verifikasi antar-agent; memotivasi konteks kegagalan eksplisit
  saat re-plan dan bukti kegagalan terstruktur saat repair.
- Survei dynamic task graph (Electronics 15(11):2475, 2026) — eksekusi DAG
  asinkron dengan graf yang berubah saat runtime.

## 1. Re-plan otomatis (`agent.team_replan_max`, default 0 = off)

Node DAG yang gagal tidak lagi hanya di-skip + repair verify. Dengan knob
0–2, setelah gelombang DAG selesai dengan kegagalan, planner dipanggil ulang
dengan prompt `_replanPrompt` berisi: daftar tugas **SUDAH SELESAI** (dengan
output ter-tail, larangan mengulang) dan tugas **GAGAL** (dengan error
eksplisit) — planner menyusun **DAG LANJUTAN** yang hanya mencakup sisa
pekerjaan. Id node baru di-prefix `r<attempt>_` agar tidak bentrok; mailbox
mendaftarkan id baru; event `team.replanned` / `team.replan_skipped` /
`team.replan_failed` memancarkan status jujur. Gagal parse replan = berhenti
dengan hasil parsial (tidak ada fallback karangan). `BotTeamRunResult`
menambah `replan_count`.

## 2. Mailbox antar-peer (`agent.team_mailbox`, default off)

Anggota tim menerima tool `team_mail_send` (risk low, parallelSafe false)
terikat run: `send(from: nodeId, to: nodeId, text)`. Kontrak fail-closed dan
bounded: tujuan wajib id node dalam rencana, teks ≤ 4000 karakter, maks 8
pesan per tujuan, tidak ke diri sendiri, dan **pesan ke node yang sudah
selesai ditolak dengan alasan eksplisit** (bukan senyap). Pesan yang valid
disuntikkan ke prompt node tujuan saat node itu mulai (blok
`PESAN DARI REKAN TIM`). Statistik `sent/rejected/pending` dilaporkan jujur
di `mail_stats`. Ini pengganti ringan "Shared Message Pool" MetaGPT yang
bounded per-node.

## 3. Team of teams (`agent.team_nested`, default off)

Node dengan metadata `subteam: true` (dari planner JSON) dieksekusi sebagai
**nested run tim penuh** (planner → DAG → sintesis) dengan `goal` = prompt
node. Batas fail-closed: kedalaman maksimum **1** (nested runner selalu
`allowSubteams: false`) dan maksimum **2 subteam per run**. Nested run gagal
→ node gagal jujur dengan alasan `subteam run <id> gagal: ...` sehingga node
hilir ter-skip (anti-halusinasi berantai). Knob off → node tetap dijalankan
sebagai node biasa + event `team.subteam_skipped` (tidak pernah crash).
Nested run membuka runId sendiri di papan swarm (observabilitas terpisah).

## 4. Verify paralel + bukti kegagalan isolate (`agent.team_verify_concurrent`, default off)

- Review critic dan verifikasi pertama saling independen: dengan knob aktif,
  keduanya dijalankan bersamaan (`Future.wait`) — hemat wall-clock tanpa
  mengubah semantik hasil. Default tetap urutan lama review → verify.
- Prompt repair untuk output verifikasi besar (> 4000 karakter) kini memakai
  **bukti kegagalan terstruktur**: garis-garis yang cocok pola kegagalan
  diekstraksi via `IsolatePool` (fungsi top-level `tikoVerifyFailureDigest`,
  bounded 40 baris) sehingga kerja regex/string besar tidak memblokir event
  loop runtime; gagal isolate → fallback jujur ke tail biasa.

## Test

`packages/tiko_runtime/test/bot_team_advanced_test.dart` (11 test):
replan sukses/off/sampah, mailbox deliver+reject/off/pembatasan, subteam
on/off/nested-gagal, digest bounded, verifyConcurrent end-to-end, repair
dengan bukti kegagalan.

## Batas yang jujur

- Re-plan tidak mengulang node sukses (by design), tapi juga tidak menjamin
  planner mencakup semua kegagalan — riwayat node gagal tetap tampil di
  `nodeRecords`; sukses akhir dinilai dari DAG replan terakhir + verify.
- Mailbox adalah pesan tertulis satu-arah yang dibaca saat node mulai — bukan
  chat real-time antar-peer (node berjalan paralel tidak bisa saling menunggu
  jawaban).
- Team of teams kedalaman 1: nested run tidak bisa memulai subteam lagi.
- Verifikasi tetap berbasis exit code perintah; isolate hanya untuk ekstraksi
  bukti, bukan eksekusi perintah.
