# 02 — Provider AI, Decision Model dan Routing

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


> **Catatan status:** dokumen ini adalah panduan provider dan routing. Source dan test pada commit `73bbec5` (snapshot awal, 20 November 2026) adalah kontrak implementasi; daftar adapter diperbarui terhadap HEAD pada 30 November 2026. Status CI harus dibaca dari GitHub Actions.

## 1. Adapter yang benar-benar tersedia

`ProviderFactory` (`packages/tiko_runtime/lib/src/provider_factory.dart`) membangun adapter berdasarkan `providers.chat.<id>.type`. Daftar **lengkap** tipe yang didukung (verifikasi source, 34 tipe — preset siap-pakai di `packages/agent_providers/lib/src/provider_presets.dart`):

| Kelompok | `type` config | Keterangan |
|---|---|---|
| Inti | `mock` | Default/test/offline deterministik, tanpa secret |
| Inti | `openai_compat` | OpenAI API dan server kompatibel (Ollama `/v1`, vLLM, dll.); `base_url`, `model`, opsional `api_key: env:VAR` |
| Inti | `responses` | OpenAI Responses API (`openai_responses.dart`) |
| Inti | `anthropic` (alias `anthropic_messages`) | Claude API (blok message native) |
| Inti | `gemini` | Gemini API native |
| Inti | `ollama_native` | API native Ollama (`/api/chat`) |
| Enterprise | `azure` | Azure OpenAI (`azure_openai.dart`) |
| Enterprise | `bedrock` | **AWS Bedrock native** (`bedrock_provider.dart`) |
| Enterprise | `llamacpp` | Adapter `llama-server` lokal OpenAI-compat (hasil training T2, tanpa API key) |
| Lokal preset | `lmstudio`, `vllm`, `jan`, `gpt4all`, `localai`, `sglang`, `mlx_lm` | Preset server lokal OpenAI-compat — `base_url` default otomatis, `model` diisi user (docs/97) |
| Cloud populer | `mistral`, `minimax`, `openrouter`, `deepseek`, `fireworks`, `novita`, `kimi`, `zai`, `alibaba`, `xiaomi_mimo` | Adapter HTTP native per vendor (API key via `env:VAR`) |
| Cloud alternatif | `arcee`, `gmi`, `nebius`, `nous_portal`, `ai_gateway`, `langchain_gateway` | Gateway/router LLM pihak ketiga |
| Katalog preset | `kilocode`, `tokenhub`, `tokenplan`, `ramprouter`, `opencode_zen`, `opencode_go`, `commandcode`, `actual` | Preset OpenAI-compat (PR #112) |
| Router open source (self-hosted) | `9router`, `bifrost`, `portkey_gateway`, `agentgateway`, `new_api` | Router/gateway LLM open source di localhost — `9router` (20128), `bifrost` (8080, port juga dipakai `localai`/`mlx_lm`), `portkey_gateway` (8787), `agentgateway`/`new_api` (3000); `model` wajib diisi user (model tergantung upstream yang diaktifkan) |
| Ensemble | `moa` | Mixture-of-Agents: `members: [..]` fan-out paralel, `strategy: majority\|ranker\|first` (docs/12 item 25) |

Semua adapter HTTP mewarisi lapisan yang sama: circuit breaker, bounded error body, retry/backoff, usage token, dan image passthrough untuk provider vision (docs/12 fase 7–9). Daftar ringkas adapter juga tampil via `tiko models`/ModelDiscovery (OpenAI-compat `GET {base}/models`, Ollama `/api/tags`).

Wizard `tiko setup` dan `tiko doctor` mendeteksi server lokal yang menyala via `OnboardingProbe.probeLocalServers` (7 endpoint baku: Ollama 11434, LM Studio 1234, Jan 1337, GPT4All 4891, vLLM 8000, SGLang 30000, LocalAI/llama-server/MLX-LM 8080) — tipe lokal ber-preset tidak memerlukan API key (docs/98).

Adapter HTTP ada di `packages/agent_providers`; dependency langsung package tersebut adalah `http`, bukan `openai_dart`, `ollama_dart`, `anthropic_sdk_dart`, atau `googleai_dart`. Jangan menambahkan SDK ke registri dependency sebagai dependency runtime tanpa mengubah manifest.

`providers.default_chat` harus menunjuk ke provider yang didefinisikan dan enabled. Template `config/agent.yaml` menggunakan `mock` agar setup awal tidak membutuhkan API key atau server lokal.

## 2. DecisionProvider

Decision model dibangun terpisah dari chat provider. `ProviderFactory.buildDecision()` memakai `SystemOneDecisionProvider` bila `decision.enabled` aktif. Bila disabled, router dapat menggunakan `LlmJsonDecisionProvider` hanya bila `decision.llm_fallback` aktif dan provider fallback tersedia; bila tidak, routing menggunakan heuristic.

Decision payload yang saat ini diminta Router:

- `butuh_tool` — `NoulQuestion`;
- `berbahaya` — `NoulQuestion`;
- `kompleksitas` — choice `ringan`, `sedang`, `berat`.

Threshold default `DecisionThresholds`: butuh tool 0,6; minta konfirmasi untuk risk 0,5; reject critical pada 0,9. Kode/permission gate tetap otoritas terakhir; hasil decision model bukan izin tool.

## 3. Tier routing

`providers.tiers` memetakan tier `1`, `2`, `3` ke provider ID. Config parser menolak tier di luar 1–3, provider tidak terdefinisi, provider disabled, dan bentuk YAML yang salah. Bila map kosong, semua tier menggunakan default provider.

Perilaku saat ini:

1. Slash command diarahkan ke tier 0 dan default provider.
2. Bila DecisionProvider aktif dan sukses, `kompleksitas` dan `butuh_tool` menentukan tier: ringan tanpa tool → 1; ringan dengan tool → 2; sedang → 2; berat → 3.
3. Bila DecisionProvider tidak aktif, heuristic keyword menentukan kebutuhan tool; panjang pesan `> 200` karakter menjadi heuristic berat, selainnya ringan; tier menjadi 2 bila perlu tool, jika tidak tier 1.
4. Bila DecisionProvider melempar error, `needTools` kembali ke heuristic; kompleksitas awal tetap sedang, sehingga tier efektif 2.
5. Provider preference dicoba jika selectable; jika tidak, Router menilai provider lain berdasarkan kemampuan tool, ID lokal, kegagalan dan latensi. Fallback chain mencoba ID tersisa tanpa mengulang provider yang sudah dicoba pada request itu.
6. Hermes-parity P6 — cost-aware selection dinamis: `providerCosts` (dari `providers.chat.<id>.cost` yang enabled) mengurangi skor pemilihan primary secara proporsional terhadap cost maksimum — swing maks 0.1, selalu tunduk pada sinyal capability (0.2), local-preference (0.15) dan health; provider tanpa cost dianggap netral; tanpa cost di config, scoring identik perilaku lama. Penalti terlihat di `tiko route explain` (`cost <n> penalti=<x>`).
7. Hermes-parity P6 — fallback chain chat provider diurutkan oleh `TikoConfig.fallbackChainIds`: default provider tetap di depan, lalu provider enabled diurutkan `weight` desc → `cost` asc → urutan config (stabil). Tanpa `weight`/`cost` di config, urutan tetap perilaku lama. Contoh:

```yaml
providers:
  default_chat: primary
  chat:
    primary:
      type: openai_compat
      weight: 1
    murah:
      type: deepseek
      cost: 0.2
    andalan:
      type: anthropic
      weight: 5
```

Gunakan `tiko route explain --task "..."` untuk melihat hasil route, tier mapping, provider health dan fallback events.

### 3a. Ekonomi otonomi — auto-downgrade ke model lokal (docs/15 §15)

`agent.economy` (default off) menurunkan routing ke model lokal saat kredit
harian mendekati limit:

```yaml
agent:
  daily_credit_limit_usd: 5
  economy:
    enabled: true
    downgrade_ratio: 0.8
    local_provider: local_small
```

Bila `spent_today >= downgrade_ratio × daily_credit_limit_usd`, routing
dipreferensikan ke provider lokal (`local_provider` eksplisit, atau
auto-detect tipe `ollama`/`ollama_native`/`llamacpp`). Fail-open: provider
lokal tidak sehat → routing ke provider sehat lain; tanpa provider lokal →
keputusan normal. Preferensi eksplisit per-turn dan slash command tidak
didowngrade. Event `economy.downgrade` dipancarkan sekali per aktivasi.

Contoh config:

```yaml
providers:
  default_chat: local_small
  tiers:
    1: local_small
    2: local_small
    3: cloud_reasoning
  chat:
    local_small:
      type: ollama_native
      base_url: http://127.0.0.1:11434
      model: qwen2.5:3b
    cloud_reasoning:
      type: openai_compat
      base_url: https://api.example.com/v1
      model: model-name
      api_key: env:AI_API_KEY
```

Nama endpoint/model di atas adalah contoh; sesuaikan dengan provider yang benar-benar digunakan.

## 4. Kesehatan provider dan breaker

Implementasi memiliki dua lapisan, tidak boleh disatukan dalam dokumentasi:

- `ProviderHealth` pada `agent_core.Router`: closed/open/half-open, health/latency scoring, satu probe half-open melalui `tryAcquire`, fallback selection dan event.
- `CircuitBreaker` pada `agent_providers`: default 3 kegagalan beruntun membuka breaker 60 detik, lalu satu probe half-open. `BreakerLlmProvider` mencatat verdict ketika stream sukses/gagal dan melepas slot bila stream dibatalkan tanpa verdict. `FallbackLlmProvider` membedakan `all_breakers_open` dari kegagalan eksekusi gabungan.

Satu state machine: `CircuitBreaker` adalah adapter tipis di atas `ProviderHealth` — bila `health` disuntik, keduanya berbagi state yang sama (dijamin test `unified_health_test.dart`). Di `TikoRuntime`, `breakerFor(id)` memberikan breaker yang berbagi health Router, dan jalur auxiliar di luar AgentLoop (skill synthesis, self-learning) memakai `auxiliaryLlm()` yang dibungkus `BreakerLlmProvider` dengan health yang sama, sehingga kegagalan refleksi terlihat Router dan provider mati di-gate. Chat utama tetap dicatat tepat sekali via AgentLoop; jangan membungkus provider chat utama dengan breaker ber-health sama (double-count). Breaker wrapper ini tidak otomatis membungkus `embed()`.

## 5. Embedding

Memory embedder opsional dikonstruksi dari `memory.embed` melalui `OllamaEmbedder`. Jika tidak diaktifkan, jalur vector recall dormant dan FTS/BM25 menjadi sumber retrieval utama. Aktifkan hanya setelah model embedding dan endpoint yang sesuai tersedia.

## 6. Environment dan rahasia

API key pada config wajib berbentuk `env:NAMA_VAR`. Nilai secret dibaca dari environment saat runtime. Jangan menulis token/API key mentah di YAML, README, log, contoh commit, atau test fixture.

## 7. Vision/multimodal (Fase A.4)

`ChatImage` (base64 + mime) pada `ChatMessage` dikirim ke provider dalam bentuk API aslinya: openai_compat/azure OpenAI (`image_url` data URL), openai_responses (`input_image`), anthropic (blok `image` base64), gemini (`inline_data`), ollama_native (`images[]`). Sifat transient per-turn (tidak dipersist ke sesi); pasangan field `images` tidak masuk `ChatMessage.toJson`. Batas runtime: maks 4 gambar/turn, 4 MiB/gambar, mime `image/*`. Uji kontrak tiap provider ada di `packages/agent_providers/test/vision_providers_test.dart` (mock loopback, tanpa jaringan eksternal).

## 8. Keterbatasan verifikasi

CI memakai mock untuk smoke CLI; CI hijau bukan bukti bahwa akun provider cloud, Ollama lokal, Laya/Jev eksternal, atau embedding server telah diuji end-to-end. Uji koneksi provider nyata secara terpisah dan jangan mencantumkan hasil akurasi model tanpa dataset dan hasil evaluasi yang dapat diulang.
