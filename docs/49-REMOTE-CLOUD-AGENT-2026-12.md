# 49 — Remote Cloud Agent (`tiko remote`) (Desember 2026)

## Latar belakang

Item yang ditunda di docs/46: klien untuk mengendalikan daemon/gateway Tiko
yang berjalan di mesin lain (cloud/VPS) — `TikoRemoteClient` sudah memiliki
`health/chat/chatStream/cancelTurn/approvals`, tetapi belum ada akses ke
endpoint operasional gateway (status, sesi, swarm, teams, events) dan belum
ada perintah CLI yang merangkainya.

## 1. Metode baru `TikoRemoteClient` (additive, `tiko_runtime`)

Semua memakai helper bersama `_requestJson`/`_requestList` dengan pola yang
sama seperti metode lama: `HttpClient` baru per panggilan, header
`Authorization: Bearer <token>`, force close di `finally`, timeout 8 detik.

| Metode | Endpoint | Bentuk hasil |
|---|---|---|
| `status()` | `GET /v1/status` | map status; null bila 404 |
| `sessions()` | `GET /v1/sessions` | `json['sessions']` |
| `swarmSnapshot()` | `GET /v1/swarm/snapshot` | map snapshot; null bila 404 |
| `teams()` | `GET /v1/teams` | `json['teams']` |
| `teamRun(body)` | `POST /v1/teams/run` | map respons (goal wajib diisi gateway) |
| `cancelTeamRun(body)` | `POST /v1/teams/runs/cancel` | map respons (`run_id`) |
| `events({limit})` | `GET /v1/events?limit=N` | `json['events']` |

Fail-closed: HTTP ≥ 400 (kecuali 404 yang diizinkan) melempar `HttpException`.

## 2. Perintah CLI `tiko remote`

```
tiko remote <status|sessions|swarm|teams|team-run|team-cancel|logs|events|chat>
            [--host H] [--token T] [--allow-insecure] [--follow] [--limit N]
```

- Base URL: `--host` (boleh full URL atau `host:port`), env `TIKO_REMOTE_URL`,
  atau default `http://127.0.0.1:<apiPort>` (default 8787).
- Token: wajib — `--token` atau env `TIKO_REMOTE_TOKEN`; tanpa token perintah
  ditolak (exit 2).
- Fail-closed TLS: `http://` ke host non-loopback ditolak kecuali
  `--allow-insecure` (risiko token bocor di jaringan).
- `events --follow`: poll tiap 3 detik sampai di-interrupt (Ctrl-C).
- `chat "<teks>"`: satu turn streaming via `chatStream()` (delta live).
- `team-run "<goal>"`: goal wajib; `--limit N` → `max_concurrency`.

## 3. Test

`packages/tiko_runtime/test/remote_cloud_test.dart` — server loopback stub
memverifikasi shape setiap endpoint, bearer token, query `limit`, 404 → null
untuk status/swarm, dan HTTP 500 → `HttpException` (fail-closed). Tanpa
jaringan eksternal.

## Status

**Implemented** — kode, wiring CLI, dan test kontrak tersedia.
