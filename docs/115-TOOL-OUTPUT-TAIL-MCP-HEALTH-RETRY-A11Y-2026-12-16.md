# 115 — Ekor Output Tool, Health MCP, Retry, dan Aksesibilitas Dot Status

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-16 · Status: Implemented · Bahasa: Indonesia

Gabungan tiga utas: (1) ekor output tool yang sebelumnya kandidat menggantung
dari docs/110, (2) endpoint health server MCP, (3) aksesibilitas indikator
status. Prinsip tetap sama: hanya data nyata dari runtime, tanpa simulasi,
animasi hanya mengikat perubahan status nyata.

## 1. Ekor output tool (`output_tail`, docs/110 → tuntas)

Kandidat docs/110 "tail output live tool" akhirnya dibuat end-to-end dengan
data nyata:

- **agent_core**: `ToolCallTrace` bertambah field opsional `outputTail` +
  helper `toolOutputTail(content)` — mengambil maks
  `toolOutputTailMaxChars` (400) karakter TERAKHIR dari hasil tool yang SUDAH
  disanitasi `ContentSanitizer.toolResult` (data yang sama yang dilihat
  model, bukan output mentah; prefix `…` menandai terpotong). Di agent loop,
  sanitasi hasil dipindah SEBELUM trace dibangun agar tail konsisten dengan
  konteks LLM. Empty → null (JSON ramping).
- **tiko_runtime**: `TurnInspector.recordTool` + `RunStep` menerima
  `outputTail` — halaman Runs kini menampilkan ekor output per langkah tool.
  `remote_client` merelay `output_tail` dari frame SSE `chat.tool`
  (fail-open: daemon lama tanpa field tetap jalan).
- **agentd**: frame WS `chat.tool` menyertakan `output_tail` bila ada.
- **Flutter**: widget reusable `ToolOutputTail` (dilipat 2 baris, ketuk untuk
  membuka penuh — dapat diseleksi; `AnimatedCrossFade`
  `TikoMotion.durationSm`, `Duration.zero` saat reduce motion) dipasang di
  ringkasan turn (strip proses) dan detail run. `RunStepEntry` mem-parsing
  `output_tail` fail-open.

Batas jujur: tail hanya muncul untuk tool yang hasilnya berupa teks dan
lolos sanitasi; tidak ada tail live per-token (frame `chat.tool` baru terkirim
saat tool selesai) — indikator proses tetap dari frame yang ada.

## 2. Health server MCP (`GET /v1/mcp/health`)

Endpoint read-only di gateway dengan callback `mcpHealthProvider`
(501 `not_implemented` bila null; agentd meng-wire ke `rt.mcpSnapshot()` —
status loader nyata: ready/failed/invalid/disabled/empty + detail + jumlah
tool). Flutter menyediakan `fetchMcpHealth()` + `AgentRepository.mcpHealth()`
untuk klien non-GUI/SDK. Selain itu, `HttpAgentRepository.pluginsTools()`
memanggil health endpoint dan mengganti field `mcp` pada snapshot plugin saat
admin refresh; bila endpoint tidak tersedia, snapshot `mcp` dari
`GET /v1/plugins` dipertahankan sebagai fallback. Di plugin manager, daftar
server config membuka ringkasan health — StatusDot + hitungan per kategori
(`_McpHealthSummary`) dari status loader snapshot, bukan data simulasi.

## 3. Retry eksplisit kirim pesan

Kegagalan kirim pesan di composer kini memakai `showResultSnack` dengan aksi
"Retry" (kirim ulang teks yang sama; lampiran belum dibersihkan pada jalur
gagal sehingga ikut terkirim ulang). Tanpa replay otomatis — kebijakan
anti-double-send yang sudah ada tetap (error bubble + tombol retry per pesan
sudah ada dari C4).

## 4. Aksesibilitas: StatusDot tidak warna-saja (WCAG 1.4.1)

`StatusDot` bertambah `semanticLabel` opsional: saat diisi, dot dibacakan
screen reader (`Semantics`); saat null dot dikecualikan dari semantik
(dekoratif — berdampingan teks yang sudah menjelaskan status, pola semua
call-site saat ini). Audit kontras teks muted normal-mode dihitung ulang:
4.7–7.5:1 terhadap surface — sudah di atas ambang AA, tidak diubah.

## Yang sengaja tidak dibuat

- Tail live streaming output tool (butuh frame progres baru per-chunk; nilai
  tambah kecil dibanding biaya frame).
- Timer polling `/v1/mcp/health` terpisah di GUI tidak ditambahkan; health
  digabungkan dalam alur `pluginsTools()` saat admin refresh yang sudah ada,
  dengan fallback ke snapshot plugin bila endpoint gagal.

## Verifikasi

- `dart test` agent_core 846 passed; tiko_runtime 1514 passed (+1 skip);
  agent_gateway 588 passed.
- `flutter test` tiko_widgets 72 passed; agent_flutter 675 passed.
- `flutter analyze` agent_flutter & tiko_widgets: 0 issue; `dart analyze`
  agent_gateway/agentd/tiko_runtime: 0 error & 0 warning.
- `python3 scripts/audit_empty_catch.py .` PASS.
- Key l10n baru: `toolOutputLabel`, `mcpHealthSummaryReady/Failed/Other`
  (en + id); file generated di-regenerasi build dan tidak di-commit.
