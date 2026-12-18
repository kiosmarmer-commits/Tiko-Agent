import 'dart:math' as math;

class RetryPolicy {
  const RetryPolicy({
    this.maxRetries = 2,
    this.baseDelay = const Duration(milliseconds: 200),
    this.maxDelay = const Duration(seconds: 30),
  });

  final int maxRetries;
  final Duration baseDelay;
  final Duration maxDelay;

  int get retryCap => maxRetries.clamp(0, 5);

  bool shouldRetry(int retriesUsed) =>
      retriesUsed >= 0 && retriesUsed < retryCap;

  Duration delayFor(int retryNumber, {double? randomValue}) {
    if (retryNumber <= 0) return Duration.zero;
    final exponent = (retryNumber - 1).clamp(0, 10);
    final base = baseDelay.inMilliseconds < 0
        ? 0
        : baseDelay.inMilliseconds;
    final maximum = maxDelay.inMilliseconds < 0
        ? 0
        : maxDelay.inMilliseconds;
    final exponential = base * (1 << exponent);
    final cap = exponential < maximum ? exponential : maximum;
    final random = (randomValue ?? math.Random().nextDouble()).clamp(0.0, 1.0);
    return Duration(milliseconds: (cap * random).round());
  }
}
