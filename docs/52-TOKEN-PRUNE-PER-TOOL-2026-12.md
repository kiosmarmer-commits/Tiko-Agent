# 52 — Token-Efficiency Batch B: Prune Hasil Tool Keep-Last Per Tool (Desember 2026)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


## Latar belakang

Gap **G2** analisis hemat token: `Compactor.pruneToolResults` memakai satu
jendela global `keepLastToolResults` (default 2). Padahal pola kerja agent
berat satu jenis tool: 10 hasil `search` besar menggeser hasil `read_file`
penting keluar jendela dalam 2 langkah — atau sebaliknya, satu tool bising
(`search`, `list_dir`) menahan 2 slot panas setiap iterasi meski hasilnya
tak relevan lagi. Claude Code (`clear_tool_uses_20250919`) menyelesaikan
ini dengan kuota keep-last per tool; ReWOO (arXiv:2305.18323) dan ACON
(arXiv:2510.00615) menegaskan hasil observasi lama bisa di-distil tanpa
merusak tugas berjalan.

## Desain

Prinsip: **additive, default off (map kosong = perilaku lama), lantai
keamanan tetap, fail-closed**.

### Semantik `keepLastPerTool` (agent_core `Compactor`)

- `Map<String, int> keepLastPerTool` — entri eksplisit untuk tool X
  **menggantikan** jendela global `keepLastToolResults` untuk hasil X:
  - `{"read_file": 1}` → hanya hasil `read_file` terakhir yang panas;
    sisanya kandidat prune meski baru terjadi.
  - `{"search": 6}` → hasil `search` enam terakhir tetap panas meski
    tergeser keluar jendela global.
- Map kosong (default) → perilaku lama seragam, tidak ada perubahan.
- **Lantai keamanan** (kontrak Hermes "iterasi terakhir tidak pernah
  dibuang"): hasil tool **paling akhir** di percakapan selalu panas,
  meski kuota namanya 0. Hanya aktif saat `keepLastPerTool` diisi agar
  perilaku default (map kosong) 100% identik dengan sebelumnya.
- `excludeTools` tetap menang (tool keputusan tidak pernah di-stub).

### Statistik

`ToolResultPruneStats.prunedByTool` — jumlah hasil yang di-prune per nama
tool (bebas-konten) untuk observability; masuk `toJson`.

### Konfigurasi (tiko_runtime)

```yaml
agent:
  compactor_keep_last_per_tool:
    read_file: 1
    grep: 1
    search: 0
```

Parsing aman `_compactorKeepLastPerTool`: hanya entri nama non-kosong
bernilai `int >= 0`; entry invalid dilompati; invalid seluruhnya → off.
Runtime meneruskan ke `Compactor(keepLastPerTool: ...)`.

## Test

`packages/agent_core/test/compactor_prune_test.dart` (4 kasus baru):
per-tool keep jendela sendiri dua arah (lebih kecil & lebih besar), kuota 0
dengan lantai keamanan, map kosong = perilaku lama identik, `excludeTools`
menang atas kuota 0.
