import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

Skill _skill(
  String slug, {
  required String body,
  int version = 1,
  String? sha256,
  SkillStatus status = SkillStatus.approved,
}) =>
    Skill(
      slug: slug,
      name: slug,
      description: 'test skill',
      body: body,
      version: version,
      sha256: sha256,
      status: status,
    );

void main() {
  group('DgmVariantArchive rollback primitives (F27)', () {
    test('RG-1 body varian tersimpan dan bertahan antar restart', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_dgm');
      final path = '${dir.path}/archive.json';
      final a = DgmVariantArchive(path: path);
      a.record(
        slug: 'alpha',
        meanReward: 0.9,
        samples: 5,
        reason: 'initial',
        version: 1,
        sha256: 'sha-a',
        body: 'BODY_A',
      );
      final b = DgmVariantArchive(path: path)..load();
      expect(b.variants.first.body, 'BODY_A');
      await dir.delete(recursive: true);
    });

    test('RG-2 parentCandidate: gerbang minImprovement dan excludeSha256',
        () async {
      final dir = await Directory.systemTemp.createTemp('tiko_dgm');
      final a = DgmVariantArchive(path: '${dir.path}/archive.json');
      a.record(
        slug: 'alpha',
        meanReward: 0.9,
        samples: 5,
        reason: 'initial',
        sha256: 'sha-a',
      );
      a.record(
        slug: 'alpha',
        meanReward: 0.8,
        samples: 5,
        reason: 'regressed',
        sha256: 'sha-b',
      );
      expect(a.parentCandidate(slug: 'alpha', currentMean: 0.5)!.sha256,
          'sha-a');
      expect(
        a.parentCandidate(
          slug: 'alpha',
          currentMean: 0.87,
          minImprovement: 0.05,
        ),
        isNull,
        reason: '0.9 <= 0.87 + 0.05 — perbedaan level noise ditolak',
      );
      expect(
        a.parentCandidate(
          slug: 'alpha',
          currentMean: 0.5,
          excludeSha256: 'sha-a',
        )!.sha256,
        'sha-b',
        reason: 'varian aktif dikecualikan dari kandidat',
      );
      await dir.delete(recursive: true);
    });
  });

  group('SelfEvolutionEngine rollback (F27)', () {
    test('RG-3 regresi memulihkan varian arsip unggul (body, trial, lineage)',
        () async {
      final dir = await Directory.systemTemp.createTemp('tiko_evo');
      final events = EventBus();
      final registry = SkillRegistry()
        ..register(
          _skill('beta', body: 'BODY_A', sha256: 'sha-a'),
        );
      final engine = SelfEvolutionEngine(
        dataDir: dir.path,
        skills: registry,
        events: events,
      );
      for (var i = 0; i < 3; i++) {
        await engine.recordTurn(
          sessionId: 'g$i',
          success: true,
          toolNames: const [],
          skillSlug: 'beta',
        );
      }
      await engine.consolidate();
      expect(engine.variantArchive.activeVariant('beta')!.reason, 'initial');

      registry.register(
        _skill('beta', body: 'BODY_B', version: 2, sha256: 'sha-b'),
      );
      for (var i = 0; i < 6; i++) {
        await engine.recordTurn(
          sessionId: 'b$i',
          success: false,
          errorCount: 1,
          toolNames: const ['shell'],
          skillSlug: 'beta',
        );
      }
      await engine.consolidate();

      final restored = registry.get('beta')!;
      expect(restored.body, 'BODY_A');
      expect(restored.version, 1);
      expect(restored.status, SkillStatus.trial);
      final h = engine.variantArchive.history('beta');
      expect(h.first.reason, 'rolled_back');
      expect(h.first.parentId, isNotNull);
      expect(h.first.body, 'BODY_B');
      final kinds = [for (final e in events.recent(limit: 10)) e['type']];
      expect(kinds, contains('evolution.rolled_back'));
      await dir.delete(recursive: true);
    });

    test('RG-4 skill runtuh dengan kandidat arsip dipulihkan, bukan didemosi',
        () async {
      final dir = await Directory.systemTemp.createTemp('tiko_evo');
      final registry = SkillRegistry()
        ..register(_skill('alpha', body: 'BODY_A', sha256: 'sha-a'));
      final engine = SelfEvolutionEngine(
        dataDir: dir.path,
        skills: registry,
      );
      for (var i = 0; i < 3; i++) {
        await engine.recordTurn(
          sessionId: 'g$i',
          success: true,
          toolNames: const [],
          skillSlug: 'alpha',
        );
      }
      await engine.consolidate();
      registry.register(
        _skill('alpha', body: 'BODY_B', version: 2, sha256: 'sha-b'),
      );
      for (var i = 0; i < 18; i++) {
        await engine.recordTurn(
          sessionId: 'b$i',
          success: false,
          errorCount: 1,
          toolNames: const ['shell'],
          skillSlug: 'alpha',
        );
      }
      await engine.consolidate();
      final skill = registry.get('alpha')!;
      expect(skill.body, 'BODY_A');
      expect(skill.status, SkillStatus.trial,
          reason: 'rollback lebih baik daripada demosi ke draft');
      expect(
        engine.variantArchive.history('alpha').map((v) => v.reason),
        contains('rolled_back'),
      );
      expect(
        engine.variantArchive.history('alpha').map((v) => v.reason),
        isNot(contains('quarantined')),
      );
      await dir.delete(recursive: true);
    });

    test('RG-5 runtuh tanpa kandidat layak tetap didemosi ke draft', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_evo');
      final registry = SkillRegistry()
        ..register(_skill('alpha', body: 'BODY_A', sha256: 'sha-a'));
      final engine = SelfEvolutionEngine(
        dataDir: dir.path,
        skills: registry,
      );
      for (var i = 0; i < 6; i++) {
        await engine.recordTurn(
          sessionId: 'b$i',
          success: false,
          errorCount: 1,
          toolNames: const ['shell'],
          skillSlug: 'alpha',
        );
      }
      await engine.consolidate();
      final skill = registry.get('alpha')!;
      expect(skill.status, SkillStatus.draft);
      expect(
        engine.variantArchive.history('alpha').map((v) => v.reason),
        contains('quarantined'),
      );
      expect(
        engine.variantArchive.history('alpha').map((v) => v.reason),
        isNot(contains('rolled_back')),
      );
      await dir.delete(recursive: true);
    });

    test('RG-6 cap maxRollbacksPerDay membatasi jumlah pemulihan', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_evo');
      final registry = SkillRegistry()
        ..register(_skill('beta', body: 'BODY_A', sha256: 'sha-a'))
        ..register(_skill('gamma', body: 'GAMMA_A', sha256: 'sha-ga'));
      final engine = SelfEvolutionEngine(
        dataDir: dir.path,
        skills: registry,
        config: const EvolutionConfig(maxRollbacksPerDay: 1),
      );
      for (final slug in ['beta', 'gamma']) {
        for (var i = 0; i < 3; i++) {
          await engine.recordTurn(
            sessionId: '$slug-g$i',
            success: true,
            toolNames: const [],
            skillSlug: slug,
          );
        }
      }
      await engine.consolidate();
      registry.register(
        _skill('beta', body: 'BODY_B', version: 2, sha256: 'sha-b'),
      );
      registry.register(
        _skill('gamma', body: 'GAMMA_B', version: 2, sha256: 'sha-gb'),
      );
      for (final slug in ['beta', 'gamma']) {
        for (var i = 0; i < 6; i++) {
          await engine.recordTurn(
            sessionId: '$slug-b$i',
            success: false,
            errorCount: 1,
            toolNames: const ['shell'],
            skillSlug: slug,
          );
        }
      }
      await engine.consolidate();
      final restoredCount = ['beta', 'gamma']
          .where((s) => registry.get(s)!.status == SkillStatus.trial)
          .length;
      expect(restoredCount, 1,
          reason: 'cap harian 1 — hanya satu skill dipulihkan');
      await dir.delete(recursive: true);
    });

    test('RG-7 body identik tidak memicu rollback (anti no-op churn)',
        () async {
      final dir = await Directory.systemTemp.createTemp('tiko_evo');
      final registry = SkillRegistry()
        ..register(_skill('beta', body: 'BODY_A', sha256: 'sha-a'));
      final engine = SelfEvolutionEngine(
        dataDir: dir.path,
        skills: registry,
      );
      for (var i = 0; i < 3; i++) {
        await engine.recordTurn(
          sessionId: 'g$i',
          success: true,
          toolNames: const [],
          skillSlug: 'beta',
        );
      }
      await engine.consolidate();
      registry.register(
        _skill('beta', body: 'BODY_A', version: 2, sha256: 'sha-b'),
      );
      for (var i = 0; i < 6; i++) {
        await engine.recordTurn(
          sessionId: 'b$i',
          success: false,
          errorCount: 1,
          toolNames: const ['shell'],
          skillSlug: 'beta',
        );
      }
      await engine.consolidate();
      final skill = registry.get('beta')!;
      expect(skill.body, 'BODY_A');
      expect(skill.status, SkillStatus.approved,
          reason: 'tidak ada aksi bila konten kandidat identik');
      expect(
        engine.variantArchive.history('beta').map((v) => v.reason),
        isNot(contains('rolled_back')),
      );
      await dir.delete(recursive: true);
    });

    test('RG-8 event evolution.consolidated membawa jumlah rolled_back',
        () async {
      final dir = await Directory.systemTemp.createTemp('tiko_evo');
      final events = EventBus();
      final registry = SkillRegistry()
        ..register(_skill('beta', body: 'BODY_A', sha256: 'sha-a'));
      final engine = SelfEvolutionEngine(
        dataDir: dir.path,
        skills: registry,
        events: events,
      );
      for (var i = 0; i < 3; i++) {
        await engine.recordTurn(
          sessionId: 'g$i',
          success: true,
          toolNames: const [],
          skillSlug: 'beta',
        );
      }
      await engine.consolidate();
      registry.register(
        _skill('beta', body: 'BODY_B', version: 2, sha256: 'sha-b'),
      );
      for (var i = 0; i < 6; i++) {
        await engine.recordTurn(
          sessionId: 'b$i',
          success: false,
          errorCount: 1,
          toolNames: const ['shell'],
          skillSlug: 'beta',
        );
      }
      await engine.consolidate();
      final consolidated = events
          .recent(limit: 10)
          .firstWhere((e) => e['type'] == 'evolution.consolidated');
      expect(consolidated['rolled_back'], 1);
      await dir.delete(recursive: true);
    });
  });
}
