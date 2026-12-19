# 123 — Search Provider Keyless Resmi (Fase 2)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-18 · Status: **Fase 2 terimplementasi** · Branch: vibe/search-keyless-official-e9e0c9

Lanjutan `docs/122-SEARCH-KEYLESS-KUALITAS-RETRIEVAL-2026-12-18.md`. Fase 2 menambahkan tiga
provider keyless **resmi** (API stabil, bukan scraping HTML yang rawan berubah) ke tool
`web_search` di `packages/agent_tools/lib/src/web_search.dart`. Tidak ada tool baru —
ter-wiring sejak `builtin.dart`, wiring contract tidak berubah.

## Yang sudah diimplementasikan (Fase 2)

| # | Fitur | Referensi | Lokasi |
|---|---|---|---|
| 1 | Provider **`wikipedia`** (MediaWiki API `action=query&list=search`, keyless resmi). Snippet HTML di-strip, URL artikel dibangun dari judul (`https://<lang>.wikipedia.org/wiki/<judul underscore>`). Bahasa dapat dikonfigurasi via `wikipediaLang` (default `en`). Default aktif, posisi terakhir di chain (sumber ensiklopedis, bukan SERP umum). | MediaWiki API docs; Keyless search (keyless.org) | `WebSearchTool._searchWikipedia` |
| 2 | Provider **`openalex`** (`/works?search=`, API akademik keyless terbuka). Abstrak inverted index (`abstract_inverted_index`) direkonstruksi jadi teks utuh; URL diutamakan DOI, jatuh ke ID OpenAlex. Hanya dipanggil untuk kategori `science` (gating kategori, tidak membebani query umum). | OpenAlex API docs (priestley et al., Scientometrics 2024) | `WebSearchTool._searchOpenalex`, `_abstractFromInvertedIndex` |
| 3 | Provider **`arxiv`** (Atom API `export.arxiv.org/api/query?search_query=all:`). Parser Atom (`entry > id/title/summary`) via html_parser, whitespace dirapikan. Sama seperti openalex: hanya kategori `science`. | arXiv API manual | `WebSearchTool._searchArxiv`, `_hitsFromArxiv` |
| 4 | Urutan provider diperbarui (`providerOrder`): searxng, tavily, openalex, arxiv (science), ddgs, ddg_html, ddg_lite, wikipedia, brave, dst. Deskripsi spec diperbarui (menyebut OpenAlex/arXiv/Wikipedia). | — | `WebSearchTool.providerOrder`, `ToolSpec.description` |
| 5 | Semantik fallback keyless: 4xx apapun pada tiga provider resmi ini → `fallbackEligible: true` (endpoint bisa rate-limit/bot-block; chain lanjut), konsisten dengan `ddg_lite`. Provider ber-key tetap 401/403 = salah konfigurasi → fail-fast. | — | handler status per provider |

Kill-switch per provider (default aktif, semua bisa dimatikan): `wikipediaEnabled`,
`openalexEnabled` (+ `openalexBaseUrl`), `arxivEnabled` (+ `arxivBaseUrl`).

## Debugging yang dilakukan selama implementasi

- Test `web_search fails gracefully without SearXNG` (`test/mcp_and_search_test.dart`) gagal:
  kini Wikipedia default aktif bisa menjawab meski SearXNG mati, sehingga `isError` tidak lagi
  `true`. Diperbaiki dengan mengisolasi test (menonaktifkan semua provider keyless default-on:
  `ddgHtmlEnabled/ddgLiteEnabled/wikipediaEnabled/openalexEnabled/arxivEnabled: false`) —
  intent test (SearXNG-only → error anggun) dipertahankan. Pola yang sama dengan penyesuaian
  test providers pada Fase 1.
- Test isolasi provider `BrightData 401` dan `Apify` pada `test/web_search_providers_test.dart`
  ditambah `ddgLiteEnabled: false, wikipediaEnabled: false` agar provider keyless default-on
  tidak ikut menyela sebelum provider yang diuji.
- Gating kategori: query tanpa kategori `science` tidak boleh memanggil OpenAlex/arXiv
  (diuji eksplisit: tool sendiri dengan mock client — openalex tidak pernah dihit).

## Verifikasi

- `dart format` bersih; `dart analyze` agent_tools: **0 error/warning** (2 info terkait
  web_search pra-ada di main: `web_search.dart:351` curly braces, `_html` di test Fase 1).
- `dart test` agent_tools: **1266 lulus** (baseline 1259 setelah Fase 1 + 7 test baru
  `test/web_search_phase2_test.dart`).
- Test baru mencakup: W1 parse Wikipedia + strip snippet + URL judul, W2 403 → chain lanjut,
  O1 rekonstruksi abstrak inverted-index + DOI, O2 gating kategori general tidak memanggil
  OpenAlex, A1 parse Atom arXiv, A2 OpenAlex 500 → fallback ke arXiv, K1 semua kill-switch off.
- `python3 scripts/audit_empty_catch.py .` → PASS. `python3 scripts/audit_docs_index.py .` → PASS.
- Tanpa dependensi baru (`pubspec.lock` tidak berubah).

## Status penutupan

Sisa Fase 2 dan Fase 3–6 kini sudah diimplementasikan di source level; lihat
[docs/125](125-GAP-CLOSURE-2026-12-18.md) untuk bukti, wiring, dan batasan.
DDG JS, Wikidata, dan DBpedia melengkapi provider sebelumnya. Keamanan,
planning/replan/self-refine, retry, serta evaluasi retrieval/tool-use juga sudah
memiliki implementasi dan test deterministik.

Validasi provider LLM nyata, staging, perangkat, dan dataset produksi tetap
pekerjaan host yang tidak diklaim selesai di sandbox.
