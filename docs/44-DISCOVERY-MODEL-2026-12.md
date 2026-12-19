# 44 — Discovery Model Universal (API Key → Daftar Model → Pilihan User)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-09 · Status: Implemented

## Ringkasan

Sebelumnya hanya `OpenAiCompatProvider` dan `OllamaNativeProvider` yang
mengimplement interface `ModelDiscovery` (`packages/agent_providers/lib/src/
model_discovery.dart`). Provider yang dikonfigurasi sebagai adapter native
(tipe `anthropic`) atau lewat `listModels()` yang tidak terhubung interface
tidak pernah mengembalikan daftar model ke `/v1/providers/<id>/models`,
sehingga GUI fallback ke model default dan user tidak bisa memilih.

## Perubahan

| Komponen | Sebelum | Sesudah |
|---|---|---|
| `AnthropicProvider` | tidak ada discovery | `discoverModels()` via `GET /v1/models` (`x-api-key` + `anthropic-version`), fail-open |
| `GeminiProvider` | tidak ada discovery | `discoverModels()` via `GET /v1beta/models?key=` (models.list native), prefiks `models/` dipangkas, fail-open |
| `DeepSeek/Fireworks/MiniMax/Mistral/NousPortal/Novita/OpenRouter/HuggingFace` | punya `listModels()` tapi tidak implement interface | `implements LlmProvider, ModelDiscovery` (signature identik) |
| `TikoRuntime.discoverProviderModels` | `await provider.discoverModels()` telanjang — implementasi yang melempar (mis. HF tanpa token) memicu error | dibungkus try/catch fail-open (daftar kosong), konsisten dengan kontrak interface |
| Pinning model chat (`tiko_runtime.dart`) | hanya `OpenAiCompatProvider`/`OllamaNativeProvider` yang dipanggil `withModel(choice)` | + `AnthropicProvider` dan `GeminiProvider` (keduanya punya `withModel` sejak PR #373) |
| `ProviderFactory` case `gemini` | mengabaikan `base_url` config | meneruskan `baseUrl ?? default v1beta` seperti case lain |
| `configuredModel` di hasil discovery | hanya 2 tipe | + Anthropic/Gemini |

## Rantai end-to-end

1. User memasukkan API key (wizard GUI/CLI atau config `api_key: env:VAR`).
2. `OnboardingProbe.probe()` = test connection + daftar model live dalam
   satu GET (`OnboardingProbe.parseModelList` menangani `data[].id`
   OpenAI-compat dan `models[].name` Ollama).
3. Runtime mengekspos `GET /v1/providers/<id>/models` (cache 15 menit,
   hanya provider terkonfigurasi, fail-open).
4. GUI (`app_state.dart` `_selectChatProvider`) menampilkan bottom-sheet
   daftar model; pilihan user di-pin per-sesi dan diterapkan via
   `withModel()` pada giliran chat berikutnya.

## Out of scope (dijelaskan)

- `BedrockProvider`/`AzureOpenAIProvider`: probe otomatis tetap
  `probed: false` (butuh SigV4/resource Azure) — by design, lihat
  `onboarding_probe.dart`.
- Tipe config `gemini` di-resolve preset ke endpoint OpenAI-compat resmi
  Google (`transport: chat_completions`), jadi discovery jalur itu sudah
  berjalan via `OpenAiCompatProvider`; `GeminiProvider` direct tetap
  mendukung discovery untuk pemakai SDK.

## Verifikasi

- Test unit: `packages/agent_providers/test/provider_parity_test.dart`
  (anthropic/gemini `discoverModels` + fail-open + 7 provider native
  `isA<ModelDiscovery>()`).
- Test runtime: `packages/tiko_runtime/test/model_command_test.dart`
  (discovery anthropic native via fake loopback server + pinning model
  `withModel` diterapkan pada wire `/v1/messages`).
- `dart analyze --fatal-warnings` + `dart test` dijalankan CI per paket.
