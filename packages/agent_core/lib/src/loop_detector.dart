import 'models.dart';

/// Detects identical tool calls repeated ≥3 times in a row (ALG-11), plus
/// alternating A-B-A-B patterns that never trigger the consecutive rule.
class LoopDetector {
  bool isLooping(List<ToolCall> recent) {
    if (recent.length < 3) return false;
    final last3 = recent.sublist(recent.length - 3);
    final keys = last3.map((c) => '${c.name}:${c.argsHash}').toSet();
    if (keys.length == 1) return true;
    // A-B-A-B: dua panggilan bergantian berulang dua siklus — pola gagal
    // umum (retry bolak-balik dua tool berbeda dengan argumen sama).
    if (recent.length < 4) return false;
    final last4 = recent.sublist(recent.length - 4);
    final k1 = _key(last4[0]);
    final k2 = _key(last4[1]);
    return k1 == _key(last4[2]) && k2 == _key(last4[3]) && k1 != k2;
  }

  static String _key(ToolCall c) => '${c.name}:${c.argsHash}';
}
