import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

Skill _skill(
  String slug, {
  SkillStatus status = SkillStatus.approved,
  bool disableModelInvocation = false,
}) {
  return Skill(
    slug: slug,
    name: 'Nama $slug',
    description: 'Deskripsi $slug',
    body: 'BODY-$slug',
    triggers: ['trigger-$slug'],
    status: status,
    disableModelInvocation: disableModelInvocation,
  );
}

ToolContext _ctx() => ToolContext(
      session: Session(id: 's1', channel: 'cli', userKey: 'u1'),
      workspacePath: '/tmp',
    );

void main() {
  group('SkillLoaderTool use_skill (docs/104)', () {
    test('skill trial/approved dimuat penuh', () async {
      final tool = SkillLoaderTool(SkillRegistry()..register(_skill('alfa')));
      final r = await tool.run({'slug': 'alfa'}, _ctx());
      expect(r.isError, isFalse);
      expect(r.content, contains('[Skill:alfa]'));
      expect(r.content, contains('BODY-alfa'));
    });

    test('slug kosong → error fail-closed', () async {
      final tool = SkillLoaderTool(SkillRegistry()..register(_skill('alfa')));
      final r = await tool.run({}, _ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('slug wajib'));
    });

    test('slug tidak dikenal → error + daftar skill tersedia', () async {
      final registry = SkillRegistry()
        ..register(_skill('alfa'))
        ..register(_skill('beta'));
      final tool = SkillLoaderTool(registry);
      final r = await tool.run({'slug': 'nope'}, _ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('tidak dikenal'));
      expect(r.content, contains('alfa, beta'));
      expect(r.content, isNot(contains('BODY-')));
    });

    test('draft ditolak dengan arahan promosi', () async {
      final tool = SkillLoaderTool(
        SkillRegistry()..register(_skill('baru', status: SkillStatus.draft)),
      );
      final r = await tool.run({'slug': 'baru'}, _ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('draft'));
      expect(r.content, contains('skills evaluate'));
    });

    test('retired ditolak', () async {
      final tool = SkillLoaderTool(
        SkillRegistry()
          ..register(_skill('lama', status: SkillStatus.retired)),
      );
      final r = await tool.run({'slug': 'lama'}, _ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('retired'));
    });

    test('disable_model_invocation ditolak (hanya user)', () async {
      final tool = SkillLoaderTool(
        SkillRegistry()
          ..register(_skill('terkunci', disableModelInvocation: true)),
      );
      final r = await tool.run({'slug': 'terkunci'}, _ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('disable_model_invocation'));
    });

    test('spec: nama, schema slug wajib, risk low', () {
      final spec = SkillLoaderTool(SkillRegistry()).spec;
      expect(spec.name, 'use_skill');
      expect(spec.risk, 'low');
      expect(
        (spec.inputSchema['required'] as List).contains('slug'),
        isTrue,
      );
    });
  });
}
