import 'models.dart';

/// GAP-5 (docs/42): cap token per-subagent + kompaksi hasil.
///
/// Multi-agent tanpa disiplin konteks bisa membakar token belasan kali
/// lipat dibanding single-agent. Modul ini memberi orkestrator (wiring:
/// [TeamOrchestrator.subagentBudget]) (1) cap kumulatif token per agent id
/// (host melaporkan usage via [addUsage]), dan (2) kompaksi hasil jujur
/// sebelum ditulis ke blackboard / dikonsumsi node hilir.
class SubagentTokenBudget {
  SubagentTokenBudget({this.maxTokensPerAgent = 0, this.maxResultChars = 0});

  /// Cap kumulatif token per agent id. 0 = tanpa cap (default off).
  final int maxTokensPerAgent;

  /// Batas karakter hasil per node sebelum dikompaksi. 0 = apa adanya.
  final int maxResultChars;

  final Map<String, int> _tokensByAgent = {};

  int tokensUsed(String agentId) => _tokensByAgent[agentId] ?? 0;

  /// False bila [agentId] sudah melampaui cap (cap 0 -> selalu true).
  bool allowsMore(String agentId) {
    if (maxTokensPerAgent <= 0) return true;
    return tokensUsed(agentId) < maxTokensPerAgent;
  }

  void addUsage(String agentId, TokenUsage usage) {
    final t =
        usage.total > 0 ? usage.total : usage.prompt + usage.completion;
    _tokensByAgent[agentId] = tokensUsed(agentId) + t;
  }

  /// Kompaksi jujur ala Blackboard: kepala 60% + ekor 20% dari batas,
  /// dengan marker eksplisit jumlah karakter yang dihilangkan. Tidak
  /// pernah mengklaim teks lengkap.
  String compactResult(String result) {
    if (maxResultChars <= 0 || result.length <= maxResultChars) return result;
    final headLen = (maxResultChars * 0.6).floor();
    final tailLen = (maxResultChars * 0.2).floor();
    final omitted = result.length - headLen - tailLen;
    return result.substring(0, headLen) +
        '\n...[hasil dipotong ' +
        omitted.toString() +
        ' karakter dari total ' +
        result.length.toString() +
        ' oleh SubagentTokenBudget]...\n' +
        result.substring(result.length - tailLen);
  }

  Map<String, dynamic> snapshot() => {
        'max_tokens_per_agent': maxTokensPerAgent,
        'max_result_chars': maxResultChars,
        'tokens_by_agent': Map<String, int>.of(_tokensByAgent),
      };
}
