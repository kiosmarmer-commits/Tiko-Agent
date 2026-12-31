import 'package:agent_providers/agent_providers.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  test('override tool_calling sampai ke adapter native', () {
    final (config, issues) = TikoConfig.parse('''
providers:
  default_chat: router
  chat:
    router:
      type: openrouter
      api_key: "env:OPENROUTER_KEY"
      tool_calling: false
''');
    expect(issues, isEmpty);

    final provider = ProviderFactory(
      env: {'OPENROUTER_KEY': 'test-key'},
    ).build(config.providers['router']!);

    expect(provider.capabilities.toolCalling, isFalse);
    expect(provider, isA<ModelDiscovery>());
  });

  test('konfigurasi default mempertahankan tipe adapter asli', () {
    final (config, issues) = TikoConfig.parse('''
providers:
  default_chat: router
  chat:
    router:
      type: openrouter
      api_key: "env:OPENROUTER_KEY"
''');
    expect(issues, isEmpty);

    final provider = ProviderFactory(
      env: {'OPENROUTER_KEY': 'test-key'},
    ).build(config.providers['router']!);

    expect(provider, isA<OpenRouterProvider>());
    expect(provider.capabilities.toolCalling, isTrue);
  });
}
