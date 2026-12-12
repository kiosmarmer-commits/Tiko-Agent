import 'interfaces.dart';
import 'models.dart';

/// GAP-6 (docs/42): adapter benchmark memori LongMemEval-style.
///
/// docs/24 mencatat Tiko belum punya angka benchmark memori publik. Modul
/// ini menjalankan set pertanyaan gaya LongMemEval-V2 (arXiv 2605.12493)
/// terhadap [MemoryStore] + [LlmProvider] mana pun: retrieval -> jawaban
/// terbatas-konteks -> pencocokan jawaban dinormalisasi. Fail-open per soal.
class LongMemEvalQuestion {
  const LongMemEvalQuestion({
    required this.id,
    required this.question,
    required this.answer,
  });

  final String id;
  final String question;
  final String answer;

  factory LongMemEvalQuestion.fromJson(Map<String, dynamic> json) =>
      LongMemEvalQuestion(
        id: json['id']?.toString() ?? '',
        question: json['question']?.toString() ?? '',
        answer: json['answer']?.toString() ?? '',
      );
}

class LongMemEvalResult {
  const LongMemEvalResult({required this.total, required this.correct});

  final int total;
  final int correct;

  double get accuracy => total == 0 ? 0 : correct / total;

  Map<String, dynamic> toJson() => {
        'total': total,
        'correct': correct,
        'accuracy': double.parse(accuracy.toStringAsFixed(4)),
      };
}

/// Jalankan evaluasi. Store owner-scoped dipakai bila tersedia (dengan
/// [ownerKey]); selain itu fallback ke search() biasa.
Future<LongMemEvalResult> runLongMemEval({
  required List<LongMemEvalQuestion> questions,
  required MemoryStore memory,
  required LlmProvider llm,
  String ownerKey = 'longmemeval',
  int topK = 8,
}) async {
  var correct = 0;
  for (final q in questions) {
    try {
      List<MemoryHit> hits = const [];
      try {
        if (memory is OwnerScopedMemoryStore) {
          hits = await (memory as OwnerScopedMemoryStore).searchForOwner(
            q.question,
            ownerKey: ownerKey,
            k: topK,
          );
        } else {
          hits = await memory.search(q.question, k: topK);
        }
      } catch (_) {} // best-effort: retrieval gagal lanjut tanpa konteks
      final context = hits.isEmpty
          ? '(tidak ada konteks)'
          : hits.map((h) => '- ' + h.text).join('\n');
      final prompt = 'Jawab pertanyaan berikut HANYA dari konteks. '
          'Jawab sesingkat mungkin.\n\nKonteks:\n' +
          context +
          '\n\nPertanyaan: ' +
          q.question;
      final answer = await _collect(llm, prompt);
      if (_matches(answer, q.answer)) correct++;
    } catch (_) {} // best-effort: satu soal gagal bukan kegagalan benchmark
  }
  return LongMemEvalResult(total: questions.length, correct: correct);
}

String _normalized(String s) => s
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r'[.!?]'), '');

bool _matches(String got, String expected) {
  final g = _normalized(got);
  final e = _normalized(expected);
  if (g.isEmpty || e.isEmpty) return false;
  return g.contains(e) || e.contains(g);
}

Future<String> _collect(LlmProvider p, String prompt) async {
  final buf = StringBuffer();
  await for (final e in p.chat(
    ChatRequest(
      messages: [ChatMessage(role: 'user', content: prompt)],
      stream: false,
      temperature: 0,
    ),
  )) {
    if (e is LlmTextDelta) buf.write(e.delta);
  }
  return buf.toString().trim();
}
