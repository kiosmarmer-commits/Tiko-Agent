# 54 — Token-Efficiency Batch D: Kompresi Deskripsi Skill/Tool + Benchmark Gate (Desember 2026)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


## Latar belakang

Gap **G4**: deskripsi tool/skill panjang (beberapa kalimat + penjelasan)
terkirim utuh di setiap turn ber-tool. Dengan puluhan tool terdaftar
(sebelum lazy tool-schema R5) atau saat subset aktif, teks deskripsi bisa
mencapai ribuan token per turn. Deskripsi yang dipakai model sebenarnya
hanya inti perintahnya — kalimat pertama. Pola serupa dipakai Hermes dan
penelitian prompt-compression (LLMLingua, arXiv:2310.05736): kompresi
prompt tingkat token aman untuk bagian deskriptif, bukan data.

## Desain

Prinsip: **deterministik (tanpa LLM), opt-in (0 = off), nama/schema/risk
tidak berubah**.

### 1. `compressDescription` + `ToolSpec.shortened` (agent_core, models.dart)

- `compressDescription(desc, maxChars)`: kalimat pertama (dipotong di
  `.!?:` diikuti spasi/akhir), bounded `maxChars` dengan ellipsis; deskripsi
  pendek dilewati apa adanya; newline dipipihkan. Murni fungsi, aman
  per-spec per-turn.
- `ToolSpec.shortened({maxChars})`: salinan spec dengan deskripsi
  terkompresi — nama, input schema, risk, timeout, parallelSafe utuh.

### 2. Tool specs (tiko_runtime, `RuntimeContext.toolDescMaxChars`)

- `agent.tool_desc_max_chars` (default 0 = off) — bila > 0, semua spec
  tool yang dikirim ke model (termasuk hasil toolFilter dan subset)
  dipetakan lewat `shortened`.
- Schema JSON (tempat token terbesar) tidak disentuh — hanya teks
  deskripsi.

### 3. Skill descriptions (agent_core, `ContextBuilder.skillDescMaxChars`)

- `agent.skill_desc_max_chars` (default 0 = off) — baris blok
  "Skills tersedia" dikompresi deterministik dengan helper yang sama.
- Body skill yang cocok (`[Skill:slug]`) tidak pernah dikompresi — itu
  instruksi operasional, bukan deskriptif.

### 4. Benchmark gate (agent_core test)

`packages/agent_core/test/token_efficiency_gate_test.dart` — gate
deterministik anti-regresi untuk seluruh mekanisme Batch A–D:

| Gate | Assertion |
|---|---|
| Slot-cap (docs/51) | digest output 40k char dengan cap 6000 hemat >80%; `readFull`/`readSlice` tetap utuh; default off = tidak memotong |
| Prune per tool (docs/52) | kuota 0 memangkas lebih banyak char daripada jendela global; lantai keamanan hasil terakhir utuh |
| Kompresi deskripsi (docs/54) | deskripsi panjang bounded, pendek dilewati, spec salinan utuh |
| Digest jujur (docs/51) | penanda `dipotong`/total/`team_slot_read` selalu ada |

Bila salah satu mekanisme kehilangan efektivitas (mis. digest berubah jadi
salinan penuh), test ini GAGAL sebelum masuk main.

## Konfigurasi

```yaml
agent:
  tool_desc_max_chars: 160    # 0 (default) = off
  skill_desc_max_chars: 120   # 0 (default) = off
```

## Test

- `token_efficiency_gate_test.dart` (agent_core) — 4 grup gate.
- Kompresi helper diuji langsung (bounded, pass-through, kalimat pertama).
