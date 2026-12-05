import 'package:agent_core/agent_core.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

void main() {
  Fact fact(
    String id,
    String text, {
    String ownerKey = 'user-a',
    Provenance provenance = Provenance.memory,
    String state = 'active',
  }) =>
      Fact(
        id: id,
        text: text,
        ownerKey: ownerKey,
        provenance: provenance,
        state: state,
        createdAt: DateTime.utc(2026, 1, 15),
      );

  group('ContradictionReconciler (S9)', () {
    test('tidak ada fakta \u2192 laporan nol', () {
      final report = const ContradictionReconciler().reconcile(
        const [],
        (_, __) => fail('tidak boleh ada flag'),
      );
      expect(report.scanned, 0);
      expect(report.conflicts, 0);
      expect(report.flagged, 0);
    });

    test('marker negasi asimetris \u2192 konflik terdeteksi', () {
      final losers = <Fact>[];
      final report = const ContradictionReconciler().reconcile(
        [
          fact('f1', 'server produksi memakai port 8080'),
          fact('f2', 'server produksi tidak memakai port 8080'),
        ],
        (loser, winner) => losers.add(loser),
      );
      expect(report.conflicts, 1);
      expect(report.flagged, 1);
      expect(losers, hasLength(1));
      expect(losers.single.id, isIn(['f1', 'f2']));
    });

    test('angka berbeda pada topik sama \u2192 konflik terdeteksi', () {
      final report = const ContradictionReconciler().reconcile(
        [
          fact('f1', 'database berjalan di port 5432'),
          fact('f2', 'database berjalan di port 5433'),
        ],
        (_, __) {},
      );
      expect(report.conflicts, 1);
      expect(report.flagged, 1);
    });

    test('teks identik \u2192 bukan konflik', () {
      final report = const ContradictionReconciler().reconcile(
        [
          fact('f1', 'deploy memakai script apply.sh'),
          fact('f2', 'deploy memakai script apply.sh'),
        ],
        (_, __) => fail('teks identik bukan konflik'),
      );
      expect(report.conflicts, 0);
      expect(report.flagged, 0);
    });

    test('topik berbeda (overlap rendah) \u2192 bukan konflik', () {
      final report = const ContradictionReconciler().reconcile(
        [
          fact('f1', 'deploy memakai script apply.sh'),
          fact('f2', 'kopi diseduh dengan aer_press setiap pagi'),
        ],
        (_, __) => fail('topik berbeda bukan konflik'),
      );
      expect(report.conflicts, 0);
    });

    test('ownerKey berbeda \u2192 tidak disandingkan (isolasi profil)', () {
      final report = const ContradictionReconciler().reconcile(
        [
          fact('f1', 'database berjalan di port 5432'),
          fact(
            'f2',
            'database tidak berjalan di port 5432',
            ownerKey: 'user-b',
          ),
        ],
        (_, __) => fail('lintas owner tidak boleh dibandingkan'),
      );
      expect(report.conflicts, 0);
    });

    test('resolusi provenance: sumber lebih dipercaya menang', () {
      Fact? loser;
      Fact? winner;
      const ContradictionReconciler().reconcile(
        [
          fact('lemah', 'cache TTL adalah 300 detik',
              provenance: Provenance.memory),
          fact('kuat', 'cache TTL tidak 300 detik',
              provenance: Provenance.user),
        ],
        (l, w) {
          loser = l;
          winner = w;
        },
      );
      expect(winner!.id, 'kuat');
      expect(loser!.id, 'lemah');
    });

    test('fakta non-aktif dikecualikan dari scan', () {
      final report = const ContradictionReconciler().reconcile(
        [
          fact('f1', 'database berjalan di port 5432'),
          fact('f2', 'database tidak berjalan di port 5432',
              state: 'rejected'),
        ],
        (_, __) => fail('fakta non-aktif tidak boleh discan'),
      );
      expect(report.scanned, 1);
      expect(report.conflicts, 0);
    });

    test('cap maxScan: hanya n fakta pertama yang discan', () {
      final facts = [
        for (var i = 0; i < 10; i++)
          fact('f${i.toString().padLeft(2, '0')}',
              'database berjalan di port 543$i'),
      ];
      final report = const ContradictionReconciler(maxScan: 4).reconcile(
        facts,
        (_, __) {},
      );
      expect(report.scanned, 4);
    });

    test('satu fakta kalah dari beberapa lawan hanya di-flag sekali', () {
      final losers = <String>[];
      final report = const ContradictionReconciler().reconcile(
        [
          fact('f1', 'cache TTL adalah 300 detik'),
          fact('f2', 'cache TTL tidak 300 detik'),
          fact('f3', 'cache TTL bukan 300 detik'),
        ],
        (loser, _) => losers.add(loser.id),
      );
      expect(losers, hasLength(1));
      expect(report.flagged, 1);
    });

    test('toJson membawa scanned/conflicts/flagged', () {
      final report = ContradictionReport(scanned: 10, conflicts: 2, flagged: 1);
      expect(report.toJson(), {
        'scanned': 10,
        'conflicts': 2,
        'flagged': 1,
      });
    });
  });
}
