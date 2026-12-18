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
| docs/80 | Vision runtime ter-verifikasi e2e (A.4 + 5 provider), attachment desktop dialog native, asset host internal (`POST/GET /v1/assets`), status TTS daemon + checklist app review Meta/TikTok | Implemented (app review = proses eksternal, docs/80 §5) |

## 2. Batasan jujur yang masih terbuka (dari docs/61)

- ~~TTS daemon, attachment desktop, dan vision~~ — tertutup docs/80: vision
  ter-verifikasi e2e (A.4 + 5 provider, docs/80 §1), TTS daemon endpoint
  berfungsi end-to-end (GUI sengaja `flutter_tts`, docs/80 §2), attachment
  desktop kini dialog native OS tanpa dependency baru (docs/80 §3).
- QA perangkat nyata (desktop/Android) belum diverifikasi ulang.

## 3. Knob optimasi default-off yang menunggu wiring/evaluasi host

Checklist docs/42 §3 — semua modul sudah ada di `agent_core` + test, tetapi
belum diaktifkan/diukur di host runtime. Urutan kerja yang disarankan: ukur
baseline dulu, aktifkan satu knob per kali di staging, bandingkan, baru putuskan
default.

- [x] Sambungkan `CacheAccountant` dari host runtime (docs/64: config `agent.cache_accounting` default off + snapshot hit-rate di `agentMonitorStatus()`) — tampilan hit-rate kini lewat lampiran `cache_accounting` di `GET /v1/insights` + `/insights` TUI (docs/78).
- [x] Wiring `CascadeRouter` ke host (docs/66: command `tiko cascade`, default off, fail-closed config / fail-open router) — pengukuran hemat biaya mingguan di staging belum dijalankan.
- [x] Jalur `toolResultCache` dengan allowlist read-only (docs/64: config `agent.tool_result_cache` + `agent.tool_result_cache_allowlist`, fail-closed) — kini cache **persisten lintas turn** via injeksi instance host ke AgentLoop dan `stats()` terbaca di insights/monitor (docs/78); aktivasi + pantau `stats()` di staging belum.
- [x] Jalur `adaptiveEffort` (docs/64: config `agent.adaptive_effort`) — perbandingan token reasoning per 100 turn di staging belum.
- [x] Eval keamanan content-plane sebagai gate (docs/65: `tiko eval suite --security`, gate 100% deterministik) — tool-plane deterministik (docs/65 §2) dan tool-plane via agent loop penuh (docs/72: 7 kasus deny/allow, gate gabungan 3 plane) selesai.
- [x] Routing lanjutan gaya Portkey (docs/67: `routing.weighted_loadbalance`, `routing.rules`, `agent.retry_status_codes` — semua default off) — pengukuran distribusi trafik & dampak retry di staging belum.
- [x] Semantic cache jawaban + guardrail jalur cascade (docs/68: `cascade.answer_cache` — dormant tanpa `memory.embed`; `cascade.guardrails` — PromptGuard input/output) — pengukuran hit-rate & latensi di staging belum; agent loop sengaja tidak di-cache.
- [ ] Jalankan subset LongMemEval via `runLongMemEval`; catat angka di docs/24 (GAP-6). *(Kemajuan docs/95: kedua mode `eval memory` hidup — bug dispatch yang mematikan `--fixture` diperbaiki, `--seed-facts` menambah reproduktibilitas, baseline harness deterministik 50% tercatat di docs/24 §5; angka mode LLM/memori produksi diisi operator di host.)*
- [ ] Bangun dataset distilasi pertama dari trajectory produksi (`distillTrajectories`, GAP-7). *(Kemajuan docs/94: tooling lengkap — `tiko eval distill --dir` + gerbang `--min-pairs` fail-closed + split train/val deterministik + `--validate`; dataset nyatanya sendiri dijalankan di host mengikuti runbook docs/94 §2 karena trajectory produksi tidak pernah ada di sandbox.)*
- [ ] Baseline token: `tiko token-baseline` + `tiko bench` pada beban kerja representatif (docs/25 §R1). *(Kemajuan docs/89 §5: `tiko token-baseline` dijalankan deterministik — 175 tools ≈ 23.865 token, rata-rata 136/tool; `tiko bench` end-to-end butuh provider LLM aktif, belum dijalankan.)*

## 4. Langkah berikutnya yang diusulkan (riset eksternal)

- Eval keamanan adversarial bergaya Agent Security Bench (ICLR 2025,
  arXiv 2504.19793 ToolHijacker) — content + tool-plane deterministik
  **selesai** (docs/65: section `security`, gate 100%); eval tool-plane
  lewat agent loop penuh **selesai** (docs/72) dan jalur `McpEvalHarness`
  **selesai** (docs/91: sub-section `mcp_plane` — poisoning/rug-pull/audit/
  harness via server skrip in-memory, gate tiga plane); yang tersisa hanya
  eksekusi via provider LLM nyata di staging host (docs/63 §3).
- Validasi bounded autonomy / resource-exhaustion (arXiv 2611.30383)
  terhadap `agent.token_slot_cap` (docs/51) + BudgetGuard + repetition
  guard — **selesai di sisi deterministik** (docs/92: section
  `bounded_autonomy` di `tiko eval suite --bounded`, gate 100%);
  eksekusi dengan provider LLM nyata di staging tetap pekerjaan host.
- Spesifikasi MCP yang belum didukung (docs/36): **selesai untuk bagian
  OAuth** (docs/36 §5 & §3.10) — CIMD sudah didukung lebih dulu; RFC 8707
  resource indicators sudah ada; validasi `iss` RFC 9207 (mix-up defense)
  selesai; XAA (`grant_type=urn:ietf:params:oauth:grant-type:id-jag`)
  didukung untuk leg-2 (leg-1 IdP↔aggregator berada di luar Tiko, jelas
  didokumentasikan).
- Memori: A-Mem (arXiv 2502.12110) self-organizing notes **implemented**
  (`agent.memory_amem` default off, tool `memory_amem`, docs/70 —
  empat mekanisme inti paper dengan scoring deterministik, batasan
  tanpa embedding dijelaskan jujur §3 docs/70); audit terhadap survey
  arXiv 2512.13564 selesai (docs/70 §3); konsolidasi gaya Mem0 tetap
  sebagai provider cloud (`agent_memory`) — kini ditambah provider
  **Chroma self-hosted** (REST v2, fail-closed) dan Mem0 OSS tanpa auth
  (docs/93); sisa Qdrant kini juga **implemented** (docs/96: kind `qdrant`
  dengan embedder wajib `memory.embed`, fail-closed) — prioritas #6 docs/90
  tuntas. Retrieval
  multi-hop kini
  **ter-wiring** (docs/79: tool opt-in `memory_multihop`, EntityGraph
  HippoRAG deterministik di atas fakta aktif); runbook LongMemEval lengkap
  (docs/95 — kedua mode `eval memory` hidup, `--seed-facts`, fixture demo,
  baseline harness 50% tercatat docs/24 §5); sisa: angka mode LLM/memori
  produksi di host.
- Workflow memory dari trajectory sukses (arXiv 2409.07429) sebagai
  ekstensi `tiko skills distill` — **sudah implemented** sejak docs/32
  (`packages/agent_core/lib/src/skill_distill.dart`, CLI `tiko skills
  distill`); yang masih terbuka hanya eksekusi dataset distilasi pertama
  di host (runbook docs/94 §2 — tooling bangun/gerbang/split/validate
  sudah lengkap dan tervalidasi golden test).

## 5. Cara mengukur sebelum/sesudah perbaikan

- Jumlah dokumen bentrok nomor: `ls docs/*.md | sed 's|docs/||;s|-.*||' | sort | uniq -d` → harus kosong.
- Referensi dokumen mati: grep nama file lama setelah rename → harus 0.
- Kelengkapan index: setiap file `docs/NN-*.md` muncul di 00-INDEX.
- Utang TODO di kode sumber: `grep -rn "TODO\|FIXME\|HACK" --include='*.dart' packages apps`
  → audit 2026-12 menemukan 0 marker di kode sumber (7 kemunculan adalah
  fixture data test tool grep, bukan utang teknis).
- Verifikasi wajib sebelum commit: lihat AGENTS.md §Perintah Verifikasi
  (analyze, test per paket, `python3 scripts/audit_empty_catch.py .`).

## 6. Penutupan backlog docs/122–125 (2026-12-18)

- [x] Provider keyless pelengkap, ringkasan rekursif/cache semantik, spotlighting
  + output rail, plan-execute-verify-replan + self-refine, retry cap/full jitter,
  korpus retrieval/tool-use dan skor gabungan — source-level implemented dengan
  test deterministik; rincian di docs/125.
- [ ] Validasi host yang masih terbuka: perangkat nyata/Flutter, metrik staging,
  LongMemEval dan distilasi produksi, `tiko bench` dengan LLM nyata, eval
  adversarial/bounded autonomy dengan provider nyata, serta attestasi SLSA
  desktop di CI. Item ini tidak diklaim selesai dari sandbox.
