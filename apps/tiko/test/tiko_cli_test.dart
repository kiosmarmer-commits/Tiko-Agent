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
      expect(chatCompleter('/s', '/s'), ['/status', '/settings']);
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
