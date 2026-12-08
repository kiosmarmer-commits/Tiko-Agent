import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  group('metadata invokasi skill (paritas Claude Code, docs/26 \u00a7P3)', () {
    test('parser frontmatter: context fork, preload, disable_model_invocation',
        () {
      final skill = SkillParser.parse('''
---
name: Reviewer
description: Gaya review kode
triggers: [review, audit]
context: fork
preload: [etika, gaya]
disable_model_invocation: true
---

Bodies skill.
''', slug: 'reviewer');
      expect(skill, isNotNull);
      expect(skill!.contextFork, isTrue);
      expect(skill.preload, ['etika', 'gaya']);
      expect(skill.disableModelInvocation, isTrue);
    });

    test('default: tanpa metadata \u2192 false dan preload kosong', () {
      final skill = SkillParser.parse('''
---
name: Biasa
description: Skill biasa
---

Bodies.
''', slug: 'biasa');
      expect(skill!.contextFork, isFalse);
      expect(skill.preload, isEmpty);
      expect(skill.disableModelInvocation, isFalse);
    });

    test('toJson menyertakan metadata kondisional', () {
      final skill = Skill(
        slug: 'reviewer',
        name: 'Reviewer',
        description: 'x',
        body: 'b',
        contextFork: true,
        preload: ['etika'],
        disableModelInvocation: true,
      );
      final json = skill.toJson();
      expect(json['context'], 'fork');
      expect(json['preload'], ['etika']);
      expect(json['disable_model_invocation'], isTrue);

      // Tanpa metadata: kunci tidak ditulis (hemat ruang).
      final plain = Skill(
        slug: 'biasa',
        name: 'Biasa',
        description: 'x',
        body: 'b',
      ).toJson();
      expect(plain.containsKey('context'), isFalse);
      expect(plain.containsKey('preload'), isFalse);
      expect(plain.containsKey('disable_model_invocation'), isFalse);
    });

    test('promptDescription menandai context=fork', () {
      final forked = Skill(
        slug: 'reviewer',
        name: 'Reviewer',
        description: 'x',
        body: 'b',
        triggers: const ['review'],
        contextFork: true,
      );
      expect(forked.promptDescription, contains('context=fork'));
    });

    test('match() melewati skill disable_model_invocation', () {
      final registry = SkillRegistry()
        ..register(Skill(
          slug: 'user-only',
          name: 'User Only',
          description: 'Hanya via user',
          body: 'b',
          triggers: const ['rahasia'],
          disableModelInvocation: true,
        ))
        ..register(Skill(
          slug: 'auto',
          name: 'Auto',
          description: 'Auto invoke',
          body: 'b',
          triggers: const ['rahasia'],
        ));

      final matched = registry.match('tolong jalankan rahasia sekarang');
      expect(matched.map((s) => s.slug), ['auto']);
    });
  });
}
