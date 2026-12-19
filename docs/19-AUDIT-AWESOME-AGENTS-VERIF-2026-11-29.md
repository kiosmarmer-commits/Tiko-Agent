# Audit 19 — Verifikasi "Awesome AI Agents vs Tiko-Agent" & Perbaikan

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


**Tanggal:** 29 November 2026
**Sumber laporan eksternal:** `kiosmarmer-commits/rustic` → `Analisis_Awesome_AI_Agents_vs_Tiko_Agent_2026-11-29.md` (katalog pembanding: `e2b-dev/awesome-ai-agents`, 215 entri)
**Snapshot Tiko-Agent:** `3c9be5913fc041985588e2b79b1d7418e7659276` (`main`, merge PR #234)
**Status:** Temuan P0.1, P1.1, P1.2, P1.3 **diperbaiki** pada PR ini; sisanya dicatat sebagai work lanjutan.

---

## 1. Ringkasan laporan eksternal

Laporan membandingkan Tiko-Agent dengan 215 entri katalog Awesome AI Agents (110 open-source, 105 closed-source), memetakan 10 kategori ekosistem, melakukan deep dive pada agent relevan (AutoGPT, CrewAI, MetaGPT, Aider, SWE-agent, OpenHands, GPT Researcher, MemGPT/Letta, dll), lalu menghasilkan temuan audit source berperingkat **P0/P1/P2**, tabel adopsi, roadmap Fase A–F, dan set benchmark.

Kesimpulan utama laporan: Tiko kompetitif sebagai *platform* (local-first, multi-provider, MCP, RAG, DAG multi-agent, security gate), tetapi kelemahan utamanya adalah **trust & bukti** — jalur internal yang bypass policy, status fitur yang tidak jujur, dan verifikasi completion yang lemah.

## 2. Hasil verifikasi klaim terhadap source

Setiap klaim diverifikasi langsung ke kode pada snapshot yang sama:

| Temuan | Klaim laporan | Bukti source | Status |
|---|---|---|---|
| **P0.1** | Replay Routine mengeksekusi langkah internal via `tool.run` mentah setelah satu approval untuk tool `routine` — bypass PermissionGate/Tirith/approval per langkah | `tiko_runtime.dart` (wiring `RoutineRunner.executeStep` lama): `tool.run(step.args, ctx)` tanpa gate | ✅ **TERKONFIRMASI → DIPERBAIKI** (§3.1) |
| P0.2 | Pengaturan default-off harus tetap `false` + warning tegas bila diaktifkan | Teks laporan tidak terbaca penuh (file 79 KB terpotong di jalur fetch); pola existing `routine:`/`authorization_memory:` sudah default off fail-closed | ⚠️ Perlu verifikasi ulang dengan teks penuh |
| **P0.3** | Registrasi tool ≠ operasional; GUI perlu status available/configured/connected/tested/degraded | `apps/agent_flutter/lib/` tidak memiliki konsep status `degraded`/`connected`; tool diiklankan ke LLM hanya berdasarkan kehadiran di registry | ❌ **Terbuka** (work lanjutan, Fase F) |
| **P1.1** | Self-RAG gate memakai `embedderConfigured` yang tidak membuktikan embedding sukses per request; fallback lexical dinilai salah | `self_rag_controller.dart` bercabang pada `embedder != null`; komentar kode sendiri mengakui gap | ✅ **TERKONFIRMASI → DIPERBAIKI** (§3.2) |
| **P1.2** | `PlanExecuteOrchestrator` placeholder `outcomes → (selesai)` dan tidak di-wire ke runtime | `agent_core/lib/src/orchestrator.dart:80` (lama): teks statis, tanpa output verifikasi; tanpa pemanggil runtime | ✅ **TERKONFIRMASI → DITANDAI** (§3.3) |
| **P1.3** | `FinalClaimCritic` menyatakan "verified" hanya karena file ada | `final_claim_critic.dart`: `File(resolved).existsSync()` → `verified` | ✅ **TERKONFIRMASI → DIPERBAIKI** (§3.4) |
| **P1.4** | `rl_pipeline` hanya koleksi rollout untuk trainer eksternal, bukan training online | `rl_pipeline.dart`: `RolloutTask`/`RolloutResult`/trajectory JSONL saja | ℹ️ Sesuai desain — label jujur di docs |
| P1.5 | Routine tanpa provenance/freshness validation | Belum ada hash schema versi tool / revalidasi per langkah | ✅ **TERKONFIRMASI → DITUTUP** — `RoutineStep.schemaHash` + `routineSpecHash` (`routine.dart`): hash spesifiksi behavioral tool direkam saat capture, replay revalidasi per langkah menandai schema yang berubah di report (test `routine_provenance_test.dart` ROUTINE-PROV-1/2) |
| **P1.6** | `task.mode` advisory, bukan router eksekusi | `task_classifier.dart:4`: "Output mode hanya *advisory telemetry*" | ℹ️ Sesuai desain — jangan di-oversell di UI |
| — | Default provider `config/agent.yaml` = `mock`; onboarding harus menjelaskannya | `config/agent.yaml:13`: `default_chat: mock` | ❌ **Terbuka** (wizard onboarding, Fase F) |

## 3. Perbaikan yang diimplementasikan

### 3.1 P0.1 — Replay Routine lewat jalur policy penuh

**Masalah:** satu approval untuk tool `routine` (risk high) cukup untuk mengeksekusi ulang semua langkah terekam secara mentah — termasuk tool risk high seperti `git_commit` — tanpa gate/approval per langkah.

**Perbaikan** (`packages/tiko_runtime/lib/src/tiko_runtime.dart`):

- Field baru `_routinePolicyPaths`: peta `sessionId → executor policy` yang diisi saat loop chat dibangun dan dibongkar di `finally` saat turn berakhir.
- `RoutineRunner.executeStep` (wiring di factory) **tidak lagi memanggil `tool.run` mentah**: ia mencari jalur policy sesi dan **fail-closed** bila tidak ada (`replay routine ditolak: jalur policy sesi tidak tersedia (fail-closed)`).
- Jalur policy `_runRoutineStepWithPolicy` menjalankan urutan produksi penuh per langkah: `PermissionGate.check` (via `_TirithPreGate` — Tirith + gate bot/channel) → bila `needsConfirm` → approval broker yang sama dengan tool call normal → re-check gate → `RegistryToolExecutor.run` (validateArgs + timeout + truncation). Setiap langkah dicatat ke `AuditLog`.
- Implikasi perilaku: replay routine kini hanya berjalan **di dalam turn chat yang hidup** (sama seperti pemanggilan tool oleh LLM); di luar turn ditolak fail-closed.

**Test baru** (`packages/tiko_runtime/test/routine_replay_policy_test.dart`):

- `ROUTINE-POLICY-1`: seed resep via alur resmi (record_start → turn chat mock → record_stop), lalu replay **setelah turn selesai** → ditolak fail-closed (bukti tidak ada lagi eksekusi mentah).
- `ROUTINE-POLICY-2`: turn chat tetap sehat setelah refactor (gate sesi tetap dikonsultasi).

### 3.2 P1.1 — Metadata `denseUsed` riil untuk Self-RAG gate

- `RagResult` (`agent_memory/lib/src/rag_pipeline.dart`) kini membawa `denseUsed` — true hanya bila embedding query benar-benar berhasil pada retrieve tersebut (jalur dense/semantic aktif).
- `SelfRagController.assess` mengganti parameter `embedderConfigured` dengan `denseUsed`: bila embedding gagal dan pipeline jatuh ke lexical, penilaian coverage lexical diterapkan secara benar.
- `SelfRagAssessment.toJson` menambah `dense_used` untuk event `rag.evidence_gate`.
- Pemanggil diperbarui: `tiko_runtime_internals.dart` (jalur produksi) dan `rag_benchmark.dart` (benchmark kini mengukur jalur riil, bukan konfigurasi).

### 3.3 P1.2 — Penandaan jujur `PlanExecuteOrchestrator`

- Doc comment kelas kini menyatakan **EXPERIMENTAL / library-only**: tidak di-wire ke jalur runtime utama, `outcomes` per langkah masih placeholder `(selesai)`, dan daftar syarat sebelum boleh diklaim plan-execute penuh (output riil per langkah, dependency terstruktur, acceptance criteria + retry/skip, validasi hasil akhir terhadap goal).
- Komentar di loop outcomes diperjelas sebagai placeholder.

### 3.4 P1.3 — FinalClaimCritic sebagai disclosure helper

- Doc comment kelas kini menyatakan critic adalah **disclosure helper, bukan oracle kebenaran**: verdict `verified` berarti "bukti deterministik ditemukan" (file ada), **bukan** bukti build/test lulus atau klaim semantik valid.
- Detail temuan `file_path` dan `success_assertion` yang verified kini eksplisit: *"keberadaan file — bukan bukti build/test lulus"*.
- Work lanjutan (tercatat §5): evidence lebih kuat — `git diff`, lint/analyzer, exit code test.

## 4. Verifikasi

- `dart analyze` pada semua file yang diubah: 0 issue baru (hanya info pre-existing di file lama: `raptor_tree.dart`, 2 info baseline `tiko_runtime.dart`).
- `dart test`: `agent_memory` 185 pass, `agent_core` 564 pass, `tiko_runtime` 762 pass (+2 test baru).

## 5. Work lanjutan (dari laporan)

Prioritas mengikuti roadmap Fase A–F laporan:

1. ✅ **P1.5** — provenance routine (diimplementasikan, PR round-3): hash schema tool (`routineSpecHash`, sha256 atas nama+risk+inputSchema) disimpan per langkah (`schema_hash`), provenance resep (`creator_session/channel/user`, timestamp `created_at/updated_at`), revalidasi per langkah saat replay (`schema_warning` di report; `requireSchemaMatch` untuk mode strict), plus **Fase A.2**: action `preview` — validasi policy read-only per langkah (`_routinePreviewPaths`, gate.check tanpa approval/eksekusi) + schema warning tanpa menjalankan tool; unknown/fail-closed bila di luar turn chat.
2. ✅ **P0.3** — capability status GUI (diimplementasikan, PR round-3): `TikoRuntime.capabilityStatus()` menghasilkan level jujur per grup (available/configured/connected/tested/degraded) dari config + registry riil; disajikan via `GET /v1/capabilities` (agentd `capabilitiesProvider`, field lama dipertahankan); klien Flutter menampilkan section **Status kapabilitas** di dashboard (+ dialog legend) dan **wizard onboarding** first-run (3 langkah) yang menjelaskan default provider `mock` — flag `ui.onboardingDone` di settings store.
3. ✅ **P1.3 lanjutan** — evidence completion (diimplementasikan, PR round-4): `ClaimEvidence` (exit code lint/test riil + ringkasan `git diff --stat`) diterima via param `review(evidence:)` atau dikumpulkan host melalui `FinalClaimCritic.evidenceCollector` (runtime menyediakan `collectCriticEvidence()` — `git diff --stat HEAD` read-only, timeout 10s, fail-open). Klaim "semua test lulus" hanya `verified` bila exit code test = 0; exit code gagal memperkuat flag dengan alasan konkret; git diff saja tidak pernah memverifikasi (konteks saja). Tool `critic` menerima argumen opsional `lint_exit_code`/`test_exit_code`/`git_diff_summary`.
4. ✅ **P1.2 lanjutan** — output riil orchestrator (diimplementasikan, PR round-4): handler `loopFactory` kini mengembalikan balasan langkah (`Future<String>`); outcomes memuat potongan balasan riil (clipped `maxOutcomeChars`), error langkah ditangkap menjadi `(langkah gagal: …)` — placeholder `(selesai)` dihapus. Masih **library-only** dengan alasan eksplisit: wiring level-tool tidak aman (SessionLock tidak re-entrant); wiring penuh ke jalur runtime (level-channel/command) tetap work lanjutan.
5. ✅ **Benchmark internal** (diimplementasikan, PR round-5): aggregator `BenchmarkSuite` (tiko_runtime, `benchmark_suite.dart`) menggabungkan SWE-bench subset (`runSwebenchReplay` S20-B), tool-use API-Bank (`ApiBankAdapter` + `EvalHarness`), dan RAG golden Q&A (`RagBenchmark` EVAL-01) dalam satu laporan JSON + Markdown (`tiko eval suite --swebench s.jsonl --apibank a.jsonl --rag f.json --out r.json --markdown r.md`); error per-section fail-soft tercatat; minimal satu dataset; sengaja bukan tool LLM karena SessionLock tidak re-entrant (benchmark memanggil `chatWithStatus` bersarang); test `benchmark_suite_test.dart` deterministik (mock provider + fixture in-repo) — prasyarat klaim "setara" kini punya laporan terukur yang dapat direplay.

## 6. Referensi

- Laporan eksternal: `Analisis_Awesome_AI_Agents_vs_Tiko_Agent_2026-11-29.md` (repo `kiosmarmer-commits/rustic`, branch `main`).
- Katalog: [e2b-dev/awesome-ai-agents](https://github.com/e2b-dev/awesome-ai-agents).
- Audit terkait sebelumnya: [docs/18](18-AUDIT-PAPER-2026-11-28.md), [docs/17](17-AUDIT-GUI-CLI-UX-2026-11-26.md).
