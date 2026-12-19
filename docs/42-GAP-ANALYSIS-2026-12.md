# 42 — Gap Analysis & Implementasi Optimasi Token Agentic AI (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Analisis gap Tiko-Agent vs praktik/riset agentic AI terbaru, kini **semua item
diimplementasikan** di paket `agent_core` dengan pola yang sama seperti docs/25:
**additive, default-off, fail-closed/open sesuai risiko, tanpa mengubah perilaku
turn yang ada**.

## 1. Ringkasan gap -> implementasi

| # | Gap | Referensi | Implementasi | Wiring | Default |
|---|-----|-----------|--------------|--------|---------|
| GAP-1 P1 | Akuntansi prompt-cache provider-side | LangChain deep agents prompt caching; Spheron KV cache | `cache_accounting.dart`; `TokenUsage.cacheRead/cacheWrite`; `Metrics.tokensCacheRead/Write`; `BudgetGuard.cacheReadTokens`; `estimateCostUsd(cacheReadTokens, cacheWriteTokens)` | `AgentLoop.cacheAccountant` (record dari usage asli di _observeUsage) | off (null) |
| GAP-1b P1 | Stabilitas prefix untuk prompt cache | sama | `prefix_stability.dart` | `AgentConfig.stabilizePrefix` di _requestLlm | off |
| GAP-2 P1 | Router cascade biaya-kualitas | arXiv 2410.10347, 2603.04445, 2606.27457 | `cascade_router.dart` (murah -> verifier -> eskalasi, fail-open) | mandiri; host yang menyusun cascade | off |
| GAP-3 P2 | Thinking budget adaptif per turn | arXiv 2604.05164, 2510.27042, 2608.26442 | `adaptive_effort.dart` | `AgentConfig.adaptiveEffort`; dipakai _withReasoningEffort + observeTurn di akhir handle() | off |
| GAP-4 P2 | Semantic/exact cache hasil tool read-only | Firecrawl prompt caching; MLQ context engineering | `tool_result_cache.dart` (LRU+TTL, FNV-1a kanonik, error tak pernah di-cache) | `AgentConfig.toolResultCache` + `toolResultCacheAllowlist` membungkus ParallelToolRunner | off (fail-closed) |
| GAP-5 P2 | Cap token per-subagent + kompaksi hasil | AgoraDigest multi-agent token burn | `subagent_budget.dart` | `TeamOrchestrator.subagentBudget` (skip node fail-closed; kompaksi jujur sebelum blackboard) | off (null) |
| GAP-6 P3 | Benchmark memori publik | LongMemEval-V2 arXiv 2605.12493; Mem0 State of Agent Memory 2026 | `longmemeval_bench.dart` (retrieval -> jawaban -> pencocokan dinormalisasi) | eval_harness host | on-demand |
| GAP-7 P3 | Distilasi trajectory -> model kecil | SOD 2605.07725; Harness-Aware 2610.02858; Muted 2611.28445 | `harness_distill.dart` (filter sukses, dedup, JSONL ber-metadata harness) | input dari TrajectoryLogger host | on-demand |
| GAP-8 P3 | Evaluasi orkestrasi deterministik | OrchBench 2607.25656; ClawArena-Team 2606.31174 | `orch_bench_eval.dart` (coverage/urutan/duplikat) | input rencana [cap:...] | on-demand |

## 2. Keputusan desain

- **Cache token dianggap bagian prompt** (konvensi OpenAI). Adapter provider
  yang menerima angka cache terpisah (Anthropic) menambahkannya ke prompt lalu
  mengisi `cacheRead`/`cacheWrite` — estimator memakai faktor
  `cacheReadFactor` (default 0.1) dan `cacheWriteFactor` (default 1.25),
  override per entri rate card bila provider berbeda.
- **Adaptive effort** tidak pernah mengarang wire reasoning bila keputusan
  `null` (kompleksitas sedang tanpa riwayat masalah): unset tetap unset,
  prompt cache dan provider tanpa reasoning tidak tersentuh.
- **Tool result cache fail-closed**: tanpa allowlist tidak ada hasil yang
  disajikan dari cache; hasil error tidak pernah di-cache; TTL + LRU membatasi
  kestalannya. Kunci kanonik (sort keys + FNV-1a) kebal urutan map.
- **Subagent budget fail-closed**: node yang melampaui cap di-skip dengan
  error eksplisit (bukan truncation senyap); kompaksi hasil selalu jujur
  menyertakan jumlah karakter yang dihilangkan.
- **Cascade fail-open**: tanpa tier mahal, jawaban murah tetap dikembalikan.
- Semua modul diekspor dari `agent_core.dart` dan diuji di
  `test/gap_analysis_42_test.dart`.

## 3. Checklist QA lanjutan (host-level, belum dicek)

- [x] Sambungkan `CacheAccountant` dari host runtime (docs/64: config `agent.cache_accounting` default off + snapshot hit-rate di `agentMonitorStatus()`) — tampilan hit-rate di usage GUI belum.
- [x] Wiring CascadeRouter ke host (docs/66: command `tiko cascade "<prompt>"`, default off `cascade.enabled`, fail-closed config / fail-open router) — pengukuran hemat biaya mingguan di staging belum dijalankan.
- [x] Jalur `toolResultCache` + allowlist read-only (docs/64: config `agent.tool_result_cache` + `agent.tool_result_cache_allowlist`, fail-closed) — aktivasi + pantau stats() di staging belum.
- [x] Jalur `adaptiveEffort` (docs/64: config `agent.adaptive_effort`) — perbandingan token reasoning per 100 turn di staging belum.
- [ ] Jalankan subset LongMemEval via `runLongMemEval`; catat angka di docs/24.
- [ ] Bangun dataset distilasi pertama dari trajectory produksi (`distillTrajectories`).

## 4. Referensi

- Prompt caching: langchain.com/blog/deep-agents-prompt-caching; spheron.network KV cache guide; firecrawl.dev/blog/prompt-caching
- Routing/cascade: arXiv 2410.10347 (RouteLLM/unified routing-cascading), 2603.04445 (survey), 2606.27457 (Cluster-Route-Escalate)
- Adaptive reasoning: arXiv 2604.05164, 2510.27042 (e1), 2608.26442
- Memori: arXiv 2605.12493 (LongMemEval-V2); mem0.ai State of AI Agent Memory 2026
- Distilasi: arXiv 2605.07725 (SOD), 2610.02858 (Harness-Aware), 2611.28445 (Muted), 2610.19439 (Progress-Aware)
- Orkestrasi: arXiv 2607.25656 (OrchBench), 2606.31174 (ClawArena-Team)
