import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const int defaultWebhookMaxBodyBytes = 256 * 1024;
const Duration defaultWebhookBodyTimeout = Duration(seconds: 15);

class WebhookBodyTooLargeException implements Exception {
  const WebhookBodyTooLargeException();

  @override
  String toString() => 'Webhook body exceeds the configured byte limit';
}

class WebhookBodyTimeoutException implements Exception {
  const WebhookBodyTimeoutException();

  @override
  String toString() => 'Webhook body read exceeded the time limit';
}

/// Reads raw bytes under a fixed budget before UTF-8 decoding.
Future<String> readBoundedWebhookBody(
  HttpRequest request, {
  int maxBytes = defaultWebhookMaxBodyBytes,
  Duration timeout = defaultWebhookBodyTimeout,
}) async {
  if (maxBytes <= 0) {
    throw ArgumentError.value(maxBytes, 'maxBytes', 'must be positive');
  }
  if (timeout <= Duration.zero) {
    throw ArgumentError.value(timeout, 'timeout', 'must be positive');
  }

  final builder = BytesBuilder(copy: false);
  final completer = Completer<Uint8List>();
  var totalBytes = 0;
  late final StreamSubscription<List<int>> subscription;

  subscription = request.listen(
    (chunk) {
      if (completer.isCompleted) return;
      if (chunk.length > maxBytes - totalBytes) {
        completer.completeError(const WebhookBodyTooLargeException());
        unawaited(subscription.cancel());
        return;
      }
      totalBytes += chunk.length;
      builder.add(chunk);
    },
    onError: (Object error, StackTrace stackTrace) {
      if (!completer.isCompleted) {
        completer.completeError(error, stackTrace);
      }
    },
    onDone: () {
      if (!completer.isCompleted) {
        completer.complete(builder.takeBytes());
      }
    },
    cancelOnError: true,
  );

  final timer = Timer(timeout, () {
    if (!completer.isCompleted) {
      completer.completeError(const WebhookBodyTimeoutException());
      unawaited(subscription.cancel());
    }
  });

  try {
    final bytes = await completer.future;
    return utf8.decode(bytes);
  } finally {
    timer.cancel();
    await subscription.cancel();
  }
}

/// Tolak kiriman bertanda tangan yang sama dalam jendela [ttl] (dalam memori).
class ReplayGuard {
  ReplayGuard({
    this.ttl = const Duration(minutes: 10),
    this.maxEntries = 10000,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration ttl;
  final int maxEntries;
  final DateTime Function() _clock;
  final _seen = <String, DateTime>{};

  /// false bila [key] sudah pernah diklaim dan belum kedaluwarsa.
  bool claim(String key) {
    final now = _clock();
    _seen.removeWhere((_, at) => now.difference(at) > ttl);
    if (_seen.containsKey(key)) return false;
    while (_seen.length >= maxEntries) {
      _seen.remove(_seen.keys.first);
    }
    _seen[key] = now;
    return true;
  }

  void release(String key) => _seen.remove(key);
}
