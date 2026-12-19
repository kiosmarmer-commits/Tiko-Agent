import 'dart:async';
import 'dart:convert';

import 'package:agent_gateway/agent_gateway.dart';

import 'event_bus.dart';

/// Menyatukan event push provider dan polling menjadi event runtime tunggal.
///
/// Cache awal diisi tanpa menerbitkan event agar restart daemon tidak
/// memicu automasi untuk state yang sama. Event berikutnya hanya diterbitkan
/// bila state atau status online berubah.
class SmartHomeEventBridge {
  SmartHomeEventBridge({
    required this.events,
    required this.providers,
    this.pollInterval = const Duration(seconds: 15),
    this.requestTimeout = const Duration(seconds: 15),
  }) : assert(pollInterval > Duration.zero),
       assert(requestTimeout > Duration.zero);

  final EventBus events;
  final Map<String, SmartHomeProvider> providers;
  final Duration pollInterval;
  final Duration requestTimeout;

  final _subscriptions = <String, StreamSubscription<SmartDeviceEvent>>{};
  final _pollTimers = <String, Timer>{};
  final _polling = <String, bool>{};
  final _cache = <String, Map<String, dynamic>>{};
  var _sequence = 0;
  var _started = false;
  var _closed = false;

  /// Mulai subscription dan polling untuk seluruh provider yang dikonfigurasi.
  Future<void> start() async {
    if (_started || _closed) return;
    _started = true;
    for (final provider in providers.values) {
      _subscriptions[provider.name] = provider.events.listen(
        (event) => _onProviderEvent(provider.name, event),
        onError: (Object _) => _emitError(provider.name, 'stream'),
      );
      if (provider is SmartHomeEventSource) {
        try {
          await (provider as SmartHomeEventSource).startEvents().timeout(
            const Duration(seconds: 5),
          );
        } catch (_) {
          // best-effort — polling tetap menjadi fallback bila push gagal start.
          _emitError(provider.name, 'start');
        }
      }
      unawaited(_poll(provider));
      _pollTimers[provider.name] = Timer.periodic(pollInterval, (_) {
        unawaited(_poll(provider));
      });
    }
  }

  Future<void> _poll(SmartHomeProvider provider) async {
    if (_closed || _polling[provider.name] == true) return;
    _polling[provider.name] = true;
    try {
      final devices = await provider.listDevices().timeout(requestTimeout);
      for (final device in devices) {
        final key = _key(provider.name, device.id);
        final next = _snapshot(device);
        final previous = _cache[key];
        _cache[key] = next;
        _trimCache();
        if (previous != null && !_sameState(previous, next)) {
          _emitChange(
            provider.name,
            device.id,
            next,
            previous: previous,
            source: 'poll',
          );
        }
      }
    } catch (_) {
      // best-effort — provider offline tidak boleh menghentikan provider lain.
      _emitError(provider.name, 'poll');
    } finally {
      _polling[provider.name] = false;
    }
  }

  void _onProviderEvent(String providerName, SmartDeviceEvent event) {
    if (_closed) return;
    final key = _key(providerName, event.deviceId);
    final previous = _cache[key];
    final state = <String, Object?>{
      if (previous?['state'] is Map)
        ...Map<String, Object?>.from(previous!['state'] as Map),
      ...event.state,
    };
    final next = <String, dynamic>{
      ...?previous,
      'state': state,
      if (event.online != null || previous?['online'] != null)
        'online': event.online ?? previous?['online'],
    };
    _cache[key] = next;
    _trimCache();
    if (previous == null || !_sameState(previous, next)) {
      _emitChange(
        providerName,
        event.deviceId,
        next,
        previous: previous,
        source: 'push',
      );
    }
  }

  void _emitChange(
    String provider,
    String deviceId,
    Map<String, dynamic> next, {
    required Map<String, dynamic>? previous,
    required String source,
  }) {
    final eventId =
        'sha_${DateTime.now().toUtc().microsecondsSinceEpoch}_${_sequence++}';
    events.emit('smart_home.device_changed', {
      'event_id': eventId,
      'provider': provider,
      'device_id': deviceId,
      'name': next['name'],
      'category': next['category'],
      'state': next['state'] ?? <String, Object?>{},
      'online': next['online'],
      'previous_state': previous?['state'],
      'source': source,
    });
  }

  void _emitError(String provider, String stage) {
    if (_closed) return;
    events.emit('smart_home.provider_error', {
      'provider': provider,
      'stage': stage,
    });
  }

  Map<String, dynamic> _snapshot(SmartDevice device) => {
    'device_id': device.id,
    'provider': device.provider,
    'name': device.name,
    'category': device.category,
    'capabilities': device.capabilities,
    'state': device.state,
    'online': device.online,
  };

  bool _sameState(Map<String, dynamic> a, Map<String, dynamic> b) {
    return _canonical(a['state']) == _canonical(b['state']) &&
        a['online'] == b['online'];
  }

  String _canonical(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((key) => '$key').toList()..sort();
      return '{${keys.map((key) => '${jsonEncode(key)}:${_canonical(value[key])}').join(',')}}';
    }
    if (value is List) {
      return '[${value.map(_canonical).join(',')}]';
    }
    return jsonEncode(value);
  }

  void _trimCache() {
    const maxDevices = 1000;
    while (_cache.length > maxDevices) {
      _cache.remove(_cache.keys.first);
    }
  }

  String _key(String provider, String deviceId) => '$provider/$deviceId';

  /// Snapshot cache hanya untuk observability/test; tidak memuat metadata mentah.
  List<Map<String, dynamic>> get cachedDevices => [
    for (final entry in _cache.entries) entry.value,
  ];

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _started = false;
    for (final timer in _pollTimers.values) {
      timer.cancel();
    }
    _pollTimers.clear();
    for (final subscription in _subscriptions.values) {
      await subscription.cancel();
    }
    _subscriptions.clear();
  }
}
