# 30 — Roadmap Multi-Profil & Hygiene Rilis

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


> **Catatan status:** seluruh fase H1–H3 dan M1–M5 sudah
> terimplementasi dan merge ke `main` (H1–H3: PR #321; M1–M2: PR #322;
> M3: PR #323; M4+M5: PR ini).
> Source dan test tetap menjadi kontrak implementasi; jangan klaim "implemented"
> sebelum bukti test ada di `main`.

**Terakhir diperbarui:** 5 Desember 2026 (roadmap selesai — H1–H3 dan M1–M5 terimplementasi).

## 0. Prinsip

1. **Additive saja** — perilaku tanpa profil harus identik dengan hari ini;
   tidak ada migrasi paksa, tidak ada file yang diubah formatnya.
2. **Fail-closed** — nama profil tidak valid, registry korup, atau path di
   luar jangkauan wajib ditolak dengan pesan jelas, bukan fallback diam-diam.
3. **Tanpa dependensi baru** — registry profil memakai JSON stdlib (`dart:convert`),
   bukan database.
4. **Secret tidak pernah masuk registry** — `profiles.json` hanya menyimpan
   nama, path, dan deskripsi; kredensial tetap di `SecretStore` (file terenkripsi)
   atau env.
5. Setiap fase = 1 PR dengan test mengikuti konvensi repo (deterministik,
   tanpa jaringan, `dart analyze --fatal-warnings` bersih, audit empty-catch PASS).

## 1. Kondisi saat ini (bukti source)

| Aspek | Fakta | Anchor |
|---|---|---|
| Home daemon | `TIKO_HOME` env override, else `~/.tiko-agent`; config `<home>/config/agent.yaml`, data `<home>/data` | `apps/agent_flutter/lib/daemon/desktop_daemon.dart:70`, `:109-117`, `:164-165` |
| Spawn daemon | Desktop app menyetel env `TIKO_CONFIG` + home saat spawn agentd | `apps/agent_flutter/lib/daemon/desktop_daemon.dart:164-175` |
| CLI config | `tiko config get/set/diff/history/rollback`; path dari `--config` / `TIKO_CONFIG`; revisi di `<dataDir>/config_revisions` | `apps/tiko/bin/tiko.dart:81-86`, `:351`, `:427` |
| Secret | `SecretStore` file terenkripsi TSS2 (Argon2id + XChaCha20-Poly1305), butuh `path` + `passphrase` | `packages/agent_security/lib/src/secret_store.dart:28` |
| Settings GUI | `AppSettings` via SharedPreferences (`ui.*`); koneksi (baseUrl/token) hanya in-memory | `apps/agent_flutter/lib/ui/settings_store.dart`, `apps/agent_flutter/lib/main.dart:151`, `:257-259` |
| Profil | **Tidak ada** — satu home per instalasi; "multi-akun" hanya bisa manual dengan set `TIKO_HOME` sendiri | — |

Kesimpulan: isolasi per-profil secara teknis sudah didukung runtime lewat
`TIKO_HOME`/`TIKO_CONFIG`; yang belum ada adalah **lapisan manajemen profil**
(registry, CLI, GUI) yang membuat isolasi itu nyaman dan aman.

## 2. Desain multi-profil (opsi 3)

### 2.1 Definisi

Profil = pasangan bernama:

```
{
  "name": "kerja",                          // ^[a-z0-9][a-z0-9_-]{0,31}$
  "home": "/home/user/.tiko-agent/profiles/kerja",  // absolut, hasil resolve
  "description": "Akun kerja (server kantor)",
  "createdAt": "2026-12-05T00:00:00Z"
}
```

- **Home profil** mengikuti pola yang sudah ada: `<home>/config/agent.yaml`,
  `<home>/data/`, secret file, log — semuanya terisolasi otomatis karena
  runtime hanya tahu satu home.
- **Registry**: `<default-home>/profiles.json` (default home = `TIKO_HOME` env
  atau `~/.tiko-agent`, sama seperti `DesktopDaemon.agentHome`). Ditulis atomik
  (temp + rename) mengikuti pola snapshot lain di repo.

### 2.2 Resolusi profil (urutan prioritas)

1. `tiko --profile NAME ...` (flag eksplisit)
2. env `TIKO_PROFILE`
3. perilaku lama: `TIKO_HOME`/`TIKO_CONFIG` env atau `--config` flag (kompatibilitas penuh)
4. default home `~/.tiko-agent`

Aturan:

- Flag/env `TIKO_PROFILE` **meng-override** `TIKO_CONFIG`/`--config` bila
  disetel bersamaan → peringatan eksplisit ke stderr, bukan error (profil
  menang, karena lebih spesifik). `TIKO_HOME` tidak dianggap konflik: itulah
  lokasi normal registry profil.
- Nama profil tidak valid (regex di atas, anti path-traversal) → ditolak fail-closed.
- Profil tidak dikenal di registry → ditolak dengan daftar profil yang ada.

### 2.3 CLI (additive)

```
tiko profile list [--json]
tiko profile show [NAME]
tiko profile create NAME [--home PATH] [--description TEKS]
tiko profile use NAME          # set profil aktif di registry
tiko profile delete NAME [--purge]   # default: unregister saja; --purge hapus home (wajib konfirmasi)
```

- `tiko profile use` hanya menandai aktif di registry; sesi daemon yang sedang
  jalan tidak di-restart diam-diam (pesan arahkan ke `tiko daemon restart`,
  konsisten dengan perilaku config saat ini di `tiko.dart:452`).
- `config show` menampilkan profil aktif dan home efektif (transparansi).

### 2.4 GUI

- Dropdown **Profil** di Settings › Koneksi (di atas form baseUrl/token):
  daftar profil dari registry (dibaca via path yang sama), pilihan tersimpan
  di `AppSettings.activeProfile` (key baru `ui.activeProfile`, default `''` =
  perilaku lama).
- Spawn daemon per profil: pass home profil ke `DesktopDaemon` (parameter
  `homeOverride` sudah ada di `agentHome()`), `lastConnection` dikunci per
  profil (map keyed-by-name, bukan variabel tunggal).
- Ikon + label i18n EN=ID wajib sama jumlahnya (konvensi paritas 1081/1081).

### 2.5 Secret & keamanan

- Secret file per profil terisolasi otomatis (berada di home profil).
- Passphrase `SecretStore` tetap dari env — **tidak berubah**; dokumen ini
  tidak memperkenalkan penyimpanan passphrase.
- Persistensi token GUI per profil: **opt-in, default off** (fase M4) — bila
  aktif, token disimpan ke `SecretStore` milik profil, bukan SharedPreferences.
- `delete --purge` hapus rekursif home profil: wajib flag `--yes` eksplisit
  + konfirmasi interaktif; registry ditulis atomik setelahnya; kegagalan
  hapus dilaporkan (tidak empty-catch tanpa `// best-effort`).

### 2.6 Kompatibilitas

- Tanpa `profiles.json` → semua perintah berperilaku persis seperti hari ini.
- `profiles.json` korup → CLI/GUI menolak dengan pesan (fail-closed), tidak
  pernah menimpa otomatis.
- Tidak ada perubahan format `agent.yaml`, `SecretStore`, atau `AppSettings`
  yang bersifat breaking.

## 3. Fase kerja multi-profil

| Fase | Judul | Status | Ringkasan |
|---|---|---|---|
| M1 | `ProfileStore` + registry | ✅ selesai (PR #322) | Model, CRUD, validasi nama, atomic write, test unit — lihat §3.1 |
| M2 | CLI `tiko profile*` + resolusi | ✅ selesai (PR #322) | Flag `--profile`, env, wiring config/data dir, smoke — lihat §3.2 |
| M3 | GUI switcher + spawn per profil | ✅ selesai (PR ini) | Dropdown, `activeProfile`, `lastConnection` per profil, i18n — lihat §3.3 |
| M4 | Persistensi token opt-in | ✅ selesai (PR ini) | Simpan token ke SecretStore profil, default off — lihat §3.4 |
| M5 | Docs + index | ✅ selesai (PR ini) | UPDATE docs/00-INDEX, docs/08, INSTALL — lihat §3.5 |

### 3.1 M1 — ProfileStore (selesai — PR #322)

- Lokasi: `packages/tiko_runtime/lib/src/profile_store.dart` (murni Dart, I/O
  di-inject agar test deterministik — pola sama dengan `SwarmControl(persistPath:)`).
- API: `load()`, `list()`, `upsert()`, `remove()`, `setActive()`, `active()`,
  `resolve({flag, env})` → profil efektif atau null (perilaku lama).
- Validasi: regex nama, path absolut + normalisasi, tolak home yang berada di
  dalam home profil lain (nested).
- Acceptance: `dart test` di paket `tiko_runtime` lulus; test korupsi file →
  error jelas; test nested/traversal → ditolak.

### 3.2 M2 — CLI (selesai — PR #322)

- `tiko profile list|show|create|use|delete` (+ `--json` mengikuti kontrak JSON CLI).
- Flag `--profile NAME` diterima semua command; resolusi §2.2 dipanggil sekali
  di entry `tiko.dart` sebelum `configPath` dihitung.
- Acceptance: smoke `tiko profile create/list/use` di test CLI; `config show`
  menampilkan home efektif; tanpa registry → output identik dengan main hari ini.

### 3.3 M3 — GUI (selesai — PR ini)

- `AppSettings.activeProfile` + settings UI (dropdown) + `DesktopDaemon` per profil.
- Widget test: pindah profil mengubah home yang dioper ke spawn; paritas i18n
  dicek test yang sudah ada.
- Acceptance: `flutter analyze` + `flutter test` hijau di CI (job Flutter client).

### 3.4 M4 — Persistensi token (opt-in, default off) (selesai — PR ini)

- Toggle "Ingat token untuk profil ini" (off default). Bila on: token →
  `SecretStore` di home profil; GUI membaca saat connect, gagal baca → minta
  input ulang (fail-closed, tidak crash).
- Acceptance: test roundtrip dengan `SecretStore` sementara (passphrase test),
  test token hilang → prompt ulang.

### 3.5 M5 — Docs (selesai — PR ini)

- `docs/00-INDEX.md`: baris dokumen ini berubah status "rencana" → per fase
  implemented + baris tabel status implementasi.
- `docs/08-PEDOMAN-PENGEMBANGAN.md`: prosedur menambah profil saat dev/test.
- `INSTALL.md`: bagian "Multi-profil (opsional)".

## 4. Hygiene rilis (opsi 5)

| Fase | Judul | Status | Ringkasan |
|---|---|---|---|
| H1 | `CHANGELOG.md` + backfill | ✅ selesai | Keep-a-Changelog, bahasa Indonesia, backfill dari git log PR #199–#319 — lihat §4.1 |
| H2 | Kebijakan versi | ✅ selesai (kebijakan) | Semver, bump di PR user-visible, sinkron kedua app — aturan tertulis di header CHANGELOG; consolidasi `Unreleased` → `[0.3.0]` 2026-12-08; pembuatan tag git/GitHub Release tetap ditunda keputusan pemilik repo — lihat §4.2 |
| H3 | Audit paritas docs | ✅ selesai | Script `scripts/audit_docs_index.py` di CI (menemukan & menutup 2 dokumen yatim: docs/13, docs/26) — lihat §4.3 |

### 4.1 H1 — CHANGELOG (selesai)

- Format Keep a Changelog (`Unreleased` / versi, kategori: Added/Changed/Fixed/Security).
- Backfill ringkas dari `git log --oneline` + judul PR yang sudah merge
  (#199–#319); tidak menulis ulang sejarah, cukup 1–3 baris per PR.
- Terimplementasi: `CHANGELOG.md` (bagian `Unreleased` + backfill per periode
  2026-11-26 – 2026-12-05).
- Aturan berjalan: setiap PR yang mengubah perilaku user-visible wajib menambah
  entri `Unreleased` (masuk checklist review); PR internal (docs/test/CI)
  tidak wajib.

### 4.2 H2 — Kebijakan versi

- Saat ini (setelah konsolidasi 2026-12-08): `apps/tiko` 0.3.0,
  `apps/agent_flutter` 0.2.0 (pra-1.0, minor =
  fitur, patch = fix); konstanta `tikoVersion` di tiko_runtime disinkronkan.
  Seluruh isi `Unreleased` sejak backfill 2026-12-05 dikonsolidasikan menjadi
  entri `[0.3.0] - 2026-12-08` di CHANGELOG.
- Aturan: bump versi di PR yang memuat perubahan user-visible; dua pubspec
  boleh beda ritme (CLI vs GUI rilis terpisah) tapi keduanya dicatat di
  CHANGELOG dengan nama paket.
- Tag rilis: `v<versi>` per app (`tiko-v0.3.0`, `gui-v0.2.0`) bila mulai tagging;
  keputusan tagging ditunda sampai H1 selesai.

### 4.3 H3 — Audit paritas docs (selesai)

- Script ringan `scripts/audit_docs_index.py`: setiap `docs/NN-*.md` harus
  tercantum di `docs/00-INDEX.md` (dan sebaliknya), exit 1 bila ada yang
  hilang — mencegah dokumen yatim lagi (lihat pelajaran docs/26 yang sempat
  tidak masuk index).
- Terimplementasi: script + step CI `Audit docs index parity (H3)` di job
  `Dart analysis, tests and CLI smoke`; pertama dijalankan langsung menemukan
  dan menutup 2 dokumen yatim (docs/13, docs/26).
- Checklist manual per merge besar: status tabel index masih benar, klaim
  "implemented" ada bukti test, tanggal pembaruan dokumen disentuh.
- Menjalankan script di CI job `Analyze (python)` (murah, murni filesystem).

## 5. Matriks test (multi-profil)

| Area | Test | Lokasi rencana |
|---|---|---|
| Registry CRUD + korupsi + traversal | unit deterministik | `tiko_runtime/test/profile_store_test.dart` |
| Resolusi prioritas flag/env/legacy | unit | idem |
| CLI list/create/use/delete + `--json` | smoke CLI | test CLI existing pattern |
| GUI dropdown + spawn home per profil | widget test | `apps/agent_flutter/test/` |
| Token opt-in roundtrip + gagal baca | unit + widget | idem |
| Tanpa registry = perilaku lama | regresi | idem |

## 6. Risiko & mitigasi

| Risiko | Mitigasi |
|---|---|
| Pengguna menghapus home berisi data penting (`--purge`) | Default hanya unregister; purge wajib `--yes` + konfirmasi interaktif + path dicek bukan home default |
| Registry korup → semua command gagal | Pesan eksplisit + cara pulih (hapus/rename file), tidak pernah auto-rewrite |
| Perilaku lama berubah diam-diam | Tanpa `profiles.json` semua jalur identik; test regresi eksplisit |
| Nested home (profil di dalam profil) | Validasi M1 menolak; resolve path sebelum simpan |
| Paritas i18n pecah (key baru) | EN=ID ditambah berpasangan; test paritas existing menggagalkan CI |
| Scope creep ke sinkronisasi cloud/akun | Di luar lingkup (§7), ditolak di review |

## 7. Di luar lingkup (eksplisit)

- Sinkronisasi profil antar-perangkat, multi-akun cloud/OAuth, rotasi
  passphrase SecretStore, dashboard manajemen profil yang rumit, FCM/push.
- Keputusan tagging rilis & publikasi artefak (menunggu H1 + keputusan pemilik repo).

## 8. Urutan pengerjaan yang disarankan

1. **H1 + H3** dulu (hygiene) — kecil, menutup utang docs, dan memberi
   CHANGELOG yang siap mencatat fase M1–M5.
2. **M1 → M2** (fondasi + CLI) — satu PR, test penuh, tanpa GUI.
3. **M3** (GUI) — PR terpisah setelah CLI stabil.
4. **M4 + M5** — penutup (opt-in secret + docs final, status index diubah).

Estimasi kasar: H1+H3 ≈ 1 PR kecil; M1+M2 ≈ 1 PR sedang; M3 ≈ 1 PR sedang;
M4+M5 ≈ 1 PR kecil–sedang.
