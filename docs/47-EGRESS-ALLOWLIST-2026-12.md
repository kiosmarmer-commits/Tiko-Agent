# 47 — Kebijakan Egress Jaringan Per-Tool — 2026-12

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-09. Status: **Implemented** (opt-in, additive, fail-closed).

## Latar

Proteksi jaringan yang sudah ada bersifat universal: `SsrfGuard` memblokir
loopback/metadata/DNS-rebinding pada tool web, dan `http_request` punya
`http.domain_allowlist` untuk satu tool itu saja. Yang belum ada: kebijakan
egress **per-tool yang dikonfigurasi operator** — misal `webhook_post` hanya
boleh mengirim ke domain webhook terdaftar, `a2a_send_task` hanya ke agent
internal, atau memblokir seluruh jaringan untuk tool tertentu.

## Desain

### 1. Tipe kebijakan (`packages/agent_core/lib/src/egress_policy.dart`)

- `EgressMode { allow, deny }` — mode default untuk tool tanpa rule.
- `EgressToolRule { blockAll, allowHosts }` — rule satu tool: diblokir
  penuh, atau dibatasi ke daftar pola host.
- `EgressPolicy { defaultMode, rules, globalDenyHosts }` — `rules` dipetakan
  per nama tool; kunci `*` berlaku untuk semua tool tanpa rule eksplisit
  (rule spesifik selalu menang).
- `check(tool, url)` mengembalikan `null` bila diizinkan, atau pesan
  penolakan (bahasa Indonesia). Urutan evaluasi: URL invalid/skema
  non-HTTP → tolak; host kena `globalDenyHosts` → tolak; rule tool;
  terakhir `defaultMode` (`deny` memblokir tool tanpa rule).
- Pencocokan host (lowercase, port diabaikan): `example.com` apex + semua
  subdomain (fail-closed — deny list ikut memblokir subdomain);
  `.example.com` sama dengan `example.com`; `*.example.com` hanya subdomain.
- `isEmpty` true bila tidak ada konfigurasi → pemanggil melewati pemeriksaan
  (nol perubahan perilaku).

### 2. Penyisipan ke tool (`ToolContext.egress`)

`ToolContext` mendapat field opsional `egress` (additive, null default).
`AgentLoop` menerima `egressPolicy` dan meneruskannya ke `ToolContext` pada
setiap eksekusi tool. `EgressPolicy` ditempatkan di `agent_core` (bukan
`agent_security`) untuk menjaga arah dependensi paket.

### 3. Enforcement di tool jaringan (`packages/agent_tools`)

Helper `egressCheck(tool, ctx, url)` (lib/src/egress.dart) dipanggil sebelum
request keluar pada:

- `http_request` — sebelum SSRF check (fail-closed lebih awal);
- `webhook_post` — URL target;
- `web_search` — setiap URL halaman hasil yang di-fetch (dipetakan ke blok
  `[n]` yang sama dengan penanda SSRF, tidak menggagalkan pencarian);
- `feed_check` — URL feed;
- `a2a_send_task` — URL agent dan `push_url` (sebelum SSRF).

Tool tanpa kebijakan (`egress == null` atau `isEmpty`) berperilaku persis
seperti sebelumnya.

### 4. Config (`security.egress`)

```yaml
security:
  egress:
    default: allow          # atau deny (tool tanpa rule diblokir)
    deny_hosts:             # blokir global semua tool
      - ".internal"
    tools:
      http_request:
        allow:
          - api.example.com
          - "*.cdn.example.com"
      web_search: true      # bentuk ringkas: block_all
```

Parsing di `TikoConfig._parseEgress` mengikuti pola fail-closed config lain:
nilai tidak valid → `ConfigIssue` + fallback tanpa pembatasan. Pola host
tidak valid (mengandung skema/`/`/`:`) ditolak dengan issue.

### 5. Runtime wiring

`TikoRuntime` meneruskan `config.egressPolicy` ke `AgentLoop` utama (null
saat kosong). CLI, daemon, dan seluruh channel yang memakai loop runtime
otomatis tunduk pada kebijakan.

## Test

- `packages/agent_core/test/egress_policy_test.dart` — kebijakan kosong,
  URL/skema invalid, global deny (apex+subdomain), allowlist + wildcard,
  `blockAll`, port/case, rule `*` vs rule spesifik, default deny.
- `packages/agent_tools/test/egress_wiring_test.dart` — `http_request`,
  `webhook_post`, dan `a2a_send_task` dengan fake client: tolak di luar
  allowlist, lolos di dalam, tanpa kebijakan tidak berubah, `blockAll`,
  default deny, `push_url` ditolak sebelum SSRF (tanpa jaringan).
- `packages/tiko_runtime/test/tiko_config_test.dart` — parse `security.egress`
  lengkap + nilai tidak valid → issue + fallback.

## Batasan (jujur)

- Enforcement hanya pada tool yang disebut di §3. Tool lain yang melakukan
  request (mis. provider LLM itu sendiri, MCP server operator, gateway
  webhook outbound) tidak melewati kebijakan ini — keduanya dikelola
  operator via config/env, bukan permukaan yang dikendalikan model.
- Kebijakan bersifat host-level (bukan path/method) dan tidak mencakup DNS
  over HTTPS yang di-resolve manual oleh tool browser headless.
