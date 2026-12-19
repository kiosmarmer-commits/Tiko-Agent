# 78 — Observability Optimasi + Halaman GUI Lessons (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Menutup sebagian item terbuka di docs/63 §3 dan follow-up docs/77 §7:
modul optimasi yang sudah dibangun kini **terbaca angkanya** dari
CLI/REST/GUI, dan halaman GUI Lessons melengkapi paritas TUI/REST.

## 1. Cache hasil tool persisten (GAP-4, docs/42)

Sebelumnya `ToolResultCache` dibuat **per-turn** di dalam `AgentLoop`
(`agent_core/lib/src/agent_loop.dart`), sehingga stats() tidak bisa
dipantau host dan cache tidak pernah lintas turn.

- **agent_core (additive)**: `AgentLoop` menerima param opsional
  `toolCacheInstance` (default null → perilaku lama: instance per-turn
  bila `config.toolResultCache`). Gate aktivasi caching kini
  `_toolResultCache != null` — instance host yang disuntikkan ikut
  mengaktifkan caching, dan **allowlist tetap gerbang tunggal** apa yang
  boleh di-cache (fail-closed: tanpa allowlist tidak ada yang disaji).
- **tiko_runtime**: runtime memegang instance persisten bila knob
  `agent.tool_result_cache` aktif dan menyuntikkannya ke AgentLoop utama.
  Hasilnya cache read-only lintas turn (TTL tetap 10 menit, LRU 64).

## 2. Lampiran observability di `GET /v1/insights` & `/insights` TUI

`usageInsights()` kini menyertakan dua section tambahan:

```json
{
  "cache_accounting": {"enabled": true, "aggregate_hit_rate": 0.4234, "by_model": {...}},
  "tool_cache": {"entries": 2, "hits": 5, "misses": 7}
}
```

- Knob off → `{"enabled": false}` (fail-closed, field tetap ada agar
  klien lama/baru tidak perlu membedakan bentuk).
- `agentMonitorStatus()['token_efficiency']` kini juga membawa
  `tool_cache` (stats nyata, bukan hanya konfigurasi).
- TUI `/insights`: `formatInsightsLines` menampilkan baris
  `cache prompt: hit-rate …%` dan `cache tool: hits=… misses=… entries=…`
  bila section-nya aktif.

Ini menutup docs/63 §3 item "tampilan hit-rate di usage GUI belum"
untuk TUI/REST. Koreksi (docs/79): klaim awal bahwa InsightsCard GUI
ikut menampilkan angka **terlalu optimis** — kartu GUI semula hanya
merender overview/models; perenderan baris cache di GUI ditambahkan di
docs/79.

## 3. Halaman GUI Lessons (follow-up docs/77 §7)

- `agent_api_client.listLessons()` / `distillLessons()` di atas
  `GET /v1/lessons` + `POST /v1/lessons/distill`; 501 fail-closed diangkat
  menjadi `ApiError`.
- `AgentRepository.lessons()` / `distillLessons()` (abstract + HTTP impl).
- Halaman `ui/lessons_view.dart` (`LessonsPage`): daftar lesson
  (id/kind/reinforce + insight→aksi), tombol refresh + **Distilasi ke
  skill** dengan ringkasan hasil ("N draft skill dibuat", temuan
  ditandai), state empty/error jujur. Route `AppRoute.lessons`
  (section Knowledge, paritas `/lessons` TUI).
- Aktivasi skill hasil distilasi tetap lewat halaman Skills
  (evaluate/approve) — human-in-the-loop docs/77 tidak berubah.

## 4. Test

| File | Cakupan |
|---|---|
| `packages/agent_core/test/tool_cache_injection_test.dart` | identitas instance, perilaku lama, cache lintas turn (hit/miss/entries), fail-closed tanpa allowlist |
| `packages/tiko_runtime/test/gui_parity_api_test.dart` | section observability knob off/on + monitor status |
| `apps/tiko/test/tiko_cli_test.dart` | formatter lampiran cache on/off |
| `apps/agent_flutter/test/lessons_repository_test.dart` | fake agentd: 200/400/501 lessons + distill |
| `apps/agent_flutter/test/lessons_view_test.dart` | widget: list, empty, distill, error |

## 5. Yang tetap terbuka (jujur)

- Pengukuran staging (baseline token, LongMemEval, dataset distilasi
  GAP-7, hit-rate nyata) butuh beban kerja representatif — bukan pekerjaan
  kode; lihat docs/63 §3.
- Vision runtime, TTS daemon, attachment desktop (docs/61 §44, docs/63 §2).
- App review Meta/TikTok dan asset-hosting internal (docs/69 §2–3).
