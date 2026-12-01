import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

Skill _skill(String slug, {SkillStatus status = SkillStatus.approved}) =>
    Skill(
      slug: slug,
      name: 'skill-$slug',
      description: 'test skill',
      body: '# $slug',
      status: status,
    );

typedef Stat = ({double mean, int count});

void main() {
  group('FrontierCurriculum propose (F28)', () {
    test('FC-1 skill runtuh diusulkan tugas recover difficulty 0', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_fc');
      final c = FrontierCurriculum(path: '${dir.path}/frontier.json');
      final proposed = await Future(() => c.propose(stats: {
            'alpha': (mean: 0.15, count: 6),
          }));
      expect(proposed.length, 1);
      expect(proposed.first.kind, 'recover');
      expect(proposed.first.difficulty, 0);
      expect(proposed.first.slug, 'alpha');
      expect(proposed.first.prompt, contains('alpha'));
      await dir.delete(recursive: true);
    });

    test('FC-2 skill band tengah diusulkan drill dengan difficulty sesuai',
        () async {
      final dir = await Directory.systemTemp.createTemp('tiko_fc');
      final c = FrontierCurriculum(path: '${dir.path}/frontier.json');
      final low = c.propose(stats: {
        'alpha': (mean: 0.35, count: 5),
      });
      expect(low.single.kind, 'drill');
      expect(low.single.difficulty, 1);
      c.recordOutcome(low.single.id, passed: true);

      final mid = c.propose(stats: {
        'alpha': (mean: 0.55, count: 8),
      });
      expect(mid.single.difficulty, 2);
      c.recordOutcome(mid.single.id, passed: true);

      final high = c.propose(stats: {
        'alpha': (mean: 0.7, count: 10),
      });
      expect(high.single.difficulty, 3);
      await dir.delete(recursive: true);
    });

    test('FC-3 skill kuat diusulkan tugas extension komposisi', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_fc');
      final c = FrontierCurriculum(path: '${dir.path}/frontier.json');
      final proposed = c.propose(
        stats: {
          'alpha': (mean: 0.9, count: 10),
          'beta': (mean: 0.85, count: 8),
          'gamma': (mean: 0.5, count: 6),
        },
        skills: {
          'alpha': _skill('alpha'),
          'beta': _skill('beta'),
          'gamma': _skill('gamma'),
        },
      );
      final ext = proposed.where((t) => t.kind == 'extension').toList();
      expect(ext.length, 2);
      expect(ext.every((t) => t.difficulty == 3), isTrue);
      final partners = ext.map((t) => t.partnerSlug).toSet();
      expect(partners.contains('alpha') || partners.contains('beta'), isTrue);
      expect(partners.contains('gamma'), isFalse,
          reason: 'gamma belum kuat, tidak layak jadi pasangan');
      await dir.delete(recursive: true);
    });

    test('FC-4 tanpa sampel cukup tidak ada usulan (fail-closed)', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_fc');
      final c = FrontierCurriculum(path: '${dir.path}/frontier.json');
      final proposed = c.propose(stats: {
        'baru': (mean: 0.5, count: 2),
        'kosong': (mean: 0.5, count: 0),
      });
      expect(proposed, isEmpty);
      expect(c.openTasks, isEmpty);
      await dir.delete(recursive: true);
    });

    test('FC-5 dedup open task per skill + cap global open tasks', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_fc');
      final c = FrontierCurriculum(path: '${dir.path}/frontier.json');
      final first = c.propose(stats: {'alpha': (mean: 0.5, count: 5)});
      expect(first.length, 1);
      final second = c.propose(stats: {'alpha': (mean: 0.55, count: 6)});
      expect(second, isEmpty,
          reason: 'masih ada open task untuk alpha — tidak duplikat');

      final capped = FrontierCurriculum(
        path: '${dir.path}/frontier2.json',
        maxOpenTasks: 2,
      );
      final many = capped.propose(stats: {
        'a': (mean: 0.5, count: 5),
        'b': (mean: 0.5, count: 5),
        'c': (mean: 0.5, count: 5),
      });
      expect(many.length, 2, reason: 'cap maxOpenTasks 2');
      await dir.delete(recursive: true);
    });

    test('FC-6 recordOutcome menutup tugas + event; next() prioritas urut',
        () async {
      final dir = await Directory.systemTemp.createTemp('tiko_fc');
      var eventKind = '';
      final c = FrontierCurriculum(
        path: '${dir.path}/frontier.json',
        emitEvent: (type, data) => eventKind = type,
      );
      final tasks = c.propose(stats: {
        'alpha': (mean: 0.15, count: 6),
        'beta': (mean: 0.5, count: 6),
        'gamma': (mean: 0.9, count: 6),
        'delta': (mean: 0.9, count: 6),
      });
      expect(tasks.length, 4);
      final next = c.next()!;
      expect(next.kind, 'recover', reason: 'recover prioritas tertinggi');
      expect(c.recordOutcome('t999', passed: true), isFalse,
          reason: 'id tak dikenal ditolak');
      expect(c.recordOutcome(next.id, passed: true), isTrue);
      expect(eventKind, 'curriculum.frontier_outcome');
      expect(
        c.next()!.kind,
        isNot('recover'),
        reason: 'recover sudah tutup — berikutnya drill',
      );
      expect(c.recordOutcome(next.id, passed: false), isFalse,
          reason: 'tugas sudah tutup, tidak bisa dicatat dua kali');
      await dir.delete(recursive: true);
    });

    test('FC-7 persist roundtrip dan file korup mulai kosong', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_fc');
      final path = '${dir.path}/frontier.json';
      final c = FrontierCurriculum(path: path);
      c.propose(stats: {'alpha': (mean: 0.5, count: 5)});

      final reloaded = FrontierCurriculum(path: path)..load();
      expect(reloaded.openTasks.length, 1);
      expect(reloaded.openTasks.first.slug, 'alpha');
      expect(reloaded.next(), isNotNull);

      File(path).writeAsStringSync('{{{ korup !!!');
      final corrupt = FrontierCurriculum(path: path)..load();
      expect(corrupt.openTasks, isEmpty);
      expect(corrupt.next(), isNull);
      expect(
        () => corrupt.propose(stats: {'beta': (mean: 0.5, count: 5)}),
        returnsNormally,
      );
      await dir.delete(recursive: true);
    });

    test('FC-8 cap FIFO maxTasks membuang tugas tertua', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_fc');
      final c = FrontierCurriculum(
        path: '${dir.path}/frontier.json',
        maxTasks: 3,
      );
      for (var round = 0; round < 5; round++) {
        final t = c.propose(stats: {'s$round': (mean: 0.5, count: 5)});
        expect(t.length, 1);
        c.recordOutcome(t.single.id, passed: true);
      }
      expect(c.tasks.length, 3);
      expect(c.tasks.first.slug, 's2', reason: 's0 dan s1 ter-eviksi FIFO');
      await dir.delete(recursive: true);
    });

    test('FC-9 proposeFrom(engine) memakai bukti bandit nyata', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_fc');
      final registry = SkillRegistry()..register(_skill('alpha'));
      final engine = SelfEvolutionEngine(dataDir: dir.path);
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
      final c = FrontierCurriculum(path: '${dir.path}/frontier.json');
      final proposed = c.proposeFrom(engine, skills: registry);
      expect(proposed.length, 1);
      expect(proposed.single.slug, 'alpha');
      expect(proposed.single.kind, 'recover',
          reason: 'mean alpha 0.075 < 0.2 — frontier di dasar');
      expect(proposed.single.prompt, contains('skill-alpha'),
          reason: 'nama skill dari registry dipakai di prompt');
      await dir.delete(recursive: true);
    });
  });
}
