# 86 — Balasan Suara Per-Channel (Voice Reply) — 2026-12

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.

## Status HEAD — audit 2026-12-19

Tambahan pada working tree: inbound STT sekarang tersedia untuk WhatsApp dan Discord melalui shared `SttClient`, sehingga pernyataan historis bahwa STT hanya Telegram-only tidak lagi berlaku. Outbound audio tetap mengikuti knob `voice.reply_voice` dan dukungan per channel di docs/89; channel lain tetap teks-only kecuali adapter-nya diimplementasikan.


## 1. Konteks: menutup sisa gap voice docs/23 §5b.6

docs/23 §5b.6 mencatat gap terakhir voice: "pipeline end-to-end per-channel
(routing audio ke channel chat)". Kondisi sebelum PR ini:

| Arah | Status sebelumnya |
|---|---|
| Inbound: voice note → STT → teks | **Sudah wired** (TelegramGateway: `_downloadAndStt` → teks masuk sebagai pesan biasa) |
| Outbound: balasan → TTS → audio ke channel | **Belum ada** — tidak ada satu pun `sendVoice`/`sendAudio` di repo; balasan selalu teks |

Gelombang ini menutup sisi outbound untuk **Telegram** (channel dengan
penggunaan voice note paling luas). Inbound tidak diubah.

## 2. Desain (additive, default off dua lapis, fail-open di jalur balasan)

Dua lapis default off: (1) `voice.tts_provider` kosong (default) → provider
TTS null → fitur dorman; (2) `voice.reply_voice` false (default) → meski
provider ada, balasan tetap teks.

| Komponen | Perubahan |
|---|---|
| `TikoConfig.VoiceCfg` (tiko_config) | field `replyVoice` (default false) + `replyVoiceMaxChars` (default 1000, clamp 200..4096); parse `voice.reply_voice` / `voice.reply_voice_max_chars` |
| `TelegramGateway` (agent_gateway) | param opsional `tts` (TtsProvider), `replyVoice`, `replyVoiceMaxChars`; tracking bounded LRU (cap 512) `_lastVoiceChat` per chat; di `send()`: bila knob on + provider ada + pesan terakhir chat itu suara + teks ≤ cap + tanpa tombol → `synthesize()` lalu `sendAudio` multipart (caption = teks bila ≤ 1024 char); **gagal apa pun jatuh balik ke jalur teks (fail-open — balasan tidak pernah hilang)** |
| `_postMultipart` | POST `multipart/form-data` ke Bot API (pola kepemilikan client sama dengan `_post`: client injeksi tidak ditutup, client buatan ditutup) |
| `apps/agentd` | wiring: `tts: rt.voiceProvider` (config `voice:` → `TtsProviderFactory`, docs/55), `replyVoice: rt.config.voice.replyVoice` — provider null otomatis mematikan jalur audio |

Keputusan desain yang jujur:

- **Format audio**: TTS katalog (OpenAI-compatible) mengembalikan MP3; dipakai
  `sendAudio` (bukan `sendVoice` yang mensyaratkan OGG/Opus). Pengguna menerima
  pesan audio yang bisa diputar, bukan voice note asli — diterima sebagai trade
  untuk kompatibilitas provider.
- **Cap `reply_voice_max_chars`**: teks panjang (laporan dll.) tetap teks —
  mencegah audio maraton + biaya TTS membengkak. Deterministik.
- **Status suara per chat**: pesan teks apa pun dari chat menghapus status
  suara (balasan berikutnya kembali teks). Cap LRU 512 chat.
- **Tombol (inline keyboard)**: balasan ber-tombol selalu teks (markup tidak
  dikirim lewat jalur audio).
- **Channel lain** (WhatsApp/Discord/Slack/Email/Signal/Matrix/dll.): belum
  di-wire — pola gateway berbeda-beda; docs ini hanya mengklaim Telegram.
  *(Update docs/89: WhatsApp Cloud API dan Discord Bot API kini ter-wire
  dengan knob `voice.reply_voice` yang sama; sisa channel lain tetap
  teks-only — Slack/Email/Signal/Matrix/dll.)*
- **Voice loop GUI/hotword** (`voice_loop.dart`, `discord_voice.dart`) tidak
  diubah.

## 3. Test

`packages/agent_gateway/test/telegram_voice_reply_test.dart` (6):

1. Default off → balasan tetap teks, TTS tidak dipanggil.
2. On + chat terakhirnya suara → `sendAudio` multipart (chat_id, caption,
   file `audio`) tanpa `sendMessage`.
3. TTS gagal → fallback `sendMessage` (fail-open, balasan tidak hilang).
4. Teks > `reply_voice_max_chars` → teks.
5. Chat terakhirnya teks → teks.
6. Pesan teks setelah suara menghapus status suara chat.

## 4. Referensi

- docs/23 §5b.6 (gap voice per-channel), docs/55 (wiring config `voice:`),
  docs/71 (STT `speech_stt`), docs/80 (TTS daemon + status).
- Telegram Bot API `sendAudio` (multipart upload, caption ≤ 1024 char).
