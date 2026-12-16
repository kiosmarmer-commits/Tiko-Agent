/// Optimizer prompt ala **DSPy** (stanfordnlp/dspy, docs/103) — strategi
/// **bootstrap few-shot**: jalankan zero-shot pada set eval, simpan kasus
/// yang lolos sebagai demo few-shot, kompilasi ulang prompt dengan demo
/// terbaik, lalu bandingkan skor baseline vs ter-optimasi.
///
/// Deterministik dan offline: fungsi `call` dan `score` disuntik host
/// (modul tidak pernah memanggil LLM sendiri); selection demo memakai
/// skor stabil dengan tie-break indeks (replayable).
library;

/// Satu kasus eval untuk bootstrap.
class FewShotCase {
  const FewShotCase({required this.input, this.reference});

  final String input;

  /// Jawaban referensi opsional (dipakai scorer bila ada).
  final String? reference;
}

/// Skor satu output (0..1). Return nilai >= [BootstrapFewShot.demoThreshold]
/// menjadikan kasus layak jadi demo.
typedef FewShotScorer = double Function(FewShotCase c, String output);

/// Fungsi pemanggil model (disuntik host; offline di test via stub).
typedef FewShotCall = Future<String> Function(String prompt);

/// Prompt terkompilasi + demo yang dipilih.
class PromptOptimizationResult {
  const PromptOptimizationResult({
    required this.baselineScore,
    required this.optimizedScore,
    required this.demos,
    required this.optimizedPrompt,
  });

  /// Rata-rata skor zero-shot (0..1).
  final double baselineScore;

  /// Rata-rata skor prompt dengan demo few-shot (0..1).
  final double optimizedScore;

  /// Demo few-shot terpilih (input + output yang lolos).
  final List<({FewShotCase input, String output})> demos;

  /// Prompt terkompilasi: instruksi + contoh few-shot.
  final String optimizedPrompt;

  bool get improved => optimizedScore > baselineScore;

  Map<String, dynamic> toJson() => {
        'baseline_score': baselineScore,
        'optimized_score': optimizedScore,
        'improved': improved,
        'demos': [
          for (final d in demos)
            {'input': d.input.input, 'output': d.output},
        ],
      };
}

/// Konfigurasi bootstrap few-shot.
class BootstrapFewShotConfig {
  const BootstrapFewShotConfig({
    this.maxDemos = 3,
    this.demoThreshold = 0.8,
    this.instruction = '',
  });

  /// Batas jumlah demo few-shot dalam prompt terkompilasi.
  final int maxDemos;

  /// Skor minimum output zero-shot agar kasus jadi demo.
  final double demoThreshold;

  /// Instruksi statis di awal prompt terkompilasi (kosong = tanpa header).
  final String instruction;
}

/// Bootstrap few-shot (docs/103). Alur `optimize`:
/// 1. zero-shot tiap kasus → skor; kasus dengan skor >= [demoThreshold]
///    jadi kandidat demo (urut skor desc, tie-break indeks — deterministik).
/// 2. prompt terkompilasi = instruksi + [maxDemos] demo `Input/Output`.
/// 3. jalankan ulang seluruh kasus dengan prompt terkompilasi → skor.
/// Fail-open: tanpa demo kandidat → optimizedPrompt = instruksi kosong dan
/// optimizedScore = baselineScore (improved = false).
class BootstrapFewShot {
  const BootstrapFewShot({this.config = const BootstrapFewShotConfig()});

  final BootstrapFewShotConfig config;

  Future<PromptOptimizationResult> optimize({
    required List<FewShotCase> cases,
    required FewShotCall call,
    required FewShotScorer score,
  }) async {
    if (cases.isEmpty) {
      return const PromptOptimizationResult(
        baselineScore: 0,
        optimizedScore: 0,
        demos: [],
        optimizedPrompt: '',
      );
    }

    double meanScore(List<double> xs) =>
        xs.isEmpty ? 0 : xs.reduce((a, b) => a + b) / xs.length;

    final baselineOutputs = <String>[];
    final baselineScores = <double>[];
    final candidates = <(int, FewShotCase, String, double)>[];
    for (var i = 0; i < cases.length; i++) {
      final output = await call(cases[i].input);
      baselineOutputs.add(output);
      final s = score(cases[i], output).clamp(0.0, 1.0).toDouble();
      baselineScores.add(s);
      if (s >= config.demoThreshold) {
        candidates.add((i, cases[i], output, s));
      }
    }
    final baseline = meanScore(baselineScores);

    candidates.sort((a, b) {
      final byScore = b.$4.compareTo(a.$4);
      if (byScore != 0) return byScore;
      return a.$1.compareTo(b.$1);
    });
    final demos = candidates
        .take(config.maxDemos < 0 ? 0 : config.maxDemos)
        .map((c) => (input: c.$2, output: c.$3))
        .toList();

    final optimizedPrompt = _compile(demos);
    List<double> optimizedScores;
    if (demos.isEmpty) {
      optimizedScores = baselineScores;
    } else {
      optimizedScores = [];
      for (final c in cases) {
        final output = await call(optimizedPrompt.isEmpty
            ? c.input
            : '$optimizedPrompt\n\nInput: ${c.input}');
        optimizedScores
            .add(score(c, output).clamp(0.0, 1.0).toDouble());
      }
    }
    final optimized = meanScore(optimizedScores);

    return PromptOptimizationResult(
      baselineScore: baseline,
      optimizedScore: optimized,
      demos: demos,
      optimizedPrompt: optimizedPrompt,
    );
  }

  /// Kompilasi prompt: instruksi + blok contoh `Input:/Output:`.
  String _compile(List<({FewShotCase input, String output})> demos) {
    if (demos.isEmpty) return config.instruction;
    final buf = StringBuffer();
    if (config.instruction.trim().isNotEmpty) {
      buf.writeln(config.instruction.trim());
      buf.writeln();
    }
    buf.writeln('Contoh:');
    for (final d in demos) {
      buf.writeln('Input: ${d.input.input}');
      buf.writeln('Output: ${d.output}');
      buf.writeln();
    }
    return buf.toString().trimRight();
  }
}
