import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

Fact _fact(
  String id,
  String text, {
  Provenance provenance = Provenance.unknown,
  DateTime? createdAt,
}) =>
    Fact(
      id: id,
      text: text,
      provenance: provenance,
      createdAt: createdAt,
    );

void main() {
  group('ProvenanceTrust.trustScore (S5)', () {
    test('urutan docs/33: user > trustedConfig > {localFile,web,mcp} > '
        '{memory,agent} > unknown (tier setara bernilai sama)', () {
      double t(Provenance p) => ProvenanceTrust.trustScore(p);
      expect(t(Provenance.user), greaterThan(t(Provenance.trustedConfig)));
      expect(t(Provenance.trustedConfig), greaterThan(t(Provenance.localFile)));
      // Tier setara: localFile / web / mcp / email.
      expect(t(Provenance.localFile), t(Provenance.web));
      expect(t(Provenance.web), t(Provenance.mcp));
      expect(t(Provenance.mcp), greaterThan(t(Provenance.memory)));
      expect(t(Provenance.memory), t(Provenance.agent));
      expect(t(Provenance.agent), greaterThan(t(Provenance.unknown)));
    });

    test('bukti eksekusi (executionProven) adalah tier tertinggi', () {
      expect(
        ProvenanceTrust.trustScore(Provenance.user, executionProven: true),
        greaterThan(ProvenanceTrust.trustScore(Provenance.user)),
      );
      expect(ProvenanceTrust.trustScore(Provenance.unknown,
          executionProven: true), 1.0);
    });
  });

  group('ProvenanceTrust.resolveConflict (S5)', () {
    test('provenance lebih tinggi menang walau lebih lama', () {
      final oldUser = _fact('a', 'server prod = jakarta-1',
          provenance: Provenance.user,
          createdAt: DateTime.utc(2026, 1, 1));
      final newWeb = _fact('b', 'server prod = jakarta-2',
          provenance: Provenance.web,
          createdAt: DateTime.utc(2026, 12, 1));
      final r = ProvenanceTrust.resolveConflict(oldUser, newWeb);
      expect(r.winner.id, 'a');
      expect(r.tieBrokenByRecency, isFalse);
    });

    test('seri provenance → terbaru menang + ditandai', () {
      final older = _fact('a', 'deploy v1',
          provenance: Provenance.agent,
          createdAt: DateTime.utc(2026, 1, 1));
      final newer = _fact('b', 'deploy v2',
          provenance: Provenance.agent,
          createdAt: DateTime.utc(2026, 12, 1));
      final r = ProvenanceTrust.resolveConflict(older, newer);
      expect(r.winner.id, 'b');
      expect(r.tieBrokenByRecency, isTrue);
    });

    test('timestamp null diperlakukan paling lama (deterministik)', () {
      final noTime = _fact('a', 'x', provenance: Provenance.user);
      final timed = _fact('b', 'y',
          provenance: Provenance.user,
          createdAt: DateTime.utc(2026, 12, 1));
      expect(ProvenanceTrust.resolveConflict(noTime, timed).winner.id, 'b');
      expect(ProvenanceTrust.resolveConflict(timed, noTime).winner.id, 'b');
    });
  });

  group('MemoryReranker (S5)', () {
    const reranker = MemoryReranker();

    MemoryHit hit(String id, Provenance p) => MemoryHit(
          id: id,
          text: 'ibu kota jakarta',
          score: 0.6,
          confidence: 0.5,
          provenance: p,
        );

    test('user tetap di atas web setelah delegasi ProvenanceTrust', () {
      final out = reranker.rerank(
        'ibu kota jakarta',
        [hit('web', Provenance.web), hit('user', Provenance.user)],
      );
      expect(out.first.id, 'user');
    });

    test('executionProven menaikkan hit unknown ke posisi teratas', () {
      final out = reranker.rerank(
        'ibu kota jakarta',
        [
          hit('user', Provenance.user),
          hit('proven', Provenance.unknown),
        ],
        executionProven: (h) => h.id == 'proven',
      );
      expect(out.first.id, 'proven');
    });
  });
}
