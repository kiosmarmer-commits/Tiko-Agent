# docs/89 — Voice Reply WhatsApp & Discord + Baseline Token

Tanggal: 2026-12 · Status: Implemented (PR Wave 4, default off)

## 1. Ringkasan

docs/86 menutup balasan suara per-channel untuk **Telegram** dan menyatakan
jujur bahwa channel lain tetap teks-only. PR ini meluaskan pola yang sama
(TTS + tracking LRU + fail-open ke teks) ke dua channel yang gateway-nya
sudah ada:

| Channel | Inbound voice | Outbound audio | Mekanisme |
|---|---|---|---|
| Telegram (docs/86) | `sendAudio` multipart Bot API | `sendAudio` | upload → message `audio.id` |
| WhatsApp Cloud API | webhook `type: voice/audio` → LRU | `sendAudio` | upload `POST /{phone-number-id}/media` (multipart) → message `type: audio` dengan `audio.id` |
| Discord Bot API | `MESSAGE_CREATE` attachment `content_type: audio/*` → LRU | attachment multipart | `POST /channels/{id}/messages` multipart `files[0]` + `payload_json` |

Semua memakai **knob yang sama** dengan docs/86 — tidak ada knob baru:
`voice.reply_voice` (default off) dan `voice.reply_voice_max_chars`
(200..4096) plus binding provider TTS di config `voice:`. Operator menang:
tanpa binding TTS atau tanpa knob, perilaku persis seperti sebelumnya.

## 2. Desain dua lapis (default-off)

1. **Provider TTS harus terikat** di config `voice:` (`rt.voiceProvider`);
   tanpa itu `replyVoice` evaluasi ke false.
2. **`voice.reply_voice: true`** harus eksplisit.

Detail per channel:

- **WhatsApp** (`WhatsAppGateway`): `parseWebhook` kini mencatat pesan
  `voice`/`audio` ke LRU bounded (cap 512) **sebelum** filter `type != text`
  — dan pesan teks menghapus status suara. `sendAudio(to, bytes)` upload
  media (multipart, mimetype audio/mpeg) lalu kirim pesan `type: audio`.
  Keputusan jalur ada di adapter reply host `_WhatsAppReplyGateway` (agentd)
  via `lastMessageWasVoice` + cap karakter. Upload/kirim gagal → melempar →
  adapter jatuh balik ke `sendText` (fail-open).
- **Discord** (`DiscordGateway`): `_onMessageCreate` (diekspos sebagai
  `handleMessageCreate` untuk test) mendeteksi attachment
  `content_type: audio/*` **sebelum** filter `content.isEmpty` — pesan suara
  Discord punya content kosong dan sebelumnya dibuang diam-diam; kini tetap
  dibuang dari inbox (belum ada STT Discord — jujur) tetapi status suaranya
  tercatat untuk routing balasan. `send()` mengirim attachment audio via
  multipart `files[0]` (nama `reply.mp3`) + `payload_json.content`;
  status tidak sehat atau TTS gagal → jatuh balik ke teks JSON dengan log
  jujur ke stderr.

## 3. Test

- `packages/agent_gateway/test/whatsapp_voice_reply_test.dart` (5 test):
  upload multipart + pesan audio id; upload gagal melempar; parseWebhook
  voice → LRU; teks menghapus status; LRU cap 512.
- `packages/agent_gateway/test/discord_voice_reply_test.dart` (5 test):
  default off; on+voice → multipart; TTS gagal → fallback teks; teks > cap →
  teks; chat teks → teks.
- Suite `agent_gateway` penuh: **586 test lulus** lokal (Dart 3.13.4).

## 4. Batasan jujur

- Jalur **webhook Discord** (tanpa bot token) tetap teks — attachment audio
  hanya di jalur Bot API per-channel.
- **Inbound STT belum ada untuk WhatsApp/Discord** — pesan suara masuk
  tercatat untuk routing balasan tetapi tidak ditranskripsi (STT tetap
  Telegram-only, docs/23 §5b.6). Pesan suara Discord tetap tidak menghasilkan
  turn inbox.
- Nama file audio tetap `reply.mp3`; format asli keluaran provider TTS tidak
  diubah (provider mengklaim menghasilkan audio; validasi codec bukan
  lingkup gateway).
- WhatsApp: tidak ada caption — Cloud API pesan audio tidak mendukung caption;
  teks panjang otomatis jalur teks (cap `reply_voice_max_chars`).

## 5. Baseline token (item ketiga checklist docs/63 §3)

Dijalankan deterministik di sandbox (tanpa LLM, perintah
`tiko token-baseline --top 12`, Dart 3.13.4, workspace default toolset):

- **175 tools — estimasi total 23.865 token** (95.735 chars, rata-rata
  136/tool).
- Terboros: browser(473), email(349), schedule_job(343), bot_manage(329),
  update_job(312), self_dev(305), svg_design(299), log_search(295),
  tool_eval(277), mission_board(272), db_query(256), mcp_connect(255).

Catatan jujur: ini estimasi payload `tools/list` atas toolset default
workspace (bukan beban kerja produksi representatif — itu keputusan
operator); `tiko bench` end-to-end butuh provider LLM aktif dan belum
dijalankan. Item docs/63 §3 tetap terbuka dengan catatan kemajuan ini.

## 6. Checklist

- [x] `WhatsAppGateway.sendAudio` + LRU voice via parseWebhook + wiring
      adapter reply (agentd) — default off.
- [x] `DiscordGateway` attachment audio + deteksi voice `MESSAGE_CREATE` +
      wiring agentd — default off.
- [x] 10 test baru; suite gateway 586 lulus.
- [x] `tiko token-baseline` dijalankan; angka tercatat §5 (deterministik).
- [ ] `tiko bench` pada beban kerja representatif + subset LongMemEval
      (GAP-6) + dataset distilasi pertama (GAP-7) — butuh provider LLM
      aktif / data produksi (tugas operator).
