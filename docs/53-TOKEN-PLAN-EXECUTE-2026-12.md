# 53 — Token-Efficiency Batch C: Plan-Then-Execute In-Loop (Desember 2026)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


## Latar belakang

Gap **G3**: pada turn multi-tool, model sering bereksplorasi buta — memanggil
tool berulang sebelum tahu arah. Riset plan-execute (ReWOO, arXiv:2305.18323)
menunjukkan memisahkan perencanaan dari eksekusi menghemat token secara
signifikan karena hasil observasi tidak perlu masuk ulang ke planner.
Tiko sudah punya `/plan-execute <tujuan>` (docs/26 §3, turn-per-langkah,
dipicu perintah user) — tetapi tidak ada mode otomatis di dalam loop ReAct.

## Desain

Prinsip: **opt-in (default off), fail-open, hanya turn berbutuh tool**.

### `AgentConfig.planThenExecute` (agent_core)

- `agent.plan_then_execute` (default `false`) — bila true, AgentLoop
  menjalankan **satu panggilan planner murah** sebelum loop ReAct dimulai:
  - Hanya untuk `route.needTools == true` (chat biasa tanpa overhead).
  - Planner memakai `synthLlm` (LLM auxiliary murah) bila tersedia, selain
    itu LLM aktif turn.
  - Output rencana bernomor (maks `plan_then_execute_max_steps`, clamp
    1..12, default 5) disuntik sebagai **satu pesan system scaffold**:
    `[RENCANA] draf langkah awal (boleh disesuaikan saat eksekusi; ...)`.
  - Loop ReAct berjalan normal — model bebas menyimpang dari rencana;
    scaffold mengurangi eksplorasi, bukan memaksanya.
- **Fail-open**: planner gagal/timeout/hasil kosong → turn berjalan tanpa
  rencana; tidak pernah menggagalkan turn.
- Observability: `AgentLoop.lastPlan` (null bila off/gagal).

### Pembeda dengan `/plan-execute` (docs/26)

| | `/plan-execute` (R1) | plan-then-execute (Batch C) |
|---|---|---|
| Pemicu | perintah user | otomatis per turn ber-tool |
| Eksekusi | satu turn chat per langkah | loop ReAct normal dengan scaffold |
| Gate | turn-per-langkah, kebijakan penuh | tak berubah (tool tetap lewat gate) |
| Default | off | off |

### Konfigurasi

```yaml
agent:
  plan_then_execute: true
  plan_then_execute_max_steps: 5   # clamp 1..12
```

Biaya: satu panggilan LLM kecil (planner, maxTokens 400) per turn ber-tool.
Hemat: mengurangi iterasi tool buta pada tugas multi-langkah — bersifat
heuristik; matikan untuk beban kerja satu-panggilan.

## Test

`packages/agent_core/test/agent_loop_plan_execute_test.dart`:
off (default) tanpa panggilan planner; on → scaffold `[RENCANA]` masuk dan
turn tetap berhasil; planner mati → fail-open tanpa rencana.
