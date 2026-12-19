# 38 — Paritas Hermes lanjutan: agentskills.io penuh + bundling Nous Portal

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


**Status:** Desember 2026. **Bukti:** `packages/agent_core/lib/src/skills.dart`,
`packages/agent_core/lib/src/agentskills_io.dart`,
`packages/agent_tools/lib/src/mcp/device_code.dart`,
`packages/tiko_runtime/lib/src/portal_token_store.dart`,
`packages/tiko_runtime/lib/src/tiko_config.dart`,
`packages/tiko_runtime/lib/src/tiko_runtime.dart`, `apps/tiko/bin/tiko.dart`.

Dua gap kecil hasil audit perbandingan Tiko vs Hermes Agent (NousResearch):

1. **G1 — format skill standar agentskills.io belum "penuh"**: adapter
   `AgentSkillManifest`/`AgentSkillConverter` sudah ada (instal Skills Hub dan
   `tiko import`), tetapi (a) parser `SkillParser` yang dipakai
   `SkillRegistry.loadFromDirectory` memakai parser frontmatter baris-per-baris
   yang salah memparse frontmatter standar (block list `allowed-tools:`,
   deskripsi ber-`:`, map `metadata`), dan (b) jalur **ekspor**
   (`AgentSkillConverter.toSkillMarkdown`) tidak pernah ter-wire ke CLI.
2. **G2 — bundling Nous Portal ala `hermes setup --portal`**: provider model
   `nous_portal`, backend pencarian `nous_portal` pada `WebSearchTool`, dan
   tool browser cloud portal sudah ada, tetapi **tidak ada satu alur
   kredensial** yang menyatukannya (backend pencarian portal bahkan tidak
   pernah menerima API key dari config).

## 1. G1 — agentskills.io penuh

### 1.1 Parser frontmatter YAML sungguhan

`SkillParser.parse` (`packages/agent_core/lib/src/skills.dart`) kini mencoba
`loadYaml` lebih dulu; hasilnya diratakan menjadi map `String -> String`
(`YamlList` -> `[a, b]`, map bersarang -> kunci `metadata.key`). Bila YAML
tidak valid (mis. frontmatter lama dengan `description: a: b` tanpa kutip),
fallback ke parser baris-per-baris lama — perilaku lama 100% terjaga.

Kunci standar ikut dipetakan: `allowed-tools` -> `tools`,
`metadata.triggers` -> `triggers`. Artinya skill Hermes/agentskills.io
apa pun di `<skills>/<slug>/SKILL.md` otomatis termuat saat startup runtime.

### 1.2 Ekspor ke standar

```bash
tiko skills export <slug> [--out <dir>]
```

Menulis `<out>/<slug>/SKILL.md` via `AgentSkillConverter.toSkillMarkdown`
(trigger Tiko dipertahankan lewat `metadata.triggers`, tools lewat
`allowed-tools`, plus `tiko_version`/`tiko_status`). Status skill tidak berubah
— ekspor murni serialisasi.

## 2. G2 — bundling Nous Portal

### 2.1 Config

```yaml
nous_portal:
  enabled: true
  base_url: "https://api.nousresearch.com"
  client_id: "tiko-agent"
  api_key: "env:NOUS_PORTAL_API_KEY"   # SecretRef wajib (secret mentah ditolak)
  device_auth_url: ""                   # kosong = <base_url>/oauth/device/code
  token_url: ""                         # kosong = <base_url>/oauth/device/token
  scopes: []
```

Catatan jujur: endpoint device/token portal bersifat deployment-specific;
default diturunkan dari `base_url` dan bisa dioverride.

### 2.2 Alur kredensial (satu sumber, tiga konsumen)

`TikoRuntime.create` me-resolve kredensial portal dengan urutan:

1. SecretRef `nous_portal.api_key` (`env:NOUS_PORTAL_API_KEY`), lalu
2. token hasil `tiko portal login` di
   `<dataDir>/portal.token` (`PortalTokenStore`, permission 0600, atomic
   rename, anti-symlink — pola `ApiTokenStore`).

Kredensial yang sama otomatis dipakai oleh:

- `WebSearchTool` backend `nous_portal` (sebelumnya tidak pernah menerima key
  dari config — mati total),
- `NousPortalBrowserTool` yang didaftarkan runtime dengan kredensial
  eksplisit (parity wiring fail-closed default tetap ada sebagai fallback bila
  tanpa kredensial),
- provider chat `nous_portal` (sudah ada; kredensial tetap lewat SecretRef
  provider masing-masing).

### 2.3 CLI

```bash
tiko portal login    # device-code RFC 8628: tampilkan verification_uri +
                     # user_code, poll token, simpan 0600
tiko portal status   # enabled + kredensial tersedia atau tidak
tiko portal logout   # hapus token
```

`McpOAuthDeviceCode` mendapat callback `onAuthorizationRequired` (dipanggil
tepat setelah device code diterima, sebelum polling) sehingga instruksi
otorisasi tampil segera tanpa mempengaruhi pemakai MCP lama (kompatibel —
callback opsional).

## 3. Batasan

- Login portal memerlukan endpoint device OAuth yang benar di sisi deployment
  portal (lihat §2.1).
- GUI belum punya tombol ekspor/import SKILL.md (CLI + Skills Hub dulu).
- Tidak ada dependensi baru (`yaml` sudah ada di `agent_core`).

## 4. Test

- `packages/agent_core/test/skill_parser_agentskills_test.dart` — block list
  standar, inline list, fallback parser baris, roundtrip export→parse.
- `packages/agent_tools/test/mcp_oauth_device_test.dart` — callback
  `onAuthorizationRequired` + kompatibilitas tanpa callback.
- `packages/tiko_runtime/test/portal_token_store_test.dart` —
  write/read/delete + permission 0600 + token kosong ditolak.
- `packages/tiko_runtime/test/tiko_config_test.dart` — parse section
  `nous_portal` (default, SecretRef, secret mentah ditolak).
- `packages/tiko_runtime/test/portal_gateway_wiring_test.dart` — runtime
  create: browser portal berkunci + `WebSearchTool` menerima kredensial;
  tanpa kredensial -> fail-closed.
