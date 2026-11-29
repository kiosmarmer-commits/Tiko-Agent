import 'package:agent_providers/agent_providers.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// T2/T4 (docs/21 §5–§6): tipe provider `llamacpp` memasang adapter hasil
/// fine-tune lokal (llama-server, OpenAI-compatible, tanpa API key) sebagai
/// provider chat; flag `--sensitive` tercatat di manifest dataset.
void main() {
  test('T2-PROV-1: type llamacpp → OpenAiCompat localhost:8080 tanpa API key',
      () {
    final (cfg, issues) = TikoConfig.parse('''
providers:
  default_chat: local_adapter
  chat:
    local_adapter:
      type: llamacpp
''');
    expect(issues, isEmpty, reason: 'config harus valid: $issues');
    final provider =
        ProviderFactory(env: const {}).build(cfg.providers['local_adapter']!);
    expect(provider, isA<OpenAiCompatProvider>());
    final compat = provider as OpenAiCompatProvider;
    expect(compat.baseUrl, 'http://127.0.0.1:8080/v1');
    expect(compat.model, 'local-adapter');
    expect(compat.apiKey, isNull,
        reason: 'llama-server lokal tidak butuh API key');
  });

  test('T2-PROV-2: base_url & model bisa dioverride di config', () {
    final (cfg, issues) = TikoConfig.parse('''
providers:
  default_chat: tuned
  chat:
    tuned:
      type: llamacpp
      base_url: http://127.0.0.1:9090/v1
      model: qwen2.5-3b-tuned
''');
    expect(issues, isEmpty);
    final provider =
        ProviderFactory(env: const {}).build(cfg.providers['tuned']!);
    final compat = provider as OpenAiCompatProvider;
    expect(compat.baseUrl, 'http://127.0.0.1:9090/v1');
    expect(compat.model, 'qwen2.5-3b-tuned');
  });
}
