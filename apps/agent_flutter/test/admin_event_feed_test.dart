import 'dart:async';

import 'package:agent_flutter/data/admin_event_feed.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('GUI-P2-06: burst event dikoaleskan menjadi satu refresh', () {
    fakeAsync((async) {
      var refreshes = 0;
      final controller =
          StreamController<Map<String, dynamic>>.broadcast();
      final feed = AdminEventFeed(
        events: () => controller.stream,
        onRefresh: () async => refreshes++,
      )..start();

      for (var i = 0; i < 5; i++) {
        controller.add({'type': 'job.started', 'id': 'jb_$i'});
        async.elapse(const Duration(milliseconds: 200));
      }
      expect(feed.received, 5);
      expect(feed.pendingRefresh, isTrue);
      expect(refreshes, 0);

      async.elapse(const Duration(seconds: 1));
      expect(refreshes, 1);

      controller.add({'type': 'job.completed', 'id': 'jb_0'});
      async.elapse(const Duration(seconds: 2));
      expect(refreshes, 2);

      feed.dispose();
      controller.close();
    });
  });

  test('GUI-P2-06: koneksi putus diputar ulang dengan backoff berlipat',
      () {
    fakeAsync((async) {
      final controller =
          StreamController<Map<String, dynamic>>.broadcast();
      var refreshes = 0;
      final feed = AdminEventFeed(
        events: () => controller.stream,
        onRefresh: () async => refreshes++,
      )..start();

      controller.add({'type': 'model.switched'});
      async.elapse(const Duration(milliseconds: 1));
      async.elapse(const Duration(seconds: 2));
      expect(refreshes, 1);
      expect(feed.nextRetryDelay, Duration.zero);

      unawaited(controller.close());
      async.elapse(const Duration(milliseconds: 1));
      expect(feed.nextRetryDelay, const Duration(seconds: 2));

      async.elapse(const Duration(seconds: 2));
      expect(feed.nextRetryDelay, const Duration(seconds: 4));

      async.elapse(const Duration(seconds: 4));
      expect(feed.nextRetryDelay, const Duration(seconds: 8));

      feed.dispose();
      controller.close();
    });
  });

  test('GUI-P2-06: error memicu reconnect dan event lanjutan tetap diproses',
      () {
    fakeAsync((async) {
      final controller =
          StreamController<Map<String, dynamic>>.broadcast();
      var refreshes = 0;
      final feed = AdminEventFeed(
        events: () => controller.stream,
        onRefresh: () async => refreshes++,
      )..start();

      controller.addError(StateError('boom'));
      async.elapse(const Duration(seconds: 2, milliseconds: 1));
      expect(feed.received, 0);
      expect(refreshes, 0);

      controller
        ..add({'type': 'approval.pending', 'id': 'apr_1'})
        ..add({'type': 'approval.decided', 'id': 'apr_1'});
      async.elapse(const Duration(seconds: 2));
      expect(feed.received, 2);
      expect(refreshes, greaterThanOrEqualTo(1));
      expect(feed.nextRetryDelay, Duration.zero);

      feed.dispose();
      controller.close();
    });
  });

  test('GUI-P2-06: backoff berlipat saat gagal berulang dan dibatasi maxDelay',
      () {
    fakeAsync((async) {
      Stream<Map<String, dynamic>> failing() => Stream.multi(
            (out) => out.addError(StateError('boom')),
          );
      final feed = AdminEventFeed(
        events: failing,
        onRefresh: () async {},
      )..start();

      async.elapse(const Duration(hours: 6));
      expect(feed.nextRetryDelay, const Duration(seconds: 60));

      feed.dispose();
    });
  });

  test('docs/61: onEvent dipanggil instan per-event sebelum debounce', () {
    fakeAsync((async) {
      final seen = <Map<String, dynamic>>[];
      var refreshes = 0;
      final controller =
          StreamController<Map<String, dynamic>>.broadcast();
      final feed = AdminEventFeed(
        events: () => controller.stream,
        onRefresh: () async => refreshes++,
        onEvent: seen.add,
      )..start();

      controller.add({'type': 'report.ready', 'at': '2026-12-13T10:00:00Z'});
      async.elapse(const Duration(milliseconds: 1));
      // Callback instan: jauh sebelum debounce 1s, event sudah terlihat.
      expect(seen, hasLength(1));
      expect(seen.single['type'], 'report.ready');
      expect(refreshes, 0); // refresh masih ter-debounce.

      async.elapse(const Duration(seconds: 1));
      expect(refreshes, 1);

      feed.dispose();
      controller.close();
    });
  });

  test('docs/61: onEvent null tetap aman (default, tanpa callback)', () {
    fakeAsync((async) {
      final controller =
          StreamController<Map<String, dynamic>>.broadcast();
      final feed = AdminEventFeed(
        events: () => controller.stream,
        onRefresh: () async {},
      )..start();

      controller.add({'type': 'job.started', 'id': 'jb_x'});
      async.elapse(const Duration(seconds: 1));
      expect(feed.received, 1);

      feed.dispose();
      controller.close();
    });
  });

  test('reconnect me-listen stream BARU (stream single-subscription '
      'seperti generator async* tidak boleh membunuh reconnect)', () {
    fakeAsync((async) {
      // Replika persis stream produksi: generator async* single-subscription
      // yang selesai (koneksi WS putus) setelah satu event.
      var generations = 0;
      Stream<Map<String, dynamic>> singleSub() async* {
        generations++;
        yield {'type': 'job.started', 'gen': '$generations'};
        // Selesai di sini = onDone → _scheduleReconnect.
      }

      final feed = AdminEventFeed(
        events: singleSub,
        onRefresh: () async {},
      )..start();

      async.elapse(const Duration(milliseconds: 1));
      expect(feed.received, 1);

      // Generasi 1 selesai → reconnect backoff 2s → listen generasi 2.
      // Generator selesai tepat setelah yield, jadi saat elapse kembali
      // reconnect generasi berikutnya sudah terjadwal — yang diverifikasi
      // adalah factory dipanggil ulang dan event diterima.
      async.elapse(const Duration(seconds: 2));
      expect(feed.received, 2, reason: 'factory harus dipanggil ulang');
      expect(generations, 2);

      // Putus lagi → reconnect berikutnya tetap hidup (dulu: StateError
      // 'Stream has already been listened to' membunuh feed selamanya).
      // Generator palsu ini selesai instan sehingga siklus reconnect
      // berulang — cukup pastikan feed terus hidup dan generasi bertambah.
      async.elapse(const Duration(seconds: 4));
      expect(feed.received, greaterThanOrEqualTo(3));
      expect(generations, greaterThanOrEqualTo(3));

      feed.dispose();
    });
  });
}
