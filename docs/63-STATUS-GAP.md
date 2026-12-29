# 63 — Status Gap dan Wiring Konsolidasi

**Status HEAD working tree:** audit 2026-12-20
**Rujukan utama:** [00-INDEX.md](00-INDEX.md#status-audit-working-tree--2026-12-20)

Dokumen ini adalah status hidup untuk pekerjaan wiring. Dokumen bernomor lain
adalah arsip historis kecuali bagian yang secara eksplisit diperbarui. Source
code dan test adalah bukti utama; tidak ada klaim `Implemented` tanpa bukti.

## 1. Perubahan yang sudah ter-wire pada working tree

| Area | Status | Entry point dan bukti |
|---|---|---|
| A2UI host create/update | Implemented (Dart) | `agentd` → `A2uiToolBridge.create` → `HttpApiServer POST /v1/surfaces`; ownership sesi, validasi envelope, snapshot/index restart-safe, dan cleanup delete/prune. Test `a2ui_bridge_test.dart` dan `http_api_surfaces_test.dart`. |
| Kanban mutations | Implemented (API/Dart) | `POST /v1/tasks`, `POST /v1/tasks/<id>/claim|complete|fail`, `DELETE /v1/tasks/<id>`; shared `KanbanBoard` dengan cross-process lock. Test `http_api_tasks_mutation_test.dart`. |
| Kanban Flutter controls | Implemented (Dart + Flutter source); Flutter CI lulus; device QA host-only | `AgentApiClient`, `HttpAgentRepository`, `app_state`, dan dialog di `tasks_view.dart`. Job Flutter analyze/test/web build pada `main` lulus; QA perangkat nyata tetap memerlukan host. |
| STT providers dan inbound voice | Implemented | `SttClient.fromEnvironment`, provider selection, host transcriber injection, WhatsApp/Discord audio download dan transcription. Test `stt_provider_test.dart`, `stt_inbound_test.dart`, dan voice STT tests. |
| `send_file` attachments | Implemented per supported channel | Telegram, Discord, Slack Bot, WhatsApp, SendGrid, dan SMTP MIME. Missing credentials fail-closed; bukan klaim untuk semua gateway. |
| Generic LLM vision | Implemented (adapter/wiring) | `LlmVisionProvider` menggunakan `ChatImage`; runtime meneruskan provider/model dan memerlukan capability `vision`. Test `vision_llm_test.dart`. |
| Remote connection settings | Implemented | Sudah ada pada **Settings → Connection**. HTTP plain non-loopback ditolak pada client dan form settings. |
| Platform setup Web/Termux/desktop | Implemented (scripts + CI source); device QA host-only | `termux_setup.sh` memisahkan CLI/API dari build Web opsional, `run_agentd.sh` memberi peringatan saat Web root belum ada, dan desktop CI tidak menyematkan absolute path `AGENTD_BIN`. Test offline `test_platform_scripts.py`. |
| API base URL validation | Implemented (Dart/Flutter source); Flutter CI required | Validator bersama dipakai startup, Settings, dan `updateConnection`; alias `10.0.2.2` hanya untuk Android. Test `connection_validation_test.dart`. |
| Secure UI cookie | Implemented (Dart + round-trip test source); device QA host-only | Cookie LAN non-loopback hanya diterbitkan melalui HTTPS dengan `Secure`; loopback HTTP tetap kompatibel. Test `http_api_secure_cookie_test.dart`. |
| AI governance draft | Implemented (draft); formal Partial | Risk/system/incident/evaluation ledgers, CLI/API, dan runbook di docs/126. Tidak ada klaim compliance atau monitoring produksi. |
| Provider preset dan MCP health GUI | Implemented (Dart + Flutter source); Flutter CI lulus; device QA host-only | `providerConfig()` memakai dedicated presets endpoint dengan fallback snapshot; `pluginsTools()` merge health MCP saat admin refresh dengan fallback snapshot plugin. Test repository/API client/widget dan job Flutter CI lulus; QA perangkat nyata tetap host-only. |
| TLS client mobileconfig GUI | Implemented (Dart + Flutter source); Flutter CI lulus; device QA host-only | `POST /v1/tls/clients/mobileconfig` dipanggil setelah konfirmasi; plist dikembalikan mentah dan hanya diunduh, tidak disimpan di state atau ditampilkan. Enforcement mTLS pada listener sudah implemented opt-in via `api.mtls` (docs/127). |
| Scheduler DLQ API + GUI | Implemented (Dart + Flutter source); Flutter CI lulus; device QA host-only | `GET /v1/jobs/dead-letters`, `POST /v1/jobs/<id>/dead-letter/replay`, `POST /v1/jobs/<id>/dead-letter/discard` di-wire ke `rt.jobs` (docs/128). Flutter menampilkan DLQ pada halaman Automations dengan konfirmasi replay/discard, busy state, refresh, dan fallback daemon lama 501 (docs/133). Backend dan Flutter CI lulus; exactly-once end-to-end tetap tidak diklaim. |
| Agentic run persistence | Implemented dengan fail-closed persistence; chat mid-loop resume belum implemented | Store menolak operasi pada state yang tidak dapat dimuat dan melaporkan write failure. Resume/replay langsung melalui runtime ditolak saat store tidak persisten. Chat biasa tetap best-effort bila pembuatan run awal gagal; resume chat mid-loop belum diklaim. |
| OTLP trace export | Implemented dengan bounded retry; production collector/SLO host-only | Batch yang gagal disimpan untuk retry terbatas, HTTP non-2xx diperlakukan sebagai kegagalan, dan antrian dibatasi. Counter `pending_spans`, `dropped_spans`, `export_attempts`, dan `export_failures` tersedia melalui `usageInsights`; collector produksi dan alerting SLO tetap perlu validasi host. |

## 2. Batasan yang masih terbuka

| Item | Status saat ini | Yang harus dilakukan berikutnya |
|---|---|---|
| A2UI bidirectional RPC di luar kontrak yang didukung | Not implemented | Definisikan kontrak RPC, autentikasi, validasi, dan test sebelum menambahkan route. |
| Scheduler exactly-once end-to-end | Not implemented; delivery at-least-once + DLQ | DLQ sudah implemented (docs/128): payload gagal kirim dipertahankan durabel dengan endpoint inspeksi/replay/discard. Exactly-once tetap tidak diklaim tanpa sink transaksional; replay memakai runId/idempotency key yang sama agar sink dengan dedup menolak duplikat. |
| mTLS enforcement | Implemented (opt-in, Dart); device QA host-only | `api.mtls: true` (butuh `api.tls`): listener HTTPS meminta sertifikat klien, request tanpa sertifikat ditolak 401 `mtls_required`, HTTP plain dimatikan anti-bypass (docs/127). Round-trip sertifikat nyata lulus di `local_ca_mtls_test.dart`. CRL/OCSP dan QA perangkat nyata tetap di luar cakupan. |
| Full AST untuk Dart | Implemented (docs/129) | `code_context`/`code_search` memakai `package:analyzer` untuk file Dart: simbol/refs dari node AST, call graph dari invoke aktual (caller `<top-level>` untuk invoke top-level), region chunking sadar signature multi-baris. Dependency `analyzer: ^12.1.0` di `agent_tools` (SDK minimal Dart 3.9, pure Dart). Callee belum di-resolve semantik. |
| Tree-sitter/full AST untuk bahasa non-Dart | Ditunda setelah evaluasi (2026-12-19) | Evaluasi `tree_sitter_language_pack` 2.2.0: PoC di project scratch yang bersih gagal konsisten dengan FRB content-hash mismatch (Dart vs Rust native), dan native library di-download dari GitHub Releases saat runtime — tidak selaras dengan prinsip offline/deterministik repo. Adopsi ditunda; pelaporan issue ke maintainer diblokir permission GitHub App sesi ini. Bahasa non-Dart tetap AST-lite heuristic sampai ada bukti package bekerja bersih (docs/129 §5). |
| Native `llama_cpp` capabilities | Partial | FFI chat worker ada; embedding, tool calling, dan capability lain tidak boleh diklaim tanpa implementasi/test. |
| Native wake-word dan host audio loop | Partial | Subprocess listener/VoiceLoop library ada; capture, playback, dan native engine host belum end-to-end. |
| LinkedIn video `.mp4` | Not implemented | Tool menolak video fail-closed. Implementasikan registerUpload asynchronous, transcode/status polling, dan publish hanya setelah referensi API diverifikasi. |
| Formal AI governance | Partial | Draft controls ada; diperlukan ownership organisasi, monitoring produksi, retention/legal hold, dan review compliance. |
| Flutter and device QA | Flutter analyze/test/build lulus di CI; physical-device QA host-only | Job Flutter pada `main` telah lulus. QA Android/iOS/desktop dan perangkat nyata masih memerlukan host serta kredensial/device farm. |
| Production eval and staging metrics | Offline deterministic eval implemented; live provider/staging metrics host-only | Jalankan `tiko bench`, LongMemEval produksi, distilasi dataset, dan metrik staging dengan provider nyata serta kredensial yang disetujui. |
| Chat mid-loop durable resume | Not implemented; replay dari input tersimpan tersedia | Resume arbitrer memerlukan checkpoint konteks, tool call, approval, dan side-effect/idempotency yang aman. Jangan menggantinya dengan replay yang dapat mengulangi side effect. |

## 3. Aturan penutupan item

1. Tambahkan source dan test deterministik untuk perilaku baru.
2. Wire entry point yang benar (runtime, daemon, CLI, atau GUI), bukan hanya library.
3. Catat konfigurasi, default, kredensial, batas resource, dan kegagalan fail-closed.
4. Jalankan analyzer/test package terkait dan audit empty-catch/docs index.
5. Perbarui [00-INDEX.md](00-INDEX.md) dan dokumen terkait; jangan mewarisi angka test atau status dari arsip.
6. Untuk item yang memerlukan layanan eksternal atau perangkat, gunakan status `Conditional`, `Partial`, atau `Host-only` sampai bukti tersedia.

## 4. Verifikasi branch kerja

Perintah minimum sebelum PR:

```sh
python3 scripts/audit_empty_catch.py .
python3 scripts/audit_docs_index.py .
# Dengan Dart SDK pada PATH, di setiap package yang diedit:
dart analyze --fatal-warnings
dart test
# Pada host dengan Flutter SDK:
flutter analyze apps/agent_flutter
flutter test apps/agent_flutter/test
```

Hasil aktual dan keterbatasan dicatat pada deskripsi PR, bukan disalin dari
dokumen historis.
