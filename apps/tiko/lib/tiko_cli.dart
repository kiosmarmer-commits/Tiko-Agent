import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:tiko_tui/tiko_tui.dart';

/// Opsi global CLI tiko hasil [parseTikoArgs].
class TikoArgs {
  const TikoArgs({
    this.configPath = 'config/agent.yaml',
    this.jsonOut = false,
    this.safe = true,
    this.probe = false,
    this.fix = false,
    this.binList = const [],
    this.preset,
    this.mode = 'auto',
    this.help = false,
    this.rest = const [],
    this.profile,
    this.usePreset,
  });

  final String configPath;
  final bool jsonOut;
  final bool safe;
  final bool probe;

  /// F8.4 — `tiko doctor --fix`: provisioning toolchain registry setelah
  /// konfirmasi user.
  final bool fix;

  /// Hermes S14 — seleksi toolchain untuk `doctor --fix` (nilai `--bin`,
  /// boleh dipisah koma dan diulang): nama bin/alias bahasa/paket apt.
  final List<String> binList;

  /// Hermes S14 — preset seleksi (`core`|`all`); null = ikuti mode default
  /// (core di non-TTY, picker interaktif di TTY).
  final String? preset;
  final String mode;
  final bool help;
  final List<String> rest;

  /// M2 (docs/30) — `--profile NAME`: jalankan perintah dalam home profil
  /// terdaftar (menimpa `TIKO_HOME`/`TIKO_CONFIG` bila disetel bersamaan).
  final String? profile;

  /// C7 (docs/40) — `--use-preset NAME`: pilih preset config ala Codex
  /// profile (section `presets.<nama>` di agent.yaml) untuk overlay
  /// `default_chat` dan security profile. Terpisah dari [preset] (doctor
  /// toolchain) dan [profile] (home profil).
  final String? usePreset;
}

/// Parse opsi global CLI tiko. Opsi `--mode`/`--config` tanpa nilai jatuh ke
/// [TikoArgs.rest] (perilaku sama dengan implementasi awal di bin/tiko.dart).
TikoArgs parseTikoArgs(List<String> argv) {
  var configPath = 'config/agent.yaml';
  var jsonOut = false;
  var safe = true;
  var probe = false;
  var fix = false;
  var mode = 'auto';
  var help = false;
  String? profile;
  final binList = <String>[];
  String? preset;
  String? usePreset;
  final rest = <String>[];
  for (var i = 0; i < argv.length; i++) {
    final a = argv[i];
    if (a == '--config' && i + 1 < argv.length) {
      configPath = argv[++i];
    } else if (a == '--json') {
      jsonOut = true;
    } else if (a == '--no-safe') {
      safe = false;
    } else if (a == '--probe') {
      probe = true;
    } else if (a == '--fix') {
      fix = true;
    } else if (a == '--bin' && i + 1 < argv.length) {
      binList.addAll(
        argv[++i].split(',').map((e) => e.trim()).where((e) => e.isNotEmpty),
      );
    } else if (a == '--preset' && i + 1 < argv.length) {
      preset = argv[++i].trim();
    } else if (a == '--mode' && i + 1 < argv.length) {
      mode = argv[++i];
    } else if (a == '--profile' && i + 1 < argv.length) {
      profile = argv[++i];
    } else if (a == '--use-preset' && i + 1 < argv.length) {
      usePreset = argv[++i].trim();
    } else if (a == '-h' || a == '--help') {
      help = true;
    } else {
      rest.add(a);
    }
  }
  return TikoArgs(
    configPath: configPath,
    jsonOut: jsonOut,
    safe: safe,
    probe: probe,
    fix: fix,
    binList: binList,
    preset: preset,
    mode: mode,
    help: help,
    profile: profile,
    usePreset: usePreset,
    rest: rest,
  );
}

/// Hasil parsing argumen `tiko setup`.
class SetupArgs {
  const SetupArgs({
    this.provider = 'mock',
    this.workspace = '.',
    this.force = false,
    this.interactive = false,
    this.smoke = false,
  });

  final String provider;
  final String workspace;
  final bool force;
  final bool interactive;

  /// F1 — jalankan satu turn agentic pasca-setup sebagai bukti akhir:
  /// pertanyaan kalkulasi harus memicu tool `calc` dan menghasilkan angka.
  final bool smoke;
}

/// Parse argumen `tiko setup`; null bila ada opsi tak dikenal (pesan
/// dilaporkan lewat [onUnknown], pemanggil men-set exit code).
SetupArgs? parseSetupArgs(
  List<String> args, {
  void Function(String message)? onUnknown,
}) {
  var provider = 'mock';
  var workspace = '.';
  var force = false;
  var interactive = false;
  var smoke = false;
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--provider' && i + 1 < args.length) {
      provider = args[++i];
    } else if (args[i] == '--workspace' && i + 1 < args.length) {
      workspace = args[++i];
    } else if (args[i] == '--force') {
      force = true;
    } else if (args[i] == '--interactive') {
      interactive = true;
    } else if (args[i] == '--smoke') {
      smoke = true;
    } else {
      onUnknown?.call('Opsi setup tidak dikenal: ${args[i]}');
      return null;
    }
  }
  return SetupArgs(
    provider: provider,
    workspace: workspace,
    force: force,
    interactive: interactive,
    smoke: smoke,
  );
}

/// Baca nilai config untuk path `tiko config get` yang didukung.
String getCfg(TikoConfig c, String path) {
  switch (path) {
    case 'default_provider':
    case 'providers.default':
      return c.defaultProvider;
    case 'workspace':
      return c.workspace;
    case 'api.port':
      return '${c.apiPort}';
    case 'data_dir':
      return c.dataDir;
    default:
      return '(gunakan config show; path $path)';
  }
}

/// Fase 56 (Fase C, docs/33 §7) — parse nilai mentah `tiko config agent set
/// `<path> <value>`` menjadi nilai bertipe sesuai spesifikasi whitelist
/// [AgentConfigApi.whitelist]. Melempar [ArgumentError] bila tipe tidak
/// cocok (patch akan menolaknya — fail-closed, tidak ada penulisan parsial).
dynamic parseAgentConfigValue(String path, String raw) {
  final spec = AgentConfigApi.whitelist[path];
  if (spec == null) {
    throw ArgumentError("path '$path' tidak ada di whitelist config agent");
  }
  if (spec == 'bool') {
    if (raw == 'true') return true;
    if (raw == 'false') return false;
    throw ArgumentError("nilai '$path' wajib true|false");
  }
  if (spec.startsWith('int:')) {
    final n = int.tryParse(raw);
    if (n == null) {
      throw ArgumentError("nilai '$path' wajib integer");
    }
    return n;
  }
  if (spec.startsWith('num:')) {
    final n = num.tryParse(raw);
    if (n == null) {
      throw ArgumentError("nilai '$path' wajib angka");
    }
    return n;
  }
  if (spec == 'list') {
    final inner = raw.startsWith('[') && raw.endsWith(']')
        ? raw.substring(1, raw.length - 1)
        : raw;
    return inner
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }
  return raw;
}

/// Fase 56 (Fase C) — render snapshot `tiko config agent list` untuk output
/// teks (bukan `--json`). Nilai secret non-env sudah disamarkan di snapshot.
String formatAgentConfigSnapshot(Map<String, dynamic> snap) {
  final buf = StringBuffer()
    ..writeln('config: ${snap['config_path']} revision=${snap['revision']}');
  final sections = <String, dynamic>{
    if (snap['sections'] is Map)
      for (final e in (snap['sections'] as Map).entries)
        '${e.key}': e.value,
    if (snap['agent'] is Map) 'agent': snap['agent'],
  };
  for (final section in sections.entries) {
    if (section.value is! Map) continue;
    for (final key in (section.value as Map).keys) {
      final path = section.key == 'agent'
          ? 'agent.$key'
          : '${section.key}.$key';
      buf
        ..write(path)
        ..write(' = ')
        ..writeln((section.value as Map)[key]);
    }
  }
  return buf.toString().trimRight();
}

/// Perintah slash yang dilengkapi tab pada REPL chat.
/// UIUX-NEWUSER (docs/75): chatCommands kini diturunkan dari
/// [SlashCommandRegistry.builtin] (tiko_tui) — satu sumber kebenaran
/// bersama autocomplete TUI dan teks `/help`, sehingga tidak ada lagi
/// perintah yang dijanjikan completer tapi tidak ditangani.
final chatCommands = [
  for (final command in SlashCommandRegistry.builtin) '/${command.name}',
];

/// Completer REPL chat: saring [chatCommands] yang berawalan [token].
List<String> chatCompleter(String prefix, String token) => [
  for (final command in chatCommands)
    if (command.startsWith(token)) command,
];

/// docs/76 — parser argumen `/insights [hari]`: default 30, clamp 1..365
/// (paritas clamp `GET /v1/insights` di gateway).
int parseInsightsDays(String arg) {
  final days = int.tryParse(arg.trim()) ?? 30;
  return days < 1 ? 1 : (days > 365 ? 365 : days);
}

/// docs/76 — parser argumen `/history [n]`: default 20, clamp 1..100.
int parseHistoryLimit(String arg) {
  final n = int.tryParse(arg.trim()) ?? 20;
  return n < 1 ? 1 : (n > 100 ? 100 : n);
}

String _oneLine(String text, int max) {
  final flat = text.replaceAll('\n', ' ').trim();
  return flat.length <= max ? flat : '${flat.substring(0, max)}…';
}

/// docs/76 — baris `/insights [hari]`: format terminal yang sama dengan
/// daemon (`insightsFormatTerminal`) agar output lokal & remote identik.
List<String> formatInsightsLines(Map<String, dynamic> report) {
  final text = insightsFormatTerminal(report).trim();
  if (text.isEmpty) return ['insights: tidak ada data'];
  final lines = text.split('\n');
  // docs/78 — lampiran observability optimasi dari runtime.
  final cache = report['cache_accounting'] as Map<String, dynamic>?;
  if (cache != null && cache['enabled'] == true) {
    final rate = (cache['aggregate_hit_rate'] as num?) ?? 0.0;
    lines.add(
      'cache prompt: hit-rate ${(rate * 100).toStringAsFixed(1)}%',
    );
  }
  final toolCache = report['tool_cache'] as Map<String, dynamic>?;
  if (toolCache != null && toolCache['enabled'] != false) {
    lines.add(
      'cache tool: hits=${toolCache['hits'] ?? 0} '
      'misses=${toolCache['misses'] ?? 0} '
      'entries=${toolCache['entries'] ?? 0}',
    );
  }
  return lines;
}

/// docs/76 — baris `/memory <query>`: fakta memori jangka panjang,
/// difilter substring case-insensitive pada teks/kind (query kosong =
/// semua), maks 10 ditampilkan.
List<String> formatMemoryLines(
  List<Map<String, dynamic>> memories,
  String query,
) {
  final q = query.trim().toLowerCase();
  final shown = [
    for (final m in memories)
      if (q.isEmpty ||
          '${m['text'] ?? ''}'.toLowerCase().contains(q) ||
          '${m['kind'] ?? ''}'.toLowerCase().contains(q))
        m,
  ];
  if (shown.isEmpty) {
    return [
      q.isEmpty
          ? 'memory: kosong — belum ada fakta tersimpan'
          : 'memory: tidak ada fakta cocok "$query"',
    ];
  }
  return [
    'memory: ${shown.length} fakta${q.isEmpty ? '' : ' cocok "$query"'}'
        ' (maks 10 ditampilkan)',
    for (final m in shown.take(10))
      '  [${m['kind'] ?? 'fact'}] ${_oneLine('${m['text'] ?? ''}', 96)}',
  ];
}

/// docs/76 — baris `/history [n]`: pesan terakhir sesi (oldest-first,
/// sama seperti `GET /v1/sessions/<id>/messages`).
List<String> formatHistoryLines(List<Map<String, dynamic>> messages) {
  if (messages.isEmpty) return ['history: sesi masih kosong'];
  return [
    'history: ${messages.length} pesan terakhir',
    for (final m in messages)
      '  ${m['role'] ?? '?'}: ${_oneLine('${m['content'] ?? ''}', 96)}',
  ];
}

/// docs/76 — baris `/skills`: skill dari registry runtime (lokal) atau
/// `GET /v1/skills` (remote), bentuk JSON sama (`Skill.toJson`).
List<String> formatSkillsLines(List<Map<String, dynamic>> skills) {
  if (skills.isEmpty) return ['skills: belum ada skill terdaftar'];
  return [
    'skills: ${skills.length} skill',
    for (final s in skills)
      '  ${s['slug'] ?? s['name'] ?? '?'} v${s['version'] ?? 1}'
          ' [${s['status'] ?? '-'}] uses=${s['uses'] ?? 0}'
          ' ${_oneLine('${s['description'] ?? ''}', 56)}',
  ];
}

/// docs/77 — baris `/lessons`: lesson refleksi dari runtime (lokal) atau
/// `GET /v1/lessons` (remote), bentuk JSON sama (`Lesson.toJson`).
List<String> formatLessonsLines(List<Map<String, dynamic>> lessons) {
  if (lessons.isEmpty) {
    return ['lessons: belum ada pelajaran refleksi (butuh sesi interaksi)'];
  }
  return [
    'lessons: ${lessons.length} pelajaran',
    for (final l in lessons)
      '  ${l['id'] ?? '?'} [${l['is_successful'] == true ? 'ok' : 'korektif'}]'
          ' diperkuat ${l['times_reinforced'] ?? 0}x'
          ' ${_oneLine('${l['insight'] ?? ''}', 56)}',
  ];
}

/// docs/77 — baris `/lessons distill`: ringkasan distilasi
/// (`LessonDistillResult.toJson`).
List<String> formatDistillLines(Map<String, dynamic> result) {
  final distilled = (result['distilled'] as List<dynamic>? ?? const []);
  return [
    'distill: ${distilled.length} draft skill dibuat'
        '${result['findings'] is List && (result['findings'] as List).isNotEmpty ? ' (ada temuan)' : ''}',
    for (final slug in distilled) '  + $slug (status=draft)',
    for (final f in (result['findings'] as List<dynamic>? ?? const []))
      '  ! $f',
  ];
}

/// docs/76 — baris `/pause` & `/resume` dari snapshot ESTOP daemon/runtime.
List<String> formatEstopLines(Map<String, dynamic> snapshot) {
  final engaged = snapshot['engaged'] == true;
  final reason = snapshot['reason'];
  return [
    engaged
        ? 'pause: ESTOP aktif${reason == null ? '' : ' — $reason'}'
        : 'resume: ESTOP dilepas — pekerjaan baru diterima',
    if (snapshot['engaged_at'] != null)
      '  engaged_at: ${snapshot['engaged_at']}',
  ];
}

/// UIUX-NEWUSER: keputusan perilaku `tiko` yang dijalankan tanpa argumen.
/// Pemisahan ke helper murni agar kebijakan bisa diuji tanpa menjalankan
/// main() (lihat test/tiko_cli_test.dart).
enum BareInvocationAction {
  /// Konfigurasi belum ada + TTY interaktif: jalankan wizard setup
  /// interaktif (onboarding pengguna baru di terminal).
  runSetup,

  /// Konfigurasi sudah ada + TTY: tampilkan usage plus tips singkat
  /// (exit 0) — bukan error bagi pengguna yang sekadar mencoba.
  showUsageWithTips,

  /// Non-TTY (pipeline/CI): perilaku lama — usage ke stdout + exit 2 —
  /// agar skrip lama yang mengandalkan exit code tidak berubah.
  legacyUsage,
}

/// Hasil keputusan [bareInvocationDecision].
class BareInvocationDecision {
  const BareInvocationDecision({required this.action, required this.exitCode});

  final BareInvocationAction action;
  final int exitCode;
}

/// Tentukan aksi `tiko` tanpa argumen berdasarkan keberadaan file config
/// dan status TTY. Fail-closed: kondisi yang tidak pasti (non-TTY) selalu
/// kembali ke perilaku lama.
BareInvocationDecision bareInvocationDecision({
  required bool configExists,
  required bool tty,
}) {
  if (!configExists && tty) {
    return const BareInvocationDecision(
      action: BareInvocationAction.runSetup,
      exitCode: 0,
    );
  }
  if (tty) {
    return const BareInvocationDecision(
      action: BareInvocationAction.showUsageWithTips,
      exitCode: 0,
    );
  }
  return const BareInvocationDecision(
    action: BareInvocationAction.legacyUsage,
    exitCode: 2,
  );
}

/// Baris `/help` TUI — diturunkan dari deskripsi [SlashCommandRegistry.builtin]
/// agar handler lokal dan remote selalu paritas tanpa duplikasi teks.
List<String> tuiHelpLines() => [
  'Perintah Tiko:',
  for (final command in SlashCommandRegistry.builtin)
    '  /${command.name.padRight(9)} ${command.description}',
  'Teks biasa dikirim ke agent. Tab melengkapi /command.',
];
