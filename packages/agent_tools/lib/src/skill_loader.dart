import 'package:agent_core/agent_core.dart';

/// Tool `use_skill` (docs/104): jalur eksplisit bagi model untuk MEMILIH
/// dan memuat isi skill di sesi utama — bukan hanya mewarisi inject
/// trigger auto-match. Fail-closed terhadap lifecycle:
/// - slug tidak dikenal → error + daftar slug yang tersedia (bebas body).
/// - `retired` → ditolak.
/// - `draft` → ditolak dengan arahan promosi (`tiko skills evaluate`).
/// - `disable_model_invocation: true` → ditolak; hanya bisa dipicu user
///   (deskripsinya juga disembunyikan dari model).
///
/// Catatan metrik: pemakaian via tool ini tidak tercatat di
/// [SkillRegistry.recordUse] (jalur akuntansi tetap trigger-match
/// pasca-turn di AgentLoop) — keterbatasan di dokumentasikan docs/104.
class SkillLoaderTool implements Tool {
  SkillLoaderTool(this.registry);

  final SkillRegistry registry;

  @override
  ToolSpec get spec => ToolSpec(
        name: 'use_skill',
        description:
            'Muat isi skill terdaftar ke konteks (SKILL.md body) untuk '
            'dijalankan. Argumen: slug. Skill status draft/retired atau '
            'disable_model_invocation ditolak (fail-closed).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'slug': {
              'type': 'string',
              'description': 'Slug skill, mis. ringkas-waktu',
            },
          },
          'required': ['slug'],
        },
        risk: 'low',
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final slug = (args['slug'] as String?)?.trim() ?? '';
    if (slug.isEmpty) {
      return _fail('argumen slug wajib diisi');
    }
    final skill = registry.get(slug);
    if (skill == null) {
      final available =
          registry.active.map((s) => s.slug).toList()..sort();
      return _fail(
        'skill "$slug" tidak dikenal; skill tersedia: '
        '${available.isEmpty ? '(kosong)' : available.join(', ')}',
      );
    }
    if (skill.status == SkillStatus.retired) {
      return _fail('skill "$slug" status retired — tidak dapat dimuat');
    }
    if (skill.status == SkillStatus.draft) {
      return _fail(
        'skill "$slug" masih draft — promosikan dulu via '
        '`tiko skills evaluate $slug [--promote]` lalu approval',
      );
    }
    if (skill.disableModelInvocation) {
      return _fail(
        'skill "$slug" disable_model_invocation — hanya bisa dipicu user',
      );
    }
    return ToolResult(
      callId: '',
      content: '[Skill:${skill.slug}] ${skill.body}',
    );
  }

  ToolResult _fail(String message) =>
      ToolResult(callId: '', content: message, isError: true);
}
