import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart' show ModelDiscovery;
import 'package:agent_tools/agent_tools.dart';
import 'package:path/path.dart' as p;
// hide LongMemEvalQuestion: tiko_runtime mengekspor kelas versi agent_memory
// (rag_benchmark F25) yang bentrok dengan versi agent_core yang dipakai
// `eval memory` (docs/88).
import 'package:tiko_runtime/tiko_runtime.dart' hide LongMemEvalQuestion;
import 'package:tiko_tui/tiko_tui.dart';
import 'package:tiko/batch_cli.dart';
import 'package:tiko/eval_memory_cli.dart';
import 'package:tiko/settings_menu.dart';
import 'package:tiko/setup_wizard.dart';
import 'package:tiko/credential_cli.dart';
import 'package:tiko/eval_mcp_cli.dart';
import 'package:tiko/eval_distill_cli.dart';
import 'package:tiko/eval_optimize_cli.dart';
import 'package:tiko/profile_cli.dart';
import 'package:tiko/tiko_cli.dart';
import 'package:tiko/self_update.dart';
import 'package:tiko/release_update.dart';
import 'package:tiko/training_cycle.dart';

const _usage = '''
tiko — Pasitiko local-first agent (control plane)

  tiko [opsi] <perintah>

Perintah utama:
  setup [--provider mock|ollama] [--workspace PATH] [--force] [--smoke]
  setup --interactive         wizard terpandu penuh (deteksi provider, test
                              koneksi + model live, rekomendasi keamanan,
                              workspace + dependency, recovery config)
  chat [prompt]              chat (mode auto: embedded)
  run <prompt>
  daemon start|stop|restart|status [--open-browser]
  ui                         cetak URL UI
  doctor [--probe] [--fix [--bin A,B | --preset core|all]]
  review [--base BRANCH] [--staged]
                             review diff git oleh agent (default uncommitted;
                             --staged hanya perubahan ter-staged; --base vs
                             branch lain) — keluaran + VERDICT approve|request_changes
  discover [--port N]         cari instance agentd di jaringan lokal via UDP
                              broadcast (responder aktif bila daemon
                              menjalankan api.discovery: true)
  update [--prefix DIR] [--no-restart] [--dry-run]
                             self-update: git pull --ff-only → pub get →
                             compile → install atomik → smoke → restart
                             daemon; ESTOP otomatis selama update
  mission scan [--max N]     papan misi otonom: scan sinyal gagal nyata →
                             proposal misi ke backlog Kanban (V3)
  mission list               daftar kartu misi di Kanban
  mission execute [--card ID]
                             klaim + kerjakan satu kartu misi backlog
                             sampai selesai (F17)
  mission autopilot [status|pause|resume]
                             status/kontrol loop otonom periodik (F19)
  mission retention [list|reset [--key K]]
                             lihat/reset kebijakan anti-churn (F20)
  route explain --task "..."
  status
  version
  help [topik]               bantuan per topik (setup, config, eval, mcp,
                             ...) — 'tiko help' daftar semua topik

Config:
  settings                   TUI pengaturan layar penuh (provider, model,
                             keamanan, port; search/preview/dirty-state) —
                             bisa juga `/settings` di chat
  context                    tampilkan project context file aktif
  code-index status|build|search "query"
                             indeks kode semantik persisten (BM25 + cosine
                             embedding; S22). Opsi search: --path P --limit N
                             (TIKO.md | AGENTS.md | CLAUDE.md | GEMINI.md)
  fix "<tugas>" --verify "<cmd>" [--iter 1-8]
  research "<pertanyaan>" [--concurrency N]
                             riset otomatis: plan → gather → sintesis →
                             review; laporan di data/research (Fase D)
  research runs | show <id>
                             daftar / baca laporan run riset
  research schedule "<pertanyaan>" --cron "0 8 * * *"
                             jadwalkan riset berkala — digest dikirim ke
                             channel; progres live di papan Kanban
                             loop coding/debugging otomatis: edit → verifikasi
                             objektif → umpan balik error (terbatas iterasi)
  team list|show <id>|delete <id>
                             kelola tim bot tersimpan (Fase C)
  team save <id> --name N [--desc D] --member '<json>'...
                             simpan tim; member JSON: {id, role?, prompt,
                             tools? [nama tool], tier?, max_turns?}
  team run "<tujuan>" [--team ID] [--verify "<cmd>"] [--concurrency N]
                             orkestra tim: plan → DAG paralel → sintesis →
                             review → gate verifikasi objektif (Fase B)
  config show|validate
  config get <path>
  config set <path> <value>
  config diff [--revision N]
  config history
  config rollback <revision>
  config agent list           snapshot whitelist config algoritma agent
                              (fase 56; --json untuk output mentah)
  config agent set <path> <value>
                              set path whitelist (mis. agent.deliberation
                              true); validasi tipe+rentang, revisi atomik
  --use-preset NAMA          pilih preset config (section presets:) — overlay
                             default_chat + security_profile (C7, ala Codex
                             profile); dipakai bersama perintah lain

Profile (multi-home, docs/30):
  profile list [--json]      daftar profil + penanda aktif
  profile show [NAME]        detail profil (default: profil aktif)
  profile create NAME [--home PATH] [--description TEKS]
                             buat profil + home terisolasi (config/data
                             sendiri; bootstrap provider mock)
  profile use NAME           tandai profil aktif untuk perintah baru
  profile delete NAME [--purge] [--yes]
                             unregister (default); --purge hapus home
                             (wajib konfirmasi/--yes)

Credentials (pool kredensial, docs/31):
  credential list [--json]   daftar kredensial (key selalu dimasked)
  credential show <ID|PROVIDER>
                             detail satu entri / semua entri provider
  credential rotate <ID>     catat rotasi manual (usia TTL disetel ulang)
  credential revoke <ID> [--yes]
                             cabut kredensial dari pool

Safety:
  approvals [--all]          daftar approval daemon aktif
  approve <id>               setujui melalui API daemon
  deny <id>                  tolak melalui API daemon
  plans [--session K]        daftar rencana plan gate (menunggu & riwayat)
  plans approve <id> [--reason T]
                             setujui rencana melalui API daemon
  plans reject <id> [--reason T]
                             tolak rencana melalui API daemon

Surface (A2UI, Fase E):
  surface list [--session K] daftar surface tersimpan (default: semua sesi)
  surface show <id>          detail surface: komponen + data model
  surface delete <id>        hapus surface
  surface catalogs           katalog komponen yang di-whitelist

Direct (tanpa LLM):
  calc <ekspresi>
  datetime
  tools list
  token-baseline [--top N]  estimasi token payload tools/list (R1)
  cascade "<prompt>" [--json]  router cascade sadar-biaya (GAP-2, default off)

Skills:
  skills list|scan|evaluate|approve|rollback|feedback
  skills distill <package.json> [--profile name]
  skills hub catalog [query]  katalog kureasi offline (tanpa server)
  offline status|enqueue|drain

Session:
  session list
  session delete <id>
  feedback <session-id> --up|--down
                             LEARN-01: feedback 👍/👎 turn terakhir sesi
                             (skill metrics durabel + ledger self-evolution)

Migration:
  migrate <claude-code|chatgpt|json> <path> [--owner KEY]

IDE / API:
  acp                        sajikan agent via ACP (JSON-RPC 2.0 stdio)
  mcp                        sajikan agent via MCP server (stdio) — untuk AI
                             agent lain (Claude Desktop, Hermes, dll.)
  a2a                        sajikan agent via A2A v1.0 (HTTP + agent card) —
                             delegasi task antar-agen

Evaluation:
  eval <cases.json> [--label L]   jalankan suite evaluasi, laporan JSON
  eval mcp <corpus.json> [--server ID]
                             M2: korpus eval MCP terprogram di atas klien
                             produksi (verifikasi path JSON; exit 1 saat gagal)
  eval memory --questions q.jsonl [--topk N] [--seed-facts f.jsonl]
                             GAP-6: subset LongMemEval-style atas memori
                             runtime + provider aktif (laporan JSON di
                             eval/); --seed-facts menanam fakta diketahui
                             (JSONL {text,kind,importance}) agar eval
                             mandiri dan dapat direproduksi (docs/95)
  eval distill (--trajectory t.jsonl | --dir folder) --out d.jsonl
               [--min-pairs N] [--val-ratio R --val-out v.jsonl]
               | --validate d.jsonl
                             GAP-7: dataset distilasi dari trajectory
                             (filter gagal/kosong, dedup, clip, JSONL);
                             --dir membaca semua *.jsonl terurut (format
                             TrajectoryLogger/exportForTraining);
                             --min-pairs = gerbang fail-closed (exit 3
                             bila pasangan < N, tanpa file keluaran);
                             --val-ratio/--val-out = split train/val
                             deterministik (hash FNV-1a); --validate =
                             cek skema + statistik dataset (exit 1 bila
                             ada baris invalid)
  eval replay --dir data/trajectories [--overlay o.jsonl]
               [--baseline report.json] [--out report.json]
               [--require-tools]
                             gerbang regresi: putar ulang trajektori batch
                             sebagai kasus eval; bandingkan skor dengan
                             baseline bila ada (exit 1 saat regresi)
  eval harvest --dir data/trajectories --out golden.jsonl
               [--limit N] [--require-tools] [--failures]
                             S19-D: panen golden eval dari trajektori sukses
                             (dedupe prompt, anti-timpa file output);
                             --failures: panen eval regresi dari sesi gagal
  eval swebench --dataset sweb.jsonl [--limit N] [--repo name]
               [--baseline report.json] [--out report.json]
                             S20-B: putar dataset SWE-bench JSONL sebagai
                             gate eval (skip baris korup/kosong)
  eval suite [--swebench s.jsonl] [--apibank a.jsonl] [--rag f.json]
               [--gaia g.jsonl] [--gaia-limit N] [--tau2 t.jsonl]
               [--swebench-limit N] [--swebench-repo name] [--rag-k K]
               [--tau2-max-turns N] [--security] [--bounded]
               [--builtin-tool-corpus] [--label L] [--out report.json]
               [--markdown report.md] [--baseline report.json]
               [--submission-out sub.json --model M]
                             aggregator benchmark gabungan: SWE-bench subset
                             + tool-use (API-Bank) + RAG golden Q&A + GAIA
                             style exact-match + tau2 style tool-policy dalam
                             satu laporan JSON/Markdown (minimal satu
                             dataset; error per-section fail-soft);
                             --baseline = gerbang regresi pasca-training;
                             kasus tau2 dengan user_instructions memakai
                             user simulator LLM (bukan skrip);
                             --submission-out = paket submission leaderboard
                             gaya HAL (self-reported, bawa --model)
  eval memory --fixture f.json [--floor P] [--out report.json]
                             LongMemEval-style: akurasi memori jangka
                             panjang per tipe (abstention, single/multi/
                             temporal-update) atas indeks bi-temporal;
                             --floor = exit 1 bila akurasi < P%
                             (bandingkan metrik vs laporan suite sebelumnya,
                             exit 1 saat regresi/section hilang)
  eval codebench --dataset c.jsonl [--limit N] [--cutoff YYYY-MM-DD]
               [--scenario all|generation|self_repair|execution|test_prediction]
               [--repair-rounds N] [--out report.json]
                             T1: harness LiveCodeBench-style — evaluasi
                             coding berbasis eksekusi nyata (bukan
                             pencocokan string); gerbang kontaminasi
                             release_date >= cutoff; 4 skenario
                             generation/self_repair/execution/test_prediction
  eval prompt-optimize --cases c.jsonl [--max-demos N] [--threshold F]
               [--instruction S] [--scorer contains|exact] [--out report.json]
                             DSPy-style bootstrap few-shot (docs/103): baseline
                             zero-shot → demo few-shot dari kasus yang lolos
                             threshold → prompt terkompilasi → skor ulang;
                             scorer contains (default) atau exact
  eval roleplay --task T [--max-turns N] [--a-name N --a-prompt P]
               [--b-name N --b-prompt P] [--out transcript.json]
                             CAMEL-style role-play dua persona (docs/103):
                             task-setting & task-executing berdialog
                             bergantian sampai stop phrase TASK DONE

Orkestrasi (P1.2, docs/23 §4 item 8):
  plan "<goal>" [--max-steps N] [--resume]
                             rencanakan & jalankan goal via
                             PlanExecuteOrchestrator (eksperimental): LLM
                             menyusun langkah, tiap langkah dijalankan
                             berurutan di sesinya sendiri; --resume
                             melanjutkan plan tersimpan (state
                             data/plan_state.json) tanpa plan ulang
  bench [--dataset d.json] [--llm]
                             jalankan dataset tool-call benchmark (built-in
                             15 kasus bila tanpa --dataset); caller
                             heuristik default, --llm memakai provider
                             default

Batch:
  batch run --tasks tasks.jsonl [--concurrency N] [--label L]
                             jalankan task JSONL paralel, tiap turn dicatat
                             ke trajektori (data/trajectories)
  batch export --out out.jsonl [--sharegpt] [--no-redact]
               [--exclude-session ID]
                             ekspor trajektori untuk eval/training (redaksi
                             secret aktif secara default)

AI governance (docs/126 — draft, tanpa klaim compliance):
  governance init                 inisialisasi risk register, inventory,
                                  incident ledger, dan evaluation ledger
  governance status               snapshot policy, risiko, sistem, insiden,
                                  dan monitoring (read-only)
  governance risks                daftar risk register
  governance inventory            daftar system inventory + model cards
  governance incidents            daftar incident ledger
  governance import <file.json>   upsert risks/systems dari JSON; tanpa hapus
  governance incident create --type T --severity low|medium|high|critical
               --summary TEKS [--actor AKTOR] [--no-estop]
                             catat insiden; ESTOP engaged secara default
  governance incident resolve ID --resolution TEKS [--actor AKTOR]
                             selesaikan insiden; ESTOP tidak dilepas otomatis
  governance evaluation record --suite NAMA --status pass|fail
               [--score N] [--baseline-score N] [--actor AKTOR] [--notes TEKS]
                             simpan metadata evaluasi untuk monitoring

Training data (docs/20 §6 — default off, fail-closed):
  training consent grant|revoke <chat|memory|files> [--actor AKTOR]
                             izin pemakaian data utk training AI lokal
                             (tercatat di audit log, bisa ditarik)
  training consent status     lihat status izin + audit terakhir
  training build --out d.jsonl [--format messages|sharegpt|dpo|text]
               [--min-quality N] [--include-failures]
               [--exclude-session ID] [--feedback-ledger PATH]
               [--include-memory] [--file PATH] [--file-chunk N]
               [--sensitive] [--judge]
                             bangun dataset training: trayektori (redaksi
                             secret, skor kualitas deterministik, dedupe
                             sha256, manifest + hash) + pasangan DPO dari
                             feedback 👍/👎 (ledger self-evolution, format
                             dpo) + fakta memori & file user sebagai baris
                             teks (format text; butuh consent "memory"/
                             "files") — butuh training_data.enabled=true
                             DAN consent "chat"; --sensitive menandai
                             dataset berisi data pribadi (training sebaiknya
                             dengan DP, docs/21 §6.3); --judge menilai pasangan
                             DPO dengan LLM provider default (off default,
                             fail-open, maks 200 pasangan, docs/21 §2.5)
  training validate --dataset d.jsonl [--format F] [--manifest m.json]
                             validasi dataset utk trainer eksternal (dogfood
                             T2): skema per format + manifest sha256/counts
                             — exit 1 saat tidak valid
  training induce-workflows --out c.jsonl [--min-occurrences N]
                             [--max-candidates N] [--emit-skill-md DIR]
                             induksi workflow (urutan tool berulang) dari
                             trayektori sukses — hanya kandidat review,
                             tidak pernah auto-registered — butuh
                             training_data.enabled=true + consent "chat"
  training unlearn --scope <chat|memory|files> --dataset d.jsonl
               [--actor AKTOR]
                             tarik consent + hapus dataset terkait
                             (jejak previous_sha256 di training_unlearn.log)

Opsi: --config PATH  --json  --no-safe  --fix  --mode auto|embedded
''';

/// Pemetaan topik bantuan -> nama section di [_usage]. Nama section dicocokkan
/// dengan awalan sehingga header panjang (mis. Training data) tetap cocok.
const _helpTopics = <String, List<String>>{
  'setup': ['Perintah utama'],
  'chat': ['Perintah utama'],
  'run': ['Perintah utama'],
  'daemon': ['Perintah utama'],
  'ui': ['Perintah utama'],
  'doctor': ['Perintah utama'],
  'update': ['Perintah utama'],
  'mission': ['Perintah utama'],
  'route': ['Perintah utama'],
  'status': ['Perintah utama'],
  'profile': ['Profile'],
  'credential': ['Profile'],
  'config': ['Config'],
  'settings': ['Config'],
  'context': ['Config'],
  'code-index': ['Config'],
  'fix': ['Config'],
  'research': ['Config'],
  'team': ['Config'],
  'safety': ['Safety'],
  'approvals': ['Safety'],
  'approve': ['Safety'],
  'deny': ['Safety'],
  'plans': ['Safety'],
  'surface': ['Surface (A2UI, Fase E)'],
  'a2ui': ['Surface (A2UI, Fase E)'],
  'calc': ['Direct (tanpa LLM)'],
  'datetime': ['Direct (tanpa LLM)'],
  'tools': ['Direct (tanpa LLM)'],
  'token-baseline': ['Direct (tanpa LLM)'],
  'cascade': ['Perintah utama'],
  'skills': ['Skills'],
  'offline': ['Skills'],
  'session': ['Session'],
  'sessions': ['Session'],
  'feedback': ['Session'],
  'migrate': ['Migration'],
  'migration': ['Migration'],
  'acp': ['IDE / API'],
  'mcp': ['IDE / API'],
  'a2a': ['IDE / API'],
  'ide': ['IDE / API'],
  'api': ['IDE / API'],
  'eval': ['Evaluation'],
  'benchmark': ['Evaluation'],
  'swebench': ['Evaluation'],
  'gaia': ['Evaluation'],
  'tau2': ['Evaluation'],
  'batch': ['Batch'],
  'training': ['Training data'],
  'governance': ['AI governance'],
};

/// Pecah [_usage] menjadi pasangan (nama section, isi section). Header section
/// adalah baris tak ber-indent yang diakhiri ':' (isi selalu ber-indent dua
/// spasi), jadi entri seperti "Opsi: --config PATH" tidak ikut tertangkap.
List<MapEntry<String, String>> _usageSections() {
  final headerRe = RegExp(r'^([^ ].*?):\s*$');
  final sections = <MapEntry<String, String>>[];
  String? current;
  final body = StringBuffer();
  for (final line in _usage.split('\n')) {
    final m = headerRe.firstMatch(line);
    if (m != null) {
      if (current != null) sections.add(MapEntry(current, body.toString()));
      current = m.group(1)!;
      body.clear();
    } else if (current != null) {
      body.writeln(line);
    }
  }
  if (current != null) sections.add(MapEntry(current, body.toString()));
  return sections;
}

void _printHelpTopics() {
  stdout.writeln('Topik bantuan tersedia (tiko help <topik>):');
  final bySection = <String, List<String>>{};
  _helpTopics.forEach((topic, secs) {
    for (final s in secs) {
      bySection.putIfAbsent(s, () => []).add(topic);
    }
  });
  bySection.forEach((section, topics) {
    stdout.writeln('  ${section.padRight(14)} ${topics.join(', ')}');
  });
  stdout.writeln("");
  stdout.writeln("Jalankan 'tiko' tanpa argumen untuk usage lengkap.");
}

void _printHelpTopic(String? topic) {
  if (topic == null) {
    _printHelpTopics();
    return;
  }
  final wanted = _helpTopics[topic];
  if (wanted == null) {
    stderr.writeln('Topik bantuan tidak dikenal: $topic');
    _printHelpTopics();
    exitCode = 2;
    return;
  }
  final sections = _usageSections();
  for (final name in wanted) {
    final matches =
        sections.where((s) => s.key == name || s.key.startsWith(name));
    if (matches.isEmpty) {
      stderr.writeln('Section "$name" tidak ditemukan di usage (bug bantuan).');
      exitCode = 2;
      return;
    }
    for (final s in matches) {
      stdout.writeln('${s.key}:');
      stdout.write(s.value);
    }
  }
}

String? _siblingAgentdBinary() {
  final candidate =
      p.join(p.dirname(Platform.resolvedExecutable), 'agentd');
  return File(candidate).existsSync() ? candidate : null;
}

Future<void> main(List<String> argv) async {
  final parsed = parseTikoArgs(argv);
  var configPath = parsed.configPath;
  final jsonOut = parsed.jsonOut;
  final safe = parsed.safe;
  final probe = parsed.probe;
  final fix = parsed.fix;
  final mode = parsed.mode;
  if (parsed.help) {
    stdout.write(_usage);
    return;
  }
  final rest = parsed.rest;
  if (rest.isEmpty) {
    // UIUX-NEWUSER: `tiko` tanpa argumen bukan lagi error bagi pengguna
    // baru — tanpa config + TTY membuka wizard setup interaktif; dengan
    // config + TTY menampilkan usage plus tips; non-TTY tetap perilaku
    // lama (usage + exit 2) agar pipeline tidak berubah.
    final decision = bareInvocationDecision(
      configExists: File(configPath).existsSync(),
      tty: stdin.hasTerminal,
    );
    switch (decision.action) {
      case BareInvocationAction.runSetup:
        stdout.writeln(
          'Konfigurasi tidak ditemukan di ${p.absolute(configPath)}.',
        );
        stdout.writeln('Menjalankan setup interaktif... (Ctrl+C untuk batal)');
        await _setup(configPath, const ['--interactive']);
        return;
      case BareInvocationAction.showUsageWithTips:
        stdout.write(_usage);
        stdout
          ..writeln()
          ..writeln(
            'Tips: `tiko settings` mengubah konfigurasi, '
            '`tiko help` daftar topik bantuan, '
            '`tiko setup --interactive` wizard ulang.',
          );
        return;
      case BareInvocationAction.legacyUsage:
        stdout.write(_usage);
        exitCode = decision.exitCode;
        return;
    }
  }

  final cmd = rest.first;
  final args = rest.skip(1).toList();

  if (cmd == 'help') {
    _printHelpTopic(args.isEmpty ? null : args.first.trim().toLowerCase());
    return;
  }

  if (cmd == 'version') {
    stdout.writeln('tiko $tikoVersion');
    return;
  }

  // M2 (docs/30): manajemen profil tidak butuh runtime/config aktif.
  if (cmd == 'profile') {
    exitCode = await runProfileCommand(args: args, jsonOut: jsonOut);
    return;
  }

  // R1 (docs/31): manajemen kredensial pool juga tanpa runtime penuh;
  // storage mengikuti home profil (`--profile`) atau TIKO_HOME.
  if (cmd == 'credential') {
    exitCode = await runCredentialCommand(
      args: args,
      jsonOut: jsonOut,
      profile: parsed.profile,
    );
    return;
  }

  // M2 (docs/30): `--profile NAME` -> jalankan dalam home profil terdaftar
  // (config/data/secret terisolasi). Profil menimpa TIKO_HOME/TIKO_CONFIG.
  if (parsed.profile != null) {
    try {
      final resolved = await resolveRunProfile(flagProfile: parsed.profile!);
      configPath = resolved.configPath;
      if (resolved.envConflict ||
          parsed.configPath != 'config/agent.yaml') {
        stderr.writeln('Peringatan: --profile "${parsed.profile}" menimpa '
            'TIKO_CONFIG/--config eksplisit (profil menang).');
      }
    } on ProfileStoreException catch (error) {
      stderr.writeln('$error');
      exitCode = 2;
      return;
    }
  }

  void emit(Object data, String text) {
    stdout.writeln(jsonOut ? jsonEncode(data) : text);
  }

  // setup before full runtime if creating config
  if (cmd == 'setup') {
    await _setup(configPath, args);
    return;
  }

  // Approval commands must talk to the owning daemon. Constructing a second
  // runtime here would create a separate in-memory waiter and cannot safely
  // settle an approval held by the daemon process.
  if (cmd == 'approve' || cmd == 'deny' || cmd == 'approvals') {
    await _handleRemoteApprovals(configPath, cmd, args, jsonOut: jsonOut);
    return;
  }

  // Plan gate (P2, docs/26 §P2): daftar + keputusan rencana lewat daemon.
  if (cmd == 'plans') {
    await _handleRemotePlans(configPath, args, jsonOut: jsonOut);
    return;
  }

  // Surface A2UI juga milik daemon (state per sesi + snapshot disk) —
  // runtime kedua lokal tidak punya state yang sama.
  if (cmd == 'surface') {
    await _handleRemoteSurfaces(
      configPath,
      args.isEmpty ? 'list' : args.first,
      args.isEmpty ? const [] : args.sublist(1),
      jsonOut: jsonOut,
    );
    return;
  }

  late final TikoRuntime rt;
  try {
    rt = await TikoRuntime.create(
      configPath: configPath,
      safe: safe,
      // Doctor and config commands must remain available to repair a bad file.
      allowInvalidConfig: cmd == 'doctor' || cmd == 'config' ||
          cmd == 'settings',
      // C7 (docs/40) — preset config ala Codex profile (section presets:).
      preset: parsed.usePreset,
    );
  } on ConfigValidationException catch (error) {
    stderr.writeln(error);
    exitCode = 1;
    return;
  }
  final store = ConfigStore(
    configPath: p.absolute(configPath),
    revisionsDir: p.join(rt.dataDir, 'config_revisions'),
  );
  final daemon = DaemonManager(
    dataDir: rt.dataDir,
    apiPort: rt.config.apiPort,
    configPath: p.absolute(configPath),
    safe: safe,
    // Biner AOT hasil install.sh hidup bersebelahan dengan tiko; startup
    // agentd jauh lebih cepat daripada `dart run` (JIT) di mesin lemah.
    agentdBinary: _siblingAgentdBinary(),
  );
  final bus = EventBus();
  final skillsDir = p.join(rt.workspace, 'skills');

  Future<TuiOutcome> openSettingsShortcut() async {
    try {
      await runSettingsMenu(
        configPath: p.absolute(configPath),
        revisionsDir: p.join(rt.dataDir, 'config_revisions'),
        forceLineMode: true,
      );
    } on PromptAborted {
      stdout.writeln();
    }
    return const TuiOutcome([
      '(settings) ditutup. Perubahan config berlaku untuk perintah baru; '
          'daemon aktif perlu `tiko daemon restart` agar memakai config '
          'terbaru.',
    ]);
  }

  Future<bool> askUser(
    ToolCall call,
    Session session,
    String approvalId,
  ) async {
    // F8.2: aksi yang pernah diingat user lolos tanpa prompt — gate tetap
    // berjalan, hanya konfirmasi identik yang di-skip.
    if (!safe && rt.approvalRules.matches(call, sessionId: session.id)) {
      stdout.writeln(
        'Auto-approved via aturan diingat [${call.name}] id=$approvalId',
      );
      return true;
    }
    stdout.writeln(
      'Konfirmasi tool [${call.name}] risk args=${call.args} id=$approvalId',
    );
    stdout.write('Izinkan? [y/N] ');
    final line = stdin.readLineSync()?.trim().toLowerCase();
    if (line != 'y' && line != 'yes') return false;
    stdout.write('Ingat aksi ini? [t]idak / [s]esi / [w]orkspace (t/S) ');
    final remember = stdin.readLineSync()?.trim().toLowerCase();
    if (remember == 's' || remember == 'sesi') {
      await rt.approvalRules.remember(call, scope: 'session', sessionId: session.id);
    } else if (remember == 'w' || remember == 'workspace') {
      await rt.approvalRules.remember(call, scope: 'workspace');
    }
    return true;
  }

  try {
    switch (cmd) {
    case 'calc':
    case 'datetime':
      final res = await rt.direct(cmd, args);
      emit({'ok': res.exitCode == 0, 'output': res.output}, res.output);
      exitCode = res.exitCode;
      return;

    case 'tools':
      if (args.isEmpty || args.first == 'list') {
        final lines = rt.registry.specs
            .map((s) => '${s.name}\t${s.risk}\t${s.description}')
            .join('\n');
        emit({'tools': rt.registry.specs.map((s) => s.name).toList()}, lines);
      }
      return;

    case 'cascade':
      // GAP-2 (docs/42, docs/66): router cascade sadar-biaya di host —
      // murah dulu, verifier menilai, eskalasi bila verdict `no`.
      // Default off (cascade.enabled); fail-closed pada config error.
      final prompt = args
          .where((a) => !a.startsWith('--'))
          .join(' ')
          .trim();
      final cascadeJson = args.contains('--json');
      if (prompt.isEmpty) {
        stderr.writeln(
            'cascade "<prompt>" [--json] — butuh pertanyaan; '
            'aktifkan dulu via cascade.enabled + cascade.cheap di config');
        exitCode = 2;
        return;
      }
      try {
        final outcome = await rt.runCascade(prompt);
        if (cascadeJson) {
          emit({'cascade': outcome.toJson()}, '');
        } else {
          stdout.writeln(outcome.answer);
          stdout.writeln(
              '[cascade] escalated=${outcome.escalated} '
              'attempts=${outcome.attempts} '
              'verifier=${outcome.verifierVerdict ?? '-'} '
              'chain=${outcome.providerChain.join(' -> ')}');
        }
      } on StateError catch (error) {
        stderr.writeln(error.message);
        exitCode = 2;
      }
      return;

    case 'token-baseline':
      // R1 (token efficiency): ukur estimasi token payload tools/list
      // (name + description + inputSchema) untuk seluruh registry —
      // baseline sebelum optimasi deferred tool loading / filter kategori.
      final topN = args.contains('--top')
          ? int.tryParse(
              args.length > args.indexOf('--top') + 1
                  ? args[args.indexOf('--top') + 1]
                  : '',
            )
          : null;
      final baseline = const ToolTokenBaseline().measure(
        rt.registry.specs,
        topN: topN ?? 10,
      );
      emit(
        {'token_baseline': baseline.toJson()},
        'Tools: ${baseline.toolCount} — estimasi total '
            '${baseline.totalTokens} token (${baseline.totalChars} chars, '
            'rata-rata ${baseline.averageTokens}/tool). '
            'Terboros: ${baseline.top.map((e) => '${e.name}(${e.tokens})').join(', ')}',
      );
      return;

    case 'models':
      final providerId = args.isEmpty ? '' : args.first;
      if (providerId.isEmpty) {
        final lines = rt.config.providers.values
            .where((c) => c.enabled)
            .map((c) =>
                '${c.id}\t${c.type}\t${c.model ?? '-'}\t${c.contextLength ?? '-'}')
            .join('\n');
        emit(
          {
            'providers': [
              for (final c in rt.config.providers.values)
                if (c.enabled)
                  {
                    'id': c.id,
                    'type': c.type,
                    'model': c.model,
                    'context_length': c.contextLength,
                  },
            ],
          },
          lines,
        );
        return;
      }
      final cfg = rt.config.providers[providerId];
      if (cfg == null) {
        stderr.writeln('provider "$providerId" tidak ada di config');
        exitCode = 2;
        return;
      }
      final provider = rt.providerById(providerId);
      if (provider is! ModelDiscovery) {
        stderr.writeln(
          'provider "$providerId" (${cfg.type}) tidak mendukung model discovery',
        );
        exitCode = 2;
        return;
      }
      final ModelDiscovery discovery = provider as ModelDiscovery;
      final models = await discovery.discoverModels();
      emit(
        {'provider': providerId, 'models': models},
        models.isEmpty ? '(kosong)' : models.join('\n'),
      );
      return;

    case 'route':
      if (args.isEmpty || args.first != 'explain') {
        stderr.writeln('tiko route explain --task "..."');
        exitCode = 2;
        return;
      }
      var task = args.skip(1).join(' ').trim();
      if (task.startsWith('--task')) {
        task = args.skip(2).join(' ').trim();
      }
      if (task.isEmpty) task = 'halo';
      final expl = await rt.routeExplain(task);
      emit(expl, const JsonEncoder.withIndent('  ').convert(expl));
      return;

    case 'portal':
      // G2 (docs/38) — bundling Nous Portal ala `hermes setup --portal`:
      // login device-code RFC 8628 sekali, token dipakai bersama oleh
      // provider model, WebSearchTool backend `nous_portal`, dan browser
      // cloud portal.
      final portalSub = args.isEmpty ? 'status' : args.first;
      if (portalSub == 'login') {
        final portal = rt.config;
        final base = portal.nousPortalBaseUrl.trim();
        final deviceUrl = portal.nousPortalDeviceAuthUrl.trim().isNotEmpty
            ? portal.nousPortalDeviceAuthUrl.trim()
            : '$base/oauth/device/code';
        final tokenUrl = portal.nousPortalTokenUrl.trim().isNotEmpty
            ? portal.nousPortalTokenUrl.trim()
            : '$base/oauth/device/token';
        try {
          final flow = McpOAuthDeviceCode(
            McpOAuthDeviceCodeConfig(
              deviceAuthUrl: deviceUrl,
              tokenUrl: tokenUrl,
              clientId: portal.nousPortalClientId,
              scopes: portal.nousPortalScopes,
            ),
          );
          flow.onAuthorizationRequired = (uri, code) {
            stdout.writeln('Buka $uri di browser lain.');
            stdout.writeln('Lalu masukkan kode: $code');
            stdout.writeln('Menunggu otorisasi ...');
          };
          final token = await flow.token();
          await PortalTokenStore.write(rt.dataDir, token);
          emit(
            {
              'status': 'ok',
              'token_path': PortalTokenStore.pathFor(rt.dataDir),
            },
            'Login portal berhasil. Token tersimpan di '
                '${PortalTokenStore.pathFor(rt.dataDir)} (permission 0600).',
          );
        } on McpOAuthFlowException catch (e) {
          stderr.writeln('Login portal gagal: $e');
          exitCode = 1;
        } on ArgumentError catch (e) {
          stderr.writeln('Konfigurasi portal tidak valid: ${e.message}');
          exitCode = 1;
        }
      } else if (portalSub == 'logout') {
        await PortalTokenStore.delete(rt.dataDir);
        emit({'status': 'ok'}, 'Token portal dihapus.');
      } else {
        final token = await PortalTokenStore.read(rt.dataDir);
        final envKey = TikoConfig.resolveSecretRef(
          rt.config.nousPortalApiKeyRef,
        );
        final aktif = (envKey?.trim().isNotEmpty ?? false) ||
            ((token?.trim().isNotEmpty ?? false));
        emit(
          {
            'enabled': rt.config.nousPortalEnabled,
            'credential': aktif,
            'base_url': rt.config.nousPortalBaseUrl,
          },
          aktif
              ? 'Portal ${rt.config.nousPortalBaseUrl}: kredensial tersedia.'
              : 'Portal ${rt.config.nousPortalBaseUrl}: belum ada kredensial '
                  '(jalankan `tiko portal login` atau atur '
                  '`nous_portal.api_key` sebagai SecretRef env:).',
        );
      }
      return;

    case 'discover':
      // G4 (docs/39) — temukan instance agentd di jaringan lokal via UDP
      // broadcast; responder aktif hanya bila `api.discovery: true` di daemon.
      var discoverPort = rt.config.discoveryPort;
      for (var i = 0; i < args.length; i++) {
        if (args[i] == '--port' && i + 1 < args.length) {
          final parsed = int.tryParse(args[i + 1]);
          if (parsed == null || parsed < 1024 || parsed > 65535) {
            stderr.writeln('--port harus angka 1024-65535');
            exitCode = 2;
            return;
          }
          discoverPort = parsed;
        }
      }
      final found = await DiscoveryClient(port: discoverPort).find();
      emit(
        {
          'instances': found
              .map(
                (e) => {
                  'host': e.host,
                  'name': e.name,
                  'version': e.version,
                  'api_port': e.apiPort,
                },
              )
              .toList(),
        },
        found.isEmpty
            ? '(tidak ada instance ditemukan di UDP :$discoverPort)'
            : found.map((e) => e.toString()).join('\n'),
      );
      return;

    case 'doctor':
      final lockInfo = await daemon.lock.read();
      final ownLock = lockInfo != null && RuntimeLock.isAlive(lockInfo.pid)
          ? lockInfo
          : null;
      final checks = await rt.doctor(
        probe: probe,
        apiPort: rt.config.apiPort,
        lock: ownLock,
      );
      if (jsonOut && !fix) {
        emit({'checks': checks.map((c) => c.toJson()).toList()}, '');
      } else if (!jsonOut) {
        // UI-UX-06: status doctor diberi warna TTY-aware (NO_COLOR/dumb
        // terminal/pipe otomatis polos agar log tetap parseable).
        final theme = TuiTheme(color: TuiTheme.terminalColorAllowed());
        for (final c in checks) {
          final mark = c.status == CheckStatus.ok
              ? theme.success('[OK]')
              : c.status == CheckStatus.warn
                  ? theme.warning('[WARN]')
                  : theme.error('[FAIL]');
          stdout.writeln('$mark ${c.name}: ${c.detail}');
        }
      }
      // F8.4 — `doctor --fix`: provisioning toolchain registry secara
      // interaktif (human-in-loop; tidak pernah auto-install diam-diam).
      if (fix) {
        final basePlan = buildToolchainPlan();
        ToolchainSelection selected;
        try {
          if (parsed.binList.isNotEmpty || parsed.preset != null) {
            selected = filterToolchainPlan(
              basePlan,
              onlyBins:
                  parsed.binList.isEmpty ? null : parsed.binList,
              preset: parsed.preset,
            );
          } else if (stdin.hasTerminal && !jsonOut) {
            final picked = pickToolchainsInteractive(basePlan);
            if (picked == null) {
              stdout.writeln(
                  'dibatalkan — tidak ada toolchain yang dipasang');
              return;
            }
            selected = picked;
          } else {
            selected = filterToolchainPlan(basePlan, preset: 'core');
          }
        } on ArgumentError catch (e) {
          if (jsonOut) {
            emit({'ok': false, 'error': e.message}, '');
          } else {
            stderr.writeln('[tiko doctor --fix] ${e.message}');
          }
          exitCode = 1;
          return;
        }
        if (selected.unknown.isNotEmpty) {
          if (!jsonOut) {
            stderr.writeln('[tiko doctor --fix] peringatan: seleksi tidak '
                'dikenal di katalog: ${selected.unknown.join(", ")}');
          }
        }
        final plan = selected.plan;
        if (jsonOut) {
          emit({
            'ok': !checks.any((c) => c.status == CheckStatus.fail),
            'checks': checks.map((c) => c.toJson()).toList(),
            'fix_plan': {
              'apt': plan.aptInstallable.map((r) => r.bin).toList(),
              'manual': plan.manual.map((r) => r.bin).toList(),
            },
            'unknown_selection': selected.unknown,
            'dry_run': true,
            'message': plan.empty
                ? 'tidak ada toolchain tersisa di seleksi ini'
                : 'Rencana saja; jalankan tanpa --json untuk konfirmasi pemasangan.',
          }, '');
          if (checks.any((c) => c.status == CheckStatus.fail)) exitCode = 1;
          return;
        } else {
          stdout.writeln('\n[tiko doctor --fix] rencana provisioning:');
          stdout.writeln(plan.describe());
        }
        if (plan.empty) {
          stdout.writeln(
              'tidak ada toolchain tersisa di seleksi ini \u2014 tidak ada yang dipasang');
          return;
        }
        stdout.write('Pasang paket apt terpilih (human-in-loop)? [y/N] ');
        final answer = stdin.readLineSync()?.trim().toLowerCase();
        final confirmed = answer == 'y' || answer == 'yes';
        final result = await applyToolchainPlan(
          plan,
          confirm: (_) async => confirmed,
          dryRun: jsonOut,
        );
        stdout.writeln(result.message);
        if (!jsonOut && plan.manual.isNotEmpty) {
          final links = await Future.wait(
            plan.manual.map((r) => resolveManualHintUrl(r)),
          );
          stdout.writeln('\nURL unduhan manual (terbaru \u2014 prioritas alias '
              '`latest` yang terjangkau):');
          for (final link in links) {
            if (link.ok) {
              stdout.writeln('  ${link.recipe.bin}: ${link.url}');
            } else {
              stdout.writeln(
                  '  ${link.recipe.bin}: URL tidak terjangkau '
                  '(${link.failed.length} dicoba) \u2014 pasang manual: '
                  '${link.recipe.manualHint}');
            }
          }
        }
        if (!result.success) exitCode = 1;
      }
      if (checks.any((c) => c.status == CheckStatus.fail)) exitCode = 1;
      return;

    case 'update':
      // Self-update ber-ESTOP dengan auto-detect mode:
      // - di dalam repo Tiko (source) → compile dari source (runSelfUpdate);
      // - di luar repo atau --release → unduh biner dari GitHub release
      //   (runReleaseUpdate), tanpa git clone sama sekali.
      const updateUsage =
          'update [--prefix DIR] [--no-restart] [--dry-run] [--release] [--verify-provenance]';
      if (args.contains('--help') || args.contains('-h')) {
        stdout.writeln(updateUsage);
        return;
      }
      final forceRelease = args.contains('--release');
      final verifyProvenance = args.contains('--verify-provenance');
      final filteredArgs = args
          .where((a) => a != '--release' && a != '--verify-provenance')
          .toList();
      final updateArgs = parseUpdateArgs(
        filteredArgs,
        onUnknown: (m) => stderr.writeln('[tiko update] $m'),
      );
      if (updateArgs == null) {
        stderr.writeln(updateUsage);
        exitCode = 2;
        return;
      }
      Future<bool> updateIsDaemonRunning() async {
        final lockInfo = await daemon.lock.read();
        return lockInfo != null && RuntimeLock.isAlive(lockInfo.pid);
      }
      Future<bool> updateRestartDaemon() async {
        final r = await daemon.restart();
        return r['running'] == true;
      }
      var sourceMode = false;
      if (!forceRelease) {
        try {
          final probe = await defaultUpdateProcRunner(
            'git',
            ['rev-parse', '--is-inside-work-tree'],
            workingDirectory: rt.workspace,
          );
          sourceMode = probe.exitCode == 0 &&
              probe.stdout.trim() == 'true' &&
              File(p.join(rt.workspace, 'apps/tiko/bin/tiko.dart'))
                  .existsSync();
        } catch (_) {
          sourceMode = false;
        }
      }
      if (!sourceMode) {
        final releaseReport = await runReleaseUpdate(
          dataDir: rt.dataDir,
          prefix: updateArgs.prefix,
          restart: updateArgs.restart,
          dryRun: updateArgs.dryRun,
          verifyProvenance: verifyProvenance,
          isDaemonRunning: updateIsDaemonRunning,
          restartDaemon: updateRestartDaemon,
          onLog: (line) => stdout.writeln(line),
        );
        emit(
          releaseReport.toJson(),
          releaseReport.ok
              ? 'update selesai${releaseReport.upToDate ? ' (sudah terbaru)' : ''}.'
              : 'update gagal: ${releaseReport.error}',
        );
        if (!releaseReport.ok) exitCode = 1;
        return;
      }
      final updateReport = await runSelfUpdate(
        repoRoot: rt.workspace,
        dataDir: rt.dataDir,
        runner: defaultUpdateProcRunner,
        prefix: updateArgs.prefix,
        restart: updateArgs.restart,
        dryRun: updateArgs.dryRun,
        isDaemonRunning: updateIsDaemonRunning,
        restartDaemon: updateRestartDaemon,
        daemonSmoke: true,
        onLog: (line) => stdout.writeln(line),
      );
      emit(
        updateReport.toJson(),
        updateReport.ok
            ? 'update selesai${updateReport.upToDate ? ' (sudah terbaru)' : ''}.'
            : 'update gagal: ${updateReport.error}',
      );
      if (!updateReport.ok) exitCode = 1;
      return;

    case 'mission':
      // V3 otonomi — papan misi: scan sinyal kegagalan nyata → proposal
      // misi ke backlog Kanban (fallback deterministik bila LLM gagal).
      if (args.isEmpty) {
        stderr.writeln(
            'subcommand mission wajib: scan | list | execute | autopilot | '
            'retention');
        exitCode = 2;
        return;
      }
      final missionSub = args.first;
      final missionArgs = args.skip(1).toList();
      if (missionSub == 'scan') {
        if (missionArgs.contains('--help') || missionArgs.contains('-h')) {
          stdout.writeln('mission scan [--max N]');
          return;
        }
        var maxProposals = 5;
        final maxRaw = optValue(missionArgs, '--max');
        if (maxRaw != null) {
          final parsed = int.tryParse(maxRaw);
          if (parsed == null || parsed < 1 || parsed > 5) {
            stderr.writeln('--max harus bilangan 1..5');
            exitCode = 2;
            return;
          }
          maxProposals = parsed;
        }
        final report = await rt.runMissionScan(maxProposals: maxProposals);
        emit(
          report.toJson(),
          report.ok
              ? 'mission scan selesai: ${report.signalCount} sinyal, '
                  '${report.addedCardIds.length} misi baru ditambahkan'
                  '${report.usedFallback ? ' (fallback deterministik)' : ''}'
                  '${report.skippedExisting.isEmpty ? '' : ', ${report.skippedExisting.length} sudah ada'}'
              : 'mission scan gagal: ${report.error}',
        );
        if (!report.ok) exitCode = 1;
        return;
      }
      if (missionSub == 'list') {
        final cards = await rt.listMissionCards();
        if (cards.isEmpty) {
          emit(<String, dynamic>{'misi': const []}, '(belum ada kartu misi)');
          return;
        }
        emit(
          <String, dynamic>{
            'misi': cards.map((c) => c.toJson()).toList(),
          },
          cards
              .map((c) => '${c.id} [${c.state.name}] ${c.title}'
                  '${c.result.isEmpty ? '' : ' => ${c.result}'}')
              .join('\n'),
        );
        return;
      }
      if (missionSub == 'execute') {
        if (missionArgs.contains('--help') || missionArgs.contains('-h')) {
          stdout.writeln('mission execute [--card ID]');
          return;
        }
        final cardId = optValue(missionArgs, '--card');
        final report = await rt.runMissionExecute(cardId: cardId);
        emit(
          report.toJson(),
          report.ok
              ? (report.success
                  ? 'misi ${report.cardId ?? '-'} selesai'
                      '${(report.summary == null || report.summary!.isEmpty) ? '' : ': ${report.summary}'}'
                  : 'misi ${report.cardId ?? '-'} gagal'
                      '${report.error == null ? '' : ': ${report.error}'}')
              : 'eksekusi tidak berjalan'
                  '${report.error == null ? '' : ': ${report.error}'}',
        );
        if (!report.success) exitCode = 1;
        return;
      }
      if (missionSub == 'autopilot') {
        final mode = missionArgs.isEmpty
            ? 'status'
            : missionArgs.first.trim().toLowerCase();
        switch (mode) {
          case 'pause':
            final ok = rt.missionAutopilotPause();
            emit({'ok': ok, 'paused': ok}, ok ? 'autopilot dijeda' : 'engine autopilot tidak terpasang');
            if (!ok) exitCode = 1;
            return;
          case 'resume':
            final ok = rt.missionAutopilotResume();
            emit({'ok': ok, 'paused': false}, ok ? 'autopilot dilanjutkan' : 'engine autopilot tidak terpasang');
            if (!ok) exitCode = 1;
            return;
          case 'status':
            emit(rt.missionAutopilotSnapshot(), 'status mission autopilot');
            return;
          default:
            stderr.writeln("mode autopilot tidak dikenal: '$mode' (status | pause | resume)");
            exitCode = 2;
            return;
        }
      }
      if (missionSub == 'retention') {
        final mode = missionArgs.isEmpty
            ? 'list'
            : missionArgs.first.trim().toLowerCase();
        if (mode == 'reset') {
          final key = optValue(missionArgs, '--key');
          final removed = await rt.missionRetentionReset(
            key: (key == null || key.isEmpty) ? null : key,
          );
          emit(
            {'ok': true, 'removed': removed},
            key == null || key.isEmpty
                ? '$removed entri kebijakan retensi direset'
                : 'entri $key dihapus',
          );
          return;
        }
        if (mode == 'list') {
          final entries = await rt.missionRetentionEntries();
          emit(
            {
              'retention': {
                'enabled': rt.config.missionRetention.enabled,
                'max_followups_per_source':
                    rt.config.missionRetention.maxFollowupsPerSource,
                'cooldown_sec': rt.config.missionRetention.cooldownSec,
                'entries': entries,
              },
            },
            entries.isEmpty
                ? '(belum ada entri kebijakan retensi)'
                : entries
                    .map((e) => '${e['key']} added=${e['added']}'
                        '${e['notified'] == true ? ' notified' : ''}')
                    .join('\n'),
          );
          return;
        }
        stderr.writeln("mode retention tidak dikenal: '$mode' (list | reset)");
        exitCode = 2;
        return;
      }
      stderr.writeln("subcommand mission tidak dikenal: '$missionSub' (scan | list | execute | autopilot | retention)");
      exitCode = 2;
      return;

    case 'status':
      final st = await daemon.status();
      final body = {
        'version': tikoVersion,
        'provider': rt.config.defaultProvider,
        'memory': rt.memoryBackend,
        'workspace': rt.workspace,
        'dataDir': rt.dataDir,
        'safe': safe,
        'mode': mode,
        'daemon': st,
        'provider_health': rt.providerHealth(),
        'issues': rt.issues.map((i) => i.toString()).toList(),
      };
      emit(body, const JsonEncoder.withIndent('  ').convert(body));
      return;

    case 'daemon':
      if (args.isEmpty) {
        stderr.writeln('daemon start|stop|restart|status [--open-browser]');
        exitCode = 2;
        return;
      }
      final sub = args.first;
      final openBrowser = args.skip(1).contains('--open-browser');
      final startEnv = openBrowser
          ? <String, String>{'TIKO_OPEN_BROWSER': '1'}
          : null;
      Map<String, dynamic> r;
      switch (sub) {
        case 'start':
          r = await daemon.start(environment: startEnv);
        case 'stop':
          r = await daemon.stop();
        case 'restart':
          r = await daemon.restart(environment: startEnv);
        case 'status':
          r = await daemon.status();
        default:
          stderr.writeln('unknown daemon $sub');
          exitCode = 2;
          return;
      }
      emit(r, const JsonEncoder.withIndent('  ').convert(r));
      if ((sub == 'start' || sub == 'restart') && r['running'] != true) {
        exitCode = 1;
      } else if (sub == 'stop' && r['stopped'] != true) {
        exitCode = 1;
      }
      return;

    case 'ui':
      final started = await daemon.start();
      if (started['running'] != true) {
        stderr.writeln(started['detail'] ?? started);
        exitCode = 1;
        return;
      }
      final actualPort = started['port'] ?? rt.config.apiPort;
      stdout.writeln('UI: http://127.0.0.1:$actualPort/');
      return;

    case 'settings':
      try {
        await runSettingsMenu(
          configPath: p.absolute(configPath),
          revisionsDir: p.join(rt.dataDir, 'config_revisions'),
        );
      } on PromptAborted {
        stdout.writeln();
        stdout.writeln('Settings ditutup.');
      }
      return;

    case 'config':
      await _configCmd(store, args, emit, jsonOut);
      return;

    case 'skills':
      if (args.isEmpty || args.first == 'list') {
        final dir = Directory(skillsDir);
        if (!dir.existsSync()) {
          stdout.writeln('(no skills/)');
          return;
        }
        for (final e in dir.listSync().whereType<Directory>()) {
          final scan = SkillScanner.scanDirectory(e.path);
          stdout.writeln('${e.path.split('/').last}\tscan=${scan.ok ? 'OK' : 'FAIL'}');
        }
      } else if (args.first == 'scan' && args.length > 1) {
        final r = SkillScanner.scanDirectory(args[1]);
        emit({'ok': r.ok, 'findings': r.findings}, r.ok ? 'OK' : r.findings.join('\n'));
        if (!r.ok) exitCode = 1;
      } else if (args.first == 'evaluate' && args.length > 1) {
        final slug = args[1];
        try {
          final r = await rt.evaluateSkill(
            slug,
            promoteOnPass: args.contains('--promote'),
          );
          emit(r.toJson(), '${r.ok ? 'PASS' : 'FAIL'} ${r.stage}: ${r.message}');
          if (!r.ok) exitCode = 1;
        } on ArgumentError catch (error) {
          stderr.writeln(error.message);
          exitCode = 1;
        }
      } else if (args.first == 'approve' && args.length > 1) {
        var actor = 'cli';
        for (var i = 2; i + 1 < args.length; i++) {
          if (args[i] == '--actor') actor = args[i + 1];
        }
        if (actor.trim().isEmpty) actor = 'cli';
        try {
          final r = await rt.approveSkill(args[1], actor: actor);
          emit(r.toJson(), r.message);
          if (!r.ok) exitCode = 1;
        } on ArgumentError catch (error) {
          stderr.writeln(error.message);
          exitCode = 1;
        }
      } else if (args.first == 'distill' && args.length > 1) {
        // Fase 50 — distilasi skill antar-agent (SkillWeaver-style):
        // paket skill sumber (skill_share) → skill draft ringan untuk
        // profil target. Status draft — aktivasi lewat `skills evaluate`.
        final pkgPath = args[1];
        var profile = 'default';
        for (var i = 2; i + 1 < args.length; i++) {
          if (args[i] == '--profile') profile = args[i + 1];
        }
        try {
          final raw = await File(pkgPath).readAsString();
          final pkg = SkillPackage.parse(raw);
          final result = await SkillDistiller()
              .distill(source: pkg, targetProfile: profile);
          final skill = result.skill;
          if (!result.ok || skill == null) {
            stderr.writeln(result.error ?? 'distilasi gagal');
            exitCode = 1;
            return;
          }
          String yamlSafe(String v) =>
              '"${v.replaceAll('\\', '\\\\').replaceAll('"', "'")}"';
          final md = StringBuffer()
            ..writeln('---')
            ..writeln('name: ${yamlSafe(skill.name)}')
            ..writeln('description: ${yamlSafe(skill.description)}')
            ..writeln(
                'triggers: [${skill.triggers.map((t) => yamlSafe(t)).join(', ')}]')
            ..writeln('tools: [${skill.tools.join(', ')}]')
            ..writeln('version: 1')
            ..writeln('status: draft')
            ..writeln('---')
            ..writeln()
            ..writeln(skill.body);
          final saved = await SkillDraftBuilder.saveDraft(
            md.toString(),
            skillsDir: skillsDir,
          );
          if (saved == null) {
            stderr.writeln('hasil distilasi gagal divalidasi/dipersist.');
            exitCode = 1;
            return;
          }
          emit({
            'ok': true,
            'slug': saved.slug,
            'source': pkg.slug,
            'target_profile': profile,
            'body_chars': saved.body.length,
          }, 'skill draft dibuat: ${saved.slug} (status draft)');
        } on SkillPackageException catch (error) {
          stderr.writeln(error.toString());
          exitCode = 1;
        } on FileSystemException catch (error) {
          stderr.writeln('gagal membaca paket: ${error.message}');
          exitCode = 1;
        }
      } else if (args.first == 'hub') {
        // docs/106: katalog kureasi offline — bekerja tanpa
        // TIKO_SKILLS_HUB_URL (tanpa network, dibundel di repo).
        if (args.length > 1 && args[1] == 'catalog') {
          final catalogPath = p.join(skillsDir, 'hub_catalog.yaml');
          if (!File(catalogPath).existsSync()) {
            stderr.writeln('katalog tidak ditemukan: $catalogPath');
            exitCode = 1;
            return;
          }
          try {
            final query =
                args.length > 2 ? args.sublist(2).join(' ') : '';
            final entries = loadHubCatalog(catalogPath)
                .where((e) => e.matches(query))
                .toList();
            if (entries.isEmpty) {
              stdout.writeln('(tidak ada skill cocok)');
              return;
            }
            for (final e in entries) {
              stdout.writeln('${e.slug}\t${e.category}\t'
                  '${e.name}: ${e.description}\t${e.source}');
            }
          } on FormatException catch (error) {
            stderr.writeln('katalog tidak valid: ${error.message}');
            exitCode = 1;
          }
          return;
        }
        final hubUrl = Platform.environment['TIKO_SKILLS_HUB_URL']?.trim() ?? '';
        if (hubUrl.isEmpty) {
          stderr.writeln('TIKO_SKILLS_HUB_URL belum diset; hub nonaktif.');
          exitCode = 2;
          return;
        }
        final hub = SkillsHubClient(
          config: SkillsHubConfig(
            apiBaseUrl: hubUrl,
            skillsDirectory: skillsDir,
            apiKey: Platform.environment['TIKO_SKILLS_HUB_TOKEN']?.trim().isNotEmpty == true
                ? Platform.environment['TIKO_SKILLS_HUB_TOKEN']!.trim()
                : null,
          ),
        );
        final sub = args.length > 1 ? args[1] : 'list';
        try {
          if (sub == 'search' && args.length > 2) {
            final results = await hub.search(args.sublist(2).join(' '));
            if (results.isEmpty) {
              stdout.writeln('(tidak ada skill cocok)');
            } else {
              for (final s in results) {
                stdout.writeln('${s.id}\t${s.name}\t${s.description}');
              }
            }
          } else if (sub == 'install' && args.length > 2) {
            stdout.writeln('terpasang: ${await hub.installFromHub(args[2])}');
            await rt.reloadSkills();
          } else if (sub == 'uninstall' && args.length > 2) {
            final ok = await hub.uninstall(args[2]);
            stdout.writeln(ok ? 'dihapus ${args[2]}' : 'tidak ditemukan ${args[2]}');
            if (ok) await rt.reloadSkills();
            if (!ok) exitCode = 1;
          } else if (sub == 'list') {
            await hub.refreshInstalled();
            final installed = hub.installed;
            if (installed.isEmpty) {
              stdout.writeln('(belum ada skill hub terpasang)');
            } else {
              for (final e in installed.entries) {
                stdout.writeln('${e.key}\t${e.value.name}\tv${e.value.version}');
              }
            }
          } else {
            stderr.writeln('skills hub list|search <query>|install <id>|uninstall <slug>');
            exitCode = 2;
          }
        } on SkillsHubException catch (e) {
          stderr.writeln('$e');
          exitCode = 1;
        }
      } else if (args.first == 'import' && args.length > 1) {
        final path = args[1];
        final f = File(p.join(path, 'SKILL.md'));
        if (!f.existsSync()) {
          stderr.writeln('SKILL.md tidak ditemukan di $path');
          exitCode = 1;
          return;
        }
        final parsed = AgentSkillManifest.parse(await f.readAsString());
        if (parsed.errors.isNotEmpty) {
          for (final e in parsed.errors) {
            stderr.writeln(e);
          }
          exitCode = 1;
          return;
        }
        final skill = const AgentSkillConverter().toTikoSkill(
          parsed.manifest,
          parsed.body,
          path: f.path,
        );
        rt.skills.register(skill);
        stdout.writeln('skill standar diimpor sebagai trial: ${skill.slug}');
      } else if (args.first == 'export' && args.length > 1) {
        // G1 (docs/38) — ekspor skill Tiko ke format standar agentskills.io
        // (SKILL.md) agar portable ke Hermes/agent lain. Default tujuan:
        // <cwd>/<slug>/SKILL.md; ubah dengan --out <dir>.
        final slug = args[1];
        Skill? target;
        for (final s in rt.skills.all) {
          if (s.slug == slug) {
            target = s;
            break;
          }
        }
        if (target == null) {
          stderr.writeln('skill "$slug" tidak ditemukan di registry');
          exitCode = 1;
          return;
        }
        var outDir = Directory.current.path;
        for (var i = 2; i + 1 < args.length; i++) {
          if (args[i] == '--out') outDir = args[i + 1];
        }
        final md = const AgentSkillConverter().toSkillMarkdown(target);
        final dir = Directory(p.join(outDir, slug));
        await dir.create(recursive: true);
        final file = File(p.join(dir.path, 'SKILL.md'));
        await file.writeAsString(md, flush: true);
        emit(
          {'slug': slug, 'path': file.path, 'bytes': md.length},
          'SKILL.md diekspor: ${file.path}',
        );
      } else if (args.first == 'install' && args.length > 1) {
        // E3: install skill dari sumber lokal (paket JSON / SKILL.md /
        // direktori) dengan verifikasi SHA-256 opsional. Tanpa registry.
        var expectedSha256 = '';
        for (var i = 2; i + 1 < args.length; i++) {
          if (args[i] == '--sha256') expectedSha256 = args[i + 1];
        }
        try {
          final result = await SkillLocalInstaller(
            skillsDirectory: skillsDir,
            onChanged: (_) => rt.reloadSkills(),
          ).install(
            args[1],
            expectedSha256: expectedSha256.isEmpty ? null : expectedSha256,
          );
          stdout.writeln(
            'terpasang: ${result.slug} (status=draft, sha256=${result.sha256}, '
            'sumber=${result.source})',
          );
          stdout.writeln(
              'Tinjau lalu approve: tiko skills approve ${result.slug}');
        } on SkillLocalInstallException catch (e) {
          stderr.writeln('$e');
          exitCode = 1;
        }
      } else if (args.first == 'rollback' && args.length > 1) {
        var to = 'draft';
        for (var i = 2; i + 1 < args.length; i++) {
          if (args[i] == '--to') to = args[i + 1];
        }
        try {
          final r = await rt.rollbackSkill(args[1], to: to);
          emit(r.toJson(), r.message);
          if (!r.ok) exitCode = 1;
        } on ArgumentError catch (error) {
          stderr.writeln(error.message);
          exitCode = 1;
        }
      } else if (args.first == 'feedback' && args.length > 2) {
        // LEARN-01: feedback thumbs per skill dari CLI - sink metrik durabel.
        final slug = args[1];
        final up = args.contains('--up');
        final down = args.contains('--down');
        if (up == down) {
          stderr.writeln(
              'skills feedback membutuhkan tepat satu dari --up atau --down');
          exitCode = 2;
          return;
        }
        if (rt.skills.get(slug) == null) {
          stderr.writeln('skill tidak ditemukan: $slug');
          exitCode = 1;
          return;
        }
        rt.skills.applyFeedback(slug, positive: up);
        await rt.skills.flushPendingSinks();
        emit({'ok': true, 'slug': slug, 'positive': up},
            'feedback skill dicatat: $slug (${up ? 'up' : 'down'})');
      } else {
        stderr.writeln(
          'skills list|scan <dir>|evaluate <slug> [--promote]|'
          'approve <slug> [--actor nama]|rollback <slug> [--to draft]|'
          'install <path> [--sha256 <hex>]|feedback <slug> --up|--down',
        );
        exitCode = 2;
      }
      return;

    case 'offline':
      if (args.isEmpty || args.first == 'status') {
        final n = await rt.offlineQueue.length();
        final res = rt.lastResources?.toJson() ?? ResourceMonitor.capture(dataDir: rt.dataDir).toJson();
        emit({'queue': n, 'resources': res}, 'offline_queue=$n profile=${res['profile']} network=${res['network_likely']}');
      } else if (args.first == 'enqueue') {
        final text = args.skip(1).join(' ').trim();
        if (text.isEmpty) {
          exitCode = 2;
          return;
        }
        await rt.offlineQueue.enqueue(text: text);
        stdout.writeln('enqueued');
      } else if (args.first == 'drain') {
        final items = await rt.offlineQueue.claim(limit: 100);
        for (final it in items) {
          final id = '${it['id']}';
          final claimToken = '${it['claim_token']}';
          stdout.writeln('drain> ${it['text']}');
          try {
            final outcome = await rt.chatWithStatus(
              '${it['text']}',
              sessionId: '${it['session_id'] ?? 'offline'}',
              channel: '${it['channel'] ?? 'cli'}',
            );
            stdout.writeln('tiko> ${outcome.text}');
            if (outcome.success) {
              await rt.offlineQueue.ack(id, claimToken: claimToken);
            } else {
              await rt.offlineQueue.retry(
                id,
                claimToken: claimToken,
                error: outcome.text,
              );
            }
          } catch (e) {
            stdout.writeln('fail: $e');
            await rt.offlineQueue.retry(id, claimToken: claimToken, error: '$e');
          }
        }
      }
      return;

    case 'session':
      if (args.isEmpty || args.first == 'list') {
        final list = await rt.sessions.list();
        if (jsonOut) {
          emit({'sessions': list.map((s) => {'id': s.id, 'channel': s.channel}).toList()}, '');
        } else {
          for (final s in list) {
            stdout.writeln('${s.id}\t${s.channel}\t${s.title ?? ''}');
          }
        }
      } else if (args.first == 'delete' && args.length > 1) {
        await rt.sessions.delete(args[1]);
        if (jsonOut) {
          emit({'ok': true, 'session_id': args[1]}, '');
        } else {
          stdout.writeln('deleted ${args[1]}');
        }
      } else {
        stderr.writeln('session list | session delete <id>');
        exitCode = 2;
      }
      return;

    case 'feedback':
      // LEARN-01: feedback 👍/👎 tingkat turn dari CLI — mengarahkan ke
      // skill yang dipakai turn terakhir sesi + ledger self-evolution.
      if (args.isEmpty) {
        stderr.writeln('feedback <session-id> --up|--down');
        exitCode = 2;
        return;
      }
      final positive = args.contains('--up');
      final negative = args.contains('--down');
      if (positive == negative) {
        stderr.writeln('feedback membutuhkan tepat satu dari --up atau --down');
        exitCode = 2;
        return;
      }
      final sessionId = args.first;
      final rated = await rt.applyTurnFeedback(
        sessionId: sessionId,
        positive: positive,
        actor: 'cli',
      );
      emit({
        'ok': true,
        'session_id': sessionId,
        'positive': positive,
        'skills': rated,
      }, rated.isEmpty
          ? 'feedback dicatat (tanpa skill pada turn terakhir sesi ini)'
          : 'feedback dicatat untuk skill: ${rated.join(', ')}');
      return;

    case 'migrate':
      // Import conversation history from other agents into memory.
      if (args.length < 2) {
        stderr.writeln('pakai: tiko migrate <claude-code|chatgpt|json> <path> [--owner KEY]');
        exitCode = 2;
        return;
      }
      final migrateFormat = switch (args.first) {
        'claude-code' => 'claude_code',
        'chatgpt' => 'chatgpt',
        'json' => 'generic',
        _ => args.first,
      };
      var migrateOwner = '';
      for (var i = 2; i + 1 < args.length; i++) {
        if (args[i] == '--owner') migrateOwner = args[i + 1];
      }
      try {
        final report = await rt.migrateHistory(
          args[1],
          format: migrateFormat,
          ownerKey: migrateOwner.isEmpty ? null : migrateOwner,
        );
        emit(
          report.toJson(),
          'impor ${report.imported} fakta dari ${report.exchanges} exchange '
          '(${report.skipped} dilewati, ${report.errors.length} galat)',
        );
        if (report.errors.isNotEmpty) {
          stderr.writeln(report.errors.take(5).join('\n'));
          exitCode = 1;
        }
      } on FileSystemException catch (error) {
        stderr.writeln(error.message);
        exitCode = 1;
      } on ArgumentError catch (error) {
        stderr.writeln(error.message);
        exitCode = 1;
      }
      return;

    case 'eval':
      // Evaluation harness (P1-6): run a JSON case suite through the real
      // runtime and print the aggregate report.
      // R4: `eval replay` memutar trajektori batch jadi gerbang regresi.
      // S19-D: `eval harvest` menanen golden eval dari trajektori sukses.
      // M2 (docs/35): `eval mcp` menjalankan korpus terprogram di atas
      // klien MCP produksi yang sudah dimuat loader.
      if (args.isNotEmpty && args.first == 'mcp') {
        final mcpArgs = args.skip(1).toList();
        final positional = <String>[];
        String? evalServerId;
        var mcpFlagError = false;
        for (var i = 0; i < mcpArgs.length; i++) {
          if (mcpArgs[i] == '--server') {
            if (i + 1 >= mcpArgs.length) {
              mcpFlagError = true;
              break;
            }
            evalServerId = mcpArgs[++i];
          } else if (mcpArgs[i].startsWith('--')) {
            mcpFlagError = true;
            break;
          } else {
            positional.add(mcpArgs[i]);
          }
        }
        if (mcpFlagError || positional.length != 1) {
          stderr.writeln(
              'eval mcp membutuhkan <corpus.json> dan opsional --server <id>');
          exitCode = 2;
          return;
        }
        try {
          final report = await runEvalMcp(
            loader: rt.mcpLoader,
            corpusPath: positional.single,
            serverId: evalServerId,
          );
          emit(
            report,
            'eval mcp: ${report['passed']}/${report['total']} lulus '
                '(server: ${report['server']})',
          );
          exitCode = (report['failed'] as int? ?? 0) > 0 ? 1 : 0;
        } on ArgumentError catch (error) {
          stderr.writeln(error.message);
          exitCode = 2;
        } on FormatException catch (error) {
          stderr.writeln('korpus eval tidak valid: ${error.message}');
          exitCode = 2;
        } on FileSystemException catch (error) {
          stderr.writeln(error.message);
          exitCode = 2;
        }
        return;
      }
      // docs/103: `eval prompt-optimize` — DSPy bootstrap few-shot di atas
      // runtime produksi (baseline zero-shot vs prompt terkompilasi).
      if (args.isNotEmpty && args.first == 'prompt-optimize') {
        final optArgs = args.skip(1).toList();
        final casesPath = optValue(optArgs, '--cases');
        if (casesPath == null || casesPath.trim().isEmpty) {
          stderr.writeln(
              'eval prompt-optimize membutuhkan --cases <cases.jsonl>');
          exitCode = 2;
          return;
        }
        final maxDemos =
            int.tryParse(optValue(optArgs, '--max-demos') ?? '') ?? 3;
        final threshold =
            double.tryParse(optValue(optArgs, '--threshold') ?? '') ?? 0.8;
        final instruction = optValue(optArgs, '--instruction') ?? '';
        final scorerName = optValue(optArgs, '--scorer') ?? 'contains';
        final outPath = optValue(optArgs, '--out');
        try {
          final cases = await readFewShotCases(casesPath);
          final report = await runEvalPromptOptimize(
            rt: rt,
            cases: cases,
            config: BootstrapFewShotConfig(
              maxDemos: maxDemos,
              demoThreshold: threshold,
              instruction: instruction,
            ),
            scorerName: scorerName,
            outPath: outPath,
          );
          emit(
            report,
            'eval prompt-optimize: baseline ${(report['baseline_score'] as double).toStringAsFixed(3)} '
                '→ optimized ${(report['optimized_score'] as double).toStringAsFixed(3)} '
                '(demos: ${(report['demos'] as List).length}, improved: ${report['improved']})',
          );
        } on ArgumentError catch (error) {
          stderr.writeln(error.message);
          exitCode = 2;
        } on FileSystemException catch (error) {
          stderr.writeln(error.message);
          exitCode = 2;
        }
        return;
      }
      // docs/103: `eval roleplay` — sesi CAMEL dua persona lewat runtime.
      if (args.isNotEmpty && args.first == 'roleplay') {
        final rpArgs = args.skip(1).toList();
        // best-effort: --task bisa multi-kata tanpa kutip via sisa argumen.
        final taskIdx = rpArgs.indexOf('--task');
        var task = '';
        if (taskIdx >= 0 && taskIdx + 1 < rpArgs.length) {
          task = rpArgs
              .sublist(taskIdx + 1)
              .takeWhile((a) => !a.startsWith('--'))
              .join(' ')
              .trim();
        }
        if (task.isEmpty) {
          stderr.writeln('eval roleplay membutuhkan --task <teks tugas>');
          exitCode = 2;
          return;
        }
        final maxTurns =
            int.tryParse(optValue(rpArgs, '--max-turns') ?? '') ?? 12;
        if (maxTurns < 2 || maxTurns > 30) {
          stderr.writeln('--max-turns harus di rentang 2..30');
          exitCode = 2;
          return;
        }
        final outPath = optValue(rpArgs, '--out');
        try {
          final report = await runEvalRoleplay(
            rt: rt,
            task: task,
            settingPersona: RolePlayPersona(
              name: optValue(rpArgs, '--a-name')?.trim().isNotEmpty == true
                  ? optValue(rpArgs, '--a-name')!.trim()
                  : 'task-setting',
              systemPrompt: optValue(rpArgs, '--a-prompt') ?? '',
            ),
            executingPersona: RolePlayPersona(
              name: optValue(rpArgs, '--b-name')?.trim().isNotEmpty == true
                  ? optValue(rpArgs, '--b-name')!.trim()
                  : 'task-executing',
              systemPrompt: optValue(rpArgs, '--b-prompt') ?? '',
            ),
            config: RolePlayConfig(maxTurns: maxTurns),
            outPath: outPath,
          );
          emit(
            report,
            'eval roleplay: ${report['completed'] == true ? 'selesai' : 'berhenti'} '
                '(${(report['turns'] as List).length} turn, reason: ${report['stop_reason']})',
          );
        } on FileSystemException catch (error) {
          stderr.writeln(error.message);
          exitCode = 2;
        }
        return;
      }
      if (args.isNotEmpty && args.first == 'harvest') {
        final harvestArgs = args.skip(1).toList();
        final dir = optValue(harvestArgs, '--dir');
        final outPath = optValue(harvestArgs, '--out');
        if (dir == null ||
            dir.trim().isEmpty ||
            outPath == null ||
            outPath.trim().isEmpty) {
          stderr.writeln(
              'eval harvest membutuhkan --dir <trajectory-dir> dan --out <file.jsonl>');
          exitCode = 2;
          return;
        }
        final limitRaw = optValue(harvestArgs, '--limit');
        try {
          // S21 (fase 50): `eval harvest --failures` menanen kasus eval
          // REGRESI dari sesi gagal (expect_success: false) — kesalahan
          // lama menjadi uji permanen di eval gate.
          if (harvestArgs.contains('--failures')) {
            final report = await harvestFailureEvals(
              trajectoryDir: dir.trim(),
              outPath: outPath.trim(),
              requireTools: harvestArgs.contains('--require-tools'),
              limit:
                  (int.tryParse(limitRaw ?? '') ?? 100).clamp(1, 1000),
            );
            emit(report, 'eval harvest: ${report['harvested']} kasus gagal');
          } else {
            final report = await harvestGoldenEvals(
              trajectoryDir: dir.trim(),
              outPath: outPath.trim(),
              requireTools: harvestArgs.contains('--require-tools'),
              limit:
                  (int.tryParse(limitRaw ?? '') ?? 100).clamp(1, 1000),
            );
            emit(report, 'eval harvest: ${report['harvested']} kasus golden');
          }
        } on ArgumentError catch (error) {
          stderr.writeln(error.message);
          exitCode = 2;
        }
        return;
      }
      // S20-B: `eval swebench` memutar dataset SWE-bench JSONL jadi gate eval.
      if (args.isNotEmpty && args.first == 'swebench') {
        final swbArgs = args.skip(1).toList();
        final dataset = optValue(swbArgs, '--dataset');
        if (dataset == null || dataset.trim().isEmpty) {
          stderr.writeln(
              'eval swebench membutuhkan --dataset <file.jsonl>');
          exitCode = 2;
          return;
        }
        String? opt(String key) => optValue(swbArgs, key);
        final limitRaw = optValue(swbArgs, '--limit');
        try {
          final report = await runSwebenchReplay(
            rt,
            datasetPath: dataset.trim(),
            limit: (int.tryParse(limitRaw ?? '') ?? 50).clamp(1, 200),
            subsetRepo: opt('--repo'),
            baselinePath: opt('--baseline'),
            outPath: opt('--out'),
          );
          emit(report, 'eval swebench: ${report['total']} kasus');
          final comparison = report['comparison'] as Map<String, dynamic>?;
          if (comparison != null) {
            final regressed = comparison['regressed'] as List? ?? const [];
            exitCode = comparison['gate_passed'] == true ? 0 : 1;
            if (regressed.isNotEmpty) {
              stderr.writeln('REGRESI: ${regressed.join(', ')}');
            }
          }
        } on ArgumentError catch (error) {
          stderr.writeln(error.message);
          exitCode = 2;
        }
        return;
      }
      // GAP-6 (docs/42, docs/88, docs/95): `eval memory --questions` —
      // subset LongMemEval-style via runLongMemEval (retrieval memori +
      // jawaban terbatas-konteks + pencocokan normalisasi). Butuh provider
      // LLM aktif (fail-closed). `--seed-facts` menanam fakta yang
      // diketahui agar eval mandiri dan dapat direproduksi (docs/95 §2).
      // Mode `--fixture` (harness bi-temporal deterministik) ditangani
      // handler terpisah di bawah — jangan mencegatnya di sini (bug lama:
      // branch ini selalu return sehingga `--fixture` mati).
      if (args.isNotEmpty &&
          args.first == 'memory' &&
          (optValue(args.skip(1).toList(), '--questions')?.trim().isNotEmpty ??
              false)) {
        final memArgs = args.skip(1).toList();
        final questionsPath = optValue(memArgs, '--questions');
        if (questionsPath == null || questionsPath.trim().isEmpty) {
          stderr.writeln('eval memory membutuhkan --questions <file.jsonl>');
          exitCode = 2;
          return;
        }
        final seedPath = optValue(memArgs, '--seed-facts');
        final topK =
            (int.tryParse(optValue(memArgs, '--topk') ?? '') ?? 8)
                .clamp(1, 32);
        final llm = rt.auxiliaryLlm();
        if (llm == null) {
          stderr.writeln(
              'eval memory butuh provider LLM aktif (provider kosong/tidak sehat)');
          exitCode = 3;
          return;
        }
        LongMemEvalSeedReport? seedReport;
        if (seedPath != null && seedPath.trim().isNotEmpty) {
          try {
            seedReport = await seedLongMemEvalFacts(
              memory: rt.memory,
              factsPath: seedPath.trim(),
            );
          } on FileSystemException catch (error) {
            stderr.writeln('eval memory --seed-facts: ${error.message}');
            exitCode = 2;
            return;
          }
          if (seedReport.seeded == 0) {
            stderr.writeln(
                'eval memory: tidak ada fakta ter-seed (corrupt='
                '${seedReport.corrupt}, failed=${seedReport.failed}) — '
                'eval tanpa seed tidak bermakna, gagal-closed');
            exitCode = 3;
            return;
          }
        }
        final questions = <LongMemEvalQuestion>[];
        for (final line in File(questionsPath.trim()).readAsLinesSync()) {
          final t = line.trim();
          if (t.isEmpty) continue;
          questions.add(LongMemEvalQuestion.fromJson(
              jsonDecode(t) as Map<String, dynamic>));
        }
        if (questions.isEmpty) {
          stderr.writeln('eval memory: tidak ada pertanyaan di $questionsPath');
          exitCode = 2;
          return;
        }
        final result = await runLongMemEval(
          questions: questions,
          memory: rt.memory,
          llm: llm,
          topK: topK,
        );
        final artifactDir = Directory(p.join(rt.dataDir, 'eval'))
          ..createSync(recursive: true);
        final artifact = p.join(
            artifactDir.path,
            'longmemeval-'
            '${DateTime.now().toUtc().millisecondsSinceEpoch}.json');
        final artifactJson = <String, dynamic>{
          ...result.toJson(),
          if (seedReport != null) 'seed': seedReport.toJson(),
        };
        File(artifact).writeAsStringSync(
            const JsonEncoder.withIndent('  ').convert(artifactJson));
        emit(
            artifactJson,
            'eval memory (LongMemEval subset): ${result.correct}/'
            '${result.total} benar, laporan di $artifact');
        return;
      }
      // GAP-7 (docs/42, docs/88, docs/94): `eval distill` — bangun dataset
      // distilasi dari trajectory JSONL via distillTrajectories (filter
      // gagal/kosong, dedup, clip sisi panjang, JSONL deterministik),
      // gerbang kualitas --min-pairs, split deterministik, dan mode
      // validasi --validate.
      if (args.isNotEmpty && args.first == 'distill') {
        final distArgs = args.skip(1).toList();
        final validatePath = optValue(distArgs, '--validate');
        if (validatePath != null && validatePath.trim().isNotEmpty) {
          try {
            final report = await runEvalDistillValidate(
              datasetPath: validatePath.trim(),
            );
            emit(report.toJson(),
                'eval distill --validate: ${report.validation.valid} valid, '
                '${report.validation.invalid} invalid, '
                '${report.validation.duplicates} duplikat');
            if (!report.ok) exitCode = 1;
          } on FileSystemException catch (error) {
            stderr.writeln('eval distill --validate: ${error.message}');
            exitCode = 2;
          }
          return;
        }
        final trajPath = optValue(distArgs, '--trajectory');
        final dirPath = optValue(distArgs, '--dir');
        final outPath = optValue(distArgs, '--out');
        final minPairsRaw = optValue(distArgs, '--min-pairs');
        final valRatioRaw = optValue(distArgs, '--val-ratio');
        final valOutPath = optValue(distArgs, '--val-out');
        final hasTrajectory = trajPath != null && trajPath.trim().isNotEmpty;
        final hasDir = dirPath != null && dirPath.trim().isNotEmpty;
        if ((!hasTrajectory && !hasDir) ||
            (hasTrajectory && hasDir) ||
            outPath == null ||
            outPath.trim().isEmpty) {
          stderr.writeln(
              'eval distill membutuhkan (--trajectory <file.jsonl> ATAU --dir <folder>) '
              'dan --out <file.jsonl>; mode validasi: --validate <d.jsonl>');
          exitCode = 2;
          return;
        }
        final minPairs = minPairsRaw == null ? null : int.tryParse(minPairsRaw);
        if (minPairsRaw != null && minPairs == null) {
          stderr.writeln(
              "eval distill: --min-pairs harus bilangan bulat, dapat '$minPairsRaw'");
          exitCode = 2;
          return;
        }
        final valRatio =
            valRatioRaw == null ? 0.0 : (double.tryParse(valRatioRaw) ?? -1);
        if (valRatio < 0 || valRatio > 0.5) {
          stderr.writeln(
              'eval distill: --val-ratio harus angka 0.0..0.5');
          exitCode = 2;
          return;
        }
        if (valRatio > 0 && (valOutPath == null || valOutPath.trim().isEmpty)) {
          stderr.writeln(
              'eval distill: --val-ratio > 0 membutuhkan --val-out <file.jsonl>');
          exitCode = 2;
          return;
        }
        try {
          final report = await runEvalDistill(
            trajectoryPath: hasTrajectory ? trajPath.trim() : null,
            directoryPath: hasDir ? dirPath.trim() : null,
            outPath: outPath.trim(),
            minPairs: minPairs,
            valRatio: valRatio,
            valOutPath: valRatio > 0 ? valOutPath!.trim() : null,
          );
          emit(
              report.toJson(),
              'eval distill: ${report.accepted} diterima, '
              '${report.skipped} dilewati dari ${report.sources} file sumber'
              '${report.gatePassed == false
                  ? ' — GERBANG GAGAL (min-pairs ${report.minPairs}), '
                      'tidak ada file ditulis'
                  : ''} → ${report.outPath}');
          if (report.gatePassed == false) exitCode = 3;
        } on FileSystemException catch (error) {
          stderr.writeln('eval distill: ${error.message}');
          exitCode = 2;
        }
        return;
      }
      // T1: `eval codebench` — harness LiveCodeBench-style berbasis
      // eksekusi nyata dengan gerbang kontaminasi release_date.
      if (args.isNotEmpty && args.first == 'codebench') {
        final cbArgs = args.skip(1).toList();
        final dataset = optValue(cbArgs, '--dataset');
        if (dataset == null || dataset.trim().isEmpty) {
          stderr.writeln(
              'eval codebench membutuhkan --dataset <file.jsonl>');
          exitCode = 2;
          return;
        }
        String? opt(String key) => optValue(cbArgs, key);
        final scenarioRaw = (opt('--scenario') ?? 'all').trim();
        final scenarios = scenarioRaw == 'all' || scenarioRaw.isEmpty
            ? const [
                'generation',
                'self_repair',
                'execution',
                'test_prediction'
              ]
            : scenarioRaw
                .split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
        try {
          final report = await runCodebenchHarness(
            rt,
            datasetPath: dataset.trim(),
            cutoffDate: opt('--cutoff'),
            limit: (int.tryParse(opt('--limit') ?? '') ?? 50).clamp(1, 200),
            scenarios: scenarios,
            repairRounds:
                (int.tryParse(opt('--repair-rounds') ?? '') ?? 1).clamp(0, 5),
            outPath: opt('--out'),
          );
          emit(report, 'eval codebench: ${report['total']} kasus');
          exitCode = report['gate_passed'] == true ? 0 : 1;
        } on ArgumentError catch (error) {
          stderr.writeln(error.message);
          exitCode = 2;
        }
        return;
      }
      // Benchmark internal (docs/19 §5 item 5): `eval suite` — aggregator
      // gabungan SWE-bench subset + tool-use + RAG golden Q&A.
      if (args.isNotEmpty && args.first == 'suite') {
        final suiteArgs = args.skip(1).toList();
        String? opt(String key) => optValue(suiteArgs, key);
        final suiteConfig = BenchmarkSuiteConfig(
          label: opt('--label') ?? 'benchmark',
          swebenchDatasetPath: opt('--swebench'),
          swebenchLimit:
              (int.tryParse(opt('--swebench-limit') ?? '') ?? 50).clamp(1, 200),
          swebenchRepo: opt('--swebench-repo'),
          apibankJsonlPath: opt('--apibank'),
          ragFixturePath: opt('--rag'),
          ragK: (int.tryParse(opt('--rag-k') ?? '') ?? 4).clamp(1, 20),
          gaiaTasksPath: opt('--gaia'),
          gaiaLimit:
              (int.tryParse(opt('--gaia-limit') ?? '') ?? 20).clamp(1, 466),
          tau2ScriptPath: opt('--tau2'),
          tau2MaxTurns:
              (int.tryParse(opt('--tau2-max-turns') ?? '') ?? 12).clamp(2, 30),
          runSecurity: suiteArgs.contains('--security'),
          runBounded: suiteArgs.contains('--bounded'),
          builtinToolCorpus: suiteArgs.contains('--builtin-tool-corpus'),
        );
        try {
          for (final needsValue in const [
            '--label',
            '--swebench',
            '--apibank',
            '--rag',
            '--gaia',
            '--tau2',
            '--baseline',
          ]) {
            if (suiteArgs.contains(needsValue) && opt(needsValue) == null) {
              throw ArgumentError(
                  '$needsValue butuh nilai (path dataset/label); '
                  'flag lain tidak dihitung nilai');
            }
          }
          final report =
              await const BenchmarkSuite().run(rt, suiteConfig);
          var reportJson = report.toJson();
          final baselinePath = opt('--baseline');
          if (baselinePath != null && baselinePath.trim().isNotEmpty) {
            final baselineFile = File(baselinePath.trim());
            if (!baselineFile.existsSync()) {
              throw ArgumentError('baseline tidak ditemukan: $baselinePath');
            }
            final baseline =
                jsonDecode(baselineFile.readAsStringSync()) as Map<String, dynamic>;
            if (baseline['scenario'] != 'benchmark-suite') {
              throw ArgumentError(
                  'baseline bukan laporan eval suite (scenario != benchmark-suite): $baselinePath');
            }
            final comparison =
                compareSuiteReports(current: reportJson, baseline: baseline);
            reportJson = {
              ...reportJson,
              'comparison': comparison,
            };
            if (comparison['gate_passed'] != true) {
              final regressed =
                  (comparison['regressed'] as List? ?? const []).join(', ');
              final missing =
                  (comparison['missing_sections'] as List? ?? const []).join(', ');
              stderr.writeln(
                  'REGRESI: metrik turun [$regressed] section hilang [$missing]');
              exitCode = 1;
            }
          }
          final outPath = opt('--out');
          final mdPath = opt('--markdown');
          if (outPath != null && outPath.trim().isNotEmpty) {
            final f = File(outPath.trim());
            f.parent.createSync(recursive: true);
            f.writeAsStringSync(
              const JsonEncoder.withIndent('  ').convert(reportJson),
            );
          }
          if (mdPath != null && mdPath.trim().isNotEmpty) {
            final f = File(mdPath.trim());
            f.parent.createSync(recursive: true);
            f.writeAsStringSync(report.toMarkdown());
          }
          final submissionPath = opt('--submission-out');
          if (submissionPath != null && submissionPath.trim().isNotEmpty) {
            final model = (opt('--model') ?? '').trim();
            if (model.isEmpty) {
              stderr.writeln(
                  '--submission-out membutuhkan --model <nama-model>');
              exitCode = 2;
            } else {
              final submission = buildLeaderboardSubmission(
                model: model,
                entries: benchmarkSuiteToLeaderboardEntries(report),
                runAt: report.runAt,
                label: report.label,
              );
              final f = File(submissionPath.trim());
              f.parent.createSync(recursive: true);
              f.writeAsStringSync(
                const JsonEncoder.withIndent('  ').convert(submission),
              );
            }
          }
          final artifactDir = Directory(p.join(rt.dataDir, 'eval'))
            ..createSync(recursive: true);
          final artifact = p.join(
            artifactDir.path,
            '${DateTime.now().toUtc().millisecondsSinceEpoch}-'
                'suite-${report.label}.json',
          );
          File(artifact).writeAsStringSync(
            const JsonEncoder.withIndent('  ').convert(reportJson),
          );
          emit(
            reportJson,
            'eval suite: section [${report.sectionsRun.join(', ')}], '
                'laporan disimpan di $artifact',
          );
        } on ArgumentError catch (error) {
          stderr.writeln(error.message);
          exitCode = 2;
        }
        return;
      }
      // LongMemEval-style (docs/24): harness memori jangka panjang
      // agent_memory, kini di-wire ke CLI. Seed indeks bi-temporal dari
      // sesi fixture, lalu ukur akurasi per tipe pertanyaan.
      if (args.isNotEmpty && args.first == 'memory') {
        final memArgs = args.skip(1).toList();
        String? opt(String key) => optValue(memArgs, key);
        final fixturePath = opt('--fixture');
        if (fixturePath == null || fixturePath.trim().isEmpty) {
          stderr.writeln(
              'eval memory membutuhkan --questions <file.jsonl> (mode LLM + '
              'memori runtime, docs/88) ATAU --fixture <file.json> (mode '
              'temporal deterministik, docs/24)');
          exitCode = 2;
          return;
        }
        try {
          final fixture = LongMemEvalFixture.fromFile(fixturePath.trim());
          if (fixture.questions.isEmpty) {
            throw ArgumentError(
                'tidak ada pertanyaan LongMemEval di $fixturePath');
          }
          final memory = InMemoryTemporalIndex();
          for (final s in fixture.sessions) {
            for (final fact in s.facts) {
              memory.add(
                text: fact.text,
                recordedAt: s.at,
                validFrom: fact.validFrom,
                validUntil: fact.validUntil,
              );
            }
          }
          final report =
              await const LongMemEval().run(memory, fixture);
          final floorPct =
              double.tryParse(opt('--floor') ?? '') ?? 0.0;
          final accuracyPct = report.accuracy * 100.0;
          if (accuracyPct < floorPct) {
            stderr.writeln(
                'GATE GAGAL: akurasi LongMemEval $accuracyPct% < floor $floorPct%');
            exitCode = 1;
          }
          final outPath = opt('--out');
          if (outPath != null && outPath.trim().isNotEmpty) {
            final f = File(outPath.trim());
            f.parent.createSync(recursive: true);
            f.writeAsStringSync(
              const JsonEncoder.withIndent('  ').convert(report.toJson()),
            );
          }
          emit(
            report.toJson(),
            'eval memory: ${report.correct}/${report.totalQuestions} benar '
                '(akurasi ${accuracyPct.toStringAsFixed(1)}%)',
          );
        } on FileSystemException catch (error) {
          stderr.writeln('fixture eval memory tidak bisa dibaca: '
              '${error.path ?? fixturePath} (${error.message.trim()})');
          exitCode = 2;
        } on FormatException catch (error) {
          stderr.writeln('fixture eval memory bukan JSON valid: '
              '${error.message}');
          exitCode = 2;
        } on ArgumentError catch (error) {
          stderr.writeln(error.message);
          exitCode = 2;
        }
        return;
      }
      if (args.isNotEmpty && args.first == 'replay') {
        final replayArgs = args.skip(1).toList();
        final dir = optValue(replayArgs, '--dir');
        if (dir == null || dir.trim().isEmpty) {
          stderr.writeln('eval replay membutuhkan --dir <trajectory-dir>');
          exitCode = 2;
          return;
        }
        String? opt(String key) => optValue(replayArgs, key);
        try {
          final report = await runBenchmarkReplay(
            rt,
            trajectoryDir: dir.trim(),
            overlayPath: opt('--overlay'),
            baselinePath: opt('--baseline'),
            outPath: opt('--out'),
            requireTools: replayArgs.contains('--require-tools'),
          );
          emit(report, 'eval replay: ${report['total']} kasus');
          final comparison = report['comparison'] as Map<String, dynamic>?;
          if (comparison != null) {
            final regressed = comparison['regressed'] as List? ?? const [];
            exitCode = comparison['gate_passed'] == true ? 0 : 1;
            if (regressed.isNotEmpty) {
              stderr.writeln('REGRESI: ${regressed.join(', ')}');
            }
          }
        } on ArgumentError catch (error) {
          stderr.writeln(error.message);
          exitCode = 2;
        }
        return;
      }
      if (args.isEmpty) {
        stderr.writeln('eval membutuhkan path file kasus JSON');
        exitCode = 2;
        return;
      }
      final evalLabel = args.contains('--label')
          ? args[args.indexOf('--label') + 1]
          : p.basenameWithoutExtension(args.first);
      final rawCases = jsonDecode(File(args.first).readAsStringSync())
          as List<dynamic>;
      final evalCases = [
        for (final raw in rawCases)
          EvalCase.fromJson(raw as Map<String, dynamic>),
      ];
      final evalReport = await EvalHarness(
        runner: (c) async {
          final sw = Stopwatch()..start();
          final outcome = await rt.chatWithStatus(
            c.prompt,
            sessionId: 'eval:$evalLabel',
            channel: 'eval',
            userKey: 'eval',
          );
          sw.stop();
          return EvalTurnResult(
            text: outcome.text,
            success: outcome.success,
            tokensUsed: outcome.tokensUsed,
            latencyMs: sw.elapsedMilliseconds,
            toolCalls: outcome.toolCallTraces,
          );
        },
      ).run(evalCases, label: evalLabel);
      final artifactDir = Directory(p.join(rt.dataDir, 'eval'))
        ..createSync(recursive: true);
      final artifact = p.join(
        artifactDir.path,
        '${DateTime.now().toUtc().millisecondsSinceEpoch}-$evalLabel.json',
      );
      File(artifact).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(evalReport.toJson()),
      );
      emit(evalReport.toJson(),
          'eval: ${evalCases.length} kasus, laporan disimpan di $artifact');
      return;

    case 'plan':
      // P1.2 lanjutan (docs/23 §4 item 8): wiring orchestrator plan→execute
      // di level CLI — SENGAJA bukan di dalam agent loop (SessionLock tidak
      // re-entrant, lihat catatan EXPERIMENTAL di orchestrator.dart). Tiap
      // langkah memakai sesi sendiri dan dieksekusi berurutan.
      final planMaxStepsRaw = optValue(args, '--max-steps');
      var planMaxSteps = 6;
      if (planMaxStepsRaw != null) {
        planMaxSteps = int.tryParse(planMaxStepsRaw) ?? -1;
        if (planMaxSteps < 1 || planMaxSteps > 12) {
          stderr.writeln('--max-steps harus 1..12');
          exitCode = 2;
          return;
        }
      }
      final planResume = args.contains('--resume');
      final planGoalParts = <String>[];
      for (var i = 0; i < args.length; i++) {
        if (args[i] == '--max-steps') {
          i++;
          continue;
        }
        if (args[i] == '--resume') continue;
        planGoalParts.add(args[i]);
      }
      final planStatePath = p.join(rt.dataDir, 'plan_state.json');
      PlanExecuteState? planResumeState;
      if (planResume) {
        final stateFile = File(planStatePath);
        if (!stateFile.existsSync()) {
          stderr.writeln(
              'plan --resume: tidak ada plan tersimpan di $planStatePath');
          exitCode = 2;
          return;
        }
        final state = PlanExecuteState.tryDecode(stateFile.readAsStringSync());
        if (state == null) {
          stderr.writeln(
              'plan --resume: state korup atau tidak valid (hapus file untuk '
              'mulai plan baru)');
          exitCode = 2;
          return;
        }
        if (state.isComplete) {
          emit(state.toJson(), 'plan --resume: semua langkah sudah selesai');
          try {
            stateFile.deleteSync();
          } catch (_) {} // best-effort: state selesai boleh tertinggal
          return;
        }
        planResumeState = state;
      }
      final planGoal =
          planResumeState?.goal ?? planGoalParts.join(' ').trim();
      if (planGoal.isEmpty || planGoal.length > 4000) {
        stderr.writeln(
            'plan membutuhkan <goal> (1..4000 karakter): '
            'tiko plan "tujuan" [--max-steps N]');
        exitCode = 2;
        return;
      }
      final planProvider = rt.providers[rt.config.defaultProvider];
      if (planProvider == null) {
        stderr.writeln(
            'provider default tidak tersedia: ${rt.config.defaultProvider} — '
            'jalankan tiko setup');
        exitCode = 1;
        return;
      }
      final planOrchestrator = PlanExecuteOrchestrator(
        llm: planProvider,
        maxSteps: planMaxSteps,
        loopFactory: () => (m, session) async {
          final res = await rt.chatWithStatus(
            m.text,
            sessionId: session.id,
            channel: 'plan',
            userKey: session.userKey,
          );
          return res.text;
        },
      );
      final planSession = Session(
        id: 'plan-${DateTime.now().millisecondsSinceEpoch}',
        channel: 'cli',
        userKey: 'plan',
      );
      // Durable state: snapshot plan ditulis setiap kali state berubah
      // (setelah plan dibuat + setelah tiap langkah) agar `tiko plan
      // --resume` bisa melanjutkan tanpa plan ulang.
      PlanExecuteState? planLastState;
      final planSummary = await planOrchestrator.run(
        goal: planGoal,
        session: planSession,
        reply: (m, text) async => emit({'plan_reply': text}, text),
        resumeState: planResumeState,
        onStateChange: (state) {
          planLastState = state;
          try {
            File(planStatePath).writeAsStringSync(state.encode());
          } catch (_) {} // best-effort: kegagalan persist tidak menghentikan eksekusi
        },
      );
      if (planLastState != null && planLastState!.isComplete) {
        try {
          File(planStatePath).deleteSync();
        } catch (_) {} // best-effort: state selesai boleh tertinggal
      }
      exitCode = planSummary.isEmpty ? 1 : 0;
      return;

    case 'bench':
      // Benchmark function-calling deterministik (class BFCL): scoring exact
      // + loose order-insensitive, dataset bawaan 15 kasus read-only atau
      // file JSON via --dataset. Caller default heuristic (tanpa LLM, CI
      // aman); --llm memakai provider default via runtime chat.
      final benchArgs = List<String>.of(args);
      final benchDatasetPath = optValue(benchArgs, '--dataset');
      ToolCallDataset benchDataset;
      try {
        benchDataset = benchDatasetPath == null
            ? builtInToolCallDataset()
            : ToolCallDataset.decode(
                File(benchDatasetPath.trim()).readAsStringSync(),
              );
      } catch (e) {
        stderr.writeln('dataset bench tidak valid: $e');
        exitCode = 2;
        return;
      }
      final useLlm = benchArgs.contains('--llm');
      if (useLlm) {
        final benchProvider = rt.providers[rt.config.defaultProvider];
        if (benchProvider == null) {
          stderr.writeln(
              'provider default tidak tersedia: ${rt.config.defaultProvider} — '
              'jalankan tiko setup, atau jalankan tanpa --llm');
          exitCode = 1;
          return;
        }
        var benchSeq = 0;
        Future<List<ToolInvocation>> benchLlmCaller(ToolCallCase c) async {
          final prompt = StringBuffer()
            ..writeln('Daftar tool tersedia (JSON):')
            ..writeln(jsonEncode(c.tools))
            ..writeln('Pertanyaan: ${c.question}')
            ..writeln(
                'Jawab HANYA array JSON pemanggilan tool, tanpa teks lain, '
                'bentuk [{"name": "...", "arguments": {...}}]; '
                'array kosong [] bila tidak perlu tool.');
          final res = await rt.chatWithStatus(
            prompt.toString(),
            sessionId: 'bench-${DateTime.now().millisecondsSinceEpoch}-${benchSeq++}',
            channel: 'bench',
            userKey: 'bench',
          );
          final text = res.text;
          final start = text.indexOf('[');
          final end = text.lastIndexOf(']');
          if (start < 0 || end <= start) {
            throw FormatException('LLM tidak mengembalikan array JSON: $text');
          }
          final decoded = jsonDecode(text.substring(start, end + 1));
          if (decoded is! List) {
            throw const FormatException('payload bukan array');
          }
          return [
            for (final item in decoded)
              item is Map
                  ? ToolInvocation.fromJson(
                      Map<String, dynamic>.from(item),
                    )
                  : ToolInvocation(name: item.toString()),
          ];
        }
        final llmReport = await runToolCallEval(
          dataset: benchDataset,
          caller: benchLlmCaller,
        );
        emit(
          llmReport.toJson(),
          'bench (llm): ${llmReport.passedCount}/${llmReport.total} lulus, '
          'exact ${llmReport.passedExact}',
        );
        exitCode = llmReport.passedCount == llmReport.total ? 0 : 1;
        return;
      }
      final benchReport = await runToolCallEval(
        dataset: benchDataset,
        caller: const HeuristicToolCallCaller().call,
      );
      emit(
        benchReport.toJson(),
        'bench (heuristic): ${benchReport.passedCount}/${benchReport.total} '
        'lulus, exact ${benchReport.passedExact}',
      );
      exitCode = benchReport.passedCount == benchReport.total ? 0 : 1;
      return;

    case 'batch':
      // P5 Hermes-parity: batch processing + trajektori export.
      if (args.isEmpty) {
        stderr.writeln('subcommand batch wajib: run | export');
        exitCode = 2;
        return;
      }
      final batchSub = args.first;
      final batchArgs = args.skip(1).toList();
      if (batchSub == 'run') {
        final tasksPath = optValue(batchArgs, '--tasks');
        if (tasksPath == null || tasksPath.trim().isEmpty) {
          stderr.writeln('batch run membutuhkan --tasks <file.jsonl>');
          exitCode = 2;
          return;
        }
        final tasksFile = File(tasksPath);
        if (!tasksFile.existsSync()) {
          stderr.writeln('file tasks tidak ditemukan: $tasksPath');
          exitCode = 2;
          return;
        }
        final rawLabel = optValue(batchArgs, '--label')?.trim() ?? '';
        final label = (rawLabel.isNotEmpty
                ? rawLabel
                : p.basenameWithoutExtension(tasksPath))
            .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
        final concurrencyRaw = optValue(batchArgs, '--concurrency');
        var concurrency = 1;
        if (concurrencyRaw != null) {
          concurrency = int.tryParse(concurrencyRaw) ?? -1;
          if (concurrency < 1 || concurrency > maxConcurrency) {
            stderr.writeln('--concurrency harus 1..$maxConcurrency');
            exitCode = 2;
            return;
          }
        }
        final List<BatchTaskSpec> specs;
        try {
          specs = parseBatchTasksJsonl(tasksFile.readAsStringSync());
        } on FormatException catch (e) {
          stderr.writeln('tasks JSONL tidak valid: ${e.message}');
          exitCode = 2;
          return;
        }
        final outcome = await runBatch(
          specs: specs,
          label: label,
          concurrency: concurrency,
          logger: TrajectoryLogger(
            directory: p.join(rt.dataDir, 'trajectories'),
          ),
          executor: (spec, sessionId) async {
            final sw = Stopwatch()..start();
            final res = await rt.chatWithStatus(
              spec.prompt,
              sessionId: sessionId,
              channel: 'batch',
              userKey: 'batch',
            );
            sw.stop();
            return (
              output: res.text,
              tools: [for (final t in res.toolCallTraces) t.name],
              success: res.success,
              latencyMs: sw.elapsedMilliseconds,
              tokensUsed: res.tokensUsed,
            );
          },
        );
        final report = buildBatchReport(
          label: label,
          concurrency: concurrency,
          outcome: outcome,
        );
        final artifact = batchArtifactPath(dataDir: rt.dataDir, label: label);
        Directory(p.dirname(artifact)).createSync(recursive: true);
        File(artifact).writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(report),
        );
        emit(report, 'batch: ${specs.length} task, laporan disimpan di $artifact');
        return;
      }
      if (batchSub == 'export') {
        final outPath = optValue(batchArgs, '--out');
        if (outPath == null || outPath.trim().isEmpty) {
          stderr.writeln('batch export membutuhkan --out <file.jsonl>');
          exitCode = 2;
          return;
        }
        if (File(outPath).existsSync()) {
          stderr.writeln(
              'file output sudah ada; pilih nama lain agar data lama tidak tertimpa: $outPath');
          exitCode = 2;
          return;
        }
        final sharegpt = hasFlag(batchArgs, '--sharegpt');
        final redact = !hasFlag(batchArgs, '--no-redact');
        final exclude = <String>{
          for (var i = 0; i < batchArgs.length; i++)
            if (batchArgs[i] == '--exclude-session' &&
                i + 1 < batchArgs.length)
              batchArgs[i + 1],
        };
        final logger = TrajectoryLogger(
          directory: p.join(rt.dataDir, 'trajectories'),
        );
        final count = sharegpt
            ? await logger.exportShareGpt(
                outputPath: outPath,
                excludeSessions: exclude,
                redactSecrets: redact,
              )
            : await logger.exportForTraining(
                outputPath: outPath,
                excludeSessions: exclude,
                redactSecrets: redact,
              );
        final format = sharegpt ? 'sharegpt' : 'jsonl';
        emit(
          {
            'ok': true,
            'exported': count,
            'out': outPath,
            'format': format,
            'redact': redact,
          },
          'batch export: $count entri ditulis ke $outPath '
              '($format${redact ? '' : ', tanpa redaksi'})',
        );
        return;
      }
      stderr.writeln("subcommand batch tidak dikenal: '$batchSub' (run | export)");
      exitCode = 2;
      return;

    case 'governance':
      await _governanceCommand(rt.governance, args, emit);
      return;

    case 'training':
      // docs/20 §6 — pipeline dataset training AI lokal (consent + build
      // + unlearn). Fail-closed: butuh training_data.enabled=true DAN
      // consent scope 'chat'.
      if (args.isEmpty) {
        stderr.writeln(
            'subcommand training wajib: consent | build | cycle | validate | induce-workflows | unlearn');
        exitCode = 2;
        return;
      }
      final trainingSub = args.first;
      final trainingArgs = args.skip(1).toList();
      final trainingConsent = TrainingConsentLedger(
        path: p.join(rt.dataDir, 'training_consent.json'),
      );
      await trainingConsent.load();
      if (trainingSub == 'consent') {
        final action = trainingArgs.isNotEmpty ? trainingArgs.first : '';
        final rest = trainingArgs.skip(1).toList();
        if (action == 'status') {
          emit(
            trainingConsent.status(),
            'training consent (${trainingConsent.path})',
          );
          return;
        }
        if (action == 'grant' || action == 'revoke') {
          final scope = rest.isNotEmpty ? rest.first.trim() : '';
          if (!TrainingConsentLedger.knownScopes.contains(scope)) {
            stderr.writeln(
                'scope tidak dikenal: "$scope" (valid: ${TrainingConsentLedger.knownScopes.join(', ')})');
            exitCode = 2;
            return;
          }
          final actor = optValue(trainingArgs, '--actor')?.trim() ?? 'user';
          if (action == 'grant') {
            await trainingConsent.grant(scope, actor: actor);
          } else {
            await trainingConsent.revoke(scope, actor: actor);
          }
          emit(
            trainingConsent.status(),
            'training consent: $action "$scope" (actor: $actor)',
          );
          return;
        }
        stderr.writeln(
            "subcommand training consent tidak dikenal: '$action' (grant | revoke | status)");
        exitCode = 2;
        return;
      }
      if (trainingSub == 'build') {
        final outPath = optValue(trainingArgs, '--out');
        if (outPath == null || outPath.trim().isEmpty) {
          stderr.writeln('training build membutuhkan --out <file.jsonl>');
          exitCode = 2;
          return;
        }
        if (File(outPath).existsSync()) {
          stderr.writeln(
              'file output sudah ada; pilih nama lain agar data lama tidak tertimpa: $outPath');
          exitCode = 2;
          return;
        }
        final fmt =
            (optValue(trainingArgs, '--format') ?? rt.config.trainingData.format)
                .trim();
        if (fmt != 'messages' &&
            fmt != 'sharegpt' &&
            fmt != 'dpo' &&
            fmt != 'text') {
          stderr.writeln(
              '--format tidak valid: "$fmt" (messages | sharegpt | dpo | text)');
          exitCode = 2;
          return;
        }
        var minQuality = rt.config.trainingData.minQuality;
        final minQRaw = optValue(trainingArgs, '--min-quality');
        if (minQRaw != null) {
          final parsed = int.tryParse(minQRaw);
          if (parsed == null || parsed < 0 || parsed > 100) {
            stderr.writeln('--min-quality harus bilangan 0..100');
            exitCode = 2;
            return;
          }
          minQuality = parsed;
        }
        final exclude = <String>{
          for (var i = 0; i < trainingArgs.length; i++)
            if (trainingArgs[i] == '--exclude-session' &&
                i + 1 < trainingArgs.length)
              trainingArgs[i + 1],
        };
        final files = <String>[
          for (var i = 0; i < trainingArgs.length; i++)
            if (trainingArgs[i] == '--file' && i + 1 < trainingArgs.length)
              trainingArgs[i + 1],
        ];
        final feedbackLedger = optValue(trainingArgs, '--feedback-ledger') ??
            p.join(rt.dataDir, 'evolution', 'ledger.jsonl');
        var fileChunkChars = 800;
        final chunkRaw = optValue(trainingArgs, '--file-chunk');
        if (chunkRaw != null) {
          final parsed = int.tryParse(chunkRaw);
          if (parsed == null || parsed < 100 || parsed > 8000) {
            stderr.writeln('--file-chunk harus bilangan 100..8000');
            exitCode = 2;
            return;
          }
          fileChunkChars = parsed;
        }
        try {
          final result = await TrainingDatasetBuilder(
            trajectoryDir: p.join(rt.dataDir, 'trajectories'),
            outPath: outPath,
            consent: trainingConsent,
            configEnabled: rt.config.trainingData.enabled,
            format: fmt,
            minQuality: minQuality,
            includeFailures: hasFlag(trainingArgs, '--include-failures') ||
                rt.config.trainingData.includeFailures,
            excludeSessions: exclude,
            evolutionLedgerPath: feedbackLedger,
            memoryFactsPath: p.join(rt.dataDir, 'facts.json'),
            includeMemory: hasFlag(trainingArgs, '--include-memory'),
            filePaths: files,
            fileChunkChars: fileChunkChars,
            sensitive: hasFlag(trainingArgs, '--sensitive'),
            judgePair: hasFlag(trainingArgs, '--judge')
                ? _trainingPairJudge(rt)
                : null,
          ).build();
          final counts = result.counts;
          emit(
            result.toJson(),
            'training build: ${counts['written']} baris '
                '(baca ${counts['read']}, kualitas ≥ $minQuality: '
                '${counts['afterQuality']}${fmt == 'dpo' ? ', feedback: ${counts['feedback_pairs']}' : ''}) → $outPath',
          );
        } on ArgumentError catch (e) {
          stderr.writeln('training build ditolak: ${e.message}');
          exitCode = 2;
        }
        return;
      }
      if (trainingSub == 'cycle') {
        // V2 otonomi — orkestrasi satu-perintah docs/21 §3: build → baseline
        // eval suite → trainer eksternal (opsional, --yes) → laporan + langkah
        // gerbang. Tidak ada algoritma baru; semua gerbang fail-closed lama.
        final cycleArgs = parseTrainingCycleArgs(
          trainingArgs,
          onUnknown: (m) => stderr.writeln('[tiko training cycle] $m'),
        );
        if (cycleArgs == null) {
          stderr.writeln(
              'training cycle [--out FILE] [--format F] [--min-quality N] '
              '[--include-failures] [--label L] [--swebench P] [--apibank P] '
              '[--rag P] [--trainer-cmd "..."] [--yes]');
          exitCode = 2;
          return;
        }
        final trainerArgv = cycleArgs.trainerCmd == null
            ? null
            : splitTrainerCmd(cycleArgs.trainerCmd!);
        final cycleResult = await runTrainingCycle(
          dataDir: rt.dataDir,
          outPath: cycleArgs.outPath,
          trainerArgv: trainerArgv,
          trainerConfirmed: cycleArgs.yes,
          buildDataset: (outPath) async {
            if (File(outPath).existsSync()) {
              throw ArgumentError('file output sudah ada: $outPath');
            }
            final result = await TrainingDatasetBuilder(
              trajectoryDir: p.join(rt.dataDir, 'trajectories'),
              outPath: outPath,
              consent: trainingConsent,
              configEnabled: rt.config.trainingData.enabled,
              format: cycleArgs.format ?? rt.config.trainingData.format,
              minQuality:
                  cycleArgs.minQuality ?? rt.config.trainingData.minQuality,
              includeFailures: cycleArgs.includeFailures ||
                  rt.config.trainingData.includeFailures,
              evolutionLedgerPath:
                  p.join(rt.dataDir, 'evolution', 'ledger.jsonl'),
              memoryFactsPath: p.join(rt.dataDir, 'facts.json'),
            ).build();
            return result.toJson();
          },
          runSuite: () async {
            final rep = await const BenchmarkSuite().run(
              rt,
              BenchmarkSuiteConfig(
                label: cycleArgs.label ?? 'training-cycle',
                swebenchDatasetPath: cycleArgs.swebenchPath,
                apibankJsonlPath: cycleArgs.apibankPath,
                ragFixturePath: cycleArgs.ragPath,
              ),
            );
            return rep.toJson();
          },
          onLog: (line) => stdout.writeln(line),
        );
        emit(
          cycleResult.toJson(),
          cycleResult.ok
              ? 'training cycle selesai${cycleResult.trainerRan ? ' (trainer exit 0)' : ''}.'
              : 'training cycle gagal: ${cycleResult.error}',
        );
        if (!cycleResult.ok) exitCode = 1;
        return;
      }
      if (trainingSub == 'induce-workflows') {
        // docs/21 §2.9 (T5) — induksi workflow deterministik dari trayektori
        // sukses. Output hanya kandidat untuk direview: tidak pernah
        // mendaftarkan/menjalankan workflow otomatis.
        final outPath = optValue(trainingArgs, '--out');
        if (outPath == null || outPath.trim().isEmpty) {
          stderr
              .writeln('training induce-workflows membutuhkan --out <file.jsonl>');
          exitCode = 2;
          return;
        }
        if (File(outPath).existsSync()) {
          stderr.writeln(
              'file output sudah ada; pilih nama lain agar kandidat lama tidak tertimpa: $outPath');
          exitCode = 2;
          return;
        }
        var minOccurrences = 3;
        final minOccRaw = optValue(trainingArgs, '--min-occurrences');
        if (minOccRaw != null) {
          final parsed = int.tryParse(minOccRaw);
          if (parsed == null || parsed < 2 || parsed > 1000) {
            stderr.writeln('--min-occurrences harus bilangan 2..1000');
            exitCode = 2;
            return;
          }
          minOccurrences = parsed;
        }
        var maxCandidates = 20;
        final maxCandRaw = optValue(trainingArgs, '--max-candidates');
        if (maxCandRaw != null) {
          final parsed = int.tryParse(maxCandRaw);
          if (parsed == null || parsed < 1 || parsed > 100) {
            stderr.writeln('--max-candidates harus bilangan 1..100');
            exitCode = 2;
            return;
          }
          maxCandidates = parsed;
        }
        try {
          final inducer = WorkflowInducer(
            trajectoryDir: p.join(rt.dataDir, 'trajectories'),
            consent: trainingConsent,
            configEnabled: rt.config.trainingData.enabled,
            minOccurrences: minOccurrences,
            maxCandidates: maxCandidates,
          );
          final result = await inducer.induce();
          final candidates = result['candidates'] as List<dynamic>;
          final sink = File(outPath).openWrite(mode: FileMode.write);
          for (final c in candidates) {
            sink.writeln(jsonEncode(c));
          }
          await sink.flush();
          await sink.close();
          final skillDir = optValue(trainingArgs, '--emit-skill-md');
          var skillsWritten = 0;
          if (skillDir != null && skillDir.trim().isNotEmpty) {
            skillsWritten = inducer.emitSkillDrafts(skillDir.trim(), candidates);
          }
          emit({
            ...result,
            'out': outPath,
            'skill_drafts_written': skillsWritten,
            if (skillDir != null && skillDir.trim().isNotEmpty)
              'skill_drafts_dir': skillDir,
          }, 'training induce-workflows: ${candidates.length} kandidat '
              '(baca ${result['entries_read']}, ditambang ${result['entries_mined']}) '
              '→ $outPath${skillsWritten > 0 ? ', $skillsWritten draft SKILL.md → $skillDir' : ''}');
        } on ArgumentError catch (e) {
          stderr.writeln('training induce-workflows ditolak: ${e.message}');
          exitCode = 2;
        }
        return;
      }
      if (trainingSub == 'validate') {
        // docs/21 §6.2 dogfood — validasi dataset terhadap ekspektasi
        // trainer eksternal (skema per format + manifest sha256/counts).
        final dataset = optValue(trainingArgs, '--dataset');
        if (dataset == null || dataset.trim().isEmpty) {
          stderr.writeln('training validate membutuhkan --dataset <file.jsonl>');
          exitCode = 2;
          return;
        }
        final fmtOpt = optValue(trainingArgs, '--format')?.trim() ?? '';
        if (fmtOpt.isNotEmpty &&
            !TrainingDatasetValidator.knownFormats.contains(fmtOpt)) {
          stderr.writeln(
              '--format tidak valid: "$fmtOpt" (messages | sharegpt | dpo | text)');
          exitCode = 2;
          return;
        }
        final manifestOpt = optValue(trainingArgs, '--manifest')?.trim();
        final report = await TrainingDatasetValidator(
          datasetPath: dataset.trim(),
          manifestPath:
              (manifestOpt == null || manifestOpt.isEmpty) ? null : manifestOpt,
          format: fmtOpt.isEmpty ? null : fmtOpt,
        ).validate();
        emit(
          report,
          'training validate: ${report['lines']} baris format "${report['format']}" — '
              '${report['ok'] == true ? 'VALID' : 'TIDAK VALID'} '
              '(error: ${(report['errors'] as List).length}, '
              'peringatan: ${(report['warnings'] as List).length})',
        );
        if (report['ok'] != true) exitCode = 1;
        return;
      }
      if (trainingSub == 'unlearn') {
        final scope = optValue(trainingArgs, '--scope')?.trim() ?? '';
        if (!TrainingConsentLedger.knownScopes.contains(scope)) {
          stderr.writeln(
              '--scope tidak dikenal: "$scope" (valid: ${TrainingConsentLedger.knownScopes.join(', ')})');
          exitCode = 2;
          return;
        }
        final dataset = optValue(trainingArgs, '--dataset');
        if (dataset == null || dataset.trim().isEmpty) {
          stderr.writeln('training unlearn membutuhkan --dataset <file.jsonl>');
          exitCode = 2;
          return;
        }
        final actor = optValue(trainingArgs, '--actor')?.trim() ?? 'user';
        final result = await TrainingUnlearning.unlearn(
          ledger: trainingConsent,
          datasetPath: dataset,
          scope: scope,
          actor: actor,
        );
        emit(
          result,
          'training unlearn: scope "$scope" → ${result['action']} '
              '(jejak: ${result['audit_log']})',
        );
        return;
      }
      stderr.writeln(
          "subcommand training tidak dikenal: '$trainingSub' (consent | build | validate | induce-workflows | unlearn)");
      exitCode = 2;
      return;

    case 'acp':
      // ACP (Agent Client Protocol) agent side over stdio: IDEs that speak
      // ACP (Zed, VS Code extensions) drive the agent through JSON-RPC 2.0.
      final acp = AcpAgent(
        handler: (sid, prompt) => rt.chat(
          prompt,
          sessionId: 'acp:$sid',
          channel: 'acp',
        ),
        sessionLoader: (sid) async {
          final key = 'acp:$sid';
          final all = await rt.sessions.list();
          if (!all.any((s) => s.id == key)) return null;
          final recent = await rt.sessions.recent(key, limit: 50);
          return [
            for (final m in recent)
              if (m.role == 'user' || m.role == 'assistant')
                AcpHistoryEntry(role: m.role, text: m.content),
          ];
        },
      );
      await acp.serve();
      return;

    case 'context':
      // A.1: tampilkan project context file yang aktif untuk turn berikut.
      final proj = resolveProjectContextFile(workspaceRoot: rt.workspace);
      if (proj == null) {
        final names = kProjectContextCandidates.join(' | ');
        stdout.writeln(
          'Tidak ada project context file. Buat salah satu: $names '
          'di root workspace (${rt.workspace}) — isi otomatis masuk system '
          'prompt setiap turn (batas 12.000 karakter).',
        );
        return;
      }
      if (jsonOut) {
        emit({
          'ok': true,
          'file': proj.fileName,
          'path': proj.filePath,
          'chars': proj.content.length,
          'truncated': proj.truncated,
        }, 'project context: ${proj.fileName}');
        return;
      }
      stdout.writeln(
        'Project context aktif: ${proj.fileName} (${proj.filePath}, '
        '${proj.content.length} karakter${proj.truncated ? ', dipotong ke 12.000' : ''})',
      );
      stdout.writeln(proj.content);
      return;

    case 'code-index':
      // S22 — indeks kode semantik persisten untuk pencarian hybrid
      // BM25 + cosine embedding. Read-only terhadap workspace.
      final ciArgs = args.toList();
      final ciSub = ciArgs.isEmpty ? 'status' : ciArgs.first.toLowerCase();
      final ciIndexer = rt.semanticCodeIndex;
      if (ciIndexer == null) {
        stderr.writeln(
            'code-index dinonaktifkan via `code.index.enabled: false`');
        exitCode = 2;
        return;
      }
      String? ciOpt(String key) => optValue(ciArgs, key);
      switch (ciSub) {
        case 'status':
          final st = await ciIndexer.status(deep: ciArgs.contains('--deep'));
          emit(st, 'code-index: ${st['files']} file / ${st['chunks']} chunk '
              '(${st['embedder'] ?? 'belum dibangun'})');
        case 'build':
          final st = await ciIndexer.refresh(
            deadline:
                Duration(seconds: int.tryParse(ciOpt('--deadline') ?? '') ?? 120),
          );
          emit(st, 'code-index build: ${st['chunks']} chunk dari '
              '${st['files']} file (partial: ${st['partial']})');
          exitCode = 0;
        case 'search':
          final positional =
              ciArgs.skip(1).where((a) => !a.startsWith('--')).toList();
          final query = (ciOpt('--query') ??
                  (positional.isEmpty
                      ? ''
                      : positional.length == 1
                          ? positional.first
                          : positional.join(' ')))
              .trim();
          if (query.isEmpty || query.length > 256) {
            stderr.writeln('code-index search membutuhkan query (1..256 kar.)');
            exitCode = 2;
            return;
          }
          final limit =
              (int.tryParse(ciOpt('--limit') ?? '') ?? 10).clamp(1, 30);
          if (!ciIndexer.built) {
            final built = await ciIndexer.refresh(
                deadline: const Duration(seconds: 120));
            if ((built['chunks'] as int? ?? 0) == 0) {
              emit({
                'query': query,
                'embedder': ciIndexer.embedderLabel,
                'results': const [],
              }, 'tidak ada file kode untuk diindeks');
              return;
            }
          }
          final hits = await ciIndexer.search(
            query,
            pathPrefix: ciOpt('--path') ?? '.',
            limit: limit,
          );
          if (hits.isEmpty) {
            emit({
              'query': query,
              'embedder': ciIndexer.embedderLabel,
              'results': const [],
            }, 'tidak ada hasil untuk "$query"');
            return;
          }
          final results = hits.map((h) => <String, dynamic>{
            'path': h.chunk.relPath,
            'start': h.chunk.start,
            'end': h.chunk.end,
            'mode': h.hybrid ? 'hybrid' : 'bm25',
            'rrf': double.parse((h.score).toStringAsFixed(4)),
            'cosine': double.parse((h.cosineSim).toStringAsFixed(4)),
            'snippet': h.chunk.snippet.take(3).toList(),
          }).toList();
          emit({
            'query': query,
            'embedder': ciIndexer.embedderLabel,
            'results': results,
          }, 'code-index: ${hits.length} hasil');
          if (!jsonOut) {
            for (final h in hits) {
              stdout.writeln(
                  '${h.chunk.relPath}:${h.chunk.start}-${h.chunk.end} '
                  '(${h.hybrid ? 'hybrid' : 'bm25'})');
              for (final line in h.chunk.snippet.take(3)) {
                stdout.writeln('  $line');
              }
            }
          }
        default:
          stderr.writeln(
              'code-index status|build|search "query" [--path P] [--limit N] [--deep] [--deadline D]');
          exitCode = 2;
      }
      return;

    case 'fix':
      // Fase B — loop coding/debugging otomatis: tugas → edit → verify
      // objektif → umpan balik error → selesai/terbatas iterasi.
      final positional = <String>[];
      String? verifyCmd;
      var iters = 3;
      for (var i = 0; i < args.length; i++) {
        if (args[i] == '--verify') {
          if (i + 1 >= args.length) {
            stderr.writeln('--verify butuh nilai perintah');
            exitCode = 2;
            return;
          }
          verifyCmd = args[++i];
        } else if (args[i] == '--iter') {
          if (i + 1 >= args.length) {
            stderr.writeln('--iter butuh angka');
            exitCode = 2;
            return;
          }
          iters = int.tryParse(args[++i]) ?? -1;
          if (iters < 1 || iters > 8) {
            stderr.writeln('--iter harus 1..8');
            exitCode = 2;
            return;
          }
        } else {
          positional.add(args[i]);
        }
      }
      final task = positional.join(' ').trim();
      if (task.isEmpty) {
        stderr.writeln('pemakaian: tiko fix "<tugas>" --verify "<perintah>" [--iter 1-8]');
        stderr.writeln('contoh: tiko fix "rapikan lib/src/a.dart" --verify "dart analyze"');
        exitCode = 2;
        return;
      }
      final vcmd = (verifyCmd ?? '').trim();
      if (vcmd.isEmpty) {
        stderr.writeln('--verify wajib (gate objektif): tanpa perintah verifikasi, loop '
            'tidak jujur menyatakan sukses. contoh: --verify "dart analyze"');
        exitCode = 2;
        return;
      }
      if (!jsonOut) {
        stdout.writeln('Mulai loop fix ($iters iterasi maks) — gate: $vcmd');
        stdout.writeln('Checkpoint dibuat sebelum edit pertama (.tiko/checkpoints).');
      }
      final fixRes = await rt.runCodeFixLoop(
        task: task,
        verifyCommand: vcmd,
        maxIterations: iters,
        onToolStart: jsonOut
            ? null
            : (tool) => stdout.writeln('[tool] $tool …'),
      );
      emit(fixRes.toJson(), fixRes.success
          ? 'OK: ${fixRes.summary}'
          : 'GAGAL: ${fixRes.summary}');
      exitCode = fixRes.success ? 0 : 1;
      return;

    case 'team':
      // Fase C — orkestra bot team: plan → DAG paralel → sintesis → review
      // → gate verifikasi opsional. Tim tersimpan di data/teams/<id>.json.
      final sub = args.isEmpty ? 'help' : args.first.trim();
      final teamArgs = args.skip(1).toList();
      Future<void> helpTeam() async {
        stderr.writeln(
          "pemakaian: tiko team list | show <id> | delete <id> | "
          "save <id> --name N --member '<json>' ... | "
          'run "<tujuan>" [--team ID] [--verify "<cmd>"] [--concurrency N]',
        );
        exitCode = 2;
      }
      switch (sub) {
        case 'list':
          final saved = rt.botTeamStore.list();
          if (jsonOut) {
            emit({
              'teams': [for (final t in saved) t.toJson()],
              'builtin_members':
                  [for (final m in AgentTeamTool.defaultRegistry.all) m.id],
            }, '');
          } else if (saved.isEmpty) {
            stdout.writeln(
              "Belum ada tim tersimpan. Tim bawaan tersedia always-on: "
              '${AgentTeamTool.defaultRegistry.all.map((m) => m.id).join(', ')} '
              "(id per node). Simpan tim: tiko team save <id> --name N "
              "--member '<json>'.",
            );
          } else {
            for (final t in saved) {
              stdout.writeln(
                '${t.id.padRight(20)} ${t.name} '
                '(${t.members.length} anggota: '
                '${t.members.map((m) => m.id).join(', ')})',
              );
            }
          }
          return;
        case 'show':
          final id = teamArgs.isEmpty ? '' : teamArgs.first.trim();
          final doc = id.isEmpty ? null : rt.botTeamStore.get(id);
          if (doc == null) {
            emit(
              {'ok': false, 'error': 'team "$id" tidak ditemukan'},
              'Tim "$id" tidak ditemukan.');
            exitCode = 1;
            return;
          }
          emit(doc.toJson(),
              const JsonEncoder.withIndent('  ').convert(doc.toJson()));
          return;
        case 'delete':
          final id = teamArgs.isEmpty ? '' : teamArgs.first.trim();
          if (id.isEmpty) {
            stderr.writeln('pemakaian: tiko team delete <id>');
            exitCode = 2;
            return;
          }
          final removed = await rt.botTeamStore.delete(id);
          emit(
            {'ok': removed, 'id': id},
            removed ? 'Tim "$id" dihapus.' : 'Tim "$id" tidak ditemukan.');
          exitCode = removed ? 0 : 1;
          return;
        case 'save':
          final id = teamArgs.isEmpty ? '' : teamArgs.first.trim();
          if (id.isEmpty || !BotTeamDoc.isValidId(id)) {
            stderr.writeln(
              'id tim harus cocok [a-z0-9][a-z0-9_-]{0,63}');
            exitCode = 2;
            return;
          }
          String? name;
          var desc = '';
          final memberJsons = <String>[];
          for (var i = 0; i < teamArgs.length; i++) {
            if (teamArgs[i] == '--name' && i + 1 < teamArgs.length) {
              name = teamArgs[++i];
            } else if (teamArgs[i] == '--desc' && i + 1 < teamArgs.length) {
              desc = teamArgs[++i];
            } else if (teamArgs[i] == '--member' &&
                i + 1 < teamArgs.length) {
              memberJsons.add(teamArgs[++i]);
            }
          }
          if ((name ?? '').trim().isEmpty || memberJsons.isEmpty) {
            stderr.writeln(
              '--name dan minimal satu --member wajib. contoh member: '
              '{"id":"coder","prompt":"Kamu coder ...","tools":'
              '["read_file","write_file","patch_file"],"max_turns":6}');
            exitCode = 2;
            return;
          }
          final members = <AgentSpec>[];
          for (final raw in memberJsons) {
            try {
              final map = jsonDecode(raw);
              if (map is! Map) {
                stderr.writeln('member harus objek JSON: $raw');
                exitCode = 2;
                return;
              }
              final m = Map<String, dynamic>.from(map);
              m['system_prompt'] ??= m.remove('prompt');
              m['tool_allowlist'] ??= m.remove('tools');
              m['model_tier'] ??= m.remove('tier');
              m['max_turns'] ??= m.remove('max_turns');
              final spec = AgentSpec.fromJson(m);
              if (spec.id.trim().isEmpty ||
                  spec.systemPrompt.trim().isEmpty) {
                stderr.writeln('member butuh id dan prompt: $raw');
                exitCode = 2;
                return;
              }
              members.add(AgentSpec(
                id: spec.id.trim(),
                role: spec.role,
                systemPrompt: spec.systemPrompt.trim(),
                toolAllowlist: spec.toolAllowlist,
                modelTier: spec.modelTier,
                maxTurns: spec.maxTurns,
              ));
            } on FormatException catch (e) {
              stderr.writeln('member JSON tidak valid: $e');
              exitCode = 2;
              return;
            }
          }
          final savedDoc = await rt.botTeamStore.save(BotTeamDoc(
            id: id,
            name: (name ?? '').trim(),
            description: desc,
            members: members,
          ));
          emit(
            savedDoc.toJson(),
            'Tim "${savedDoc.id}" tersimpan '
            '(${savedDoc.members.length} anggota).');
          return;
        case 'run':
          final goalArgs = <String>[];
          String? runTeam;
          String? runVerify;
          var concurrency = 4;
          for (var i = 0; i < teamArgs.length; i++) {
            if (teamArgs[i] == '--team' && i + 1 < teamArgs.length) {
              runTeam = teamArgs[++i];
            } else if (teamArgs[i] == '--verify' &&
                i + 1 < teamArgs.length) {
              runVerify = teamArgs[++i];
            } else if (teamArgs[i] == '--concurrency' &&
                i + 1 < teamArgs.length) {
              concurrency = int.tryParse(teamArgs[++i]) ?? -1;
              if (concurrency < 1 || concurrency > 8) {
                stderr.writeln('--concurrency harus 1..8');
                exitCode = 2;
                return;
              }
            } else {
              goalArgs.add(teamArgs[i]);
            }
          }
          final goal = goalArgs.join(' ').trim();
          if (goal.isEmpty) {
            stderr.writeln(
              'pemakaian: tiko team run "<tujuan>" [--team ID] '
              '[--verify "<cmd>"] [--concurrency N]');
            exitCode = 2;
            return;
          }
          if (runTeam != null && rt.botTeamStore.get(runTeam) == null) {
            stderr.writeln('tim "$runTeam" tidak ditemukan (tiko team list)');
            exitCode = 2;
            return;
          }
          if (!jsonOut) {
            stdout.writeln(
              'Orkestra tim dimulai${runTeam == null ? '' : ' ($runTeam)'} '
              '— tujuan: $goal');
          }
          final teamRes = await rt.runBotTeam(
            goal: goal,
            teamId: runTeam,
            verifyCommand: (runVerify ?? '').trim().isEmpty
                ? null
                : (runVerify ?? '').trim(),
            maxConcurrency: concurrency,
            onNodeEvent: jsonOut
                ? null
                : (node, agent, starting) => stdout.writeln(
                    starting
                        ? '[team] node $node dimulai oleh $agent …'
                        : '[team] node $node selesai ($agent)',
                  ),
          );
          emit(teamRes.toJson(), teamRes.success
              ? 'OK: ${teamRes.synthesis}'
              : 'GAGAL: ${teamRes.review ?? teamRes.synthesis}');
          exitCode = teamRes.success ? 0 : 1;
          return;
        default:
          await helpTeam();
          return;
      }


    case 'research':
      // Fase D — riset otomatis: run satu kali atau terjadwal via scheduler
      // (job ber-prefix [RISET]); laporan tersimpan di data/research dan
      // tiap run dicerminkan ke papan Kanban data/kanban.json.
      final rSub = args.isEmpty ? 'run' : args.first.trim();
      final rArgs = rSub == 'run' ? args.toList() : args.skip(1).toList();
      Future<void> helpResearch() async {
        stderr.writeln(
          'pemakaian: tiko research "<pertanyaan>" [--concurrency N] | '
          "runs | show <id> | "
          'schedule "<pertanyaan>" --cron "0 8 * * *" [--tz Zona]');
        exitCode = 2;
      }
      switch (rSub) {
        case 'runs':
          final runs = rt.researchRunStore.runs;
          if (jsonOut) {
            emit({
              'runs': [for (final r in runs) r.toJson()],
            }, '');
          } else if (runs.isEmpty) {
            stdout.writeln(
              'Belum ada run riset. Mulai: tiko research "<pertanyaan>" '
              'atau tiko research schedule.');
          } else {
            for (final r in runs) {
              final q = r.question.length > 48
                  ? '${r.question.substring(0, 47)}…'
                  : r.question;
              stdout.writeln(
                '${r.runId.padRight(14)} ${r.status.padRight(7)} '
                '${r.finishedAt.toLocal().toIso8601String()} $q');
            }
          }
          return;
        case 'show':
          final id = rArgs.isEmpty ? '' : rArgs.first.trim();
          final record = id.isEmpty ? null : rt.researchRunStore.get(id);
          if (record == null) {
            emit({'ok': false, 'error': 'run "$id" tidak ditemukan'},
                'Run riset "$id" tidak ditemukan (tiko research runs).');
            exitCode = 1;
            return;
          }
          final report =
              await rt.researchRunStore.readReport(record.reportName);
          emit(record.toJson(),
              report ?? '(laporan tidak ditemukan)');
          return;
        case 'schedule':
          final qArgs = <String>[];
          String? cron;
          String? tz;
          for (var i = 0; i < rArgs.length; i++) {
            if (rArgs[i] == '--cron' && i + 1 < rArgs.length) {
              cron = rArgs[++i];
            } else if (rArgs[i] == '--tz' && i + 1 < rArgs.length) {
              tz = rArgs[++i];
            } else {
              qArgs.add(rArgs[i]);
            }
          }
          final question = qArgs.join(' ').trim();
          if (question.isEmpty || (cron ?? '').trim().isEmpty) {
            stderr.writeln(
              'pemakaian: tiko research schedule "<pertanyaan>" '
              '--cron "0 8 * * *" [--tz Asia/Jakarta]');
            exitCode = 2;
            return;
          }
          try {
            final job = await rt.scheduleResearch(
              question: question,
              cron: cron!,
              timezone: (tz ?? '').trim().isEmpty ? 'UTC' : tz!.trim(),
            );
            emit(job.toJson(),
              'Riset terjadwal job=${job.id} cron=${job.cron} '
              'tz=${job.timezone} next=${job.nextRun.toIso8601String()}');
          } catch (e) {
            emit({'ok': false, 'error': '$e'}, 'Gagal membuat job riset: $e');
            exitCode = 1;
          }
          return;
        case 'jobs':
          final jobs = rt.researchJobs();
          if (jsonOut) {
            emit({
              'jobs': [for (final j in jobs) j.toJson()],
            }, '');
          } else if (jobs.isEmpty) {
            stdout.writeln(
              'Belum ada riset terjadwal. tiko research schedule '
              '"<pertanyaan>" --cron "0 8 * * *".');
          } else {
            for (final j in jobs) {
              stdout.writeln(
                '${j.id.padRight(14)} ${j.enabled ? "ON " : "OFF"} '
                '${j.cron} tz=${j.timezone} '
                'next=${j.nextRun.toIso8601String()}');
            }
          }
          return;
        case 'run':
        default:
          final qArgs = <String>[];
          var concurrency = 3;
          final scan = rSub == 'run' ? rArgs.skip(1).toList() : rArgs;
          for (var i = 0; i < scan.length; i++) {
            if (scan[i] == '--concurrency' && i + 1 < scan.length) {
              concurrency = int.tryParse(scan[++i]) ?? -1;
              if (concurrency < 1 || concurrency > 4) {
                stderr.writeln('--concurrency harus 1..4');
                exitCode = 2;
                return;
              }
            } else {
              qArgs.add(scan[i]);
            }
          }
          final question = qArgs.join(' ').trim();
          if (question.isEmpty) {
            await helpResearch();
            return;
          }
          if (!jsonOut) {
            stdout.writeln(
              'Riset dimulai (plan → gather → sintesis → review) '
              '— pertanyaan: $question');
          }
          final res = await rt.runResearch(
            question: question,
            maxConcurrency: concurrency,
          );
          emit(res.toJson(),
              res.status == 'ok'
                  ? 'SELESAI ${res.runId} — laporan: '
                      'data/research/reports/${res.reportName}\n'
                      '${res.summary}'
                  : 'GAGAL ${res.runId}: ${res.error}');
          exitCode = res.status == 'ok' ? 0 : 1;
          return;
      }

    case 'mcp':
      // MCP server side (stdio atau Streamable HTTP via --http): AI agent
      // lain (Claude Desktop, Hermes, dll.) mengendalikan Tiko sepenuhnya.
      // Sesi memakai prefix `mcp:` dan channel `mcp` supaya terpisah rapi
      // dari chat CLI/web/gateway lain.
      var mcpHttp = false;
      var mcpPort = 0;
      var mcpHost = '127.0.0.1';
      String? mcpToken;
      for (var i = 0; i < args.length; i++) {
        switch (args[i]) {
          case '--http':
            mcpHttp = true;
          case '--port':
            mcpPort = int.tryParse(args[++i]) ?? 0;
          case '--host':
            mcpHost = args[++i];
          case '--token':
            mcpToken = args[++i];
          default:
            stdout.writeln('flag `tiko mcp` tidak dikenal: ${args[i]}');
            stdout.writeln('mcp [--http] [--port N] [--host H] [--token T]');
            exitCode = 2;
            return;
        }
      }
      final mcpTokenFromEnv = Platform.environment['TIKO_MCP_HTTP_TOKEN'];
      Future<McpToolResult> mcpChat(Map<String, dynamic> args) async {
        final text = (args['text'] as String?)?.trim() ?? '';
        if (text.isEmpty) {
          return const McpToolResult(
            text: 'Parameter wajib `text` kosong atau bukan string.',
            isError: true,
          );
        }
        final sessionKey = (args['session_key'] as String?)?.trim();
        final session =
            (sessionKey == null || sessionKey.isEmpty) ? 'default' : sessionKey;
        final res = await rt.chatWithStatus(
          text,
          sessionId: 'mcp:$session',
          channel: 'mcp',
          userKey: 'mcp',
        );
        final footer = '\n\n[status: ${res.success ? 'ok' : 'error'}; '
            'tool_calls: ${res.toolCallCount}; tokens: ${res.tokensUsed}; '
            'retryable: ${res.retryable}]';
        return McpToolResult(
          text: '${res.text}$footer',
          isError: !res.success,
        );
      }

      Future<McpToolResult> mcpCancel(Map<String, dynamic> args) async {
        final sessionKey = (args['session_key'] as String?)?.trim();
        final session =
            (sessionKey == null || sessionKey.isEmpty) ? 'default' : sessionKey;
        final ok = rt.cancelTurn('mcp:$session');
        return McpToolResult(
          text: ok
              ? 'Sinyal pembatalan dikirim untuk sesi mcp:$session (kooperatif).'
              : 'Tidak ada turn aktif untuk sesi mcp:$session.',
          isError: false,
        );
      }

      String mcpToolsListing() {
        final specs = rt.registry.specs;
        final buf = StringBuffer(
            'Tiko agent punya ${specs.length} tool internal (dieksekusi lewat '
            'agent loop dengan gate approval — bukan eksekusi langsung tanpa '
            'gate):\n');
        for (final s in specs) {
          final desc = s.description.trim().isEmpty
              ? '(tanpa deskripsi)'
              : s.description.trim().split('\n').first;
          buf.writeln('- ${s.name} [risk: ${s.risk}] — $desc');
        }
        buf.write(
            'Turn memakai tool-tool ini otomatis via tiko_chat; approval '
            'fail-closed diselesaikan dengan `tiko approve <id>` di terminal '
            'Tiko.');
        return buf.toString();
      }

      final mcp = McpAgent(
        serverName: 'tiko-agent',
        serverVersion: tikoVersion,
        prompts: const [
          McpAgentPrompt(
            name: 'tiko_do',
            description:
                'Template tugas end-to-end: Tiko menyelesaikan pekerjaan di '
                'workspace-nya (tool + approval gate tetap berlaku).',
            template: 'Selesaikan tugas berikut secara end-to-end di '
                'workspace Tiko, laporkan bukti (file/command) hasilnya: '
                '{{task}}',
            argumentsSchema: {
              'task': {'description': 'Deskripsi tugas yang harus diselesaikan'},
            },
          ),
          McpAgentPrompt(
            name: 'tiko_review',
            description: 'Template review: periksa perubahan workspace dan '
                'laporkan temuan berperingkat.',
            template: 'Review perubahan di workspace saat ini (git status + '
                'git diff). Laporkan temuan berperingkat (blokir/mayor/minor) '
                'beserta bukti. Fokus: {{focus}}',
            argumentsSchema: {
              'focus': {'description': 'Aspek yang difokuskan (mis. keamanan)'},
            },
          ),
        ],
        // Notifikasi progress hanya aman di stdio (satu JSON per baris);
        // di transport HTTP notifikasi dibuang agar framing tidak rusak.
        onNotification: mcpHttp
            ? null
            : (notification) => stdout.writeln(jsonEncode(notification)),
        tools: [
          McpAgentTool(
            name: 'tiko_chat',
            description:
                'Jalankan satu turn chat penuh pada Tiko agent (ReAct agent '
                'loop dengan seluruh tool internal + gate approval). Parameter: '
                'text (wajib), session_key (opsional, default "default"). '
                'Tanpa confirm — approval tool berisiko fail-closed dan harus '
                'disetujui dengan `tiko approve <id>` di terminal Tiko.',
            inputSchema: {
              'type': 'object',
              'properties': {
                'text': {
                  'type': 'string',
                  'description': 'Pesan/prompt pengguna untuk Tiko agent.',
                },
                'session_key': {
                  'type': 'string',
                  'description':
                      'Kunci sesi logis; dipetakan ke sesi `mcp:<session_key>`.',
                },
              },
              'required': ['text'],
            },
            handler: mcpChat,
          ),
          McpAgentTool(
            name: 'tiko_cancel',
            description:
                'Batalkan turn yang sedang berjalan pada sesi Tiko '
                '(kooperatif). Parameter: session_key (opsional).',
            inputSchema: {
              'type': 'object',
              'properties': {
                'session_key': {
                  'type': 'string',
                  'description': 'Kunci sesi yang sama dengan tiko_chat.',
                },
              },
            },
            handler: mcpCancel,
          ),
          McpAgentTool(
            name: 'tiko_tools',
            description:
                'Daftar tool internal Tiko (nama, deskripsi, level risiko) '
                'yang dipakai agent loop saat turn berjalan.',
            inputSchema: {'type': 'object', 'properties': {}},
            handler: (_) async => McpToolResult(text: mcpToolsListing()),
          ),
          McpAgentTool(
            name: 'tiko_sessions',
            description: 'Daftar sesi Tiko yang tersimpan (id, channel, judul).',
            inputSchema: {'type': 'object', 'properties': {}},
            handler: (_) async {
              final all = await rt.sessions.list();
              if (all.isEmpty) {
                return const McpToolResult(text: 'Belum ada sesi tersimpan.');
              }
              final buf = StringBuffer('Sesi tersimpan (${all.length}):\n');
              for (final s in all) {
                final title = (s.title == null || s.title!.isEmpty)
                    ? '(tanpa judul)'
                    : s.title;
                buf.writeln(
                    '- ${s.id} [channel: ${s.channel}, turn: ${s.turns}] — $title');
              }
              return McpToolResult(text: buf.toString());
            },
          ),
          McpAgentTool(
            name: 'tiko_status',
            description: 'Status runtime Tiko (versi, jumlah tool terdaftar).',
            inputSchema: {'type': 'object', 'properties': {}},
            handler: (_) async => McpToolResult(
              text: 'Tiko v$tikoVersion; runtime: local-first; '
                  'tool_count: ${rt.registry.specs.length}.',
            ),
          ),
        ],
      );
      if (mcpHttp) {
        final token = (mcpToken?.isNotEmpty ?? false)
            ? mcpToken
            : (mcpTokenFromEnv?.isNotEmpty ?? false)
                ? mcpTokenFromEnv
                : null;
        final httpServer = McpHttpServer(
          agent: mcp,
          host: mcpHost,
          port: mcpPort,
          authToken: token,
          mrtrSigningKey: Platform.environment['TIKO_MCP_MRTR_KEY'],
        );
        try {
          await httpServer.serve();
        } catch (e) {
          stdout.writeln('GAGAL bind MCP HTTP $mcpHost:$mcpPort: $e');
          exitCode = 1;
          return;
        }
        stdout.writeln(
          'MCP Streamable HTTP: http://$mcpHost:${httpServer.boundPort}/mcp'
          '${token == null ? ' (tanpa token — loopback saja)' : ' (bearer token aktif)'}',
        );
        await Completer<void>().future;
        return;
      }
      await mcp.serve();
      return;

    case 'remote':
      // Remote cloud agent (docs/49): klien untuk daemon/gateway Tiko yang
      // berjalan di mesin lain (atau lokal). Fail-closed: token wajib,
      // http:// ke host non-loopback ditolak tanpa --allow-insecure.
      var remoteSub = '';
      var remoteHost = '';
      String? remoteToken;
      var remoteAllowInsecure = false;
      var remoteFollow = false;
      int? remoteLimit;
      final remotePositional = <String>[];
      for (var i = 0; i < args.length; i++) {
        switch (args[i]) {
          case '--host':
            remoteHost = args[++i];
          case '--token':
            remoteToken = args[++i];
          case '--allow-insecure':
            remoteAllowInsecure = true;
          case '--follow':
            remoteFollow = true;
          case '--limit':
            remoteLimit = int.tryParse(args[++i]);
          default:
            if (remoteSub.isEmpty) {
              remoteSub = args[i];
            } else {
              remotePositional.add(args[i]);
            }
        }
      }
      final remoteTokenFromEnv = Platform.environment['TIKO_REMOTE_TOKEN'];
      final effectiveToken = (remoteToken?.isNotEmpty ?? false)
          ? remoteToken
          : (remoteTokenFromEnv?.isNotEmpty ?? false)
              ? remoteTokenFromEnv
              : null;
      if (effectiveToken == null) {
        stdout.writeln('GAGAL: token wajib — pakai --token T atau env TIKO_REMOTE_TOKEN.');
        exitCode = 2;
        return;
      }
      final remoteUrlEnv = Platform.environment['TIKO_REMOTE_URL'];
      final remoteBase = (remoteHost.isNotEmpty)
          ? (remoteHost.contains('://')
              ? remoteHost
              : 'http://$remoteHost')
          : (remoteUrlEnv?.isNotEmpty ?? false)
              ? remoteUrlEnv!
              : 'http://127.0.0.1:${rt.config.apiPort}';
      final remoteUri = Uri.parse(remoteBase);
      final isLoopback = const ['127.0.0.1', 'localhost', '::1', '[::1]']
          .contains(remoteUri.host);
      if (remoteUri.scheme == 'http' && !isLoopback && !remoteAllowInsecure) {
        stdout.writeln(
            'GAGAL: http:// ke host non-loopback ($remoteUri.host) ditolak. '
            'Pakai https:// atau --allow-insecure (risiko token bocor di jaringan).');
        exitCode = 2;
        return;
      }
      final remote = TikoRemoteClient(
        baseUrl: remoteBase,
        token: effectiveToken,
      );
      try {
        switch (remoteSub) {
          case 'status':
            final remoteStatus = await remote.status();
            if (remoteStatus == null) {
              stdout.writeln('status tidak tersedia (404)');
              exitCode = 1;
            } else {
              stdout.writeln(
                  const JsonEncoder.withIndent('  ').convert(remoteStatus));
            }
          case 'sessions':
            final remoteSessions = await remote.sessions();
            for (final s in remoteSessions) {
              stdout.writeln('${s['key'] ?? s['id'] ?? '?'}\t${s['title'] ?? ''}');
            }
            stdout.writeln('total: ${remoteSessions.length} sesi');
          case 'swarm':
            final snap = await remote.swarmSnapshot();
            if (snap == null) {
              stdout.writeln('belum ada snapshot swarm');
              exitCode = 1;
            } else {
              stdout.writeln(const JsonEncoder.withIndent('  ').convert(snap));
            }
          case 'teams':
            final remoteTeams = await remote.teams();
            for (final t in remoteTeams) {
              stdout.writeln('${t['id'] ?? t['name'] ?? '?'}\t${t['description'] ?? ''}');
            }
            stdout.writeln('total: ${remoteTeams.length} team');
          case 'team-run':
            if (remotePositional.isEmpty) {
              stdout.writeln('Pemakaian: tiko remote team-run "<goal>" [--limit N]');
              exitCode = 2;
              return;
            }
            final remoteRunRes = await remote.teamRun({
              'goal': remotePositional.first,
              if (remoteLimit != null) 'max_concurrency': remoteLimit,
            });
            stdout.writeln(const JsonEncoder.withIndent('  ').convert(remoteRunRes));
          case 'team-cancel':
            if (remotePositional.isEmpty) {
              stdout.writeln('Pemakaian: tiko remote team-cancel <run_id>');
              exitCode = 2;
              return;
            }
            final remoteCancelRes =
                await remote.cancelTeamRun({'run_id': remotePositional.first});
            stdout.writeln(
                const JsonEncoder.withIndent('  ').convert(remoteCancelRes));
          case 'logs':
          case 'events':
            Future<List<Map<String, dynamic>>> fetchEvents() =>
                remote.events(limit: remoteLimit);
            if (!remoteFollow) {
              final remoteEvents = await fetchEvents();
              for (final e in remoteEvents) {
                stdout.writeln(
                    '${e['timestamp'] ?? e['ts'] ?? ''}\t${e['type'] ?? e['event'] ?? ''}\t${jsonEncode(e['data'] ?? e)}');
              }
            } else {
              // Follow: poll tiap 3 detik sampai di-interrupt (Ctrl-C).
              while (true) {
                try {
                  final polledEvents = await fetchEvents();
                  for (final e in polledEvents) {
                    stdout.writeln(
                        '${e['timestamp'] ?? e['ts'] ?? ''}\t${e['type'] ?? e['event'] ?? ''}\t${jsonEncode(e['data'] ?? e)}');
                  }
                } catch (e) {
                  stdout.writeln('poll gagal: $e');
                }
                await Future<void>.delayed(const Duration(seconds: 3));
              }
            }
          case 'chat':
            if (remotePositional.isEmpty) {
              stdout.writeln('Pemakaian: tiko remote chat "<teks>"');
              exitCode = 2;
              return;
            }
            final remoteChat = await remote.chatStream(
              remotePositional.first,
              onTextDelta: (d) => stdout.write(d),
            );
            stdout.writeln();
            stdout.writeln(
                '(${remoteChat.tokensUsed} token, ${remoteChat.toolTraces.length} tool call)');
          default:
            stdout.writeln(
                'Pemakaian: tiko remote <status|sessions|swarm|teams|team-run|team-cancel|logs|events|chat> '
                '[--host H] [--token T] [--allow-insecure] [--follow] [--limit N]');
            exitCode = 2;
        }
      } catch (e) {
        stdout.writeln('GAGAL: $e');
        exitCode = 1;
      }
      return;

    case 'a2a':
      // A2A incoming server (v1.0): agen lain mendelegasikan task ke Tiko
      // via JSON-RPC `message/send`; discovery via /.well-known/agent-card.json.
      // Sesi memakai prefix `a2a:` dan channel `a2a` agar terpisah rapi.
      var a2aPort = 0;
      var a2aHost = '127.0.0.1';
      String? a2aToken;
      for (var i = 0; i < args.length; i++) {
        switch (args[i]) {
          case '--port':
            a2aPort = int.tryParse(args[++i]) ?? 0;
          case '--host':
            a2aHost = args[++i];
          case '--token':
            a2aToken = args[++i];
          default:
            stdout.writeln('flag `tiko a2a` tidak dikenal: ${args[i]}');
            stdout.writeln('a2a [--port N] [--host H] [--token T]');
            exitCode = 2;
            return;
        }
      }
      final a2aTokenFromEnv = Platform.environment['TIKO_A2A_TOKEN'];
      final a2aServer = A2aHttpServer(
        host: a2aHost,
        port: a2aPort,
        agentName: 'tiko-agent',
        authToken: (a2aToken?.isNotEmpty ?? false)
            ? a2aToken
            : (a2aTokenFromEnv?.isNotEmpty ?? false)
                ? a2aTokenFromEnv
                : null,
        fineGrainedHandler: (text, {String? taskId, A2aProgressSink? progress}) async {
          final res = await rt.chatWithStatus(
            text,
            sessionId: 'a2a:${taskId ?? 'default'}',
            channel: 'a2a',
            userKey: 'a2a',
            // Progres fine-grained (docs/48): delta teks + tool start
            // dipancarkan live ke SSE message/stream & replay resubscribe.
            onTextDelta: progress?.textDelta,
            onToolStart: progress?.toolStart,
          );
          return res.text;
        },
      );
      await a2aServer.serve();
      stdout.writeln(
          'A2A server: http://$a2aHost:${a2aServer.boundPort}/ '
          '(agent card: /.well-known/agent-card.json)');
      stdout.writeln(a2aToken == null && (a2aTokenFromEnv?.isEmpty ?? true)
          ? 'Peringatan: tanpa token — server bind hanya loopback; '
              'jangan ekspos ke publik tanpa --token.'
          : 'Auth: bearer token aktif.');
      await Completer<void>().future;
      return;

    case 'review':
      // C3 (docs/40) — ala `codex review`: agent mereview diff git
      // (uncommitted default, `--staged`, atau vs `--base BRANCH`) dan
      // melaporkan temuan terstruktur. Review chat-based: memakai tool
      // baca/workspace yang sudah ada.
      String? reviewBase;
      var reviewStaged = false;
      final reviewFlags = <String>[];
      for (var i = 0; i < args.length; i++) {
        if (args[i] == '--base' && i + 1 < args.length) {
          reviewBase = args[++i];
        } else if (args[i] == '--staged') {
          reviewStaged = true;
        } else {
          reviewFlags.add(args[i]);
        }
      }
      if (reviewFlags.isNotEmpty) {
        stderr.writeln(
          'pemakaian: tiko review [--base BRANCH] [--staged]');
        exitCode = 2;
        return;
      }
      Future<List<String>> gitOut(List<String> gitArgs) async {
        final r = await Process.run(
          'git',
          gitArgs,
          stdoutEncoding: utf8,
          stderrEncoding: utf8,
        );
        return [r.exitCode == 0 ? '' : (r.stderr as String).trim(), r.stdout as String];
      }
      final diffArgs = <String>[
        'diff',
        if (reviewStaged) '--staged',
        if (reviewBase != null && !reviewStaged) reviewBase,
      ];
      final diffRes = await gitOut(diffArgs);
      if (diffRes[0].isNotEmpty) {
        stderr.writeln('git diff gagal: ${diffRes[0]}');
        exitCode = 2;
        return;
      }
      var diff = diffRes[1];
      if (diff.trim().isEmpty) {
        emit(
          {'review': null, 'note': 'tidak ada perubahan untuk direview'},
          'Tidak ada perubahan untuk direview.',
        );
        return;
      }
      const maxDiffChars = 80000;
      if (diff.length > maxDiffChars) {
        diff = '${diff.substring(0, maxDiffChars)}\n... [diff dipotong '
            '${diff.length - maxDiffChars} karakter]';
      }
      final statRes = await gitOut([
        'diff',
        '--stat',
        if (reviewStaged) '--staged',
        if (reviewBase != null && !reviewStaged) reviewBase,
      ]);
      final scope = reviewStaged
          ? 'perubahan STAGED'
          : reviewBase != null
              ? 'perubahan vs base $reviewBase'
              : 'perubahan UNCOMMITTED (vs HEAD)';
      final reviewPrompt = 'Tugas: REVIEW kode. Fokus: $scope.\n\n'
          'Statistik perubahan:\n${statRes[1].trim()}\n\n'
          'Instruksi:\n'
          '1. Temukan bug, kebocoran sumber daya, masalah keamanan '
          '(secret, injeksi, path traversal), dan regresi perilaku.\n'
          '2. Untuk tiap temuan: severity (critical|high|medium|low|nit), '
          'lokasi file:baris, penjelasan singkat, saran perbaikan konkret.\n'
          '3. Jangan memuji kode; jika bersih, jawab "BERSIH" + satu '
          'kalimat alasan.\n'
          '4. Akhiri dengan baris: VERDICT: approve|request_changes.\n\n'
          'DIFF:\n```diff\n$diff\n```';
      if (!jsonOut) {
        stdout.writeln('Review $scope (${diff.length} char diff) ...');
      }
      final review = await rt.chat(
        reviewPrompt,
        sessionId: 'cli:review',
        channel: 'cli',
      );
      emit(
        {
          'scope': scope,
          'review': review,
          'verdict': review.contains('VERDICT: approve')
              ? 'approve'
              : review.contains('VERDICT: request_changes')
                  ? 'request_changes'
                  : null,
        },
        review,
      );
      exitCode = review.contains('VERDICT: request_changes') ? 1 : 0;
      return;

    case 'chat':
    case 'run':
      // C1 (docs/40) — `--output-schema <file>` (ala `codex exec
      // --output-schema`): jawaban akhir wajib JSON valid sesuai schema;
      // gagal validasi -> exit 3 (fail-closed, tidak di-emit sebagai sukses).
      String? runSchemaPath;
      final runArgs = <String>[];
      for (var i = 0; i < args.length; i++) {
        if (args[i] == '--output-schema' && i + 1 < args.length) {
          runSchemaPath = args[++i];
        } else {
          runArgs.add(args[i]);
        }
      }
      final prompt = runArgs.join(' ').trim();
      if (cmd == 'run' && prompt.isEmpty) {
        stderr.writeln('run membutuhkan prompt');
        exitCode = 2;
        return;
      }
      // mode auto: reuse daemon if alive; daemon mode starts it
      if (mode == 'daemon' || mode == 'auto') {
        final st = await daemon.status();
        if (st['running'] == true) {
          stdout.writeln('(mode $mode: memakai daemon pid=${st['pid']})');
          final tok = await ApiTokenStore.read(rt.dataDir);
          if (tok != null && tok.isNotEmpty && (mode == 'daemon' || mode == 'auto')) {
            final port = st['port'] ?? rt.config.apiPort;
            final remote = TikoRemoteClient(
              baseUrl: 'http://127.0.0.1:$port',
              token: tok,
            );
            if (await remote.health()) {
              if (prompt.isNotEmpty) {
                final ans = await remote.chat(prompt);
                stdout.writeln(ans);
                return;
              }
              // UI-UX-01: paritas chat TUI daemon-mode dengan mode lokal —
              // streaming delta (ekor 60 char di baris status), progress
              // tool, ringkasan trace + usage, Ctrl-C kooperatif via
              // WS cancel (ticket B-08).
              TuiProgress? turnProgress;
              const remoteSession = 'cli:remote';
              await TuiSession(
                handler: (input) async {
                  if (input == '/help') {
                    return TuiOutcome(tuiHelpLines());
                  }
                  if (input == '/clear') {
                    return const TuiOutcome([], clear: true);
                  }
                  if (input == '/quit' || input == '/exit') {
                    return const TuiOutcome([], exit: true);
                  }
                  if (input == '/settings') {
                    return await openSettingsShortcut();
                  }
                  // docs/75 wiring audit: paritas /doctor & /status mode
                  // remote dengan mode lokal — sebelumnya dikirim sebagai
                  // teks chat ke agent meski dijanjikan /help.
                  if (input == '/doctor') {
                    try {
                      final checks = await remote.doctor();
                      if (checks.isEmpty) {
                        return const TuiOutcome(
                            ['doctor: tidak ada data (daemon lama?)']);
                      }
                      return TuiOutcome([
                        for (final c in checks)
                          '${c['status'] ?? '?'} ${c['name'] ?? '-'}: '
                              '${c['detail'] ?? ''}',
                      ]);
                    } catch (e) {
                      return TuiOutcome(['error: $e']);
                    }
                  }
                  if (input == '/status') {
                    try {
                      final st = await remote.status();
                      if (st == null) {
                        return const TuiOutcome(
                            ['status: daemon tidak melaporkan status']);
                      }
                      return TuiOutcome([
                        'provider=${st['provider'] ?? '-'} '
                            'memory=${st['memory'] ?? '-'} '
                            'profile=${st['resource_profile'] ?? '-'} '
                            'jobs=${st['jobs'] ?? '-'}',
                      ]);
                    } catch (e) {
                      return TuiOutcome(['error: $e']);
                    }
                  }
                  // docs/76: paritas remote /insights /history /memory
                  // /skills /pause /resume — dijanjikan /help & autocomplete,
                  // kini ditangani via TikoRemoteClient (bukan teks chat).
                  if (input == '/insights' || input.startsWith('/insights ')) {
                    try {
                      final days = parseInsightsDays(
                        input.substring('/insights'.length).trim(),
                      );
                      return TuiOutcome(
                        formatInsightsLines(
                          await remote.insights(days: days),
                        ),
                      );
                    } catch (e) {
                      return TuiOutcome(['error: $e']);
                    }
                  }
                  if (input == '/history' || input.startsWith('/history ')) {
                    try {
                      final limit = parseHistoryLimit(
                        input.substring('/history'.length).trim(),
                      );
                      return TuiOutcome(
                        formatHistoryLines(
                          await remote.sessionMessages(
                            remoteSession,
                            limit: limit,
                          ),
                        ),
                      );
                    } catch (e) {
                      return TuiOutcome(['error: $e']);
                    }
                  }
                  if (input == '/memory' || input.startsWith('/memory ')) {
                    try {
                      return TuiOutcome(
                        formatMemoryLines(
                          await remote.memories(),
                          input.substring('/memory'.length).trim(),
                        ),
                      );
                    } catch (e) {
                      return TuiOutcome(['error: $e']);
                    }
                  }
                  if (input == '/skills') {
                    try {
                      return TuiOutcome(formatSkillsLines(await remote.skills()));
                    } catch (e) {
                      return TuiOutcome(['error: $e']);
                    }
                  }
                  if (input == '/pause' || input.startsWith('/pause ')) {
                    try {
                      final reason = input.substring('/pause'.length).trim();
                      return TuiOutcome(
                        formatEstopLines(
                          await remote.estop(
                            true,
                            reason: reason.isEmpty ? 'jeda via TUI' : reason,
                          ),
                        ),
                      );
                    } catch (e) {
                      return TuiOutcome(['error: $e']);
                    }
                  }
                  if (input == '/resume') {
                    try {
                      return TuiOutcome(
                        formatEstopLines(await remote.estop(false)),
                      );
                    } catch (e) {
                      return TuiOutcome(['error: $e']);
                    }
                  }
                  // docs/77: paritas remote /lessons /lessons distill.
                  if (input == '/lessons' || input.startsWith('/lessons ')) {
                    try {
                      final arg = input.substring('/lessons'.length).trim();
                      if (arg.toLowerCase() == 'distill') {
                        return TuiOutcome(
                          formatDistillLines(await remote.distillLessons()),
                        );
                      }
                      return TuiOutcome(
                        formatLessonsLines(await remote.lessons()),
                      );
                    } catch (e) {
                      return TuiOutcome(['error: $e']);
                    }
                  }
                  try {
                    final p = turnProgress;
                    final traces = <RemoteToolTrace>[];
                    final replyBuffer = StringBuffer();
                    final res = await remote.chatStream(
                      input,
                      sessionKey: remoteSession,
                      onTextDelta: p == null
                          ? null
                          : (delta) {
                              replyBuffer.write(delta);
                              final text = replyBuffer.toString();
                              final tail = text.length <= 60
                                  ? text
                                  : text.substring(text.length - 60);
                              p.status(
                                  'menulis: ${tail.replaceAll('\n', ' ')}');
                            },
                      onToolStart:
                          p == null ? null : (name) => p.status('tool $name…'),
                      onToolTrace: (t) {
                        traces.add(t);
                        p?.status(
                          'tool ${t.name} ${t.isError ? 'gagal' : 'selesai'} '
                          '(${(t.durationMs / 1000).toStringAsFixed(1)}s)',
                        );
                      },
                    );
                    final lines = <String>['tiko> ${res.text}'];
                    if (res.toolTraces.isNotEmpty) {
                      lines.add(
                          'tools: ${res.toolTraces.length} call · '
                          '${res.tokensUsed} token');
                      for (final t in res.toolTraces) {
                        lines.add(
                            '  [${t.isError ? 'err' : 'ok'}] ${t.name} '
                            '${(t.durationMs / 1000).toStringAsFixed(1)}s');
                      }
                    } else if (res.tokensUsed > 0) {
                      lines.add('tokens: ${res.tokensUsed}');
                    }
                    return TuiOutcome(lines);
                  } catch (e) {
                    return TuiOutcome(['error: $e']);
                  }
                },
                completer: chatCompleter,
                onTurnStart: (progress) => turnProgress = progress,
                onCancelKey: () => remote.cancelTurn(remoteSession),
                historyStore: TuiHistoryStore(
                  p.join(rt.dataDir, 'tui-history.txt'),
                ),
                banner: [
                  '╭─ Tiko Chat · remote daemon ─╮',
                  '│ provider: ${rt.config.defaultProvider}',
                  '│ /help bantuan · /settings konfigurasi · /quit keluar',
                  '╰──────────────────────────────╯',
                ],
                prompt: 'you> ',
              ).run();
              return;
            }
          }
        } else if (mode == 'daemon') {
          final r = await daemon.start();
          stdout.writeln('daemon: ${r['action']} $r');
        }
      }
      if (prompt.isNotEmpty) {
        final answer = await rt.chat(prompt, confirm: askUser);
        // C1 (docs/40) — validasi output schema sebelum emit.
        if (runSchemaPath != null) {
          final schemaText = File(runSchemaPath).readAsStringSync();
          final schema = jsonDecode(schemaText);
          Object? value;
          String? error;
          try {
            value = jsonDecode(answer);
          } on FormatException catch (e) {
            error = 'jawaban bukan JSON valid: ${e.message}';
          }
          error ??= validateAgainstSchema(value, schema);
          if (error != null) {
            stderr.writeln('output-schema GAGAL: $error');
            stderr.writeln('--- jawaban mentah ---');
            stderr.writeln(answer);
            exitCode = 3;
            return;
          }
          if (jsonOut) {
            stdout.writeln(const JsonEncoder.withIndent('  ').convert(value));
          } else {
            stdout.writeln(answer);
          }
          bus.emit('chat', {'prompt': prompt});
          return;
        }
        stdout.writeln(answer);
        bus.emit('chat', {'prompt': prompt});
        return;
      }
      // interactive
      TuiProgress? turnProgress;
      await TuiSession(
        handler: (input) async {
          if (input == '/help') {
            return TuiOutcome(tuiHelpLines());
          }
          if (input == '/clear') {
            return const TuiOutcome([], clear: true);
          }
          if (input == '/quit' || input == '/exit') {
            return const TuiOutcome([], exit: true);
          }
          if (input == '/settings') {
            return await openSettingsShortcut();
          }
          if (input == '/doctor') {
            return TuiOutcome([
              for (final c in await rt.doctor())
                '${c.status.name} ${c.name}: ${c.detail}',
            ]);
          }
          if (input == '/status') {
            return TuiOutcome([
              'provider=${rt.config.defaultProvider} '
                  'memory=${rt.memoryBackend}',
            ]);
          }
          // docs/76: paritas lokal /insights /history /memory /skills
          // /pause /resume — sama seperti mode remote (rt.* langsung).
          if (input == '/insights' || input.startsWith('/insights ')) {
            final days = parseInsightsDays(
              input.substring('/insights'.length).trim(),
            );
            return TuiOutcome(
              formatInsightsLines(rt.usageInsights(days: days)),
            );
          }
          if (input == '/history' || input.startsWith('/history ')) {
            final limit = parseHistoryLimit(
              input.substring('/history'.length).trim(),
            );
            final msgs =
                await rt.sessions.recent('cli:default', limit: limit);
            return TuiOutcome(
              formatHistoryLines([
                for (final m in msgs) {'role': m.role, 'content': m.content},
              ]),
            );
          }
          if (input == '/memory' || input.startsWith('/memory ')) {
            return TuiOutcome(
              formatMemoryLines(
                await rt.listMemories(limit: 200),
                input.substring('/memory'.length).trim(),
              ),
            );
          }
          if (input == '/skills') {
            return TuiOutcome(
              formatSkillsLines([
                for (final s in rt.skills.active)
                  {
                    'slug': s.slug,
                    'description': s.description,
                    'version': s.version,
                    'status': s.status.name,
                    'uses': s.uses,
                  },
              ]),
            );
          }
          if (input == '/pause' || input.startsWith('/pause ')) {
            final reason = input.substring('/pause'.length).trim();
            rt.estop.engage(reason.isEmpty ? 'jeda via TUI' : reason);
            return TuiOutcome(
              formatEstopLines({
                'engaged': rt.estop.isEngaged(),
                ...?rt.estop.readPayload(),
              }),
            );
          }
          if (input == '/resume') {
            rt.estop.release();
            return TuiOutcome(
              formatEstopLines({'engaged': rt.estop.isEngaged()}),
            );
          }
          // docs/77: /lessons — daftar lesson refleksi; `/lessons distill`
          // mendistilasi lesson menjadi draft skill (butuh approval gate).
          if (input == '/lessons' || input.startsWith('/lessons ')) {
            try {
              final arg = input.substring('/lessons'.length).trim();
              if (arg.toLowerCase() == 'distill') {
                return TuiOutcome(
                  formatDistillLines(await rt.distillLessonSkills()),
                );
              }
              return TuiOutcome(
                formatLessonsLines([
                  for (final l in rt.reflectionEngine?.all ?? const [])
                    l.toJson(),
                ]),
              );
            } catch (e) {
              return TuiOutcome(['error: $e']);
            }
          }
          // TUI-P3: progress live — status tool/durasi saat turn berjalan,
          // ringkasan tool setelah respons, Ctrl-C kooperatif membatalkan.
          // UI-UX-07: streaming token — onTextDelta mengisi buffer teks
          // balasan dan menampilkan ekor 60 karakter terakhir di baris
          // status, jadi pengguna melihat jawaban "menulis" secara live
          // meski TUI belum merender ulang pesan penuh per-token.
          final p = turnProgress;
          final traces = <ToolCallTrace>[];
          final replyBuffer = StringBuffer();
          final res = await rt.chatWithStatus(
            input,
            confirm: askUser,
            onTextDelta: p == null
                ? null
                : (delta) {
                    replyBuffer.write(delta);
                    final text = replyBuffer.toString();
                    final tail = text.length <= 60
                        ? text
                        : text.substring(text.length - 60);
                    p.status('menulis: ${tail.replaceAll('\n', ' ')}');
                  },
            onToolStart:
                p == null ? null : (name) => p.status('tool $name…'),
            onToolTrace: (t) {
              traces.add(t);
              p?.status(
                'tool ${t.name} ${t.isError ? 'gagal' : 'selesai'} '
                '(${(t.durationMs / 1000).toStringAsFixed(1)}s)',
              );
            },
          );
          final lines = <String>['tiko> ${res.text}'];
          if (res.toolCallTraces.isNotEmpty) {
            lines.add('tools: ${res.toolCallCount} call · '
                '${res.tokensUsed} token');
            for (final t in res.toolCallTraces) {
              lines.add('  [${t.isError ? 'err' : 'ok'}] ${t.name} '
                  '${(t.durationMs / 1000).toStringAsFixed(1)}s');
            }
          }
          return TuiOutcome(lines);
        },
        completer: chatCompleter,
        onTurnStart: (progress) => turnProgress = progress,
        onCancelKey: () => rt.cancelTurn('cli:default'),
        historyStore: TuiHistoryStore(
          p.join(rt.dataDir, 'tui-history.txt'),
        ),
        banner: [
          '╭─ Tiko Chat · embedded ────────╮',
          '│ provider: ${rt.config.defaultProvider}',
          '│ /help bantuan · /settings konfigurasi · /quit keluar',
          '╰───────────────────────────────╯',
        ],
        prompt: 'you> ',
      ).run();
      return;

    default:
      stderr.writeln(
        TuiTheme(color: TuiTheme.terminalColorAllowed())
            .error('Perintah tidak dikenal: $cmd\n'),
      );
      final suggestion = _closestCommand(cmd, _helpTopics.keys);
      if (suggestion != null) {
        stderr.writeln("Mungkin maksud Anda: 'tiko $suggestion'?");
      }
      stdout.write(_usage);
      exitCode = 2;
    }
  } finally {
    await rt.close();
  }
}

/// Hermes S14 — picker interaktif toolchain untuk `tiko doctor --fix`
/// (hanya dipanggil di TTY): daftar biner hilang bernomor, pilih nomor
/// (mis. `1,3`), Enter = preset core, q = batal (null).
ToolchainSelection? pickToolchainsInteractive(ToolchainPlan basePlan) {
  final choices = [...basePlan.aptInstallable, ...basePlan.manual];
  if (choices.isEmpty) {
    return ToolchainSelection(plan: basePlan);
  }
  stdout.writeln('\n[tiko doctor --fix] pilih toolchain yang dipasang:');
  for (var i = 0; i < choices.length; i++) {
    final r = choices[i];
    final via = r.installableViaApt
        ? 'apt: ${r.aptPackages.join(" ")}'
        : 'manual (hint saja)';
    stdout.writeln(
        '  ${i + 1}) ${r.bin.padRight(10)} (${r.languages})  $via');
  }
  stdout.write(
      'Nomor (mis: 1,3) — Enter = core, q = batal: ');
  final line = stdin.readLineSync()?.trim() ?? '';
  if (line.toLowerCase() == 'q') return null;
  if (line.isEmpty) {
    return filterToolchainPlan(basePlan, preset: 'core');
  }
  final keys = <String>[];
  for (final token in line.split(RegExp(r'[\s,]+'))) {
    final idx = int.tryParse(token);
    if (idx != null && idx >= 1 && idx <= choices.length) {
      keys.add(choices[idx - 1].bin);
    }
  }
  if (keys.isEmpty) {
    stdout.writeln('input tidak valid — memakai preset core');
    return filterToolchainPlan(basePlan, preset: 'core');
  }
  return filterToolchainPlan(basePlan, onlyBins: keys);
}

Future<void> _configCmd(
  ConfigStore store,
  List<String> args,
  void Function(Object, String) emit,
  bool jsonOut,
) async {
  if (args.isEmpty) {
    stderr.writeln('config show|validate|get|set|agent|diff|history|rollback');
    exitCode = 2;
    return;
  }
  final sub = args.first;
  switch (sub) {
    case 'agent':
      await _configAgentCmd(store, args.sublist(1), emit, jsonOut);
      return;
    case 'validate':
      final (cfg, issues) = TikoConfig.load(store.configPath);
      if (issues.isEmpty) {
        emit({'ok': true}, 'config OK provider=${cfg.defaultProvider}');
      } else {
        if (jsonOut) {
          emit({
            'ok': !issues.any((issue) => issue.fatal),
            'issues': [
              for (final issue in issues)
                {
                  'path': issue.path,
                  'message': issue.message,
                  'fatal': issue.fatal,
                },
            ],
          }, '');
        } else {
          for (final issue in issues) {
            stdout.writeln(issue);
          }
        }
        exitCode = issues.any((x) => x.fatal) ? 1 : 0;
      }
    case 'show':
      final text = await File(store.configPath).readAsString();
      // Do not echo raw credential values from arbitrary future config keys.
      final redacted = text.split('\n').map((line) {
        final trimmed = line.trimLeft();
        final key = trimmed.split(':').first.toLowerCase().replaceAll('-', '_');
        final secretLike = RegExp(r'(api_key|token|secret|password|credential|private_key|webhook)').hasMatch(key);
        if (secretLike && !trimmed.toLowerCase().contains('env:')) {
          final indent = line.substring(0, line.length - trimmed.length);
          return '$indent$key: [REDACTED]';
        }
        return line;
      }).join('\n');
      stdout.writeln(redacted);
    case 'get':
      if (args.length < 2) {
        exitCode = 2;
        return;
      }
      final (cfg, _) = TikoConfig.load(store.configPath);
      stdout.writeln(getCfg(cfg, args[1]));
    case 'set':
      if (args.length < 3) {
        stderr.writeln('config set <path> <value>');
        exitCode = 2;
        return;
      }
      final r = await store.setPath(args[1], args.sublist(2).join(' '));
      if (r.issues.any((i) => i.fatal)) {
        for (final i in r.issues) {
          stdout.writeln(i);
        }
        exitCode = 1;
      } else {
        emit({'revision': r.revision}, 'OK revision ${r.revision}');
      }
    case 'diff':
      int? rev;
      if (args.length >= 3 && args[1] == '--revision') {
        rev = int.tryParse(args[2]);
      }
      stdout.writeln(await store.diff(revision: rev));
    case 'history':
      final h = await store.history();
      for (final m in h) {
        stdout.writeln('r${m['revision']} ${m['at']} ${m['actor']} ${m['note']}');
      }
    case 'rollback':
      if (args.length < 2) {
        exitCode = 2;
        return;
      }
      final to = int.parse(args[1]);
      final r = await store.rollback(to);
      emit({'revision': r.revision}, 'rollback -> r${r.revision}');
    default:
      stderr.writeln("subperintah config tidak dikenal (gunakan config agent|list|get|set|diff|history|rollback)");
      exitCode = 2;
  }
}

/// Jarak edit Levenshtein klasik (clig.dev: sarankan command valid terdekat
/// saat user typo, bukan diam-diam exit 2).
int _levenshtein(String a, String b) {
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  var curr = List<int>.filled(b.length + 1, 0);
  for (var i = 0; i < a.length; i++) {
    curr[0] = i + 1;
    for (var j = 0; j < b.length; j++) {
      final cost = a.codeUnitAt(i) == b.codeUnitAt(j) ? 0 : 1;
      curr[j + 1] = [
        prev[j + 1] + 1,
        curr[j] + 1,
        prev[j] + cost,
      ].reduce((x, y) => x < y ? x : y);
    }
    final tmp = prev;
    prev = curr;
    curr = tmp;
  }
  return prev[b.length];
}

/// Kembalikan command valid terdekat bila jaraknya <= 2 (atau prefix).
String? _closestCommand(String input, Iterable<String> candidates) {
  final lower = input.toLowerCase();
  String? best;
  var bestDist = 3;
  for (final c in candidates) {
    if (c.startsWith(lower) && lower.length >= 3) return c;
    final d = _levenshtein(lower, c);
    if (d < bestDist) {
      bestDist = d;
      best = c;
    }
  }
  return best;
}

/// Fase 56 (Fase C, docs/33 §7) — `tiko config agent list|set` dengan
/// paritas JSON CLI (`--json`): list = snapshot whitelist AgentConfigApi
/// (fail-closed bila file config tidak ada), set = patch tervalidasi via
/// [AgentConfigApi.patch] (revisi atomik; status `applied` dicetak agar
/// jelas flag mana yang langsung aktif vs butuh restart daemon).
Future<void> _configAgentCmd(
  ConfigStore store,
  List<String> args,
  void Function(Object, String) emit,
  bool jsonOut,
) async {
  if (args.isEmpty || (args.first != 'list' && args.first != 'set')) {
    stderr.writeln('config agent list | config agent set <path> <value>');
    exitCode = 2;
    return;
  }
  final api = AgentConfigApi(
    configPath: store.configPath,
    revisionsDir: store.revisionsDir,
  );
  try {
    if (args.first == 'list') {
      final snap = await api.snapshot();
      if (jsonOut) {
        emit(snap, '');
      } else {
        stdout.writeln(formatAgentConfigSnapshot(snap));
      }
      return;
    }
    if (args.length < 3) {
      stderr.writeln('config agent set <path> <value>');
      exitCode = 2;
      return;
    }
    final value = parseAgentConfigValue(args[1], args.sublist(2).join(' '));
    final result = await api.patch({
      'updates': {args[1]: value},
    });
    if (jsonOut) {
      emit(result, '');
    } else {
      final applied = result['applied'];
      stdout.writeln(
        'OK revision ${result['revision']} — applied=$applied'
        '${applied == 'live' ? '' : ' (restart daemon agar berlaku penuh)'}',
      );
    }
  } on ArgumentError catch (e) {
    stderr.writeln(e.message ?? e);
    exitCode = 1;
  } on StateError catch (e) {
    stderr.writeln(e);
    exitCode = 1;
  }
}

/// T1 (opsional, off default) — judge LLM khusus panen untuk pasangan DPO:
/// memakai provider chat default (provider lokal `llamacpp` juga sah) untuk
/// memberi skor 0–100 seberapa jelas chosen lebih baik dari rejected.
/// Fail-open: provider hilang / output tak terparsing → null (pasangan
/// tetap ditulis tanpa skor). Hanya dijalankan via harness CLI (bukan tool
/// LLM) — SessionLock tidak re-entrant.
Future<int?> Function({required String prompt, required String chosen,
    required String rejected})? _trainingPairJudge(TikoRuntime rt) {
  final provider = rt.providers[rt.config.defaultProvider];
  if (provider == null) return null;
  Future<int?> judge({
    required String prompt,
    required String chosen,
    required String rejected,
  }) async {
    final request = ChatRequest(
      messages: [
        const ChatMessage(
          role: 'system',
          content: '''
You are a preference judge for DPO training pairs. Score how clearly the
CHOSEN answer is better than the REJECTED answer for the same prompt.

Rules:
1. Output exactly one line: SCORE: <integer 0-100>
2. 0 = no meaningful difference or REJECTED is better; 100 = CHOSEN is
clearly better, factual, and complete.
3. Judge correctness and completeness, not style alone.
4. Never output anything else.
''',
        ),
        ChatMessage(
          role: 'user',
          content: 'PROMPT:\n$prompt\n\nCHOSEN:\n$chosen\n\nREJECTED:\n$rejected',
        ),
      ],
      stream: false,
      temperature: 0.0,
    );
    final response = await provider.chat(request).first;
    if (response is! LlmTextDelta) return null;
    final m = RegExp(r'SCORE:\s*([0-9]+(?:\.[0-9]+)?)')
        .firstMatch(response.delta);
    if (m == null) return null;
    final value = double.tryParse(m.group(1)!);
    if (value == null) return null;
    return value.clamp(0, 100).round();
  }

  return judge;
}

Future<void> _handleRemoteApprovals(
  String configPath,
  String command,
  List<String> args, {
  required bool jsonOut,
}) async {
  final (config, issues) = TikoConfig.load(configPath);
  final fatal = issues.where((issue) => issue.fatal).toList();
  if (fatal.isNotEmpty) {
    for (final issue in fatal) {
      stderr.writeln(issue);
    }
    stderr.writeln('Perbaiki config sebelum mengakses approval daemon.');
    exitCode = 1;
    return;
  }

  final configDir = p.dirname(p.absolute(configPath));
  final root = p.basename(configDir) == 'config' ? p.dirname(configDir) : configDir;
  final dataDir = p.isAbsolute(config.dataDir)
      ? config.dataDir
      : p.normalize(p.join(root, config.dataDir));
  String? token;
  try {
    token = await ApiTokenStore.read(dataDir);
  } catch (error) {
    stderr.writeln('File token daemon tidak aman/tidak dapat dibaca: $error');
    exitCode = 1;
    return;
  }
  if (token == null || token.isEmpty) {
    stderr.writeln('Token daemon tidak ditemukan di ${ApiTokenStore.pathFor(dataDir)}.');
    stderr.writeln('Jalankan daemon dengan API aktif, lalu ulangi perintah.');
    exitCode = 1;
    return;
  }

  final lockInfo = await RuntimeLock(p.join(dataDir, 'tiko.lock')).read();
  final lockPort = lockInfo != null && RuntimeLock.isAlive(lockInfo.pid)
      ? lockInfo.port
      : null;
  final envPort = int.tryParse(Platform.environment['API_PORT'] ?? '');
  final daemonPort = envPort != null && envPort >= 1 && envPort <= 65535
      ? envPort
      : lockPort ?? config.apiPort;
  final remote = TikoRemoteClient(
    baseUrl: 'http://127.0.0.1:$daemonPort',
    token: token,
  );
  try {
    if (!await remote.health()) {
      stderr.writeln('Daemon tidak aktif pada port $daemonPort.');
      exitCode = 1;
      return;
    }

    if (command == 'approvals') {
      final list = await remote.approvals(includeHistory: args.contains('--all'));
      if (jsonOut) {
        stdout.writeln(jsonEncode({'approvals': list}));
      } else if (list.isEmpty) {
        stdout.writeln('(tidak ada approval)');
      } else {
        for (final item in list) {
          stdout.writeln(
            '${item['id']}\t${item['state']}\t${item['tool']}\t${item['risk']}',
          );
        }
      }
      return;
    }

    if (args.isEmpty || args.first.isEmpty) {
      stderr.writeln('tiko $command <approval-id>');
      exitCode = 2;
      return;
    }
    final id = args.first;
    final approved = await remote.decideApproval(
      id,
      approve: command == 'approve',
    );
    if (!approved) {
      stderr.writeln('Approval tidak lagi pending, kedaluwarsa, atau tidak ditemukan: $id');
      exitCode = 1;
      return;
    }
    final state = command == 'approve' ? 'approved' : 'denied';
    if (jsonOut) {
      stdout.writeln(jsonEncode({'ok': true, 'id': id, 'state': state}));
    } else {
      stdout.writeln('$state $id');
    }
  } catch (error) {
    stderr.writeln('Gagal mengakses approval daemon: $error');
    exitCode = 1;
  }
}

/// Handler perintah `tiko plans ...` (P2 plan gate, docs/26 §P2): daftar
/// rencana + keputusan approve/reject lewat API daemon (`/v1/plans*`).
/// Menutup gap wiring: sebelumnya satu-satunya jalur user adalah HTTP manual.
Future<void> _handleRemotePlans(
  String configPath,
  List<String> args, {
  required bool jsonOut,
}) async {
  String? sessionId;
  String? reason;
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--session' && i + 1 < args.length) {
      sessionId = args[++i];
    } else if (args[i] == '--reason' && i + 1 < args.length) {
      reason = args[++i];
    }
  }
  final (config, issues) = TikoConfig.load(configPath);
  final fatal = issues.where((issue) => issue.fatal).toList();
  if (fatal.isNotEmpty) {
    for (final issue in fatal) {
      stderr.writeln(issue);
    }
    stderr.writeln('Perbaiki config sebelum mengakses plan gate daemon.');
    exitCode = 1;
    return;
  }

  final configDir = p.dirname(p.absolute(configPath));
  final root = p.basename(configDir) == 'config' ? p.dirname(configDir) : configDir;
  final dataDir = p.isAbsolute(config.dataDir)
      ? config.dataDir
      : p.normalize(p.join(root, config.dataDir));
  String? token;
  try {
    token = await ApiTokenStore.read(dataDir);
  } catch (error) {
    stderr.writeln('File token daemon tidak aman/tidak dapat dibaca: $error');
    exitCode = 1;
    return;
  }
  if (token == null || token.isEmpty) {
    stderr.writeln('Token daemon tidak ditemukan di ${ApiTokenStore.pathFor(dataDir)}.');
    stderr.writeln('Jalankan daemon dengan API aktif, lalu ulangi perintah.');
    exitCode = 1;
    return;
  }

  final lockInfo = await RuntimeLock(p.join(dataDir, 'tiko.lock')).read();
  final lockPort = lockInfo != null && RuntimeLock.isAlive(lockInfo.pid)
      ? lockInfo.port
      : null;
  final envPort = int.tryParse(Platform.environment['API_PORT'] ?? '');
  final daemonPort = envPort != null && envPort >= 1 && envPort <= 65535
      ? envPort
      : lockPort ?? config.apiPort;
  final remote = TikoRemoteClient(
    baseUrl: 'http://127.0.0.1:$daemonPort',
    token: token,
  );
  try {
    if (!await remote.health()) {
      stderr.writeln('Daemon tidak aktif pada port $daemonPort.');
      exitCode = 1;
      return;
    }

    // `tiko plans [--session K]` tanpa subcommand eksplisit = daftar.
    final sub = args.isEmpty || args.first.startsWith('--')
        ? 'list'
        : args.first;
    if (sub == 'list') {
      final list = await remote.plans(sessionId: sessionId);
      if (jsonOut) {
        stdout.writeln(jsonEncode({'plans': list}));
      } else if (list.isEmpty) {
        stdout.writeln('(tidak ada rencana)');
      } else {
        for (final item in list) {
          final steps = (item['steps'] as List? ?? const []).length;
          stdout.writeln(
            '${item['id']}\t${item['status']}\t${item['title']}\t$steps langkah',
          );
        }
      }
      return;
    }

    if (sub != 'approve' && sub != 'reject') {
      stderr.writeln('tiko plans list | plans approve <id> | plans reject <id>');
      exitCode = 2;
      return;
    }
    final id = args.length > 1 ? args[1] : '';
    if (id.isEmpty) {
      stderr.writeln('tiko plans $sub <id>');
      exitCode = 2;
      return;
    }
    final updated = await remote.decidePlan(
      id,
      approve: sub == 'approve',
      reason: reason,
    );
    if (updated == null) {
      stderr.writeln('Rencana tidak ditemukan: $id');
      exitCode = 1;
      return;
    }
    if (jsonOut) {
      stdout.writeln(jsonEncode(updated));
    } else {
      stdout.writeln('${updated['status']} $id');
    }
  } catch (error) {
    stderr.writeln('Gagal mengakses plan gate daemon: $error');
    exitCode = 1;
  }
}

/// Handler perintah `tiko surface ...` (Fase E3): semua operasi memakai
/// API daemon (`/v1/surfaces*`) karena state surface tersimpan di proses
/// daemon (memori + snapshot disk), bukan di runtime CLI ini.
Future<void> _handleRemoteSurfaces(
  String configPath,
  String command,
  List<String> args, {
  required bool jsonOut,
}) async {
  final (config, issues) = TikoConfig.load(configPath);
  final fatal = issues.where((issue) => issue.fatal).toList();
  if (fatal.isNotEmpty) {
    for (final issue in fatal) {
      stderr.writeln(issue);
    }
    stderr.writeln('Perbaiki config sebelum mengakses surface daemon.');
    exitCode = 1;
    return;
  }

  final configDir = p.dirname(p.absolute(configPath));
  final root = p.basename(configDir) == 'config' ? p.dirname(configDir) : configDir;
  final dataDir = p.isAbsolute(config.dataDir)
      ? config.dataDir
      : p.normalize(p.join(root, config.dataDir));
  String? token;
  try {
    token = await ApiTokenStore.read(dataDir);
  } catch (error) {
    stderr.writeln('File token daemon tidak aman/tidak dapat dibaca: $error');
    exitCode = 1;
    return;
  }
  if (token == null || token.isEmpty) {
    stderr.writeln('Token daemon tidak ditemukan di ${ApiTokenStore.pathFor(dataDir)}.');
    stderr.writeln('Jalankan daemon dengan API aktif, lalu ulangi perintah.');
    exitCode = 1;
    return;
  }

  final lockInfo = await RuntimeLock(p.join(dataDir, 'tiko.lock')).read();
  final lockPort = lockInfo != null && RuntimeLock.isAlive(lockInfo.pid)
      ? lockInfo.port
      : null;
  final envPort = int.tryParse(Platform.environment['API_PORT'] ?? '');
  final daemonPort = envPort != null && envPort >= 1 && envPort <= 65535
      ? envPort
      : lockPort ?? config.apiPort;
  final remote = TikoRemoteClient(
    baseUrl: 'http://127.0.0.1:$daemonPort',
    token: token,
  );

  String? sessionFilter;
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--session' && i + 1 < args.length) {
      sessionFilter = args[++i];
    }
  }
  final positional = [
    for (var i = 0; i < args.length; i++)
      if (args[i] != '--session' &&
          (i == 0 || args[i - 1] != '--session'))
        args[i]
  ];

  try {
    switch (command) {
      case 'list':
        final list = await remote.surfaces(sessionKey: sessionFilter);
        if (jsonOut) {
          stdout.writeln(jsonEncode({'surfaces': list}));
        } else if (list.isEmpty) {
          stdout.writeln('(tidak ada surface)');
        } else {
          for (final item in list) {
            stdout.writeln(
              '${item['surfaceId']}\t${item['sessionKey']}\t'
              '${item['updatedAt']}',
            );
          }
        }
      case 'show':
        if (positional.isEmpty) {
          stderr.writeln('tiko surface show <id>');
          exitCode = 2;
          return;
        }
        final doc = await remote.surface(positional.first);
        if (doc == null) {
          stderr.writeln('Surface tidak ditemukan: ${positional.first}');
          exitCode = 1;
          return;
        }
        stdout.writeln(jsonOut ? jsonEncode(doc) : const JsonEncoder.withIndent('  ').convert(doc));
      case 'delete':
        if (positional.isEmpty) {
          stderr.writeln('tiko surface delete <id>');
          exitCode = 2;
          return;
        }
        final ok = await remote.deleteSurface(positional.first);
        if (!ok) {
          stderr.writeln('Surface tidak ditemukan atau gagal dihapus: ${positional.first}');
          exitCode = 1;
          return;
        }
        if (jsonOut) {
          stdout.writeln(jsonEncode({'ok': true, 'id': positional.first}));
        } else {
          stdout.writeln('dihapus ${positional.first}');
        }
      case 'catalogs':
        final res = await remote.surfaceCatalogs();
        if (jsonOut) {
          stdout.writeln(jsonEncode(res));
        } else {
          for (final cat in res['catalogs'] as List<dynamic>) {
            final catMap = cat as Map<String, dynamic>;
            stdout.writeln(
              '${catMap['catalogId']}\t${(catMap['components'] as List).join(', ')}',
            );
          }
        }
      default:
        stderr.writeln('surface list|show <id>|delete <id>|catalogs');
        exitCode = 2;
    }
  } catch (error) {
    stderr.writeln('Gagal mengakses surfaces daemon: $error');
    exitCode = 1;
  }
}

Future<void> _setup(String configPath, List<String> args) async {
  final setup = parseSetupArgs(
    args,
    onUnknown: (message) => stderr.writeln(message),
  );
  if (setup == null) {
    exitCode = 2;
    return;
  }
  final provider = setup.provider;
  final workspace = setup.workspace;
  final force = setup.force;
  final interactive = setup.interactive;

  if (interactive) {
    try {
      await _setupInteractive(configPath, force);
    } on PromptAborted {
      stdout.writeln();
      stdout.writeln('Setup dibatalkan.');
      exitCode = 130;
    }
    return;
  }

  final file = File(configPath);
  await file.parent.create(recursive: true);
  if (await file.exists() && !force) {
    final (existing, issues) = TikoConfig.load(file.path);
    if (issues.any((issue) => issue.fatal)) {
      stderr.writeln('Config sudah ada tetapi tidak valid:');
      for (final issue in issues) {
        stderr.writeln(issue);
      }
      stderr.writeln('Perbaiki config atau jalankan setup --force untuk membuat ulang.');
      exitCode = 1;
      return;
    }
    stdout.writeln(
      'Config sudah ada: ${p.absolute(configPath)} '
      '(provider=${existing.defaultProvider}); tidak diubah.',
    );
    stdout.writeln('Lanjut: tiko doctor --probe && tiko chat');
    return;
  }

  late final String yaml;
  try {
    yaml = TikoConfig.setupYaml(provider: provider, workspace: workspace);
  } on ArgumentError catch (error) {
    stderr.writeln(error.message);
    exitCode = 2;
    return;
  }
  final (expected, expectedIssues) = TikoConfig.parse(yaml);
  if (expectedIssues.any((issue) => issue.fatal)) {
    stderr.writeln('Template internal setup gagal divalidasi:');
    for (final issue in expectedIssues) {
      stderr.writeln(issue);
    }
    exitCode = 1;
    return;
  }

  final configAbs = p.absolute(configPath);
  final configDir = p.dirname(configAbs);
  final projectRoot = p.basename(configDir) == 'config'
      ? p.dirname(configDir)
      : configDir;
  final dataDir = p.isAbsolute(expected.dataDir)
      ? expected.dataDir
      : p.join(projectRoot, expected.dataDir);
  final store = ConfigStore(
    configPath: configAbs,
    revisionsDir: p.join(dataDir, 'config_revisions'),
  );
  final result = await store.writeFull(yaml, note: 'setup');
  if (result.issues.any((issue) => issue.fatal)) {
    stderr.writeln('Setup dibatalkan; konfigurasi tidak disimpan:');
    for (final issue in result.issues) {
      stderr.writeln(issue);
    }
    exitCode = 1;
    return;
  }

  // Read back from disk and assert that the requested provider is truly active.
  final (actual, actualIssues) = TikoConfig.load(configAbs);
  if (actualIssues.any((issue) => issue.fatal) ||
      actual.defaultProvider != expected.defaultProvider ||
      !actual.providers.containsKey(actual.defaultProvider) ||
      !actual.providers[actual.defaultProvider]!.enabled) {
    stderr.writeln('Verifikasi konfigurasi setelah setup gagal; cek $configAbs.');
    for (final issue in actualIssues) {
      stderr.writeln(issue);
    }
    exitCode = 1;
    return;
  }

  stdout.writeln(
    'setup OK revision=${result.revision} '
    'provider=${actual.defaultProvider} type=${actual.providers[actual.defaultProvider]!.type}',
  );
  stdout.writeln('Config: $configAbs');
  if (setup.smoke) {
    final smokeOk = await _setupSmokeTurn(configAbs);
    if (!smokeOk) {
      exitCode = 1;
      return;
    }
  }
  stdout.writeln('Lanjut: tiko doctor --probe && tiko chat');
}

/// F1 (docs/15 §2) — satu turn agentic pasca-setup: bukti konfigurasi
/// benar-benar lewat loop tool, bukan hanya config valid. Deterministik:
/// mock `assisted` memanggil tool `calc` untuk pertanyaan hitungan.
/// Tidak pernah throw — kegagalan menghasilkan `false` + pesan.
Future<bool> _setupSmokeTurn(String configAbs) async {
  stdout.writeln('Smoke (F1): menjalankan satu turn agentic uji...');
  TikoRuntime? rt;
  try {
    rt = await TikoRuntime.create(configPath: configAbs);
    final sw = Stopwatch()..start();
    final run = await rt.chatWithStatus(
      'hitung 5+1',
      sessionId: 'cli:setup-smoke',
      channel: 'cli',
      userKey: 'setup',
    );
    sw.stop();
    final ok = run.success && run.toolCallCount > 0 && run.text.contains('6');
    if (ok) {
      stdout.writeln(
        '  ✓ smoke OK (${run.toolCallCount} tool call, '
        '${sw.elapsedMilliseconds} ms): ${run.text.trim()}',
      );
      return true;
    }
    stderr.writeln(
      '  ✗ smoke GAGAL: success=${run.success} '
      'toolCalls=${run.toolCallCount} jawaban="${run.text.trim()}"',
    );
    return false;
  } catch (error) {
    stderr.writeln('  ✗ smoke GAGAL: $error');
    return false;
  } finally {
    await rt?.events.close();
  }
}

Future<void> _governanceCommand(
  AiGovernanceManager governance,
  List<String> args,
  void Function(Object data, String text) emit,
) async {
  if (args.isEmpty) {
    stderr.writeln(
      'pemakaian: tiko governance init|status|risks|inventory|incidents|import|incident|evaluation',
    );
    exitCode = 2;
    return;
  }
  final sub = args.first;
  final rest = args.skip(1).toList();
  try {
    switch (sub) {
      case 'init':
        final result = await governance.initialize();
        emit(result, 'governance initialized: ${governance.directory}');
        return;
      case 'status':
      case 'risks':
      case 'inventory':
      case 'incidents':
        final snapshot = await governance.snapshot();
        final result = switch (sub) {
          'risks' => <String, dynamic>{'risks': snapshot['risks']},
          'inventory' => <String, dynamic>{
            'systems': snapshot['systems'],
          },
          'incidents' => <String, dynamic>{
            'incidents': snapshot['incidents'],
          },
          _ => snapshot,
        };
        emit(result, const JsonEncoder.withIndent('  ').convert(result));
        return;
      case 'import':
        if (rest.length != 1) {
          throw ArgumentError('governance import membutuhkan <file.json>');
        }
        final decoded = jsonDecode(await File(rest.first).readAsString());
        if (decoded is! Map) {
          throw ArgumentError('file import harus JSON object');
        }
        var risks = 0;
        var systems = 0;
        final rawRisks = decoded['risks'];
        if (rawRisks != null) {
          if (rawRisks is! List) {
            throw ArgumentError('risks harus list');
          }
          for (final item in rawRisks) {
            if (item is! Map) {
              throw ArgumentError('setiap risk harus object');
            }
            await governance.upsertRisk(
              Map<String, dynamic>.from(item),
            );
            risks += 1;
          }
        }
        final rawSystems = decoded['systems'];
        if (rawSystems != null) {
          if (rawSystems is! List) {
            throw ArgumentError('systems harus list');
          }
          for (final item in rawSystems) {
            if (item is! Map) {
              throw ArgumentError('setiap system harus object');
            }
            await governance.upsertSystem(
              Map<String, dynamic>.from(item),
            );
            systems += 1;
          }
        }
        final result = <String, dynamic>{
          'ok': true,
          'risks_upserted': risks,
          'systems_upserted': systems,
        };
        emit(result, 'governance import: $risks risk, $systems system');
        return;
      case 'incident':
        if (rest.isEmpty) {
          throw ArgumentError('incident membutuhkan create|resolve');
        }
        final action = rest.first;
        final incidentArgs = rest.skip(1).toList();
        if (action == 'create') {
          final type = optValue(incidentArgs, '--type');
          final severity = optValue(incidentArgs, '--severity');
          final summary = optValue(incidentArgs, '--summary');
          if (type == null || severity == null || summary == null) {
            throw ArgumentError(
              'incident create membutuhkan --type, --severity, dan --summary',
            );
          }
          final result = await governance.createIncident(
            type: type,
            severity: severity,
            summary: summary,
            actor: optValue(incidentArgs, '--actor') ?? 'user',
            engageEstop: !hasFlag(incidentArgs, '--no-estop'),
          );
          emit(
            result,
            'incident ${result['incident']['id']} terbuka; '
            'ESTOP=${result['estop_engaged']}',
          );
          return;
        }
        if (action == 'resolve') {
          if (incidentArgs.isEmpty) {
            throw ArgumentError('incident resolve membutuhkan ID');
          }
          final resolution = optValue(incidentArgs, '--resolution');
          if (resolution == null || resolution.trim().isEmpty) {
            throw ArgumentError('incident resolve membutuhkan --resolution');
          }
          final result = await governance.resolveIncident(
            incidentArgs.first,
            actor: optValue(incidentArgs, '--actor') ?? 'user',
            resolution: resolution,
          );
          emit(
            result,
            'incident ${result['incident']['id']} resolved; '
            'ESTOP=${result['estop_engaged']}',
          );
          return;
        }
        throw ArgumentError('incident action tidak dikenal: $action');
      case 'evaluation':
        if (rest.isEmpty || rest.first != 'record') {
          throw ArgumentError('evaluation membutuhkan record');
        }
        final evaluationArgs = rest.skip(1).toList();
        final suite = optValue(evaluationArgs, '--suite');
        final status = optValue(evaluationArgs, '--status');
        if (suite == null || status == null) {
          throw ArgumentError('evaluation record membutuhkan --suite dan --status');
        }
        final scoreRaw = optValue(evaluationArgs, '--score');
        final baselineRaw = optValue(
          evaluationArgs,
          '--baseline-score',
        );
        final score = scoreRaw == null ? null : num.tryParse(scoreRaw);
        final baseline = baselineRaw == null
            ? null
            : num.tryParse(baselineRaw);
        if (scoreRaw != null && score == null) {
          throw ArgumentError('--score harus number');
        }
        if (baselineRaw != null && baseline == null) {
          throw ArgumentError('--baseline-score harus number');
        }
        final result = await governance.recordEvaluation(
          suite: suite,
          status: status,
          actor: optValue(evaluationArgs, '--actor') ?? 'user',
          score: score,
          baselineScore: baseline,
          notes: optValue(evaluationArgs, '--notes'),
        );
        emit(result, 'evaluation ${result['id']} ${result['status']}');
        return;
      default:
        throw ArgumentError('subcommand governance tidak dikenal: $sub');
    }
  } on ArgumentError catch (error) {
    stderr.writeln('governance ditolak: ${error.message ?? error}');
    exitCode = 2;
  } on StateError catch (error) {
    stderr.writeln('governance gagal: $error');
    exitCode = 1;
  } on AiGovernanceException catch (error) {
    stderr.writeln('governance gagal: $error');
    exitCode = 1;
  } on FormatException catch (error) {
    stderr.writeln('governance JSON tidak valid: ${error.message}');
    exitCode = 2;
  }
}

Future<void> _setupInteractive(String configPath, bool force) async {
  exitCode = await runSetupWizard(configPath: configPath, force: force);
}
