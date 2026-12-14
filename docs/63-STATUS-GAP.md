# 63 — Halaman Status Gap Konsolidasi (2026-12)

Satu rujukan tunggal sebelum memulai pekerjaan perbaikan: menggabungkan status
wiring (docs/45, 56, 61), knob optimasi default-off yang menunggu wiring/evaluasi
host (docs/42 §3), dan langkah terukur berikutnya. Aturan tetap berlaku: source
code dan test adalah bukti utama; perbarui halaman ini setiap kali item berubah.

## 1. Status wiring yang sudah tertutup

| Sumber | Cakupan | Status |
|---|---|---|
| docs/45 | 9 gap pasca-discovery model (toolChoice native, endpoint SDK models/setSession, embedder, anti negative-cache, filter/pagination, capability jujur, validasi bot.model, persistensi pin sesi, routing vision) | Implemented |
| docs/56 | Katalog forged tool persisten, `mcp_connect`/`mcp_disconnect` runtime, dependency skill opt-in, gerbang kontrak PR #340 (`_knownUnwired` kosong) | Implemented |
| docs/61 | Plan gate permukaan user (CLI + GUI), status otonomi read-only, feed Events instan WS, kartu laporan otonom | Implemented |

## 2. Batasan jujur yang masih terbuka (dari docs/61)

- TTS daemon, attachment desktop, dan vision tidak diubah di fase tersebut.
- QA perangkat nyata (desktop/Android) belum diverifikasi ulang.

## 3. Knob optimasi default-off yang menunggu wiring/evaluasi host

Checklist docs/42 §3 — semua modul sudah ada di `agent_core` + test, tetapi
belum diaktifkan/diukur di host runtime. Urutan kerja yang disarankan: ukur
baseline dulu, aktifkan satu knob per kali di staging, bandingkan, baru putuskan
default.

- [x] Sambungkan `CacheAccountant` dari host runtime (docs/64: config `agent.cache_accounting` default off + snapshot hit-rate di `agentMonitorStatus()`) — tampilan hit-rate di usage GUI belum.
- [x] Wiring `CascadeRouter` ke host (docs/66: command `tiko cascade`, default off, fail-closed config / fail-open router) — pengukuran hemat biaya mingguan di staging belum dijalankan.
- [x] Jalur `toolResultCache` dengan allowlist read-only (docs/64: config `agent.tool_result_cache` + `agent.tool_result_cache_allowlist`, fail-closed) — aktivasi + pantau `stats()` di staging belum.
- [x] Jalur `adaptiveEffort` (docs/64: config `agent.adaptive_effort`) — perbandingan token reasoning per 100 turn di staging belum.
- [x] Eval keamanan content-plane sebagai gate (docs/65: `tiko eval suite --security`, gate 100% deterministik) — tool-plane deterministik sebagai section terpisah selesai (docs/65 §2); via agent loop penuh belum.
- [x] Routing lanjutan gaya Portkey (docs/67: `routing.weighted_loadbalance`, `routing.rules`, `agent.retry_status_codes` — semua default off) — pengukuran distribusi trafik & dampak retry di staging belum.
- [x] Semantic cache jawaban + guardrail jalur cascade (docs/68: `cascade.answer_cache` — dormant tanpa `memory.embed`; `cascade.guardrails` — PromptGuard input/output) — pengukuran hit-rate & latensi di staging belum; agent loop sengaja tidak di-cache.
- [ ] Jalankan subset LongMemEval via `runLongMemEval`; catat angka di docs/24 (GAP-6).
- [ ] Bangun dataset distilasi pertama dari trajectory produksi (`distillTrajectories`, GAP-7).
- [ ] Baseline token: `tiko token-baseline` + `tiko bench` pada beban kerja representatif (docs/25 §R1).

## 4. Langkah berikutnya yang diusulkan (riset eksternal)

- Eval keamanan adversarial bergaya Agent Security Bench (ICLR 2025,
  arXiv 2504.19793 ToolHijacker) — content + tool-plane deterministik
  **selesai** (docs/65: section `security`, gate 100%); eval tool-plane
  lewat agent loop penuh / `McpEvalHarness` (docs/35) masih terbuka.
- Spesifikasi MCP yang belum didukung (docs/36): CIMD, XAA, RFC 8707 resource
  indicators, validasi `iss` RFC 9207 (changelog 2025-11-25 & 2026-07-28).
- Memori: A-Mem (arXiv 2502.12110) self-organizing notes dan konsolidasi gaya
  Mem0 (arXiv 2504.19413) di atas layer memori ada; audit terhadap survey
  arXiv 2512.13564.
- Workflow memory dari trajectory sukses (arXiv 2409.07429) sebagai ekstensi
  `tiko skills distill` (docs/32).

## 5. Cara mengukur sebelum/sesudah perbaikan

- Jumlah dokumen bentrok nomor: `ls docs/*.md | sed 's|docs/||;s|-.*||' | sort | uniq -d` → harus kosong.
- Referensi dokumen mati: grep nama file lama setelah rename → harus 0.
- Kelengkapan index: setiap file `docs/NN-*.md` muncul di 00-INDEX.
- Utang TODO di kode sumber: `grep -rn "TODO\|FIXME\|HACK" --include='*.dart' packages apps`
  → audit 2026-12 menemukan 0 marker di kode sumber (7 kemunculan adalah
  fixture data test tool grep, bukan utang teknis).
- Verifikasi wajib sebelum commit: lihat AGENTS.md §Perintah Verifikasi
  (analyze, test per paket, `python3 scripts/audit_empty_catch.py .`).
