# 132 — Agentic reliability, observability, dan guardrails

> **Status HEAD:** implemented pada source dan test deterministik Dart. Flutter console sudah di-wire dan job Flutter CI pada basis `main` lulus; physical-device QA tetap host-only.

## 1. Ruang lingkup

Tiga lapisan reliability ditambahkan tanpa menulis ulang agent loop:

1. `AgentRunStore` menyimpan run, checkpoint, trace, keputusan guardrail, dan evaluasi secara atomik di `<dataDir>/agentic/runs.json`.
2. `PlanExecutePipeline` dapat melanjutkan state plan-execute yang tersimpan. Chat biasa hanya dapat direplay dari input tersimpan yang dibatasi/disanitasi; tidak ada klaim resume mid-loop untuk chat arbitrer.
3. `AgentGuardrailPipeline` menyatukan input, output, tool-result, dan permission decisions dengan metadata yang dibatasi dan disanitasi.

Run inspector lama (`GET /v1/runs`) tetap tersedia. Halaman Flutter **Runs** kini juga menampilkan snapshot agentic, trace, guardrail, evaluasi, serta aksi resume/replay yang sesuai dengan jenis run.

## 2. Penyimpanan dan semantik run

Store menggunakan tulis temporary-file lalu rename. Ukuran file dibaca dibatasi 4 MiB; jumlah run, trace per run, guardrail, dan evaluasi dibatasi. Store yang corrupt/tidak dapat dimuat menolak operasi baru, dan write failure diteruskan ke caller serta terekam sebagai `persistence_error`; run yang gagal dibuat tidak ditinggalkan sebagai status berjalan palsu. Chat tetap best-effort bila pembuatan run awal gagal, tetapi resume/replay langsung melalui runtime ditolak fail-closed selama store belum persisten agar checkpoint in-memory tidak disalahartikan sebagai state durable.

Jenis run:

| Kind | Resume | Replay |
|---|---|---|
| `plan_execute` | Melanjutkan `PlanExecutePipelineState` dari checkpoint, termasuk langkah yang sudah selesai, replan, dan verifikasi | Ditolak; gunakan resume |
| `chat` | Ditolak karena tidak ada checkpoint mid-loop yang aman | Menjalankan input tersimpan (bounded/redacted) sebagai run baru dengan `replay_of` menunjuk run sumber |

`/plan-execute-resume <run_id>` tersedia sebagai shortcut CLI. REST resume/replay memakai callback runtime yang sama. Run history bukan exactly-once execution log; side effect eksternal tetap memerlukan idempotensi di sink masing-masing.

## 3. REST API

Semua endpoint menggunakan autentikasi daemon yang sama:

| Method | Path | Tujuan |
|---|---|---|
| GET | `/v1/agentic/runs` | Snapshot runs, active/recent, guardrails, evaluations, dan error persistence |
| GET | `/v1/agentic/runs/{id}` | Detail satu run |
| POST | `/v1/agentic/runs/{id}/resume` | Resume checkpoint plan-execute |
| POST | `/v1/agentic/runs/{id}/replay` | Replay run chat dengan linkage `replay_of` |

Callback yang tidak dikonfigurasi menghasilkan `501`; run yang tidak ditemukan menghasilkan `404`; resume/replay yang tidak kompatibel menghasilkan `409`.

## 4. Guardrail contract

| Stage | Titik wiring | Perilaku |
|---|---|---|
| input | `_chatWithStatusCore` melalui `AgentGuardrailPipeline.input` | `PromptGuard` memblokir injection berisiko tinggi/kritikal dan menerapkan sanitized text bila tersedia |
| output | jawaban chat dan plan-execute melalui `AgentGuardrailPipeline.output` | `OutputRail` meredaksi secret/PII dan memblokir output berisiko kritikal |
| tool | `AgentGuardrailToolExecutor` sebelum hasil tool masuk loop berikutnya | Tool result diperiksa untuk injection dan output sensitif; hasil berisiko diblokir atau disanitasi |
| permission | `AgentGuardrailPermissionGate` di sekitar gate produksi | Verdict gate tidak diubah; keputusan dicatat sebagai `allowed`, `needsConfirm`, atau `denied` |

Decision yang disimpan tidak memuat excerpt finding, raw prompt, raw tool result, atau credential. Rule ID, stage, action, tool, run/session ID, dan reason yang sudah diredaksi dipakai untuk observability. Approval broker dan policy gate tetap menjadi sumber otorisasi; wrapper ini tidak memberi bypass.

## 5. Evaluasi dan console

`AiGovernanceManager` memiliki callback opsional `onEvaluation`. Runtime meneruskannya ke `AgentRunStore.addEvaluation`, sehingga evaluasi yang dicatat melalui CLI maupun REST governance juga muncul di console agentic. Governance file tetap sumber utama; mirror adalah best-effort.

Flutter `RunsPage` menerima `agentSnapshot` secara opsional agar widget lama dan daemon lama tetap kompatibel. Kegagalan memuat endpoint agentic tidak menyembunyikan run inspector lama. Resume/replay memakai timeout 130 detik karena approval dapat menunggu TTL broker.

## 6. Verifikasi

Pada branch kerja ini:

- focused OTLP, store, runtime, insights, eval gate, plan-execute, dan agentic REST tests lulus melalui `dart run` dengan Dart 3.13.4;
- focused Dart analyze tidak menemukan error/warning baru; diagnostik info yang tersisa berasal dari kode pre-existing;
- `git diff --check`, audit empty-catch, dan paritas docs index lulus;
- runner `dart test` di sandbox hang sebelum mengeksekusi suite, sehingga full-suite dan CI branch harus diverifikasi sebelum merge; tidak ada klaim full-suite lokal.

Flutter CI pada basis `main` lulus untuk analyze/test/build. Widget dan physical-device QA untuk branch ini tetap diverifikasi melalui CI/host; resume chat mid-loop belum implemented.
