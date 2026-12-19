# 97 — Preset AI Lokal OpenAI-Compat (Jan, GPT4All, LocalAI, SGLang, MLX-LM) — 2026-12-15

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


## 1. Ringkasan

Analisis dukungan AI lokal (docs/02 §1) menunjukkan transport
`openai_compat` sudah menjalankan semua server lokal OpenAI-compatible,
tetapi hanya `lmstudio` dan `vllm` yang punya preset bernama. PR ini
menambah **5 preset lokal** ke `providerPresets`
(`packages/agent_providers/lib/src/provider_presets.dart`, bagian
"Local / self-hosted") sehingga server lokal populer dapat dipakai hanya
dengan `type: <preset>` + `model`, tanpa mengetik `base_url` manual:

| Preset (`type:`) | Server | Base URL default | Catatan port |
|---|---|---|---|
| `jan` | Jan (Jan AI, server lokal) | `http://127.0.0.1:1337/v1` | — |
| `gpt4all` | GPT4All (local API server) | `http://127.0.0.1:4891/v1` | — |
| `localai` | LocalAI | `http://127.0.0.1:8080/v1` | bentrok 8080 dengan `mlx_lm` dan `llamacpp` |
| `sglang` | SGLang (`python -m sglang.launch_server`) | `http://127.0.0.1:30000/v1` | — |
| `mlx_lm` | MLX-LM (`mlx_lm.server`, Apple Silicon) | `http://127.0.0.1:8080/v1` | bentrok 8080 dengan `localai` |

Semua preset bertransport `chat_completions` → diefektifkan menjadi
`openai_compat` di `ProviderFactory.build` — jalur yang sama dengan
`lmstudio`/`vllm`, jadi otomatis mewarisi circuit breaker, bounded error
body, retry/backoff, usage token, tool calling (default aktif), dan model
discovery `GET {base}/models`.

## 2. Keputusan desain

- **Tanpa `defaultModel`**: model tergantung apa yang diunduh/di-serve
  user (Jan, GPT4All, LocalAI, SGLang, MLX-LM tidak punya model bawaan
  yang stabil lintas instalasi). Config wajib mengisi `model`; bila
  kosong, validasi provider menolak dengan pesan jelas (fail-closed) —
  tidak ada model samar yang dipakai diam-diam.
- **Context length konservatif** (8192 untuk GPT4All, 32768 sisanya):
  metadata kapabilitas saja (`Capabilities.maxContext`), dapat dioverride
  per-entry via `context_length`.
- **Additive murni**: tidak ada adapter, algoritma, atau knob lama yang
  berubah. `knownProviderTypes` tidak perlu disentuh — tipe preset sudah
  diterima lewat `findProviderPreset(type)` (`tiko_config.dart:2960`).

## 3. Pemakaian

```yaml
providers:
  default_chat: lokal
  chat:
    lokal:
      type: jan            # atau gpt4all | localai | sglang | mlx_lm
      model: "model-anda"  # wajib untuk preset lokal
    # override tetap bisa, mis. Jan di port lain:
    # base_url: "http://127.0.0.1:9000/v1"
```

Verifikasi endpoint per server (jalankan dulu servernya di host):

- Jan: `jan serve` (default port 1337, endpoint `/v1` OpenAI-compat).
- GPT4All: aktifkan "Enable Local API Server" di settings (port 4891).
- LocalAI: `local-ai run` (port 8080; `/v1/chat/completions` + `/v1/embeddings`).
- SGLang: `python -m sglang.launch_server --model <model> --port 30000`.
- MLX-LM: `mlx_lm.server --model <model>` (port 8080, Apple Silicon).

## 4. Port collision 8080 (jujur)

`localai`, `mlx_lm`, dan adapter `llamacpp` (llama-server) sama-sama
memakai default 8080 — tidak bisa dijalankan bersamaan tanpa override
port salah satunya (mis. `--port` llama-server atau `base_url` preset).
Ini tidak diubah karena masing-masing mengikuti default resmi servernya.

## 5. Batasan

- Preset hanya metadata endpoint — kualitas tool calling tergantung
  server: vLLM/SGLang/LocalAI terbaru mendukung OpenAI tool calls;
  GPT4All/Jan/MLX-LM bergantung versi. Bila server tidak mendukung tool
  calls, set `tool_calling: false` pada entry agar router tidak mencoba
  fitur yang tidak ada (pola sama dengan `llamacpp` yang default tanpa
  tool).
- Model discovery (`tiko models`) memakai `GET {base}/models` — didukung
  semua server di atas; bila server tidak mengembalikan daftar, CLI
  menampilkan error bounded, bukan crash.
- Belum diuji e2e terhadap server live di sandbox (tidak ada server lokal
  berjalan); pengujian terbatas pada unit test preset + jalur resolusi
  factory yang sama dengan `lmstudio`/`vllm` yang sudah teruji.

## 6. Verifikasi

- `packages/agent_providers/test/provider_presets_test.dart`: test baru
  "preset lokal OpenAI-compat tersedia (docs/97)" — 5 preset, base URL,
  transport `chat_completions`, tanpa `defaultModel`, alias `mlx-lm`;
  ambang katalog `>= 35`.
- `dart analyze --fatal-warnings` bersih di `packages/agent_providers`.
- Simulasi CI: `dart test packages/agent_providers/test` dari root repo.
