# AGENTS.md — Panduan untuk AI Agent yang Bekerja di Repo Ini

Panduan ini untuk agent coding (dan manusia) yang ingin berkontribusi pada
Tiko-Agent: autonomous AI agent berbahasa Dart, terinspirasi Hermes Agent
(Nous Research), dijalankan via CLI `tiko`.

## Struktur Monorepo

Dart pub workspace (satu `pubspec.lock` di root, semua paket saling
tergantung via `path:`):

- `apps/tiko` — CLI utama (`bin/tiko.dart`, entry point semua perintah).
- `packages/agent_core` — orkestrator, compactor, eval harness, agent team.
- `packages/agent_providers` — LLM provider (OpenAI, Anthropic, mock, dll).
- `packages/agent_tools` — tool + MCP (`lib/src/mcp/`: stdio + HTTP); jumlah
  tool terekspos di-audit berkala — angka terkini & metodologi lihat
  `docs/62-SDK-PUBLIK-2026-12.md` (audit wiring 166 tool) dan riwayat
  `docs/23-AUDIT-SOURCE-MAP-2026-11-30.md`; jangan mengutip angka statis di
  sini.
- `packages/agent_memory` — memori bi-temporal, FTS, RAG, plugin memori.
- `packages/agent_security` — prompt guard, secret store, SSRF guard.
- `packages/agent_gateway` — channel Telegram/WhatsApp/voice.
- `packages/agent_scheduler`, `agent_calc`, `prediksi`, `simpul_core`,
  `tiko_tui` — scheduler, kalkulasi, prediksi, UI.
- `packages/tiko_runtime` — wiring runtime: config, benchmark suite,
  session/lock, observability.
- `docs/` — dokumen bernomor `NN-JUDUL-TANGGAL.md`; `docs/00-INDEX.md`
  adalah peta status fitur (jaga tetap jujur).
- `scripts/` — audit & tooling CI (`audit_empty_catch.py`, `verify_deps.py`).

## Environment

- Dart SDK ^3.8.0 (Flutter opsional untuk tooling):
  `export PATH="/workspace/flutter/bin:$PATH"` (sandbox).
- Setelah mengubah dependensi: `dart pub get` di root (workspace penuh).

## Perintah Verifikasi (wajib sebelum commit)

Jalankan per paket yang disentuh — workspace tidak punya satu perintah test
global:

```sh
dart analyze --fatal-warnings   # di root paket yang diedit
dart test                       # di paket yang punya test
python3 scripts/audit_empty_catch.py .   # dari root repo → harus PASS
```

- `dart analyze --fatal-warnings` harus bersih (0 issue) di setiap paket.
- Semua catch kosong WAJIB diberi marker `// best-effort` (atau tangani
  errornya); audit script akan gagalkan CI tanpa marker.
- Test harus deterministik: waktu di-inject, tanpa jaringan, fixture in-repo.

## Konvensi Kode

- **Fail-closed**: operasi berisiko (file path, network, secret, native FFI)
  gagal tertutup dengan pesan jelas, tidak fallback diam-diam. SSRF guard,
  `PathSafety`, dan pinned HTTP client adalah pola rujukan.
- **Secrets hanya dari env** (`TIKO_*`); tidak pernah di-hardcode atau
  ditulis ke file konfigurasi.
- **Additive-only**: tambah fitur/field baru tanpa membreak API publik
  paket lain; JSON output report harus null-tolerant (field baru boleh
  null/hilang).
- **Dependensi baru diperbolehkan bila memang dibutuhkan** dan tidak
  bertentangan dengan fitur/algoritma yang sudah ada; pin via
  `pubspec.lock` dan lintas gerbang supply-chain (`scripts/verify_deps.py`).
  Frasa "tanpa dependensi baru" di dokumen fitur lama adalah deskripsi
  historis implementasinya, bukan larangan berkelanjutan (docs/82 §8).
- **Komentar & dokumen berbahasa Indonesia**; jujur — tidak klaim "done"
  untuk yang belum diimplementasikan; batasan dicatat eksplisit.
- Marker `// best-effort` hanya untuk pengecualian yang memang sengaja
  diabaikan (parse baris korup, cleanup); bukan untuk menyembunyikan bug.

## Benchmark & Eval

- Harness agregat: `tiko eval suite` (packages/tiko_runtime/
  `lib/src/benchmark_suite.dart`) — section SWE-bench subset, tool-use
  API-Bank, RAG golden Q&A, GAIA-style exact-match (`--gaia`),
  tau2-style tool-policy (`--tau2`). Error per-section fail-soft.
- Gerbang regresi pasca-training: `--baseline report.json` (exit 1 bila
  metrik turun / section hilang). Metrik dibandingkan tercantum di
  `compareSuiteReports` — tambahkan metrik baru ke daftar itu.
- Harness benchmark sengaja BUKAN tool LLM (memanggil `chatWithStatus`
  bersarang pada SessionLock yang tidak re-entrant) — jangan wire ke host.

## Git & PR

- Branch kerja: `vibe/<slug>-<suffix>` dari `main`; PR draft via `gh`.
- Commit kecil dan fokus, pesan berbahasa Indonesia dengan konvensi
  conventional-commits (`feat(bench): ...`, `fix(security): ...`,
  `docs: ...`).
- PR harus lulus: analyze bersih, test hijau, audit empty-catch PASS.

## Dokumentasi

- Fitur baru wajib tercatat di `docs/00-INDEX.md` (status jujur).
- Dokumen bernomor berikutnya: `docs/NN-JUDUL-TANGGAL.md`; lihat
  `docs/24-BENCHMARK-LANDSCAPE-2026-12.md` sebagai contoh dokumen riset.
