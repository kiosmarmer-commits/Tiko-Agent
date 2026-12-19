# 70 — Memori A-Mem Self-Organizing + Audit Survey (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Melengkapi checklist docs/63: A-Mem (arXiv 2502.12110) kini tersedia
sebagai **graph catatan self-organizing** di atas layer memori Tiko,
dengan audit jujur terhadap dua paper referensi dan satu survey.

## 1. Implementasi (`packages/agent_core/lib/src/amem_notes.dart`)

Empat mekanisme inti A-Mem, semuanya **deterministik tanpa LLM** (konvensi
repo: scoring deterministik, waktu tersuntik):

| Mekanisme A-Mem (paper §3) | Implementasi Tiko |
|---|---|
| Keyword generation | tokenizer `[a-z0-9]+` + stoplist ID/EN + buang token ≤1 karakter |
| Contextual description | kalimat pertama konten, clip 160 karakter |
| Link generation | Jaccard token antar catatan ≥ 0.12 → tautan dua arah ber-skor |
| Note evolution | similarity > 0.7 → perkaya catatan lama (gabung keyword/tag, `evolution_count++`, riwayat ≤8 entri) — bukan entri baru |

Retrieval: skor langsung (Jaccard query × keyword) + bonus 0.5 × skor
tetangga terbaik satu hop (graph traversal), top-k deterministik dengan
tie-break id. Persisten JSON (`toJson`/`loadJson`), kapasitas default
500 catatan (penuh → error jelas, bukan eviksi diam-diam).

## 2. Tool `memory_amem` (opt-in)

```yaml
agent:
  memory_amem: true   # default off — tanpa ini tool tidak terdaftar
```

Aksi: `add` (auto evolve), `search` (skor + `direct` + `via_link`),
`related` (tetangga langsung), `stats` (jumlah catatan/link,
most-linked), `remove` (putus tautan dua arah). State lokal di
workspace `.amem/notes.json`. Knob masuk whitelist config API
(`agent.memory_amem: bool`) — pengaktifan hanya membuka tool lokal,
tidak mengirim data keluar.

## 3. Audit jujur vs paper & survey

**A-Mem (arXiv 2502.12110)** — empat mekanisme inti terpenuhi; yang
sengaja BERBEDA:

- Paper memakai LLM untuk keyword/description/link; Tiko deterministik
  (tokenizer + Jaccard). Konsekuensi jujur: link generation berbasis
  overlap literal — sinonim/parafrase TIDAK bertaut. Paritas penuh butuh
  embedding (`memory.embed`) — antrean tindak lanjut, bukan bagian PR ini.
- Evolusi paper menulis ulang catatan via LLM; Tiko menggabungkan
  keyword/tag + riwayat — konten lama tidak diubah tanpa instruksi.

**Mem0 (arXiv 2504.19413)** — konsolidasi gaya Mem0 (extract → resolve
ADD/UPDATE/DELETE) sudah ada sebagai **provider cloud** di layer memori
(`agent_memory` — adapter `mem0`), bukan digandakan lokal. Pipeline
resolve deterministik lokal untuk fakta tunggal tidak dibangun — overlap
dengan A-Mem evolution di sini; dibangun bila kebutuhan nyata muncul.

**Survey arXiv 2512.13564 (memory agent)** — audit kualitatif terhadap
taksonomi survey: Tiko kini mencakup (a) memory layer episodic→semantic
dengan decay Ebbinghaus (`memory_layers.dart`), (b) memori self-organizing
ber-graph (dokumen ini), (c) memory provider eksternal (mem0, honcho,
supermemory, hindsight, retaindb, byterover, memobase), (d) workflow
memory via `tiko skills distill` (docs/32). Retrieval multi-hop di
  atas graph kini **ter-wiring** (docs/79: tool opt-in
  `memory_multihop`, EntityGraph deterministik — varian tanpa reasoning
  LLM). YANG BELUM: evaluasi LongMemEval
angka (GAP-6 docs/63 — butuh env staging).

## 4. Test

- `agent_core/test/amem_notes_test.dart` — tokenizer/stoplist, Jaccard,
  link dua arah, evolution (bukan duplikat), search + bonus tetangga,
  remove memutus tautan, JSON roundtrip.
- `agent_tools/test/memory_amem_test.dart` — state workspace, semua
  aksi, validasi argumen, id tidak ditemukan.
- `tiko_runtime/test/tiko_config_test.dart` — `agent.memory_amem`
  default off + whitelist.

## 5. Batasan jujur

- Tanpa embedding: link/evolve berbasis overlap literal (lihat §3).
- Satu graph per workspace (`.amem/notes.json`) — tidak lintas sesi
  otomatis; integrasi ke `MemoryStore` utama menunggu kebutuhan nyata.
- Kapasitas 500 default; eviksi tidak ada (error jelas) — sesuai
  prinsip fail-closed.
