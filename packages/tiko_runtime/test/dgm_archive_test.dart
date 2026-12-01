import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

Skill _skill(String slug, {SkillStatus status = SkillStatus.approved}) =>
    Skill(
      slug: slug,
      name: slug,
      description: 'test skill',
      body: '# $slug',
      status: status,
    );

void main() {
  group('DgmVariantArchive', () {
    test('DA-1 record + load roundtrip bertahan antar restart', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_dgm');
      final path = '${dir.path}/variant_archive.json';
      final a = DgmVariantArchive(path: path);
      final v = a.record(
        slug: 'alpha',
        meanReward: 0.8,
        samples: 5,
        reason: 'initial',
        version: 2,
        successRate: 0.9,
      );
      a.save();

      final b = DgmVariantArchive(path: path)..load();
      expect(b.variants.length, 1);
      expect(b.variants.first.id, v.id);
      expect(b.variants.first.slug, 'alpha');
      expect(b.variants.first.meanReward, closeTo(0.8, 1e-9));
      expect(b.variants.first.samples, 5);
      expect(b.variants.first.reason, 'initial');
      expect(b.variants.first.version, 2);
      expect(b.variants.first.successRate, closeTo(0.9, 1e-9));
      await dir.delete(recursive: true);
    });

    test('DA-2 cap FIFO membuang varian tertua', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_dgm');
      final a = DgmVariantArchive(
        path: '${dir.path}/archive.json',
        maxVariants: 3,
      );
      for (var i = 0; i < 5; i++) {
        a.record(
          slug: 'alpha',
          meanReward: 0.1 * i,
          samples: 3,
          reason: 'improved',
        );
      }
      expect(a.variants.length, 3);
      expect(a.variants.first.meanReward, closeTo(0.2, 1e-9));
      expect(a.variants.last.meanReward, closeTo(0.4, 1e-9));
      await dir.delete(recursive: true);
    });

    test('DA-3 file korup menjadi arsip kosong tanpa melempar', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_dgm');
      final f = File('${dir.path}/archive.json');
      f.writeAsStringSync('{{{ tidak valid !!!');
      final a = DgmVariantArchive(path: f.path)..load();
      expect(a.variants, isEmpty);
      final v = a.record(
        slug: 'alpha',
        meanReward: 0.5,
        samples: 3,
        reason: 'initial',
      );
      expect(v.id, 'v1');
      await dir.delete(recursive: true);
    });

    test('DA-4 bestArchived menerapkan gerbang minSamples', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_dgm');
      final a = DgmVariantArchive(path: '${dir.path}/archive.json');
      a.record(
        slug: 'alpha',
        meanReward: 0.95,
        samples: 1,
        reason: 'initial',
      );
      expect(a.bestArchived('alpha'), isNull,
          reason: 'sampel 1 < minSamples 3');
      a.record(
        slug: 'alpha',
        meanReward: 0.4,
        samples: 4,
        reason: 'regressed',
      );
      final best = a.bestArchived('alpha');
      expect(best, isNotNull);
      expect(best!.samples, 4);
      expect(a.bestArchived('alpha', minSamples: 10), isNull);
      await dir.delete(recursive: true);
    });

    test('DA-5 parentCandidate menolak regresi dan sampel kurang', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_dgm');
      final a = DgmVariantArchive(path: '${dir.path}/archive.json');
      a.record(
        slug: 'alpha',
        meanReward: 0.9,
        samples: 5,
        reason: 'initial',
      );
      expect(
        a.parentCandidate(slug: 'alpha', currentMean: 0.95),
        isNull,
        reason: 'kandidat <= mean saat ini = regresi, ditolak',
      );
      final picked =
          a.parentCandidate(slug: 'alpha', currentMean: 0.5);
      expect(picked, isNotNull);
      expect(picked!.meanReward, closeTo(0.9, 1e-9));
      expect(
        a.parentCandidate(
          slug: 'alpha',
          currentMean: 0.5,
          minSamples: 10,
        ),
        isNull,
        reason: 'tanpa cukup sampel, fail-closed: tanpa rekomendasi',
      );
      expect(
        a.parentCandidate(slug: 'ghost', currentMean: 0.0),
        isNull,
      );
      await dir.delete(recursive: true);
    });

    test('DA-8 history terbaru dulu dan activeVariant snapshot terakhir',
        () async {
      final dir = await Directory.systemTemp.createTemp('tiko_dgm');
      final a = DgmVariantArchive(path: '${dir.path}/archive.json');
      a.record(
        slug: 'alpha',
        meanReward: 0.3,
        samples: 3,
        reason: 'initial',
      );
      a.record(
        slug: 'beta',
        meanReward: 0.7,
        samples: 3,
        reason: 'initial',
      );
      a.record(
        slug: 'alpha',
        meanReward: 0.8,
        samples: 6,
        reason: 'improved',
      );
      final h = a.history('alpha');
      expect(h.length, 2);
      expect(h.first.reason, 'improved');
      expect(h.last.reason, 'initial');
      expect(a.activeVariant('alpha')!.meanReward, closeTo(0.8, 1e-9));
      expect(a.activeVariant('beta')!.meanReward, closeTo(0.7, 1e-9));
      expect(a.activeVariant('ghost'), isNull);
      await dir.delete(recursive: true);
    });

    test('DA-9 id varian unik di seluruh arsip', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_dgm');
      final a = DgmVariantArchive(
        path: '${dir.path}/archive.json',
        maxVariants: 8,
      );
      final ids = <String>{};
      for (var i = 0; i < 20; i++) {
        final v = a.record(
          slug: 'alpha',
          meanReward: 0.01 * i,
          samples: 3,
          reason: 'improved',
        );
        expect(ids.contains(v.id), isFalse, reason: 'id duplikat ${v.id}');
        ids.add(v.id);
      }
      final reloaded = DgmVariantArchive(path: a.path)..load();
      final reloadedIds = reloaded.variants.map((v) => v.id).toSet();
      expect(reloadedIds.length, reloaded.variants.length);
      await dir.delete(recursive: true);
    });
  });

  group('SelfEvolutionEngine x DgmVariantArchive (F26)', () {
    test('DA-6 konsolidasi mencatat snapshot improved/regressed', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_evo');
      final engine = SelfEvolutionEngine(dataDir: dir.path);

      for (var i = 0; i < 3; i++) {
        await engine.recordTurn(
          sessionId: 'f$i',
          success: false,
          errorCount: 2,
          toolNames: const ['shell', 'shell'],
          skillSlug: 'beta',
        );
      }
      await engine.consolidate();
      expect(engine.variantArchive.activeVariant('beta')!.reason, 'initial');

      for (var i = 0; i < 3; i++) {
        await engine.recordTurn(
          sessionId: 's$i',
          success: true,
          toolNames: const [],
          skillSlug: 'beta',
        );
      }
      await engine.consolidate();
      final h = engine.variantArchive.history('beta');
      expect(h.length, 2);
      expect(h.first.reason, 'improved');
      expect(
        h.first.meanReward,
        greaterThan(h.last.meanReward),
      );

      for (var i = 0; i < 6; i++) {
        await engine.recordTurn(
          sessionId: 'r$i',
          success: false,
          errorCount: 3,
          toolNames: const ['shell', 'shell', 'shell'],
          skillSlug: 'beta',
        );
      }
      await engine.consolidate();
      expect(engine.variantArchive.history('beta').first.reason, 'regressed');
      await dir.delete(recursive: true);
    });

    test('DA-7 quarantine skill menghasilkan snapshot quarantined',
        () async {
      final dir = await Directory.systemTemp.createTemp('tiko_evo');
      final registry = SkillRegistry()..register(_skill('alpha'));
      final engine = SelfEvolutionEngine(
        dataDir: dir.path,
        skills: registry,
      );
      for (var i = 0; i < 6; i++) {
        await engine.recordTurn(
          sessionId: 's$i',
          success: false,
          errorCount: 1,
          toolNames: const ['shell'],
          skillSlug: 'alpha',
        );
      }
      await engine.consolidate();
      final h = engine.variantArchive.history('alpha');
      expect(h.map((v) => v.reason), contains('quarantined'));
      final q = h.first;
      expect(q.slug, 'alpha');
      expect(q.samples, greaterThanOrEqualTo(5));
      expect(q.meanReward, lessThan(0.2));
      await dir.delete(recursive: true);
    });

    test('DA-10 arsip injeksi + snapshot minSamples dihormati', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_evo');
      final archive = DgmVariantArchive(
        path: '${dir.path}/custom_archive.json',
        maxVariants: 4,
      );
      final engine = SelfEvolutionEngine(
        dataDir: dir.path,
        injectedVariantArchive: archive,
      );
      await engine.recordTurn(
        sessionId: 's1',
        success: true,
        skillSlug: 'beta',
      );
      await engine.consolidate();
      expect(archive.variants, isEmpty,
          reason: 'sampel 1 < archiveMinSamples 3');
      await dir.delete(recursive: true);
    });
  });
}
