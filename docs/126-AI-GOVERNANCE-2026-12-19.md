# 126 — AI Governance: Referensi, Kontrol, dan Runbook

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.

## Status HEAD — audit 2026-12-19

Kontrol governance draft tetap menjadi fondasi, bukan bukti governance formal. Risk register, inventory, incident/evaluation ledgers, CLI, dan API ada; monitoring produksi, retensi otomatis, ownership organisasi, dan compliance attestation masih partial. Status ringkas ada di [indeks](00-INDEX.md#status-audit-working-tree--2026-12-19).


Tanggal: 2026-12-19 · Status: **Implemented (draft controls); Partial untuk governance formal**

Dokumen ini menambahkan fondasi AI governance yang dapat diaudit tanpa
mengklaim sertifikasi, compliance, atau kesiapan produksi. Source code dan test
adalah sumber kebenaran. Artifact governance disimpan sebagai **draft** sampai
operator meninjau ownership, risiko, data flow, dan model yang dipakai.

## 1. Referensi eksternal

Referensi berikut dibaca sebagai informasi tambahan pada 2026-12-19. Tautan
resmi lebih diutamakan daripada rangkuman sekunder.

| Referensi | Yang dipakai | Batas penerapan |
|---|---|---|
| [NIST AI RMF 1.0 — AI RMF Core](https://airc.nist.gov/airmf-resources/airmf/5-sec-core/) dan [Playbook](https://www.nist.gov/itl/ai-risk-management-framework/nist-ai-rmf-playbook) | Fungsi `GOVERN`, `MAP`, `MEASURE`, `MANAGE`; dokumentasi, inventory, monitoring, incident response, recovery, dan change management. | AI RMF bersifat sukarela; pemetaan ini bukan klaim adoptasi penuh. |
| [NIST AI RMF 1.0 (PDF)](https://nvlpubs.nist.gov/nistpubs/ai/nist.ai.100-1.pdf) | Konteks risk management sepanjang lifecycle AI. | Perlu penyesuaian dengan konteks dan risiko organisasi. |
| [ISO/IEC 42001:2023](https://www.iso.org/standard/42001) dan [penjelasan resmi ISO](https://www.iso.org/home/insights-news/resources/iso-42001-explained-what-it-is.html) | AI management system: policy, proses, control, accountability, continuous improvement, dan third-party AI. | Tidak ada klaim sertifikasi ISO/IEC 42001. |
| [EU AI Act — Article 9: Risk management](https://ai-act-service-desk.ec.europa.eu/en/ai-act/article-9) | Risk management system sepanjang lifecycle untuk sistem berisiko tinggi. | Klasifikasi sistem dan kewajiban hukum harus dinilai terpisah; tidak ada penetapan high-risk di sini. |
| [EU AI Act — Article 10: Data and data governance](https://ai-act-service-desk.ec.europa.eu/en/ai-act/article-10) | Tata kelola dataset, kualitas, representasi, bias, dan contextual use. | Hanya panduan untuk review data; bukan bukti kepatuhan. |
| [EU AI Act — Article 14: Human oversight](https://ai-act-service-desk.ec.europa.eu/en/ai-act/article-14) | Pengawasan manusia yang proporsional terhadap risiko dan autonomi. | Approval teknis tidak otomatis berarti oversight manusia yang memadai. |
| [Model Cards for Model Reporting](https://research.google/pubs/model-cards-for-model-reporting/) | Intended use, limitations, performance evaluation, dan context model. | Model card di repo masih berupa metadata draft, bukan kartu model vendor resmi. |

## 2. Pemetaan gap ke implementasi

| Dimensi | Implementasi pada branch ini | Status dan batasan |
|---|---|---|
| Accountability / RBAC | `GET /v1/governance` read-only; `POST /v1/governance/init` hanya admin; operator dapat mencatat/meminimalkan incident dan evaluation. RBAC existing `viewer`/`operator`/`admin` tetap dipakai. | `Partial`: RACI organisasi, identitas actor terverifikasi, dan segregation of duties masih perlu review operator. |
| Risk register | `AiGovernanceManager.upsertRisk` + `tiko governance import`; enam risiko baseline: prompt injection, excessive autonomy, data leakage, third-party, incident response, dan model drift. | `Implemented (draft)`: skor `likelihood × impact` (1–5 each), owner, controls, treatment, dan status disimpan; risk acceptance tetap operator. |
| System/model inventory | `upsertSystem` menyimpan system metadata dan model cards: provider, model, deployment, intended use, limitations, evaluation, dan review status. | `Implemented (draft)`: inventory bawaan belum berisi model produksi; operator wajib mengisi sebelum release. |
| Human oversight | Approval gate existing tetap menjadi jalur aksi; incident dapat dicatat dengan ESTOP; resolusi tidak melepaskan ESTOP otomatis. | `Implemented (teknis)`: efektivitas oversight manusia pada use case nyata masih host validation. |
| Auditability | Setiap mutasi governance menulis `AuditLog` bila disediakan runtime, event `governance.*`, dan ledger persisten dengan cross-process lock. | `Partial`: belum ada tamper-evident central audit atau kebijakan retensi formal. |
| Privacy / retention | Policy draft memuat retention defaults dan `automated_deletion: false`; incident/evaluation metadata diredaksi. Training consent existing tetap fail-closed. | `Partial`: penghapusan data, legal hold, dan retensi seluruh memori/log/provider belum diotomasi. |
| Evaluation / monitoring | `recordEvaluation` menyimpan suite, status, score, baseline, actor, timestamp; snapshot memuat latest evaluation dan attention signals. | `Partial`: `production_monitoring` sengaja `false`; CI/host harus memanggil eval dan mencatat hasil. |
| Third-party risk | Risiko provider/MCP dan field `third_party_review` ada di inventory; provider config existing tetap memakai SecretRef. | `Partial`: vendor review, data residency, lisensi, dan model cards eksternal belum lengkap. |
| Incident response | Incident create/resolve, severity, actor, resolution, timestamp, ESTOP status, audit, dan event. | `Implemented (draft runbook)`: in-flight work tidak dibunuh oleh ESTOP; recovery dan komunikasi insiden tetap prosedur operator. |

## 3. Artifact dan lokasi

Semua artifact berada di bawah `<dataDir>/governance/` dan tidak di-commit:

| File | Isi |
|---|---|
| `risk_register.json` | Risk register dengan schema version di snapshot, skor, owner, status, controls, dan treatment. |
| `system_inventory.json` | System inventory dan model-card metadata. |
| `incidents.json` | Incident ledger bounded hingga 500 entri terbaru. |
| `evaluations.json` | Evaluation metadata bounded hingga 200 entri terbaru. |
| `governance.lock.lock` | Lock lintas proses untuk mutasi; dibersihkan setelah operasi. |

`risk_register` dan `system_inventory` dibatasi masing-masing 200 dan 100 entri.
File yang korup atau schema invalid ditolak dengan `AiGovernanceException`, bukan
dianggap kosong. Tulis menggunakan temporary file + rename. Snapshot mengembalikan
salinan data agar caller tidak dapat mengubah state internal. Metadata incident dan
evaluation diredaksi; operator tidak boleh memasukkan secret ke field risk atau
inventory.

Policy bawaan berstatus `draft`, `compliance_claim: none`, dan
`automated_deletion: false`. Policy juga memuat `proposed_roles` (RACI awal)
dan `proposed_review_gates` untuk autopilot, provider eksternal, training data,
dan promosi model produksi. Nilai retensi di policy adalah usulan operator,
bukan jadwal penghapusan aktif; proposed roles/gates belum menjadi persetujuan
organisasi.

## 4. CLI operator

```sh
# Inisialisasi artifact draft tanpa menimpa file yang sudah ada.
tiko governance init

# Snapshot read-only dan daftar artifact.
tiko governance status
tiko governance risks
tiko governance inventory
tiko governance incidents

# Upsert risk/system dari JSON; tidak ada operasi delete.
tiko governance import governance-update.json

# Catat insiden; ESTOP engaged secara default.
tiko governance incident create \
  --type prompt_injection --severity high \
  --summary 'deskripsi insiden' --actor operator

# Selesaikan insiden dengan alasan; ESTOP tetap engaged.
tiko governance incident resolve INCIDENT_ID \
  --resolution 'mitigasi dan bukti eval' --actor operator

# Catat metadata evaluasi untuk monitoring.
tiko governance evaluation record \
  --suite security --status pass --score 100 --baseline-score 95 --actor ci
```

Format import:

```json
{
  "risks": [
    {
      "id": "GOV-010",
      "title": "Contoh risiko",
      "likelihood": 2,
      "impact": 4,
      "owner": "operator",
      "status": "open",
      "controls": ["approval_gate"],
      "treatment": "review sebelum produksi"
    }
  ],
  "systems": [
    {
      "id": "tiko-agent",
      "name": "Tiko-Agent",
      "owner": "operator",
      "purpose": "local-first agent",
      "risk_tier": "high",
      "status": "pending",
      "third_party_review": "pending",
      "models": [
        {
          "provider": "example-provider",
          "model": "example-model-v1",
          "deployment": "cloud",
          "intended_use": "operator review",
          "limitations": "belum dievaluasi produksi",
          "evaluation": "benchmark required",
          "review_status": "pending"
        }
      ]
    }
  ]
}
```

Import bersifat upsert per entri dan tidak menghapus entri lama. Validasi gagal
pada entri invalid; operator harus memeriksa hasil setelah import karena risks
-dan systems ditulis sebagai file terpisah.

## 5. HTTP API

Semua route berada di belakang authentication yang sama dengan API daemon:

| Method | Path | Akses dan perilaku |
|---|---|---|
| `GET` | `/v1/governance` | Snapshot read-only; `viewer` diizinkan. |
| `POST` | `/v1/governance/init` | Hanya `admin`; membuat file yang belum ada. |
| `POST` | `/v1/governance/incidents` | `operator`/`admin`; body `type`, `severity`, `summary`, `actor` opsional, `engage_estop` opsional. |
| `POST` | `/v1/governance/incidents/{id}/resolve` | `operator`/`admin`; body `resolution` dan `actor` opsional. |
| `POST` | `/v1/governance/evaluations` | `operator`/`admin`; body `suite`, `status`, `score`, `baseline_score`, `notes`, `actor`. |

Tanpa callback wiring endpoint menjawab `501 not_implemented`. Payload invalid
menjawab `400 invalid_request`; incident yang tidak ditemukan/already resolved
menjawab `409 conflict` melalui adapter daemon.

## 6. Runbook insiden AI

1. **Detect dan batasi** — catat insiden dengan severity dan summary tanpa secret.
   Create incident mengaktifkan ESTOP secara default untuk pekerjaan baru.
2. **Preserve evidence** — baca `governance status`, audit log, approval ledger,
   provider health, dan evaluation terbaru. Jangan menyalin payload sensitif ke
   ticket atau chat.
3. **Mitigate** — nonaktifkan fitur berisiko melalui config/operator, periksa
   permission gate, dan jalankan eval security/bounded autonomy yang relevan.
4. **Resolve** — catat resolution, actor, dan waktu. Resolusi tidak melepaskan
   ESTOP secara otomatis.
5. **Recover secara eksplisit** — setelah mitigasi diverifikasi, lepaskan ESTOP
   melalui `/resume` di TUI atau endpoint ESTOP yang sudah ada dengan otorisasi
   terpisah. Jangan menganggap resolusi incident sebagai izin otomatis resume.
6. **Record learning** — simpan evaluation metadata dan perbarui risk register,
   inventory/model card, serta runbook bila kontrol berubah.

## 7. Verifikasi dan pekerjaan yang masih terbuka

Test deterministik pada branch ini:

- `packages/tiko_runtime/test/ai_governance_test.dart`
- `packages/agent_gateway/test/http_api_governance_test.dart`

Pekerjaan host yang tidak diklaim selesai:

- review dan persetujuan risk acceptance, RACI, serta identitas actor;
- pengisian model cards/provider inventory untuk deployment nyata;
- kebijakan retensi, legal hold, tamper-evident audit, dan backup;
- monitoring produksi, drift alerting, dan evaluasi dengan provider LLM nyata;
- penilaian kewajiban EU AI Act/ISO serta sertifikasi bila memang diperlukan;
- automasi retrain/unlearning pada trainer eksternal.

Lihat juga [docs/00-INDEX.md](00-INDEX.md) untuk status fitur dan
[docs/07-KEAMANAN-OBSERVABILITAS.md](07-KEAMANAN-OBSERVABILITAS.md) untuk kontrol
keamanan runtime yang mendasari governance ini.
