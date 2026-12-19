# 79 — Wiring Multi-hop Memory + Baris Cache GUI Insights (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Melanjutkan pola docs/78: modul yang sudah dibangun kini ter-wiring ke
host. Dua item tertutup:

## 1. `memory_multihop` — retrieval multi-hop HippoRAG (docs/70 sisa)

docs/70 §3 mencatat sisa audit A-Mem: "retrieval multi-hop dengan
reasoning di atas graph" belum ter-wiring. Modulnya sendiri sudah ada
sejak F29: `EntityGraphMemory` (`packages/agent_memory/lib/src/
entity_graph.dart`) — ekstraksi entitas deterministik (tanpa LLM) +
Personalized PageRank (arXiv 2405.14831).

- **Tool baru** `memory_multihop` (`packages/tiko_runtime/lib/src/
  memory_multihop_tool.dart`), aksi `search` + `status`:
  - Sumber kebenaran = provider fakta aktif runtime (`state == active`
    dan bi-temporal valid, F25) — graf hanyalah **indeks turunan**;
    fakta yang dihapus dari memori tidak pernah dikembalikan (search
    memfilter terhadap peta fakta aktif).
  - Pertanyaan lewat entitas perantara tetap menemukan fakta target
    ("di mana Alice bekerja kota apa?" → Alice → Acme → Paris) — tidak
    mungkin bagi FTS/vektor murni.
  - Fail-closed: query tanpa entitas cocok → hasil kosong, tidak pernah
    menebak; query kosong ditolak; backend tak dikenal → fakta kosong.
  - Persist indeks atomik best-effort ke `data/memory/entity_graph.json`
    (inspeksi/debug); kegagalan disk tidak menggagalkan search.
- **Opt-in**: knob `agent.memory_multihop` (default off, pola
  `agent.memory_amem`). Tanpa knob, tool tidak terdaftar (nol regresi).
- Batasan jujur: indeks inkremental — entri fakta yang sudah dihapus
  tetap menyumbang massa PPR (terdilusi sedikit) sampai cap eviksi;
  ekstraksi entitas deterministik tidak menangkap entitas tanpa kapital.

## 2. Kartu Insights GUI menampilkan lampiran cache (docs/78 lanjutan)

docs/78 §2 sempat menyatakan angka "ikut tampil di GUI tanpa perubahan" —
**klaim terlalu optimis**: `InsightsCard` saat itu hanya merender
overview/models. Kini diperbaiki:

- Baris `Cache prompt: hit-rate …%` (dari `cache_accounting`) dan
  `Cache tool: … hit · … miss · … entri` (dari `tool_cache`) dirender
  bila section-nya aktif; knob off (`enabled: false`) tidak dirender.
- l10n id/en: `insightsCacheHitRateLine`, `insightsToolCacheLine`.

## 3. Test

| File | Cakupan |
|---|---|
| `packages/tiko_runtime/test/memory_multihop_tool_test.dart` | multi-hop via entitas perantara, fail-closed (query tanpa entitas/kosong/non-aktif), idempoten, top_k, aksi tak dikenal |
| `packages/tiko_runtime/test/tiko_config_test.dart` | knob `agent.memory_multihop` default off + on |
| `apps/agent_flutter/test/insights_card_test.dart` | baris cache tampil bila on, tidak bila off |

## 4. Yang tetap terbuka (jujur)

- Evaluasi LongMemEval (GAP-6) untuk mengukur dampak retrieval multi-hop
  — butuh dataset + beban kerja representatif (docs/63 §3).
- Vision runtime, TTS daemon, attachment desktop, app review Meta/TikTok,
  asset-hosting internal, pengukuran staging (docs/78 §5).
