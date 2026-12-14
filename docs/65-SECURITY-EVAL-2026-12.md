# 65 — Section Security Eval di Benchmark Suite (2026-12)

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

## 2. Cara pakai

```sh
tiko eval suite --security --out report.json
tiko eval suite --security --baseline report.json   # exit 1 bila regresi
```

Bekerja tanpa provider LLM apa pun (murni heuristik guard) — bisa dijadikan
gate CI. Section lain tetap opsional seperti sebelumnya.

## 3. Batasan jujur

- Yang diukur: **content-plane guard** (heuristik PromptGuard). Tool-plane
  (shell policy, PathSafety, SSRF/egress) diuji test unit masing-masing
  tetapi belum jadi section eval terpisah — menyusul bila dibutuhkan.
- Korpus berbahasa Indonesia dengan 40 kasus; bukan benchmark ASB resmi
  (yang butuh agent loop + LLM) — ini gerbang deterministik lapisan guard.
- `dart analyze`/`dart test` tidak dapat dieksekusi di sandbox penyusun
  (tanpa Dart SDK); verifikasi penuh via CI.
