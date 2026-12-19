# 96 — Provider Qdrant Self-Hosted (docs/90 §4 prioritas #6 tuntas) — 2026-12-15

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


## 1. Ringkasan

Menutup sisa defer docs/93: **`QdrantMemoryProvider`** klien REST Qdrant
self-hosted di `packages/agent_memory/lib/src/cloud_memory_providers.dart`,
di-wiring sebagai kind `qdrant` pada `memory.external_providers`. Dengan
ini prioritas #6 docs/90 (Mem0/Chroma/Qdrant) tuntas: Mem0 (docs/93),
Chroma (docs/93), Qdrant (docs/96).

Perbedaan desain dari Chroma (jujur): Qdrant murni vector database — tidak
ada endpoint teks-mentah — sehingga **embedder wajib**. Konfigurasi memakai
embedder yang sudah ada (`memory.embed`, AGD-04: Ollama lokal atau provider
chat dengan `/v1/embeddings`).

## 2. Desain

- **Embed wajib (fail-closed)**: constructor menerima `embed`; hasil embed
  kosong → `HttpException` — provider menolak menyimpan/mencari tanpa
  vektor, tidak ada fallback diam-diam ke lexical.
- **Auto-create collection**: `GET /collections/{name}` → 404 →
  `PUT` dengan dimensi dari embed pertama (`distance: Cosine`). Keberadaan
  di-cache per instance (batasan sama dengan cache Chroma, dijelaskan
  di doc comment).
- **Pemetaan id**: point id Qdrant hanya UUID/u64 — id `MemoryRecord`
  bebas bentuk disimpan di payload `record_id`; point id selalu UUID baru;
  `forget` menghapus via filter payload (bukan id langsung).
- **Search**: `POST /collections/{c}/points/query` dengan vektor query +
  `with_payload` + filter `owner_key` bila ada; skor Cosine Qdrant
  (similarity) di-clamp jujur ke 0..1; payload `tags` ikut kembali.
- **Auth**: Bearer opsional via SecretRef `env:NAMA_VAR` (pola sama
  chroma/mem0).
- **Wiring config (additive)**:
  - kind `qdrant` → `base_url` wajib, `name` (collection) wajib —
    fail-closed di parser.
  - kind `qdrant` **menolak config tanpa `memory.embed.enabled: true`**
    saat parse (ConfigIssue) — lebih jujur daripada gagal saat runtime.
    Defense-in-depth di runtime: bila embedder tetap null, fallback
    vektor kosong membuat provider melempar `HttpException` di
    `_embedOrThrow`, bukan data tanpa vektor.

Contoh konfigurasi:

```yaml
memory:
  embed:
    enabled: true
    provider: chat          # atau ollama (default)
  external_providers:
    - kind: qdrant
      base_url: "http://127.0.0.1:6333"
      name: tiko_memories
      api_key: "env:QDRANT_API_KEY"   # opsional
```

## 3. Verifikasi

- `packages/agent_memory/test/cloud_memory_providers_test.dart` — 11 test
  lulus, termasuk 2 baru: round-trip Qdrant (404 → auto-create →
  upsert/query/delete, `Bearer test-key` terkirim, id asli dari payload
  `record_id`, skor 0.87) dan embed kosong → `HttpException` (fail-closed).
- `packages/tiko_runtime/test/provider_parity_config_test.dart` — 19 test
  lulus, termasuk 2 baru: parse kind `qdrant` lengkap (base_url + name +
  SecretRef, dengan `memory.embed.enabled: true`) dan penolakan `qdrant`
  tanpa `memory.embed` (ConfigIssue menyebut `memory.embed.enabled`).
- `dart analyze --fatal-warnings`: agent_memory 0 issue; tiko_runtime hanya
  25 info lint pre-existing (identik main bersih).
