import 'package:agent_core/agent_core.dart';
import 'package:agent_security/agent_security.dart';

final RegExp _memoryCredentialPattern = RegExp(
  r'(?:api[_-]?key|passwd|password|secret|token|bearer)\s*[=:]\s*\S+'
  r'|\bsk-[a-zA-Z0-9_\-]{20,}\b',
  caseSensitive: false,
);
final RegExp _memoryPanPattern = RegExp(r'\b\d{13,19}\b');

const Set<String> memoryReviewStates = {'pending', 'active', 'rejected'};

void validateMemoryFactText(String text) {
  if (text.length > 300) {
    throw ArgumentError.value(
      text.length,
      'text',
      'memori maksimal 300 karakter',
    );
  }
  if (_memoryCredentialPattern.hasMatch(text)) {
    throw ArgumentError('memori mengandung kredensial');
  }
  for (final match in _memoryPanPattern.allMatches(text)) {
    if (SecretRedactor.luhnValid(match.group(0)!)) {
      throw ArgumentError('memori mengandung kredensial');
    }
  }
}

Fact factWithReview(
  Fact fact, {
  required String state,
  Provenance? provenance,
}) {
  if (!memoryReviewStates.contains(state)) {
    throw ArgumentError.value(state, 'state', 'status memori tidak dikenal');
  }
  return Fact(
    id: fact.id,
    text: fact.text,
    kind: fact.kind,
    importance: fact.importance,
    sourceSession: fact.sourceSession,
    ownerKey: fact.ownerKey,
    createdAt: fact.createdAt,
    provenance: provenance ?? fact.provenance,
    confidence: fact.confidence,
    ttlDays: fact.ttlDays,
    state: state,
    validFrom: fact.validFrom,
    validUntil: fact.validUntil,
  );
}
