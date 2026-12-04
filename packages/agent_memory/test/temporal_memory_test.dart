import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

/// F25 — memori bi-temporal (Zep/Graphiti, arXiv 2501.13956) + harness
/// LongMemEval-style (arXiv 2410.10813). Fakta ter-supersede tidak dihapus
/// (valid_until diset); query point-in-time menjawab "apa yang benar pada
/// waktu T"; query sekarang tidak boleh bocor nilai lama.
/// Memori adapter yang meniru perilaku store bi-temporal yang benar:
/// fact lama di-invalidate saat fakta baru masuk.
class CorrectTemporalMemory implements LongMemEvalMemory {
  final index = InMemoryTemporalIndex();

  CorrectTemporalMemory() {
    index.add(text: 'user works at PT Lama', recordedAt: t1, validFrom: t1);
    index.add(text: 'user lives in Bandung', recordedAt: t1, validFrom: t1);
    index.add(text: 'user works at PT Baru', recordedAt: t2, validFrom: t2);
    index.add(text: 'user adopted a cat named Mochi', recordedAt: t3);
    index.invalidate('user works at PT Lama', asOf: t2);
  }

  @override
  List<String> factsValidAt(DateTime at, {required String query}) =>
      index.factsValidAt(at, query: query);
}

/// Memori yang bocor: fakta ter-supersede tetap terindeks tanpa
/// validity — harus GAGAL pada q1 (knowledge_update) di harness.
class LeakyMemory implements LongMemEvalMemory {
  final facts = <String>[
    'user works at PT Lama',
    'user lives in Bandung',
    'user works at PT Baru',
    'user adopted a cat named Mochi',
  ];

  @override
  List<String> factsValidAt(DateTime at, {required String query}) => facts;
}

final DateTime t1 = DateTime.parse('2025-01-01T00:00:00Z').toUtc();
final DateTime t2 = DateTime.parse('2025-06-01T00:00:00Z').toUtc();
final DateTime t3 = DateTime.parse('2025-09-01T00:00:00Z').toUtc();

void main() {
  DateTime utc(String iso) => DateTime.parse(iso).toUtc();

  group('Fact bi-temporal (TM-1)', () {
    test('isActiveAt: batas validFrom/validUntil', () {
      const f = Fact(
        id: 'f1',
        text: 'kerja di PT A',
        validFrom: null,
        validUntil: null,
      );
      expect(f.isActiveAt(utc('2026-01-01T00:00:00Z')), isTrue);

      final bounded = Fact(
        id: 'f2',
        text: 'kerja di PT A',
        validFrom: utc('2025-01-01T00:00:00Z'),
        validUntil: utc('2026-01-01T00:00:00Z'),
      );
      expect(bounded.isActiveAt(utc('2024-12-31T23:59:59Z')), isFalse);
      expect(bounded.isActiveAt(utc('2025-01-01T00:00:00Z')), isTrue);
      expect(bounded.isActiveAt(utc('2025-06-15T12:00:00Z')), isTrue);
      expect(bounded.isActiveAt(utc('2026-01-01T00:00:00Z')), isFalse,
          reason: 'valid_until eksklusif');
    });

    test('toJson roundtrip membawa valid_from/valid_until', () {
      final f = Fact(
        id: 'f3',
        text: 'x',
        validFrom: utc('2025-01-01T00:00:00Z'),
        validUntil: utc('2026-01-01T00:00:00Z'),
      );
      final j = f.toJson();
      expect(j['valid_from'], '2025-01-01T00:00:00.000Z');
      expect(j['valid_until'], '2026-01-01T00:00:00.000Z');
    });
  });

  group('SqliteMemoryStore bi-temporal (TM-2..TM-4)', () {
    late Directory tmp;
    setUp(() async => tmp = await Directory.systemTemp.createTemp('tiko_temporal_'));
    tearDown(() => tmp.delete(recursive: true));

    test('search vs searchAt: fakta ter-supersede lupa sekarang, ingat masa lalu',
        () async {
      final store = await SqliteMemoryStore.tryOpen('${tmp.path}/mem.db');
      if (store == null) return; // libsqlite3 tidak ada — jalur sqlite dilewati.

      final t1 = utc('2025-01-01T00:00:00Z');
      final t2 = utc('2025-06-01T00:00:00Z');

      await store.upsertFact(Fact(
        id: 'job-old',
        text: 'user works at PT Lama',
        ownerKey: 'u1',
        createdAt: t1,
        validFrom: t1,
        validUntil: t2,
      ));
      await store.upsertFact(Fact(
        id: 'job-new',
        text: 'user works at PT Baru',
        ownerKey: 'u1',
        createdAt: t2,
        validFrom: t2,
      ));

      final now = utc('2026-01-01T00:00:00Z');
      final hitsNow = await store.searchAt('user works at', at: now);
      expect(hitsNow.map((h) => h.id), contains('job-new'));
      expect(hitsNow.map((h) => h.id), isNot(contains('job-old')),
          reason: 'fakta lama berhenti berlaku di t2');

      final hitsPast = await store.searchAt('user works at', at: t1);
      expect(hitsPast.map((h) => h.id), contains('job-old'),
          reason: 'point-in-time sebelum supersede tetap melihat fakta lama');
      expect(hitsPast.map((h) => h.id), isNot(contains('job-new')));

      store.close();
    });

    test('invalidateFact: supersede tanpa hapus; id tak dikenal false', () async {
      final store = await SqliteMemoryStore.tryOpen('${tmp.path}/mem.db');
      if (store == null) return;

      final t1 = utc('2025-01-01T00:00:00Z');
      final t2 = utc('2025-06-01T00:00:00Z');
      await store.upsertFact(Fact(
        id: 'city',
        text: 'user lives in Bandung',
        ownerKey: 'u1',
        createdAt: t1,
        validFrom: t1,
      ));

      expect(await store.invalidateFact('city', asOf: t2), isTrue);
      expect(await store.invalidateFact('unknown-id'), isFalse);

      final now = utc('2026-01-01T00:00:00Z');
      expect(
        (await store.searchAt('user lives', at: now)).map((h) => h.id),
        isNot(contains('city')),
      );
      expect(
        (await store.searchAt('user lives', at: t1)).map((h) => h.id),
        contains('city'),
      );
      final fact = await store.factById('city');
      expect(fact, isNotNull);
      expect(fact!.validUntil, t2, reason: 'baris dipertahankan, bukan dihapus');

      store.close();
    });
  });

  group('PersistentMemoryStore bi-temporal (TM-5..TM-6)', () {
    late Directory tmp;
    setUp(() async => tmp = await Directory.systemTemp.createTemp('tiko_temporal_p_'));
    tearDown(() => tmp.delete(recursive: true));

    test('roundtrip valid_from/valid_until + searchAt point-in-time', () async {
      final t1 = utc('2025-01-01T00:00:00Z');
      final t2 = utc('2025-06-01T00:00:00Z');
      final now = utc('2026-01-01T00:00:00Z');

      final store = PersistentMemoryStore(dataDir: tmp.path);
      await store.upsertFact(Fact(
        id: 'car-old',
        text: 'user drives a Toyota',
        createdAt: t1,
        validFrom: t1,
        validUntil: t2,
      ));
      await store.upsertFact(Fact(
        id: 'car-new',
        text: 'user drives a Honda',
        createdAt: t2,
        validFrom: t2,
      ));

      expect(
        (await store.searchAt('user drives', at: now)).map((h) => h.id),
        contains('car-new'),
      );
      expect(
        (await store.searchAt('user drives', at: now)).map((h) => h.id),
        isNot(contains('car-old')),
      );
      expect(
        (await store.searchAt('user drives', at: t1)).map((h) => h.id),
        contains('car-old'),
      );

      final reloaded = PersistentMemoryStore(dataDir: tmp.path);
      final oldFact = await reloaded.factById('car-old');
      expect(oldFact, isNotNull);
      expect(oldFact!.validFrom, t1);
      expect(oldFact.validUntil, t2);
    });

    test('invalidateFact memindahkan valid_until, searchAt tetap melihat',
        () async {
      final t1 = utc('2025-01-01T00:00:00Z');
      final t2 = utc('2025-09-01T00:00:00Z');
      final store = PersistentMemoryStore(dataDir: tmp.path);
      await store.upsertFact(Fact(
        id: 'phone',
        text: 'user phone is 0812',
        createdAt: t1,
        validFrom: t1,
      ));

      expect(await store.invalidateFact('phone', asOf: t2), isTrue);
      expect(await store.invalidateFact('nope'), isFalse);

      expect(
        (await store.search('user phone')).map((h) => h.id),
        isNot(contains('phone')),
      );
      expect(
        (await store.searchAt('user phone', at: t1)).map((h) => h.id),
        contains('phone'),
      );
    });
  });

  group('LongMemEval harness (TM-7..TM-9)', () {
    LongMemEvalFixture goldenFixture() => LongMemEvalFixture.fromJson({
          'sessions': [
            {
              'id': 's1',
              'at': t1.toIso8601String(),
              'facts': [
                'user works at PT Lama',
                'user lives in Bandung',
              ],
            },
            {
              'id': 's2',
              'at': t2.toIso8601String(),
              'facts': [
                'user works at PT Baru',
              ],
            },
            {
              'id': 's3',
              'at': t3.toIso8601String(),
              'facts': [
                'user adopted a cat named Mochi',
              ],
            },
          ],
          'questions': [
            {
              'id': 'q1',
              'type': 'knowledge_update',
              'question': 'where does the user work now',
              'expect_terms': ['PT Baru'],
              'forbid_terms': ['PT Lama'],
            },
            {
              'id': 'q2',
              'type': 'temporal_reasoning',
              'question': 'where did the user work in early 2025',
              'queried_at': t1.toIso8601String(),
              'expect_terms': ['PT Lama'],
              'forbid_terms': ['PT Baru'],
            },
            {
              'id': 'q3',
              'type': 'abstention',
              'question': 'what is the users favorite kuantum flavor',
              'expect_abstain': true,
            },
            {
              'id': 'q4',
              'type': 'multi_session',
              'question': 'does the user have a pet cat',
              'expect_terms': ['Mochi'],
            },
          ],
        });

    test('TM-7: fixture golden — akurasi 1.0 dengan indeks bi-temporal benar',
        () async {
      final report = await const LongMemEval()
          .run(CorrectTemporalMemory(), goldenFixture());
      expect(report.accuracy, 1.0);
      expect(report.correct, 4);
      expect(report.abstentionCorrect, 1);
      expect(report.perType['knowledge_update'], 1.0);
      expect(report.perType['temporal_reasoning'], 1.0);
      expect(report.perType['abstention'], 1.0);
      final json = report.toJson();
      expect(json['total_questions'], 4);
      expect(jsonEncode(json), isNotEmpty);
    });

    test('TM-8: memori bocor terdeteksi — knowledge_update gagal', () async {
      final report =
          await const LongMemEval().run(LeakyMemory(), goldenFixture());
      final q1 = report.perQuestion.firstWhere((q) => q['id'] == 'q1');
      expect(q1['correct'], isFalse,
          reason: 'fakta lama bocor ke query sekarang');
      expect(report.accuracy, lessThan(1.0));
    });

    test('TM-9: InMemoryTemporalIndex — validity + invalidation + urutan',
        () async {
      final index = InMemoryTemporalIndex();
      index.add(text: 'alpha project deadline is Monday', recordedAt: t1);
      index.add(text: 'alpha project deadline is Friday', recordedAt: t2);
      index.invalidate('alpha project deadline is Monday', asOf: t2);

      expect(index.factsValidAt(t1, query: 'alpha deadline'),
          ['alpha project deadline is Monday']);
      expect(
          index.factsValidAt(t2, query: 'alpha deadline'),
          ['alpha project deadline is Friday'],
          reason: 'tie-break: fakta lebih baru dulu');
      expect(index.factsValidAt(t2, query: 'halo dunia tak berhubungan'),
          isEmpty,
          reason: 'tanpa token cocok — tidak ada hit');
    });
  });

  group('LongMemEvalFact parsing (TM-10)', () {
    test('string polos dan object dengan jendela validitas', () {
      const sessionJson = {
        'id': 's1',
        'at': '2026-01-01T09:00:00Z',
        'facts': [
          'fakta polos',
          {
            'text': 'fakta berbatas',
            'valid_from': '2026-01-01T00:00:00Z',
            'valid_until': '2026-02-01T00:00:00Z',
          },
        ],
      };
      final s = LongMemEvalSession.fromJson(sessionJson);
      expect(s.factTexts, ['fakta polos', 'fakta berbatas']);
      expect(s.facts[0].validUntil, isNull);
      expect(
          s.facts[1].validUntil,
          DateTime.parse('2026-02-01T00:00:00Z').toUtc());
      expect(
          s.facts[1].validFrom,
          DateTime.parse('2026-01-01T00:00:00Z').toUtc());
    });

    test('supersedesi via valid_until lolos harness temporal-update', () async {
      final fixture = LongMemEvalFixture.fromJson({
        'sessions': [
          {
            'id': 's1',
            'at': '2026-01-01T09:00:00Z',
            'facts': [
              {
                'text': 'kota domisili utama pelanggan: Bandung',
                'valid_until': '2026-02-01T09:00:00Z',
              },
            ],
          },
          {
            'id': 's2',
            'at': '2026-02-01T09:00:00Z',
            'facts': ['kota domisili utama pelanggan: Surabaya'],
          },
        ],
        'questions': [
          {
            'id': 'q1',
            'type': 'multi_session',
            'question': 'domisili utama pelanggan kota apa',
            'expect_terms': ['surabaya'],
            'forbid_terms': ['bandung'],
          },
        ],
      });
      final memory = InMemoryTemporalIndex();
      for (final s in fixture.sessions) {
        for (final f in s.facts) {
          memory.add(
            text: f.text,
            recordedAt: s.at,
            validFrom: f.validFrom,
            validUntil: f.validUntil,
          );
        }
      }
      final report = await const LongMemEval().run(memory, fixture);
      expect(report.accuracy, 1.0);
    });
  });
}
