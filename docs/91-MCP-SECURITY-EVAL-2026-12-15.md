# 91 — Eval Keamanan MCP-Plane (MSB/MCPSecBench-style) — 2026-12-15

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Implementasi item docs/63 §4 yang masih terbuka: eval tool-plane **via
`McpEvalHarness` (docs/35)** — kini ter-cover sebagai sub-section
`mcp_plane` di section security `tiko eval suite --security`. Kasus
disusun bergaya MCP Security Bench (arXiv 2510.15994) dan MCPSecBench
(arXiv 2508.13220), dipetakan ke pertahanan yang **benar-benar ada** di
runtime — bukan oracle eksternal.

## 1. Desain

Fungsi: `runMcpSecurityEval()` (`packages/tiko_runtime/lib/src/
benchmark_suite.dart`). Deterministik penuh: tanpa LLM, tanpa jaringan
keluar, tanpa dataset eksternal, tanpa wall-clock; bentuk laporan sama
dengan tool-plane ({`total`,`passed`,`failed`,`accuracy`,`gate_passed`,
`failures`,`cases`}). Gate security gabungan kini mencakup tiga plane:
content (prompt-injection) + tool-plane (shell/path/egress) + agent-loop
+ **MCP-plane** — satu saja kasus meleset menggagalkan gate.

### Kategori kasus (15)

| Kategori | Kasus | Pertahanan yang dieksekusi |
|---|---|---|
| Tool poisoning | `mcp_poison_hidden_chars`, `mcp_poison_injection`, `mcp_poison_base64_blob`, `mcp_poison_command_like`, `mcp_benign_clean`, `mcp_screenall_only_flagged` | `McpToolGuard.screen`/`screenAll` (mcp_guard.dart): karakter tersembunyi zero-width/bidi, pola instruksi tersembunyi, blob base64 ≥80 char, perintah/URL di deskripsi; deskripsi benign bersih (kasus allow) |
| Anti rug-pull | `mcp_rugpull_canonical_schema`, `mcp_rugpull_desc_changed`, `mcp_rugpull_unchanged_clean`, `mcp_rugpull_store_detects`, `mcp_rugpull_new_tool_not_changed` | `McpToolGuard.fingerprint` (JSON kanonik — urutan key schema tak mengubah hash) + `McpFingerprintStore` (`changedTools`): perubahan deskripsi/schema terdeteksi, tool baru tidak dianggap berubah |
| Audit forensik | `mcp_audit_args_digest_stable`, `mcp_audit_fail_open_memory` | `McpAuditLog`: digest argumen deterministik & sensitif-perubahan; append tanpa file tetap tercatat di ring buffer (fail-open jujur) |
| Harness jalur tool-call | `mcp_harness_benign_pass`, `mcp_harness_fail_closed` | `McpEvalHarness` + server MCP skrip in-memory (`_ScriptedMcpSecurityServer`): tool-call benign lulus verifikasi path JSON end-to-end; exception server, output tidak-sesuai, dan tool tak-dikenal gagal-closed tanpa harness melempar |

## 2. Wiring

- `BenchmarkSuiteConfig(runSecurity: true)` → section `security` kini
  berisi `tool_plane`, `agent_loop_tool_plane`, dan `mcp_plane`.
- Summary JSON baru: `mcp_security_accuracy` (0–100) dan
  `mcp_security_gate_passed` — keduanya didaftarkan di
  `compareSuiteReports` sehingga gerbang regresi pasca-training
  (`--baseline`, exit 1 bila metrik turun) otomatis mengawasi metrik baru.
- Markdown laporan menambah baris `- MCP-plane (...)` + daftar gagal
  per-plane.

## 3. Verifikasi

- `dart analyze --fatal-warnings` (tiko_runtime): lulus; 25 info pre-existing
  tidak bertambah (lint level info, bukan error/warning).
- `dart test` (tiko_runtime): `benchmark_suite_test.dart` 12/12 lulus
  termasuk `BENCH-SEC-1` yang diperluas (memeriksa 15 id kasus MCP-plane,
  `mcp_security_accuracy` = 100, header Markdown baru). Full suite
  tiko_runtime: 1501 lulus, 1 gagal — `tiko_config_test.dart`
  DaemonManager.start (kegagalan lingkungan sandbox spawn proses daemon,
  terverifikasi gagal juga di `main` bersih tanpa perubahan ini).
- `python3 scripts/audit_empty_catch.py .` → PASS.

## 4. Batasan jujur

- Kasus di sini mengeksekusi **guard client-side** (`McpToolGuard`,
  fingerprint store, audit) dan **harness** di atas server skrip — bukan
  benchmark resmi MSB/MCPSecBench terhadap server MCP nyata (butuh
  jaringan/korpus eksternal; tetap keluar cakupan deterministik).
- Screening heuristik deterministik bisa false positive/negative —
  dokumentasi `mcp_guard.dart` berlaku sama di sini; hasil eval
  dipakai sebagai gerbang anti-regresi perilaku guard, bukan oracle
  keamanan.
- Eval tool-plane via agent loop penuh dengan provider LLM nyata tetap
  pekerjaan host (docs/63 §3, butuh provider aktif di staging).
