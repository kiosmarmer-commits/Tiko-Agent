# docs/56 — Menutup Celah Wiring Tool Runtime (Forge Persisten, MCP Connect, Skill Deps)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12
Status: Implemented (semua additive; fitur baru persisten, auto-deps default off)
Scope: `agent_tools` (ToolForge, ToolRegistry, MCP runtime connect), `agent_core` (Skill.deps), `tiko_runtime` (wiring + installer)

## Latar belakang

Audit wiring (des 2026) menemukan tiga celah yang membuat agent **belum bisa
memanfaatkan seluruh kemampuan runtime secara mandiri**:

1. **Forged tools tidak persisten** — `ToolForge._installed` in-memory; setelah
   restart daemon tool buatan agent hilang dan harus dibuat ulang.
2. **Server MCP baru hanya via config + restart** — tidak ada jalur runtime
   untuk menghubungkan server MCP baru dari percakapan.
3. **Skill tanpa dependency resolver** — frontmatter tidak punya cara
   mendeklarasikan dependensi (mis. `pip install requests`).

## 1. Katalog forged tool persisten (gap 1)

- `ToolForge({String? persistPath})`: setiap def yang lulus kontrak disimpan ke
  `data/forged_tools.json` (best-effort — kegagalan disk tidak menggagalkan
  instalasi sesi berjalan).
- `forge.restoreInstalled({hasTool, registerTool})`: dipanggil saat startup
  runtime; **setiap def diuji ulang lewat contract tests** sebelum dipasang —
  tanpa sandbox atau kontrak tidak lulus = dilewati dengan pesan jujur
  (event `forge.restored` berisi `restored` + `skipped`). Tidak ada instalasi
  buta dari file.
- `forge.forget(name)`: cabut dari katalog agar restart tidak memulihkan lagi.
- `ForgedToolDef`/`ForgeTest` kini punya `toJson`/`fromJson` (fail-closed:
  entri tidak valid dilewati, bukan dipaksakan).

## 2. `mcp_connect` — server MCP saat runtime (gap 2)

Tool baru `mcp_connect` (risk `high`, timeout 120s), tiga aksi:

- **connect**: `id` + `type=stdio` (`command`+`args`, wajib sandbox OS —
  `SandboxKind.none` ditolak fail-closed) atau `type=http` (`url` **wajib
  https**), plus **`allow` wajib**: array 1–128 nama tool eksplisit (tidak ada
  allow-all). Koneksi lewat `McpToolLoader.loadServers` yang sama dengan
  config statis — screening poisoning, anti rug-pull, dan risk floor otomatis
  berlaku. Sukses → config disimpan ke `data/mcp_runtime_servers.json`.
  Gagal → **tidak persisten**, status jujur dikembalikan.
- **disconnect**: tutup klien (`McpToolLoader.closeById` — baru), cabut proxy
  tool `mcp_<id>_*` via `ToolRegistry.unregisterWhere` (baru), hapus dari
  katalog.
- **list**: status loader + isi katalog runtime.

**Reconnect otomatis**: `ToolOps.startMcp()` kini menggabungkan katalog
runtime ke daftar server (dedup by id — config statis selalu menang). Jadi
server yang dihubungkan agent bertahan lintas restart, dengan validasi penuh
di setiap boot.

Batas jujur v1: header HTTP/OAuth kustom **tidak** tersedia via runtime connect
(gunakan config statis + SecretRefs); koneksi runtime hanya https publik.

## 3. Dependency skill opt-in (gap 3)

- Frontmatter SKILL.md menerima `deps:` (list perintah, mis.
  `["pip install requests"]`) — diparse ke `Skill.deps`.
- Config `skills.auto_install_deps` (**default false**): bila aktif,
  `SkillDepsInstaller` menjalankan tiap dep **di OS sandbox** yang sama dengan
  script tools, **sekali per (slug, sha256)** — marker
  `data/skill_deps/<slug>-<hash>.done` mencegah eksekusi ulang; konten skill
  berubah = hash berubah = dep dievaluasi lagi.
- Fail-closed: tanpa sandbox = dilewati dengan event `skill.deps_skipped`;
  dep gagal/terlalu panjang (>16 kata) = sisa dep dilewati, event
  `skill.deps_failed` dengan alasan jujur; **skill tetap dimuat** (dependency
  mungkin belum tersedia — tidak pernah menggagalkan skill/startup).
- Hook: akhir init runtime + `reloadSkills()` (install Skills Hub memicunya).

## 4. Wiring audit (temuan)

Gerbang anti-regresi **sudah ada sejak PR #340**:
`packages/agent_tools/test/tool_wiring_contract_test.dart` membuktikan setiap
kelas publik `implements Tool` (158 kelas) ter-konstruksi di kode produksi,
dengan allowlist `_knownUnwired` yang **kosong**. Hasil audit manual dengan
heuristik berbeda menegaskan hal yang sama: satu-satunya pola "unwired" yang
nyata adalah kelas yang dikonstruksi lewat factory se-file
(`createBuiltinTools`, `createPrediksiTools`, `ScriptToolRunner.loadAll`) —
semuanya wired. Tool baru di PR ini (`mcp_connect`) ikut tercakup gerbang itu.

## Kebijakan status (jujur)

- Forge persistence & mcp_connect: aktif secara default di runtime (katalog
  kosong = tidak ada perubahan perilaku), tetapi **eksekusi tetap tunduk**
  approval flow tool risk `high` yang sudah ada.
- Skill auto-deps: **default off**; on = eksekusi sandboxed + marker per
  versi + event jujur. Tidak ada instalasi di luar sandbox, tidak pernah
  menggagalkan skill atau startup.

## Test

- `packages/agent_tools/test/tool_forge_persist_test.dart` (3): persist
  roundtrip lintas forge + re-test kontrak; restore fail-closed; forget +
  entri korup dilewati.
- `packages/agent_tools/test/mcp_runtime_connect_test.dart` (6): allowlist
  wajib, https-only, stdio tanpa sandbox ditolak, disconnect jujur, list,
  katalog dedup/remove.
- `packages/agent_core/test/skill_deps_frontmatter_test.dart` (2): parse
  `deps:` + perilaku lama utuh.
