/// Tool wrapper lanjutan untuk paket `prediksi`: regime, volatilitas,
/// kointegrasi, tuning ARIMA, ML tambahan (LogReg/TCN), ensemble dinamis,
/// metrik on-chain, dan pengambilan data pasar publik (tanpa API key).
library;

import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;
import 'package:prediksi/prediksi.dart';

List<Candle> _parseCandlesLanjutan(dynamic raw) {
  if (raw is! List) {
    throw ArgumentError('candles harus berupa List');
  }
  return [
    for (final item in raw)
      if (item is Map)
        Candle(
          waktu: DateTime.tryParse('${item['waktu'] ?? item['time'] ?? ''}') ??
              DateTime.fromMillisecondsSinceEpoch(
                (item['ts'] as num?)?.toInt() ?? 0,
                isUtc: true,
              ),
          open: (item['open'] as num).toDouble(),
          high: (item['high'] as num).toDouble(),
          low: (item['low'] as num).toDouble(),
          close: (item['close'] as num).toDouble(),
          volume: (item['volume'] as num?)?.toDouble() ?? 0,
        ),
  ];
}

Map<String, dynamic> _sinyalLanjutan(Sinyal s) => {
      'metode': s.metode,
      'arah': s.arah.name,
      'skor': s.skor,
      'catatan': s.catatan,
    };

ToolResult _okLanjutan(String callId, Object body) => ToolResult(
      callId: callId,
      content: body is String ? body : jsonEncode(body),
    );

ToolResult _errLanjutan(String callId, Object e) => ToolResult(
      callId: callId,
      content: e.toString(),
      isError: true,
    );

const _peringatanEdukasi = 'Alat edukasi, bukan saran keuangan.';

/// Tool: deteksi regime pasar (trending/ranging + volatilitas).
class PrediksiRegimeTool implements Tool {
  @override
  ToolSpec get spec => const ToolSpec(
        name: 'prediksi_regime',
        description:
            'Deteksi regime pasar: trending atau ranging, plus kondisi '
            'volatilitas (rendah/sedang/tinggi) memakai HMM Gaussian 2-state '
            'pada return log. Berguna untuk memilih metode yang cocok. '
            'Alat edukasi, bukan saran keuangan.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'candles': {
              'type': 'array',
              'description': 'Daftar candle OHLCV (>= 60 candle)',
            },
          },
          'required': ['candles'],
        },
        risk: 'low',
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    const callId = 'prediksi_regime';
    try {
      final data = _parseCandlesLanjutan(args['candles']);
      final h = const DeteksiRegime().analisis(data);
      return _okLanjutan(callId, {
        'regime': h.regime,
        'volatilitas': h.volatilitas,
        'probabilitas': h.probabilitas,
        'kekuatan_tren': h.kekuatanTren,
        'catatan': h.catatan,
        'peringatan': _peringatanEdukasi,
      });
    } catch (e) {
      return _errLanjutan(callId, 'prediksi_regime gagal: $e');
    }
  }
}

/// Tool: estimasi & ramalan volatilitas (EWMA / GARCH(1,1)).
class PrediksiVolatilitasTool implements Tool {
  @override
  ToolSpec get spec => const ToolSpec(
        name: 'prediksi_volatilitas',
        description:
            'Estimasi volatilitas dari harga: EWMA (RiskMetrics) atau fit '
            'GARCH(1,1) dengan ramalan volatilitas periode berikutnya dan '
            'jangka panjang. Berguna untuk ukuran posisi/stop dinamis. '
            'Alat edukasi, bukan saran keuangan.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'candles': {
              'type': 'array',
              'description': 'Daftar candle OHLCV (>= 30 candle untuk GARCH)',
            },
            'metode': {
              'type': 'string',
              'description': 'ewma (default) | garch',
            },
            'lambda_ewma': {
              'type': 'number',
              'description': 'Lambda EWMA (default 0.94)',
            },
          },
          'required': ['candles'],
        },
        risk: 'low',
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    const callId = 'prediksi_volatilitas';
    try {
      final data = _parseCandlesLanjutan(args['candles']);
      final harga = data.map((c) => c.close).toList();
      final metode =
          ((args['metode'] as String?) ?? 'ewma').toLowerCase().trim();
      if (metode != 'ewma' && metode != 'garch') {
        return _errLanjutan(callId,
            "metode harus 'ewma' atau 'garch' (diterima '$metode').");
      }
      if (harga.length < 10) {
        return _errLanjutan(callId,
            'Data kurang: butuh >= 10 candle (diterima ${harga.length}).');
      }

      if (metode == 'garch') {
        final g = Volatilitas.garch11(harga);
        if (!g.valid) {
          return _errLanjutan(
              callId, 'GARCH butuh >= 30 candle (diterima ${harga.length}).');
        }
        return _okLanjutan(callId, {
          'metode': 'GARCH(1,1)',
          'omega': g.omega,
          'alpha': g.alpha,
          'beta': g.beta,
          'vol_terakhir': g.volTerakhir,
          'ramalan_berikut': g.ramalanBerikut,
          'vol_jangka_panjang': g.volJangkaPanjang,
          'peringatan': _peringatanEdukasi,
        });
      }

      final lambda = (args['lambda_ewma'] as num?)?.toDouble() ?? 0.94;
      if (lambda <= 0 || lambda >= 1) {
        return _errLanjutan(callId, 'lambda_ewma harus di antara 0 dan 1.');
      }
      final e = Volatilitas.ewma(harga, lambda: lambda);
      return _okLanjutan(callId, {
        'metode': 'EWMA(lambda=${lambda.toStringAsFixed(2)})',
        'vol_terakhir': e.sigma.last,
        'ramalan_berikut': e.ramalanBerikut,
        'sigma': e.sigma,
        'peringatan': _peringatanEdukasi,
      });
    } catch (e) {
      return _errLanjutan(callId, 'prediksi_volatilitas gagal: $e');
    }
  }
}

/// Tool: kointegrasi dua deret harga (Engle-Granger).
class PrediksiKointegrasiTool implements Tool {
  @override
  ToolSpec get spec => const ToolSpec(
        name: 'prediksi_kointegrasi',
        description:
            'Uji kointegrasi dua deret harga (Engle-Granger): rasio lindung '
            'nilai, statistik ADF, dan setengah hidup mean-reversion. Untuk '
            'strategi pairs/spread. Kedua deret harus >= 30 titik. '
            'Alat edukasi, bukan saran keuangan.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'candles_a': {
              'type': 'array',
              'description': 'Candle aset A',
            },
            'candles_b': {
              'type': 'array',
              'description': 'Candle aset B',
            },
          },
          'required': ['candles_a', 'candles_b'],
        },
        risk: 'low',
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    const callId = 'prediksi_kointegrasi';
    try {
      final a = _parseCandlesLanjutan(args['candles_a']);
      final b = _parseCandlesLanjutan(args['candles_b']);
      final h = Kointegrasi.analisis(
        a.map((c) => c.close).toList(),
        b.map((c) => c.close).toList(),
      );
      if (h.hedgeRasio.isNaN) {
        return _errLanjutan(
            callId, 'Data kurang: butuh >= 30 candle per aset.');
      }
      return _okLanjutan(callId, {
        'hedge_rasio': h.hedgeRasio,
        'konstanta': h.konstanta,
        'adf_t': h.adfT,
        'nilai_kritis_5': h.nilaiKritis5,
        'terkointegrasi_5pct': h.terkointegrasi,
        'setengah_hidup': h.setengahHidup,
        'korelasi': h.korelasi,
        'peringatan': _peringatanEdukasi,
      });
    } catch (e) {
      return _errLanjutan(callId, 'prediksi_kointegrasi gagal: $e');
    }
  }
}

/// Tool: pemilihan hyperparameter ARIMA dengan walk-forward.
class PrediksiTuningTool implements Tool {
  @override
  ToolSpec get spec => const ToolSpec(
        name: 'prediksi_tuning',
        description:
            'Cari (p,d) terbaik untuk ARIMA(p,d,0) lewat walk-forward MAE '
            'pada candle historis. Menghilangkan tebakan manual parameter. '
            'Alat edukasi, bukan saran keuangan.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'candles': {'type': 'array'},
            'maks_p': {'type': 'integer', 'description': 'default 3'},
            'maks_d': {'type': 'integer', 'description': 'default 2'},
            'horizon': {'type': 'integer', 'description': 'default 5'},
          },
          'required': ['candles'],
        },
        risk: 'low',
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    const callId = 'prediksi_tuning';
    try {
      final data = _parseCandlesLanjutan(args['candles']);
      final hasil = TuningArima.cari(
        data,
        maksP: ((args['maks_p'] as num?)?.toInt() ?? 3).clamp(0, 6),
        maksD: ((args['maks_d'] as num?)?.toInt() ?? 2).clamp(0, 3),
        horizon: (args['horizon'] as num?)?.toInt() ?? 5,
      );
      if (hasil.tabel.isEmpty) {
        return _errLanjutan(callId,
            'Data kurang untuk tuning (butuh >= ~35 candle + titik uji).');
      }
      return _okLanjutan(callId, {
        'p_terbaik': hasil.pTerbaik,
        'd_terbaik': hasil.dTerbaik,
        'mae_terbaik': hasil.maeTerbaik,
        'tabel': [
          for (final (p, d, mae) in hasil.tabel) {'p': p, 'd': d, 'mae': mae},
        ],
        'peringatan': _peringatanEdukasi,
      });
    } catch (e) {
      return _errLanjutan(callId, 'prediksi_tuning gagal: $e');
    }
  }
}

/// Tool: regresi logistik (L2) untuk arah harga.
class PrediksiLogRegTool implements Tool {
  @override
  ToolSpec get spec => const ToolSpec(
        name: 'prediksi_logreg',
        description:
            'Prediksi arah harga dengan regresi logistik ter-regularisasi '
            '(L2) pada fitur pasar. Cepat, sederhana, dan koefisiennya '
            'dapat dijelaskan. Alat edukasi, bukan saran keuangan.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'candles': {'type': 'array'},
            'horizon': {
              'type': 'integer',
              'description': 'Periode ke depan (default 5)',
            },
            'lambda': {
              'type': 'number',
              'description': 'Kekuatan regularisasi L2 (default 0.01)',
            },
          },
          'required': ['candles'],
        },
        risk: 'low',
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    const callId = 'prediksi_logreg';
    try {
      final data = _parseCandlesLanjutan(args['candles']);
      final s = MetodeML.logreg(
        lambda: (args['lambda'] as num?)?.toDouble() ?? 0.01,
        horizon: (args['horizon'] as num?)?.toInt() ?? 5,
      ).analisis(data);
      return _okLanjutan(callId, {
        ..._sinyalLanjutan(s),
        'peringatan': _peringatanEdukasi,
      });
    } catch (e) {
      return _errLanjutan(callId, 'prediksi_logreg gagal: $e');
    }
  }
}

/// Tool: TCN mini untuk arah harga.
class PrediksiTcnTool implements Tool {
  @override
  ToolSpec get spec => const ToolSpec(
        name: 'prediksi_tcn',
        description:
            'Prediksi arah harga dengan TCN (konvolusi kausal berdilasi) '
            'mini pada urutan fitur pasar. Lebih cepat daripada LSTM kecil '
            'di ukuran ini. Alat edukasi, bukan saran keuangan.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'candles': {'type': 'array'},
            'horizon': {
              'type': 'integer',
              'description': 'Periode ke depan (default 5)',
            },
            'epoch': {
              'type': 'integer',
              'description': 'Jumlah epoch (default 15, maks 60)',
            },
          },
          'required': ['candles'],
        },
        risk: 'low',
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    const callId = 'prediksi_tcn';
    try {
      final data = _parseCandlesLanjutan(args['candles']);
      final s = MetodeTCN(
        horizon: (args['horizon'] as num?)?.toInt() ?? 5,
        epoch: ((args['epoch'] as num?)?.toInt() ?? 15).clamp(1, 60),
      ).analisis(data);
      return _okLanjutan(callId, {
        ..._sinyalLanjutan(s),
        'peringatan': _peringatanEdukasi,
      });
    } catch (e) {
      return _errLanjutan(callId, 'prediksi_tcn gagal: $e');
    }
  }
}

/// Tool: ensemble dengan bobot dinamis berbasis akurasi historis.
class PrediksiEnsembleDinamisTool implements Tool {
  static const _namaAnggota = ['teknikal', 'regresi', 'arima', 'logreg'];

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'prediksi_ensemble_dinamis',
        description:
            'Ensemble multi-metode dengan bobot dinamis: tiap metode '
            'dievaluasi walk-forward pada jendela historis, lalu dibobot '
            'menurut akurasi arahnya. Lebih adaptif daripada ensemble '
            'berbobot tetap. Alat edukasi, bukan saran keuangan.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'candles': {'type': 'array'},
            'horizon': {
              'type': 'integer',
              'description': 'Periode ke depan (default 5)',
            },
            'jendela_evaluasi': {
              'type': 'integer',
              'description': 'Jumlah titik evaluasi (default 12)',
            },
          },
          'required': ['candles'],
        },
        risk: 'low',
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    const callId = 'prediksi_ensemble_dinamis';
    try {
      final data = _parseCandlesLanjutan(args['candles']);
      final horizon = (args['horizon'] as num?)?.toInt() ?? 5;
      final ens = EnsembleDinamis(
        [
          const AnalisisTeknikal(),
          const RegresiTren(),
          Arima(p: 2, d: 1, horizon: horizon),
          MetodeML.logreg(horizon: horizon),
        ],
        horizon: horizon,
        jendelaEvaluasi:
            ((args['jendela_evaluasi'] as num?)?.toInt() ?? 12).clamp(3, 40),
      );
      final s = ens.analisis(data);
      final bobot = ens.bobotTerakhir;
      return _okLanjutan(callId, {
        ..._sinyalLanjutan(s),
        'bobot': {
          for (var i = 0; i < _namaAnggota.length && i < bobot.length; i++)
            _namaAnggota[i]: bobot[i],
        },
        'peringatan': _peringatanEdukasi,
      });
    } catch (e) {
      return _errLanjutan(callId, 'prediksi_ensemble_dinamis gagal: $e');
    }
  }
}

/// Tool: metrik on-chain crypto (MVRV, SOPR, NVT, Puell) dari input eksplisit.
class PrediksiOnChainTool implements Tool {
  @override
  ToolSpec get spec => const ToolSpec(
        name: 'prediksi_onchain',
        description:
            'Hitung metrik on-chain crypto dari data yang diberikan (tidak '
            'mengambil data jaringan): MVRV, SOPR, NVT, Puell Multiple, dan '
            'skor konsensus kontrarian -1..1. Alat edukasi, bukan saran '
            'keuangan.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'cap_pasar': {
              'type': 'number',
              'description': 'Market cap saat ini',
            },
            'cap_realisasi': {
              'type': 'number',
              'description': 'Realized cap (untuk MVRV)',
            },
            'nilai_transaksi_harian': {
              'type': 'number',
              'description': 'Nilai transaksi on-chain harian (untuk NVT)',
            },
            'emisi_harian': {
              'type': 'array',
              'description':
                  'Deret nilai emisi penambang harian (untuk Puell, >= 30)',
            },
            'sopr_keluar': {
              'type': 'array',
              'description': 'Harga jual tiap output yang dipakai (SOPR)',
            },
            'sopr_masuk': {
              'type': 'array',
              'description': 'Harga saat output terakhir berpindah (SOPR)',
            },
          },
          'required': [],
        },
        risk: 'low',
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    const callId = 'prediksi_onchain';
    try {
      final hasil = <String, dynamic>{};

      final capPasar = (args['cap_pasar'] as num?)?.toDouble();
      final capRealisasi = (args['cap_realisasi'] as num?)?.toDouble();
      if (capPasar != null && capRealisasi != null) {
        final m = MetrikOnChain.mvrv(capPasar, capRealisasi);
        hasil['mvrv'] = m.mvrv;
        hasil['mvrv_keterangan'] = m.keterangan;
      }

      final keluar = (args['sopr_keluar'] as List?)?.cast<num>() ?? const [];
      final masuk = (args['sopr_masuk'] as List?)?.cast<num>() ?? const [];
      if (keluar.isNotEmpty && keluar.length == masuk.length) {
        final s = MetrikOnChain.sopr([
          for (var i = 0; i < keluar.length; i++)
            (
              hargaKeluar: keluar[i].toDouble(),
              hargaMasuk: masuk[i].toDouble(),
            ),
        ]);
        hasil['sopr'] = s.sopr;
        hasil['sopr_keterangan'] = s.keterangan;
      }

      final nvtNilai = (args['nilai_transaksi_harian'] as num?)?.toDouble();
      if (capPasar != null && nvtNilai != null) {
        final n = MetrikOnChain.nvt(capPasar, nvtNilai);
        hasil['nvt'] = n.nvt;
        hasil['nvt_keterangan'] = n.keterangan;
      }

      final emisi = (args['emisi_harian'] as List?)?.cast<num>() ?? const [];
      if (emisi.isNotEmpty) {
        final p = MetrikOnChain.puell([for (final e in emisi) e.toDouble()]);
        hasil['puell'] = p.puell;
        hasil['puell_keterangan'] = p.keterangan;
      }

      if (hasil.isEmpty) {
        return _errLanjutan(callId,
            'Tidak ada metrik yang bisa dihitung: berikan minimal satu pasang '
            'input (cap_pasar+cap_realisasi, sopr_keluar+sopr_masuk, '
            'cap_pasar+nilai_transaksi_harian, atau emisi_harian).');
      }

      final skor = MetrikOnChain.skorKonsensus(
        mvrv: hasil['mvrv'] as double?,
        sopr: hasil['sopr'] as double?,
        nvt: hasil['nvt'] as double?,
        puell: hasil['puell'] as double?,
      );
      if (!skor.isNaN) {
        hasil['skor_konsensus'] = skor;
        hasil['interpretasi'] = skor > 0.25
            ? 'metrik condong murah/tertekan (kontrarian bullish)'
            : (skor < -0.25
                ? 'metrik condong mahal/panas (kontrarian bearish)'
                : 'netral');
      }
      hasil['peringatan'] = _peringatanEdukasi;
      return _okLanjutan(callId, hasil);
    } catch (e) {
      return _errLanjutan(callId, 'prediksi_onchain gagal: $e');
    }
  }
}

/// Tool: ambil candle dari API publik (Binance, tanpa API key).
class PrediksiFetchCandlesTool implements Tool {
  @override
  ToolSpec get spec => const ToolSpec(
        name: 'prediksi_fetch_candles',
        description:
            'Ambil candle OHLCV terbaru dari API publik Binance (tanpa API '
            'key) agar tool prediksi lain bisa dipakai tanpa data manual. '
            'simbol contoh: BTCUSDT, ETHUSDT; interval: 1d, 4h, 1h, 15m. '
            'Alat edukasi, bukan saran keuangan.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'simbol': {
              'type': 'string',
              'description': 'Pasangan simbol (default BTCUSDT)',
            },
            'interval': {
              'type': 'string',
              'description': 'Interval candle (default 1d)',
            },
            'limit': {
              'type': 'integer',
              'description': 'Jumlah candle (default 200, maks 1000)',
            },
          },
          'required': [],
        },
        risk: 'low',
        parallelSafe: true,
      );

  static const _intervalValid = {
    '1m', '3m', '5m', '15m', '30m', '1h', '2h', '4h',
    '6h', '8h', '12h', '1d', '3d', '1w', '1M',
  };

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    const callId = 'prediksi_fetch_candles';
    final simbol =
        ((args['simbol'] as String?) ?? 'BTCUSDT').toUpperCase().trim();
    final interval =
        ((args['interval'] as String?) ?? '1d').toLowerCase().trim();
    final limit = ((args['limit'] as num?)?.toInt() ?? 200).clamp(2, 1000);

    if (!_intervalValid.contains(interval)) {
      return _errLanjutan(callId,
          "interval tidak valid: '$interval'. Pilihan: ${_intervalValid.join(', ')}");
    }

    try {
      final uri = Uri.parse('https://api.binance.com/api/v3/klines').replace(
        queryParameters: {
          'symbol': simbol,
          'interval': interval,
          'limit': '$limit',
        },
      );
      final resp = await http
          .get(uri, headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200) {
        return _errLanjutan(
            callId,
            'Binance merespons ${resp.statusCode}: '
            '${resp.body.length > 200 ? resp.body.substring(0, 200) : resp.body}');
      }
      final rows = jsonDecode(resp.body) as List;
      final candles = [
        for (final r in rows)
          {
            'waktu': DateTime.fromMillisecondsSinceEpoch(
              (r[0] as num).toInt(),
              isUtc: true,
            ).toIso8601String(),
            'open': double.parse(r[1] as String),
            'high': double.parse(r[2] as String),
            'low': double.parse(r[3] as String),
            'close': double.parse(r[4] as String),
            'volume': double.parse(r[5] as String),
          },
      ];
      return _okLanjutan(callId, {
        'simbol': simbol,
        'interval': interval,
        'jumlah': candles.length,
        'candles': candles,
        'peringatan': 'Data pasar publik; alat edukasi, bukan saran keuangan.',
      });
    } catch (e) {
      return _errLanjutan(callId, 'prediksi_fetch_candles gagal: $e');
    }
  }
}

/// Tool: indeks Fear & Greed crypto dari API publik alternative.me.
class PrediksiFearGreedTool implements Tool {
  @override
  ToolSpec get spec => const ToolSpec(
        name: 'prediksi_fear_greed',
        description:
            'Ambil indeks Fear & Greed crypto terkini dari API publik '
            'alternative.me (tanpa API key) dan baca secara kontrarian: '
            'takut = peluang, serakah = hati-hati. Alat edukasi, bukan saran '
            'keuangan.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'kontrarian': {
              'type': 'boolean',
              'description': 'Baca kontrarian (default true)',
            },
          },
          'required': [],
        },
        risk: 'low',
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    const callId = 'prediksi_fear_greed';
    try {
      final resp = await http
          .get(
            Uri.parse('https://api.alternative.me/fng/?limit=1'),
            headers: {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200) {
        return _errLanjutan(callId,
            'alternative.me merespons ${resp.statusCode}');
      }
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      final data = (body['data'] as List?)?.cast<Map>();
      final pertama = data == null || data.isEmpty ? null : data.first;
      final nilaiStr = pertama?['value'];
      if (nilaiStr == null) {
        return _errLanjutan(callId, 'Format respons tidak dikenal.');
      }
      final nilai = double.tryParse('$nilaiStr');
      if (nilai == null) {
        return _errLanjutan(callId, 'Nilai indeks tidak valid: $nilaiStr');
      }
      final klasifikasi = '${pertama?['value_classification'] ?? ''}';
      final sinyal = const FearGreed()
          .sinyal(nilai, kontrarian: args['kontrarian'] as bool? ?? true);
      return _okLanjutan(callId, {
        'indeks': nilai,
        'klasifikasi': klasifikasi,
        'sinyal': _sinyalLanjutan(sinyal),
        'peringatan': _peringatanEdukasi,
      });
    } catch (e) {
      return _errLanjutan(callId, 'prediksi_fear_greed gagal: $e');
    }
  }
}
