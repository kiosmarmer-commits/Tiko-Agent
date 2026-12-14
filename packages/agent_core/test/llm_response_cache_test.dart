// docs/68 — semantic cache jawaban LLM: hit/miss threshold, TTL, eviksi
// FIFO, dormant tanpa embedder, fail-open pada embedding gagal. Deterministik
// lewat vektor dan clock yang disuntik.
import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

final _vA = <double>[1.0, 0.0, 0.0];
final _vB = <double>[0.0, 1.0, 0.0];
final _vAClose = <double>[0.99, 0.1, 0.0];

LlmResponseCache _cache({
  required Future<List<double>?> Function(String) embed,
  LlmResponseCacheConfig config = const LlmResponseCacheConfig(enabled: true),
  DateTime Function()? clock,
}) =>
    LlmResponseCache(embed: embed, config: config, clock: clock);

void main() {
  test('store lalu lookup identik: hit', () async {
    final cache = _cache(embed: (_) async => _vA);
    await cache.store('pertanyaan pertama', 'jawaban pertama');
    final hit = await cache.lookup('pertanyaan pertama lagi');
    expect(hit.isHit, isTrue);
    expect(hit.answer, 'jawaban pertama');
    expect(hit.reason, 'hit');
    final s = cache.stats();
    expect(s['hits'], 1);
    expect(s['stores'], 1);
  });

  test('prompt mirip di atas threshold: hit', () async {
    final cache = _cache(embed: (_) async => _vAClose);
    await cache.store('apa itu dart', 'bahasa pemrograman');
    final hit = await cache.lookup('apa itu dart language');
    expect(hit.isHit, isTrue);
  });

  test('prompt berbeda di bawah threshold: miss_below_threshold', () async {
    final cache = _cache(embed: (p) async => p.contains('satu') ? _vA : _vB);
    await cache.store('pertanyaan satu', 'jawaban satu');
    final miss = await cache.lookup('pertanyaan dua');
    expect(miss.isHit, isFalse);
    expect(miss.reason, 'miss_below_threshold');
    expect(cache.stats()['misses'], 1);
  });

  test('embedder gagal/vektor kosong: miss no_embedder, store skip',
      () async {
    final cache = _cache(embed: (_) async => <double>[]);
    await cache.store('pertanyaan cukup panjang', 'jawaban');
    final miss = await cache.lookup('pertanyaan cukup panjang');
    expect(miss.isHit, isFalse);
    expect(miss.reason, 'no_embedder');
    expect(cache.stats()['entries'], 0);
    expect(cache.stats()['stores'], 0);
  });

  test('embedder throw: miss fail-open tanpa melempar', () async {
    final cache = _cache(embed: (_) async => throw Exception('embed gagal'));
    final miss = await cache.lookup('pertanyaan cukup panjang');
    expect(miss.isHit, isFalse);
    expect(miss.reason, 'no_embedder');
  });

  test('prompt terlalu pendek: too_short, tidak menyentuh embedder',
      () async {
    var calls = 0;
    final cache = _cache(embed: (_) async {
      calls++;
      return _vA;
    });
    await cache.store('pendek', 'jawaban');
    final miss = await cache.lookup('halo');
    expect(miss.isHit, isFalse);
    expect(miss.reason, 'too_short');
    expect(calls, 0);
    expect(cache.stats()['stores'], 0);
  });

  test('TTL: entri kedaluwarsa tidak dilayani', () async {
    var now = DateTime.utc(2026, 12, 1, 10, 0, 0);
    final cache = _cache(
      embed: (_) async => _vA,
      clock: () => now,
      config: const LlmResponseCacheConfig(
          enabled: true, ttlMinutes: 60),
    );
    await cache.store('pertanyaan cukup panjang', 'jawaban lama');
    final hit = await cache.lookup('pertanyaan cukup panjang');
    expect(hit.isHit, isTrue);
    now = now.add(const Duration(minutes: 61));
    final stale = await cache.lookup('pertanyaan cukup panjang');
    expect(stale.isHit, isFalse);
  });

  test('eviksi FIFO melebihi maxEntries', () async {
    final vectors = <String, List<double>>{};
    final cache = _cache(
      embed: (p) async => vectors.putIfAbsent(
          p, () => p.startsWith('a') ? _vA : _vB),
      config: const LlmResponseCacheConfig(
          enabled: true, maxEntries: 1),
    );
    await cache.store('aaaaaaaa', 'jawaban a');
    await cache.store('bbbbbbbb', 'jawaban b');
    final s = cache.stats();
    expect(s['entries'], 1);
    expect(s['evictions'], 1);
  });

  test('cosineSimilarity: guard norm-nol dan panjang beda', () {
    expect(cosineSimilarity(<double>[], _vA), 0.0);
    expect(cosineSimilarity(_vA, <double>[0.0, 0.0]), 0.0);
    expect(cosineSimilarity(_vA, _vA), closeTo(1.0, 1e-9));
    expect(cosineSimilarity(_vA, _vB), 0.0);
  });

  test('config disabled: lookup disabled tanpa embed', () async {
    var calls = 0;
    final cache = _cache(
      embed: (_) async {
        calls++;
        return _vA;
      },
      config: const LlmResponseCacheConfig(enabled: false),
    );
    final r = await cache.lookup('pertanyaan cukup panjang');
    expect(r.isHit, isFalse);
    expect(r.reason, 'disabled');
    expect(calls, 0);
  });
}
