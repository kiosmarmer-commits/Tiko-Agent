import 'dart:io';
import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  final session = Session(id: 's', channel: 'cli', userKey: 'u');
  ToolContext ctx() => ToolContext(session: session, workspacePath: '.');

  List<Map<String, dynamic>> sampleCandles([int n = 80]) {
    final candles = <Map<String, dynamic>>[];
    var price = 100.0;
    for (var i = 0; i < n; i++) {
      price += (i % 7 - 3) * 0.8 + 0.15;
      candles.add({
        'waktu': DateTime.utc(2026, 1, 1).add(Duration(days: i)).toIso8601String(),
        'open': price - 0.3,
        'high': price + 0.6,
        'low': price - 0.7,
        'close': price,
        'volume': 1000 + i * 10,
      });
    }
    return candles;
  }

  Map<String, dynamic> prediksiToolsByName() => {
        for (final t in createPrediksiTools()) t.spec.name: t,
      };

  test('semua 18 tool prediksi terdaftar di createBuiltinTools', () {
    final all = createBuiltinTools();
    final names = all.map((t) => t.spec.name).toSet();
    for (final n in [
      'prediksi_teknikal',
      'prediksi_ensemble',
      'prediksi_siklus',
      'prediksi_backtest',
      'prediksi_risiko',
      'prediksi_lstm',
      'prediksi_monte_carlo',
      'prediksi_arima',
      'prediksi_regime',
      'prediksi_volatilitas',
      'prediksi_kointegrasi',
      'prediksi_tuning',
      'prediksi_logreg',
      'prediksi_tcn',
      'prediksi_ensemble_dinamis',
      'prediksi_onchain',
      'prediksi_fetch_candles',
      'prediksi_fear_greed',
    ]) {
      expect(names, contains(n), reason: '$n harus ada di builtin tools');
    }
  });

  test('spec prediksi: risk low + parallelSafe + schema candles required', () {
    for (final t in createPrediksiTools()) {
      expect(t.spec.risk, 'low', reason: '${t.spec.name} harus risk low');
      expect(t.spec.parallelSafe, isTrue);
      expect(t.spec.inputSchema['type'], 'object');
    }
    expect(
      (prediksiToolsByName()['prediksi_teknikal']!.spec.inputSchema['required']
          as List),
      contains('candles'),
    );
  });

  test('prediksi_teknikal e2e: sinyal valid dari candle contoh', () async {
    final tool = prediksiToolsByName()['prediksi_teknikal']!;
    final r = await tool.run({'candles': sampleCandles()}, ctx());
    expect(r.isError, isFalse, reason: r.content);
    final body = jsonDecode(r.content) as Map<String, dynamic>;
    expect(body['metode'], isNotEmpty);
    expect(['beli', 'jual', 'tahan'], contains(body['arah']));
    final skor = body['skor'] as num;
    expect(skor >= -1.0 && skor <= 1.0, isTrue);
  });

  test('prediksi_ensemble e2e: multi-metode + skor dalam rentang', () async {
    final tool = prediksiToolsByName()['prediksi_ensemble']!;
    final r = await tool.run({'candles': sampleCandles()}, ctx());
    expect(r.isError, isFalse, reason: r.content);
    final body = jsonDecode(r.content) as Map<String, dynamic>;
    final sinyal = body['sinyal'] as Map<String, dynamic>;
    expect(['beli', 'jual', 'tahan'], contains(sinyal['arah']));
    final skor = sinyal['skor'] as num;
    expect(skor >= -1.0 && skor <= 1.0, isTrue);
  });

  test('prediksi_siklus e2e: hasil siklus tanpa candle', () async {
    final tool = prediksiToolsByName()['prediksi_siklus']!;
    final r = await tool.run({'tanggal': '2026-11-12'}, ctx());
    expect(r.isError, isFalse, reason: r.content);
  });

  test('prediksi_backtest e2e: metrik backtest dari candle contoh', () async {
    final tool = prediksiToolsByName()['prediksi_backtest']!;
    final r = await tool.run({
      'candles': sampleCandles(),
      'mulai': 40,
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);
  });

  test('prediksi_risiko e2e: stop/posisi dari candle + input risiko', () async {
    final tool = prediksiToolsByName()['prediksi_risiko']!;
    final r = await tool.run({
      'candles': sampleCandles(),
      'modal': 10000000,
      'risiko_persen': 1.0,
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);
  });

  test('prediksi_lstm e2e: sinyal valid dari candle contoh (epoch rendah)',
      () async {
    final tool = prediksiToolsByName()['prediksi_lstm']!;
    final r = await tool.run({
      'candles': sampleCandles(220),
      'epoch': 2,
      'maks_latih': 80,
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);
    final body = jsonDecode(r.content) as Map<String, dynamic>;
    expect(['beli', 'jual', 'tahan'], contains(body['arah']));
    final skor = body['skor'] as num;
    expect(skor >= -1.0 && skor <= 1.0, isTrue);
    expect(body['peringatan'] ?? body['catatan'], isNotNull);
  });

  test('prediksi_monte_carlo e2e: prob_naik + persentil dari candle contoh',
      () async {
    final tool = prediksiToolsByName()['prediksi_monte_carlo']!;
    final r = await tool.run({
      'candles': sampleCandles(),
      'jalur': 1000,
      'mode': 'bootstrap',
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);
    final body = jsonDecode(r.content) as Map<String, dynamic>;
    final probNaik = body['prob_naik'] as num;
    expect(probNaik >= 0.0 && probNaik <= 1.0, isTrue);
    expect(body['median'], isA<num>());
    expect(body['var95'], isA<num>());
    expect(body['persentil_5'], isA<num>());
    expect(body['persentil_95'], isA<num>());
    expect(body['peringatan'], isNotNull);
  });

  test('prediksi_monte_carlo: mode invalid ditolak dengan pesan jelas',
      () async {
    final tool = prediksiToolsByName()['prediksi_monte_carlo']!;
    final r = await tool.run({
      'candles': sampleCandles(),
      'mode': 'teleport',
    }, ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains("mode harus 'gbm' atau 'bootstrap'"));
  });

  test('prediksi_monte_carlo: candle < 30 tetap oke tanpa statistik penuh',
      () async {
    final tool = prediksiToolsByName()['prediksi_monte_carlo']!;
    final r = await tool.run({'candles': sampleCandles(20)}, ctx());
    expect(r.isError, isFalse, reason: r.content);
    final body = jsonDecode(r.content) as Map<String, dynamic>;
    expect(body['prob_naik'], isNull);
    expect(body['arah'], 'tahan');
  });

  test('prediksi_arima e2e: ramalan dari candle contoh', () async {
    final tool = prediksiToolsByName()['prediksi_arima']!;
    final r = await tool.run({'candles': sampleCandles()}, ctx());
    expect(r.isError, isFalse, reason: r.content);
    final body = jsonDecode(r.content) as Map<String, dynamic>;
    expect(['beli', 'jual', 'tahan'], contains(body['arah']));
  });

  test('prediksi_regime e2e: regime + volatilitas valid', () async {
    final tool = prediksiToolsByName()['prediksi_regime']!;
    final r = await tool.run({'candles': sampleCandles(150)}, ctx());
    expect(r.isError, isFalse, reason: r.content);
    final body = jsonDecode(r.content) as Map<String, dynamic>;
    expect(['trending', 'ranging'], contains(body['regime']));
    expect(['rendah', 'sedang', 'tinggi'], contains(body['volatilitas']));
  });

  test('prediksi_volatilitas e2e: ewma dan garch', () async {
    final tool = prediksiToolsByName()['prediksi_volatilitas']!;
    final ewma = await tool.run({'candles': sampleCandles(80)}, ctx());
    expect(ewma.isError, isFalse, reason: ewma.content);
    final garch = await tool.run({
      'candles': sampleCandles(80),
      'metode': 'garch',
    }, ctx());
    expect(garch.isError, isFalse, reason: garch.content);
    final body = jsonDecode(garch.content) as Map<String, dynamic>;
    final al = body['alpha'] as num;
    final be = body['beta'] as num;
    expect(al + be, lessThan(1));
  });

  test('prediksi_volatilitas: metode invalid ditolak', () async {
    final tool = prediksiToolsByName()['prediksi_volatilitas']!;
    final r = await tool.run({
      'candles': sampleCandles(80),
      'metode': 'black-scholes',
    }, ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains("metode harus 'ewma' atau 'garch'"));
  });

  test('prediksi_kointegrasi e2e: pasangan searah mendekati kointegrasi',
      () async {
    final a = sampleCandles(100);
    final b = [
      for (final c in a)
        {
          ...c,
          'open': (c['open'] as num) * 2,
          'high': (c['high'] as num) * 2,
          'low': (c['low'] as num) * 2,
          'close': (c['close'] as num) * 2,
        },
    ];
    final tool = prediksiToolsByName()['prediksi_kointegrasi']!;
    final r = await tool.run({'candles_a': a, 'candles_b': b}, ctx());
    expect(r.isError, isFalse, reason: r.content);
    final body = jsonDecode(r.content) as Map<String, dynamic>;
    expect(body['hedge_rasio'], closeTo(1.0, 0.1));
    expect(body['terkointegrasi_5pct'], isTrue);
  });

  test('prediksi_kointegrasi: data pendek ditolak dengan pesan jelas',
      () async {
    final tool = prediksiToolsByName()['prediksi_kointegrasi']!;
    final r = await tool.run({
      'candles_a': sampleCandles(10),
      'candles_b': sampleCandles(10),
    }, ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains('butuh >= 30 candle'));
  });

  test('prediksi_tuning e2e: (p,d) terbaik + tabel', () async {
    final tool = prediksiToolsByName()['prediksi_tuning']!;
    final r = await tool.run({
      'candles': sampleCandles(120),
      'maks_p': 2,
      'maks_d': 1,
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);
    final body = jsonDecode(r.content) as Map<String, dynamic>;
    expect(body['tabel'], isA<List>());
    expect((body['tabel'] as List), isNotEmpty);
  });

  test('prediksi_logreg e2e: sinyal valid', () async {
    final tool = prediksiToolsByName()['prediksi_logreg']!;
    final r = await tool.run({'candles': sampleCandles(150)}, ctx());
    expect(r.isError, isFalse, reason: r.content);
    final body = jsonDecode(r.content) as Map<String, dynamic>;
    expect(['beli', 'jual', 'tahan'], contains(body['arah']));
  });

  test('prediksi_tcn e2e: sinyal valid (epoch rendah)', () async {
    final tool = prediksiToolsByName()['prediksi_tcn']!;
    final r = await tool.run({
      'candles': sampleCandles(160),
      'epoch': 2,
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);
    final body = jsonDecode(r.content) as Map<String, dynamic>;
    expect(['beli', 'jual', 'tahan'], contains(body['arah']));
  });

  test('prediksi_ensemble_dinamis e2e: sinyal + bobot', () async {
    final tool = prediksiToolsByName()['prediksi_ensemble_dinamis']!;
    final r = await tool.run({
      'candles': sampleCandles(150),
      'jendela_evaluasi': 4,
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);
    final body = jsonDecode(r.content) as Map<String, dynamic>;
    expect(body['bobot'], isA<Map>());
    expect((body['bobot'] as Map), isNotEmpty);
  });

  test('prediksi_onchain e2e: mvrv + skor konsensus; tanpa input -> error',
      () async {
    final tool = prediksiToolsByName()['prediksi_onchain']!;
    final r = await tool.run({
      'cap_pasar': 3500,
      'cap_realisasi': 1000,
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);
    final body = jsonDecode(r.content) as Map<String, dynamic>;
    expect(body['mvrv'], closeTo(3.5, 1e-9));
    expect(body['skor_konsensus'], isA<num>());

    final kosong = await tool.run(<String, dynamic>{}, ctx());
    expect(kosong.isError, isTrue);
  });

  test('prediksi_fetch_candles: interval invalid ditolak tanpa jaringan',
      () async {
    final tool = prediksiToolsByName()['prediksi_fetch_candles']!;
    final r = await tool.run({'interval': '2w'}, ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains('interval tidak valid'));
  });

  test('prediksi_risiko: <= 14 candle -> pesan error jelas (bukan NaN)',
      () async {
    final tool = prediksiToolsByName()['prediksi_risiko']!;
    final r = await tool.run({
      'candles': sampleCandles(10),
      'modal': 10000000,
    }, ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains('Data kurang: butuh >= 15 candle'));
    expect(r.content.contains('NaN'), isFalse);
  });

  test('input invalid -> ToolResult isError (fail-closed), bukan throw', () async {
    final tool = prediksiToolsByName()['prediksi_teknikal']!;
    final r = await tool.run({'candles': 'bukan-list'}, ctx());
    expect(r.isError, isTrue);
  });

  test('skill prediksi-pasar dimuat SkillRegistry dan merujuk tool yang ada',
      () async {
    final skillFile =
        File('../../skills/prediksi-pasar/SKILL.md');
    if (!await skillFile.exists()) {
      markTestSkipped('skill dir tidak ada di workspace test ini');
      return;
    }
    final registry = SkillRegistry();
    final n = await registry.loadFromDirectory('../../skills');
    expect(n, greaterThan(0));
    final skill = registry.get('prediksi-pasar');
    expect(skill, isNotNull);
    expect(skill!.tools, isNotEmpty);
    final builtinNames = createBuiltinTools().map((t) => t.spec.name).toSet();
    for (final t in skill.tools) {
      expect(builtinNames, contains(t), reason: 'tool $t dirujuk skill');
    }
  });
}
