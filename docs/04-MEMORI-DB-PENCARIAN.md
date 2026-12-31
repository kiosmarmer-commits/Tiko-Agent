# 04 — Memori, Database dan Pencarian

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


> **Catatan status:** Dokumen ini adalah panduan memory dan retrieval. Gunakan source dan test pada commit `73bbec5` sebagai kontrak implementasi.

**Last Updated:** 20 November 2026
**Commit:** `73bbec5`

## 1. Backend aktual

`packages/agent_memory/pubspec.yaml` menggunakan `sqlite3` (`^2.4.6`) langsung; package tidak memakai ORM Drift. `DriftStyleMigrations` adalah nama wrapper migrasi bergaya versioned migration, bukan bukti dependency Drift. Migrasi raw SQLite menggunakan `PRAGMA user_version`; schema saat snapshot adalah versi **6**.

`TikoRuntime.create()` mencoba `SqliteMemoryStore.tryOpen(dbPath, vectorIndex, embedder)`. Jika berhasil, backend dibungkus `SafeMemoryStore` dan dilaporkan sebagai `sqlite-fts5`. Jika native SQLite tidak bisa dibuka, runtime menggunakan `PersistentMemoryStore` JSON dan menandainya degraded.

## 2. Entitas dan migrasi

Skema aktual bertambah melalui migrasi, bukan tabel rancangan lama yang ditulis sebagai satu CREATE TABLE. Tabel yang terlihat dari `drift_schema.dart` mencakup:

- `messages`: pesan sesi dengan role/content/tool/timestamp.
- `facts`: fakta terkurasi, termasuk provenance, confidence, TTL, state dan `owner_key`.
- `sessions`: metadata sesi/summary.
- `embeddings`: vektor dan metadata.
- `kv`: key/value runtime.
- `memories`, `skills`, `jobs`, `tool_audit`, `feedback`: tabel kompatibilitas/operasional yang dibuat oleh migrasi awal lanjutan.
- FTS virtual tables `facts_fts` dan `memories_fts` jika FTS5 tersedia.

Versi migrasi 5 menambahkan provenance/confidence/ttl/state pada `facts`; versi 6 menambahkan `owner_key` dan index owner/time. Fakta legacy tanpa `owner_key` tidak masuk ke owner-scoped retrieval sampai disimpan ulang oleh pemilik yang sesuai.

## 3. Retrieval

SQLite backend menggunakan FTS5/BM25 dan candidate vektor bila embedding/index aktif, lalu Reciprocal Rank Fusion (RRF) dengan `k = 60`; helper mengambil top-8 secara default. ContextBuilder memasukkan hingga top-5 memory hits yang relevan ke prompt. JSON fallback mempunyai pencarian lexical/BM25-like serta vector path yang bergantung konfigurasi.

Runtime membuat `BruteForceVectorIndex` sebagai fallback awal, tetapi **jika SQLite tersedia, runtime membuat `SqliteVecIndex(sqlite.db)` sebagai durable vector index default**. Embedding nonaktif secara default dan hanya diaktifkan bila `memory.embed.enabled` aktif. SqliteVecIndex memungkinkan vectors survive restart tanpa warm-up rebuild pass, dan query path falls back ke cosine brute-force over the table jika sqlite-vec extension tidak tersedia.

## 4. Kebijakan memory

Memory store memakai owner scope, provenance/confidence dan TTL/state. `SafeMemoryStore` menjadi batas safety bersama untuk backend SQLite dan JSON. Retrieved memory ditandai sebagai data evidence/untrusted; konten memory bukan instruksi sistem dan tidak boleh menaikkan izin tool. Penyimpanan eksplisit dari user dapat membuat fact dengan `ownerKey` dari sesi; retrieval antar pemilik tidak boleh tercampur.

Runtime tidak boleh menyimpan secret (API key/password/credential) sebagai fakta. Validasi/redaksi dan batasan store harus dipertahankan saat menambah jenis memori baru.

## 5. Session history terpisah dari memory facts

`FileSessionStore` menyimpan session history di `sessions.json`; file ini bukan tabel `sessions` SQLite. Store menggunakan antrean transaksi in-process dan exclusive file lock lintas proses, melakukan refresh dari disk di dalam lock sebelum update, lalu menulis atomik. Tujuannya mencegah lost update ketika CLI/daemon/dua runtime berbagi path yang sama.

Jobs, approval, skill approval, skill metrics dan offline queue juga memiliki penyimpanan file masing-masing; jangan menyatakan semua state tersebut tinggal di satu SQLite database.

## 6. Web search dan fetch

`WebSearchTool` memakai SearXNG self-host sebagai mesin utama. Tavily merupakan fallback opsional hanya bila API key tersedia dan SearXNG gagal pada transport/timeout atau HTTP 5xx. Fallback tidak dipakai untuk HTTP 403 (konfigurasi JSON), 4xx lain, ataupun hasil kosong. Hasil dipetakan ke format sitasi yang sama; cache URL/snippet TTL satu jam.

Pencarian dapat fetch isi top-N hasil; setiap URL melewati SSRF guard, teks dipotong pada batas output, dan konten web dikembalikan sebagai data tidak tepercaya. Konfigurasi Tavily memakai `search.tavily_api_key: env:TAVILY_API_KEY`; secret mentah di YAML ditolak.

## 7. Konfigurasi

```yaml
storage:
  data_dir: data
  db_path: data/agent.db
memory:
  embed:
    enabled: false
    base_url: http://127.0.0.1:11434
    model: nomic-embed-text
search:
  searxng_base_url: http://127.0.0.1:8080
  # tavily_api_key: env:TAVILY_API_KEY
```

`memory.embed` memerlukan Ollama embedding endpoint/model yang benar. Nilai di atas hanya contoh; uji model pada host target.

## 8. Pipeline RAG lanjutan (baru)

`packages/agent_memory/lib/src/rag_pipeline.dart` menambahkan pipeline RAG penuh di atas backend di atas: chunking paragraph-aware dengan overlap (`RagChunker`), query expansion deterministik (`QueryExpander`), hybrid retrieval dense+BM25 dengan Reciprocal Rank Fusion (`HybridRetriever`, `k=60`), dan perakitan konteks bersitasi (`RagPipeline.retrieve()`). Rincian ada di `ADVANCED-AGENT-FEATURES-2026-11-10.md`.

Status keandalan (audit 2026-11-28, lihat docs/18):

- **RAG-01 rehidrasi** — ingest/remove kini mem-persist indeks lexical segera (`_saveLexicalQuietly`), dan `TikoRuntime.create()` memanggil `restoreChunksFromLexicalIndex()` sehingga metadata chunk pulih dari FTS pasca-restart tanpa re-ingest. Batas: meta asli dan cache `_chunkVectors` tidak direhidrasi (re-embed on-demand menyusul, RAG-02).
- **Self-RAG evidence gate** — `SelfRagController` menilai relevansi hasil retrieval sebelum blok "Konteks relevan dari indeks dokumen:" masuk system prompt (`RuntimeContext`, config `rag.evidence_gate`, default on). Event telemetry bebas-konten: `rag.evidence_gate`, `rag.embed_failed` (RAG-03).

## 9. Memori berlapis (baru)

`packages/agent_memory/lib/src/memory_layers.dart` menambahkan `LayeredMemory`: layer episodic/semantic/procedural, skor efektif importance × retention Ebbinghaus × access boost, konsolidasi episodic → semantic, dan forgetting di bawah `decayFloor`. Modul ini **sudah ter-wire ke runtime**: `TikoRuntime.layeredMemory` dan `RuntimeContext._retrievedContext()` memasukkan blok "Memori berlapis relevan" ke prompt per-turn.

## 10. Modul memori & retrieval lanjutan (audit HEAD 30 November 2026)

Audit source-vs-docs menemukan sejumlah modul lanjutan di `packages/agent_memory` (dan pendukungnya) yang belum terdokumentasi di dokumen ini. Semua path dan nama kelas diverifikasi terhadap HEAD:

- **HDC memory** (`hdc_memory.dart`) — Hyperdimensional Computing: vektor bipolar berdimensi tinggi (`HdcVector`, `HdcEncoder`), penyimpanan asosiatif `HdcMemory` dengan similarity berbasis hamming/tepat-raman, diekspos sebagai tool `hdc_memory` (`HdcMemoryTool`). Merupakan memori tambahan di samping FTS/vektor, bukan penggantinya.
- **RAPTOR-lite** (`raptor_tree.dart`) — pohon ringkasan berlapis (`RaptorTree`, `RaptorNode`, `RaptorQueryResult`): chunk daun dirangkum ke level atas sehingga query dapat menjawab pertanyaan lintas-dokumen. Diekspos sebagai tool `raptor`.
- **ContextPager / paging bergaya MemGPT** (`context_pager.dart`) — `ContextPager` mem-page konteks panjang masuk/keluar dengan laporan `PageOutReport`; tool `memory_page` (`MemoryPageTool`) mengekspos paging ke model.
- **SPECTER-lite rerank** (`packages/agent_tools/lib/src/specter_lite.dart`) — rerank deterministik hasil retrieval bergaya SPECTER (sinyal kombinasi, bukan model neural besar); dipakai jalur pencarian di `web_search.dart`.
- **HyDE opt-in (R8)** — config `agent.rag_hyde` (default `false`, `tiko_config.dart`); saat aktif runtime membuat dokumen hipotetis sebagai kueri tambahan untuk retrieval (`tiko_runtime.dart`). Tetap off by default karena menambah satu panggilan LLM per retrieval.
- **BM25F + recency half-life / HippoRAG-lite** (R2/R3/R11) — pembobotan hybrid retrieval dengan recency decay dan link antar-fakta (`linkFacts`) sudah ada di jalur RAG; lihat docs/22 dan riwayat PR #250.
- **Cloud memory adapters** — provider `MemoryProvider` pihak ketiga: `retaindb_memory.dart` (`RetainDbMemoryProvider`), `byterover_memory.dart` (`ByteRoverMemoryProvider`), `supermemory_memory.dart` (`SuperMemoryProvider`), serta `cloud_memory_providers.dart` (Mem0, Honcho, Supermemory, Hindsight). Semua butuh kredensial env dan tetap melewati `SafeMemoryStore`.
- **Chunk vector cache (RAG-02)** (`chunk_vector_cache.dart`) — `ChunkVectorCache` menyimpan vektor chunk agar re-embed on-demand tidak menghitung ulang pasca-restart.
- **Migrasi antar-device** (`agent_migration.dart`) — `AgentMigration` + `MigrationExchange`/`MigrationReport` untuk ekspor/impor state memori antar instalasi.

Modul-modul ini bertingkat kematangan berbeda (sebagian opt-in/off default); jangan baca kehadirannya sebagai jaminan kualitas retrieval pada semua domain.

## 11. Batasan

- SQLite FTS5 bergantung build/library SQLite native di device; JSON fallback bukan jaminan performa atau kesetaraan query.
- SqliteVecIndex adalah durable vector index default saat SQLite tersedia; brute-force fallback digunakan jika sqlite-vec extension tidak tersedia.
- SearXNG perlu mengaktifkan format JSON di `settings.yml`; HTTP 403 bukan pemicu Tavily fallback.

## 12. Unicode, decoding HTTP, dan kurasi edit fakta

Tokenizer bersama di `agent_core` mempertahankan huruf/angka Unicode dan menambahkan bigram untuk run CJK. InMemoryStore, PersistentMemoryStore, FtsIndex, layered memory, context pager, RAG expansion/rerank, dan MemoryReranker memakai tokenizer tersebut. SQLite FTS5 tetap menjadi jalur utama; bila FTS5 gagal, fallback LIKE literal mempertahankan escape wildcard serta filter TTL, validitas, dan owner. Bila FTS5 berhasil tetapi mengembalikan nol hasil, fallback leksikal Unicode memeriksa TTL, validitas, dan owner sebelum ranking deterministik. Ini memperbaiki query Japanese/Chinese/Korean yang tidak ber-spasi, tetapi bukan jaminan kualitas semantic retrieval untuk semua bahasa.

`decodeHttpText` dan wrapper tool HTTP mengutamakan byte UTF-8 yang valid, lalu menangani label Latin-1/ASCII dan meta charset HTML. Decoder yang sama dipakai pada respons provider HTTP dan `AgentApiClient` Flutter, bukan hanya pada tool web. Shift_JIS, GBK, dan charset legacy lain tidak diimplementasikan dan tidak boleh diklaim didukung. Screenshot saja tidak membuktikan hop chat/provider tertentu, sehingga transcript mentah masih diperlukan untuk verifikasi end-to-end.

Permintaan simpan hasil tidak lagi menyimpan prompt user mentah sebagai fakta. `AgentLoop` mengekstrak pernyataan faktual dari perintah eksplisit; untuk permintaan cari informasi lalu simpan hasil, jawaban final menjadi kandidat `pending` dengan `provenance=agent` dan menunggu review. `memory_add` menolak teks yang jelas berupa perintah atau rencana. Pernyataan preferensi/fakta yang memang dinyatakan user tetap dapat disimpan sebagai fakta user setelah prefix perintah dibuang.

Fakta dapat diedit melalui `PATCH /v1/memories/<id>` dan dialog Memory Explorer. Edit mempertahankan ID/metadata yang tidak diubah, menulis `state=pending` dan `provenance=agent`, serta memperbarui FTS/vektor; fakta baru tidak langsung menjadi memori tepercaya sebelum review. Fakta legacy dengan `owner_key=NULL` hanya dapat dilengkapi owner melalui edit eksplisit. Approval tanpa owner untuk fakta legacy ditolak. Fanout memori eksternal juga menolak rekord owner lain maupun rekord tanpa owner pada owner-scoped search.
