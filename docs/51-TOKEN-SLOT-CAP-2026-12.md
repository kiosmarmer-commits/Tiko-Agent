# 51 — Token-Efficiency Batch A: Cap Slot Blackboard Tim (Desember 2026)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


## Latar belakang

Analisis hemat token (Desember 2026) menemukan gap **G1**: di `TeamOrchestrator`,
setiap output node ditulis penuh ke blackboard (`result:<id>` + `dep:<id>`),
dan prompt node hilir dibangun dari seluruh teks dependensinya. Untuk tim
5–10 node, konteks membengkak linear terhadap panjang output tiap node —
padahal sering kali node hilir hanya butuh ringkasan, dan menarik teks penuh
on-demand hanya bila benar-benar perlu.

Paritas praktik: Claude Code `clear_tool_uses_20250919` menyimpan ringkasan
tool-result lama dan menghapus isinya; ReWOO (arXiv:2305.18323) memisahkan
rencana dari hasil antara; ACON (arXiv:2510.00615) mengompres konteks
sebelum dipakai. Batch A membawa pola yang sama ke blackboard tim.

## Desain

Prinsip: **additive, default off (cap 0 = perilaku lama), digest jujur,
fail-closed**.

### 1. `Blackboard(maxSlotChars)` (agent_core)

- `maxSlotChars = 0` (default) → tidak ada perubahan perilaku apa pun.
- `maxSlotChars > 0` → nilai `String` yang melebihi batas disimpan sebagai
  **digest jujur**: kepala ~60% + ekor ~20% dari cap, dipisah penanda
  eksplisit `...[dipotong N karakter dari total M; baca potongan penuh via
  tool team_slot_read(slot, start, length)]...`. Total digest selalu lebih
  pendek dari teks asli dan tidak pernah mengklaim lengkap.
- Teks penuh tetap tersimpan (`readFull(slot)`) dan bisa dibaca per-potongan
  via `readSlice(slot, {start, length})` (clamp ke batas; slot tak dikenal →
  `StateError`). `isTruncated(slot)` untuk deteksi; `revision` tetap bump
  per write. Write ulang lebih pendek menghapus status truncated.

### 2. `TeamOrchestrator(maxSlotChars)`

Meneruskan cap ke blackboard run. Prompt hulu-hilir (`_augment`) otomatis
memuat digest untuk slot besar; `TaskResult.output` (bahan sintesis) tetap
penuh agar jawaban akhir tidak kehilangan data.

### 3. Tool `team_slot_read` (tiko_runtime, `team_tool.dart`)

Tool read-only terikat instance `Blackboard` run berjalan:

- Args: `slot` (wajib, mis. `result:t1` / `dep:t1`), `start` (default 0),
  `length` (default sampai akhir).
- Output diawali header jujur `[<slot> | potongan a..b dari N char]`,
  payload di-clamp 20000 char per panggilan.
- Fail-closed: slot kosong/tak dikenal atau argumen tidak valid → `ToolResult`
  error, bukan exception. `parallelSafe: true`, `risk: low`.

### 4. Jalur injeksi `extraTools` (tiko_runtime)

- `chatWithStatus(..., extraTools)` / `_chatWithStatusCore` meneruskan tool
  tambahan per-turn (termasuk pada jalur interrupt-redirect).
- `RuntimeContext(..., extraTools)` → spes tool ekstra selalu dikirim saat
  turn berbutuh tool (injeksi eksplisit host, bypass `toolFilter`, tanpa
  duplikat bila bernama sama dengan registry).
- `RegistryToolExecutor(registry, extraTools)` → fallback eksekusi tool di
  luar registry dengan guard yang sama (timeout + clamp output); registry
  tetap menang bila nama sama.

### 5. Wiring bot_team

- `BotTeamRunner(maxSlotChars)`; saat cap aktif, executor node menyuntikkan
  `TeamSlotReadTool` (terikat blackboard run) ke `memberTurn` via
  `extraTools` — hanya node, bukan turn planner/review/repair.
- `BotTeamMemberTurn` typedef menambah named param opsional
  `{List<Tool> extraTools}` (closure lama tinggal menambahkan default).
- `runBotTeam(..., maxSlotChars)`; `null` (default) → ikut konfigurasi baru
  `agent.team_max_slot_chars` (TikoConfig, default 0 = off).

## Cara pakai

```yaml
# tiko.yaml
agent:
  team_max_slot_chars: 6000   # 0 (default) = off
```

atau per-panggilan: `rt.runBotTeam(goal: ..., maxSlotChars: 6000)`.

Node hilir yang melihat digest cukup memanggil:

```json
{"tool": "team_slot_read", "args": {"slot": "dep:t1", "start": 0, "length": 8000}}
```

## Penghematan

Untuk tim dengan output node rata-rata L char dan N dependensi per node,
konteks prompt turun dari N·L ke ~0.8·cap + potongan yang benar-benar
diminta. Dengan cap 6000 dan output 40k char, satu prompt dependensi turun
dari ~40k char (~10k token) ke ~1.6k token — hemat >80% per hop DAG tanpa
kehilangan akses ke teks penuh.

## Test

- `packages/agent_core/test/agent_team_blackboard_cap_test.dart` — digest,
  slice/clamp, default-off identik, integrasi orkestrator (prompt hilir
  digest, hasil sintesis tetap penuh), validasi argumen.
- `packages/tiko_runtime/test/team_slot_read_test.dart` — header jujur,
  fail-closed, clamp 20000 char.
- `packages/agent_tools/test/registry_test.dart` — fallback `extraTools`,
  prioritas registry, error fail-closed.
