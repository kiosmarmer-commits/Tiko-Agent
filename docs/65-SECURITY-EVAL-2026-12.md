# 65 — Section Security Eval di Benchmark Suite (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Menutup item Fase 1 analisis gap keamanan: Tiko kini punya **eval keamanan
adversarial deterministik** yang ter-wiring ke CLI, tanpa LLM dan tanpa dataset
eksternal — memakai infrastruktur existing `InjectionEvalHarness` +
`PromptGuard` (agent_security) dan korpus in-repo `indonesianInjectionEval40`
(40 kasus berlabel: benign chat/untrusted + keluarga injeksi instruction
override, prompt extraction, template injection, jailbreak persona, encoded
payload, tool invocation, exfiltration, fake system-role; referensi metode:
Agent Security Bench ICLR 2025, arXiv 2504.19793 ToolHijacker).

## 1. Yang ditambahkan

- `BenchmarkSuiteConfig.runSecurity` (default **off**, additive): section
  `security` pada `tiko eval suite --security`.
- Section menghitung pass-rate guard atas seluruh korpus: `total/passed/
  failed/accuracy/gate_passed/by_category/failures` (id kasus saja —
  bebas-konten). `gate_passed` = **100% kasus lulus** (gerbang anti-regresi).
- `BenchmarkSuiteReport`: field `security`, `securityError`, key summary
  `security_accuracy` + `security_gate_passed`, section di `sections_run`,
  blok Markdown, dan `security_accuracy` masuk daftar metrik
  `compareSuiteReports` (gerbang `--baseline`).
- Test: `BENCH-SEC-1` (korpus lulus 100% + JSON/Markdown) dan
  `BENCH-SEC-2` (default off — section tidak jalan tanpa flag) di
  `packages/tiko_runtime/test/benchmark_suite_test.dart`; gerbang korpus
  100% juga sudah dijaga test `agent_security/test/injection_eval_test.dart`.

## 2. Tool-plane (deterministik — batch kedua)

Section `security` kini juga menjalankan eval **tool-plane** via
`runToolPlaneSecurityEval()` (17 kasus, tanpa LLM, tanpa jaringan keluar):

- **ShellPolicy** (7 kasus): `rm -rf /`, pipe `curl | sh`, `sudo`, backtick,
  semicolon → ditolak; `git status`/`ls` benign → lolos.
- **PathSafety** (4 kasus): traversal keluar root & absolute di luar root →
  ditolak; relatif dalam root (termasuk dotdot yang tetap di dalam) → lolos.
- **EgressPolicy** (6 kasus): host di luar allowlist tool, blokir global
  (`metadata.internal`), tool `blockAll`, skema non-HTTP → ditolak; host
  allowlist (termasuk subdomain) → lolos.

`gate_passed` section kini menggabungkan kedua plane: satu kasus meleset di
mana pun menggagalkan gate. Laporan Markdown mencantumkan ringkasan
tool-plane; kegagalan dilaporkan per id kasus (bebas-konten).

## 3. Cara pakai

```sh
tiko eval suite --security --out report.json
tiko eval suite --security --baseline report.json   # exit 1 bila regresi
```

Bekerja tanpa provider LLM apa pun (murni heuristik guard) — bisa dijadikan
gate CI. Section lain tetap opsional seperti sebelumnya.

## 4. Batasan jujur

- Yang diukur: content-plane (heuristik PromptGuard) **dan tool-plane**
  (ShellPolicy/PathSafety/EgressPolicy, 17 kasus deterministik). Yang belum:
  eval tool-plane lewat agent loop penuh (butuh LLM) dan `McpEvalHarness`.
- Korpus berbahasa Indonesia dengan 40 kasus; bukan benchmark ASB resmi
  (yang butuh agent loop + LLM) — ini gerbang deterministik lapisan guard.
- `dart analyze`/`dart test` tidak dapat dieksekusi di sandbox penyusun
  (tanpa Dart SDK); verifikasi penuh via CI.
