# 43 — Kompatibilitas AI Seragam Lintas Transport (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


## Ringkasan

Audit paritas lintas transport menemukan dua adapter bawaan yang mengklaim
capability lebih daripada yang diimplementasikan, lalu menutup celahnya
sehingga **kelima transport provider kini paritas penuh**: tool calling,
streaming (bila diiklankan), reasoning, vision, dan embeddings (bila API-nya
mendukung).

## Hasil audit sebelum perbaikan

| Transport | Tool calling | Streaming | Reasoning | Bukti |
|---|---|---|---|---|
| OpenAI-compat (`chat_completions`) | ✅ | ✅ | ✅ `reasoning_effort` | `openai_compat.dart` |
| OpenAI Responses (`responses`) | ✅ | ✅ | ✅ `reasoning.effort` | `openai_responses.dart` |
| Anthropic Messages | ❌ diiklankan tapi tidak dikirim | ❌ diiklankan tapi selalu `stream: false` | ✅ `thinking.budget_tokens` | `anthropic_compat.dart` |
| Gemini `generateContent` | ❌ diiklankan tapi tidak dikirim | ❌ (jujur) | ❌ | `gemini_compat.dart` |
| Bedrock Converse | ✅ `toolUse`/`toolResult` | ❌ (jujur, eventstream biner) | ❌ | `bedrock_provider.dart` |

## Yang diperbaiki

1. **`AnthropicProvider`** (`packages/agent_providers/lib/src/anthropic_compat.dart`)
   - Tool calling: field `tools` (`name`/`description`/`input_schema`), mapping
     assistant `toolCalls` → blok `tool_use`, hasil tool (`role: 'tool'` +
     `toolCallId` dari `context_builder`) → blok `tool_result`.
   - Streaming SSE `/v1/messages`: `content_block_delta` (`text_delta` →
     `LlmTextDelta`), akumulasi `input_json_delta` per index → flush
     `LlmToolCall` saat `content_block_stop`, `message_start`/`message_delta`
     → usage + stop reason, event `error` → `LlmError` fail-closed.
   - `req.stream` kini dihormati; `Capabilities(streaming: true)` jujur.
   - Bonus: `withModel()` (paritas model picker OpenAiCompatProvider).

2. **`GeminiProvider`** (`packages/agent_providers/lib/src/gemini_compat.dart`)
   - Tool calling: `tools.functionDeclarations`, parsing part `functionCall`
     → `LlmToolCall`, hasil tool → part `functionResponse` (role `user`,
     bentuk yang didokumentasikan ai.google.dev).
   - Streaming SSE `:streamGenerateContent?alt=sse` (chunk `candidates` +
     `usageMetadata`); `Capabilities(streaming: true)` kini jujur.
   - Reasoning: effort canonical → `generationConfig.thinkingConfig
     .thinkingBudget` (tabel `geminiThinkingBudget`; `none` → 0 disable
     eksplisit; level tak dikenal → field off wire, tidak pernah dikarang).
   - Embeddings: `models/{embeddingModel}:embedContent` (default
     `text-embedding-004`).
   - System prompt resmi: `systemInstruction` (menggantikan prepend
     `[system]` ke pesan user).
   - Perbaikan bug: override `req.model` per-request kini dipakai di URI
     (dulu selalu memakai model konfigurasi).
   - Parameter baru `baseUrl` + `embeddingModel` (additive, default tetap).

3. **`BedrockProvider`** (`packages/agent_providers/lib/src/bedrock_provider.dart`)
   - Reasoning Claude via `additionalModelRequestFields.thinking`
     (pola resmi Converse untuk parameter native provider) + `temperature: 1`
     + `maxTokens >= budget + 4096`, konsisten dengan adapter Anthropic
     langsung. Streaming tetap jujur `false` (eventstream biner belum
     di-parse) — dicatat eksplisit, bukan diklaim.

4. **Preset baru** (`provider_presets.dart`) — provider OpenAI-compatible
   yang sebelumnya hanya bisa via OpenRouter/LiteLLM kini punya preset
   langsung: `cohere` (`api.cohere.ai/compatibility/v1`), `perplexity`
   (`api.perplexity.ai`), `cerebras` (`api.cerebras.ai/v1`).

## Matriks setelah perbaikan

| Transport | Tool calling | Streaming | Reasoning | Embeddings |
|---|---|---|---|---|
| OpenAI-compat | ✅ | ✅ | ✅ `reasoning_effort` | ✅ `/embeddings` |
| OpenAI Responses | ✅ | ✅ | ✅ `reasoning.effort` | — |
| Anthropic Messages | ✅ `tool_use`/`tool_result` | ✅ SSE | ✅ `thinking.budget_tokens` | — (API tidak menyediakan) |
| Gemini generateContent | ✅ `functionCall`/`functionResponse` | ✅ SSE | ✅ `thinkingConfig` | ✅ `embedContent` |
| Bedrock Converse | ✅ `toolUse`/`toolResult` | — (jujur `false`) | ✅ `additionalModelRequestFields` | — |

## Verifikasi

- `packages/agent_providers/test/provider_parity_test.dart` — tes baru:
  wire format tools, parsing tool call, round-trip hasil tool, streaming
  SSE (text + tool + usage + stop reason), mapping reasoning per transport,
  embed Gemini, dan preset baru — semuanya deterministik (loopback/MockClient).
- `dart analyze --fatal-warnings` + `dart test` di `packages/agent_providers`
  dijalankan CI.
