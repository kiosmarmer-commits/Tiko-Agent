# Kontrak Tool Calling Provider

> Status: perbaikan internal runtime dan adapter provider; diverifikasi dengan
> wire-contract test loopback, bukan panggilan API provider berbayar.

## Kontrak yang diseragamkan

Alur yang dipakai mengikuti [Mistral Function Calling](https://docs.mistral.ai/capabilities/function_calling),
[OpenAI Function Calling](https://platform.openai.com/docs/guides/function-calling),
[LangGraph tool calling](https://docs.langchain.com/oss/python/langgraph/quickstart),
dan [Anthropic Tool Use](https://docs.anthropic.com/en/docs/build-with-claude/tool-use):

1. `ChatRequest.tools` berisi schema function yang benar-benar dikirim ke API.
2. Assistant message mempertahankan seluruh `tool_calls` dari satu respons model.
3. Setiap tool result dikirim dengan `tool_call_id` dan `name` yang sesuai.
4. Request berikutnya memuat schema yang ditemukan oleh `tool_search`, tetapi
   tetap menghormati `toolFilter`, tool yang disabled, dan permission gate.

Serializer bersama ada di `packages/agent_providers/lib/src/openai_compat_wire.dart`.
OpenRouter, Mistral, MiniMax, dan adapter OpenAI-compatible clone memakai pola
yang sama; adapter native Anthropic, Gemini, Bedrock, Responses, dan Ollama
tetap memakai format native masing-masing.

## Capability dan fallback

- Provider dengan `capabilities.toolCalling = false` tidak menerima `tools`,
  `toolChoice`, `tool_calls`, maupun pesan `role: tool`; teks assistant yang
  tersisa tetap dipertahankan. Sanitasi berlaku dari `AgentLoop` maupun
  decorator config factory.
- Pada turn yang membutuhkan tool, router dan fallback memprioritaskan provider
  capable. Jika tidak ada provider capable, routing tetap fail-open dan schema
  tidak dipaksakan ke provider tersebut.
- Override `tool_calling` dan `vision` pada config diterapkan melalui decorator
  tanpa mengubah tipe provider untuk konfigurasi default.

## Parallel calls dan memori

`AgentContext.withToolResults` menghasilkan satu assistant message dengan
beberapa tool calls, lalu tool messages berurutan dengan ID masing-masing.
Metadata `discoveredTools` dipertahankan melalui registry executor, cache,
sanitizer, guardrail, dan context compaction.

Kegagalan tulis riwayat/memori eksplisit tetap tidak membatalkan jawaban yang
sudah dikirim, tetapi sekarang dicatat ke stderr/daemon log agar tidak lagi
hilang tanpa jejak.

## Verifikasi

- `packages/agent_providers/test/openai_compat_wire_test.dart`: kontrak request
  untuk seluruh adapter clone dan parsing MiniMax modern/legacy.
- `packages/agent_core/test/tool_context_contract_test.dart`: dynamic schema,
  filter, dan batch parallel results.
- `packages/agent_core/test/agent_loop_parallel_wire_test.dart`: transcript
  follow-up dari `AgentLoop`.
- `packages/agent_core/test/router_tool_capability_test.dart` dan
  `packages/agent_core/test/agent_loop_tool_capability_test.dart`: routing dan
  filtering capability.
- `packages/tiko_runtime/test/provider_capability_override_test.dart`: override
  config pada adapter native.
- `packages/tiko_runtime/test/runtime_context_test.dart`: filter dynamic schema
  mencakup tool yang diizinkan host, termasuk extra tools.

Batas: kemampuan tool calling model tertentu masih bergantung pada model dan
endpoint aktual; test loopback tidak mengklaim seluruh provider produksi telah
diuji dengan kredensial nyata.
