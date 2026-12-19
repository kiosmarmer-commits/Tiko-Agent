# 22 — Referensi Pencarian: File, Memori, Web, Basis Kode, Database, RAG, Paper, Real-Time, Tool, Log

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-11-30 · Status: **Referensi + implementasi awal** — provider
keyless `ddg_html` (SERP penuh) + fallback chain anti-kosong terimplementasi
(web_search); sisanya roadmap §3.

## 1. Latar & pertanyaan

Domain pencarian yang diminta: file, memori AI, website, basis kode, database,
aplikasi terhubung, basis pengetahuan (RAG), dokumentasi library, paper
ilmiah, data real-time, daftar tool, log & observability — termasuk pencarian
website yang perlu login. Pertanyaan: algoritma Tiko saat ini bagaimana, dan
paper/referensi apa yang relevan untuk masing-masing domain?

## 2. Tabel referensi (30; dicari & diverifikasi via web pada 2026-11-30)

### A. Fusi & ranking umum (memori, RAG, kode)

| # | Referensi | Venue | Relevansi Tiko |
|---|---|---|---|
| 1 | [RRF — Reciprocal Rank Fusion](https://dl.acm.org/doi/10.1145/1571941.1572114) (Cormack et al. 2009) | SIGIR 2009 | Fusi rank tanpa kalibrasi skor; sudah dipakai `semantic_code_index` & `rag_pipeline` (hybrid BM25+cosine) |
| 2 | [BM25 + BM25F](https://arxiv.org/abs/0907.4494) (Robertson & Zaragoza 2009) | FnTIR | Baseline `FtsIndex` (k1=1.2, b=0.75); BM25F multi-field = upgrade berbobot title/path/content |
| 3 | [DPR](https://arxiv.org/abs/2004.04906) (Karpukhin et al. 2020) | EMNLP 2020 | Blueprint dual-encoder untuk `vector_index` bila `memory.embed` aktif |
| 4 | [SPLADE](https://arxiv.org/abs/2107.05720) (Formal et al. 2021) | arXiv | Learned sparse: expansion term di inverted index — jalur upgrade `FtsIndex` (hati-hati lisensi splade-v3 CC-BY-NC-SA) |
| 5 | [ColBERTv2](https://arxiv.org/abs/2112.01488) (Santhanam et al. 2022) | NAACL 2022 | Late interaction per-token untuk rerank presisi tinggi |
| 6 | [The Fusion Tax](https://arxiv.org/abs/2610.30612) (2026) | arXiv | Kapan hybrid justru menurunkan mutu: RRF responsif terhadap mutu sisi leksikal — argumen menjaga BM25 berkualitas, bukan membuangnya |
| 7 | [Corrective RAG benchmark text-and-table](https://arxiv.org/abs/2604.01733) (2026) | arXiv | Hybrid+RRF mengalahkan query-rewrite saja di dokumen kaya istilah — validasi pendekatan Tiko untuk kode/log |
| 8 | [HyDE](https://arxiv.org/abs/2212.10496) (Gao et al. 2022) | ACL 2023 | Query expansion via dokumen hipotetis — kandidat upgrade RAG bila provider LLM tersedia (off default) |

### B. Basis kode & file

| # | Referensi | Venue | Relevansi Tiko |
|---|---|---|---|
| 9 | [CodeSearchNet](https://arxiv.org/abs/1909.09436) (Husain et al. 2019) | arXiv | Benchmark standar code search; korpus docstring-function |
| 10 | [GraphCodeBERT](https://arxiv.org/abs/2009.08366) (Guo et al. 2021) | ICLR 2021 | Data flow graph meningkatkan MRR 0.693→0.713 — arah indexing struktural |
| 11 | [NS3 — Neuro-Symbolic Code Search](https://arxiv.org/abs/2205.10674) (2022) | NeurIPS 2022 | Rerank simbolik di atas kandidat neural — pola murah tanpa GPU |
| 12 | [Embeddings vs. Grep](https://arxiv.org/abs/2611.20455) (2026) | arXiv | BM25 whole-file + LLM "tebak identifier" menyamai dense — justifikasi `grep`+`code_search`+query expansion |
| 13 | [Code Isn't Memory — structural codebase index](https://arxiv.org/abs/2606.22417) (2026) | arXiv | Vector + graph definisi/call-edge + lexical per repo — roadmap `code_semantic_search` |
| 14 | [CodeCompass](https://arxiv.org/abs/2602.20048) (2026) | arXiv | Dependensi arsitektural tak-terlihat lexical maupun vektor — navigasi graph +23 poin pada kelas G3 |
| 15 | [Small Agents with Semantic Search (colgrep)](https://arxiv.org/abs/2610.05099) (2026) | arXiv | Agent kecil dilatih merumuskan query + membaca hasil → lokalization lebih baik dari grep langsung |

### C. Memori AI

| # | Referensi | Venue | Relevansi Tiko |
|---|---|---|---|
| 16 | [HippoRAG](https://arxiv.org/abs/2405.14831) (Gutiérrez et al. 2024) | NeurIPS 2024 | KG + Personalized PageRank untuk multi-hop recall; 2Wiki R@5 +21,6 vs ColBERTv2 — roadmap `memory_search` multi-hop |
| 17 | [MemGPT](https://arxiv.org/abs/2310.08560) (Packer et al. 2023) | arXiv | Memori hierarkis main-context/external — paralel layer memori Tiko |
| 18 | [GraphRAG](https://arxiv.org/abs/2404.16130) (Edge et al. 2024) | arXiv | Ringkasan query-focused dari graf komunitas — GraphRAG-lite Tiko sudah ada (docs/18) |

### D. Website keyless & ber-login

| # | Referensi | Venue | Relevansi Tiko |
|---|---|---|---|
| 19 | [Beyond Browsing: API-Based Web Agents](https://arxiv.org/abs/2410.16464) (2024) | ACL 2025 Findings | API-based agent mengalahkan browsing agent di WebArena — utamakan API/HTTP sebelum CDP |
| 20 | [WebArena](https://arxiv.org/abs/2307.13854) (Zhou et al. 2024) | ICLR 2024 | Benchmark situs self-hosted dengan alur **authenticated** — acuan uji browser CDP Tiko di situs ber-login |
| 21 | [Mind2Web](https://arxiv.org/abs/2306.06070) (Deng et al. 2023) | NeurIPS 2023 | Generalisasi lintas situs nyata |
| 22 | [Online-Mind2Web — Illusion of Progress](https://arxiv.org/abs/2504.01382) (2025) | arXiv | Klaim agen web sering over-optimis — wajib eval online jujur |
| 23 | [AgentHeal — access barriers](https://arxiv.org/abs/2610.39234) (2026) | arXiv | Pemulihan goal saat resource terhalang (login/paywall) — pola fail-justly untuk browser tool |

### E. Database, paper, real-time, tool, log

| # | Referensi | Venue | Relevansi Tiko |
|---|---|---|---|
| 24 | [BIRD](https://arxiv.org/abs/2305.03111) (Li et al. 2023) | NeurIPS 2023 D&B | Text-to-SQL skala nyata (nilai DB penting, bukan hanya skema) — desain tool DB read-only Tiko |
| 25 | [Spider 2.0](https://arxiv.org/abs/2411.07763) (Lei et al. 2024) | ICLR 2025 | Enterprise workflow multi-dialek: agen o1 hanya 21,3% — ekspektasi jujur untuk tool SQL |
| 26 | [SPECTER](https://arxiv.org/abs/2004.07180) (Cohan et al. 2020) | ACL 2020 | Embedding dokumen ilmiah berbasis citation graph — rerank hasil pencarian paper |
| 27 | [Streaming RAG](https://arxiv.org/abs/2508.05662) (Zhu et al. 2025) | AAAI 2026 | Indeks streaming untuk knowledge base yang terus berubah — pola ingest real-time |
| 28 | [Temporal RAG freshness (recency prior)](https://arxiv.org/abs/2509.19376) (2025) | arXiv | Fusi skor semantik + prior recency half-life — murah, domain-agnostic |
| 29 | [ToolRet](https://arxiv.org/abs/2503.01763) (Shi et al. 2025) | arXiv | Benchmark retrieval tool (7,6k task, 43k tools) — IR model lemah di tool retrieval; dasar `tool_search` |
| 30 | [LogGPT](https://arxiv.org/abs/2309.14482) (Han et al. 2023) + [LogGPT/ChatGPT](https://arxiv.org/abs/2309.01189) (Qi et al. 2023) | arXiv | Language model untuk log anomaly; acuan rerank/anomaly pada pencarian log |

## 3. Status Tiko per domain + roadmap

| Domain | Status sekarang | Paper kunci | Roadmap |
|---|---|---|---|
| File | `grep` (regex, read-only) + **R1** ekspansi identifier: `termsOf` memecah camelCase/snake_case jadi token tambahan (`code_search_tool.dart`) | 12, 15 | R1 selesai (split identifier lokal, tanpa LLM) |
| Memori AI | `memory_search` **BM25F dua field** (teks w=1.0 + kind w=0.6, IDF Lucene, saturasi TF, normalisasi panjang berbobot) + **R11** recency half-life opsional (`recencyHalfLifeDays`, 0.5^(umur/halfLife)) + **R3** `linkFacts` HippoRAG-lite: entitas (df ≤ 3, len ≥ 4) menautkan fakta terkait ke kandidat (rasio 0.3×, opt-in) | 2, 16, 17, 27, 28 | R2+R3+R11 selesai |
| Website keyless | `web_search` chain 13 provider — `ddg_html` SERP keyless + **R4** cache SERP TTL 5 menit + fallback 429 + backoff eksponensial per-provider (60s×2^n, cap 15 menit) + **R4b** jitter 0.8–1.2× & metrik per-provider (`providerStats` + seksi "Statistik provider" di output) | 19 | R4+R4b selesai |
| Website ber-login | Browser CDP lokal/remote + approval gate; tanpa alur login otomatis | 20–23 | R5: sesi login persisten ber-consent (profile browser terpisah, secret vault); eval ala WebArena self-hosted |
| Basis kode | `code_search` (BM25-lite + R6-lite chunking per-definisi) + `code_semantic_search` (hybrid RRF, hashing fallback) + `code_context action=graph` (call-edge deterministik) | 9–14 | R6 selesai (parsial): call-edge graph + chunking per-fungsi via regex deterministik + AST-lite brace-depth (tanpa dependensi, docs/27); sisa: AST nyata per-bahasa — **pembaruan 2026-12-19 (docs/129): Dart sudah full AST via `package:analyzer`; tree-sitter multi-bahasa menjadi fase 2** |
| Database | tool `db_search` **baru**: SQLite read-only (`OpenMode.readOnly`), satu pernyataan SELECT/WITH, denylist ATTACH/PRAGMA/DDL/tulis, cap 50 baris & 2000 sel, allowlist path `agent.db_search_paths` (kosong = nonaktif), introspeksi skema tanpa query; **R7-lanjutan**: tool `nl_to_sql` (opt-in `agent.nl_to_sql`, default false) — pertanyaan bahasa natural → satu pernyataan SELECT/WITH via LLM auxiliar (skema diambil otomatis dari db), diverifikasi ulang `sql_guard`, eksekusi read-only via `db_search` (`execute` default false = hanya hasilkan SQL; tanpa generator → fail-closed) | 24, 25 | R7 + R7-lanjutan (NL-to-SQL) selesai; lanjutan: indeks metadata db |
| RAG | `rag_pipeline` hybrid + Self-RAG gate + **R9** tool `docs_ingest` + **R8** HyDE opsional: `agent.rag_hyde` (default off) → `hypothesizer` di-wire via LLM aux, 1 paragraf ≤ 100 kata, timeout 15s, fail-soft (throw = lanjut tanpa variant) | 1, 6, 7, 8, 19 | R8+R9 selesai; corrective loop ala Self-RAG diperluas |
| Dokumentasi library | MCP `deepwiki` + `web_fetch` | 19 | R9: ingest docs lokal (docset/dart doc) ke indeks RAG khusus |
| Paper ilmiah | `web_search` kategori `science` (SearXNG) + **R10** rerank SPECTER-lite otomatis: pseudo-embedding hashing n-gram + leksikal judul 2x + boost tahun terbaru (lokal, tanpa key, deterministik) + **R10b** tool `paper_metadata`: ekstrak DOI/arXiv/tahun/venue/judul/BibTeX dari teks paper | 26 | R10 + R10b selesai (PR #287) |
| Data real-time | Scheduler + gateway polling; tanpa freshness-aware retrieval | 27, 28 | R11: prior recency half-life di rerank RAG & memori (opsional config) |
| Daftar tool | `tool_search` (BM25 atas spec tool) + **R12** benchmark ToolRet-lite: 20 tool, 15 query Indonesia ber-ground-truth, gate regresi top-1 ≥ 0.6 & top-3 ≥ 0.8 + peta sinonim diperluas (ubah/patch/edit, berita, temukan, backup→cron, tabel→db, biaya→cost, error→log, dst.) | 29 | R12 selesai (test `tool_search_benchmark_test.dart`) |
| Log & observability | tool `log_search`: BM25 atas cost ledger + activity tracker + output job + error memory + **R13b** filter waktu `last`/`since`/`until` + **R13c** `group: 'templates'`: clustering template (normalisasi `<ts>`/`<id>`/`<n>`), top-20 cluster + count + contoh | 30 | R13+R13b+R13c selesai |

Prinsip implementasi sama dengan docs/20: additive, fail-closed, default off
untuk fitur ber-LLM/ber-jaringan, tanpa dependensi berat.

## 4. Implementasi terlantik di PR ini (S-1)

- **`ddg_html`** — provider keyless baru di `web_search.dart`: SERP penuh via
  `html.duckduckgo.com` (parser `.result__a`/`.result__snippet`, pembongkaran
  redirect `uddg`, UA browser, 429/5xx fallback-eligible, SSRF check base URL).
- **Fallback chain anti-kosong** — provider yang mengembalikan 0 hasil kini
  di-skip ke provider berikutnya (sebelumnya: hasil kosong = jawaban akhir;
  DDGS Instant Answer sering kosong untuk query umum sehingga chain mati di
  provider pertama yang "sukses").
- Test `web_search_ddg_test.dart` (DDG-S1..S3) + kontrak tavily diperbarui.

## 5. Referensi terkait internal

- Riset sebelumnya: [docs/18](18-AUDIT-PAPER-2026-11-28.md), [docs/20](20-REFERENSI-AI-TRAINING-2026-11-30.md).
- Status tools & sandbox: [docs/03](03-TOOLS-MCP-SKILLS.md); RAG & memori: [docs/04](04-MEMORI-DB-PENCARIAN.md).
