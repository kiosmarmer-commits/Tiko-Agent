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
