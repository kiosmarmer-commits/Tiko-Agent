# 90 — Referensi Proyek Open Source & Jurnal Riset untuk Tiko-Agent (2026-12-15)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Riset eksternal atas permintaan: katalog proyek open source aktif (GitHub/GitLab)
yang **bisa diimplementasikan atau diintegrasikan** ke Tiko-Agent, plus jurnal
riset terbaru yang relevan dengan modul Tiko. Dokumen ini referensi, bukan
kontrak runtime — mengikuti pola docs/19, 20, 22, 24.

## 1. Metodologi & kriteria

- **Verifikasi aktivitas**: GitHub REST API per **2026-12-15** (`repos/{owner}/{repo}`):
  `pushed_at`, `archived`, `stargazers_count`, lisensi SPDX. Kriteria "aktif":
  push terakhir ≤ ±4 bulan (≥ Agustus 2026) dan tidak archived. Pengecualian
  ditandai eksplisit.
- Bintang dihitung saat snapshot 2026-12-15 dan hanya sinyal adopsi, bukan skor.
- Kriteria relevansi: proyek harus bisa (a) dijadikan parity/inspirasi algoritma
  untuk modul Tiko, (b) diintegrasikan via MCP/HTTP/CLI yang sudah ada
  (`mcp_connect`, `agent_providers`, `agent_gateway`, sandbox), atau (c) dipakai
  sebagai harness/eval eksternal.
- Ekosistem open source agent praktis terpusat di GitHub; proyek GitLab (mis.
  mirror repositori besar) tidak punya katalog agent yang setara — semua entri
  di bawah menunjuk repo GitHub kanonik.
- Yang sengaja **dikeluarkan**: AutoGen (archived Microsoft 20-11-2026, digantikan
  Microsoft Agent Framework), Daytona (archived 2026-07), Flowise (archived),
  BabyAGI (tidak dirawat) — dikutip di sini hanya agar tidak direkomendasikan.

## 2. Proyek open source aktif (87 terverifikasi)

### 2.1 Framework agent & harness (14)

| # | Proyek | Repo | ★ | Push | Lisensi | Relevansi implementasi di Tiko |
|---|---|---|---|---|---|---|
| 1 | Hermes Agent | NousResearch/hermes-agent | 272.846 | 2026-12-15 | (lihat repo) | Model dasar Tiko; parity tools/skills berlanjut (docs/12, gap analysis) |
| 2 | DeepSeek Harness | deepseek-ai/deepseek-harness | 295.528 | 2026-12-15 | (lihat repo) | Arsitektur "everything is a plugin" — pembanding plugin system Tiko |
| 3 | LangChain | langchain-ai/langchain | 150.824 | 2026-12-15 | MIT | Katalog integrasi & pola chain; inspirasi routing multi-provider |
| 4 | LangGraph | langchain-ai/langgraph | 46.355 | 2026-12-15 | MIT | State graph + human-in-the-loop durable state — parity `agent_team` DAG & approval broker |
| 5 | CrewAI | crewAIInc/crewAI | 61.912 | 2026-12-15 | MIT | Role-based multi-agent team — parity `AgentTeam`/blackboard |
| 6 | OpenAI Agents SDK | openai/openai-agents-python | 31.272 | 2026-12-15 | MIT | Pola handoff & guardrail ringan — parity plan-execute & tool gate |
| 7 | Pydantic AI | pydantic/pydantic-ai | 21.715 | 2026-12-15 | MIT | Validasi output terstruktur + OpenTelemetry — parity contract tool & observability |
| 8 | Mastra | mastra-ai/mastra | 30.205 | 2026-12-15 | ELv2 (NOASSERTION) | Framework TypeScript; pembanding workflow memory & eval |
| 9 | Haystack | deepset-ai/haystack | 27.242 | 2026-12-15 | Apache-2.0 | Pipeline RAG eksplisit — parity RAG/RRF `agent_memory` |
| 10 | AutoGPT | Significant-Gravitas/AutoGPT | 188.525 | 2026-12-15 | (NOASSERTION) | Platform agent multi-channel — pembanding gateway & scheduler |
| 11 | DeerFlow | bytedance/deer-flow | 86.492 | 2026-12-15 | MIT | Long-horizon SuperAgent (riset/kode/konten) — parity plan-execute + worktree |
| 12 | Nanobot | HKUDS/nanobot | 50.777 | 2026-12-15 | MIT | Personal agent ringan — parity footprint & onboarding |
| 13 | AstrBot | AstrBotDevs/AstrBot | 48.458 | 2026-12-15 | (NOASSERTION) | Multi-IM + plugin + MCP — parity channel gateway (Telegram/Discord/QQ) |
| 14 | LobsterAI | netease-youdao/LobsterAI | 6.737 | 2026-12-15 | MIT | Desktop agent local-first dengan scheduled tasks & MCP — parity Tiko desktop/Flutter |

### 2.2 Coding agent & skills (8)

| # | Proyek | Repo | ★ | Push | Lisensi | Relevansi |
|---|---|---|---|---|---|---|
| 15 | Codex CLI | openai/codex | 138.642 | 2026-12-15 | Apache-2.0 | Harness terminal — parity CLI `tiko` & sandbox exec (docs/37, 39, 40) |
| 16 | Goose | aaif-goose/goose | 57.712 | 2026-12-15 | Apache-2.0 | Agent ekstensibel dengan extension MCP — parity tool registry |
| 17 | OpenHands | OpenHands/OpenHands | 95.601 | 2026-12-15 | MIT | AI-driven development — parity loop budget + sandbox + eval SWE |
| 18 | SWE-agent | SWE-agent/SWE-agent | 20.984 | 2026-12-14 | MIT | Issue→fix pipeline — parity benchmark SWE-bench subset |
| 19 | Aider | Aider-AI/aider | 50.479 | 2026-05-22 (semi-aktif) | Apache-2.0 | Pair-programming terminal — parity edit-format & repo-map |
| 20 | Open Interpreter | openinterpreter/openinterpreter | 69.077 | 2026-12-14 | Apache-2.0 | Eksekusi kode lokal — parity shell terjaga & sandbox |
| 21 | Gemini CLI | google-gemini/gemini-cli | 109.998 | 2026-12-15 | Apache-2.0 | Agent terminal open-source besar — parity CLI UX & MCP client |
| 22 | Anthropic Skills | anthropics/skills | 208.353 | 2026-12-04 | (lihat repo) | Katalog Agent Skills `SKILL.md` — sumber skill siap-import ke `tiko skills import` |

### 2.3 Memori & knowledge graph (7)

| # | Proyek | Repo | ★ | Push | Lisensi | Relevansi |
|---|---|---|---|---|---|---|
| 23 | Mem0 | mem0ai/mem0 | 70.529 | 2026-12-11 | Apache-2.0 | Memory layer; konsolidasi gaya Mem0 sudah disebut docs/63 §4 sebagai provider cloud `agent_memory` |
| 24 | Letta (MemGPT) | letta-ai/letta | 25.743 | 2026-10-18 | Apache-2.0 | Memory hierarchy self-managed — parity memory layer episodic/semantic/procedural |
| 25 | Graphiti (Zep) | getzep/graphiti | 33.573 | 2026-12-15 | Apache-2.0 | Knowledge graph temporal — parity EntityGraph multi-hop `memory_multihop` (docs/79) |
| 26 | Cognee | topoteretes/cognee | 34.012 | 2026-12-15 | Apache-2.0 | Memory SDK graph+vector — pembanding hybrid retrieval Tiko |
| 27 | TencentDB Agent Memory | TencentCloud/TencentDB-Agent-Memory | 31.508 | 2026-12-15 | (NOASSERTION) | Team-level memory hub (Chat Memory/Skill/LLM-Wiki/Code-Graph) — parity skill hub & team ledger |
| 28 | GraphRAG | microsoft/graphrag | 37.082 | 2026-12-14 | MIT | Graph RAG modular — parity GraphRAG-lite (docs/18) |
| 29 | claude-mem | thedotmack/claude-mem | 123.006 | 2026-12-15 | (lihat repo) | Persistent context lintas sesi — parity session store & layered memory |

### 2.4 RAG, dokumen & vector database (10)

| # | Proyek | Repo | ★ | Push | Lisensi | Relevansi |
|---|---|---|---|---|---|---|
| 30 | LlamaIndex | run-llama/llama_index | 53.270 | 2026-12-14 | MIT | Dokumen→agent workflows — parity doc_extract & RAG golden Q&A |
| 31 | RAGFlow | infiniflow/ragflow | 95.563 | 2026-12-15 | Apache-2.0 | RAG engine layout-aware + grounded citation — parity citation context |
| 32 | LLMware | llmware-ai/llmware | 14.819 | 2026-10-01 | Apache-2.0 | RAG enterprise dengan small model — parity model kecil lokal |
| 33 | txtai | neuml/txtai | 13.845 | 2026-12-14 | Apache-2.0 | Semantic search + LLM orchestration — pembanding vector index Tiko |
| 34 | Docling | docling-project/docling | 72.013 | 2026-12-15 | MIT | PDF/DOCX→struktur — parity `doc_extract` (PDF/DOCX/XLSX) |
| 35 | Marker | datalab-to/marker | 41.267 | 2026-12-15 | Apache-2.0 | PDF→Markdown akurat — parity doc_extract & vault Simpul |
| 36 | Qdrant | qdrant/qdrant | 36.050 | 2026-12-15 | Apache-2.0 | Vector DB — integrasi memory provider eksternal (embed aktif) |
| 37 | Chroma | chroma-core/chroma | 29.883 | 2026-12-11 | Apache-2.0 | Embedded vector store — alternatif lokal `agent_memory` |
| 38 | LanceDB | lancedb/lancedb | 12.089 | 2026-12-15 | Apache-2.0 | Retrieval embedded multimodal — opsi vector index file-based |
| 39 | Firecrawl | firecrawl/firecrawl | 220.674 | 2026-12-15 | AGPL-3.0 | Web→knowledge untuk agent — parity search/fetch (waspadai AGPL) |

### 2.5 Browser & computer use (4)

| # | Proyek | Repo | ★ | Push | Lisensi | Relevansi |
|---|---|---|---|---|---|---|
| 40 | Browser Use | browser-use/browser-use | 123.585 | 2026-12-14 | MIT | Sudah disebut sebagai backend remote browser Tiko (README §tools) |
| 41 | Playwright MCP | microsoft/playwright-mcp | 41.078 | 2026-12-14 | Apache-2.0 | MCP server browser — langsung dipakai via `mcp_connect` |
| 42 | Stagehand | browserbase/stagehand | 26.334 | 2026-12-15 | MIT | SDK browser deterministic+AI — parity fallback CDP lokal |
| 43 | Skyvern | Skyvern-AI/skyvern | 23.691 | 2026-12-15 | AGPL-3.0 | Automasi workflow browser — pembanding (waspadai AGPL) |

### 2.6 Sandbox / eksekusi terisolasi (1)

| # | Proyek | Repo | ★ | Push | Lisensi | Relevansi |
|---|---|---|---|---|---|---|
| 44 | E2B | e2b-dev/E2B | 15.252 | 2026-12-14 | Apache-2.0 | Sandbox kode cloud untuk agent — parity sandbox fail-closed (opsi backend remote) |

### 2.7 Ekosistem MCP (11)

| # | Proyek | Repo | ★ | Push | Lisensi | Relevansi |
|---|---|---|---|---|---|---|
| 45 | MCP Reference Servers | modelcontextprotocol/servers | 92.912 | 2026-12-13 | (NOASSERTION) | Server referensi resmi — sumber parity `tools/list` & kontrak MCP (docs/29, 36) |
| 46 | FastMCP | PrefectHQ/fastmcp | 28.998 | 2026-12-15 | Apache-2.0 | Framework MCP Python — pembanding `tiko mcp` stdio/HTTP |
| 47 | mcp-use | mcp-use/mcp-use | 11.077 | 2026-12-15 | MIT | Fullstack MCP framework + MCP Apps — parity server MCP HTTP Tiko |
| 48 | Composio | ComposioHQ/composio | 31.606 | 2026-12-15 | MIT | 1000+ toolkit + tool search + auth — parity credential binding & tool hub |
| 49 | awesome-mcp-servers | punkpeye/awesome-mcp-servers | 99.209 | 2026-12-14 | MIT | Katalog MCP server — kanal supply tool siap-konek |
| 50 | ha-mcp | homeassistant-ai/ha-mcp | 8.448 | 2026-12-15 | MIT | MCP Home Assistant — parity jalur smart-home (provider HA) |
| 51 | Firecrawl MCP | firecrawl/firecrawl-mcp-server | 8.068 | 2026-12-15 | (NOASSERTION) | MCP scrape/crawl — parity search/fetch |
| 52 | MobileBuild MCP | getsentry/MobileBuildMCP | 6.653 | 2026-12-12 | MIT | Build iOS/macOS via MCP — tool build mobile (relevan app Flutter Tiko) |
| 53 | Zotero MCP | 54yyyu/zotero-mcp | 6.444 | 2026-12-12 | MIT | Perpustakaan riset via MCP — parity vault Simpul untuk riset paper |
| 54 | Semble | MinishLab/semble | 6.569 | 2026-12-15 | (lihat repo) | Code search hemat token untuk agent — parity grep/search tool |
| 55 | Xerj | xerj-org/xerj | 27.331 | 2026-12-15 | Apache-2.0 | Search engine + MCP satu binary Rust — parity hybrid retrieval |

### 2.8 Gateway & routing LLM (3)

| # | Proyek | Repo | ★ | Push | Lisensi | Relevansi |
|---|---|---|---|---|---|---|
| 56 | LiteLLM | BerriAI/litellm | 65.080 | 2026-12-15 | (NOASSERTION) | AI gateway 100+ provider — parity routing/health/circuit breaker `agent_providers` (docs/67) |
| 57 | Bifrost | maximhq/bifrost | 10.455 | 2026-12-15 | Apache-2.0 | Gateway LLM+MCP high-performance — pembanding cascade router |
| 58 | Tyk | TykTechnologies/tyk | 10.910 | 2026-12-14 | (NOASSERTION) | API/AI gateway dengan MCP — parity egress allowlist & RBAC API keys |

### 2.9 Voice & inferensi lokal (8)

| # | Proyek | Repo | ★ | Push | Lisensi | Relevansi |
|---|---|---|---|---|---|---|
| 59 | Pipecat | pipecat-ai/pipecat | 17.825 | 2026-12-15 | BSD-2 | Framework voice agent — parity voice reply + TTS/STT pipeline (docs/71, 86, 89) |
| 60 | LiveKit Agents | livekit/agents | 15.602 | 2026-12-15 | Apache-2.0 | Voice agent realtime — opsi STT/TTS backend |
| 61 | LiveKit | livekit/livekit | 22.703 | 2026-12-15 | Apache-2.0 | Stack realtime WebRTC — kanal voice gateway |
| 62 | faster-whisper | SYSTRAN/faster-whisper | 27.539 | 2026-11-25 | MIT | STT lokal — parity STT daemon (docs/71) |
| 63 | llama.cpp | ggml-org/llama.cpp | 139.282 | 2026-12-15 | MIT | Inferensi lokal C/C++ — provider lokal `agent_providers` + `mlx_convert` |
| 64 | Ollama | ollama/ollama | 190.265 | 2026-12-15 | MIT | Runtime model lokal — provider lokal out-of-the-box |
| 65 | vLLM | vllm-project/vllm | 98.887 | 2026-12-15 | Apache-2.0 | Serving throughput tinggi — opsi self-host |
| 66 | SGLang | sgl-project/sglang | 39.875 | 2026-12-15 | Apache-2.0 | Serving LLM performa — opsi self-host |

### 2.10 Keamanan & red team (4)

| # | Proyek | Repo | ★ | Push | Lisensi | Relevansi |
|---|---|---|---|---|---|---|
| 67 | Guardrails AI | guardrails-ai/guardrails | 7.693 | 2026-12-15 | Apache-2.0 | Guardrail output terstruktur — parity cascade.guardrails & PromptGuard |
| 68 | NeMo Guardrails | NVIDIA-NeMo/Guardrails | 7.702 | 2026-12-15 | (NOASSERTION) | Programmatic guardrails Colang — parity prompt/content guard |
| 69 | PurpleLlama | meta-llama/PurpleLlama | 4.522 | 2026-12-08 | (komponen beragam) | Toolset keamanan LLM (LlamaFirewall/PromptGuard) — parity security eval |
| 70 | Promptfoo | promptfoo/promptfoo | 28.454 | 2026-12-15 | MIT | Red teaming + regresi agent — parity `tiko eval suite --security` (docs/65) |

### 2.11 Evaluasi (3)

| # | Proyek | Repo | ★ | Push | Lisensi | Relevansi |
|---|---|---|---|---|---|---|
| 71 | DeepEval | confident-ai/deepeval | 20.262 | 2026-12-15 | Apache-2.0 | Eval pytest-style untuk agent/RAG — parity harness eval |
| 72 | Inspect AI | UKGovernmentBEIS/inspect_ai | 3.541 | 2026-12-15 | MIT | Framework eval riset (sandbox, multi-turn) — parity eval suite |
| 73 | Ragas | vibrantlabsai/ragas | 16.618 | 2026-11-14 | Apache-2.0 | Metrik retrieval & groundedness — parity RAG benchmark |

### 2.12 Observability (4)

| # | Proyek | Repo | ★ | Push | Lisensi | Relevansi |
|---|---|---|---|---|---|---|
| 74 | Langfuse | langfuse/langfuse | 38.648 | 2026-12-15 | (NOASSERTION) | Observability + eval + gateway — parity telemetry/insights |
| 75 | Phoenix (Arize) | Arize-ai/phoenix | 12.674 | 2026-12-15 | (NOASSERTION) | Tracing & eval OpenTelemetry — parity observability lessons (docs/78) |
| 76 | Helicone | Helicone/helicone | 6.317 | 2026-12-14 | Apache-2.0 | Observability + cache — parity cache accounting (docs/64, 68) |
| 77 | OpenLLMetry | traceloop/openllmetry | 7.580 | 2026-12-15 | Apache-2.0 | OTel GenAI semconv — parity telemetry schema |

### 2.13 Workflow automation (5)

| # | Proyek | Repo | ★ | Push | Lisensi | Relevansi |
|---|---|---|---|---|---|---|
| 78 | n8n | n8n-io/n8n | 214.246 | 2026-12-15 | (fair-code) | Workflow automation + AI nodes — parity scheduler & webhook gateway |
| 79 | Activepieces | activepieces/activepieces | 26.119 | 2026-12-15 | (NOASSERTION) | 400+ MCP + agentic workflow — parity channel/integrasi |
| 80 | Dify | langgenius/dify | 163.111 | 2026-12-15 | (NOASSERTION) | Platform agentic + RAG — pembanding fitur horizontal |
| 81 | Windmill | windmill-labs/windmill | 19.115 | 2026-12-15 | (NOASSERTION) | Workflow code-first — parity cron/job store |
| 82 | Temporal | temporalio/temporal | 25.087 | 2026-12-15 | MIT | Durable execution — parity durable tool runs (docs/35) |

### 2.14 UI chat & web data (5)

| # | Proyek | Repo | ★ | Push | Lisensi | Relevansi |
|---|---|---|---|---|---|---|
| 83 | Open WebUI | open-webui/open-webui | 161.147 | 2026-12-15 | (NOASSERTION) | UI chat self-host — parity web UI/GUI (docs/09, 10) |
| 84 | LobeHub | lobehub/lobehub | 86.706 | 2026-12-15 | (NOASSERTION) | Super-agents chat UI — parity chat UX (docs/11) |
| 85 | LibreChat | LibreChat-AI/LibreChat | 48.247 | 2026-12-15 | MIT | UI multi-provider — parity multi-provider chat |
| 86 | Crawl4AI | unclecode/crawl4ai | 89.031 | 2026-12-14 | Apache-2.0 | Crawler untuk agent — parity search/fetch berlapis |
| 87 | SearXNG | searxng/searxng | 40.556 | 2026-12-12 | AGPL-3.0 | Metasearch self-host — sudah didukung WebSearchTool (docs/00 §search) |

Catatan lisensi: proyek AGPL (Firecrawl, Skyvern, SearXNG) dan NOASSERTION
(Dify, LiteLLM, Open WebUI, dll.) perlu gerbang supply-chain
`scripts/verify_deps.py` sebelum dijadikan dependensi atau diikat lisensinya;
integrasi via MCP/HTTP/CLI tidak menulari lisensi.

## 3. Jurnal & paper riset terbaru (25; fokus 2026)

Semua tautan arXiv; tanggal = versi terbaru yang terlihat saat snapshot.

| # | Paper | arXiv | Waktu | Relevansi modul Tiko |
|---|---|---|---|---|
| 1 | From Question Answering to Task Completion: A Survey on Agent System and Harness Design | [2606.20683](https://arxiv.org/abs/2606.20683) | Jun 2026 | Peta desain harness — acuan parity `agent_loop` & toolplane (docs/72) |
| 2 | A Survey of Agentic Reasoning: Towards Recursively Self-Improving and Collective Agents | [2601.12538](https://arxiv.org/abs/2601.12538) | Jan 2026 | Self-learning/reflection + multi-agent — parity `agent_team`, docs/32–33 |
| 3 | From Storage to Experience: A Survey on the Evolution of LLM Agent Memory Mechanisms | [2605.06716](https://arxiv.org/abs/2605.06716) | Mei 2026 | Lanjutan audit memori docs/70 — arah layered memory & distilasi |
| 4 | A Survey for LLM Agent Trajectory Analysis: From Failure Attribution to Enhancement | [2612.05702](https://arxiv.org/abs/2612.05702) | Des 2026 | Evidence ledger & skill distill — atribusi kegagalan trajectory (docs/85) |
| 5 | The Landscape of Agentic Reinforcement Learning for LLMs: A Survey | [2509.02547](https://arxiv.org/abs/2509.02547) | v5 Jan 2026 | Autotune heuristics & routing berbasis reward (docs/59, 87) |
| 6 | Survey on Evaluation of LLM-based Agents | [2503.16416](https://arxiv.org/abs/2503.16416) | 2025 | Desain eval harness cost/safety — parity `tiko eval suite` |
| 7 | Less Context, Better Agents: Efficient Context Engineering for Long-Horizon Tool-Using LLM Agents | [2606.10209](https://arxiv.org/abs/2606.10209) | Jun 2026 | Token efficiency, respons tool verbose — parity docs/25 & token-prune per-tool (docs/52) |
| 8 | ContextPipe: Database-Inspired Context Assembly for Long-Horizon Agents | [2609.00749](https://arxiv.org/abs/2609.00749) | Sep 2026 | Assembly context terpusat — parity compactor + RRF retrieval |
| 9 | Beyond Compaction: Structured Context Eviction for Long-Horizon Agents (CWL) | [2606.11213](https://arxiv.org/abs/2606.11213) | Jun 2026 | Eviksi semantik bertahap — parity compactor `clear_at_least` |
| 10 | Self-Context: Graph-Based Context Self-Management for Long-Horizon Agents | [2612.01681](https://arxiv.org/abs/2612.01681) | Des 2026 | Manajemen context ber-graph — parity EntityGraph & memory graph |
| 11 | Beyond Skill Evolution: Self-Evolving Context Management Policies for Long-Horizon Agent Harnesses | [2609.34649](https://arxiv.org/abs/2609.34649) | Sep 2026 | Skill & evolusi harness dari trajectory — parity `tiko skills distill` |
| 12 | Verified Multi-Agent Orchestration (VMAO): Plan-Execute-Verify-Replan | [2603.11445](https://arxiv.org/abs/2603.11445) | Mar 2026 | Parity langsung `PlanExecuteOrchestrator` — verifikasi per langkah |
| 13 | AdaptOrch: Task-Adaptive Multi-Agent Orchestration in the Era of LLM Performance Convergence | [2602.16873](https://arxiv.org/abs/2602.16873) | Feb 2026 | Topologi orkestrasi adaptif — parity wave parallel & routing model |
| 14 | Graph-of-Agents: A Graph-based Framework for Multi-Agent LLM Collaboration | [2604.17148](https://arxiv.org/abs/2604.17148) | Apr 2026 | Seleksi agent ber-graph — parity task graph DAG `agent_team` |
| 15 | Toward Secure LLM Agents: Threat Surfaces, Attacks, Defenses, and Evaluation | [2606.10749](https://arxiv.org/abs/2606.10749) | Jun 2026 | Kerangka ancaman 3-plane — parity security eval docs/65, 76 |
| 16 | A Systematic Survey of Security Threats and Defenses in LLM-Based AI Agents: A Layered Attack Surface Framework | [2604.23338](https://arxiv.org/abs/2604.23338) | Apr 2026 | Attack surface berlapis (memori/tool/sesi) — parity prompt guard & approval |
| 17 | Universal Defenses for Tool-Integrated LLM Agents Against Adversarial Attacks | [2609.16098](https://arxiv.org/abs/2609.16098) | Sep 2026 | Pertahanan tool-plane — parity content guard + tool hooks (docs/26 §4) |
| 18 | Bounded Autonomy: A Trust-Anchored Defense Against Resource-Exhaustion Attacks on Tool-Augmented LLM Agents | [2611.30383](https://arxiv.org/abs/2611.30383) | Nov 2026 | Serangan amplifikasi token/budget — parity token slot cap (docs/51) & loop guard |
| 19 | Breaking the Protocol: Security Analysis of the MCP Specification | [2601.17549](https://arxiv.org/abs/2601.17549) | Jan 2026 | Analisis formal spesifikasi MCP — parity docs/36 (OAuth, CIMD, XAA) |
| 20 | COPEX: Benchmarking LLM Robustness to Adversarial Context Across MCP Layers | [2610.04378](https://arxiv.org/abs/2610.04378) | Okt 2026 | Adversarial context per-layer MCP — parity forged tool catalog (docs/56) |
| 21 | MCP Security Bench (MSB): Benchmarking Attacks Against MCP | [2510.15994](https://arxiv.org/abs/2510.15994) | Okt 2025 | Benchmark serangan MCP — kandidat section eval `tiko eval suite --security` |
| 22 | MCPSecBench: A Systematic Security Benchmark and Playground for MCP | [2508.13220](https://arxiv.org/abs/2508.13220) | v3 2026 | Katalog kelemahan MCP server — parity hardening MCP HTTP (docs/29) |
| 23 | A First Look at the Security Issues in the Model Context Protocol Ecosystem | [2510.16558](https://arxiv.org/abs/2510.16558) | Okt 2025 | Risiko lintas host/server/registry — parity allowlist & verify_deps |
| 24 | Agents That Know Too Much: A Data-Centric Survey of Privacy in LLM Agents | [2606.26627](https://arxiv.org/abs/2606.26627) | Jun 2026 | Privasi data agent — parity redaction & secret store |
| 25 | Mem0: Building Production-Ready AI Agents with Scalable Long-Term Memory | [2504.19413](https://arxiv.org/abs/2504.19413) | ECAI 2025 | Basis paper konsolidasi gaya Mem0 yang sudah disebut docs/63 §4 |

## 4. Prioritas implementasi yang disarankan (pemetaan ke gap terbuka)

Merujuk gap aktif di docs/63 §3–4 dan docs/89:

1. **LongMemEval angka (GAP-6)** — paper #6 (eval of agents) + proyek Inspect AI
   sebagai acuan harness; tetap dijalankan lewat `runLongMemEval` deterministik.
2. **Dataset distilasi pertama (GAP-7)** — paper #4 (trajectory analysis) + #11
   (self-evolving context policies); ekstensi `tiko skills distill`.
3. **Eval tool-plane via agent loop penuh** — paper #21/#22 (MSB, MCPSecBench)
   sebagai sumber kasus uji deterministik untuk `McpEvalHarness` (docs/35).
4. **Bounded autonomy / resource-exhaustion** — paper #18; validasi knob
   `agent.token_slot_cap` (docs/51) dan loop guard terhadap skenario amplifikasi.
5. **Context assembly terpusat** — paper #8/#9/#10; desain ulang compactor bila
   baseline token (docs/89 §5) menunjukkan pemborosan.
6. **Provider memori eksternal** — integrasi MCP/HTTP ke Mem0/Qdrant/Chroma
   (proyek #23/#36/#37) dengan fail-closed + SecretRef, mengikuti pola
   memory provider eksternal yang sudah ada di `agent_memory`.

## 5. Cara memverifikasi ulang

```sh
# Aktivitas & metadata repo (contoh):
gh api repos/mem0ai/mem0 --jq '{stars:.stargazers_count,pushed:.pushed_at,archived,license:.license.spdx_id}'
# Paper: buka tautan arXiv di tabel §3; cek versi terbaru di halaman abs.
```

Snapshot data: 2026-12-15 (GitHub REST API + hasil pencarian web/arXiv).
Angka bintang akan bergeser; yang tidak berubah adalah pemetaan relevansi.
