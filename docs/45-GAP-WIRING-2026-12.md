# 45 — Wiring 9 Gap Pasca-Discovery (Desember 2026)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Audit lanjutan pasca docs/44 menemukan 9 gap antara fitur yang "sudah ada"
dan fitur yang "benar-benar terwiring end-to-end". Semua diperbaiki di PR ini.

## Ringkasan gap \u2192 perbaikan

| # | Gap | Perbaikan |
|---|---|---|
| 1 | `toolChoice` hanya dikirim oleh openai_compat/responses; Anthropic, Gemini, Bedrock mengabaikannya | Mapping native: Anthropic `tool_choice` (`auto`/`any`/`tool`), Gemini `tool_config.function_calling_config` (`AUTO`/`NONE`/`ANY` + `allowed_function_names`), Bedrock Converse `toolConfig.toolChoice` (`auto`/`any`/`tool`) |
| 2 | SDK publik tidak ekspos endpoint discovery & pin sesi | `TikoProviders.models(id)` \u2192 `GET /v1/providers/<id>/models`, `TikoProviders.setSession(body)` \u2192 `POST /v1/providers/session` |
| 3 | Embedder memori hanya Ollama; `embed()` provider chat (Gemini/OpenAI-compat) tidak diwiring | `memory.embed.provider: chat` \u2014 `ProviderFactory.buildEmbedder(cfg, chatEmbed:)` menerima `embed()` provider chat; fail-closed (`StateError`) saat provider chat tidak ada atau vektor kosong |
| 4 | Negative cache: discovery gagal (daftar kosong) ter-cache 15 menit | Hanya hasil non-kosong yang masuk `_modelCatalog`; kegagalan 5xx/timeout langsung bisa di-retry |
| 5 | Gemini discovery tidak memfilter `supportedGenerationMethods`; Anthropic discovery tidak mengikuti pagination `has_more`/`next_page` | Gemini menyaring entri non-`generateContent` (fail-open bila field absen); Anthropic loop hingga 20 halaman |
| 6 | `_capabilities()` mengklaim `toolCalling: true` untuk semua tipe (tidak jujur untuk llamacpp) | `toolCalling` dari config (`providers.<id>.tool_calling`, null = auto: false untuk llamacpp); `vision` juga bisa dipaksa via `providers.<id>.vision` |
| 7 | `BotProfile.model` ambigu (id provider, bukan nama model LLM); nilai salah terabaikan diam-diam | `bot_manage` menerima `providerExists` (diwiring dari `rt.providerIds()`); set model provider tak dikenal ditolak fail-closed |
| 8 | Pin provider/model sesi hanya in-memory, hilang saat daemon restart | Persistensi `<dataDir>/session_models.json` (write best-effort, load divalidasi terhadap provider yang masih ada) |
| 9 | `Capabilities.vision` tidak pernah dikonsumsi routing; bottom-sheet model GUI non-virtualized | `Router.route(..., needsVision:)` \u2014 pass 0 memilih provider ber-vision saat turn membawa attachment gambar (fail-open bila tidak ada); `ListView.builder` di bottom-sheet pilih model |

## Detail wiring

- **agent_loop \u2192 router**: `AgentLoop.route` meneruskan
  `needsVision: m.attachments.any((a) => a.type == 'image')` \u2014 satu-satunya
  sumber kebenaran intent vision.
- **fail-closed embed chat**: `memory.embed.provider=chat` tanpa provider chat
  terkonfigurasi melempar error jelas saat dipakai (bukan vektor kosong
  senyap), sesuai aturan "honest capability".
- **validasi bot.model**: gagal validasi menghasilkan ToolResult error dengan
  petunjuk `GET /v1/providers`, bukan silent fallback router.
- **persistensi pin**: file ditulis saat `setSessionProvider`/pin model sukses
  dan saat clear; load saat `create()` hanya menerima provider yang masih
  terkonfigurasi (config berubah \u2192 pin basi diabaikan).

## Verifikasi

- `provider_parity_test.dart`: toolChoice Anthropic/Gemini/Bedrock, pagination
  Anthropic (`next_page`), filter Gemini `supportedGenerationMethods`.
- `model_command_test.dart`: negative cache (gagal \u2192 retry sukses),
  persistensi pin lintas restart runtime.
- `tiko_sdk_providers_test.dart`: endpoint `models` + `setSession` terhadap
  fake agentd loopback.
- `embedder_chat_test.dart`: provider chat, fail-closed, ConfigIssue nilai
  tidak valid.
- `bot_manage_tool_test.dart`: BOTMANAGE-8 model provider tak dikenal.
- `router_vision_test.dart`: pass 0 vision, fail-open, tanpa vision.
