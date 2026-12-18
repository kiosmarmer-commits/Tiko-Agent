# Arsip kode legacy

Folder ini menampung kode yang sudah tidak aktif dikembangkan dan **bukan
bagian workspace pub** (`pubspec.yaml` root tidak lagi mencantumkannya),
tidak dianalisis/di-test CI, dan tidak dikompilasi oleh `install.sh`.

## `agent_cli/`

CLI client lama untuk agentd. Seluruh fungsinya sudah diserap `apps/tiko`
(mode daemon: `tiko daemon` + chat REPL streaming SSE, progress tool, trace,
dan cancel WebSocket). Diarsipkan pada Desember 2026 hasil audit UI/UX
(P2.8) supaya permukaan build dan rilis tetap kecil.

Jika masih perlu dijalankan: masuk ke foldernya, buat workspace sendiri
(`dart pub get` dengan path dependency yang disesuaikan), lalu compile
manual. Tidak ada jaminan kompatibilitas dengan API agentd terkini.

## `patches-2026-11/`

Dua patch tanggal 2026-11-20 (`builtin-search-keys`,
`parallel-web-search`) yang isinya sudah ter-aplikasi penuh ke
`packages/agent_tools` (verifikasi: `parallelApiKey` dkk. ada di
`builtin.dart` dan `web_search.dart`) — disimpan hanya sebagai rekam
historis.

## `echo_demo/`

Demo MCP server kecil (`run.py` + `tool.json`) tanpa referensi di kode,
test, CI, maupun docs. Contoh pendaftaran tool MCP yang aktif dipakai
dokumentasi kini memakai `tools/mock_mcp_server`.
