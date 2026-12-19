# 122 — Search Keyless & Kualitas Retrieval (Fase 1)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-18 · Status: **Fase 1 terimplementasi** · PR: vibe/search-quality-e9e0c9

Rencana kerja 6 fase hasil riset 70+ referensi (lihat `docs/90-REFERENSI-OPEN-SOURCE-JURNAL-2026-12-15.md`
untuk pola lama). Dokumen ini mencatat **yang sudah diimplementasikan** dan **yang belum**
pada Fase 1 (kualitas retrieval web di `agent_tools`).

## Yang sudah diimplementasikan (Fase 1)

Semua di `packages/agent_tools/lib/src/web_search.dart` (tool `web_search`, ter-wiring
sejak `builtin.dart` — tidak ada tool baru, wiring contract tidak berubah):

| # | Fitur | Referensi | Lokasi |
|---|---|---|---|
| 1 | Provider keyless kedua **`ddg_lite`** (`lite.duckduckgo.com/lite`, POST form `q`), masuk `providerOrder` setelah `ddg_html`, default aktif. 4xx dianggap endpoint berubah/bot-block → **fallback eligible** (berbeda dari provider ber-key: 401/403 di sana = salah konfigurasi). Parser tabel `a.result-link` + `td.result-snippet` dipasangkan berdasar urutan dokumen; URL redirect `//duckduckgo.com/l/?uddg=` dibongkar. | SearXNG engine ddglite; OpenClaw keyless docs | `WebSearchTool._searchDdgLite`, `_hitsFromDdgLite` |
| 2 | **Dedup near-duplicate SimHash 64-bit** (token FNV-1a, ambang Hamming ≤ 3, hanya untuk cuplikan ≥ 60 char) pada daftar hasil sebelum penomoran sitasi — hasil SERP identik dari provider berbeda (merge mode) atau duplikat soft-404 tidak menghabiskan slot `maxResults`. | Manku et al., "Detecting Near-Duplicates for Web Crawling", WWW 2007 | `WebSearchTool._simhash`, `_hamming64` |
| 3 | **Ekstraksi konten utama ala trafilatura** pada `fetch_pages`: buang `script/style/nav/header/footer/aside/form/noscript/iframe/svg`, pilih `<article>`/`<main>`/`[role=main]` terbesar bila ≥ 40% teks body, jatuh ke body penuh bila tidak. Mengurangi noise navigasi & jejak tracker pada isi halaman yang dikonsumsi model. | Barbaresi, "Trafilatura", ACL 2021 demo | `WebSearchTool._extractMainText` |
| 4 | **Peringatan bukti (refusal hint)**: bila `fetch_pages` aktif dan **semua** pengambilan halaman gagal, output menyertakan bagian `## Peringatan bukti` — model hanya boleh menjawab dari cuplikan SERP atau menyatakan bukti tidak cukup; dilarang mengarang isi halaman yang tidak terbaca. | Attribution & Learning to Refuse (arXiv 2409.11242) | blok output `run()` |
| 5 | Deskripsi tool spec diperbarui (menyebut DDG Lite). | — | `ToolSpec.description` |

### Debugging yang dilakukan selama implementasi

- `doc.body!.remove` tear-off salah target (tipe `Node Function()` vs `void Function(Element)`)
  → ganti ke closure `el.remove()`.
- Test provider lain (`BrightData 401`) menolak karena `ddg_lite` default aktif ikut dicoba
  sebelum BrightData → test mengisolasi dengan `ddgLiteEnabled: false` (intent test dipertahankan:
  401 BrightData tetap tanpa fallback).
- Semantik fallback diputuskan hati-hati: 401/403 pada endpoint keyless = bot-block → lanjut
  chain; 401/403 pada provider ber-key = salah konfigurasi → berhenti (perilaku lama dipertahankan).

### Verifikasi

- `dart analyze` agent_tools: 0 error/warning (37 info pra-ada).
- `dart test` agent_tools: **1259 lulus** (baseline 1252 + 7 test baru
  `test/web_search_phase1_test.dart`; 1 test providers disesuaikan).
- Test baru mencakup: fallback html→lite + penguraian uddg, 403 lite → chain lanjut,
  dedup identik vs beda konten, ekstraksi article vs nav/footer/script, peringatan bukti
  muncul/tidak muncul.
- `python3 scripts/audit_empty_catch.py .` → PASS. `pubspec.lock` tidak berubah (tanpa dep baru).

## Status penutupan Fase 2–6

Status historis di atas telah diperbarui oleh docs/125. Pada source level:

- **Fase 2 selesai:** Wikipedia/Wikidata, OpenAlex/arXiv, DDG JS, dan DBpedia
  tersedia dengan kill-switch dan test mock.
- **Fase 3 selesai:** ringkasan rekursif, token budget, cache semantik
  leksikal/cosine, dan backend rekursif untuk compactor tersedia.
- **Fase 4 selesai (source-level):** spotlighting/datamarking dan output rail
  diimplementasikan; audit OWASP didokumentasikan di docs/125 §2.
- **Fase 5 selesai (source-level):** plan-execute-verify-replan, self-refine,
  routing yang sudah ada, dan retry cap + full jitter ter-wiring.
- **Fase 6 selesai (deterministik):** korpus retrieval, skor gabungan, dan
  korpus tool builtin tersedia.

Yang tetap terbuka hanya validasi host/provider nyata yang dicatat di docs/125 §4;
tidak diklaim sebagai selesai di sandbox.

## Cara pakai (tanpa perubahan pemanggil)

`web_search` tetap satu tool; provider `ddg_lite` aktif otomatis. Matikan bila perlu:

```dart
WebSearchTool(ddgLiteEnabled: false, ...)
```
