# Provider Error UX & Katalog Model Otomatis

> Status: dokumentasi fitur GUI/daemon untuk penanganan kegagalan provider
> saat chat dan discovery model otomatis. Berlaku untuk daemon `agentd`
> dan GUI Flutter (`apps/agent_flutter`).

## Masalah yang diselesaikan

Saat provider chat yang di-override gagal (mis. model Ollama tidak
ter-install → HTTP 404), fallback chain runtime tetap menjawab via provider
cadangan (mis. `mock`). Tanpa visibilitas, user mengira override provider/
model diabaikan. Selain itu user harus mengisi nama model manual karena
tidak ada daftar model yang terambil otomatis.

## Perilaku baru

### Banner error di chat

Event `provider.fallback` dari daemon memunculkan banner di halaman chat
yang memuat provider gagal (`from`), provider jawaban fallback (`to`), dan
error terakhir (`last_error` dari health provider). Aksi yang tersedia:

- **Ganti model** — membuka picker katalog provider+model.
- **Ganti provider** — sheet provider dari snapshot `/v1/providers`.
- **Download model** — hanya tampil bila provider adalah Ollama loopback
  (`can_pull: true`) dan memiliki model terkonfigurasi; meminta konfirmasi
  sebelum menjalankan `ollama pull`.
- **Coba lagi** — mengulang turn terakhir dengan override yang sama.
- **Tutup** — menghapus banner.

### Katalog model semua provider

- `GET /v1/providers/models` mengembalikan katalog model SEMUA provider
  terkonfigurasi: `{providers: {<id>: {models, configured_model?, can_pull?}}}`.
  Discovery memakai cache yang sama dengan endpoint per-provider
  (`GET /v1/providers/<id>/models`, TTL 15 menit, fail-open per provider).
- Picker provider/model di header chat kini tergrup per provider dari
  katalog ini — user tidak mengisi nama model manual. Opsi "default"
  melepas override sesi. Provider aktif ditandai ikon centang.
- Snapshot `GET /v1/providers` kini memuat `model` (model terkonfigurasi)
  dan `can_pull` per provider.

### Download model (guard fail-closed)

- `POST /v1/providers/<id>/models/pull` dengan body `{"model": "..."}`.
- Hanya provider Ollama (native atau OpenAI-compat) dengan base URL
  loopback (`localhost`, `127.0.0.1`, `::1`) yang diizinkan.
- Nama model divalidasi regex `^[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}$`;
  eksekusi memakai argv tanpa shell (`ollama pull <model>`), timeout 10
  menit. `ArgumentError` → 400, `StateError` → 409, handler tidak
  terkonfigurasi → 501.
- Cache katalog model diinvalidasi setelah pull agar discovery berikutnya
  langsung melihat model baru; config reload juga mengosongkan cache.

## Verifikasi

- `packages/agent_gateway/test/http_api_provider_catalog_test.dart`:
  katalog semua provider, auth 401, route per-provider tetap bekerja,
  pull tanpa model 400, pull valid, pemetaan error 400/409, path invalid
  404.
- `packages/tiko_runtime/test/provider_model_pull_test.dart`: guard
  `canPullModel`/`configuredModelOf`, penolakan provider unknown, nama
  invalid, provider non-Ollama, Ollama non-loopback, dan bentuk katalog.
- Kunci l10n ID/EN berparitas untuk seluruh string UI baru.

## Stream idle timeout (`stream_idle_timeout_sec`)

Chat streaming yang tidak menerima chunk SSE dalam 3 menit sebelumnya gagal
dengan error mentah Dart SDK `TimeoutException: No stream event`. Sekarang:

- Timeout diubah menjadi `LlmError` berkode `stream_idle_timeout` dengan
  pesan deskriptif + saran perbaikan (terlihat di banner error chat lewat
  event `provider.fallback`).
- Setiap provider mendukung knob config `stream_idle_timeout_sec` (detik)
  di `providers.chat.<id>` untuk model lokal yang lambat:
  ```yaml
  providers:
    chat:
      ollama_local:
        type: openai_compat
        base_url: "http://127.0.0.1:11434/v1"
        model: qwen3.5:0.8b
        stream_idle_timeout_sec: 600
  ```
- Diterapkan pada transport `openai_compat`, `openai_responses`, `azure`,
  dan `llamacpp`. Default tetap 3 menit bila knob tidak diisi.
- Catatan: simpan provider dari GUI Provider Manager saat ini membangun
  ulang entry dari field tetap — field kustom YAML seperti
  `stream_idle_timeout_sec` (dan `request_timeout_sec`) akan hilang bila
  provider disimpan ulang lewat GUI. Edit knob langsung di
  `config/agent.yaml`.

## Kompatibilitas hint OpenAI (Gemini & backend strict)

Preset `gemini` memakai endpoint OpenAI-compat resmi Google
(`generativelanguage.googleapis.com/v1beta/openai`). Sebelumnya provider
OpenAI-compat selalu mengirim field hint `prompt_cache_key` bila ada system
prompt, sehingga Google menolak request: HTTP 400 `Invalid JSON payload
received. Unknown name "prompt_cache_key"` dan chat jatuh ke fallback.

Audit provider menemukan field sejenis yang berisiko ditolak backend strict:
`service_tier` dan `reasoning_effort` (terkirim bila `agent.service_tier` /
`agent.reasoning_effort` di-set global atau lewat override `/reasoning`).
Provider lain (deepseek, openrouter, mistral, bedrock, gemini native,
anthropic native, ollama native, dsb.) hanya mengirim field standar API
masing-masing — tidak ditemukan field asing serupa.

Sekarang ketiganya (`prompt_cache_key`, `service_tier`, `reasoning_effort`)
**opt-in** lewat config provider `openai_hints: true` (default `false`) pada
transport `openai_compat`, `azure`, dan `llamacpp`. Nyalakan hanya bila
backend memang mendukung field OpenAI tersebut. Transport native
`anthropic`/`gemini` dan field native Responses API tidak terpengaruh.

Bila masih menggunakan preset Gemini sebelum fix ini di-merge, workaround:
ganti ke transport native di `config/agent.yaml`:
```yaml
providers:
  chat:
    gemini:
      type: gemini
      api_key: env:GEMINI_API_KEY
      model: gemini-2.0-flash
```

## Checklist audit provider stateful (agar tidak kerja dua kali)

Setiap kali memperbaiki bug provider, wajib cek pola yang sama di SEMUA
provider sebelum menutup pekerjaan — jangan hanya di provider yang dilaporkan.
Pola yang sudah teridentifikasi sejauh ini:

1. **Field hint non-standar yang dikirim otomatis** — `prompt_cache_key`,
   `service_tier`, `reasoning_effort` (transport OpenAI-compat). Solusi:
   opt-in per provider `openai_hints: true` (default false).
2. **Metadata response yang harus dikembalikan** — `thoughtSignature` Gemini
   pada part `functionCall`. Solusi: simpan di `ToolCall.thoughtSignature`,
   parse dari provider, kembalikan di part level follow-up, pertahankan lewat
   sanitasi/approval/serialisasi.
3. **Extended thinking legacy** — `thinking.type: enabled` + budget di
   Anthropic & Bedrock. Solusi: opt-in per provider `thinking_enabled: true`
   (default false) karena Claude 4.7+ menolak request tersebut (HTTP 400).

4. **Tool calling multi-turn native** — Ollama native harus mengirim
   `tool_calls` assistant di history + `tool_name` di tool message, dan ID
   tool call harus unik per indeks (Ollama sering tidak mengirim id).

5. **Deskripsi tool restriktif tanpa petunjuk pakai** — hindari deskripsi
   yang hanya berisi batasan tanpa kapan tool dipakai; selalu sertakan kapan
   tool WAJIB dipanggil (pola `memory_add` dan `calc`). Batasan keamanan yang
   memang disengaja (kredensial hanya dari env, SQL read-only) tetap boleh.
6. **Schema tools dan korelasi result hilang di adapter** — semua adapter
   OpenAI-compatible wajib mengirim `tools`/`tool_choice` serta
   `tool_call_id`/`name`; gunakan serializer bersama dan wire test lintas
   provider, bukan perbaikan satu adapter saja.
7. **Dynamic discovery tidak masuk request berikutnya** — schema dari
   `tool_search` harus dimuat ke `AgentContext.tools` dengan menghormati
   filter/disabled tools dan tidak diambil dari result error/guardrail blok.
8. **Capability dan batch parallel** — provider non-tool tidak menerima schema
   maupun riwayat tool; fallback memprioritaskan capable provider, dan satu
   respons parallel dipertahankan sebagai satu assistant message dengan beberapa
   tool calls.

Checklist verifikasi untuk setiap pola:
- Field/metadata TIDAK ikut terkirim secara otomatis (default off).
- Ada test yang membuktikan field tidak bocor saat non-aktif DAN ikut
  terkirim saat opt-in.
- Serialisasi model (`ToolCall`/`ChatMessage`) tidak menjatuhkan metadata.

**Keterbatasan yang dicatat jujur:** jika `thinking_enabled: true` diaktifkan,
blok thinking dari response Anthropic/Bedrock belum dilestarikan di history
turn berikutnya — round-trip thinking block adalah feature terpisah dan belum
diimplementasikan.
