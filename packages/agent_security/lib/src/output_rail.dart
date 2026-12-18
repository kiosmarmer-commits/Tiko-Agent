import 'prompt_guard.dart';
import 'redactor.dart';

class OutputRailResult {
  const OutputRailResult({
    required this.text,
    required this.verdict,
    required this.blocked,
  });

  final String text;
  final GuardVerdict verdict;
  final bool blocked;

  Map<String, dynamic> toJson() => {
    'action': blocked ? 'block' : verdict.action.name,
    'severity': verdict.severity.name,
    'findings': verdict.findings.map((f) => f.toJson()).toList(),
  };
}

class OutputRail {
  OutputRail({PromptGuard? guard, SecretRedactor? redactor})
    : _guard = guard ?? const PromptGuard(),
      _redactor = redactor ?? SecretRedactor();

  final PromptGuard _guard;
  final SecretRedactor _redactor;

  OutputRailResult apply(String input) {
    final verdict = _guard.inspectOutput(input);
    if (verdict.blocked) {
      return OutputRailResult(
        text:
            'Jawaban diblokir oleh output rail karena berpotensi membocorkan '
            'rahasia atau informasi sensitif. Ubah jawaban tanpa menyertakan '
            'nilai sensitif.',
        verdict: verdict,
        blocked: true,
      );
    }
    final redacted = _redactor.redact(input);
    final text = verdict.sanitizedText == null
        ? redacted
        : _redactor.redact(verdict.sanitizedText!);
    return OutputRailResult(text: text, verdict: verdict, blocked: false);
  }
}
