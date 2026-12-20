# Tiko-Agent

Tiko-Agent adalah monorepo Dart untuk agent AI lokal-first dengan CLI, daemon HTTP/WebSocket, client Flutter, gateway multi-channel, tools, MCP, memory, scheduler, security gate, dan modul prediksi.

Dokumentasi ini membedakan kode yang tersedia, kode yang terhubung ke runtime, dan integrasi yang memerlukan secret atau software host. Source code dan test adalah sumber kebenaran perilaku.

> **Status working tree:** baca [indeks status dan gap](docs/00-INDEX.md#status-audit-working-tree--2026-12-19). Dokumen bernomor `01`–`133` dipertahankan sebagai arsip historis; banner di tiap dokumen mencegah snapshot lama dibaca sebagai kontrak HEAD. [docs/63](docs/63-STATUS-GAP.md) adalah halaman status gap yang hidup.

## Mulai cepat

```sh
git clone https://github.com/kiosmarmer-commits/Tiko-Agent.git
cd Tiko-Agent
bash install.sh
tiko setup --provider mock --smoke
tiko settings
tiko chat
```

`install.sh` memasang dependency Dart, mengompilasi `tiko` serta `agentd` ke `~/.local/bin`, dan mendaftarkan prefix ke PATH shell rc (bila `tiko: command not found`, jalankan `source ~/.bashrc` atau buka terminal baru). `tiko settings`/`/settings` di chat membuka menu pengaturan interaktif di terminal. Instalasi ini tidak memasang Flutter, provider LLM, atau sandbox OS. Detail platform ada di [INSTALL.md](INSTALL.md).

## Peta repository

| Lokasi | Tanggung jawab | Titik masuk utama |
|---|---|---|
| `packages/agent_core` | Agent loop, context, routing, skill gate, multi-agent orchestration | `agent_loop.dart`, `agent_team.dart` |
| `packages/agent_calc` | Kalkulasi decimal deterministik dan batas input | `lib/agent_calc.dart` |
| `packages/agent_providers` | Adapter LLM/decision, capability probe, health, circuit breaker | `lib/agent_providers.dart` |
| `packages/agent_tools` | Registry, built-in tools, sandbox, browser/CDP, MCP, search, vision | `lib/agent_tools.dart` |
| `packages/agent_memory` | SQLite/JSON memory, FTS/BM25, vector index, RAG, layered memory | `lib/agent_memory.dart` |
| `packages/agent_security` | Permission, approval, redaction, audit, prompt/content guard | `lib/agent_security.dart` |
| `packages/agent_gateway` | Gateway messaging, webhook, voice, TTS/STT, smart-home provider | `lib/agent_gateway.dart` |
| `packages/agent_scheduler` | Cron, timezone/DST, job store, retry, delivery acknowledgement | `lib/agent_scheduler.dart` |
| `packages/tiko_runtime` | Composition root: config, runtime, approval, bots, plugin, self-learning | `lib/tiko_runtime.dart` |
| `packages/prediksi` | Indikator, sinyal, risiko, backtest, siklus, ensemble prediksi | `lib/prediksi.dart` |
| `packages/simpul_core` | Vault Markdown/Obsidian, index, graph, RAG, layout | `lib/simpul_core.dart` |
| `packages/tiko_tui` | Komponen terminal UI | `lib/tiko_tui.dart` |
| `apps/agentd` | Daemon gateway + HTTP/WebSocket API | `bin/agentd.dart` |
| `apps/tiko` | CLI utama dan command lokal | `bin/tiko.dart` |
| `apps/agent_flutter` | Client Flutter untuk API agentd | `lib/main.dart` |
| `apps/tiko_widgets` | Widget Flutter reusable dan GenUI renderer | `lib/tiko_widgets.dart` |
| `apps/simpul` | CLI vault Simpul | `bin/simpul.dart` |

## Kapabilitas

### Runtime dan reasoning

- ReAct-style agent loop dengan budget, cancellation, timeout, tool concurrency, loop guard, dan evidence ledger.
- Routing provider bertingkat dengan capability probe, health state, fallback, dan circuit breaker.
- Multi-agent DAG: registry agent, task graph, wave parallel, blackboard, cancellation, dan synthesis.
- Skills: draft, evaluate, approve, rollback, import/export `SKILL.md`, metrics, dan ledger.
- Self-learning/reflection dengan guard, score, approval, dan idle consolidation.

### Tools, MCP, dan browser

- Built-in tools untuk file, shell terjaga, kalkulasi, memory, scheduler, search, vision, image/video, sandbox, worktree, skill hub, dan subagent.
- MCP stdio dan Streamable HTTP dengan OAuth client-credentials/authorization-code, reconnect, session recovery, sampling, tools/list, dan tools/call.
- Browser CDP lokal dan backend remote Browserbase/Browser Use; router dapat fallback ke Chromium lokal. Login sessions dapat persisten antar-run dengan env `TIKO_BROWSER_PROFILE_DIR` (direktori profil Chromium yang sama dipakai ulang).
- Search provider berlapis dengan parallel search dan fallback terukur.
- Tiko bisa menjadi MCP server melalui stdio (`tiko mcp`) maupun Streamable HTTP (`tiko mcp --http`) agar agent lain mengendalikannya tanpa subprocess. Transport HTTP mendukung protokol stateless 2026-07-28 di samping jalur legacy session: header routing wajib `Mcp-Method`/`Mcp-Name`, `resultType`, `server/discover`, list cacheable, dan Tasks extension poll-based (docs/29 §1).
- Tool tambahan (docs/29 §5): `html_select` (CSS selector), `email_label` (IMAP UID STORE ±FLAGS), `upload_s3` (SigV4 penuh, kompatibel MinIO), `doc_extract` (PDF/DOCX/XLSX), dan `mlx_convert` (konversi model lokal, fail-closed tanpa binary). Benchmark tool-call dapat dijalankan via `tiko bench` (docs/29 §4).
- Tool hooks (docs/26 §4): aturan script `pre`/`post` yang berjalan sebelum/sesudah tool dipakai — paritas Claude Code PreToolUse/PostToolUse. Fase `pre` dengan exit 2 menolak tool call; error lain fail-open. Dikelola lewat config `tool_hooks:` atau CRUD live `GET/POST/PATCH/DELETE /v1/tool-hooks*` (GUI: halaman **Tool hooks**).
- Orkestrasi plan-execute (docs/26 §3): perintah `/plan-execute <tujuan>` menyusun rencana `N. langkah :: kriteria`, mengeksekusi langkah-per-langkah dengan retry sekali, verifikasi akhir, dan laporan markdown jujur. Opt-in via config `agent.plan_execute` (default false). Di CLI juga tersedia `tiko plan <tujuan> [--max-steps N]` — wiring `PlanExecuteOrchestrator` langsung (docs/28); plan tersimpan dapat dilanjutkan tanpa plan ulang via `tiko plan --resume` (docs/29 §6).
- Reliability agentic (docs/132): run/checkpoint/trace/guardrail/evaluation disimpan atomik, plan-execute dapat di-resume dari state durable, chat dapat di-replay dengan linkage `replay_of`, dan endpoint `/v1/agentic/runs*` serta console **Runs** menampilkan observability. Store yang tidak persisten ditolak untuk resume/replay; chat mid-loop resume belum diklaim. Guardrail input/output/tool/permission menggunakan pipeline yang sama; Flutter CI lulus, sedangkan QA perangkat nyata tetap host-only.

### Memory dan data

- SQLite sebagai backend utama bila tersedia, JSON fallback untuk lingkungan terbatas.
- FTS/BM25, vector index, hybrid retrieval, RRF, rerank, citation context, session store, memory provider eksternal, dan memory layer episodic/semantic/procedural.
- Semua data runtime berada di `data/` dan tidak boleh masuk Git.

### Gateway dan automation

- Telegram, Discord, Slack, WhatsApp, Email, Signal, Matrix, LINE, Teams webhook/Bot Framework inbound, Home Assistant, dan webhook HTTP sesuai konfigurasi.
- STT multi-provider dengan pemilihan provider, inbound voice WhatsApp/Discord, dan attachment `send_file` untuk channel yang mendukung upload. Kredensial yang belum lengkap gagal tertutup.
- Kanban durable memiliki REST mutations untuk add/claim/complete/fail/delete serta kontrol pada Flutter client; Flutter CI lulus, sedangkan QA perangkat nyata tetap host-only.
- Delivery wrapper menyediakan timeout, retry terbatas, exponential backoff, dan close forwarding.
- LINE memiliki webhook routing dan validasi HMAC signature.
- Scheduler mendukung cron, IANA timezone/DST, retry, acknowledgement, dan dead-letter queue durabel. Halaman **Automations** Flutter menampilkan DLQ dengan konfirmasi replay/discard serta refresh snapshot; replay tetap at-least-once dan exactly-once end-to-end tidak diklaim (docs/128, docs/133). Flutter CI lulus; QA perangkat nyata tetap host-only.
- OTLP trace export bersifat opt-in dan privacy-filtered. Batch yang gagal masuk retry terbatas dengan antrian bounded; status HTTP non-2xx tidak dianggap sukses. Kesehatan exporter dapat dipantau melalui field `otel` pada `GET /v1/insights`; collector produksi dan alerting SLO masih memerlukan validasi host.
- Interop A2A (Agent2Agent, docs/26 §1): Agent Card di `/.well-known/agent-card.json` dan JSON-RPC 2.0 di `POST /v1/a2a` — `message/send`, `message/stream` (SSE `text/event-stream` dengan urutan status `submitted → working → completed/failed`), dan `tasks/get`. Conformance A2A v1.0 (docs/27) di server standalone `tiko a2a` maupun endpoint daemon: `tasks/list` (filter + paginasi cursor), `tasks/cancel` (in-flight), dan `tasks/resubscribe` (event pertama objek Task). Agent Card dapat ditandatangani JWS HS256 (sidecar `/.well-known/agent-card.jws`, env `TIKO_A2A_CARD_KEY`; tanpa key → 404 fail-closed) dan daemon mendukung RBAC API keys via env `TIKO_API_KEYS` (role `viewer`/`operator`/`admin`) (docs/29 §2–3).

### Smart home

`agent_gateway` menyediakan kontrak seragam `SmartHomeProvider` untuk Home Assistant REST/WebSocket, Tuya Cloud HMAC-SHA256, SONOFF/eWeLink CUBE/iHost REST/SSE, dan Google Home SDM. Google Home juga dapat dihubungkan melalui Home Assistant. Kredensial hanya dari environment (`TIKO_HOME_ASSISTANT_URL/TOKEN`, `TIKO_TUYA_*`, `TIKO_EWELINK_*`, `TIKO_GOOGLE_SDM_*`); tanpa env yang lengkap provider terkait tetap tidak aktif.

Provider user-facing lewat tool `smart_home` dan REST `agentd` (`docs/131`): list/get devices serta `POST /v1/smart-home/devices/{provider}/{id}/execute`. Semua eksekusi REST dan aksi automasi perangkat kini melewati approval broker yang sama. Home Assistant dan eWeLink memiliki push event dengan reconnect; provider lain memakai polling 15 detik sebagai fallback. Event dinormalisasi ke `smart_home.device_changed` dan dapat dibaca Flutter melalui WebSocket authenticated `/v1/stream`.

GUI Smart home memiliki detail/full state yang disamarkan, quick control yang didukung provider, dan dialog JSON fallback. Halaman **Automasi perangkat** menyediakan CRUD rule durable untuk trigger perubahan perangkat atau cron, dengan aksi `notify`, `ai`, dan `device_command`. Endpoint automasi: `GET/POST /v1/smart-home/automations`, `PATCH/DELETE /v1/smart-home/automations/{id}`, `POST .../{id}/run`, dan `GET .../runs`. QA perangkat nyata dan kredensial provider tetap host-only.

### Security

- SecretRef/environment-based secret, redaction, SSRF guard, permission gate, approval broker, audit event, prompt/content guard, kill switch, dan fail-closed sandbox policy.
- AI governance draft (docs/126): risk register, system/model inventory, incident and evaluation ledgers, cross-process-safe persistence, `tiko governance*` CLI, dan `/v1/governance*` API. Status formal governance tetap `Partial`; bukan klaim compliance.
- `API_TOKEN`, bot token, OAuth secret, dan provider key tidak boleh ditulis langsung ke YAML, source, README, atau test fixture.

## Dokumentasi berdasarkan urutan baca

1. [INSTALL.md](INSTALL.md) — instalasi, setup, Flutter, daemon, API, troubleshooting.
2. [docs/00-INDEX.md](docs/00-INDEX.md) — status implementasi dan peta dokumentasi.
3. [docs/01-ARSITEKTUR.md](docs/01-ARSITEKTUR.md) — aliran runtime dan composition root.
4. [docs/02-PROVIDER-AI.md](docs/02-PROVIDER-AI.md) — provider, routing, health, circuit breaker.
5. [docs/03-TOOLS-MCP-SKILLS.md](docs/03-TOOLS-MCP-SKILLS.md) — tools, MCP, sandbox, skills.
6. [docs/04-MEMORI-DB-PENCARIAN.md](docs/04-MEMORI-DB-PENCARIAN.md) — memory dan retrieval.
7. [docs/05-SCHEDULER-BOT-GATEWAY.md](docs/05-SCHEDULER-BOT-GATEWAY.md) — scheduler, bot, channel.
8. [docs/06-AGENT-ALGORITMA-SELFLEARNING.md](docs/06-AGENT-ALGORITMA-SELFLEARNING.md) — loop, evaluasi, self-learning.
9. [docs/07-KEAMANAN-OBSERVABILITAS.md](docs/07-KEAMANAN-OBSERVABILITAS.md) — threat model dan observability.
10. [docs/08-PEDOMAN-PENGEMBANGAN.md](docs/08-PEDOMAN-PENGEMBANGAN.md) — aturan menambah modul, fitur, algoritma.
11. [docs/HERMES-TOOLS-GAP-ANALYSIS-2026-11-20.md](docs/HERMES-TOOLS-GAP-ANALYSIS-2026-11-20.md) — analisis parity Hermes; snapshot, bukan kontrak runtime.

## Validasi lokal

```sh
dart pub get
dart analyze --fatal-warnings
dart test
bash scripts/validate.sh
```

Untuk area tertentu:

```sh
dart test packages/agent_tools/test
dart test packages/agent_gateway/test
dart test packages/tiko_runtime/test
flutter analyze apps/agent_flutter
flutter test apps/agent_flutter/test
```

CI juga menjalankan shell/Python validation, strict analysis setiap workspace member, test Dart, random-order test, CLI/setup smoke, installer smoke, daemon lifecycle, dan validasi/build Flutter. Status terbaru harus dibaca dari GitHub Actions.

## Aturan perubahan singkat

Sebelum coding, tentukan package pemilik, kontrak publik, state/data yang berubah, security boundary, dan acceptance test. Tambahkan test isolasi untuk perilaku baru, jalankan analyzer + test package terkait, lalu perbarui dokumentasi dan status. Baca [pedoman pengembangan](docs/08-PEDOMAN-PENGEMBANGAN.md) sebelum mengubah loop agent, memory, routing, security, gateway, atau algoritma prediksi.

## Lisensi

Lihat [LICENSE](LICENSE).
