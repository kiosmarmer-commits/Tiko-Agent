# 66 — Wiring Host Router Cascade GAP-2 (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Menutup item 2 checklist QA host-level docs/42 §3: `CascadeRouter` (agent_core,
GAP-2 — arXiv 2410.10347/2603.04445/2606.27457) kini punya jalur host: command
CLI `tiko cascade`. **Tidak mengubah jalur chat utama** — wiring berbentuk
command langsung, additive, default off.

## 1. Konfigurasi (`cascade:`, semua default off/kosong)

```yaml
cascade:
  enabled: true
  cheap: haiku          # id provider murah (wajib bila enabled)
  verifier: mini        # opsional: verifier murah (yes/no)
  expensive: utama      # opsional: tier mahal untuk eskalasi
```

## 2. Perilaku

- `tiko cascade "<prompt>"` — jawab murah dulu; bila verifier menilai `no`
  dan `expensive` terdaftar, eskalasi ke tier mahal; cetak jawaban + baris
  statistik (`escalated/attempts/verifier/chain`) atau JSON penuh via `--json`.
- **Fail-closed pada config**: cascade nonaktif atau provider id tidak
  dikenal → error jelas (exit 2).
- **Fail-open di dalam router**: tanpa verifier → jawab murah; tanpa tier
  mahal → jawaban murah tetap dikembalikan.
- Event `cascade.answered` bebas-konten (escalated/attempts/verdict/chain —
  tanpa isi prompt/jawaban).
- Status: `agentMonitorStatus()` key `cascade` (enabled + 3 id provider);
  whitelist `PATCH /v1/config/agent`: `cascade.enabled/cheap/verifier/
  expensive` (model `restart_required`).

## 3. Ukur hemat per-minggu (tugas host, belum dijalankan)

Checklist docs/42 §3 item 2 menyertakan pengukuran mingguan. Setelah merge:

1. Jalankan `tiko cascade "<pertanyaan representatif>" --json` untuk N tugas
   nyata selama seminggu; catat distribusi `escalated` (berapa % turn yang
   butuh tier mahal).
2. Bandingkan biaya vs menjawab langsung pakai model utama
   (`agent.cache_accounting` + rate card bisa membantu).
3. Angka hasil ukur dicatat di dokumen ini (saat ini **belum ada** — jujur).

## 4. Test

`packages/tiko_runtime/test/cascade_wiring_test.dart`: default off, opt-in
parse, whitelist 4 path, fail-closed (nonaktif / cheap tidak dikenal),
happy-path mock (attempts 1, tanpa eskalasi). Logika eskalasi inti (verifier
`no` → eskalasi; verdict parsing) tetap diuji di
`agent_core/test/gap_analysis_42_test.dart`.

## 5. Batasan jujur

- Cascade hanya untuk command eksplisit `tiko cascade` — chat utama tetap
  lewat Router reliability-oriented (health/breaker/failover); menyatukan
  keduanya butuh keputusan desain operator.
- Pengukuran hemat biaya belum dijalankan (butuh provider + beban nyata).
- `dart analyze`/`dart test` penuh via CI (sandbox penyusun tanpa Dart SDK).
