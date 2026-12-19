# 64 — Wiring Host Token-Efficiency (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Menutup item 1–4 checklist QA host-level docs/42 §3: modul GAP-1/1b/3/4 yang
sebelumnya hanya library `agent_core` kini tersambung ke runtime melalui config
`agent.*` — semua **default off**, additive, fail-closed, tanpa mengubah
perilaku turn yang ada.

## 1. Knob config → modul

| Knob (`agent.`) | Modul (agent_core) | Efek | Default |
|---|---|---|---|
| `stabilize_prefix` | `prefix_stability.dart` | Menata bagian awal request agar stabil antar-turn → prompt-cache provider lebih mungkin hit | off |
| `tool_result_cache` | `tool_result_cache.dart` | Hasil call identik dari tool di allowlist disajikan dari LRU+TTL; hasil error tidak pernah di-cache | off |
| `tool_result_cache_allowlist` | (list nama tool) | Fail-closed: daftar kosong = tidak ada hasil yang tersaji dari cache walau flag aktif | `[]` |
| `adaptive_effort` | `adaptive_effort.dart` | Effort reasoning per turn dipilih deterministik dari kompleksitas + riwayat stres; tanpa keputusan tidak ada wire reasoning dikirim | off |
| `cache_accounting` | `cache_accounting.dart` | Ledger cacheRead/cacheWrite per model; murni observability | off |

## 2. Titik wiring

- `TikoConfig` (tiko_config.dart): 5 field baru + parser `agent:` section.
- `TikoRuntime.chatWithStatus`: `defaultConfig` meneruskan
  `stabilizePrefix`/`toolResultCache`/`adaptiveEffort`; `AgentLoop` menerima
  `cacheAccountant` (ledger per-runtime `_cacheAccountant`) dan
  `toolResultCacheAllowlist` (closure `contains` atas daftar config).
- `agentMonitorStatus()`: key baru `token_efficiency` (status kelima knob +
  snapshot `cache_accountant.snapshot()` saat cache_accounting aktif) —
  tampil di `/v1/status` bersama `agent_monitor`.
- `AgentConfigApi.whitelist`: kelima path dapat di-patch via
  `PATCH /v1/config/agent` (model `restart_required` yang sudah ada).

## 3. Yang tetap menjadi tugas host (belum selesai, jujur)

- **Pengukuran staging** (item 5–7 checklist docs/42 §3): baseline
  `tiko token-baseline`, aktifkan satu knob per kali, bandingkan token
  reasoning per 100 turn dan hit-rate cache; angka belum ada.
- UI usage (GUI) belum menampilkan hit-rate cache; saat ini hanya
  `agentMonitorStatus()`.
- `CascadeRouter` (GAP-2) belum di-wiring ke host — butuh keputusan susunan
  model murah/verifier/mahal per operator; menyusul.
- Test baru: `packages/tiko_runtime/test/token_efficiency_host_wiring_test.dart`
  (config default off, opt-in + allowlist, whitelist API). Verifikasi penuh
  `dart analyze`/`dart test` dijalankan CI.
