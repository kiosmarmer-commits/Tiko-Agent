# 71 — Voice STT + Koreksi Lanskap (2026-12)

Melengkapi checklist docs/63: setengah jalur suara (TTS) sudah ada sejak
fase-55 (docs/23 §5b.6); yang hilang adalah jalur masuk — agent tidak bisa
"mendengar". Dokumen ini mencatat implementasi STT **dan koreksi jujur
atas tabel perbandingan lanskap**: beberapa item yang sebelumnya dicatat
"belum ada" ternyata sudah implemented.

## 1. `speech_stt` — transkripsi audio (default off)

- Tool: `packages/agent_tools/lib/src/voice_speech.dart` — `POST
  {base_url}/audio/transcriptions` (multipart/form-data, field `model` +
  file; `language` opsional ISO-639-1).
- Config (section `voice:`, melengkapi kunci TTS yang ada):
  - `voice.stt_provider` — `''` = off (tool tidak terdaftar).
  - `voice.stt_base_url` — default `https://api.openai.com/v1`.
  - `voice.stt_api_key` — **hanya SecretRef** `env:VAR` (pola sama dengan
    `voice.tts_api_key`); literal kunci tidak pernah dipakai.
  - `voice.stt_model` — default `whisper-1`.
- Fail-closed: api key kosong → error jelas tanpa panggilan HTTP; file
  tidak ada / di luar workspace / >25 MiB → ditolak sebelum dikirim;
  HTTP non-200 → status + snippet diteruskan (tanpa bocor kredensial).
- Wiring: `tiko_runtime` mendaftarkan tool bila `stt_provider` diisi;
  kredensial di-resolve dari SecretRef saat registrasi. Kunci masuk
  whitelist config API (`voice.stt_*`).
- Kombinasi dengan TTS fase-55: alur `voice` penuh — audio masuk
  (`speech_stt`) → agent memproses → audio keluar (`tts_speak`).

## 2. Koreksi lanskap (audit ulang kode, docs/63 lama)

Tabel perbandingan sebelumnya (docs/63 §4 lama) menyebut beberapa item
"belum ada" yang ternyata SUDAH implemented dan ter-wiring — dikoreksi
di sini agar status gap jujur:

| Item | Status sebenarnya | Bukti |
|---|---|---|
| Embedding `memory.embed` | Implemented (AGD-04): Ollama default + provider chat `/v1/embeddings`, fail-closed | `tiko_config.dart` `MemoryEmbedConfig`, `provider_factory.buildEmbedder` |
| RAG pipeline + tools | Implemented: `rag_index`/`rag_query`/docs ingest terdaftar di runtime | `agent_memory/lib/src/rag_tools.dart`, `rag_pipeline.dart` (hybrid rerank, HyDE, benchmark) |
| RBAC gateway | Implemented: role admin/operator/viewer, constant-time compare | `agent_gateway/lib/src/http_api.dart` `_apiKeyRole`/`_roleAllowed` |
| Session export ter-redaksi | Implemented (redact secrets, cap fields) | `agent_core` `trajectory_export.dart` |
| Skills sharing | Implemented (`skills_hub`, `skill_bundle`, portal docs/38) | `agent_tools/lib/src/skills_hub*.dart` |

Yang tetap terbuka (butuh env/keputusan, bukan kode): angka benchmark
publik (SWE-bench/GAIA/LongMemEval — docs/24), marketplace komunitas
publik (butuh hosting), kolaborasi cloud multi-tenant (layanan SaaS).

## 3. Perbaikan kecil ikut PR ini

- Default model vision `gpt-4-vision-preview` (sudah pensiun) →
  `gpt-4o` di seluruh `vision.dart` (config default, fallback panggilan,
  daftar model).

## 4. Test

- `agent_tools/test/voice_stt_test.dart` — fail-closed tanpa key (tanpa
  panggilan HTTP), path luar workspace, file hilang, multipart + language,
  error HTTP, batas 25 MiB.
- `tiko_runtime/test/tiko_config_test.dart` — `voice.stt_*` default off +
  parse lengkap.
