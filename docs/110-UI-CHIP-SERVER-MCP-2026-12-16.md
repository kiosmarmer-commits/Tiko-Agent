# 110 — Chip Server MCP pada Strip Proses

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-16 · Status: Implemented · Bahasa: Indonesia

Bagian 2 dari 2 audit animasi siklus agent. Fokus: koneksi ke server MCP
(batas kepercayaan lintas proses) kini terlihat di UI memakai data nyata
dari frame yang sudah ada — tanpa frame daemon baru.

## 1. Derivasi id server dari nama tool (best-effort)

Runtime mendaftarkan tool MCP dengan nama `mcp_<serverId>_<suffix>`
(registry_mcp.dart). `mcpServerIdFromToolName` memecah nama ini menjadi id
server. Batasan jujur: id server dan nama tool sama-sama boleh mengandung
underscore (pola id `^[a-z][a-z0-9_-]{0,31}$`), jadi heuristik mengambil
segmen sampai underscore pertama — id yang mengandung underscore bisa
terpotong. Nama tanpa suffix (mis. `mcp_connect`) atau bukan MCP → null
(fail-open, chip tidak tampil).

## 2. Chip server saat tool MCP berjalan

Saat fase tool dan tool aktif adalah MCP, strip proses menampilkan chip
pills `server <id>` (`chatMcpServer`) dengan dot statis berwarna aksen.
Transisi antar server (tool paralel/gantian) memakai crossfade
`AnimatedSwitcher` (durasi `TikoMotion.durationSm`, Duration.zero saat
reduce-motion). Chip hanya muncul untuk server nyata — tidak ada simulasi
koneksi.

## 3. Sublabel server pada ringkasan turn

Baris ringkasan turn untuk tool MCP kini menampilkan dot sukses/error
(warna dari `is_error` nyata frame `chat.tool`) + label server — jejak
server mana yang gagal terbaca tanpa membuka detail.

## 4. Yang sengaja tidak dibuat

Health dot pada daftar server (plugin manager) dan tail output live tool
membutuhkan frame daemon baru (`mcp.health` / `toolOutput`). Tidak
dipalsukan dengan data simulasi; didokumentasikan sebagai kandidat saat
runtime menambah frame tersebut.

## Verifikasi

- `flutter analyze` agent_flutter & tiko_widgets: 0 issue.
- `flutter test` agent_flutter: 659 passed (4 tes baru
  `mcp_server_chip_test.dart`: chip tampil dgn id nyata, fail-open tool
  non-MCP, heuristik nama tanpa suffix, sublabel ringkasan sukses/error).
- `flutter test` tiko_widgets: 70 passed.
- Key l10n baru `chatMcpServer` (en: "MCP server {id}", id: "server MCP
  {id}"); file generated di-regenerasi build dan tidak di-commit.
