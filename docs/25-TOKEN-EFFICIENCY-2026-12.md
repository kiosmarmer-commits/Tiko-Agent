# Token Efficiency — R1–R6 (Desember 2026)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Implementasi rekomendasi riset paper penghematan token untuk AI agent (lihat
ringkasan paper di akhir dokumen). Semua perubahan bersifat **additive,
tanpa dependency baru, dan fail-closed** — knob baru default **off/0** sehingga
perilaku bawaan tidak berubah.

## Status implementasi

| Rekomendasi | Status | Lokasi | Default |
|---|---|---|---|
| R1 — baseline token skema tool | Implemented | `packages/agent_core/lib/src/token_baseline.dart`, CLI `tiko token-baseline` | on (perintah manual) |
| R2 — deferred tool loading sisi MCP | Implemented | `packages/agent_tools/lib/src/mcp/agent_server.dart` (`tools/list` pagination + filter `category`) | off (tanpa params = list penuh) |
| R2 — deferred tool loading internal | Sudah ada sebelumnya | `tool_search.dart` (subset relevan + meta-tool `tool_search`) | on |
| R3 — cache-aware `clear_at_least` | Implemented | `Compactor.clearAtLeastTokens` | 0 (off) |
| R4 — knob compactor: `exclude_tools` + thrashing guard | Implemented | `Compactor.excludeTools`, `Compactor.maxCompactionsPerWindow`/`thrashWindow` | off |
| R5 — scaffolding kompresi aktif | Implemented | `Compactor.nudgeAfterToolCalls` + wiring `agent_loop.dart` | 0 (off) |
| R6 — post-compact recovery | Implemented | `Compactor.recoveredPathLimit` (path di-re-inject ke ringkasan) | on (≤5 path, additive ke summary) |

## Detail

### R1 — Pengukuran baseline
`ToolTokenBaseline.measure(specs)` menghitung estimasi token payload
`tools/list` (name + description + inputSchema, konvensi chars ~/ 4 yang sama
dengan Compactor dan context_breakdown). CLI:

```
tiko token-baseline [--top N]
```

Output: jumlah tool, total token, rata-rata, dan N tool terboros (kandidat
perapian schema). JSON tersedia via flag global. Angka ini estimasi untuk
observability/eval — bukan tokenizer eksak dan bukan otoritas gate.

### R2 — Pagination + kategori `tools/list` (MCP)
`tools/list` kembali mendukung parameter opsional tanpa mengubah perilaku
default (tanpa params = list penuh, kompatibel klien lama):

- `limit` (1–1000) → respons menyertakan `nextCursor` bila masih ada sisa.
- `cursor` → opaque (base64 `v1:<offset>`); tidak valid → JSON-RPC
  `-32602` (fail-closed).
- `category` → hanya tool dengan kategori persis sama; field `category`
  opsional ikut terbawa pada setiap entri tool.

### R3 — `clear_at_least` (ekonomi prompt cache)
Kompaksi yang penghematannya di bawah `clearAtLeastTokens` dilewati (event
`skipped`, method `clear_at_least`). Kompaksi marginal menulis ulang prefix
prompt dan memutus provider prompt cache — penghematan kecil sering rugi.

### R4 — Knob compactor
- `excludeTools`: nama tool yang hasilnya **tidak pernah** di-prune
  (retensi by content-type ala TRC — konten tool keputusan selalu panas).
- Thrashing guard: `maxCompactionsPerWindow` (0 = off) membatasi kompresi
  otomatis per `thrashWindow` (default 5 menit); melebihi → `skipped`, method
  `thrashing_guard`. `/compact` manual tidak dibatasi.

### R5 — Nudge kompresi aktif
`nudgeAfterToolCalls` (0 = off): setiap melewati kelipatan N tool call per
turn, agent loop menyuntik satu pesan sistem pengingat (catat fakta/path,
jaga konteks ramping). Sekali per jendela; counter per-turn di-reset otomatis.

### R6 — Post-compact recovery
Setelah kompresi, path file/dir unik dari pesan yang dibuang diekstrak
deterministik (terbaru dulu, maks `recoveredPathLimit` = 5) dan di-re-inject
ke akhir ringkasan (`File/path terakhir yang disentuh (dipulihkan otomatis):
…`). Tercatat di `CompactionStats.recoveredPaths`.

## Ringkasan paper pendukung

- **ACON** (arXiv 2510.00615): −26–54% peak token sambil menaikkan task success.
- **Beyond Token Savings** (arXiv 2609.32961): evaluasi kompresi harus lewat
  efek eksekusi agent; retensi by content-type (TRC) > by recency murni.
- **Active Context Compression** (arXiv 2601.07190): scaffolding eksplisit
  ("kompres tiap 10–15 tool call") → 22,7% hemat; tugas eksplorasi 18–57%.
- **MemGPT** (arXiv 2310.08560), **A-Mem** (arXiv 2502.12110), **MemoryOS**
  (EMNLP 2025): memori ber-tier ala OS + note terstruktur; FIFO murah
  (sedikit LLM call) tetap kompetitif.
- **LLMLingua-2** (arXiv 2403.12968): kompresor kecil 3–6x @<150ms CPU
  (backlog — butuh dependency baru).
- **Lifecycle/production patterns** (Preprints.org 202512.0182): protokol
  evaluasi utuh (success + peak/total token + latency + cache + recoverability);
  re-inject checklist ala Focus Chain.

## Test

- `packages/agent_core/test/token_baseline_test.dart`
- `packages/agent_core/test/compactor_token_knobs_test.dart`
- `packages/agent_tools/test/mcp_tools_list_pagination_test.dart`
