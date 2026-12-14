import 'package:tiko/tiko_cli.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:tiko_tui/tiko_tui.dart';

void main() {
  group('parseTikoArgs', () {
    test('default tanpa argumen', () {
      final a = parseTikoArgs([]);
      expect(a.configPath, 'config/agent.yaml');
      expect(a.jsonOut, isFalse);
      expect(a.safe, isTrue);
      expect(a.probe, isFalse);
      expect(a.mode, 'auto');
      expect(a.help, isFalse);
      expect(a.rest, isEmpty);
    });

    test('semua opsi global terbaca', () {
      final a = parseTikoArgs([
        '--config',
        '/tmp/agent.yaml',
        '--json',
        '--no-safe',
        '--probe',
        '--mode',
        'embedded',
        'status',
      ]);
      expect(a.configPath, '/tmp/agent.yaml');
      expect(a.jsonOut, isTrue);
      expect(a.safe, isFalse);
      expect(a.probe, isTrue);
      expect(a.mode, 'embedded');
      expect(a.rest, ['status']);
    });

    test('-h/--help menandai help tanpa memasukkan ke rest', () {
      expect(parseTikoArgs(['-h']).help, isTrue);
      expect(parseTikoArgs(['--help']).help, isTrue);
      expect(parseTikoArgs(['-h']).rest, isEmpty);
    });

    test('--mode tanpa nilai jatuh ke rest (perilaku lama dipertahankan)', () {
      final a = parseTikoArgs(['--mode']);
      expect(a.mode, 'auto');
      expect(a.rest, ['--mode']);
    });

    test('urutan posisi argumen dipertahankan', () {
      final a = parseTikoArgs(['config', 'set', 'api.port', '9000']);
      expect(a.rest, ['config', 'set', 'api.port', '9000']);
    });

    test('--bin dipisah koma dan bisa diulang (Hermes S14)', () {
      final a = parseTikoArgs([
        'doctor',
        '--fix',
        '--bin',
        'node, lua',
        '--bin',
        'php',
      ]);
      expect(a.fix, isTrue);
      expect(a.binList, ['node', 'lua', 'php']);
      expect(a.preset, isNull);
    });

    test('--use-preset terbaca terpisah dari --preset doctor (C7)', () {
      final a = parseTikoArgs(['run', '--use-preset', 'fast', 'buat laporan']);
      expect(a.usePreset, 'fast');
      expect(a.preset, isNull);
      expect(a.rest, ['run', 'buat laporan']);
      expect(parseTikoArgs([]).usePreset, isNull);
    });

    test('--preset terbaca dan --bin kosong tidak menyisakan entry', () {
      final a = parseTikoArgs(['doctor', '--fix', '--preset', 'core']);
      expect(a.preset, 'core');
      expect(a.binList, isEmpty);
    });

    test('--preset tanpa nilai jatuh ke rest (perilaku --mode)', () {
      final a = parseTikoArgs(['doctor', '--fix', '--preset']);
      expect(a.preset, isNull);
      expect(a.rest, ['doctor', '--preset']);
    });

    test('default tanpa --bin/--preset -> seleksi kosong (mode default)', () {
      final a = parseTikoArgs(['doctor', '--fix']);
      expect(a.fix, isTrue);
      expect(a.binList, isEmpty);
      expect(a.preset, isNull);
    });
  });

  group('parseSetupArgs', () {
    test('default', () {
      final s = parseSetupArgs([]);
      expect(s, isNotNull);
      expect(s!.provider, 'mock');
      expect(s.workspace, '.');
      expect(s.force, isFalse);
      expect(s.interactive, isFalse);
    });

    test('semua opsi setup terbaca', () {
      final s = parseSetupArgs([
        '--provider',
        'ollama',
        '--workspace',
        '/tmp/ws',
        '--force',
        '--interactive',
      ]);
      expect(s!.provider, 'ollama');
      expect(s.workspace, '/tmp/ws');
      expect(s.force, isTrue);
      expect(s.interactive, isTrue);
    });

    test('smoke default false dan --smoke mengaktifkan (F1)', () {
      expect(parseSetupArgs([])!.smoke, isFalse);
      final s = parseSetupArgs(['--smoke']);
      expect(s, isNotNull);
      expect(s!.smoke, isTrue);
    });

    test('opsi tak dikenal menghasilkan null + pesan', () {
      final messages = <String>[];
      final s = parseSetupArgs(['--ngasal'], onUnknown: messages.add);
      expect(s, isNull);
      expect(messages.single, contains('--ngasal'));
    });

    test('--provider tanpa nilai dianggap opsi tak dikenal', () {
      final s = parseSetupArgs(['--provider']);
      expect(s, isNull);
    });
  });

  group('getCfg', () {
    late TikoConfig config;

    setUp(() {
      final (parsed, issues) = TikoConfig.parse(
        TikoConfig.setupYaml(provider: 'mock', workspace: '/tmp/ws'),
      );
      expect(issues.where((i) => i.fatal), isEmpty);
      config = parsed;
    });

    test('path yang didukung', () {
      expect(getCfg(config, 'default_provider'), 'mock');
      expect(getCfg(config, 'providers.default'), 'mock');
      expect(getCfg(config, 'workspace'), '/tmp/ws');
      expect(getCfg(config, 'api.port'), '${config.apiPort}');
      expect(getCfg(config, 'data_dir'), config.dataDir);
    });

    test('path tidak dikenal memberi petunjuk', () {
      expect(getCfg(config, 'ngasal'), contains('config show'));
    });
  });

  group('parseAgentConfigValue (fase 56 fase C)', () {
    test('bool diparse ketat', () {
      expect(parseAgentConfigValue('agent.deliberation', 'true'), isTrue);
      expect(parseAgentConfigValue('agent.deliberation', 'false'), isFalse);
      expect(
        () => parseAgentConfigValue('agent.deliberation', '1'),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('int diparse ketat (bukan double)', () {
      expect(parseAgentConfigValue('deep_solve.branching', '3'), 3);
      expect(
        () => parseAgentConfigValue('deep_solve.branching', '3.5'),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('num menerima pecahan', () {
      expect(
        parseAgentConfigValue(
            'adversarial_twin.divergence_alert_below', '0.75'),
        0.75,
      );
    });

    test('list menerima format CSV dan bracket CSV', () {
      expect(
        parseAgentConfigValue('task_classifier.coding_keywords', 'dart, flutter'),
        ['dart', 'flutter'],
      );
      expect(
        parseAgentConfigValue('task_classifier.coding_keywords', '[a , b]'),
        ['a', 'b'],
      );
    });

    test('string/enum lolos apa adanya', () {
      expect(
        parseAgentConfigValue('group_chat.speaker_selection', 'round_robin'),
        'round_robin',
      );
    });

    test('path di luar whitelist ditolak', () {
      expect(
        () => parseAgentConfigValue('providers.x.api_key', 'sk-test'),
        throwsA(isA<ArgumentError>().having(
          (e) => e.message,
          'message',
          contains('whitelist'),
        )),
      );
    });

    test('formatAgentConfigSnapshot merender path dan redaksi', () {
      final out = formatAgentConfigSnapshot({
        'config_path': '/tmp/agent.yaml',
        'revision': 8,
        'sections': {
          'group_chat': {'enabled': true},
        },
        'agent': {
          'deliberation': false,
        },
      });
      expect(out, contains('config: /tmp/agent.yaml revision=8'));
      expect(out, contains('group_chat.enabled = true'));
      expect(out, contains('agent.deliberation = false'));
    });
  });

  group('chatCompleter', () {
    test('melengkapi berdasarkan prefiks token', () {
      expect(chatCompleter('/', '/'), chatCommands);
      expect(chatCompleter('/q', '/q'), ['/quit']);
      expect(chatCompleter('/e', '/e'), ['/exit']);
      expect(chatCompleter('/s', '/s'), ['/status', '/settings', '/skills']);
    });

    test('token tanpa kecocokan kosong', () {
      expect(chatCompleter('/x', '/x'), isEmpty);
    });
  });

  group('slash registry parity (docs/75)', () {
    test('chatCommands diturunkan dari SlashCommandRegistry.builtin', () {
      final fromRegistry = [
        for (final c in SlashCommandRegistry.builtin) '/${c.name}',
      ];
      expect(chatCommands, fromRegistry);
      expect(chatCommands, contains('/settings'));
      expect(chatCommands, isNot(contains('/session')));
    });

    test('tuiHelpLines memuat semua perintah registry', () {
      final lines = tuiHelpLines();
      for (final c in SlashCommandRegistry.builtin) {
        expect(lines.join('\n'), contains('/${c.name}'));
      }
    });
  });

  group('perintah inspeksi TUI (docs/76)', () {
    test('registry memuat insights/history/memory/skills/pause/resume', () {
      const baru = ['insights', 'history', 'memory', 'skills', 'pause', 'resume'];
      for (final name in baru) {
        expect(
          SlashCommandRegistry.builtin.where((c) => c.name == name).length,
          1,
          reason: 'perintah /$name wajib terdaftar sekali',
        );
      }
    });

    test('parseInsightsDays: default 30, clamp 1..365', () {
      expect(parseInsightsDays(''), 30);
      expect(parseInsightsDays('7'), 7);
      expect(parseInsightsDays('0'), 1);
      expect(parseInsightsDays('-5'), 1);
      expect(parseInsightsDays('9999'), 365);
      expect(parseInsightsDays('abc'), 30);
    });

    test('parseHistoryLimit: default 20, clamp 1..100', () {
      expect(parseHistoryLimit(''), 20);
      expect(parseHistoryLimit('5'), 5);
      expect(parseHistoryLimit('0'), 1);
      expect(parseHistoryLimit('500'), 100);
    });

    test('formatInsightsLines: laporan kosong & terisi', () {
      expect(formatInsightsLines({'empty': true, 'days': 30}), isNotEmpty);
      final lines = formatInsightsLines({
        'days': 7,
        'overview': {
          'turns': 3,
          'tokens': 120,
          'tool_calls': 1,
          'success_rate': 1.0,
          'cost_usd': 0.01,
          'avg_tokens_per_turn': 40.0,
        },
      });
      expect(lines.first, isNotEmpty);
    });

    test('formatInsightsLines: lampiran observability cache (docs/78)', () {
      final off = formatInsightsLines({
        'days': 7,
        'empty': true,
        'cache_accounting': {'enabled': false},
        'tool_cache': {'enabled': false},
      });
      expect(off.join('\n'), isNot(contains('cache prompt')));
      expect(off.join('\n'), isNot(contains('cache tool')));

      final on = formatInsightsLines({
        'days': 7,
        'empty': true,
        'cache_accounting': {
          'enabled': true,
          'aggregate_hit_rate': 0.4234,
        },
        'tool_cache': {'entries': 2, 'hits': 5, 'misses': 7},
      });
      final text = on.join('\n');
      expect(text, contains('cache prompt: hit-rate 42.3%'));
      expect(text, contains('cache tool: hits=5 misses=7 entries=2'));
    });

    test('formatMemoryLines: filter query & kosong', () {
      const mems = [
        {'text': 'User suka kopi', 'kind': 'preference', 'importance': 0.8},
        {'text': 'Proyek Tiko', 'kind': 'fact', 'importance': 0.5},
      ];
      expect(formatMemoryLines(const [], '').first, contains('kosong'));
      expect(
        formatMemoryLines(mems, 'tidakada').first,
        contains('tidak ada fakta cocok'),
      );
      final hit = formatMemoryLines(mems, 'KOPI');
      expect(hit.length, 2);
      expect(hit.last, contains('User suka kopi'));
      expect(formatMemoryLines(mems, '').length, 3);
    });

    test('formatHistoryLines: pesan & sesi kosong', () {
      expect(formatHistoryLines(const []).first, contains('kosong'));
      final lines = formatHistoryLines(const [
        {'role': 'user', 'content': 'halo\nbaris dua'},
        {'role': 'assistant', 'content': 'hai'},
      ]);
      expect(lines.first, contains('2 pesan'));
      expect(lines.join('\n'), contains('user: halo baris dua'));
      expect(lines.join('\n'), contains('assistant: hai'));
    });

    test('formatSkillsLines: daftar & kosong', () {
      expect(formatSkillsLines(const []).first, contains('belum ada'));
      final lines = formatSkillsLines(const [
        {
          'slug': 'review-kode',
          'description': 'Review PR',
          'version': 2,
          'status': 'active',
          'uses': 4,
        },
      ]);
      expect(lines.join('\n'), contains('review-kode v2 [active] uses=4'));
    });

    test('formatLessonsLines & formatDistillLines (docs/77)', () {
      expect(
        formatLessonsLines(const []).first,
        contains('belum ada pelajaran'),
      );
      final lines = formatLessonsLines(const [
        {
          'id': 'l1',
          'insight': 'cek versi SDK sebelum build',
          'times_reinforced': 3,
          'is_successful': true,
        },
        {
          'id': 'l2',
          'insight': 'hindari force push',
          'times_reinforced': 1,
          'is_successful': false,
        },
      ]);
      expect(lines.first, contains('2 pelajaran'));
      expect(lines.join('\n'), contains('l1 [ok] diperkuat 3x'));
      expect(lines.join('\n'), contains('l2 [korektif] diperkuat 1x'));

      final distill = formatDistillLines({
        'ok': true,
        'distilled': ['lesson-l1'],
        'skipped': <String>[],
        'findings': ['l2: frontmatter tidak valid'],
        'considered': 2,
      });
      expect(distill.first, contains('1 draft skill dibuat'));
      expect(distill.join('\n'), contains('+ lesson-l1'));
      expect(distill.join('\n'), contains('! l2: frontmatter tidak valid'));
    });

    test('formatEstopLines: engage dengan alasan & release', () {
      final paused = formatEstopLines({
        'engaged': true,
        'reason': 'maintenance',
        'engaged_at': '2026-01-01T00:00:00Z',
      });
      expect(paused.first, contains('ESTOP aktif — maintenance'));
      expect(paused.join('\n'), contains('engaged_at'));
      expect(
        formatEstopLines({'engaged': false}).first,
        contains('dilepas'),
      );
    });
  });

  group('bareInvocationDecision (UIUX-NEWUSER)', () {
    test('config hilang + TTY: jalankan setup interaktif', () {
      final d = bareInvocationDecision(configExists: false, tty: true);
      expect(d.action, BareInvocationAction.runSetup);
      expect(d.exitCode, 0);
    });

    test('config ada + TTY: usage plus tips, exit 0', () {
      final d = bareInvocationDecision(configExists: true, tty: true);
      expect(d.action, BareInvocationAction.showUsageWithTips);
      expect(d.exitCode, 0);
    });

    test('non-TTY: perilaku lama (usage + exit 2)', () {
      final noConfig = bareInvocationDecision(configExists: false, tty: false);
      final withConfig = bareInvocationDecision(configExists: true, tty: false);
      expect(noConfig.action, BareInvocationAction.legacyUsage);
      expect(noConfig.exitCode, 2);
      expect(withConfig.action, BareInvocationAction.legacyUsage);
      expect(withConfig.exitCode, 2);
    });
  });
}
