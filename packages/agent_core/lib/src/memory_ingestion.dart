final RegExp _memoryExplicitPrefix = RegExp(
  r'^(?:tolong\s+)?(?:ingat(?:kan)?|simpan|catat|remember|please\s+remember)\b',
  caseSensitive: false,
);
final RegExp _memoryIdentityOrPreference = RegExp(
  r'\b(?:nama saya|saya (?:lebih )?suka|saya tidak suka|preferensi saya)\b',
  caseSensitive: false,
);
final RegExp _memorySaveVerb = RegExp(
  r'\b(?:ingat(?:kan)?|simpan|catat|remember|save)\b',
  caseSensitive: false,
);
final RegExp _memoryInformationTerm = RegExp(
  r'\b(?:cari|search|find|informasi|information|hasil|result|jawaban|answer)\b',
  caseSensitive: false,
);
final RegExp _memoryPlan = RegExp(
  r'\b(?:akan|sedang)\s+(?:dicari|mencari|menyimpan|disimpan|dicatat)\b'
  r'|\bdicari\s+dan\s+disimpan\b',
  caseSensitive: false,
);
final RegExp _memoryAcknowledgementStart = RegExp(
  r'^(?:baik|oke|ok|siap|dicatat|tersimpan|disimpan)\b',
  caseSensitive: false,
);
final RegExp _memoryAcknowledgementVerb = RegExp(
  r'\b(?:mencatat|menyimpan|mengingat|simpan|catat|ingat|dicatat|disimpan|tersimpan)\b',
  caseSensitive: false,
);

bool _isMemoryAcknowledgement(String text) {
  if (text.length > 120 || text.contains('\n')) return false;
  return _memoryAcknowledgementStart.hasMatch(text) &&
      _memoryAcknowledgementVerb.hasMatch(text);
}

bool isMemoryCommandLike(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return true;
  return _memoryExplicitPrefix.hasMatch(trimmed) ||
      _memoryPlan.hasMatch(trimmed) ||
      _isMemoryAcknowledgement(trimmed);
}

String? explicitMemoryAssertion(String raw) {
  final text = raw.trim();
  if (text.isEmpty || text.length > 300) return null;
  final hasPrefix = _memoryExplicitPrefix.hasMatch(text);
  final hasIdentityOrPreference = _memoryIdentityOrPreference.hasMatch(text);
  if (!hasPrefix && !hasIdentityOrPreference) return null;
  if (hasPrefix &&
      !hasIdentityOrPreference &&
      requestsMemoryResult(text)) {
    return null;
  }
  var assertion = hasPrefix
      ? text
          .replaceFirst(_memoryExplicitPrefix, '')
          .replaceFirst(RegExp(r'^[\s:;-]+'), '')
          .trim()
      : text;
  if (assertion.isEmpty || assertion.length > 300) return null;
  if (isMemoryCommandLike(assertion)) return null;
  assertion = assertion.substring(0, 1).toUpperCase() +
      assertion.substring(1);
  return assertion;
}

bool requestsMemoryResult(String raw) {
  final text = raw.trim();
  if (text.isEmpty || text.length > 300) return false;
  return _memorySaveVerb.hasMatch(text) &&
      _memoryInformationTerm.hasMatch(text);
}

String? memoryCandidateFromAnswer(String answer) {
  var text = answer.trim();
  if (text.isEmpty || isMemoryCommandLike(text)) return null;
  if (text.length > 300) {
    text = '${text.substring(0, 299).trimRight()}…';
  }
  return text;
}
