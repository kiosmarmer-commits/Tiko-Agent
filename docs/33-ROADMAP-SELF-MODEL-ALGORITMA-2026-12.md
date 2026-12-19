# 33 — Roadmap Algoritma Self-Model (S1–S12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


**Terakhir diperbarui:** Desember 2026.
**Status:** Gelombang 1 (S1–S3) **IMPLEMENTED** (fase 51); Gelombang 2
(S4–S7) **IMPLEMENTED** (fase 52 — bukti test deterministik di `main`);
Gelombang 3 (S8–S12) **IMPLEMENTED** (fase 53); keterikatan gate nyata
S10/S11 **IMPLEMENTED** (fase 54 — `self_gate_binding.dart`). Catatan
jujur yang tersisa: S8 memakai proksi telemetri (surfaced→turn
sukses/gagal — bukan bukti kausal "retrieval mengubah keputusan" penuh),
S12 masih tool opt-in default **off** (`adversarial_twin.enabled: false`)
karena berbiaya panggilan LLM, dan gate S11 (`voi_gate_enforce`) opt-in
default **off** karena mengubah perilaku eksekusi. **Fase 55**: deliberasi
berbudget (tabel §1 #4) ter-wire deterministik ke reasoning-effort
(`deliberation_policy.dart`, config `agent.deliberation` default on); S12
mendapat mode auto-verdict tambahan untuk tool berisiko tinggi (opt-in
ganda: `adversarial_twin.enabled` + `auto_on_high_risk`, keduanya default
off).

## 0. Konteks dan posisi terhadap roadmap lama

Roadmap ini melanjutkan rangkaian roadmap Tiko-Agent:

- [docs/15](15-ROADMAP-SETARA-AI-AGENT.md) — F1–F30 paritas/unggul vs agent
  lain (semua selesai, termasuk F26 DGM archive, F28 kurikulum frontier,
  F30 Meta Agent Search).
- [docs/30](30-ROADMAP-MULTI-PROFIL-HYGIENE-2026-12.md) — H1–H3 + M1–M4
  multi-profil (selesai).
- [docs/31](31-ROADMAP-TOOL-INFRA-CREDENTIALS-2026-12.md) — R1–R7 tool &
  kredensial (selesai).
- [docs/32](32-SELF-LEARNING-GAPS-IMPLEMENTATION-2026-12.md) — G1–G5 gap
  self-learning (selesai: pemicu otonom tool maker, evolusi prompt
  GEPA-style, harvest eval kegagalan, distilasi skill, cache forged tools).

Sumber rancangan seri S ini adalah **analisis kualitatif dari sudut pandang
model yang menjalankan loop agent** (bukan audit paper eksternal): hambatan
nyata yang dialami LLM dalam loop tool-call adalah (a) tidak ada oracle
"selesai/benar", (b) reset konteks antar sesi membuang pelajaran, (c)
ketidakmampuan membedakan "tahu" dari "menebak", dan (d) budget yang tidak
terasa. Seri S menyerang keempatnya dengan algoritma yang sebagian besar
deterministik dan hanya opsional memakai LLM auxiliar.

Prinsip warisan tetap berlaku (docs/15 §0, docs/31 §0): fail-closed, tanpa
dependensi pub baru, never-raises pada API modul, test deterministik tanpa
jaringan, fitur LLM-heavy default OFF, satu fase = satu PR.

## 1. Kondisi awal vs kini (snapshot awal: bukti source di `main` @ PR #326)

Tabel ini awalnya snapshot kondisi saat roadmap dibuat (`main` @ PR #326,
sebelum fase 51). Kolom "Status kini" memutakhirkan setiap baris setelah
fase 51–54 — snapshot lama dipertahankan sebagai bukti titik awal.

| # | Ide | Status @ PR #326 | Status kini | Bukti kini |
|---|-----|------------------|-------------|------------|
| 1 | Kontrak subgoal (kriteria selesai terverifikasi mesin) | ❌ belum ada | ✅ selesai (S2, fase 51) | `subgoal_contract.dart` (`parseSubgoalCriterion` + `verifySubgoal`) di-wire ke `/plan-execute`; test subgoal_contract_test.dart |
| 2 | Self-model ringkas dari kesalahan sendiri | 🟡 sebagian | ✅ selesai (S3, fase 51) | `self_model.dart` (`SelfModelMaintainer`) lintas domain + blok `[MODEL DIRI]`; test self_model_test.dart |
| 3 | Kalibrasi ketidakpastian per-domain | ❌ belum ada | ✅ selesai (S10, fase 53 + gate fase 54) | `domain_calibration.dart` + `DomainCalibrationGate` (`self_gate_binding.dart`); test domain_calibration_test.dart + self_gate_binding_test.dart |
| 4 | Deliberasi berbudget (refleks vs lambat) | 🟡 sebagian | ✅ selesai (fase 55) | `deliberation_policy.dart` (`DeliberationPolicy.decide`: ambang tekanan kredit 0.70/0.90 — mode deep-ish `deepReasoning`/`research` naik ke effort high saat tekanan < 0.70 dan tanpa effort eksplisit; di-clamp low + refleks wajib saat ≥ 0.90; netral fail-closed tanpa limit) — di-wire di `chatWithStatus` (event `deliberation.policy` bebas-konten + effort override ke `AgentLoop`, override manual `/effort` tetap menang); config `agent.deliberation` (default on); test deliberation_policy_test.dart + fase55_wiring_test.dart |
| 5 | Retry memaksa ganti kelas strategi | ❌ belum ada | ✅ selesai (S4, fase 52) | `retry_strategy.dart` + wiring `agent_loop.dart` |
| 6 | Ekonomi context berbasis value-density | 🟡 sebagian | ✅ selesai (S8, fase 53 — proksi telemetri) | `value_density.dart` (`ValueDensityLedger`, usefulness dari dampak retrieval terukur); test value_density_test.dart |
| 7 | Handoff note terstruktur antar-instance | ❌ belum ada | ✅ selesai (S7, fase 52) | `handoff_note.dart` + tool `handoff_note` + inject sesi lanjutan |
| 8 | Rekonsiliasi kontradiksi berkala | ❌ belum ada | ✅ selesai (S9, fase 53) | `contradiction_reconciler.dart` (resolusi via S5, pihak kalah → `pending`); test contradiction_reconciler_test.dart |
| B1 | Interoception (budget sadar dalam context) | 🟡 infra ada, tidak ter-wire | ✅ selesai (S1, fase 51) | `interoception.dart` ter-wire via `RuntimeContext.interoceptionLine` (`[STATUS AGENT]`); test interoception_test.dart |
| B2 | Value-of-information gating | ❌ belum ada | ✅ selesai (S11, fase 53 + gate opt-in fase 54) | `voi_gate.dart` + `VoiEnforceGate` (`agent.voi_gate_enforce` default off); test voi_gate_test.dart + self_gate_binding_test.dart |
| B3 | Kembar adversarial (self-twin) | 🟡 sebagian | ✅ selesai (S12, fase 53 — opt-in tool default off) | `adversarial_twin.dart` (LLM kedua menyerang draft + divergence); test adversarial_twin_test.dart |
| B4 | Replay kontrafaktual → hint retrieval | 🟡 sebagian | ✅ selesai (S6, fase 52) | `counterfactual_hints.dart` (hint berkondisi dari pasangan cause+fix via jalur error recall); test counterfactual_hints_test.dart |
| B5 | Fase digest/konsolidasi offline | ✅ ada | ✅ ada (tanpa perubahan) | `idle_consolidation.dart`, `review_learnings.dart` |
| B6 | Provenance-weighted trust | ❌ belum ada | ✅ selesai (S5, fase 52) | `provenance_trust.dart` + delegasi `MemoryReranker` + resolusi konflik dedupe |
| B7 | Deteksi premature-done | ✅ ada | ✅ ada (tanpa perubahan) | `final_claim_critic.dart` (Fase 46) — gerbang klaim final deterministik |

Setelah fase 55, tabel §1 kini tanpa baris 🟡 yang tersisa — deliberasi
berbudget (#4) ter-wire sebagai kebijakan deterministik effort (bukan
dual-process penuh; batasan itu dicatat jujur di §5 S12/fase 55).

## 2. Ringkasan seri S

| Fase | Judul | Prioritas | Status |
|---|---|---|---|
| S1 | Interoception — status budget dalam context | Tinggi (usaha kecil) | ✅ selesai — `interoception.dart` (`formatInteroceptionLine` + `ConsecutiveToolFailures`) di-inject sebagai `[STATUS AGENT]` via `RuntimeContext.interoceptionLine`; config `agent.interoception` (default on); test INT-1..6 |
| S2 | Kontrak subgoal — kriteria selesai terverifikasi mesin | Tinggi | ✅ selesai — `subgoal_contract.dart` (`parseSubgoalCriterion` + `verifySubgoal`: `file_ada`/`output_cocok`/`test_lulus`, fail-closed) di-wire ke `/plan-execute` (`PlanStepOutcome.verified`, retry baru juga saat kriteria gagal, event `plan_execute.step.subgoal_status`, laporan `✓ terverifikasi mesin`); kriteria bebas tetap perilaku lama dan dilaporkan jujur; config `agent.subgoal_contract` (default on); test SUB-1..7 |
| S3 | Self-model lintas domain | Tinggi | ✅ selesai — `self_model.dart` (`SelfModelMaintainer`: pola gagal→sukses SEMUA tool → entri prosedural bertag `self_model` + event `self_model.learned` + blok `[MODEL DIRI]` di system prompt, cap harian/baris/karakter, `seedFromMemory` antar restart); config `agent.self_model` (default on); test SM-1..6 |
| S4 | Retry ganti kelas strategi | Menengah | ✅ selesai — `retry_strategy.dart` (`StrategyRetryController`: reprompt wajib ganti-axis `[RETRY STRATEGI]` saat loop terdeteksi, retry signature-identik ditolak sebelum eksekusi, ≥2 penolakan berulang → `loop_detected`, clamp attempts 0..3); wiring `agent_loop.dart` + `AgentConfig.strategyRetryAttempts`; config `agent.retry_strategy`/`retry_strategy_attempts` (default 1); test retry_strategy_test.dart (unit + integrasi loop scripted provider, eksekusi berhenti di 3) |
| S5 | Provenance-weighted trust | Menengah | ✅ selesai — `provenance_trust.dart` (`ProvenanceTrust.trustScore` urutan docs/33: eksekusi-terbukti > user > trustedConfig > localFile/web/mcp > memory/agent > unknown; `resolveConflict` provenance lebih tinggi menang, seri → terbaru + flag; `policyPromptBlock` `[KEBIJAKAN SUMBER]` untuk langkah berisiko tinggi); `MemoryReranker.trustScore` delegasi + param `executionProven` pada `rerank`; dedupe `InMemoryStore`/`PersistentMemoryStore.upsertFact` kini memakai resolusi konflik (provenance tersimpan tetap konservatif via `_mergeProvenance` — invarian anti-eskalasi dipertahankan); config `agent.provenance_trust` (default on); test provenance_trust_test.dart + memory_reranker_test.dart |
| S6 | Hint kontrafaktual dari kegagalan | Menengah | ✅ selesai — `counterfactual_hints.dart` (`CounterfactualHintEngine`: dari entri `ErrorMemoryStore` berpasangan cause+fix → satu kalimat "Sebelum melakukan X, cek dulu: Y" dengan pemicu Jaccard token signature, cap 2 hint / 700 char, never-raises); di-inject via jalur error-recall (`RuntimeContext.counterfactualHintBlock`); config `agent.counterfactual_hints` (default on); test counterfactual_hints_test.dart |
| S7 | Handoff note terstruktur | Menengah | ✅ selesai — `handoff_note.dart` (`HandoffNote` 4 field wajib STATE/TRIED/DOUBT/NEXT, cap 400 char/field, parse fail-closed field kosong; `HandoffNoteStore` JSON per sesi `<dataDir>/handoff/` dengan nama file disanitasi anti path-escape; tool `handoff_note` risk low); inject di awal sesi lanjutan sebagai `[HANDOFF SESI SEBELUMNYA]` (`RuntimeContext.handoffNoteBlock`); config `agent.handoff_note` (default on); test handoff_note_test.dart |
| S8 | Value-density memory eviction | Riset | ✅ selesai — `value_density.dart` (`ValueDensityLedger`: usefulness Laplace `(succ+1)/(n+2)` dari telemetri proksi surfaced→turn sukses/gagal, `minSamples` 3, eviksi bertahap cap 8/pass, entri krusial importance ≥0.8 / tag `crucial` diganti pointer `[POINTER]`, bukan dihapus); wiring feedback per-turn + eviction pass tiap 50 turn (`value_density.evicted`); config `agent.value_density` (default on); test value_density_test.dart |
| S9 | Rekonsiliasi kontradiksi | Riset | ✅ selesai — `contradiction_reconciler.dart` (`ContradictionReconciler.reconcile`: konflik = ownerKey sama + token overlap ≥0.5 + isi beda via marker negasi asimetris / angka beda; resolusi deterministik pakai `ProvenanceTrust.resolveConflict` S5; pihak kalah di-upsert state `pending` — perlu verifikasi, tidak pernah dihapus; scan O(n²) di-cap 500); jadwal pass tiap 40 turn (`contradiction.reconciled`); config `agent.contradiction_reconcile` (default on); test contradiction_reconciler_test.dart |
| S10 | Kalibrasi ketidakpastian per-domain | Riset | ✅ selesai (advisory-telemetry) — `domain_calibration.dart` (`DomainCalibration`: keandalan Laplace per tool dari observasi tool error/sukses (sumber sama dengan S3), jendela 64, `minSamples` 5; domain buruk < 0.5 → blok `[KALIBRASI DOMAIN — rekam jejak terukur]` "WAJIB verifikasi" di system prompt + report untuk event; belum mengikat gate approval nyata); config `agent.domain_calibration` (default on); test domain_calibration_test.dart. **Fase 54** — keterikatan gate nyata: `DomainCalibrationGate` (wrapper PermissionGate) mengeskalasi `allowed` → `needsConfirm` untuk tool di domain keandalannya terukur buruk (user wajib verifikasi; hanya mengetatkan, anti-deadlock via re-check per call.id); config `agent.domain_calibration_gate` (default on); test self_gate_binding_test.dart |
| S11 | VOI gating eksplorasi | Riset | ✅ selesai (advisory-telemetry) — `voi_gate.dart` (`VoiGate`: tool eksplorasi dideteksi marker read/search/list/find/grep/dkk; deklarasi VOI = argumen `voi`/`alasan_keputusan`/`reason` string ≥8 char; statistik total + per tool, momen advisory tiap 25 call → event `voi.advisory`, blok `[VOI ADVISORY]` bila rasio deklarasi < 0.3; belum menolak eksekusi) | config `agent.voi_gate` (default on); test voi_gate_test.dart. **Fase 54** — keterikatan gate nyata (opt-in): `VoiEnforceGate` menolak fail-closed panggilan eksplorasi tanpa deklarasi setelah ≥6 langkah beruntun tanpa deklarasi (counter reset setelah blok/deklarasi; per-sesi; verdict `denied` tidak pernah dilonggarkan); config `agent.voi_gate_enforce` (default **off** — mengubah perilaku eksekusi); test self_gate_binding_test.dart |
| S12 | Adversarial twin untuk langkah berisiko | Riset | ✅ selesai (opt-in default off) — `adversarial_twin.dart` (`AdversarialTwinEngine.attack`: satu panggilan LLM kedua dengan system prompt adversarial "tugasnya MENYERANG draft"; divergence = 1−Jaccard token draft-vs-serangan; echo flag red-flag bila serangan menggema; fail-closed — draft kosong/serangan kosong/LLM error → exception, tidak pernah menggema draft; budget cap panggilan per UTC-day + cap token per call; tool `adversarial_twin` risk low, event `twin.verdict` bebas-konten); config `adversarial_twin.enabled` default **false**; test adversarial_twin_test.dart. **Fase 55** — auto-verdict advisory (opt-in ganda): setelah turn yang memakai tool risk `high`/`critical`, output final diserang otomatis → event `twin.auto_verdict` bebas-konten (divergence/echo/attack_chars); hasil turn TIDAK diubah; config `adversarial_twin.auto_on_high_risk` default **false** |

## 3. Gelombang 1 — fase 51 (dampak besar, usaha kecil)

### S1 — Interoception

- Satu baris status jujur disuntik ke system prompt tiap turn: iterasi
  ke-N dari maks, token/credit terpakai vs limit harian, durasi turn,
  jumlah kegagalan tool berurutan.
- Mengaktifkan infrastruktur yang sudah ada: `IterationBudget` (cap +
  `shouldWarn`), `usage_anchor`/credit tracker, `resource_monitor`;
  penyuntiknya di `RuntimeContext` (pola sama dengan `errorRecallBlock`
  dan `evolvedGuideline` fase 50).
- Deterministik, tanpa LLM; config `agent.interoception` (default **on**,
  bisa dimatikan); teks lokal Indonesia; tidak pernah membocorkan data
  selain statistik turn itu sendiri.
- Test: baris muncul/hilang sesuai config, akurat saat mendekati cap,
  tidak mengganggu kontrak JSON/CLI.

### S2 — Kontrak subgoal

- Langkah plan (tool `plan` + jalur plan-execute runtime) wajib membawa
  kriteria selesai yang bisa dicek mesin, salah satu jenis:
  `test_lulus` (command exit 0), `file_ada` (path di workspace),
  `output_cocok` (regex terhadap hasil), `tool_ok` (call tool sukses).
- Runtime yang memverifikasi sebelum langkah dinyatakan selesai — bukan
  klaim model; fail-closed: kriteria tidak ada / tidak terverifikasi →
  langkah tidak selesai (status `unverified`), diteruskan atau eskalasi.
- Eksekutor verifikasi memakai `final_claim_critic` (B7) sebagai gerbang
  akhir; panjang kriteria di-cap (fail-open clamp ala fase 50).
- Config `agent.subgoal_contract` (default **on** deterministik; mode
  ketat wajib-kriteria via opt-in).
- Test: langkah dengan kriteria terverifikasi/unverified, kriteria korup
  ditolak, integrasi dengan `final_claim_critic`.

### S3 — Self-model lintas domain

- Generalisasi `VerifyPostMortem` (kini hanya tool `verify_project`) →
  `SelfModelMaintainer`: mengamati semua tool call + verdict turn (hook
  audit callback yang sama dengan G1 fase 50), menumpuk pola
  gagal→perbaikan per domain tool.
- Kompaksi periodik (memakai fase digest B5 `idle_consolidation`) menjadi
  entri ringkas per domain: "pola gagal saya di domain X = Y; strategi
  yang terbukti = W" — bukan log mentah; di-inject ke system prompt dengan
  cap karakter (pola `[GUIDELINE EVOLUSI]`).
- Kompaksi heuristik deterministik default; penyempurnaan via LLM
  auxiliar opt-in; entri di memori prosedural bertag `self_model` agar
  tunduk pada decay/retensi `memory_layers`.
- Test: akumulasi pola dari bukan-verify_project, kompaksi, cap, inject.

## 4. Gelombang 2 — fase 52 (menengah) — IMPLEMENTED

### S4 — Retry ganti kelas strategi

- Saat `LoopDetector` mendeteksi loop, jangan hanya `break` dengan pesan:
  sebelum berhenti, satu reprompt wajib mendeklarasikan **axis perubahan**
  (tool berbeda / dekomposisi berbeda / level abstraksi berbeda / eskalasi
  user). Retry dengan signature sama ditolak deterministik.
- Tag retry disimpan di context sehingga "pengetukan berulang" berubah
  menjadi eksplorasi bertanda; tetap ada cap keras (perilaku break
  sekarang sebagai fallback terakhir).
- Config `agent.retry_strategy` (default on; jumlah kesempatan ganti-axis
  clamp 1..3).

### S5 — Provenance-weighted trust

- Fakta memori (yang sudah membawa `enum Provenance`) mendapat bobot
  trust: terbukti-eksekusi (bukti `evidence_ledger`) > user >
  trustedConfig > localFile/web/mcp > memory/agent > unknown.
- Bobot dipakai saat (a) ranking retrieval (`memory_reranker`), (b)
  resolusi konflik dua fakta (provenance lebih tinggi menang; bila sama,
  terbaru menang + ditandai), (c) langkah berisiko tinggi: wajib
  menyebut derajat sumber klaim.
- Deterministik; tidak mengubah skema DB (kolom sudah ada).

### S6 — Hint kontrafaktual dari kegagalan

- Dari pasangan post-mortem gagal→sukses (S3) dan `ErrorMemoryStore`,
  turunkan **hint retrieval berkondisi**: satu kalimat "sebelum melakukan
  X, cek dulu Y" dengan pemicu kondisi deterministik (nama tool/domain).
- Mode heuristik dulu (kata kunci pembeda antara attempt gagal dan sukses
  yang sama); LLM auxiliar opsional untuk merumuskan; hint di-cap dan
  tunduk pada validasi memori.
- Di-inject lewat jalur `errorRecallBlock` yang sudah ada.

### S7 — Handoff note terstruktur

- Format wajib 4 field di akhir sesi/compaction: state dunia, sudah
  dicoba + kenapa gagal, asumsi yang masih diragukan, langkah berikutnya
  paling masuk akal.
- Disimpan per sesi dan di-inject ke awal sesi lanjutan (menggantikan
  replay trajectory mentah); cap ketat per field; deterministik.

## 5. Gelombang 3 — fase 53 (riset) — IMPLEMENTED (dengan batasan)

- **S8 — Value-density memory**: skor setiap item memori dari *dampak*
  retrieval terhadap outcome (dipakai→benar / dipakai→salah /
  tak-dipakai), evict berdasarkan usefulness terbukti, item krusial yang
  dihapus tinggal pointer. Batasan jujur: telemetri "retrieval mengubah
  keputusan" dimodelkan sebagai **proksi** (surfaced→turn sukses/gagal),
  bukan bukti kausal penuh.
- **S9 — Rekonsiliasi kontradiksi**: deteksi konflik fakta (similarity
  token + marker negasi/angka), resolusi deterministik via S5
  (`ProvenanceTrust.resolveConflict`), pihak kalah ditandai `pending`
  (perlu verifikasi), tidak pernah dihapus; jadwal pass berkala.
- **S10 — Kalibrasi per-domain**: confidence per langkah vs realita
  (verify lulus / diterima user / tool error) → peta kalibrasi; domain
  buruk → verifikasi wajib; domain andal → otonom. **Fase 54**: gate
  approval nyata terikat — `DomainCalibrationGate` mengeskalasi tool
  domain-buruk ke konfirmasi user (default on).
- **S11 — VOI gating**: langkah eksplorasi (baca/search/list) wajib
  menyatakan keputusan yang akan berubah; fase 53 = **advisory-telemetry**
  (pola `task_classifier`). **Fase 54**: gate eksekusi nyata tersedia
  sebagai opt-in (`agent.voi_gate_enforce`, default off) — setelah 6
  langkah eksplorasi beruntun tanpa deklarasi, panggilan berikutnya tanpa
  deklarasi ditolak fail-closed dengan instruksi pemulihan.
- **S12 — Adversarial twin**: langkah berisiko tinggi → panggilan LLM
  kedua yang bertugas menyerang; divergence draft-vs-serangan jadi sinyal
  kualitas; opt-in ketat (budget, config off). Batasan jujur: saat ini
  diekspos sebagai tool opt-in `adversarial_twin` (dipakai model secara
  eksplisit pada langkah berisiko tinggi), bukan pemanggilan otomatis
  untuk setiap langkah berisiko. **Fase 55**: mode tambahan auto-verdict
  advisory untuk output turn ber-tool high/critical (opt-in ganda,
  event-only, tidak mengubah hasil).
- **Fase 55 — Deliberasi berbudget**: kebijakan deterministik (tanpa LLM)
  `DeliberationPolicy.decide` mengikat mode task + tekanan kredit harian
  ke reasoning-effort turn: tanpa limit → netral; tekanan ≥ 0.90 → refleks
  wajib (mode deep diturunkan, effort di-clamp low); 0.70–0.89 → upgrade
  ditahan; < 0.70 → mode deep tanpa effort eksplisit naik ke high. Batasan
  jujur: ini kebijakan effort satu-turn (bukan dual-process/refleks-vs-
  lambat penuh dengan cabang eksekusi berbeda); downgrade model oleh
  `CreditEconomyRouter` tetap berjalan terpisah dan saling melengkapi.

## 6. Urutan eksekusi dan definisi selesai

- Urutan: S1 → S2 → S3 (satu PR per fase, `vibe/<slug>-d55b0a`) → S4..S7
  → S8..S12 → fase 54 (keterikatan gate nyata S10/S11,
  `self_gate_binding.dart`).
- Definisi selesai per fase: analizer bersih (`--fatal-warnings`), test
  deterministik baru lulus tanpa jaringan, suite paket terdampak lulus,
  `audit_empty_catch` + `audit_docs_index` PASS, entri CHANGELOG
  `Unreleased` untuk perubahan user-visible, dokumen ini diperbarui
  statusnya.
- Setiap fase menambah status ✅ pada tabel §2 beserta ringkasan bukti
  (lokasi source + nama test), mengikuti pola docs/15.
- Fase 54 menutup batasan "belum mengikat gate nyata" untuk S10/S11.
- Fase 55 menutup tabel §1 #4 (deliberasi berbudget) dan menambah S12
  auto-verdict advisory (opt-in ganda). Batasan yang tersisa (jujur): S8
  tetap proksi telemetri; S12 auto masih advisory event-only (tidak
  mengganti hasil turn); gate S11 opt-in default off.

## 7. Fase 56 — Settings UI algoritma (API dulu) — Fase A–E IMPLEMENTED

Semua flag/section algoritma (S1–S12, deep solve, graph rag, group chat,
routine, prompt evolution, critic, swe, twin, voice, economy) sejauh ini
hanya bisa diatur lewat edit manual `config/agent.yaml`. Fase 56 menghadirkan
pengaturan ini lewat API/GUI, bertahap:

- **Fase A — API backend (implemented)**: `AgentConfigApi`
  (`packages/tiko_runtime/lib/src/agent_config_api.dart`) + endpoint
  `GET /v1/config/agent` (snapshot whitelist bebas-secret, sematan metadata
  `revision` + `restart_required: true`) dan `PATCH /v1/config/agent`
  (body `{"updates": {"<dotted.path>": value}}`). Fail-closed: hanya dotted
  path di whitelist (± 90 path — semua flag `agent.*`, section
  `adversarial_twin`/`deep_solve`/`task_classifier`/`graph_rag`/`group_chat`/
  `routine`/`prompt_evolution`/`critic`/`swe`/`voice`) yang diekspos; secret
  (`providers`, `gateway`, dsb.) tidak pernah masuk; nilai `*_api_key` wajib
  referensi `env:VAR` (literal disamarkan `[redacted]` di snapshot, ditolak
  di patch); patch tervalidasi tipe + rentang yang dicerminkan dari parser
  `TikoConfig`, all-or-nothing, satu commit atomik via
  `ConfigStore.replacePaths` (tervalidasi penuh + terevisi untuk rollback).
  Perubahan berlaku setelah restart (`applied: pending_restart`) — runtime
  tidak dimutasi mid-turn. RBAC: viewer GET ok; PATCH hanya admin (operator
  diblokir prefix destruktif `/v1/config`). Wiring di `apps/agentd`
  (`agentConfigProvider`/`agentConfigWriter`); tanpa config file → 501.
  Test: `agent_config_api_test.dart` (15), `http_api_agent_config_test.dart`
  (6, termasuk RBAC + 501).
- **Fase B — GUI Settings (implemented)**: halaman "Algoritma agent"
  (`apps/agent_flutter/lib/ui/agent_config_view.dart`, route
  `AppRoute.agentConfig`, pintasan dari Settings) merender snapshot whitelist
  per section (toggle bool, field angka, dropdown enum `critic.mode`/
  `speaker_selection`, field teks/list) dengan bar simpan/buang untuk draft
  perubahan; submit memanggil PATCH (all-or-nothing), snackbar sukses
  menampilkan revisi + kewajiban restart, snackbar gagal menampilkan error
  validasi server. Test: `agent_config_view_test.dart` (5).
- **Fase C — CLI (implemented)**: `tiko config agent list` (snapshot
  whitelist bebas-secret; `--json` memuntahkan snapshot mentah sesuai
  kontrak JSON CLI) dan `tiko config agent set <path> <value>` (validasi
  tipe + rentang via `AgentConfigApi.patch` — fail-closed, revisi atomik;
  nilai diparse sesuai spesifikasi whitelist: bool ketat, int tanpa
  pecahan, num pecahan, list CSV/bracket-CSV). Output non-JSON mencantumkan
  status `applied` agar jelas flag yang langsung aktif vs butuh restart
  daemon. Helper testable di `apps/tiko/lib/tiko_cli.dart`
  (`parseAgentConfigValue`, `formatAgentConfigSnapshot`); test di
  `tiko_cli_test.dart`.
- **Fase D — Live-reload aman (implemented)**: subset flag yang dibaca ulang
  per turn/call di-reload live oleh `TikoRuntime.reloadAgentConfigFlags`
  (`agentConfigLiveSafePaths`: `agent.deliberation`, seluruh
  `adversarial_twin.*`, seluruh `task_classifier.*`): config baru dimuat
  dari file, `config` diganti, cache engine twin di-reset (engine dibangun
  ulang lazy dengan config terbaru). All-or-nothing — ada SATU path di luar
  subset saja, tidak ada yang dimutasi (`applied: pending_restart`); config
  fatal tidak pernah menggantikan config lama. `agentConfigWriter` di
  agentd menggabungkan status `applied` hasil reload ke respons PATCH;
  GUI menampilkan snackbar "langsung aktif" bila `applied: live`. Engine
  yang menyimpan snapshot config saat konstruksi (deep_solve,
  prompt_evolution, group_chat, routine, economy/credit) tetap butuh
  restart. Test: `agent_config_reload_test.dart` (7).
- **Fase E — Twin & deliberasi monitor (implemented)**: `GET /v1/status`
  memuat `agent_monitor` (`agentMonitorStatus()`): status twin
  (`enabled`, `calls_today` dari engine live, `max_calls_per_day`) dan
  sinyal deliberasi (`enabled`) — read-only, tidak pernah memicu pembuatan
  engine lazy. Panel Settings GUI menambahkan baris read-only "Twin
  adversarial" (`true (2/7)`) dan "Deliberasi" bila daemon mengirim key
  tersebut (kompatibel daemon lama). Test: settings + monitor runtime.
