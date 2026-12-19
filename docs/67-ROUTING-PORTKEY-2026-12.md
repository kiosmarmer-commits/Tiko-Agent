# 67 — Routing Lanjutan Gaya Portkey Gateway (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Analisis [portkey-ai/gateway](https://github.com/portkey-ai/gateway) terhadap
Tiko-Agent menunjukkan tiga celah routing yang belum ada di Tiko dan layak
diisi dengan pola repo (additive, default off, fail-open/fail-closed sesuai
konteks): **load-balancing berbobot**, **routing kondisional rule-based**,
dan **retry kode status tambahan**. Semua di sini default off — tanpa config,
perilaku runtime identik dengan sebelumnya.

## 1. Load-balancing berbobot (`routing.weighted_loadbalance`)

Parity Portkey `strategy.mode: loadbalance` + `weight`. Config:

```yaml
routing:
  weighted_loadbalance: true   # default false
providers:
  chat:
    murah:  { type: openai-compat, ..., weight: 9 }
    premium: { type: openai-compat, ..., weight: 1 }
```

- `Router` menerima `providerWeights` + `weightedSelection` (+ `Random`
  yang dapat disuntik untuk test deterministik).
- Saat aktif, pemilihan primer **tanpa pin eksplisit per-call** memilih
  provider sehat (tidak cooling, breaker selectable) secara weighted-random
  menurut `weight` (default 1, clamp 1..1000) — provider default/tier ikut
  dalam pool bobot. Bobot invalid tetap di-clamp, tidak pernah melempar.
- **Pin eksplisit selalu menang**: model per sesi (`/model`), bot, dan
  `preferredProviderId` per-call tidak tersentuh weighted selection.
- Kegagalan `tryAcquire` (half-open probe terpakai) jatuh ke seleksi skor
  lama — weighted selection tidak pernah memaksa provider tidak sehat.
- Observability: `agentMonitorStatus()` key `routing.weighted_picks`
  (jumlah pick weighted per provider id; kosong = belum pernah terpakai).
- Tanpa knob: `weight` tetap hanya menentukan urutan fallback chain
  (Hermes-parity P6, perilaku lama).

## 2. Routing kondisional rule-based (`routing.rules`)

Parity Portkey `strategy.mode: conditional`. Config:

```yaml
routing:
  rules:
    - id: cek-status
      provider: murah
      contains: ["cek status"]
    - id: panjang
      provider: premium
      min_len: 4000
      regex: "^(analisis|audit)\\b"
```

- Rule = kriteria AND (`contains` case-insensitive, `regex`, `min_len`,
  `max_len`); rule pertama yang cocok menang; rule tanpa kriteria = catch-all.
- **Fail-open dua lapis**: rule invalid dibuang saat parse dengan
  `ConfigIssue` non-fatal; regex rusak membuat rule tak pernah cocok; hasil
  match yang menunjuk provider tak dikenal ditolak host → router biasa.
- Wiring: rule dievaluasi di host hanya bila tidak ada pin sesi; hasil
  diteruskan sebagai `preferredProviderId` ke `AgentLoop.handle` — satu
  titik penyambungan, tanpa mengubah `Router`.
- Observability: `routing.conditional_rules` (jumlah rule) +
  `routing.conditional_matches` (counter pemakaian, bebas-konten).

## 3. Retry kode status tambahan (`agent.retry_status_codes`)

Parity Portkey `retry.on_status_codes`. Config:

```yaml
agent:
  retry_status_codes: [503, 529]   # default kosong = off
```

- Kode status yang tercantum (selain klasifikasi lama: overflow, 429) di-retry
  **satu kali di provider yang sama** lewat jalur backoff rate-limit yang
  sudah ada (delay 800ms + cooldown), sebelum fallback chain dijalanakan.
- Gagal lagi → fallback chain perilaku lama. Billing/auth tetap terminal.
- Whitelist `PATCH /v1/config/agent`: `agent.retry_status_codes` (tipe
  `list` berisi string angka, mis. `["503","529"]`).

## 4. Yang sengaja TIDAK disalin dari Portkey (jujur)

- **Semantic cache jawaban LLM** — butuh embedder aktif dan kebijakan
  invalidasi per-konteks; fondasi (`ollama_embed`, `rag_pipeline`) ada,
  wiring-nya belum (item lanjutan docs/63).
- **78 provider, endpoint batches/finetune/files, virtual keys multi-tenant,
  deployment cloud** — tidak selaras local-first; biaya higiene per provider
  permanen tanpa manfaat agent tunggal.
- **Guardrail pipeline HTTP konfiguratif** — Tiko sudah lebih dalam di
  agent-plane (`agent_security`: prompt_guard, taint, tirith, egress,
  shell/path policy); pipeline gaya gateway menambah permukaan tanpa gap
  nyata saat ini.

## 5. Test

- `agent_core/test/router_weighted_test.dart` — knob off deterministik,
  distribusi bobot 1:9, pin eksplisit menang, default provider ikut pool,
  bobot default 1.
- `agent_core/test/conditional_routing_test.dart` — kriteria AND, regex
  invalid fail-open, rule pertama menang, tanpa rule = null.
- `agent_core/test/agent_loop_retry_status_test.dart` — 503 tanpa knob
  langsung fallback; dengan knob retry provider sama lalu sukses; gagal
  terus tetap fallback.
- `tiko_runtime/test/routing_wiring_test.dart` — parse config (default +
  opt-in + rule/status invalid non-fatal), whitelist, snapshot status key
  `routing`.
