# 117 — Audit UI Area Lain: Unifikasi Snackbar Status + Header Halaman Settings

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-16 · Area: `apps/agent_flutter` · Sifat: additive-only, tanpa perubahan perilaku fungsional

## Ringkasan

Audit menyeluruh area UI yang belum tersentuh PR sebelumnya (settings, security, integrations,
channels, backup, provider/bot/skill/plugin manager, hooks, training, research, teams, logs,
memory, dll) dengan checklist per-view: hierarki halaman, banner error, tooltip aksi ikon,
token warna, dan konsistensi feedback pengguna.

### Hasil audit (jujur, termasuk temuan yang TIDAK dikerjakan)

- **86 call-site `showSnackBar` mentah** tersebar di 19 view; 29 di antaranya memakai pola
  duplikat `SnackBar(backgroundColor: okColor/failColor)` — 7 varian warna yang sedikit
  berbeda antar-view (drift token). Ini temuan utama.
- **Tooltip IconButton**: semua IconButton yang ditemukan sudah dibungkus `Tooltip` —
  temuan awal "ada yang tanpa tooltip" ternyata false positive setelah dicek ulang.
  **Tidak ada perubahan.**
- **Token warna**: tidak ada warna hard-coded baru di area yang diaudit; drift hanya pada
  pola snackbar (diperbaiki di bawah).
- **Banner error**: view yang memakai pola banner (integrations, provider manager, dll)
  sudah konsisten dengan docs/111 dan docs/116.
- **Hierarki halaman**: semua view utama sudah `PageHeader` (docs/111) kecuali
  **SettingsView** (diperbaiki di bawah) dan **BackupCard** — BackupCard sengaja tidak
  diberi header karena ia card tertanam di dalam halaman lain, bukan halaman mandiri;
  memberinya PageHeader justru merusak hierarki.

## Perubahan

### 1. `showStatusSnack` — helper snackbar status terpadu (`result_snack.dart`)

Helper baru di samping `showResultSnack` (yang tetap dipakai untuk error dengan aksi retry,
docs/115-116):

```dart
showStatusSnack(
  context,
  ok: true,              // ok → token sukses, false → token danger
  message: '…',
  actionLabel: '…',      // opsional
  onAction: () {},       // opsional
);
```

Melakukan `hideCurrentSnackBar` dulu (snackbar tidak menumpuk), memakai token warna tema
(satu sumber kebenaran), dan penanganan `context.mounted` internal.

### 2. Migrasi 29 call-site di 7 view

Semua call-site berpola `okColor/failColor` dimigrasi ke `showStatusSnack`:

| View | Call-site dimigrasi |
|---|---|
| bot_manager_view | 5 |
| hooks_view | 4 |
| integrations_view | 6 |
| plugin_manager_view | 2 |
| provider_manager_view | 6 |
| skills_view | 1 |
| tool_hooks_view | 4 |
| **Total** | **28 + settings (footer) = 29** |

Sekaligus diperbaiki linter `use_build_context_synchronously` di seluruh call-site:
`State.context` memakai guard `mounted`, helper-context (dialog) memakai `context.mounted`.

Sisa call-site `showSnackBar` mentah yang tidak berpola warna (backup_card, chat_page,
agent_config, dst.) **sengaja tidak disentuh** — polanya berbeda (tanpa duplikasi warna),
memaksanya ke helper hanya menambah churn tanpa nilai. Mereka tetap berfungsi normal.

### 3. PageHeader di SettingsView

`SettingsView` kini memakai `PageHeader` (judul `navRouteSettings` + subtitle baru
`settingsSubtitle` + pill status online) — konsistensi hierarki dengan halaman lain
(docs/111). Konten lama tetap utuh, dibungkus `Center > ConstrainedBox(maxWidth: 980)`
agar garis baca tidak terlalu lebar di desktop.

### 4. i18n

Key baru `settingsSubtitle` di `app_en.arb` + `app_id.arb` (file generated
tidak di-commit; CI meregenerasi via `generate: true`).

## Batasan yang jujur

- Helper ini unifikasi **pola**, bukan perubahan visual besar — tampilan snackbar mengikuti
  token tema yang sudah ada.
- 57 call-site snackbar mentah sisanya tidak diseragamkan (polanya tidak duplikatif);
  migrasi penuh bisa jadi kerjaan kecil lanjutan bila diinginkan.
- Audit ini statis (baca kode + checklist), bukan uji visual otomatis; tidak ada
  screenshot-diff.

## Verifikasi

- `flutter analyze` (apps/agent_flutter): **No issues found!**
- `flutter test`: **681 tests passed** (semua, termasuk tes view terdampak)
- `python3 scripts/audit_empty_catch.py .`: **PASS**
- `python3 scripts/audit_docs_index.py .`: **PASS**
