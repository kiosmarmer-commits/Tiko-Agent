# 42 — SDK Publik Tiko-Agent + Audit Wiring Menyeluruh (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Status: **Implemented** (SDK Dart) + **Implemented** (OpenAPI spec) +
**Implemented** (panduan interop polyglot).

Dokumen ini mendokumentasikan dua pekerjaan:

1. **Audit wiring menyeluruh** atas seluruh script dan registrasi tool —
   prasyarat yang diminta sebelum implementasi.
2. **SDK publik** (`packages/tiko_sdk`) + spesifikasi OpenAPI 3.1 +
   panduan interop bahasa lain (Rust, Python, Go, Node).

## 1. Hasil audit wiring

Metode: inventaris 166 kelas tool di
`packages/{agent_tools,agent_memory,agent_core,simpul_core}`, lalu
ditelusuri ke titik registrasi (`createBuiltinTools` +
`registerAll`/`register` di `tiko_runtime.dart:1306`), termasuk
verifikasi silang nama tool dan kelas di aplikasi
(`apps/tiko`, `apps/agentd`, `apps/simpul`).

| Dimensi | Hasil | Bukti |
|---|---|---|
| 166 kelas tool vs registry | **Semua ter-wiring.** Temuan awal "18 tool Prediksi tidak terdaftar" adalah false positive — didaftarkan via `createPrediksiTools()` yang di-spread di `createBuiltinTools()` (`packages/agent_tools/lib/src/builtin.dart:109`) | `packages/tiko_runtime/lib/src/tiko_runtime.dart:1306` |
| Proteksi duplikat registrasi | Ada: `ToolRegistry.registerAll` melempar `StateError` bila nama bentrok, dengan preflight batch (penting untuk MCP/plugin agar tidak separuh terdaftar) | `packages/agent_tools/lib/src/registry.dart` |
| Browser artifact (CDP → artifact) | **Sudah terimplementasi**: `Page.startScreencast` → frame PNG + `manifest.json` di `.tiko/browser/recording-<ts>/`, tampil di GUI artifacts | `packages/agent_tools/lib/src/browser_recording.dart`, `cdp_browser.dart:347` |
| MCP wiring | Klien MCP + config manager + `tools/list` snapshot registry (tool MCP/script yang dimuat belakangan tetap terlihat) | `packages/tiko_runtime/lib/src/mcp_config_manager.dart`, `tool_ops.dart` |
| 15 script `scripts/` | Semua ter-referensi di CI (`ci.yml`: audit_empty_catch, audit_docs_index, eval_gate, smoke_agentd, coverage, verify_deps) atau docs (install.sh, termux_setup, run_agentd, flutter_validate, validate) | `.github/workflows/ci.yml`, `docs/00-INDEX.md` |
| GUI command palette | Semua `PaletteAction` merujuk handler yang ada (`_openCommandPalette` → `showCommandPalette`) | `apps/agent_flutter/lib/app_state.dart:1244` |

**Kesimpulan**: tidak ada wiring yang rusak; satu-satunya "lubang"
sebelumnya (SDK publik) adalah kekosongan fitur, bukan bug wiring.

## 2. Desain SDK publik

Lokasi: `packages/tiko_sdk` (anggota pub workspace, diuji CI lewat loop
`packages/*` di `scripts/validate.sh`).

Prinsip desain yang diminta (optimal, agnostik bahasa, tanpa konflik):

- **Zero-dependency**: hanya `dart:io`/`dart:convert`/`dart:async`.
  Tidak bisa menimbulkan konflik versi `pub.dev` di aplikasi host,
  karena tidak menarik paket apa pun.
- **Tipis di atas HTTP/JSON**: SDK bukan runtime terpisah dan tidak
  membagikan state/FFI dengan agent. Bahasa lain cukup memanggil REST
  yang sama — interop murni lewat jaringan, sehingga **tidak mungkin
  konflik** dengan Rust/Python/Go/Node di mesin yang sama.
- **Fail-closed**: respons non-2xx → `ApiException(statusCode, code,
  message)` diekstrak dari body error agentd.
- **Retry aman**: hanya GET/HEAD/DELETE atau POST bersandi
  `Idempotency-Key`, hanya pada 429/5xx, backoff eksponensial +
  menghormati `Retry-After`. POST tanpa key tidak pernah di-retry
  (mencegah pesan ganda).
- **Idempotensi bawaan**: `messages.send` menerima `idempotencyKey`
  yang dipetakan ke header `Idempotency-Key` (server meng-cache hasil
  dan menandai `idempotent_replay`).
- **WS dengan tiket**: `connectStream()` menukar Bearer → tiket
  satu-pakai (`POST /v1/auth/ticket`) lalu upgrade
  `ws://…/v1/stream?ticket=…` — pola yang sama dengan GUI web.
- **Batas sumber daya**: `timeout` per request dan `maxOutputBytes`
  (default 32 MiB) mencegah respons raksasa menghabiskan memori.
- **Buffering event**: `TikoStream.events` mem-buffer event yang tiba
  sebelum listener terpasang (tidak ada race saat connect).

Contoh pakai:

```dart
final client = TikoClient(
  baseUrl: Uri.parse('http://127.0.0.1:7333'),
  apiKey: Platform.environment['TIKO_API_KEY']!,
);
final answer = await client.messages.send(
  'Ringkas berita hari ini',
  idempotencyKey: 'pekerjaan-001',
);
print(answer['text']); // jawaban final agent
await client.close();
```

Fasad resource yang tersedia: `system` (health/status/capabilities/
doctor/agentCard), `sessions`, `messages`, `chat` (kompatibel OpenAI),
`memories`, `skills`, `approvals`, `plans`, `teams` (+ swarm snapshot),
`mission` (execute/scan/autopilot/retention), `logs`, `surfaces`
(A2UI), `providers`, `bots`.

## 3. Interop lintas bahasa (tanpa konflik)

Spesifikasi mesin: `docs/sdk/openapi.yaml` (OpenAPI 3.1, sumber codegen).

Karena seluruh API adalah HTTP + JSON + WebSocket, integrasi dari bahasa
lain tidak butuh FFI, cgo, NIF, atau shared library — tidak ada
kemungkinan konflik ABI/versi. agentd berjalan sebagai proses tersendiri;
klien hanya berbicara lewat `127.0.0.1` (atau host jarak jauh).

### Rust

Tanpa codegen (langsung):

```rust
use serde_json::json;

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let http = reqwest::Client::new();
    let base = "http://127.0.0.1:7333";

    let res: serde_json::Value = http
        .post(format!("{base}/v1/messages"))
        .bearer_auth(std::env::var("TIKO_API_KEY")?)
        .header("Idempotency-Key", "pekerjaan-001")
        .json(&json!({ "text": "Ringkas berita hari ini",
                       "session_key": "rust:default" }))
        .send()
        .await?
        .error_for_status()?
        .json()
        .await?;

    println!("{}", res["text"].as_str().unwrap_or(""));
    Ok(())
}
```

Dengan codegen dari `openapi.yaml`:

```bash
# tipe + klien Rust yang diketik penuh dari spesifikasi
cargo install typify-cli   # atau pakai progenitor untuk klien siap pakai
typify docs/sdk/openapi.yaml > src/tiko_types.rs
```

Crate yang dipakai: `reqwest` + `tokio` + `serde_json` — semuanya di
workspace Cargo milik proyek Rust; tidak menyentuh pub workspace Dart.

### Python

```python
import os, httpx

base = "http://127.0.0.1:7333"
r = httpx.post(
    f"{base}/v1/messages",
    headers={"Authorization": f"Bearer {os.environ['TIKO_API_KEY']}",
             "Idempotency-Key": "pekerjaan-002"},
    json={"text": "Ringkas berita hari ini", "session_key": "py:default"},
)
r.raise_for_status()
print(r.json()["text"])
```

### Go

```go
req, _ := http.NewRequestWithContext(ctx, "POST",
    "http://127.0.0.1:7333/v1/messages",
    strings.NewReader(`{"text":"Ringkas berita hari ini"}`))
req.Header.Set("Authorization", "Bearer "+os.Getenv("TIKO_API_KEY"))
req.Header.Set("Idempotency-Key", "pekerjaan-003")
res, err := http.DefaultClient.Do(req)
// body: {"text": "..."}
```

### Node / TypeScript

```ts
const res = await fetch("http://127.0.0.1:7333/v1/messages", {
  method: "POST",
  headers: {
    Authorization: `Bearer ${process.env.TIKO_API_KEY}`,
    "Idempotency-Key": "pekerjaan-004",
  },
  body: JSON.stringify({ text: "Ringkas berita hari ini" }),
});
const { text } = await res.json();
```

## 4. Mengapa desain ini bebas konflik

1. **Isolasi proses**: agentd adalah proses terpisah; SDK/klien tidak
   pernah memuat kode Dart ke runtime bahasa lain.
2. **Kontrak data, bukan kontrak biner**: JSON schema (OpenAPI) adalah
   kontrak versi yang stabil; perubahan bertambah secara aditif sesuai
   kebijakan repo (additive-only).
3. **Tidak ada dependensi bersama**: SDK Dart zero-dep; klien Rust/
   Python/Go hanya butuh HTTP client standar masing-masing.
4. **Port & auth tunggal**: satu bearer token (`TIKO_AGENTD_TOKEN` di
   sisi server) dan satu port; tidak ada shared file/DB lintas bahasa.

## 5. Batasan yang jujur

- Spesifikasi OpenAPI mencakup endpoint inti `/v1/*` yang stabil
  (sesi, pesan, chat, approval, plan, memori, skill, tim, misi, log,
  surfaces, providers, bots). Endpoint admin jarang dipakai (mis.
  `providers/config/*`) diringkas sebagai `FreeObject`.
- `TikoStream` satu listener per koneksi; buat beberapa klien untuk
  beberapa listener paralel.
- Feature gap Antigravity yang **tidak** diimplementasikan di sesi ini
  (butuh kerja GUI Flutter/cloud besar dan tidak bisa diverifikasi di
  sandbox tanpa Flutter SDK): papan swarm UI penuh, UI marketplace MCP,
  agent cloud jarak jauh. Semua API backend-nya sudah ada
  (`/v1/swarm/snapshot`, `/v1/teams/*`, MCP config) dan terekspos
  lewat SDK ini, sehingga GUI bisa dibangun belakangan tanpa perubahan
  API.
