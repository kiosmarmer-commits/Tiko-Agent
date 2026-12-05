import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// Fase 56 (Fase A) — API konfigurasi algoritma agent: snapshot whitelist
/// bebas-secret (`GET /v1/config/agent`) + patch tervalidasi all-or-nothing
/// (`PATCH /v1/config/agent`) via [AgentConfigApi].
void main() {
  late Directory temp;
  late String configPath;
  late String revisionsDir;
  late AgentConfigApi api;

  const baseConfig = '''
profile: default
workspace: "."
schema_version: 1
agent:
  deliberation: true
  daily_credit_limit_usd: 5.0
  reasoning_effort: high
adversarial_twin:
  enabled: false
  max_calls_per_day: 10
voice:
  tts_provider: minimax
  tts_api_key: env:MY_TTS_KEY
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
    evil:
      type: openai_compat
      base_url: "http://127.0.0.1:9/v1"
      api_key: env:EVIL_KEY
''';

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('agent-config-api-');
    configPath = '${temp.path}/agent.yaml';
    revisionsDir = '${temp.path}/config_revisions';
    await File(configPath).writeAsString(baseConfig);
    api = AgentConfigApi(configPath: configPath, revisionsDir: revisionsDir);
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  group('snapshot', () {
    test('memuat nilai whitelist dari file + metadata revisi', () async {
      final s = await api.snapshot();
      expect(s['config_path'], configPath);
      expect(s['restart_required'], isTrue);
      expect(s['revision'], 0);
      final sections = s['sections'] as Map<String, dynamic>;
      final twin = sections['adversarial_twin'] as Map<String, dynamic>;
      expect(twin['enabled'], isFalse);
      expect(twin['max_calls_per_day'], 10);
      final agent = s['agent'] as Map<String, dynamic>;
      expect(agent['deliberation'], isTrue);
      expect(agent['daily_credit_limit_usd'], 5.0);
      expect(agent['reasoning_effort'], 'high');
    });

    test('bebas secret: section di luar whitelist tidak diekspos', () async {
      final s = await api.snapshot();
      expect(s.toString(), isNot(contains('EVIL_KEY')));
      expect((s['sections'] as Map).containsKey('providers'), isFalse);
      expect((s['sections'] as Map).containsKey('agent'), isFalse);
    });

    test('referensi env tts_api_key dilewati apa adanya', () async {
      final s = await api.snapshot();
      final voice = (s['sections'] as Map<String, dynamic>)['voice']
          as Map<String, dynamic>;
      expect(voice['tts_api_key'], 'env:MY_TTS_KEY');
    });

    test('literal secret pada key envref disamarkan (defense-in-depth)',
        () async {
      await File(configPath).writeAsString(
        baseConfig.replaceFirst(
          'tts_api_key: env:MY_TTS_KEY',
          "tts_api_key: 'sk-LITERAL-TTS'",
        ),
      );
      final s = await api.snapshot();
      expect(s.toString(), isNot(contains('sk-LITERAL-TTS')));
      final voice = (s['sections'] as Map<String, dynamic>)['voice']
          as Map<String, dynamic>;
      expect(voice['tts_api_key'], '[redacted]');
    });

    test('key di luar whitelist tidak muncul meski ada di file', () async {
      final s = await api.snapshot();
      final agent = s['agent'] as Map<String, dynamic>;
      expect(agent.containsKey('max_iterations'), isFalse);
    });

    test('file config hilang → StateError (fail-closed)', () async {
      await File(configPath).delete();
      await expectLater(api.snapshot(), throwsStateError);
    });
  });

  group('patch', () {
    test('update valid: satu commit atomik + pending_restart', () async {
      final r = await api.patch({
        'updates': {
          'agent.deliberation': false,
          'adversarial_twin.max_calls_per_day': 20,
        },
      });
      expect(r['ok'], isTrue);
      expect(r['applied'], 'pending_restart');
      expect(r['revision'], 1);
      expect(r['updated'], [
        'adversarial_twin.max_calls_per_day',
        'agent.deliberation',
      ]);
      final s = await api.snapshot();
      expect(s['revision'], 1);
      final twin = (s['sections'] as Map<String, dynamic>)['adversarial_twin']
          as Map<String, dynamic>;
      expect(twin['max_calls_per_day'], 20);
      expect(s['agent']['deliberation'], isFalse);
      final text = await File(configPath).readAsString();
      expect(text, contains('max_calls_per_day: 20'));
      expect(text, contains('deliberation: false'));
    });

    test('key di luar whitelist ditolak (providers tidak tersentuh)',
        () async {
      await expectLater(
        api.patch({
          'updates': {'providers.chat.evil.api_key': 'env:X'},
        }),
        throwsArgumentError,
      );
      final text = await File(configPath).readAsString();
      expect(text, contains('env:EVIL_KEY'));
    });

    test('tipe salah ditolak tanpa menulis', () async {
      await expectLater(
        api.patch({
          'updates': {'agent.deliberation': 'ya'},
        }),
        throwsArgumentError,
      );
      await expectLater(
        api.patch({
          'updates': {'adversarial_twin.max_calls_per_day': 1.5},
        }),
        throwsArgumentError,
      );
      expect((await api.snapshot())['revision'], 0);
    });

    test('di luar rentang parser ditolak (fail-closed)', () async {
      await expectLater(
        api.patch({
          'updates': {'adversarial_twin.max_calls_per_day': 999},
        }),
        throwsArgumentError,
      );
      await expectLater(
        api.patch({
          'updates': {'agent.retry_strategy_attempts': 5},
        }),
        throwsArgumentError,
      );
    });

    test('literal secret ditolak; referensi env diterima', () async {
      await expectLater(
        api.patch({
          'updates': {'voice.tts_api_key': 'sk-literal'},
        }),
        throwsArgumentError,
      );
      final r = await api.patch({
        'updates': {'voice.tts_api_key': 'env:TTS_KEY_BARU'},
      });
      expect(r['ok'], isTrue);
      expect(
        await File(configPath).readAsString(),
        contains('env:TTS_KEY_BARU'),
      );
    });

    test('enum di luar pilihan ditolak', () async {
      await expectLater(
        api.patch({
          'updates': {'critic.mode': 'chaos'},
        }),
        throwsArgumentError,
      );
    });

    test('updates kosong/bukan map ditolak', () async {
      await expectLater(api.patch(const {}), throwsArgumentError);
      await expectLater(
        api.patch({
          'updates': 'agent.deliberation',
        }),
        throwsArgumentError,
      );
    });

    test('config fatal (schema lebih baru) → validasi commit gagal → StateError',
        () async {
      await File(configPath).writeAsString('schema_version: 99\n');
      await expectLater(
        api.patch({
          'updates': {'agent.deliberation': false},
        }),
        throwsStateError,
      );
    });

    test('semua update ditolak bila satu saja invalid (all-or-nothing)',
        () async {
      await expectLater(
        api.patch({
          'updates': {
            'agent.deliberation': false,
            'path.tidak.ada': true,
          },
        }),
        throwsArgumentError,
      );
      final s = await api.snapshot();
      expect(s['revision'], 0);
      expect((s['agent'] as Map)['deliberation'], isTrue);
    });
  });
}
