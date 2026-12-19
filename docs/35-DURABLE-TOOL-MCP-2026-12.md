# Durable tool journal, tool RAG hybrid, capability MCP, harness eval (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Dokumen ini merekam implementasi empat fitur hasil analisis gap terhadap
referensi eksternal (docs/34 lanjutan): durable execution (Temporal/Inngest —
Replit, Codex, Cursor memakai pola serupa), ScaleMCP (arXiv 2505.06416),
MCPMark (ICLR 2026), MCP-Universe (arXiv 2508.14708), LiveMCPBench
(arXiv 2508.01780), SEP-1577 (sampling tools), SEP-1686 (tasks), dan spec MCP
2025-11-25/2026-07-28. Prinsip sama dengan docs/29: **additive-only,
fail-closed, tanpa dependensi baru, klaim jujur**.

Catatan jujur atas laporan analisis gap awal: dari 7 rekomendasi (A1, A2, A3,
T1, T2, T3+T5, M2), empat ternyata **sudah ada** di repo dan tidak diimplement
ulang — A2 approval persist (`ApprovalLedger` persist + expire after lock),
A3 event trigger (`custom_webhook` mode `job` + `jobTrigger`), T2 MCP tool
guard (`McpToolGuard` via `McpToolLoader(fingerprintPath, allowFlaggedTools)`),
T4 registry (`McpRegistryClient` + tool search/preview, tiko_runtime). Gap
nyata yang diimplement: A1, T1, T3+T5, M2.

## 1. Durable turn journal (A1)

Jurnal append-only bebas-konten untuk tool-call, pola *durable execution*
(Temporal event history) versi ringkas:

- **`TurnJournal`** (`tiko_runtime/src/turn_journal.dart`): JSONL
  `dataDir/journal/turn_journal.jsonl`, pasangan `begin`/`end` per tool-call.
  Rekaman hanya metadata (nama tool, hash argumen pendek, session/turn id, ok,
  durasi, errorKind) — **bebas-konten**, tidak pernah mencatat nilai argumen
  atau hasil. `unfinished()` mendeteksi begin tanpa end pasca-crash;
  `markResumed(ids)` menulis rekaman `resume` (append-only, riwayat tidak
  ditimpa); rotasi cap 1 MiB dengan rewrite atomik (tmp + rename); file korup
  → dibaca sebagai kosong (fail-closed); never-raises.
- **`JournaledToolExecutor`** (`turn_journal_tool.dart`): decorator **paling
  dalam** di chain executor (di bawah `HookedToolExecutor`) sehingga tool yang
  di-deny pre-hook tidak terjurnal; exception dicatat `ok: false` +
  `errorKind` runtimeType lalu di-rethrow.
- **`TurnJournalTool`** (spec `turn_journal`, risk low): aksi `list`
  (unfinished + recent) dan `resume` (markResumed) — agent dapat
  men-self-recover setelah crash.
- **Wiring** (`tiko_runtime.dart`): default on (`agent.turn_journal != false`
  di `TikoConfig`); status di `agentMonitorStatus()` → `turn_journal:
  {enabled, unfinished}`.
- **Test**: `turn_journal_test.dart` (8) — pasangan begin/end, simulasi crash,
  markResumed append-only, file korup fail-closed, rotasi, executor
  ok/gagal/rethrow, tool list+resume, kontrak spec.

## 2. Tool RAG hybrid (T1)

- **`rankToolSpecs`** (`agent_tools/src/tool_search.dart`): fusi RRF (k=60)
  antara peringkat leksikal (BM25-lite yang ada) dan peringkat kosinus
  embedding deskripsi tool. Cosine dilewati bila dimensi beda (skor 0).
- **Fail-closed**: embedder null, gagal, atau kosong → kembali ke leksikal
  murni; cache vektor (key `nama|hash deskripsi`, cap 2048) menghindari
  embed ulang.
- **Wiring**: `TikoRuntime` menerima `embedder` dari
  `factory.buildEmbedder(cfg)` (provider `memory.embed`, OllamaEmbedder);
  `ToolSearchTool(() => rt.registry.specs, embedder: rt.embedder)`.
- **Test**: `tool_search_hybrid_test.dart` (6) — embedder 3-dim deterministik,
  fail-closed throw/kosong/null, determinisme; test leksikal lama tetap pass.

## 3. Capability MCP: completions + logging (T3), sampling tools (T5)

- **`completion/complete`** (`agent_tools/src/mcp/agent_server.dart`): untuk
  `ref/tool` (kandidat dari nilai `enum` properties inputSchema tool) dan
  `ref/prompt` (dari `argumentsSchema`); prefix case-insensitive; cap 100 +
  `hasMore` + `total`; ref tak dikenal → error `-32602`. **`logging/setLevel`**
  menyimpan level (`debug`..`emergency`) dan terekspos via `agent.logLevel`.
- **Sampling client-side** (`sampling_tools.dart`, `stdio_client.dart`,
  `http_client.dart`, `http_server_handler.dart`): validasi
  `sampling/createMessage` sesuai SEP-1577 — `tools` wajib punya `name` +
  `inputSchema`, tanpa duplikat; `toolChoice` string `auto|none|required` atau
  `{type: 'tool', name ∈ tools}`; `toolChoice` tanpa `tools` invalid. Client
  stdio mendeklarasikan capability `sampling.tools` hanya bila callback
  `onSampling` disediakan; handler null → `-32601`; callback throw → `-32602`
  (fail-closed). Server HTTP (`EnhancedHttpMcpClient`) mem-validasi payload
  sampling sebelum forward.
- **Test**: `mcp_completion_sampling_test.dart` (5) + regresi 27 test MCP
  agent_server/http stateless/http protocol.

## 4. Harness eval MCP deterministik (M2)

- **`McpEvalHarness`** (`agent_tools/src/mcp/eval_harness.dart`):
  `evaluate(List<McpEvalCase>) → McpEvalSummary` — setiap kasus memanggil tool
  nyata via kontrak `McpToolServer` (stdio maupun Streamable HTTP,
  runner-agnostic) lalu diverifikasi **programatik** (bukan LLM-as-judge),
  pola MCPMark/MCP-Universe versi deterministik.
- **Ekspektasi**: path dot JSON (`structured.items.0.name`), akhiran `~`
  (contains pada string/elemen list), `output~` (contains teks mentah),
  `output` (sama persis, trim). JSON invalid → kasus gagal jujur, harness
  never-raises (start/close best-effort, exception tool → kasus gagal dengan
  detail `exception: <RuntimeType>`).
- **Korpus**: `loadCorpus(path)` / `parseCorpus(raw)` — format
  `[{id, tool, args, expect: {path: value}}]`.
- **Test**: `mcp_eval_harness_test.dart` (14) — verify path/contains/output,
  parse korpus + default aman, loadCorpus file nyata, end-to-end fake server
  (2 lulus 1 gagal → ringkasan benar), tool exception, start gagal, korpus
  file end-to-end.
- **Cara pakai**: buat korpus JSON seperti di atas, lalu jalankan
  `tiko eval mcp <corpus.json> [--server ID]` — CLI memakai klien MCP
  produksi yang sudah dimuat loader (oauth, fallback legacy, dan allowlist
  ditangani `McpToolLoader`; akses via `clientById`), menjalankan harness,
  dan mencetak `McpEvalSummary.toJson()` + id server. Exit 0 bila semua
  kasus lulus, 1 bila ada yang gagal (gerbang regresi). Programatik:
  konstruksi `McpEvalHarness(server: ...)` + `evaluate` tetap tersedia
  untuk test dan tooling Dart.

## 5. Status wiring

| Fitur | Lokasi wiring | Default |
|---|---|---|
| A1 TurnJournal | `tiko_runtime.dart` (executor chain + register `turn_journal`) | on (`agent.turn_journal != false`) |
| T1 hybrid search | `tiko_runtime.dart` (ToolSearchTool + embedder runtime) | auto (fail-closed ke leksikal) |
| T3 completions/logging | `agent_server.dart` capabilities + dispatch; `http_server.dart` `server/discover` | on |
| T5 sampling | `stdio_client.dart` (bila `onSampling` disediakan), `http_client.dart` (`supportsSampling`), validasi `http_server_handler.dart` | opt-in client, fail-closed |
| M2 eval harness | `agent_tools/src/mcp/eval_harness.dart` (export publik) | util, dipanggil eksplisit |
