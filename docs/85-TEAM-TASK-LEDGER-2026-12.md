# docs/85 — Buku Besar Tim (Task/Progress Ledger ala Magentic-One) + Peta Rekomendasi Riset

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


**Tanggal:** Desember 2026
**Status:** diimplementasikan (PR draft), **default off** (`agent.team_ledger`) — tanpa knob, perilaku runtime orkestra 100% identik dengan sebelumnya.

---

## 1. Ringkasan

Riset referensi proyek GitHub (Desember 2026, 56+ proyek) menghasilkan 5 rekomendasi prioritas untuk Tiko-Agent. Status auditnya:

| # | Rekomendasi (referensi) | Status | Bukti |
|---|---|---|---|
| 1 | Vision runtime + browser/computer-use (Skyvern, browser-use) | **Sudah terimplementasi** PR lain | docs/80 (vision e2e test, asset host, attachment desktop native) |
| 2 | Memori temporal ala Mem0/Graphiti (fakta punya window validitas, tidak dihapus tapi di-invalidate) | **Sudah terimplementasi** PR lain | `Fact.validFrom/validUntil` bi-temporal (F25, ala Zep/Graphiti arXiv 2501.13956) + retrieval multi-hop HippoRAG (docs/79) |
| 3 | Task/progress ledger orkestra (Magentic-One, arXiv:2407.01478) | **Diimplementasikan di PR ini** | §2 |
| 4 | Eval config-driven ala promptfoo (spec deklaratif + CI gate) | **Sudah terimplementasi** PR lain | `EvalTaskSpec` JSONL (id/prompt/expect_contains/expect_not_contains/min_tool_calls) + harness `runEvalGate` + CLI `tiko eval*` + gerbang CI `scripts/eval_gate.sh` vs baseline `eval/baseline.json` |
| 5 | Tracing OTel GenAI ala Langfuse/Phoenix | **Sudah terimplementasi** PR lain | Span `invoke_agent`/`execute_tool` + atribut `gen_ai.*` (opt-in OTLP, docs/27) |

Dokumen ini menutup satu-satunya gap: buku besar tim.

## 2. Buku besar tim (`TeamLedger`, docs/85)

### 2.1 Model mental

Magentic-One menjaga dua buku besar yang di-update tiap langkah: *task ledger* (fakta yang sudah terverifikasi) dan *progress ledger* (apa yang selesai/gagal/belum). Versi Tiko sengaja **deterministik tanpa LLM** (jujur, murah, tidak bisa halusinasi):

- **Fakta**: output node sukses di-snippet (200 char, newline dilipat) sebagai `<nodeId>: <snippet>` — maks 20 fakta, terbaru menang.
- **Kegagalan**: `<nodeId>: <error>` — maks 10, terbaru menang.
- **Completed**: set id node selesai (sukses/gagal).

### 2.2 Wiring penuh

| Titik | Perilaku |
|---|---|
| `BotTeamRunner(enableLedger: true)` | Ledger dibuat per run; node hasilnya tercatat (sukses, gagal/throw, turn `success=false`, maupun sintesis nested run subteam) |
| Prompt node | Blok `--- BUKU BESAR TIM (progres run ini) ---` disuntikkan **setelah** pesan mailbox (docs/58), **sebelum** instruksi node — anggota tim punya konteks progres yang sama tanpa membaca seluruh blackboard |
| Prompt re-plan (docs/58) | Blok yang sama ditambahkan setelah section Tugas GAGAL |
| Event | `team.ledger_updated` (facts/failures/completed) tiap kali ledger berubah — aman untuk swarm board (tipe tak dikenal diabaikan `_feedSwarm`) |
| Hasil run | `BotTeamRunResult.ledgerStats` (+ `ledger_stats` di toJson bila non-empty) |
| Config | `agent.team_ledger: true` (default false, fail-closed); profil autopilot (docs/60 §3 "orkestra tim penuh") ikut menyalakannya |
| Nested run | Subteam mewarisi knob — punya ledger sendiri, terikat run nested |

### 2.3 Batasan jujur

> **Update 2026-12 (docs/87):** tiga item pertama di bawah kini implemented
> sebagai opt-in — persistensi lintas-run (`agent.team_ledger_persist`),
> kurasi buku besar via LLM sebelum re-plan (`agent.team_ledger_curate`,
> bentuk parsial dari ledger-updater ala Magentic-One), dan kandidat
> auto-tune (`autotune.team_ledger`). Item tetap: tidak lintas level nested.

- Ledger **tidak lintas run** ~~(tidak persisten antar-run — memori proyek lintas-run tetap backlog docs/58)~~ dan tidak lintas level nested (nested run punya ledger terpisah) — lintas-run kini opt-in via `agent.team_ledger_persist` (docs/87 §1).
- ~~Tidak ada "ledger updater agent" LLM seperti Magentic-One asli~~ — pencatatan tetap deterministik dari hasil node, tetapi kurasi blok via LLM sebelum re-plan kini opt-in (docs/87 §2); updater per-node penuh sengaja tidak (biaya token).
- ~~Buku besar tidak masuk kandidat auto-tune (docs/59)~~ — kini kandidat `team_ledger` (docs/87 §3) dengan sub-whitelist operator.
- Prompt injection dari konten node tetap mengikuti perlindungan sesi tainted yang ada (buku besar hanyalah konteks prompt, bukan sumber izin).

## 3. Test

- `packages/tiko_runtime/test/bot_team_ledger_test.dart` (7 test): default off (prompt bersih + tanpa `ledger_stats`); fakta node sukses disuntik ke node hilir + event `team.ledger_updated` + stats; kegagalan masuk buku besar + prompt re-plan; sintesis subteam tercatat; unit cap fakta/kegagalan (terbaru menang); snippet 200 char + output kosong tidak jadi fakta; ledger kosong → render kosong.

## 4. Referensi

- Magentic-One: arXiv:2407.01478 (task ledger + progress ledger)
- Zep/Graphiti bi-temporal: arXiv:2501.13956 (sudah diadopsi F25)
- HippoRAG multi-hop retrieval (docs/79)
- promptfoo-style config-driven eval → paritas dengan `EvalTaskSpec` JSONL + `scripts/eval_gate.sh`
