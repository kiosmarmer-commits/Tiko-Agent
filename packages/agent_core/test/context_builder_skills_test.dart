import 'dart:math';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

class _Provider implements LlmProvider {
  @override
  String get id => 'test';

  @override
  Capabilities get capabilities => const Capabilities();

  @override
  Stream<LlmEvent> chat(ChatRequest req) => const Stream.empty();

  @override
  Future<List<double>> embed(String text) async => const [];
}

Skill _skill(
  String slug, {
  SkillStatus status = SkillStatus.approved,
  bool disableModelInvocation = false,
  List<String> triggers = const [],
}) {
  return Skill(
    slug: slug,
    name: 'Nama $slug',
    description: 'Deskripsi skill $slug.',
    body: 'BODY-$slug',
    triggers: triggers,
    status: status,
    disableModelInvocation: disableModelInvocation,
  );
}

/// Embedder deterministik: one-hot kosakata tetap + normalisasi L2 —
/// query yang memuat kata kunci skill menghasilkan kosinus tinggi.
const _vocab = {'waktu': 0, 'pasar': 1, 'debug': 2, 'tes': 3};
Future<List<double>?> tokenEmbed(String text) async {
  final v = List<double>.filled(8, 0);
  for (final token in text.toLowerCase().split(RegExp(r'[^a-z0-9]+'))) {
    final i = _vocab[token];
    if (i != null) v[i] += 1;
  }
  final norm = sqrt(v.fold<double>(0, (a, b) => a + b * b));
  if (norm == 0) return null;
  return [for (final x in v) x / norm];
}

Future<AgentContext> _build(
  ContextBuilder builder,
  String text,
) {
  return builder.build(
    Session(id: 's1', channel: 'cli', userKey: 'u1'),
    InboundMessage(
      channel: 'cli',
      userKey: 'u1',
      sessionKey: 'cli:u1',
      text: text,
    ),
    RouteDecision(llm: _Provider()),
  );
}

void main() {
  group('ContextBuilder skill selection (docs/104)', () {
    test('menu "Skills tersedia" diturunkan dari registry bila host kosong',
        () async {
      final registry = SkillRegistry()
        ..register(_skill('alfa', triggers: ['xalfa']))
        ..register(_skill('beta', triggers: ['xbeta']));
      final ctx = await _build(
        ContextBuilder(skillRegistry: registry),
        'pertanyaan biasa tanpa trigger',
      );
      expect(ctx.systemPrompt, contains('Skills tersedia'));
      expect(ctx.systemPrompt, contains('use_skill'));
      expect(ctx.systemPrompt, contains('spawn_subagent'));
      expect(ctx.systemPrompt, contains('alfa'));
      expect(ctx.systemPrompt, contains('beta'));
      // Tanpa trigger match & tanpa matcher → body tidak di-inject.
      expect(ctx.systemPrompt, isNot(contains('BODY-alfa')));
    });

    test('skill disable_model_invocation disembunyikan dari menu', () async {
      final registry = SkillRegistry()
        ..register(_skill('rahasia', disableModelInvocation: true))
        ..register(_skill('publik', triggers: ['xpublik']));
      final ctx = await _build(
        ContextBuilder(skillRegistry: registry),
        'pertanyaan biasa',
      );
      expect(ctx.systemPrompt, isNot(contains('rahasia')));
      expect(ctx.systemPrompt, contains('publik'));
    });

    test('skill eksplisit dari host tetap menang atas derivasi registry',
        () async {
      final registry = SkillRegistry()..register(_skill('dari-registry'));
      final ctx = await _build(
        ContextBuilder(
          skillRegistry: registry,
          skillDescriptions: const ['host menyuntik ini'],
        ),
        'pertanyaan biasa',
      );
      expect(ctx.systemPrompt, contains('host menyuntik ini'));
      expect(ctx.systemPrompt, isNot(contains('dari-registry')));
    });

    test('inject body via trigger tetap bekerja (regresi)', () async {
      final registry = SkillRegistry()
        ..register(_skill('alfa', triggers: ['sebut-alfa']));
      final ctx = await _build(
        ContextBuilder(skillRegistry: registry),
        'tolong sebut-alfa sekarang',
      );
      expect(ctx.systemPrompt, contains('[Skill:alfa]'));
      expect(ctx.systemPrompt, contains('BODY-alfa'));
    });

    test('fallback semantik: trigger tidak cocok → body tetap di-inject',
        () async {
      final registry = SkillRegistry()
        ..register(Skill(
          slug: 'waktu',
          name: 'waktu',
          description: 'waktu',
          body: 'BODY-waktu',
          triggers: const ['tidak-akan-cocok-xyz'],
          status: SkillStatus.approved,
        ));
      final matcher = SkillSemanticMatcher(embed: tokenEmbed);
      final ctx = await _build(
        ContextBuilder(
          skillRegistry: registry,
          skillSemanticMatcher: matcher,
        ),
        'waktu', // kosinus 1.0 dengan deskriptor 'waktu — waktu'
      );
      expect(ctx.systemPrompt, contains('BODY-waktu'));
    });

    test('fallback semantik skip skill draft/retired/disable', () async {
      Skill named(String slug, SkillStatus status,
              {bool disableModelInvocation = false}) =>
          Skill(
            slug: slug,
            name: slug,
            description: slug,
            body: 'BODY-$slug',
            triggers: const [],
            status: status,
            disableModelInvocation: disableModelInvocation,
          );

      final registry = SkillRegistry()
        ..register(named('waktu', SkillStatus.approved))
        ..register(named('pasar', SkillStatus.approved))
        ..register(named('debug', SkillStatus.draft))
        ..register(named('tes', SkillStatus.retired));
      final ctx = await _build(
        ContextBuilder(
          skillRegistry: registry,
          skillSemanticMatcher: SkillSemanticMatcher(embed: tokenEmbed),
        ),
        'waktu',
      );
      expect(ctx.systemPrompt, contains('BODY-waktu'));
      expect(ctx.systemPrompt, isNot(contains('BODY-pasar')));
      expect(ctx.systemPrompt, isNot(contains('BODY-debug')));
      expect(ctx.systemPrompt, isNot(contains('BODY-tes')));
    });

    test('tanpa matcher semantik → perilaku lama (tidak inject)', () async {
      final registry = SkillRegistry()..register(_skill('waktu'));
      final ctx = await _build(
        ContextBuilder(skillRegistry: registry),
        'waktu',
      );
      expect(ctx.systemPrompt, isNot(contains('BODY-waktu')));
    });
  });
}
