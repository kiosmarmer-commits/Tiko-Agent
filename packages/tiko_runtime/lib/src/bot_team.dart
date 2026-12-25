part of 'tiko_runtime.dart';

/// Fase C — orkestra bot team (Hermes-parity, paritas bot teams Claude Code):
/// tujuan pengguna dipecah otomatis oleh planner menjadi DAG tugas, tugas
/// independen berjalan paralel oleh anggota terspesialisasi (researcher,
/// coder, critic, summarizer), hasilnya dibagi lewat blackboard, lalu
/// disintesis dan direview — dengan gate verifikasi objektif opsional
/// (mewarisi kontrak Fase B: exit 0 adalah satu-satunya bukti sukses).
///
/// Prinsip yang sama dengan Fase A/B:
/// - **Fail-closed:** rencana planner tidak valid → fallback DAG satu node
///   (tujuan dijalankan apa adanya), bukan rencana karangan. Store tim yang
///   korup dilompati, bukan menggagalkan runtime.
/// - **Bounded:** maksimum 12 node rencana, konsumsi turn per anggota tetap
///   dijaga `BudgetGuard` dan `maxTurns` anggota.
/// - **Jujur:** hasil menyimpan status per node (status TaskResult asli),
///   ulasan kritik bukan proklamasi sukses; ketika `verify_command` diset,
///   sukses akhir menuntut exit 0.
/// - **Teramati:** setiap tahap memancarkan event `team.*` (`EventBus`), dan
///   laporan run tersimpan di `data/teams/runs/`.

/// Tim tersimpan sebagai file JSON di `teams/<id>.json`: anggotanya adalah
/// [AgentSpec] penuh (persona, allowlist tool, tier model, budget turn)
/// sehingga satu format dipakai CLI, REST, dan tool.
class BotTeamDoc {
  const BotTeamDoc({
    required this.id,
    required this.name,
    this.description = '',
    required this.members,
  });

  final String id;
  final String name;
  final String description;
  final List<AgentSpec> members;

  static final RegExp idPattern = RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$');

  static bool isValidId(String id) => idPattern.hasMatch(id);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'members': [for (final m in members) m.toJson()],
      };

  factory BotTeamDoc.fromJson(Map<String, dynamic> json) => BotTeamDoc(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? json['id'] as String? ?? '',
        description: json['description'] as String? ?? '',
        members: _parseMembers(json['members']),
      );

  static List<AgentSpec> _parseMembers(Object? raw) {
    if (raw is! List) return const [];
    final out = <AgentSpec>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final spec = AgentSpec.fromJson(Map<String, dynamic>.from(item));
      final persona = spec.systemPrompt.trim();
      // Anggota tanpa persona dianggap gagal jujur: persona adalah satu-satunya
      // pembeda perilaku antar anggota; null allowlist berarti tanpa tool.
      if (spec.id.trim().isEmpty || persona.isEmpty) continue;
      out.add(AgentSpec(
        id: spec.id.trim(),
        role: spec.role,
        systemPrompt: persona,
        toolAllowlist: spec.toolAllowlist,
        modelTier: spec.modelTier,
        maxTurns: spec.maxTurns,
      ));
    }
    return out;
  }
}

/// Store tim + laporan run, mengikuti pola [BotStore]: tulis atomik
/// (tmp → rename), file korup dilompati, jangan pernah gagalkan host.
class BotTeamStore {
  BotTeamStore({required String dataDir})
      : teamsDir = p.join(dataDir, 'teams');

  final String teamsDir;

  String get runsDir => p.join(teamsDir, 'runs');

  final Map<String, BotTeamDoc> _teams = {};

  Future<void> load() async {
    final dir = Directory(teamsDir);
    if (!await dir.exists()) return;
    await for (final entity in dir.list()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      try {
        final decoded = jsonDecode(await entity.readAsString());
        if (decoded is! Map<String, dynamic>) continue;
        final doc = BotTeamDoc.fromJson(decoded);
        if (doc.id.isEmpty || doc.members.isEmpty) {
          // Tim tanpa anggota tidak bisa jalan: abaikan, jangan crash.
          continue;
        }
        _teams[doc.id] = doc;
      } catch (_) {
        // Skip file korup/tak terbaca (JSON bukan map, rusak, atau IO error);
        // store harus tetap bisa jalan.
      }
    }
  }

  List<BotTeamDoc> list() =>
      _teams.values.toList()..sort((a, b) => a.id.compareTo(b.id));

  BotTeamDoc? get(String id) => _teams[id];

  Future<BotTeamDoc> save(BotTeamDoc doc) async {
    _teams[doc.id] = doc;
    final dir = Directory(teamsDir);
    if (!await dir.exists()) await dir.create(recursive: true);
    final target = File(p.join(teamsDir, '${doc.id}.json'));
    final tmp = File('${target.path}.${DateTime.now().microsecondsSinceEpoch}.${_runtimeTmpSeq++}.tmp');
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(doc.toJson()),
    );
    await tmp.rename(target.path);
    return doc;
  }

  Future<bool> delete(String id) async {
    final removed = _teams.remove(id) != null;
    final file = File(p.join(teamsDir, '$id.json'));
    if (await file.exists()) await file.delete();
    return removed;
  }

  /// Simpan laporan run ke `teams/runs/`. Nama file dihasilkan dari run id
  /// dan hal yang sama menjadi kunci baca balik.
  Future<String> saveRunReport(Map<String, dynamic> report) async {
    final dir = Directory(runsDir);
    if (!await dir.exists()) await dir.create(recursive: true);
    final name = '${report['run_id']}';
    final target = File(p.join(runsDir, '$name.json'));
    final tmp = File('${target.path}.${DateTime.now().microsecondsSinceEpoch}.${_runtimeTmpSeq++}.tmp');
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(report),
    );
    await tmp.rename(target.path);
    return target.path;
  }

  /// Laporan run terbaru dulu (nama file ber-stamp waktu menurun abjad).
  Future<List<Map<String, dynamic>>> listRunReports({int limit = 20}) async {
    final dir = Directory(runsDir);
    if (!await dir.exists()) return const [];
    final names = <String>[];
    await for (final entity in dir.list()) {
      if (entity is File && entity.path.endsWith('.json')) {
        names.add(p.basenameWithoutExtension(entity.path));
      }
    }
    names.sort((a, b) => b.compareTo(a));
    final out = <Map<String, dynamic>>[];
    for (final name in names.take(limit.clamp(1, 200))) {
      final r = await readRunReport(name);
      if (r != null) out.add(r);
    }
    return out;
  }

  Future<Map<String, dynamic>?> readRunReport(String name) async {
    // Validasi nama: hanya komponen aman, tanpa traversal.
    if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,99}$').hasMatch(name) ||
        name.contains('..')) {
      return null;
    }
    final file = File(p.join(runsDir, '$name.json'));
    if (!await file.exists()) return null;
    try {
      final decoded = jsonDecode(await file.readAsString());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null; // best-effort: file korup/tak terbaca → laporan dilewati
    }
  }
}

/// Rencana DAG hasil dekomposisi planner (atau fallback).
class BotTeamPlan {
  const BotTeamPlan({required this.source, required this.tasks});

  /// 'planner' = hasil dekomposisi LLM yang tervalidasi; 'fallback' = satu
  /// node dengan tujuan apa adanya.
  final String source;
  final List<TaskNode> tasks;
}

/// Parse keluaran planner menjadi [BotTeamPlan]. Menerima JSON murni maupun
/// JSON dalam code fence. Fail-closed: balik null bila bentuk tidak valid
/// (id duplikat/kosong, prompt kosong, dependensi tak dikenal, siklus,
/// lebih dari [maxNodes] node); caller wajib pakai fallback saat null.
BotTeamPlan? parseBotTeamPlan(
  String raw, {
  required List<String> agentIds,
  int maxNodes = 12,
}) {
  var text = raw.trim();
  final fence = RegExp(r'```(?:json)?\s*(.*?)```', dotAll: true);
  final m = fence.firstMatch(text);
  if (m != null) text = m.group(1)!.trim();
  // Ambil objek JSON pertama kalau planner menambahkan prose.
  final start = text.indexOf('{');
  final end = text.lastIndexOf('}');
  if (start < 0 || end <= start) return null;
  text = text.substring(start, end + 1);

  final Map<String, dynamic> decoded;
  try {
    decoded = jsonDecode(text) as Map<String, dynamic>;
  } on FormatException {
    return null;
  }
  final rawTasks = decoded['tasks'];
  if (rawTasks is! List || rawTasks.isEmpty || rawTasks.length > maxNodes) {
    return null;
  }
  final graph = TaskGraph();
  for (final raw in rawTasks) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    map['prompt'] = map['prompt'] ?? map['task'] ?? map['goal'];
    if (map['agent'] != null && map['agent_id'] == null) {
      map['agent_id'] = map.remove('agent');
    }
    final TaskNode node;
    try {
      node = TaskNode.fromJson(map);
    } on Exception {
      return null;
    }
    final prompt = node.prompt.trim();
    final id = node.id.trim();
    if (id.isEmpty || prompt.isEmpty) return null;
    final agentId = node.agentId?.trim();
    if (agentId != null && !agentIds.contains(agentId)) return null;
    try {
      graph.add(TaskNode(
        id: id,
        prompt: prompt,
        agentId: (agentId == null || agentId.isEmpty) ? null : agentId,
        dependsOn: [for (final d in node.dependsOn) d.trim()]
          ..removeWhere((d) => d.isEmpty),
        // docs/58: metadata planner (mis. `subteam: true`) harus ikut —
        // sebelumnya hilang sehingga penanda subteam tidak pernah terbaca.
        metadata: node.metadata,
      ));
    } on ArgumentError {
      return null;
    }
  }
  try {
    graph.waves();
  } on StateError {
    return null; // dependensi tak dikenal / siklus → fallback.
  }
  return BotTeamPlan(source: 'planner', tasks: graph.nodes);
}

/// Hasil satu node (dibungkus ulang agar tidak membocorkan tipe core di
/// kontrak publik runtime: JSON-only untuk CLI/REST/GUI).
class BotTeamNodeRecord {
  const BotTeamNodeRecord({
    required this.nodeId,
    required this.agentId,
    required this.ok,
    required this.output,
    this.error,
    this.durationMs = 0,
  });

  final String nodeId;
  final String agentId;
  final bool ok;
  final String output;
  final String? error;
  final int durationMs;

  Map<String, dynamic> toJson() => {
        'node_id': nodeId,
        'agent_id': agentId,
        'ok': ok,
        'output': output,
        if (error != null) 'error': error,
        'duration_ms': durationMs,
      };
}

/// Hasil run penuh; selalu serializable dan tidak pernah throw dari [run].
class BotTeamRunResult {
  const BotTeamRunResult({
    required this.runId,
    required this.goal,
    required this.success,
    required this.planSource,
    required this.plan,
    required this.nodeRecords,
    required this.synthesis,
    this.teamId,
    this.review,
    this.verifyOk,
    this.verifyExitCode,
    this.tokensUsed = 0,
    this.toolCallCount = 0,
    this.replanCount = 0,
    this.mailStats = const {},
    this.ledgerStats = const {},
  });

  final String runId;
  final String? teamId;
  final String goal;
  final bool success;
  final String planSource;
  final List<TaskNode> plan;
  final List<BotTeamNodeRecord> nodeRecords;
  final String synthesis;
  final String? review;

  /// Null = tanpa verifikasi; non-null = hasil exit code nyata (Fase B gate).
  final bool? verifyOk;
  final int? verifyExitCode;
  final int tokensUsed;
  final int toolCallCount;

  /// Re-plan otomatis (docs/58): berapa kali planner dipanggil ulang dan
  /// DAG lanjutannya sukses dieksekusi. 0 = tanpa replan (default off).
  final int replanCount;

  /// Statistik mailbox antar-peer (docs/58): sent/rejected/pending.
  /// Kosong bila knob off.
  final Map<String, dynamic> mailStats;

  /// Statistik buku besar tim (docs/85): facts/failures/completed.
  /// Kosong bila knob off.
  final Map<String, dynamic> ledgerStats;

  Map<String, dynamic> toJson() => {
        'run_id': runId,
        if (teamId != null) 'team_id': teamId,
        'goal': goal,
        'success': success,
        'plan_source': planSource,
        'plan': [
          for (final n in plan)
            {
              'id': n.id,
              'prompt': n.prompt,
              if (n.agentId != null) 'agent_id': n.agentId,
              'depends_on': n.dependsOn,
            },
        ],
        'nodes': [for (final r in nodeRecords) r.toJson()],
        'synthesis': synthesis,
        if (review != null) 'review': review,
        if (verifyOk != null) 'verify_ok': verifyOk,
        if (verifyExitCode != null) 'verify_exit_code': verifyExitCode,
        'tokens_used': tokensUsed,
        'tool_call_count': toolCallCount,
        if (replanCount > 0) 'replan_count': replanCount,
        if (mailStats.isNotEmpty) 'mail_stats': mailStats,
        if (ledgerStats.isNotEmpty) 'ledger_stats': ledgerStats,
      };
}

/// Satu turn anggota (mis. closure ke `TikoRuntime.chatWithStatus`
/// dengan persona + toolFilter + budget anggota). [slot] adalah id node,
/// atau label khusus (`__plan`, `__synthesis`, `__review`, `__repair<i>`)
/// untuk turn non-node — dipakai pemanggil sebagai session id unik.
typedef BotTeamMemberTurn = Future<ChatRunResult> Function(
  AgentSpec agent,
  String slot,
  String prompt, {
  List<Tool> extraTools,
});

/// Dekomposisi tujuan → rencana (planner tanpa tool; teks JSON).
typedef BotTeamPlannerTurn = Future<ChatRunResult> Function(String prompt);

/// Satu pesan antar-peer dalam run tim (docs/58).
class TeamMail {
  const TeamMail({
    required this.from,
    required this.to,
    required this.text,
    required this.sentAtMs,
  });

  final String from;
  final String to;
  final String text;
  final int sentAtMs;
}

/// Kotak pesan antar-node untuk satu run tim (docs/58). Fail-closed dan
/// bounded: hanya node yang ada di rencana yang bisa jadi tujuan, kapasitas
/// per tujuan terbatas, teks dibatasi, dan setiap penolakan mengembalikan
/// alasan jujur (bukan senyap). Pesan diterima node tujuan disuntikkan ke
/// prompt saat node mulai — pesan ke node yang sudah selesai ditolak.
class TeamMailbox {
  TeamMailbox({
    required List<String> nodeIds,
    this.perNodeCap = 8,
    this.maxTextChars = 4000,
  }) : _known = Set<String>.of(nodeIds);

  final Set<String> _known;
  final Set<String> _finished = {};
  final int perNodeCap;
  final int maxTextChars;
  final Map<String, List<TeamMail>> _pending = {};
  int sent = 0;
  int rejected = 0;

  bool knows(String nodeId) => _known.contains(nodeId);

  void markFinished(String nodeId) => _finished.add(nodeId);

  void registerNodes(Iterable<String> ids) => _known.addAll(ids);

  /// Kirim pesan; mengembalikan status jujur untuk output tool.
  String send({
    required String from,
    required String to,
    required String text,
  }) {
    final toTrim = to.trim();
    final textTrim = text.trim();
    if (textTrim.isEmpty) {
      rejected++;
      return 'gagal: teks pesan kosong';
    }
    if (textTrim.length > maxTextChars) {
      rejected++;
      return 'gagal: teks melebihi $maxTextChars karakter';
    }
    if (!_known.contains(toTrim)) {
      rejected++;
      return 'gagal: node tujuan "$toTrim" tidak ada di rencana run ini';
    }
    if (toTrim == from) {
      rejected++;
      return 'gagal: tidak bisa mengirim pesan ke diri sendiri';
    }
    if (_finished.contains(toTrim)) {
      rejected++;
      return 'gagal: node "$toTrim" sudah selesai dijalankan — '
          'pesan tidak terkirim';
    }
    final box = _pending.putIfAbsent(toTrim, () => []);
    if (box.length >= perNodeCap) {
      rejected++;
      return 'gagal: kotak pesan "$toTrim" penuh (maks $perNodeCap)';
    }
    box.add(TeamMail(
      from: from,
      to: toTrim,
      text: textTrim,
      sentAtMs: DateTime.now().millisecondsSinceEpoch,
    ));
    sent++;
    return 'ok: pesan tersampaikan ke "$toTrim" dan akan dibaca saat node '
        'itu mulai';
  }

  /// Ambil (dan tandai terbaca) pesan untuk [nodeId] yang belum dikonsumsi.
  List<TeamMail> drain(String nodeId) {
    final box = _pending.remove(nodeId);
    if (box == null) return const [];
    return List<TeamMail>.unmodifiable(box);
  }

  Map<String, dynamic> stats() =>
      {'sent': sent, 'rejected': rejected, 'pending': _pending.length};
}

/// Tool komunikasi peer-to-peer antar node dalam satu run tim (docs/58).
/// Read-only terhadap registry/sandbox; hanya menulis ke [TeamMailbox] run.
class TeamMailSendTool implements Tool {
  TeamMailSendTool({required this.mailbox, required this.senderNodeId});

  final TeamMailbox mailbox;
  final String senderNodeId;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'team_mail_send',
        description:
            'Kirim pesan tertulis ke node lain dalam run tim yang sama. '
            'Pesan hanya bisa dibaca node tujuan SAAT node itu mulai '
            'dijalankan; node yang sudah selesai tidak bisa menerima '
            'pesan lagi. Args: to (id node tujuan), text (isi pesan).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'to': {
              'type': 'string',
              'description': 'id node tujuan',
            },
            'text': {
              'type': 'string',
              'description': 'isi pesan',
            },
          },
          'required': ['to', 'text'],
        },
        risk: 'low',
        timeoutSec: 5,
        maxOutputChars: 500,
        parallelSafe: false,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final to = args['to'];
    final text = args['text'];
    if (to is! String || to.trim().isEmpty) {
      return ToolResult(
        callId: '',
        content: 'error: "to" wajib string non-kosong',
        isError: true,
      );
    }
    if (text is! String) {
      return ToolResult(
        callId: '',
        content: 'error: "text" wajib string',
        isError: true,
      );
    }
    final status = mailbox.send(from: senderNodeId, to: to, text: text);
    return ToolResult(
      callId: '',
      content: status,
      isError: status.startsWith('gagal'),
    );
  }
}

/// Ekstraksi garis kegagalan dari output verifikasi — FUNGSI TOP-LEVEL agar
/// dapat dikirim ke worker isolate via [IsolatePool] (docs/58). Murni
/// string-in/string-out, tanpa capture.
String tikoVerifyFailureDigest(String output) {
  final lines = output.split('\n');
  final pattern = RegExp(
      r'(error|fail|exception|failed|✗|✖|expected|actual)',
      caseSensitive: false);
  final hits = <String>[];
  for (final line in lines) {
    final t = line.trim();
    if (t.isEmpty) continue;
    if (pattern.hasMatch(t)) hits.add(t);
    if (hits.length >= 40) break;
  }
  if (hits.isEmpty) return '(tidak ada baris kegagalan yang cocok pola)';
  return hits.join('\n');
}

/// Runner orkestrasi Fase C. Murni (injected callbacks) → deterministik di
/// test, tanpa mengenal detail router/registry host.
/// Buku besar tim (docs/85, pola task/progress ledger Magentic-One,
/// arXiv:2407.01478): catatan deterministik tanpa LLM atas progres run —
/// fakta dari output node sukses (snippet ter-cap), daftar kegagalan, dan
/// id node selesai. Konten dirender sebagai blok teks yang disuntikkan ke
/// prompt node berikutnya (dan prompt re-plan) agar anggota tim punya
/// konteks progres yang sama tanpa membaca seluruh blackboard. Semua cap
/// bounded; tidak pernah menyimpan output penuh.
class TeamLedger {
  TeamLedger({this.maxFacts = 20, this.maxFailures = 10, this.factChars = 200});

  /// Kapasitas: fakta terbaru menang (yang lama tergeser keluar).
  final int maxFacts;
  final int maxFailures;
  final int factChars;

  final List<String> _facts = [];
  final List<String> _failures = [];
  final Set<String> _completed = {};

  /// Fakta yang tercatat (urutan penambahan, ter-cap [maxFacts]).
  List<String> get facts => List<String>.unmodifiable(_facts);

  /// Kegagalan yang tercatat (`nodeId: error` ter-cap).
  List<String> get failures => List<String>.unmodifiable(_failures);

  /// Id node yang sudah selesai (sukses maupun gagal).
  Set<String> get completed => Set<String>.unmodifiable(_completed);

  static String _snippet(String s) {
    final t = s.trim().replaceAll('\n', ' ');
    return t.length <= 200 ? t : '${t.substring(0, 200)}…';
  }

  /// Catat keberhasilan node: id masuk set selesai + output jadi fakta.
  void recordSuccess(String nodeId, String output) {
    _completed.add(nodeId);
    final text = _snippet(output);
    if (text.isEmpty) return;
    _facts.add('$nodeId: $text');
    while (_facts.length > maxFacts) {
      _facts.removeAt(0);
    }
  }

  /// Catat kegagalan node: id masuk set selesai + error masuk daftar.
  void recordFailure(String nodeId, Object error) {
    _completed.add(nodeId);
    _failures.add('$nodeId: ${_snippet('$error')}');
    while (_failures.length > maxFailures) {
      _failures.removeAt(0);
    }
  }

  /// Buku besar kosong (belum ada hasil tercatat).
  bool get isEmpty => _facts.isEmpty && _failures.isEmpty;

  /// Blok prompt siap suntik; kosong bila belum ada hasil tercatat.
  String render() {
    if (isEmpty) return '';
    final buf = StringBuffer('--- BUKU BESAR TIM (progres run ini) ---\n');
    if (_facts.isNotEmpty) {
      buf
        ..writeln('Fakta hasil tugas selesai (terbaru di bawah):')
        ..writeln(_facts.join('\n'));
    }
    if (_failures.isNotEmpty) {
      buf
        ..writeln('Tugas GAGAL (jangan ulang persis; perbaiki penyebabnya):')
        ..writeln(_failures.join('\n'));
    }
    buf.write('--- akhir buku besar — pertimbangkan dalam pekerjaanmu ---');
    return buf.toString();
  }

  /// Statistik ringkas untuk event `team.ledger_updated` dan hasil run.
  Map<String, dynamic> stats() => {
        'facts': _facts.length,
        'failures': _failures.length,
        'completed': _completed.length,
      };

  /// Penanda jujur untuk entri yang berasal dari run sebelumnya (docs/87).
  static const _priorPrefix = '[run sebelumnya] ';

  /// docs/87 — seed buku besar dari run sebelumnya (persisten, opt-in).
  /// Bounded: maks 10 fakta + 5 kegagalan + 200 id selesai — sisa kapasitas
  /// tetap untuk hasil run ini. Prefix lama dilepas dulu agar seed berulang
  /// tidak menumpuk penanda.
  void seedFrom(Map<String, dynamic> prior) {
    var seededFacts = 0;
    final facts = prior['facts'];
    if (facts is List) {
      for (final f in facts) {
        if (seededFacts >= 10 || _facts.length >= maxFacts) break;
        var t = _snippet('$f');
        if (t.isEmpty) continue;
        if (t.startsWith(_priorPrefix)) t = t.substring(_priorPrefix.length);
        _facts.add('$_priorPrefix$t');
        seededFacts++;
      }
    }
    var seededFailures = 0;
    final failures = prior['failures'];
    if (failures is List) {
      for (final f in failures) {
        if (seededFailures >= 5 || _failures.length >= maxFailures) break;
        var t = _snippet('$f');
        if (t.isEmpty) continue;
        if (t.startsWith(_priorPrefix)) t = t.substring(_priorPrefix.length);
        _failures.add('$_priorPrefix$t');
        seededFailures++;
      }
    }
    final completed = prior['completed'];
    if (completed is List) {
      for (final c in completed) {
        if (_completed.length >= 200) break;
        final t = '$c'.trim();
        if (t.isNotEmpty) _completed.add(t);
      }
    }
  }

  /// docs/87 — ekspor isi buku besar untuk persistensi lintas-run.
  Map<String, dynamic> export() => {
        'facts': List<String>.of(_facts),
        'failures': List<String>.of(_failures),
        'completed': List<String>.of(_completed),
      };
}

/// docs/87 — store JSON buku besar lintas-run (opt-in). Semua operasi
/// never-raises: kegagalan filesystem tidak pernah menggagalkan run tim.
class TeamLedgerStore {
  TeamLedgerStore(this.path);

  final String path;

  /// Muat isi store; file absen/korup → map kosong (fail-open).
  Map<String, dynamic> load() {
    try {
      final raw = File(path).readAsStringSync();
      final json = jsonDecode(raw);
      return json is Map<String, dynamic> ? json : const {};
    } catch (_) {
      return const {};
    }
  }

  /// Simpan atomik (tmp + rename). Return true bila sukses.
  bool save(Map<String, dynamic> data) {
    try {
      final target = File(path);
      final tmp = File('${target.path}.${DateTime.now().microsecondsSinceEpoch}.${_runtimeTmpSeq++}.tmp');
      tmp.parent.createSync(recursive: true);
      tmp.writeAsStringSync(jsonEncode(data));
      tmp.renameSync(target.path);
      return true;
    } catch (_) {
      return false;
    }
  }
}

class BotTeamRunner {
  BotTeamRunner({
    required this.members,
    required this.plannerTurn,
    required this.memberTurn,
    required this.workspacePath,
    this.critic,
    this.maxConcurrency = 4,
    this.maxOutputChars = 6000,
    this.emitEvent,
    this.onNodeEvent,
    this.sandbox,
    this.maxSlotChars = 0,
    this.maxReplans = 0,
    this.enableMailbox = false,
    this.allowSubteams = false,
    this.verifyConcurrent = false,
    this.enableLedger = false,
    this.ledgerStorePath,
    this.ledgerCurator,
    this.subteamDepth = 0,
  }) {
    if (maxConcurrency < 1 || maxConcurrency > 8) {
      throw ArgumentError('maxConcurrency harus 1..8');
    }
    if (maxSlotChars < 0) {
      throw ArgumentError('maxSlotChars harus >= 0');
    }
    if (members.all.isEmpty) {
      throw ArgumentError('Butuh minimal satu anggota tim');
    }
  }

  final AgentRegistry members;
  final BotTeamPlannerTurn plannerTurn;
  final BotTeamMemberTurn memberTurn;
  final String workspacePath;

  /// Anggota critic untuk tahap review (opsional).
  final AgentSpec? critic;

  final int maxConcurrency;
  final int maxOutputChars;

  /// Token-efficiency (docs/51): batas karakter slot blackboard (0 = off).
  /// > 0 → slot besar jadi digest jujur + tool `team_slot_read` disuntik ke
  /// tiap turn anggota untuk baca potongan penuh on-demand.
  final int maxSlotChars;

  /// Re-plan otomatis (docs/58): maksimum pengulangan planner ketika ada
  /// node DAG yang gagal. 0 (default) = off — perilaku lama (node gagal
  /// di-skip fail-closed, repair hanya untuk verify command) tidak berubah.
  /// > 0 → setelah gelombang DAG selesai dengan kegagalan, planner dipanggil
  /// ulang dengan konteks kegagalan untuk menyusun DAG lanjutan.
  final int maxReplans;

  /// Pesan antar-peer (docs/58): bila true, setiap anggota mendapat tool
  /// `team_mail_send` dan pesan yang ditujukan ke node yang belum jalan
  /// disuntikkan ke prompt node tersebut saat mulai. Default off.
  final bool enableMailbox;

  /// Team of teams (docs/58): bila true, node dengan metadata `subteam:
  /// true` dieksekusi sebagai nested run tim (kedalaman maksimum 1).
  /// Default off — node bertanda subteam dijalankan sebagai node biasa.
  final bool allowSubteams;

  /// Verifikasi paralel (docs/58): bila true, tahap review critic dan
  /// verifikasi pertama dijalankan bersamaan (Future.wait) untuk menghemat
  /// wall-clock. Default off — urutan lama review → verify dipertahankan.
  final bool verifyConcurrent;

  /// Buku besar tim (docs/85): bila true, hasil tiap node (fakta sukses +
  /// kegagalan) dicatat deterministik ke [TeamLedger] dan blok progres
  /// disuntikkan ke prompt node berikutnya serta prompt re-plan.
  /// Default off — perilaku lama tanpa injeksi tidak berubah.
  final bool enableLedger;

  /// docs/87 — path JSON persistensi buku besar lintas-run (null = off).
  /// Hanya berlaku bila [enableLedger]; run puncak saja (nested tidak
  /// persist). Seed di awal run + simpan atomik di akhir run (fail-open).
  final String? ledgerStorePath;

  /// docs/87 — kurator buku besar opsional (biasanya LLM): dipanggil maks
  /// sekali per percobaan re-plan dengan blok mentah; hasil non-kosong
  /// menggantikan blok di prompt re-plan. Gagal/throw → blok mentah (fail-open).
  final Future<String?> Function(String rendered)? ledgerCurator;

  /// Kedalaman nested run tim ini (0 = run puncak). Team of teams
  /// dibatasi kedalaman 1: nested runner selalu `allowSubteams: false`.
  final int subteamDepth;

  final void Function(String type, Map<String, dynamic> data)? emitEvent;
  final void Function(String nodeId, String agentId, bool starting)?
      onNodeEvent;
  final SandboxRunner? sandbox;

  void _emit(String type, Map<String, dynamic> data) =>
      emitEvent?.call(type, data);

  static String _plannerPrompt(String goal, List<AgentSpec> roster) {
    final rosterList = [
      for (final a in roster)
        '- ${a.id} (${a.role.name}): ${_oneLine(a.systemPrompt)}',
    ].join('\n');
    return '''
Pecah tujuan berikut menjadi DAG tugas untuk tim agent (${roster.length} anggota).
Balas HANYA JSON — tanpa penjelasan — dengan bentuk persis:
{"tasks":[{"id":"<pendek>","prompt":"<intruksi konkret>","agent":"<id anggota>","depends_on":["<id>"]}]}

Aturan: maksimum 12 tugas; prompt per tugas spesifik dan mandiri (agent tidak
melihat percakapan ini); agent WAJIB salah satu id di bawah; depends_on hanya
menunjuk id tugas; contractor kritis tergantung hasil tahap sebelumnya.

Tujuan:
$goal

Anggota tim:
$rosterList'''.trim();
  }

  static String _oneLine(String s) {
    final t = s.trim().replaceAll('\n', ' ');
    return t.length <= 80 ? t : '${t.substring(0, 80)}…';
  }

  static const String _repairInstruction = '''
Perbaiki akar penyebab error di atas DI WORKSPACE (jangan cuma jelaskan).
Setelah jawabanmu, verifikasi objektif dijalankan lagi.''';

  /// Jalankan orkestra penuh. Tidak pernah throw — hasil final terstruktur
  /// dengan `success` jujur (semua node sukses DAN, bila verify diset,
  /// exit 0), kecuali bahaya terselubung: node gagal dicatat sebagai gagal.
  /// [runIdOverride] opsional dipakai host (Mission Control) supaya event
  /// live `team.*` bisa dirujuk balik ke registri yang sama; [cancelToken]
  /// opsional untuk pembatalan kooperatif antar-gelombang DAG.
  Future<BotTeamRunResult> run({
    required String goal,
    String? teamId,
    String? runIdOverride,
    CancellationToken? cancelToken,
    String? verifyCommand,
    int repairIterations = 1,
    Duration verifyTimeout = const Duration(seconds: 180),
    bool unsandboxedFallback = false,
  }) async {
    final goalTrim = goal.trim();
    assert(goalTrim.isNotEmpty, 'goal wajib');
    final runId = runIdOverride ??
        't${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    var tokens = 0;
    var toolCalls = 0;

    // ── 1. Plan (bila tanpa planner, fallback satu node) ─────────────────
    BotTeamPlan plan;
    try {
      final planTurn = await plannerTurn(_plannerPrompt(goalTrim, members.all));
      tokens += planTurn.tokensUsed;
      toolCalls += planTurn.toolCallCount;
      plan = parseBotTeamPlan(planTurn.text, agentIds: [
        for (final a in members.all) a.id,
      ]) ??
          BotTeamPlan(
            source: 'fallback',
            tasks: [
              TaskNode(id: 'main', prompt: goalTrim),
            ],
          );
    } catch (_) {
      // Planner tidak boleh membunuh orkestra: jujur pakai fallback.
      plan = BotTeamPlan(
        source: 'fallback',
        tasks: [TaskNode(id: 'main', prompt: goalTrim)],
      );
    }
    final graph = TaskGraph();
    for (final n in plan.tasks) {
      graph.add(n);
    }
    _emit('team.planned', {
      'run_id': runId,
      'source': plan.source,
      'nodes': [for (final n in plan.tasks) n.id],
    });

    // ── 2. Execute DAG (wave paralel) ────────────────────────────────────
    // Mailbox antar-peer (docs/58): hanya saat knob aktif. Id node dari
    // rencana awal; node replan ditambahkan belakangan.
    final mailbox = enableMailbox
        ? TeamMailbox(nodeIds: [for (final n in plan.tasks) n.id])
        : null;
    // Buku besar tim (docs/85): hanya saat knob aktif — default null = off.
    final ledger = enableLedger ? TeamLedger() : null;
    // docs/87 — persistensi lintas-run (opt-in): seed di awal + simpan di akhir.
    // Salin ke lokal agar null-promotion valid (field tidak di-promote Dart).
    final ledgerStorePathLocal = ledgerStorePath;
    final ledgerStore =
        (ledgerStorePathLocal != null && ledgerStorePathLocal.isNotEmpty)
            ? TeamLedgerStore(ledgerStorePathLocal)
            : null;
    if (ledger != null && ledgerStore != null) {
      final prior = ledgerStore.load(); // fail-open; korup → kosong
      if (prior.isNotEmpty) ledger.seedFrom(prior);
    }
    var subteamsSpawned = 0;

    // Executor dipakai ulang oleh run awal maupun run replan (docs/58).
    Future<String> executeNode(
      AgentSpec agent,
      TaskNode node,
      Blackboard blackboard,
    ) async {
      final wantsSubteam = node.metadata['subteam'] == true;
      final isSubteam = wantsSubteam &&
          allowSubteams &&
          subteamDepth == 0 &&
          subteamsSpawned < 2;
      if (wantsSubteam && !isSubteam) {
        // Jujur via event: node tetap dijalankan sebagai node biasa.
        _emit('team.subteam_skipped', {
          'run_id': runId,
          'node': node.id,
          'reason': !allowSubteams || subteamDepth > 0
              ? 'nested tim dinonaktifkan (kedalaman/knob)'
              : 'kapasitas subteam per run tercapai (maks 2)',
        });
      }
      // Token-efficiency (docs/51): saat cap aktif, slot besar disimpan
      // sebagai digest — tool baca-potongan terikat blackboard run ini
      // disuntik ke turn anggota agar node hilir bisa tarik teks penuh
      // on-demand. Bacaan read-only; default (cap 0) tetap tanpa tool.
      final slotReader =
          maxSlotChars > 0 ? TeamSlotReadTool(blackboard: blackboard) : null;
      final mailTool = mailbox == null
          ? null
          : TeamMailSendTool(mailbox: mailbox, senderNodeId: node.id);
      onNodeEvent?.call(node.id, agent.id, true);
      _emit('team.node_started', {
        'run_id': runId,
        'node': node.id,
        'agent': agent.id,
      });
      try {
        // Mailbox (docs/58): pesan rekan tim disuntik di depan prompt.
        var prompt = node.prompt;
        final inbox = mailbox?.drain(node.id) ?? const <TeamMail>[];
        if (inbox.isNotEmpty) {
          final rendered = [
            for (final m in inbox) '[dari ${m.from}] ${m.text}',
          ].join('\n');
          prompt = '--- PESAN DARI REKAN TIM (run yang sama) ---\n'
                  '$rendered\n'
                  '--- akhir pesan — pertimbangkan dalam pekerjaanmu ---\n\n'
              '$prompt';
        }
        // Buku besar tim (docs/85): progres run (fakta + kegagalan)
        // disuntikkan setelah pesan rekan, sebelum instruksi node.
        final ledgerBlock = ledger?.render() ?? '';
        if (ledgerBlock.isNotEmpty) {
          prompt = '$ledgerBlock\n\n$prompt';
        }
        if (isSubteam) {
          // Team of teams (docs/58): node dieksekusi sebagai nested run tim
          // dengan kedalaman +1; nested runner sengaja tanpa allowSubteams
          // (kedalaman maksimum 1) dan tanpa emitEvent duplikat (punya
          // runId sendiri di papan swarm).
          subteamsSpawned++;
          _emit('team.subteam_started', {
            'run_id': runId,
            'node': node.id,
            'agent': agent.id,
          });
          final nested = BotTeamRunner(
            members: members,
            plannerTurn: plannerTurn,
            memberTurn: memberTurn,
            workspacePath: workspacePath,
            critic: critic,
            maxConcurrency: maxConcurrency,
            maxOutputChars: maxOutputChars,
            sandbox: sandbox,
            maxSlotChars: maxSlotChars,
            maxReplans: maxReplans,
            enableMailbox: enableMailbox,
            allowSubteams: false,
            verifyConcurrent: verifyConcurrent,
            enableLedger: enableLedger,
            subteamDepth: subteamDepth + 1,
          );
          final nestedRun = await nested.run(goal: node.prompt);
          tokens += nestedRun.tokensUsed;
          toolCalls += nestedRun.toolCallCount;
          _emit('team.subteam_finished', {
            'run_id': runId,
            'node': node.id,
            'nested_run_id': nestedRun.runId,
            'ok': nestedRun.success,
          });
          if (!nestedRun.success) {
            final errs = [
              for (final r in nestedRun.nodeRecords.where((r) => !r.ok))
                '${r.nodeId}: ${r.error ?? 'tanpa output'}',
            ].join('; ');
            throw StateError(
                'subteam run ${nestedRun.runId} gagal: '
                '${errs.isEmpty ? '(tanpa detail)' : _eventTail(errs)}');
          }
          mailbox?.markFinished(node.id);
          ledger?.recordSuccess(node.id, nestedRun.synthesis);
          if (ledger != null) {
            _emit('team.ledger_updated', {'run_id': runId, ...ledger.stats()});
          }
          onNodeEvent?.call(node.id, agent.id, false);
          _emit('team.node_finished', {
            'run_id': runId,
            'node': node.id,
            'agent': agent.id,
            'ok': true,
            'output': _eventTail(nestedRun.synthesis),
          });
          return nestedRun.synthesis;
        }
        final turn = await memberTurn(
          agent,
          node.id,
          prompt,
          extraTools: [
            if (slotReader != null) slotReader,
            if (mailTool != null) mailTool,
          ],
        );
        tokens += turn.tokensUsed;
        toolCalls += turn.toolCallCount;
        mailbox?.markFinished(node.id);
        if (turn.success) {
          ledger?.recordSuccess(node.id, turn.text);
        } else {
          ledger?.recordFailure(node.id, 'turn success=false');
        }
        if (ledger != null) {
          _emit('team.ledger_updated', {'run_id': runId, ...ledger.stats()});
        }
        onNodeEvent?.call(node.id, agent.id, false);
        _emit('team.node_finished', {
          'run_id': runId,
          'node': node.id,
          'agent': agent.id,
          'ok': turn.success,
          // Tail output pendek — bahan Mission Control (live status node).
          'output': _eventTail(turn.text),
        });
        return turn.text;
      } catch (e) {
        mailbox?.markFinished(node.id);
        ledger?.recordFailure(node.id, e);
        if (ledger != null) {
          _emit('team.ledger_updated', {'run_id': runId, ...ledger.stats()});
        }
        _emit('team.node_finished', {
          'run_id': runId,
          'node': node.id,
          'agent': agent.id,
          'ok': false,
          'error': e.toString(),
        });
        rethrow;
      }
    }

    Future<TeamRunResult> runGraph(TaskGraph g) async {
      final orchestrator = TeamOrchestrator(
        maxSlotChars: maxSlotChars,
        executor: executeNode,
        registry: members,
        maxConcurrency: maxConcurrency,
        defaultAgentId: members.all.first.id,
        synthesizer: _synthesizer,
      );
      return orchestrator.run(g, goal: goalTrim);
    }

    final TeamRunResult teamRun;
    try {
      teamRun = await runGraph(graph);
    } catch (e) {
      return BotTeamRunResult(
        runId: runId,
        teamId: teamId,
        goal: goalTrim,
        success: false,
        planSource: plan.source,
        plan: plan.tasks,
        nodeRecords: const [],
        synthesis: cancelToken?.isCancelled == true
            ? 'Orkestra dibatalkan sebelum selesai.'
            : 'Orkestra gagal dijalankan: $e',
      );
    }

    final nodeRecords = [
      for (final r in teamRun.results)
        BotTeamNodeRecord(
          nodeId: r.taskId,
          agentId: r.agentId,
          ok: r.success,
          output: r.output,
          error: r.error,
          durationMs: r.durationMs,
        ),
    ];
    var allNodesOk = teamRun.allSucceeded;
    var synthesis = teamRun.synthesis;

    // ── 2b. Re-plan otomatis (docs/58) — default off ─────────────────────
    // Node gagal tidak diulang buta: planner dipanggil ulang dengan konteks
    // kegagalan untuk menyusun DAG LANJUTAN (tugas yang sudah sukses tidak
    // diulang). Gagal parse replan = berhenti jujur, hasil parsial tetap
    // dilaporkan.
    var replansUsed = 0;
    if (maxReplans > 0 &&
        cancelToken?.isCancelled != true &&
        !allNodesOk) {
      final allResults = List<TaskResult>.of(teamRun.results);
      for (var attempt = 1;
          attempt <= maxReplans.clamp(1, 2) && !allNodesOk;
          attempt++) {
        if (cancelToken?.isCancelled == true) break;
        BotTeamPlan? replan;
        // docs/85 — buku besar: fakta + kegagalan ikut ke prompt replan.
        var ledgerBlock = ledger?.render() ?? '';
        // docs/87 — kurasi opsional via LLM (fail-open: gagal → blok mentah).
        final curator = ledgerCurator;
        if (curator != null && ledgerBlock.isNotEmpty) {
          try {
            final curated = await curator(ledgerBlock);
            if (curated != null && curated.trim().isNotEmpty) {
              ledgerBlock = curated.trim();
              _emit('team.ledger_curated', {
                'run_id': runId,
                'chars': ledgerBlock.length,
              });
            }
          } catch (_) {} // best-effort — blok mentah tetap dipakai
        }
        try {
          final replanTurn = await plannerTurn(_replanPrompt(
            goalTrim,
            members.all,
            allResults,
            nodeRecords,
            maxOutputChars,
            ledgerBlock: ledgerBlock,
          ));
          tokens += replanTurn.tokensUsed;
          toolCalls += replanTurn.toolCallCount;
          replan = parseBotTeamPlan(replanTurn.text, agentIds: [
            for (final a in members.all) a.id,
          ]);
        } catch (_) {
          replan = null;
        }
        if (replan == null) {
          _emit('team.replan_skipped', {
            'run_id': runId,
            'attempt': attempt,
            'reason': 'rencana replan tidak valid/kosong',
          });
          break;
        }
        // Id baru di-prefix agar tidak bentrok dengan run pertama.
        final tasks = [
          for (final n in replan.tasks)
            TaskNode(
              id: 'r${attempt}_${n.id}',
              prompt: n.prompt,
              agentId: n.agentId,
              dependsOn: [
                for (final d in n.dependsOn) 'r${attempt}_$d',
              ],
              metadata: n.metadata,
            ),
        ];
        mailbox?.registerNodes([for (final t in tasks) t.id]);
        final graph2 = TaskGraph();
        for (final n in tasks) {
          graph2.add(n);
        }
        _emit('team.replanned', {
          'run_id': runId,
          'attempt': attempt,
          'nodes': [for (final n in tasks) n.id],
        });
        final TeamRunResult run2;
        try {
          run2 = await runGraph(graph2);
        } catch (e) {
          _emit('team.replan_failed', {
            'run_id': runId,
            'attempt': attempt,
            'error': e.toString(),
          });
          break;
        }
        replansUsed = attempt;
        allNodesOk = run2.allSucceeded;
        allResults.addAll(run2.results);
        if (run2.synthesis.trim().isNotEmpty) synthesis = run2.synthesis;
        nodeRecords.addAll([
          for (final r in run2.results)
            BotTeamNodeRecord(
              nodeId: r.taskId,
              agentId: r.agentId,
              ok: r.success,
              output: r.output,
              error: r.error,
              durationMs: r.durationMs,
            ),
        ]);
      }
    }

    // Dibatalkan kooperatif: lompati review/verify — node tersisa memang
    // sudah dicatat gagal/cancel oleh orkestrator, tidak ada kerja lanjut.
    if (cancelToken?.isCancelled == true) {
      return BotTeamRunResult(
        runId: runId,
        teamId: teamId,
        goal: goalTrim,
        success: false,
        planSource: plan.source,
        plan: plan.tasks,
        nodeRecords: nodeRecords,
        synthesis: synthesis.isEmpty ? 'Run tim dibatalkan.' : synthesis,
      );
    }

    // ── 3. Review (critic) — advisory, bukan gate ─────────────────────────
    final criticSpec = critic ?? _byRole(AgentRole.critic);
    final verifyTrim = verifyCommand?.trim() ?? '';

    Future<String?> runReview() async {
      if (criticSpec == null) return null;
      final failedList = [
        for (final r in nodeRecords.where((r) => !r.ok))
          '- ${r.nodeId} (${r.agentId}): ${r.error ?? 'tanpa output'}',
      ].join('\n');
      try {
        final reviewTurn = await memberTurn(
          criticSpec,
          '__review',
          '''
Review hasil tim untuk tujuan:
$goalTrim

--- sintesis ---
$synthesis
--- akhir sintesis ---

Tugas GAGAL:
${failedList.isEmpty ? '(tidak ada)' : failedList}

Sebut cacat, risiko, dan langkah yang BELUM terverifikasi. Ringkas.''',
        );
        tokens += reviewTurn.tokensUsed;
        toolCalls += reviewTurn.toolCallCount;
        return reviewTurn.text.trim();
      } catch (e) {
        return '(review critic gagal: $e — bukan gate, diabaikan)';
      }
    }

    Future<VerifyOutcome> runFirstVerify() => runVerification(
          verifyTrim,
          workspacePath: workspacePath,
          sandbox: sandbox,
          unsandboxedFallback: unsandboxedFallback,
          timeout: verifyTimeout,
        );

    String? review;
    bool? verifyOk;
    int? verifyExit;
    VerifyOutcome? outcome;
    // Verifikasi paralel (docs/58, default off): review critic dan verify
    // pertama saling independen — dijalankan bersamaan untuk hemat
    // wall-clock. Default tetap urutan lama (review → verify).
    if (verifyConcurrent && criticSpec != null && verifyTrim.isNotEmpty) {
      final pair = await Future.wait<Object?>([runReview(), runFirstVerify()]);
      review = pair[0] as String?;
      outcome = pair[1] as VerifyOutcome;
      if (review != null) _emit('team.review_done', {'run_id': runId});
    } else {
      review = await runReview();
      if (review != null) _emit('team.review_done', {'run_id': runId});
      if (verifyTrim.isNotEmpty) outcome = await runFirstVerify();
    }

    // ── 4. Verify objektif + perbaikan terbatas (mewarisi kontrak Fase B) ─
    // Catatan flow analysis: `outcome` di-assign ulang di dalam loop perbaikan,
    // sehingga promotion `VerifyOutcome?` -> `VerifyOutcome` tidak bertahan di
    // kondisi loop. Salin ke lokal non-nullable `current` agar analisis ketat
    // lulus tanpa operator `!` (semantik loop perbaikan tidak berubah).
    final firstOutcome = outcome;
    if (firstOutcome != null) {
      verifyExit = firstOutcome.exitCode;
      var attempts = 1;
      verifyOk = firstOutcome.ok;
      var current = firstOutcome;
      final repairer = _byRole(AgentRole.coder) ?? members.all.first;
      for (var i = 1; !current.ok && i <= repairIterations.clamp(0, 3); i++) {
        final repair = await memberTurn(
          repairer,
          '__repair$i',
          '''
Verifikasi tim GAGAL (exit ${current.exitCode}); perintah:
  $verifyTrim

Task asli: $goalTrim

--- bukti kegagalan ---
${await _verifyEvidence(current.output)}
--- akhir bukti ---

$_repairInstruction''',
        );
        tokens += repair.tokensUsed;
        toolCalls += repair.toolCallCount;
        current = await runVerification(
          verifyTrim,
          workspacePath: workspacePath,
          sandbox: sandbox,
          unsandboxedFallback: unsandboxedFallback,
          timeout: verifyTimeout,
        );
        verifyExit = current.exitCode;
        attempts++;
        verifyOk = current.ok;
        _emit('team.verify', {
          'run_id': runId,
          'attempt': attempts,
          'ok': current.ok,
        });
      }
    }

    final success = allNodesOk && (verifyOk ?? true);
    // docs/87 — persist buku besar untuk run berikutnya (best-effort).
    if (ledger != null && ledgerStore != null) {
      try {
        ledgerStore.save(ledger.export());
      } catch (_) {} // best-effort — kegagalan filesystem tidak menggagalkan run
    }
    return BotTeamRunResult(
      runId: runId,
      teamId: teamId,
      goal: goalTrim,
      success: success,
      planSource: plan.source,
      plan: plan.tasks,
      nodeRecords: nodeRecords,
      synthesis: synthesis,
      review: review,
      verifyOk: verifyOk,
      verifyExitCode: verifyExit,
      tokensUsed: tokens,
      toolCallCount: toolCalls,
      replanCount: replansUsed,
      mailStats: mailbox?.stats() ?? const {},
      ledgerStats: ledger?.stats() ?? const {},
    );
  }

  String _tail(String s) {
    if (s.length <= maxOutputChars) return s;
    return '${s.substring(s.length - maxOutputChars)}\n'
        '\u2026[tail terpotong ke $maxOutputChars karakter terakhir]';
  }

  /// Sanitasi tail output untuk event live: karakter kontrol dibuang,
  /// dibatasi 200 karakter terakhir (payload event tetap ringan).
  static String _eventTail(String s) {
    final clean =
        s.replaceAll(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]'), ' ').trim();
    return clean.length <= 200
        ? clean
        : '\u2026${clean.substring(clean.length - 200)}';
  }

  /// Pool isolate untuk ekstraksi bukti kegagalan dari output verifikasi
  /// besar (docs/58): regex/string di atas output puluhan ribu karakter
  /// adalah kerja CPU yang tidak perlu memblokir event loop runtime.
  static final IsolatePool _digestPool = IsolatePool(maxWorkers: 1);

  /// Bukti kegagalan untuk prompt repair (docs/58): output kecil dilewati
  /// apa adanya (bounded _tail); output besar diekstraksi garis kegagalannya
  /// di worker isolate — fallback jujur ke tail biasa bila isolate gagal.
  Future<String> _verifyEvidence(String output) async {
    if (output.length <= 4000) return _tail(output);
    try {
      final digest = await _digestPool.run(tikoVerifyFailureDigest, output);
      return 'Garis kegagalan (ekstraksi isolate dari '
          '${output.length} karakter):\n$digest\n\n'
          '--- tail ${maxOutputChars} karakter terakhir ---\n'
          '${_tail(output)}';
    } catch (_) {
      // best-effort: isolate gagal → tail biasa, repair tetap jalan
      return _tail(output);
    }
  }

  /// Prompt re-plan (docs/58): konteks kegagalan + hasil sukses, minta DAG
  /// LANJUTAN — tugas yang sudah sukses tidak boleh diulang.
  static String _replanPrompt(
    String goal,
    List<AgentSpec> roster,
    List<TaskResult> results,
    List<BotTeamNodeRecord> records,
    int maxChars, {
    String? ledgerBlock,
  }) {
    final rosterList = [
      for (final a in roster)
        '- ${a.id} (${a.role.name}): ${_oneLine(a.systemPrompt)}',
    ].join('\n');
    String cut(String s) {
      if (s.length <= maxChars) return s;
      return '${s.substring(s.length - maxChars)}\u2026[tail terpotong]';
    }

    final done = [
      for (final r in results.where((r) => r.success))
        '- ${r.taskId}: ${cut(r.output.isEmpty ? '(tanpa output)' : r.output)}',
    ].join('\n');
    final failed = [
      for (final r in records.where((r) => !r.ok))
        '- ${r.nodeId} (${r.agentId}): ${r.error ?? 'tanpa output'}',
    ].join('\n');
    return '''
Sebagian tugas tim GAGAL. Susun ULANG rencana lanjutan untuk tujuan berikut.
Balas HANYA JSON — tanpa penjelasan — bentuk persis:
{"tasks":[{"id":"<pendek>","prompt":"<instruksi konkret>","agent":"<id anggota>","depends_on":["<id>"]}]}

Aturan: maksimum 12 tugas; hanya SISA pekerjaan (jangan ulang tugas yang
sudah sukses — hasilnya sudah tersedia); agent WAJIB salah satu id di bawah;
depends_on hanya menunjuk id tugas baru; prompt per tugas spesifik dan
mandiri (agent tidak melihat percakapan ini).

Tujuan:
$goal

Anggota tim:
$rosterList

Tugas SUDAH SELESAI (hasil tersedia, jangan diulang):
${done.isEmpty ? '(tidak ada)' : done}

Tugas GAGAL (perbaiki akar penyebabnya):
${failed.isEmpty ? '(tidak ada)' : failed}
${ledgerBlock == null || ledgerBlock.isEmpty ? '' : '\n$ledgerBlock'}'''.trim();
  }

  AgentSpec? _byRole(AgentRole role) => members.byRole(role);

  /// Sintesis: bila ada summarizer, satu turn rangkuman; kalau tidak,
  /// gabungan deterministik (bukan klaim model).
  Future<String> _synthesizer(String goal, List<TaskResult> results) async {
    final summarizer = _byRole(AgentRole.summarizer);
    final body = [
      for (final r in results)
        '[${r.taskId} via ${r.agentId}]\n'
            '${r.success ? r.output : 'GAGAL: ${r.error}'}',
    ].join('\n\n');
    if (summarizer == null) {
      return [
        if (goal.isNotEmpty) 'Tujuan: $goal',
        body,
      ].join('\n\n');
    }
    try {
      final turn = await memberTurn(
        summarizer,
        '__synthesis',
        '''
Gabungkan hasil anggota tim berikut menjadi jawaban akhir yang ringkas dan
jujur untuk tujuan: ${goal.isEmpty ? '(tanpa tujuan eksplisit)' : goal}

Team bertanda GAGAL harus tetap disebut gagal — jangan diklaim berhasil.

--- hasil ---
$body
--- akhir hasil ---''',
      );
      final text = turn.text.trim();
      if (text.isNotEmpty) return text;
    } catch (_) {
      // Sintesis LLM gagal → gabungan deterministik (jujur & tidak kosong).
    }
    return body;
  }

}

/// Fase C — integrasi orkestra ke [TikoRuntime]: satu panggilan API untuk
/// "capai tujuan X dengan tim bot". Session/channel khusus `team:` supaya
/// log turn tiap anggota terpisah rapi dari chat biasa; tool anggota
/// difilter per allowlist; budget per anggota tetap `BudgetGuard` host.
extension BotTeamWiring on TikoRuntime {
  /// Tool coding bawaan untuk turn perbaikan verifikasi (gate Fase B).
  static const Set<String> defaultCoderTools = {
    'read_file', 'list_dir', 'grep', 'write_file', 'patch_file',
    'verify_project', 'unzip_archive', 'datetime',
  };

  /// Roster efektif: tim tersimpan bila [saved] beranggota, selain itu
  /// roster bawaan ([AgentTeamTool.defaultRegistry]).
  List<AgentSpec> rosterFor(BotTeamDoc? saved) {
    if (saved != null && saved.members.isNotEmpty) return saved.members;
    return AgentTeamTool.defaultRegistry.all;
  }

  /// Orkestra tim: [teamId] menunjuk tim tersimpan (`tiko team save` /
  /// REST `/v1/teams`); null = tim bawaan (planner, researcher, coder,
  /// critic, summarizer). [verifyCommand] menyalakan gate objektif Fase B:
  /// sukses akhir menuntut exit 0, plus maksimal [repairIterations] turn
  /// perbaikan oleh anggota coder bila verifikasi gagal.
  Future<BotTeamRunResult> runBotTeam({
    required String goal,
    String? teamId,
    String? verifyCommand,
    int maxConcurrency = 4,
    int repairIterations = 1,
    Duration verifyTimeout = const Duration(seconds: 180),
    bool? unsandboxedVerification,
    Set<String>? extraCoderTools,
    void Function(String nodeId, String agentId, bool starting)? onNodeEvent,
    int? maxSlotChars,
  }) async {
    final goalTrim = goal.trim();
    final runId =
        't${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    final cancelToken = CancellationToken();
    swarmControl.startRun(
      runId: runId,
      teamId: teamId ?? 'adhoc',
      goal: goalTrim,
    );
    final savedDoc = teamId == null ? null : botTeamStore.get(teamId);
    final roster = rosterFor(savedDoc);
    final registry = AgentRegistry();
    for (final spec in roster) {
      registry.register(spec);
    }
    final eco = resourceProfile == 'eco';
    // Token-efficiency (docs/51): null = ikut konfigurasi
    // `agent.team_max_slot_chars` (default 0 = off).
    final slotCap = maxSlotChars ?? config.teamMaxSlotChars;

    // docs/59 — auto-tune (default off dua lapis): evaluasi kandidat elevasi
    // knob orkestra untuk run ini. Elevasi in-memory, tidak pernah mengubah
    // config global; operator SELALU menang (fitur yang sudah on via config
    // tidak dikandidatkan). Event jujur untuk setiap aktivasi/skip.
    final tuner = autoTuner;
    AutoTuneEvaluation? tuneEval;
    if (tuner != null) {
      try {
        // docs/60 — profil autopilot: semua fitur dianggap sudah on (tidak
        // membakar budget elevasi untuk fitur yang memang sudah aktif).
        tuneEval = tuner.evaluateForTeamRun(goal: goalTrim, alreadyOn: {
          if (config.teamReplanMax > 0 || AutonomyProfile.active(config))
            AutoFeature.teamReplan,
          if (config.teamMailbox || AutonomyProfile.active(config))
            AutoFeature.teamMailbox,
          if (config.teamNested || AutonomyProfile.active(config))
            AutoFeature.teamNested,
          if (config.teamVerifyConcurrent || AutonomyProfile.active(config))
            AutoFeature.teamVerifyConcurrent,
          if (config.teamLedger || AutonomyProfile.active(config))
            AutoFeature.teamLedger,
        });
        final grant = tuneEval.grant;
        if (grant.activated.isNotEmpty) {
          events.emit('team.autotune', {
            'run_id': runId,
            'features': [
              for (final f in grant.activated) autoFeatureName(f),
            ],
            'reasons': {
              for (final e in grant.reasons.entries)
                autoFeatureName(e.key): e.value,
            },
          });
        } else if (tuneEval.skippedReason != null) {
          events.emit('team.autotune_skipped', {
            'run_id': runId,
            'reason': tuneEval.skippedReason,
          });
        }
      } catch (_) {
        tuneEval = null;
      } // best-effort: auto-tune tidak pernah menggagalkan run tim
    }
    final grant0 = tuneEval?.grant ?? AutoTuneGrant.off;

    Future<ChatRunResult> memberTurn(
      AgentSpec agent,
      String slot,
      String prompt, {
      List<Tool> extraTools = const [],
    }) {
      final sessionId =
          'team:${teamId ?? 'adhoc'}:${agent.id}:'
          '${DateTime.now().microsecondsSinceEpoch}';
      swarmControl.trackSession(runId, sessionId);
      final allow = agent.toolAllowlist;
      final isRepair = slot.startsWith('__repair');
      final filter = isRepair
          ? {
              ...defaultCoderTools,
              if (extraCoderTools != null) ...extraCoderTools,
            }
          : allow == null
              // Tanpa allowlist eksplisit → tanpa tool (fail-closed, kontrak
              // sama dengan agent_team P2-2).
              ? const <String>{}
              : allow.isEmpty
                  ? null
                  : Set.of(allow);
      return chatWithStatus(
        prompt,
        sessionId: sessionId,
        channel: 'team',
        userKey: 'team',
        toolFilter: filter,
        configOverride: AgentConfig(
          maxIterations: agent.maxTurns,
          maxTokensPerTask: eco ? 20000 : config.maxTokensPerTask,
          maxWallClockSec: eco ? 120 : config.maxWallClockSec,
          maxToolCalls: eco ? 12 : config.maxToolCalls,
          preferredTier: modelTierToRouterTier(agent.modelTier),
        ),
        personaPrompt: agent.systemPrompt.isEmpty ? null : agent.systemPrompt,
        // Progres fine-grained (docs/48): tool live per-node → snapshot
        // papan swarm + event bus (Mission Control/SDK TikoStream).
        onToolStart: (toolName) {
          swarmControl.nodeProgress(runId, slot, tool: toolName);
          events.emit('team.node_progress', {
            'run_id': runId,
            'node': slot,
            'agent': agent.id,
            'tool': toolName,
          });
        },
        extraTools: extraTools,
      );
    }

    final plannerMember = roster.firstWhere(
      (a) => a.role == AgentRole.planner,
      orElse: () => roster.first,
    );
    final runner = BotTeamRunner(
      members: registry,
      plannerTurn: (prompt) {
        final sessionId =
            'team:${teamId ?? 'adhoc'}:__plan:'
            '${DateTime.now().microsecondsSinceEpoch}';
        swarmControl.trackSession(runId, sessionId);
        return chatWithStatus(
          prompt,
          sessionId: sessionId,
          channel: 'team',
          userKey: 'team',
          toolFilter: const <String>{},
          configOverride: AgentConfig(
            maxIterations: 4,
            maxTokensPerTask: eco ? 20000 : config.maxTokensPerTask,
            maxWallClockSec: eco ? 120 : config.maxWallClockSec,
            maxToolCalls: 0,
          ),
          personaPrompt:
              plannerMember.systemPrompt.isEmpty
                  ? null
                  : plannerMember.systemPrompt,
        );
      },
      memberTurn: memberTurn,
      workspacePath: workspace,
      maxConcurrency: maxConcurrency.clamp(1, 8).toInt(),
      maxSlotChars: slotCap,
      // docs/59 — elevasi auto-tune: operator tetap menang, elevasi hanya
      // mengisi knob yang masih 0/false untuk run ini (in-memory).
      // docs/60 — profil autopilot: base knob dinaikkan dari config profil;
      // config operator eksplisit tetap menang (AutonomyProfile menang only
      // bila knob operator masih 0/false).
      maxReplans: effectiveTeamReplanMax(
        configured: AutonomyProfile.teamReplanMax(config),
        grant: grant0,
      ),
      enableMailbox: effectiveTeamFlag(
        configured: config.teamMailbox || AutonomyProfile.active(config),
        grant: grant0,
        feature: AutoFeature.teamMailbox,
      ),
      allowSubteams: effectiveTeamFlag(
        configured: config.teamNested || AutonomyProfile.active(config),
        grant: grant0,
        feature: AutoFeature.teamNested,
      ),
      verifyConcurrent: effectiveTeamFlag(
        configured:
            config.teamVerifyConcurrent || AutonomyProfile.active(config),
        grant: grant0,
        feature: AutoFeature.teamVerifyConcurrent,
      ),
      // Buku besar tim (docs/85, `agent.team_ledger`): default off; profil
      // autopilot (docs/60 §3 "orkestra tim penuh") menyalakannya juga.
      // docs/87 — kini juga kandidat elevasi auto-tune (whitelist
      // `autotune.team_ledger`); operator selalu menang.
      enableLedger: effectiveTeamFlag(
        configured: config.teamLedger || AutonomyProfile.active(config),
        grant: grant0,
        feature: AutoFeature.teamLedger,
      ),
      // docs/87 — persistensi lintas-run (opt-in `agent.team_ledger_persist`):
      // satu file JSON di dataDir; seed di awal run + simpan atomik di akhir.
      ledgerStorePath: config.teamLedgerPersist &&
              (config.teamLedger || AutonomyProfile.active(config))
          ? p.join(dataDir, 'team_ledger_store.json')
          : null,
      // docs/87 — kurasi buku besar sebelum re-plan (opt-in
      // `agent.team_ledger_curate`): satu panggilan LLM murah tanpa tool;
      // gagal → blok mentah tetap dipakai (fail-open).
      ledgerCurator: config.teamLedgerCurate
          ? (block) async {
              final sessionId =
                  'team:${teamId ?? 'adhoc'}:__ledger:'
                  '${DateTime.now().microsecondsSinceEpoch}';
              swarmControl.trackSession(runId, sessionId);
              final r = await chatWithStatus(
                'Kurasi buku besar tim berikut menjadi maksimal 10 baris '
                'fakta paling penting untuk re-plan. Pertahankan angka, '
                'path, nama, dan status gagal. Balas HANYA isi buku besar '
                'terkurasi tanpa pembuka/penutup.\n\n$block',
                sessionId: sessionId,
                channel: 'team',
                userKey: 'team',
                toolFilter: const <String>{},
                configOverride: AgentConfig(
                  maxIterations: 1,
                  maxTokensPerTask: eco ? 2000 : 4000,
                ),
              );
              return r.success ? r.text : null;
            }
          : null,
      emitEvent: (type, data) {
        events.emit(type, data);
        _feedSwarm(runId, type, data);
      },
      onNodeEvent: onNodeEvent,
      sandbox: SandboxRunner(kind: sandboxKind, workspacePath: workspace),
    );

    BotTeamRunResult result;
    try {
      result = await runner.run(
        goal: goal,
        teamId: teamId,
        runIdOverride: runId,
        cancelToken: cancelToken,
        verifyCommand: verifyCommand,
        repairIterations: repairIterations,
        verifyTimeout: verifyTimeout,
        unsandboxedFallback: unsandboxedVerification ?? config.sandboxAllowHostExec,
      );
    } catch (e) {
      swarmControl.runFinished(
        runId,
        success: false,
        cancelled: cancelToken.isCancelled,
      );
      rethrow;
    }
    swarmControl.runFinished(
      runId,
      success: result.success,
      cancelled: cancelToken.isCancelled,
    );
    events.emit('team.finished', {
      'run_id': result.runId,
      'team_id': result.teamId,
      'success': result.success,
      'nodes': result.nodeRecords.length,
    });
    try {
      // docs/59 — sinyal untuk heuristik run berikutnya; kegagalan run
      // menjadi kandidat re-plan otomatis (budget + cooldown tetap berlaku).
      tuner?.recordTeamRun(
        success: result.success,
        failedNodes: result.nodeRecords.where((r) => !r.ok).length,
        nodeCount: result.nodeRecords.length,
      );
    } catch (_) {} // best-effort
    try {
      // Laporan adalah data terbaik — kegagalan filesystem tidak boleh
      // menggagalkan hasil orkestra yang sudah selesai dihitung.
      await botTeamStore.saveRunReport(result.toJson());
    } catch (_) {} // best-effort
    try {
      // docs/60 — event `report.ready`: sinyal laporan otonom untuk host
      // (webhook/delivery). Payload bebas-konten panjang: ringkasan di-cap.
      final summary = result.synthesis.trim();
      events.emit('report.ready', {
        'source': 'team',
        'run_id': result.runId,
        'success': result.success,
        'node_total': result.nodeRecords.length,
        'replan_count': result.replanCount,
        if (config.autonomy.reportChannel.isNotEmpty)
          'channel': config.autonomy.reportChannel,
        'summary':
            summary.length > 500 ? '${summary.substring(0, 500)}…' : summary,
      });
    } catch (_) {} // best-effort
    return result;
  }

  /// Cermin event `team.*` ke registri Mission Control (best-effort; event
  /// dari runner selalu valid untuk run [runId] yang sedang berjalan).
  void _feedSwarm(
    String runId,
    String type,
    Map<String, dynamic> data,
  ) {
    switch (type) {
      case 'team.planned':
        final nodes = data['nodes'];
        swarmControl.setPlanned(
          runId: runId,
          nodeIds: nodes is List
              ? nodes.whereType<String>().toList(growable: false)
              : const <String>[],
        );
      case 'team.node_started':
        final node = data['node'];
        final agent = data['agent'];
        if (node is String && agent is String) {
          swarmControl.nodeStarted(runId, node, agent);
        }
      case 'team.node_finished':
        final node = data['node'];
        if (node is String) {
          swarmControl.nodeFinished(
            runId,
            node,
            ok: data['ok'] == true,
            error: data['error'] is String ? data['error'] as String : null,
            output: data['output'] is String ? data['output'] as String : null,
          );
        }
    }
  }
}
