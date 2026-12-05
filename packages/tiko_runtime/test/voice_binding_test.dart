import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

/// Fase 55 — voice wiring (docs/23 §5b.6): parser config `voice:` +
/// `VoiceBinding.resolve` fail-closed (id kosong/unknown, kunci env-only).
void main() {
  group('config parser voice:', () {
    test('default: voice off (tts_provider kosong)', () {
      final (cfg, _) = TikoConfig.parse('''
providers:
  mock: {}
''');
      expect(cfg.voice.ttsProvider, '');
      expect(cfg.voice.commandTemplate, isEmpty);
    });

    test('field voice terbaca dan template argv dibatasi', () {
      final (cfg, _) = TikoConfig.parse('''
providers:
  mock: {}
voice:
  tts_provider: piper
  tts_base_url: ''
  tts_api_key: env:TIKO_TTS_KEY
  default_voice: id-ID
  default_model: m.onnx
  command_template:
    - sh
    - '-c'
    - piper --out "{{output}}"
''');
      expect(cfg.voice.ttsProvider, 'piper');
      expect(cfg.voice.ttsApiKeyRef, 'env:TIKO_TTS_KEY');
      expect(cfg.voice.defaultVoice, 'id-ID');
      expect(cfg.voice.defaultModel, 'm.onnx');
      expect(cfg.voice.commandTemplate, hasLength(3));
    });

    test('fail-closed: nilai non-string dan non-list diabaikan', () {
      final (cfg, _) = TikoConfig.parse('''
providers:
  mock: {}
voice:
  tts_provider: 42
  command_template: bukan-list
''');
      expect(cfg.voice.ttsProvider, '');
      expect(cfg.voice.commandTemplate, isEmpty);
    });
  });

  group('VoiceBinding.resolve', () {
    test('provider kosong → null (voice off)', () {
      expect(VoiceBinding.resolve(const VoiceCfg()), isNull);
    });

    test('unknown id tanpa command_template → null (fail-closed)', () {
      final r = VoiceBinding.resolve(
        const VoiceCfg(ttsProvider: 'tidak-ada'),
        lookupEnv: (_) => '',
      );
      expect(r, isNull);
    });

    test('unknown id dengan command_template → provider custom', () {
      final r = VoiceBinding.resolve(
        const VoiceCfg(
          ttsProvider: 'custom-lokal',
          commandTemplate: ['sh', '-c', 'echo'],
        ),
        lookupEnv: (_) => '',
      );
      expect(r, isNotNull);
      expect(r!.id, 'custom-lokal');
    });

    test('hosted tanpa referensi env → tanpa kunci (masih dibuat)', () {
      final r = VoiceBinding.resolve(
        const VoiceCfg(ttsProvider: 'openai-tts'),
        lookupEnv: (_) => '',
      );
      expect(r, isNotNull);
    });

    test('referensi env terbaca dari fungsi lookup', () {
      final r = VoiceBinding.resolve(
        const VoiceCfg(ttsProvider: 'openai-tts', ttsApiKeyRef: 'env:KUNCI'),
        lookupEnv: (name) => name == 'KUNCI' ? 'sk-test' : '',
      );
      expect(r, isNotNull);
      expect(r!.id, 'openai-tts');
    });
  });
}
