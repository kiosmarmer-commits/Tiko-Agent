# 116 — Error UX Per-Kode API

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-16 · Status: Implemented · Bahasa: Indonesia

Field `ApiError.retryable` + `ApiErrorCode` sudah ada sejak GUI-P0-03 tetapi
belum pernah dipakai UI — semua error ditampilkan sebagai `e.toString()`
teknis (`ApiError(network: SocketException...)`) tanpa pembedaan kode. PR ini
menuntutaskannya.

## 1. Mapper `describeApiError` / `apiErrorRetryable`

File baru `ui/api_error_present.dart`:

- `describeApiError(loc, error)` — memetakan kode ke hint yang bisa
  ditindaklanjuti (network → "pastikan daemon berjalan", timeout → "daemon
  mungkin sibuk", unauthorized → "token tidak valid/kadaluarsa",
  notImplemented → "belum tersedia di versi daemon", rateLimited, server,
  forbidden, notFound) + detail teknis dari pesan server. Kode
  `invalidRequest`/`conflict`/`unknown` sudah membawa pesan server yang
  spesifik → diteruskan apa adanya (tanpa hint ganda). `loc == null`
  fallback ke locale template (id) — dipakai ChatController yang memakai
  `ChatLabels`, bukan `AppLocalizations`.
- `apiErrorRetryable(error)` — data nyata dari `ApiError.retryable`
  (network/timeout/5xx/429). Non-`ApiError` → false (fail-closed): UI tidak
  menjanjikan pemulihan yang tidak pasti.

## 2. Wiring

- **app_state** (21 call-site): semua `e.toString()` di loader halaman
  (admin, integrations, agent config, digest, audit, artifacts, memory
  explorer, training, runs, mission, research, teams, swarm, e-stop,
  insights, mission board, surfaces, kurasi memori) diganti
  `_describeApiError(e)` — banner error kini menjelaskan penyebab + cara
  pulih.
- **Chat**: pesan gagal turn (`labels.failed`) dan snackbar composer kini
  memakai mapper. Retry composer dibuat kondisional: hanya ditawarkan bila
  `apiErrorRetryable` — error permintaan invalid tidak lagi mendapat tombol
  retry yang akan gagal identik.
- **lessons_view**: dua titik `_error = '$e'` ikut dimigrasi (list + distill).

## 3. Yang sengaja tidak dibuat

- Visibility tombol retry pada `StatusViews.errorBanner` per halaman tidak
  diubah — refresh tetap aman untuk semua kode; menggantinya butuh
  plumbing objek error (bukan string) ke tiap halaman, tidak sebanding.
- Pesan error daemon lokal tidak diterjemahkan — detail teknis tetap apa
  adanya agar tidak ada informasi hilang.

## Verifikasi

- `flutter test` agent_flutter: 681 passed (6 tes baru
  `api_error_present_test.dart`: hint per kode id/en, passthrough
  invalidRequest, non-ApiError fail-closed, matriks retryable).
- `flutter analyze` agent_flutter: 0 issue.
- `python3 scripts/audit_empty_catch.py .` PASS.
- Key l10n baru: `errorNetwork/Timeout/Unauthorized/Forbidden/NotFound/
  NotImplemented/RateLimited/Server` (en + id); generated di-regenerasi
  build dan tidak di-commit.
