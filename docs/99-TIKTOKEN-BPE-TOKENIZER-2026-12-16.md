# 99 — Tokenizer BPE Presisi (port tiktoken) — 2026-12-16

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


## 1. Ringkasan

Port pure-Dart algoritma **BPE tiktoken** (`openai/tiktoken`, MIT — riset
docs/90 §2 prioritas #1) di `packages/agent_core/lib/src/tiktoken.dart`:

- `TiktokenEncoding` — split per pola regex encoding → merge BPE berulang
  berdasar rank gabungan terendah; special token dipotong sebelum regex;
  vocab format `.tiktoken` resmi OpenAI (base64 token + rank per baris).
- `TokenCounter` — facade tunggal untuk seluruh runtime: BPE aktif bila
  vocab dimuat, fallback heuristik `chars ~/ 4` bila tidak (fail-open,
  angka lama tidak berubah tanpa vocab).

## 2. Kebenaran (verifikasi terhadap tiktoken asli)

Dengan vocab `cl100k_base.tiktoken` resmi OpenAI (1.681.126 byte), hasil
port **byte-exact** terhadap vektor referensi tiktoken:

- `'hello world'` → `[15339, 1917]`
- `'hello <|endofprompt|>'` → `[15339, 220, 100276]` (spasi sebelum special
  token tetap token `220` — perilaku tiktoken asli)
- `'tiktoken is great!'` → `[83, 1609, 5963, 374, 2294, 0]`

Catatan port: pola regex asli memakai flag scoped `(?i:...)` yang tidak
didukung Dart RegExp — kontraksi (`'s|'t|'re|...`) dikasenkan manual via
character class; perilaku partisi identik.

## 3. Wiring (semua titik estimasi token)

| Titik | Sebelum | Sesudah |
|---|---|---|
| `compactor.dart` (6 titik: prune, threshold, ringkasan, `_estTokens`) | `chars ~/ 4` | `TokenCounter.count` |
| `micro_compaction.dart` (3 titik) | `chars ~/ 4` | `TokenCounter.count` |
| `context_breakdown.dart` (3 kategori: system/tools/conversation) | `chars ~/ 4` | `TokenCounter.count` |
| `preflight_gate.dart` (`estimatePressureTokens`) | `chars ~/ 4` | `TokenCounter.count` |
| `token_baseline.dart` (payload tool) | `chars ~/ 4` | `TokenCounter.count` |
| `usage_anchor.dart` (estimasi per-pesan) | `chars ~/ 4` | `TokenCounter.count` |
| `tiko_runtime.create` | — | muat vocab: env `TIKO_TOKENIZER_FILE` atau `data/tokenizer/cl100k_base.tiktoken`, fail-open |
| `tiko doctor` | — | check `tokenizer`: `[OK] BPE cl100k aktif (<path>)` atau `[WARN] heuristik + cara pasang` |

Desain facade: default heuristik → semua angka existing (docs/89 baseline
23.865 token, threshold kompresi, budget guard) **tidak berubah** sampai
vocab dipasang; setelah dipasang, seluruh titik otomatis presisi tanpa
perubahan kode lagi.

## 4. Cara memasang vocab (host, sekali)

```bash
curl -fsSL -o data/tokenizer/cl100k_base.tiktoken \
  https://openaipublic.blob.core.windows.net/encodings/cl100k_base.tiktoken
tiko doctor   # check tokenizer → [OK] BPE cl100k aktif
```

Alternatif: `export TIKO_TOKENIZER_FILE=/path/vocab.tiktoken`.
Tidak ada unduhan otomatis diam-diam di runtime (prinsip fail-closed yang
sama dengan `doctor --fix`).

## 5. Batasan jujur

- `cl100k_base` adalah aproksimasi wajar untuk model non-OpenAI juga
  (keluarga tokenizer BPE serupa); angka tetap estimasi untuk provider
  yang memakai vocab berbeda (mis. o200k, Gemma, Llama-3 BPE) — bisa
  ditambah encoding lain nanti dengan pola yang sama.
- Performa: BPE O(n²) per piece; piece rata-rata pendek (word-level),
  786 test agent_core (banyak teks) lulus tanpa kenaikan waktu berarti.
- Vocab tidak dibundel di repo (1,7 MB aset eksternal, kebijakan repo
  deterministik tanpa aset biner) — unduhan manual sekali di host.

## 6. Verifikasi

- `packages/agent_core/test/tiktoken_test.dart`: 9 test — merge BPE rank
  terendah, count byte asing, fail-closed file korup/tidak ada, partisi
  pola, special token, facade fallback + tryLoad.
- Sanity vektor referensi tiktoken (temp test, dihapus): 3 vektor cocok
  byte-exact (dokumentasi §2).
- `dart test packages/agent_core/test`: **786 lulus** (semua test kompaksi,
  breakdown, preflight, baseline, anchor tidak berubah perilaku saat
  heuristik).
- `dart test packages/tiko_runtime/test/runtime_doctor_test.dart`: 6 lulus
  (check tokenizer baru + stub localProbe).
- `dart analyze` bersih; audit empty-catch PASS.
