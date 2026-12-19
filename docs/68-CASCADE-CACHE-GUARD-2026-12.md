# 68 — Semantic Cache & Guardrail Jalur Cascade (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Lanjutan docs/67 (analisis [portkey-ai/gateway](https://github.com/portkey-ai/gateway)):
dua fitur gateway yang tersisa diwujudkan di jalur Q&A sederhana host
(`tiko cascade`, docs/66). Semua default off — tanpa config, perilaku
identik. **Batas jujur**: agent loop sengaja tidak disentuh — jawaban
ber-tool tidak boleh dilayani dari cache.

## 1. Semantic cache jawaban (`cascade.answer_cache`)

Parity Portkey `cache.mode: semantic`. Modul baru `LlmResponseCache`
(agent_core) + wiring host:

```yaml
cascade:
  enabled: true
  cheap: haiku
  answer_cache: true                # default false
  answer_cache_threshold: 0.95      # cosine 0..1 (default 0.95)
  answer_cache_ttl_minutes: 60      # 0 = tanpa TTL
```

- Sebelum memanggil provider murah, prompt di-embed dan dicari entri
  ter-mirip; cosine >= threshold → jawaban cache disajikan
  (`CascadeOutcome.attempts: 0`, `providerChain: ['cache']`).
- Jawaban non-kosong disimpan setelah guardrail output.
- **Dorman tanpa embedder**: cache hanya aktif bila `memory.embed`
  terkonfigurasi; tanpa itu lookup selalu miss dengan alasan `no_embedder`
  (fail-open, cascade tetap menjawab) — status menandai
  `dormant_no_embedder: true`.
- Fail-open menyeluruh: embedding gagal/vektor kosong/prompt terlalu
  pendek → miss/skip; cache tidak pernah menggagalkan jalur.
- Eviksi FIFO di `max_entries` (default 128); TTL via clock yang dapat
  disuntik (test deterministik).
- Observability: `agentMonitorStatus()` key `cascade.answer_cache`
  (entries/hits/misses/stores/evictions — bebas-konten) + event
  `cascade.cache_hit`.

## 2. Guardrail jalur cascade (`cascade.guardrails`)

Parity pipeline before/after hooks Portkey, memakai guard yang sudah ada
(PromptGuard, `agent_security`) — tanpa guard baru:

```yaml
cascade:
  enabled: true
  cheap: haiku
  guardrails: true    # default false
```

- **Input**: `PromptGuard.inspectInput` — block (mis. injection PI-001)
  → `StateError` jelas (CLI exit 2), tidak ada panggilan provider;
  sanitize → teks dibersihkan dipakai.
- **Output**: `PromptGuard.inspectOutput` pada jawaban — kebocoran
  secret/PII di-sanitize sebelum keluar proses.
- Guard gagal (exception) → teks asli diteruskan (best-effort, jalur
  tidak pernah mati karena guard); kecuali keputusan block, yang tetap
  fail-closed.
- Observability: `cascade.guardrails` {enabled, blocked, sanitized}.

## 3. Batasan jujur

- Cache in-memory per proses (tidak persisten, tidak lintas restart) —
  backend file/Redis menunggu kebutuhan nyata.
- Cache hanya untuk jalur cascade; agent loop & chat utama tidak
  di-cache (keputusan sadar: konteks ber-tool tidak cache-able).
- Guardrail pipeline konfiguratif gaya gateway (plugin vendor eksternal)
  tidak dibangun — agent-plane Tiko sudah lebih dalam; knob ini hanya
  membuka guard yang sudah teruji di jalur baru.

## 4. Test

- `agent_core/test/llm_response_cache_test.dart` — hit/miss threshold,
  TTL, eviksi FIFO, no_embedder, embedding throw (fail-open), too_short,
  cosine guard, disabled.
- `tiko_runtime/test/cascade_cache_guard_test.dart` — block injection
  (StateError + counter status), prompt biasa lolos, cache dorman tanpa
  embedder, default off, whitelist config API.
