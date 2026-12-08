import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/src/subagent.dart';
import 'package:test/test.dart';

void main() {
  late SkillRegistry registry;

  setUp(() {
    registry = SkillRegistry()
      ..register(Skill(
        slug: 'review',
        name: 'Review',
        description: 'Gaya review kode',
        body: 'Bodies review skill.',
        preload: ['etika'],
      ))
      ..register(Skill(
        slug: 'etika',
        name: 'Etika',
        description: 'Aturan keamanan',
        body: 'Bodies etika skill.',
      ));
  });

  ToolContext ctx(String id) => ToolContext(
        session: Session(id: id, channel: 'test', userKey: 'u'),
        workspacePath: '/tmp',
      );

  test('spawn dengan skills: [review] memuat rantai preload ke konteks',
      () async {
    String? capturedContext;
    final tool = SpawnSubagentTool(
      runner: ({
        required goal,
        required context,
        required parent,
        required depth,
        required budget,
        required allowedTools,
      }) async {
        capturedContext = context;
        return SubagentResult(success: true, output: 'selesai');
      },
      skillRegistry: registry,
    );

    final res = await tool.run(
      {
        'goal': 'review PR',
        'skills': ['review'],
      },
      ctx('skill-preload-1'),
    );
    expect(res.isError, isFalse);
    // Body skill diminta + rantai preload-nya ikut dimuat.
    expect(capturedContext, contains('[Skill:review]'));
    expect(capturedContext, contains('Bodies review skill.'));
    expect(capturedContext, contains('[Skill:etika]'));
    expect(capturedContext, contains('Bodies etika skill.'));
  });

  test('skill tanpa preload hanya memuat dirinya sendiri', () async {
    String? capturedContext;
    final tool = SpawnSubagentTool(
      runner: ({
        required goal,
        required context,
        required parent,
        required depth,
        required budget,
        required allowedTools,
      }) async {
        capturedContext = context;
        return SubagentResult(success: true, output: 'selesai');
      },
      skillRegistry: registry,
    );

    final res = await tool.run(
      {
        'goal': 'tugas',
        'skills': ['etika'],
      },
      ctx('skill-preload-2'),
    );
    expect(res.isError, isFalse);
    expect(capturedContext, contains('[Skill:etika]'));
    expect(capturedContext, isNot(contains('[Skill:review]')));
  });

  test('slug tidak dikenal gagal fail-closed', () async {
    final tool = SpawnSubagentTool(
      runner: ({
        required goal,
        required context,
        required parent,
        required depth,
        required budget,
        required allowedTools,
      }) async => SubagentResult(success: true, output: 'x'),
      skillRegistry: registry,
    );

    final res = await tool.run(
      {
        'goal': 'tugas',
        'skills': ['hantu'],
      },
      ctx('skill-preload-3'),
    );
    expect(res.isError, isTrue);
    expect(res.content, contains('skill tidak dikenal'));
  });

  test('argumen skills tanpa registry ditolak (bukan diam-diam diabaikan)',
      () async {
    final tool = SpawnSubagentTool(
      runner: ({
        required goal,
        required context,
        required parent,
        required depth,
        required budget,
        required allowedTools,
      }) async => SubagentResult(success: true, output: 'x'),
    );

    final res = await tool.run(
      {
        'goal': 'tugas',
        'skills': ['review'],
      },
      ctx('skill-preload-4'),
    );
    expect(res.isError, isTrue);
    expect(res.content, contains('skill registry tidak tersedia'));
  });

  test('tanpa argumen skills, tool berjalan normal tanpa registry', () async {
    final tool = SpawnSubagentTool(
      runner: ({
        required goal,
        required context,
        required parent,
        required depth,
        required budget,
        required allowedTools,
      }) async => SubagentResult(success: true, output: 'selesai'),
    );
    final res = await tool.run({'goal': 'tugas'}, ctx('skill-preload-5'));
    expect(res.isError, isFalse);
    final decoded = jsonDecode(res.content) as Map<String, dynamic>;
    expect(decoded['success'], isTrue);
  });
}
