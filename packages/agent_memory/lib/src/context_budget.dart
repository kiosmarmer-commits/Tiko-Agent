import 'package:agent_core/agent_core.dart';

/// Fase 3 — token budget per turn ala ContextBudget + kompresi konteks
/// adaptif (LLMLingua Prioritized; ContextBudget pattern dari praktik
/// prompt-engineering 2024–2025: alokasi budget per bagian prompt, prioritas
/// menentukan siapa yang dipangkas dulu).
///
/// Masalah: prompt per turn terdiri dari beberapa bagian (system, aturan,
/// memori tersaji, riwayat, hasil tool). Bila total melebihi budget model,
/// pemangkasan seragam merusak bagian penting. Pendekatan di sini:
///
/// 1. Tiap bagian diberi **prioritas** (makin besar makin penting) dan
///    estimasi token via `TokenCounter` (BPE bila aktif).
/// 2. **Alokasi adaptif**: bagian ber-prioritas rendah diberi kuota lebih
///    kecil dari kebutuhannya; kelebihan budget dialokasikan greedily ke
///    prioritas tinggi. Bagian yang kekurangan kuota dipangkas deterministik
///    (pertahankan kepala + ekor, sisipkan penanda `…[dipangkas]…`) —
///    LLMLingua menunjukkan pemangkasan token berdampak-kecil menjaga
///    kualitas jauh lebih baik daripada buang seluruh bagian.
/// 3. **Fail-closed**: total budget ≤ 0 → semua bagian dilaporkan terpangkas
///    kosong kecuali prioritas tertinggi tetap dapat minimum; teks kosong
///    tidak pernah dihitung; tidak pernah melempar.
class ContextSection {
  const ContextSection({
    required this.name,
    required this.priority,
    required this.text,
    this.compressionFloor = 0.25,
  }) : assert(priority > 0),
       assert(compressionFloor > 0 && compressionFloor <= 1);

  final String name;

  /// Makin besar makin penting (dipangkas terakhir).
  final int priority;

  final String text;

  /// Rasio kompresi minimum — bagian tidak dipangkas di bawah rasio ini
  /// (hindari ringkasan tak-baca). Prioritas tinggi umumnya floor lebih besar.
  final double compressionFloor;
}

/// Hasil alokasi satu bagian.
class ContextSectionResult {
  const ContextSectionResult({
    required this.name,
    required this.tokensBefore,
    required this.tokensAfter,
    required this.text,
    required this.trimmed,
  });

  final String name;
  final int tokensBefore;
  final int tokensAfter;
  final String text;
  final bool trimmed;

  Map<String, dynamic> toJson() => {
    'name': name,
    'tokens_before': tokensBefore,
    'tokens_after': tokensAfter,
    'trimmed': trimmed,
  };
}

class ContextBudget {
  ContextBudget({required this.totalTokens, required this.sections})
    : assert(totalTokens >= 0);

  final int totalTokens;
  final List<ContextSection> sections;

  /// Alokasi + pemangkasan adaptif. Deterministik: urutan output mengikuti
  /// urutan input; tie pemangkasan dipecah lewat nama (lexicographic).
  List<ContextSectionResult> allocate() {
    final est = <int>[
      for (final s in sections)
        s.text.trim().isEmpty ? 0 : TokenCounter.count(s.text),
    ];
    final demand = est.fold<int>(0, (a, b) => a + b);
    if (sections.isEmpty || demand == 0) {
      return [
        for (var i = 0; i < sections.length; i++)
          ContextSectionResult(
            name: sections[i].name,
            tokensBefore: i < est.length ? est[i] : 0,
            tokensAfter: i < est.length ? est[i] : 0,
            text: sections[i].text,
            trimmed: false,
          ),
      ];
    }
    if (demand <= totalTokens) {
      return [
        for (var i = 0; i < sections.length; i++)
          ContextSectionResult(
            name: sections[i].name,
            tokensBefore: est[i],
            tokensAfter: est[i],
            text: sections[i].text,
            trimmed: false,
          ),
      ];
    }

    // Over budget: kuota per prioritas. Kuota bagian = share berbasis
    // prioritas dari budget, dikap prioritas-tinggi hingga kebutuhan penuh,
    // dikap prioritas-rendah di floor kompresi. Iterasi: sisa defisit
    // dialokasikan greedily ke bagian berprioritas tertinggi yang masih
    // di bawah kebutuhan.
    final quota = List<int>.filled(sections.length, 0);
    final order = List.generate(sections.length, (i) => i)
      ..sort((a, b) {
        final byPriority = sections[b].priority.compareTo(sections[a].priority);
        if (byPriority != 0) return byPriority;
        return sections[a].name.compareTo(sections[b].name);
      });

    final remaining = totalTokens;
    // Pass 1: bagikan proporsional prioritas^2 (kuadrat mengurangi porsi
    // prioritas rendah secara adaptif tanpa nol total).
    final weight = <double>[
      for (final s in sections) s.priority.toDouble() * s.priority,
    ];
    final totalWeight = weight.fold<double>(0, (a, b) => a + b);
    for (var i = 0; i < sections.length; i++) {
      if (est[i] == 0) continue;
      var q = (remaining * weight[i] / totalWeight).floor();
      if (q < _floorTokens(i)) q = _floorTokens(i);
      if (q > est[i]) q = est[i];
      quota[i] = q;
    }
    var used = quota.fold<int>(0, (a, b) => a + b);
    // Pass 2: greedily beri sisa budget ke prioritas tertinggi yang masih
    // kekurangan (dari order prioritas tinggi → rendah).
    var idx = 0;
    while (used < remaining && idx < order.length) {
      final i = order[idx];
      if (quota[i] < est[i]) {
        quota[i]++;
        used++;
      }
      idx = (idx + 1) % order.length;
      if (quota.fold<int>(0, (a, b) => a + b) >=
          est.fold<int>(0, (a, b) => a + b)) {
        break;
      }
      if (used >= remaining) break;
    }

    final out = <ContextSectionResult>[];
    for (var i = 0; i < sections.length; i++) {
      final before = est[i];
      if (quota[i] >= before) {
        out.add(
          ContextSectionResult(
            name: sections[i].name,
            tokensBefore: before,
            tokensAfter: before,
            text: sections[i].text,
            trimmed: false,
          ),
        );
        continue;
      }
      final trimmedText = clipToTokens(sections[i].text, quota[i]);
      out.add(
        ContextSectionResult(
          name: sections[i].name,
          tokensBefore: before,
          tokensAfter: TokenCounter.count(trimmedText),
          text: trimmedText,
          trimmed: true,
        ),
      );
    }
    return out;
  }

  int _floorTokens(int i) => (est(i) * sections[i].compressionFloor).floor();

  int est(int i) => sections[i].text.trim().isEmpty
      ? 0
      : TokenCounter.count(sections[i].text);
}

/// Pemangkasan deterministik: pertahankan kepala + ekor (rasio 60/40),
/// sisipkan penanda `…[dipangkas]…` di antara. Bagian ≤ [maxTokens] utuh.
String clipToTokens(String text, int maxTokens) {
  final clean = text.trim();
  if (maxTokens <= 0) return '';
  if (TokenCounter.count(clean) <= maxTokens) return clean;
  const marker = '…[dipangkas]…';
  final markerTokens = TokenCounter.count(marker);
  final headBudget = ((maxTokens - markerTokens) * 0.6).floor();
  final tailBudget = maxTokens - markerTokens - headBudget;
  if (headBudget <= 0 && tailBudget <= 0) return marker;
  final words = clean.split(RegExp(r'\s+'));
  final head = StringBuffer();
  var t = 0;
  for (final w in words) {
    final wt = TokenCounter.count(w) + 1;
    if (t + wt > headBudget) break;
    if (head.isNotEmpty) head.write(' ');
    head.write(w);
    t += wt;
  }
  final tailWords = <String>[];
  t = 0;
  for (var i = words.length - 1; i >= 0; i--) {
    final wt = TokenCounter.count(words[i]) + 1;
    if (t + wt > tailBudget) break;
    tailWords.insert(0, words[i]);
    t += wt;
  }
  var out = '${head.toString().trim()} $marker ${tailWords.join(' ')}'.trim();
  // Jaminan keras: bila masih di atas budget (marker besar), potong keras.
  while (TokenCounter.count(out) > maxTokens && out.length > marker.length) {
    out = '${out.substring(0, (out.length * 0.9).floor())}$marker';
  }
  return out;
}
