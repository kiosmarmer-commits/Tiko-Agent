import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  test('memory.embed.provider=chat: buildEmbedder memakai chatEmbed', () async {
    final (cfg, issues) = TikoConfig.parse('''
profile: default
memory:
  embed:
    enabled: true
    provider: chat
''');
    expect(issues.any((i) => i.fatal), isFalse);
    expect(cfg.memoryEmbed.provider, 'chat');

    final embedder = ProviderFactory().buildEmbedder(
      cfg,
      chatEmbed: (text) async => [0.1, 0.2, 0.3],
    );
    expect(embedder, isNotNull);
    expect(await embedder!('halo'), [0.1, 0.2, 0.3]);
  });

  test('memory.embed.provider=chat tanpa chatEmbed: fail-closed StateError',
      () {
    final (cfg, _) = TikoConfig.parse('''
profile: default
memory:
  embed:
    enabled: true
    provider: chat
''');
    final embedder = ProviderFactory().buildEmbedder(cfg);
    expect(embedder, isNotNull);
    expect(() => embedder!('halo'), throwsStateError);
  });

  test('memory.embed.provider=chat dengan vektor kosong: fail-closed', () async {
    final (cfg, _) = TikoConfig.parse('''
profile: default
memory:
  embed:
    enabled: true
    provider: chat
''');
    final embedder = ProviderFactory().buildEmbedder(
      cfg,
      chatEmbed: (text) async => const <double>[],
    );
    await expectLater(embedder!('halo'), throwsStateError);
  });

  test('memory.embed.provider default ollama; nilai tidak valid \u2192 ConfigIssue',
      () {
    final (cfg, _) = TikoConfig.parse('''
profile: default
memory:
  embed:
    enabled: true
''');
    expect(cfg.memoryEmbed.provider, 'ollama');

    final (_, issues) = TikoConfig.parse('''
profile: default
memory:
  embed:
    enabled: true
    provider: openai
''');
    expect(
      issues.any((i) => i.path == 'memory.embed.provider'),
      isTrue,
    );
  });
}
