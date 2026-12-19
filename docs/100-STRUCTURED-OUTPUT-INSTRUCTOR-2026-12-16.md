# 100 — Structured Output ala instructor (Siklus Perbaikan JSON)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


**Tanggal**: 2026-12-16
**Status**: Implemented (draft PR)
**Riset sumber**: docs/90 kategori prioritas — *instructor* (jxnl/instructor) sebagai prioritas #2

## Ringkasan

Port pola inti **instructor** ke Tiko: LLM diminta mengembalikan JSON, dan bila keluarannya
tidak valid (JSON rusak, di dalam code fence, atau gagal validasi ter-tipe), kesalahan yang
*persis* dikirim kembali sebagai pesan *repair* agar LLM memperbaiki dirinya sendiri pada
attempt berikutnya. Fail-closed: setelah `maxAttempts` tetap gagal, `decide()` melempar
`StateError` yang mencantumkan semua kesalahan — router sudah menangkap pengecualian ini
(`agent_core/lib/src/router.dart` blok try pada `decide()`), sehingga fallback heuristik tetap
jalan.

Implementasi additive: tidak ada file perilaku lama yang dihapus; `LlmJsonDecisionProvider`
menerima parameter opsional baru (`maxAttempts`, default 2 — perilaku lama 1 attempt masih
bisa dipilih eksplisit).

## Desain

### 1. `StructuredOutput.extractJson` (pemulih JSON)

- Buang *code fence* ```` ```json ... ``` ```` dan teks di luar objek JSON pertama.
- Pemindai *balanced-brace* sadar *string-escape*: `{`/`}` di dalam string (`"x}y"`, `"}){"`)
  tidak menyesatkan pemindai; escape `\"` dihormati.
- Mengembalikan `Map<String, dynamic>?` — `null` bila JSON tidak ditemukan/invalid
  (fail-closed, tidak pernah melempar dari scanner).

### 2. `StructuredOutput.requestJson` (siklus repair ala instructor)

```
attempt 1 : call(null)                        → prompt normal
gagal     : call("... pesan repair eksak ...") → attempt berikutnya
tetap gagal setelah maxAttempts → StateError (daftar semua kesalahan)
```

- `validate` opsional: kembalikan `List<String>` kesalahan validasi; kosong = lolos.
- Pesan repair memuat **kesalahan eksak** (bukan generik) — pola kunci instructor: model
  memperbaiki lebih akurat bila diberi apa yang salah, bukan cuma "coba lagi".
- `StructuredOutputReport`/`StructuredOutputResult` untuk introspeksi (jumlah attempt,
  riwayat kesalahan per attempt).

### 3. Wiring `LlmJsonDecisionProvider` (`decision_llm_json.dart`)

- `decide()` memanggil `StructuredOutput.requestJson` dengan closure `call(repairHint)` yang
  menambahkan pesan `user` berisi hint repair ke riwayat percakapan.
- Validasi ter-tipe `_validateAnswers` per jenis pertanyaan (sebelumnya validasi longgar di
  `fromJson` diam-diam memakai default):
  - `NoulQuestion`: `noul` wajib angka 0–1; `probabilities.yes` wajib angka 0–1.
  - `ChoiceQuestion`: `choice` wajib string **harus salah satu dari `options`**.
  - `ScoreQuestion`: `score` wajib angka dalam `[min, max]`.
  - `confidence` (jika ada): 0–1.
  - Jawaban untuk pertanyaan yang tidak dikenal diabaikan (additive, tidak error).
- `maxAttempts` default 2; `maxAttempts: 1` mengembalikan perilaku lama persis.

## Wiring / Titik Sentuh

| Titik | Perubahan |
|---|---|
| `packages/agent_providers/lib/src/structured_output.dart` | Baru: extractJson, requestJson, Report/Result |
| `packages/agent_providers/lib/src/decision_llm_json.dart` | Rewire ke requestJson + validasi ter-tipe |
| `packages/agent_providers/lib/agent_providers.dart` | Export `structured_output.dart` |
| Pemanggil | `provider_factory.dart:613` `LlmJsonDecisionProvider(fallbackLlm)` — posisional, aman terhadap parameter opsional baru |

## Batas Jujur

- Repair terbatas pada `maxAttempts` (default 2) — bukan loop tanpa batas; biaya token
  attempt-2 adalah trade-off yang disengaja.
- Tidak ada retry *transport* (timeout/429) di sini — itu domain layer transport yang sudah ada.
- `extractJson` mengambil objek JSON pertama yang seimbang; teks JSON ganda tidak didukung
  (di luar kebutuhan decision).
- Validasi hanya di layer decision; pemakaian `StructuredOutput` di path JSON lain
  (mis. tool-call argument repair) bisa menyusul sebagai PR additive terpisah.

## Verifikasi

- `dart test packages/agent_providers/test/structured_output_test.dart` — 14 tes lulus
  (6 extractJson, 4 requestJson/repair, 6 wiring decision termasuk repair choice di luar opsi
  dengan hint eksak, fail-closed `StateError`, `maxAttempts: 1` perilaku lama).
- `dart test packages/agent_providers/test` — 170 tes lulus total.
- `dart analyze packages/agent_providers packages/agent_core` — 0 error (hanya info
  prefer_const pre-existing, identik dengan main bersih).
- `python3 scripts/audit_empty_catch.py .` — PASS.
- Cek tabrakan nomor dokumen (`docs/*.md`) — kosong.
