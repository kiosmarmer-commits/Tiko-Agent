import 'interfaces.dart';
import 'models.dart';

/// GAP-2 (docs/42): router cascade sadar-biaya (arXiv 2410.10347,
/// 2603.04445, 2606.27457). Model murah menjawab dulu; verifier murah
/// menilai; eskalasi ke model besar hanya bila verifier menilai gagal.
/// Berbeda dari [Router] (reliability-oriented: health/breaker/failover),
/// modul ini murni ekonomi biaya-kualitas dan berdiri sendiri.
class CascadeOutcome {
  const CascadeOutcome({
    required this.answer,
    required this.escalated,
    required this.attempts,
    this.verifierVerdict,
    this.providerChain = const [],
  });

  final String answer;
  final bool escalated;
  final int attempts;

  /// yes | no | unknown | null (tanpa verifier).
  final String? verifierVerdict;
  final List<String> providerChain;

  Map<String, dynamic> toJson() => {
        'answer': answer,
        'escalated': escalated,
        'attempts': attempts,
        if (verifierVerdict != null) 'verifier_verdict': verifierVerdict,
        'provider_chain': providerChain,
      };
}

class CascadeRouter {
  CascadeRouter({required this.cheap, this.verifier, this.expensive});

  final LlmProvider cheap;
  final LlmProvider? verifier;
  final LlmProvider? expensive;

  Future<CascadeOutcome> answer(
    List<ChatMessage> messages, {
    double temperature = 0.2,
  }) async {
    final chain = <String>[cheap.id];
    final cheapAnswer = await _collect(cheap, messages, temperature);
    final v = verifier;
    if (v == null) {
      return CascadeOutcome(
        answer: cheapAnswer,
        escalated: false,
        attempts: 1,
        providerChain: chain,
      );
    }
    final verdict = await _verify(v, messages, cheapAnswer);
    chain.add(v.id);
    if (verdict != 'no') {
      return CascadeOutcome(
        answer: cheapAnswer,
        escalated: false,
        attempts: 1,
        verifierVerdict: verdict,
        providerChain: chain,
      );
    }
    final esc = expensive;
    if (esc == null) {
      // Fail-open: tanpa tier mahal, jawaban murah tetap dikembalikan.
      // Cascade tidak pernah menggagalkan jawaban, hanya menghemat.
      return CascadeOutcome(
        answer: cheapAnswer,
        escalated: false,
        attempts: 1,
        verifierVerdict: verdict,
        providerChain: chain,
      );
    }
    chain.add(esc.id);
    final escalatedAnswer = await _collect(esc, messages, temperature);
    return CascadeOutcome(
      answer: escalatedAnswer,
      escalated: true,
      attempts: 2,
      verifierVerdict: verdict,
      providerChain: chain,
    );
  }

  Future<String> _collect(
    LlmProvider p,
    List<ChatMessage> messages,
    double temperature,
  ) async {
    final buf = StringBuffer();
    await for (final e in p.chat(
      ChatRequest(messages: messages, stream: false, temperature: temperature),
    )) {
      if (e is LlmTextDelta) buf.write(e.delta);
    }
    return buf.toString().trim();
  }

  Future<String> _verify(
    LlmProvider v,
    List<ChatMessage> messages,
    String candidate,
  ) async {
    final prompt = [
      ...messages,
      ChatMessage(
        role: 'user',
        content: 'Tinjau jawaban kandidat di bawah TERHADAP permintaan '
            'terakhir. Balas SATU kata saja: "yes" bila jawaban benar dan '
            'lengkap, "no" bila salah atau tidak lengkap.\n\nKandidat:\n' +
            candidate,
      ),
    ];
    final out = await _collect(v, prompt, 0.0);
    final lower = out.toLowerCase();
    if (lower.contains('no')) return 'no';
    if (lower.contains('yes')) return 'yes';
    return 'unknown';
  }
}
