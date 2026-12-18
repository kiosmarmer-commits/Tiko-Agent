import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  test('retry cap mencegah amplifikasi', () {
    const policy = RetryPolicy(maxRetries: 10);
    expect(policy.retryCap, 5);
    expect(policy.shouldRetry(4), isTrue);
    expect(policy.shouldRetry(5), isFalse);
  });

  test('durasi invalid tidak menghasilkan delay negatif', () {
    const policy = RetryPolicy(
      baseDelay: Duration(milliseconds: -100),
      maxDelay: Duration(milliseconds: -1),
    );
    expect(policy.delayFor(1, randomValue: 1), Duration.zero);
  });

  test('full jitter deterministik dengan random injection', () {
    const policy = RetryPolicy(
      baseDelay: Duration(milliseconds: 100),
      maxDelay: Duration(seconds: 1),
    );
    expect(policy.delayFor(1, randomValue: 0), Duration.zero);
    expect(
      policy.delayFor(1, randomValue: 0.5),
      const Duration(milliseconds: 50),
    );
    expect(
      policy.delayFor(1, randomValue: 1),
      const Duration(milliseconds: 100),
    );
    expect(
      policy.delayFor(3, randomValue: 1),
      const Duration(milliseconds: 400),
    );
    expect(policy.delayFor(20, randomValue: 1), const Duration(seconds: 1));
  });
}
