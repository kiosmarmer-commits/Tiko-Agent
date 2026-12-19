# 93 — Provider Memori Eksternal: Chroma Self-Hosted + Mem0 OSS Tanpa Auth (2026-12-15)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


## 1. Ringkasan

Menindaklanjuti prioritas #6 docs/90 §4 (integrasi provider memori eksternal
Mem0/Qdrant/Chroma), PR ini menambahkan:

1. **`ChromaMemoryProvider`** — klien REST v2 untuk Chroma self-hosted
   (`packages/agent_memory/lib/src/cloud_memory_providers.dart`), di-wiring ke
   konfigurasi runtime sebagai kind `chroma` pada
   `memory.external_providers`.
2. **`Mem0MemoryProvider` tanpa auth** — `api_key` kini opsional: kosong
   (self-hosted OSS tanpa autentikasi) → header `Authorization: Token …`
   tidak dikirim sama sekali, bukan dikirim kosong.

Catatan kejujuran cakupan: **Qdrant belum diimplementasikan** di PR ini
(docs/90 §4 menamainya bersama Chroma). Qdrant butuh embedding sisi klien
(payload berisi vector, bukan teks) dan didefer; Chroma dipilih karena
endpoint `add`/`query`-nya menerima teks mentah (`documents` /
`query_texts`) sehingga cocok dengan kontrak `MemoryProvider` tanpa
embedding lokal.

## 2. Desain

### 2.1 ChromaMemoryProvider (REST v2)

- **Resolve collection id**: `GET {base}/api/v2/tenants/{tenant}/databases/
  {database}/collections/{collection}` → `{"id": …}`. Id di-cache sekali per
  instance. Gagal (HTTP ≥ 400 atau id kosong) → `HttpException` jujur,
  tanpa fallback diam-diam (fail-closed).
- **Upsert**: `POST …/collections/{id}/add` dengan `ids`/`documents`/
  `metadatas`. `MemoryRecord.id` kosong → id dokumen dibangkitkan UUID
  (`package:uuid`, sudah dependensi repo).
- **Search**: `POST …/collections/{id}/query` dengan `query_texts` +
  `n_results`; parsing list bersarang `documents`/`distances`/`ids`
  (bentuk respons Chroma). Jarak kosinus (kecil = mirip) dikonversi jujur ke
  skor kesamaan `(1.0 - dist).clamp(0.0, 1.0)`; tanpa jarak → skor 0.0
  (tidak mengklaim skor).
- **Forget**: `POST …/collections/{id}/delete` dengan `ids`.
- **Auth**: Bearer opsional — `apiKey` kosong → header tidak dikirim.
- Batasan dijelaskan jujur di doc comment: cache id koleksi tidak
  meng-invalidate; jika collection dihapus lalu dibuat ulang saat runtime,
  instance provider perlu di-restart. `name` di config berarti **nama
  collection** (wajib, fail-closed di parser config).

### 2.2 Mem0 OSS tanpa auth

Hosted Mem0 mewajibkan `Authorization: Token …`; instalasi OSS self-hosted
umumnya tidak. Sebelumnya `api_key` kosong tetap mengirim header `Token `
(kosong) yang ditolak beberapa server. Kini ketiga jalur
(upsert/search/forget) hanya mengirim header saat key non-kosong. Tidak ada
perubahan perilaku untuk konfigurasi ber-key.

### 2.3 Wiring config (additive)

- `packages/tiko_runtime/lib/src/tiko_config.dart`: kind `chroma` masuk
  daftar yang valid; `base_url` **wajib** (chroma self-hosted, tanpa default
  hosted); `name` **wajib** (nama collection) — pelanggaran → `ConfigIssue`,
  provider tidak di-parse (fail-closed).
- `packages/tiko_runtime/lib/src/tiko_runtime.dart`: case `'chroma'` pada
  switch provider eksternal → `ChromaMemoryProvider(baseUrl, collection:
  c.name!, apiKey: resolveSecretRef(...) ?? '')`. SecretRef tetap
  `env:NAMA_VAR`; secret mentah di file tetap ditolak.

Contoh konfigurasi:

```yaml
memory:
  external_providers:
    - kind: chroma
      base_url: "http://127.0.0.1:8001"
      name: tiko_memories            # nama collection Chroma
      # api_key: "env:CHROMA_TOKEN"  # opsional, hanya bila server pakai auth
    - kind: mem0
      base_url: "http://127.0.0.1:8080"   # OSS self-hosted tanpa auth
      name: user-1
```

## 3. Verifikasi

- `dart analyze --fatal-warnings` di `packages/agent_memory` → 0 issue.
- `dart test` di `packages/agent_memory` → 9 test file
  `cloud_memory_providers_test.dart` lulus, termasuk 4 test baru:
  - Mem0 tanpa `apiKey`: round-trip penuh **tanpa** header `Authorization`
    (fake server menangkap header).
  - Chroma round-trip resolve→add→query→delete, skor 1−jarak
    (0.12 → 0.88), auth `Bearer test-key` terkirim.
  - Chroma tanpa auth + `id` kosong → UUID ter-generate, tanpa header.
  - Chroma resolve collection yang tidak ada → `HttpException` (fail-closed).
- `dart test test/provider_parity_config_test.dart` di `packages/tiko_runtime`
  → 17 test lulus, termasuk 2 test baru: parse kind `chroma` (base_url +
  name) dan penolakan `chroma` tanpa `name`.
- `dart analyze --fatal-warnings` di `packages/tiko_runtime` → hanya 25 info
  lint pre-existing di file lain (diverifikasi tidak menyentuh file yang
  diubah).
