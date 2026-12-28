import 'package:agent_gateway/src/webhook_body.dart';
import 'package:test/test.dart';

void main() {
  test('kiriman ulang ditolak sampai kedaluwarsa', () {
    var now = DateTime(2026);
    final guard = ReplayGuard(clock: () => now);
    expect(guard.claim('a'), isTrue);
    expect(guard.claim('a'), isFalse);
    guard.release('a');
    expect(guard.claim('a'), isTrue);
    now = now.add(const Duration(minutes: 11));
    expect(guard.claim('a'), isTrue);
  });
}
