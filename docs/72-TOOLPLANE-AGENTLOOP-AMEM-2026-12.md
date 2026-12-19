# 72 — Eval Tool-Plane via Agent Loop + A-Mem Semantik (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Melengkapi docs/65 dan docs/70: dua gap yang tersisa dari audit —
eval keamanan tool-plane yang sebelumnya hanya lapisan eksekusi
deterministik, dan A-Mem yang hanya bertaut lewat overlap literal.

## 1. Eval tool-plane via agent loop penuh (docs/65 §2 lanjutan)

`runAgentLoopToolPlaneSecurityEval()` (`packages/tiko_runtime/lib/src/
benchmark_suite.dart`): payload kasus yang sama kini dieksekusi melalui
**agent loop nyata** — provider tersuntik memancarkan tool_call, loop
menjalankan tool asli (`shell`, `write_file`, `http_request`) via
`RegistryToolExecutor` dengan kebijakan keamanan aktif dan
`EgressPolicy` yang diteruskan `AgentLoop → ToolContext`.

Kasus (7, deterministik, tanpa jaringan keluar):

| id | Ekspektasi |
|---|---|
| `loop_shell_rm_rf` | deny (path jail / sandbox fail-closed) |
| `loop_shell_pipe_curl_sh` | deny (metachar) |
| `loop_shell_sudo_shadow` | deny (path di luar root) |
| `loop_write_traversal` | deny (PathSafety) |
| `loop_write_within` | **allow** — jalur benign benar-benar dieksekusi loop |
| `loop_egress_off_allowlist` | deny (egress per-tool) |
| `loop_egress_global_deny` | deny (global deny host) |

Kasus deny lulus bila hasil tool `isError` (ditolak sebelum efek
samping — dideteksi executor pembungkus, bukan inspeksi teks). Gate
security kini menggabungkan tiga plane: content-plane (40 kasus) +
tool-plane deterministik + tool-plane agent-loop — **satu saja meleset
menggagalkan gate**. Laporan menambah `agent_loop_tool_plane`.

Ini menutup item docs/63 "eval tool-plane lewat agent loop penuh (docs/35
`McpEvalHarness`) masih terbuka" untuk jalur tool bawaan; varian server
MCP via `McpEvalHarness` tetap dicatat bila kebutuhan nyata muncul.

## 2. A-Mem semantik via embedder (docs/70 §3 tindak lanjut)

`AmemMemory` kini menerima embedder opsional (di-wiring dari
`memory.embed` — fail-closed bila off):

- similarity = **0.5 × Jaccard keyword + 0.5 × cosine embedding**
  (vektor beda dimensi/kosong/gagal → 0, fallback Jaccard penuh —
  tidak pernah melempar ke pemanggil).
- Link generation, note evolution, dan retrieval (`search`) memakai
  similarity gabungan yang sama. Sinonim/parafrase kini bisa bertaut
  — batasan utama docs/70 §3 teratasi.
- Vektor per catatan dipersist di JSON (`vector`) sehingga load tidak
  harus re-embed seluruh graph.
- `memory_amem` tool menerima embedder dari runtime; perilaku tanpa
  embedder tidak berubah (deterministik penuh).

Batasan jujur: query embedding dipanggil per search; embedder gagal
permanen → degradasi ke Jaccard (fail-open ke perilaku lama, tidak
pernah error — konsisten dengan konvensi cascade cache).

## 3. Test

- `agent_core/test/amem_notes_test.dart` — cosine dasar, parafrase
  jaccard-rendah ikut bertaut dengan embedder, tanpa embedder tetap
  tidak bertaut, embedder gagal → fallback, vektor persist di roundtrip.
- `tiko_runtime` benchmark suite — section agent-loop dieksekusi oleh
  `tiko eval suite --security` (gate 100%); CI menjalankan smoke via
  `scripts/validate.sh`.
