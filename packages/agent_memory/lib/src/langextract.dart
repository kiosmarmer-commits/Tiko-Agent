/// Ekstraksi entitas ter-grounding ala **langextract** (google/langextract,
/// docs/103): setiap entitas membawa **span + char-offset + kalimat sumber**
/// sehingga hasil ekstraksi selalu bisa diverifikasi balik ke teks asli —
/// bukan sekadar daftar string tanpa jejak.
///
/// Ekstraksi deterministik tanpa LLM (konvensi repo, konsisten dengan
/// `EntityGraphMemory.extractEntities`): rangkaian token berkapital + nama
/// berkutip. Grounding: offset karakter presisi + id kalimat.
///
/// Wiring: `EntityGraphMemory.ingestText` (docs/103) memakai modul ini untuk
/// memecah teks jadi fakta per kalimat ber-entitas lalu mengindeksnya ke
/// graf — host tinggal memanggil satu metode.
library;

/// Satu ekstraksi ter-grounding.
class GroundedEntity {
  const GroundedEntity({
    required this.text,
    required this.start,
    required this.end,
    required this.sentenceId,
    required this.sentence,
  });

  /// Teks entitas apa adanya dari sumber (bukan hasil normalisasi).
  final String text;

  /// Offset karakter [start, end) di teks sumber penuh.
  final int start;
  final int end;

  /// Id kalimat sumber (indeks 0-based pada teks).
  final int sentenceId;

  /// Kalimat sumber penuh (konteks verifikasi).
  final String sentence;

  Map<String, dynamic> toJson() => {
        'text': text,
        'start': start,
        'end': end,
        'sentence_id': sentenceId,
        'sentence': sentence,
      };
}

/// Kalimat + offset awalnya di teks sumber.
class GroundedSentence {
  const GroundedSentence({required this.id, required this.text, required this.start});

  final int id;
  final String text;
  final int start;
}

/// Pecah teks jadi kalimat dengan offset awal (batas `.!?;` + baris baru).
List<GroundedSentence> groundedSentences(String text) {
  final out = <GroundedSentence>[];
  final buffer = StringBuffer();
  var start = 0;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    buffer.write(ch);
    final isBreak = ch == '.' || ch == '!' || ch == '?' || ch == ';' ||
        ch == '\n';
    if (isBreak) {
      final raw = buffer.toString();
      final s = raw.trim();
      if (s.isNotEmpty) {
        // Offset menunjuk awal teks yang di-trim (bukan spasi pemisah).
        final lead = raw.length - raw.trimLeft().length;
        out.add(GroundedSentence(
          id: out.length,
          text: s,
          start: start + lead,
        ));
      }
      buffer.clear();
      start = i + 1;
    }
  }
  final tail = buffer.toString();
  final tailTrimmed = tail.trim();
  if (tailTrimmed.isNotEmpty) {
    final lead = tail.length - tail.trimLeft().length;
    out.add(GroundedSentence(
      id: out.length,
      text: tailTrimmed,
      start: start + lead,
    ));
  }
  return out;
}

/// Ekstraksi entitas ter-grounding dari [text]. Entitas: rangkaian token
/// berkapital (kapital di huruf pertama, panjang >= 2) + nama berkutip,
/// konsisten dengan aturan `EntityGraphMemory.extractEntities`; offset
/// relatif terhadap teks sumber penuh.
List<GroundedEntity> extractGroundedEntities(String text) {
  final out = <GroundedEntity>[];
  final capitalized = RegExp(r'\b[A-Z][A-Za-z0-9]*(?:[ \u00a0]+[A-Z][A-Za-z0-9]*)*\b');
  final quoted = RegExp('\"([^\"]{2,80})\"|\'([^\']{2,80})\'');
  for (final s in groundedSentences(text)) {
    for (final m in capitalized.allMatches(s.text)) {
      final entity = m.group(0)!;
      if (entity.length < 2) continue;
      out.add(GroundedEntity(
        text: entity,
        start: s.start + m.start,
        end: s.start + m.end,
        sentenceId: s.id,
        sentence: s.text,
      ));
    }
    for (final m in quoted.allMatches(s.text)) {
      final entity = (m.group(1) ?? m.group(2) ?? '').trim();
      if (entity.length < 2) continue;
      final quoteStart = s.text.indexOf(entity, m.start);
      out.add(GroundedEntity(
        text: entity,
        start: s.start + (quoteStart < 0 ? m.start + 1 : quoteStart),
        end: s.start + (quoteStart < 0 ? m.start + 1 : quoteStart) + entity.length,
        sentenceId: s.id,
        sentence: s.text,
      ));
    }
  }
  return out;
}

