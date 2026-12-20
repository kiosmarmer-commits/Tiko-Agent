import 'dart:async';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

class _FakeProvider implements SmartHomeProvider, SmartHomeEventSource {
  _FakeProvider(this.name, this.devices);

  @override
  final String name;
  final _events = StreamController<SmartDeviceEvent>.broadcast();
  List<SmartDevice> devices;
  var starts = 0;

  @override
  Stream<SmartDeviceEvent> get events => _events.stream;

  @override
  Future<List<SmartDevice>> listDevices() async => devices;

  @override
  Future<SmartDevice> getDevice(String deviceId) async =>
      devices.singleWhere((device) => device.id == deviceId);

  @override
  Future<void> execute(String deviceId, Map<String, Object?> command) async {}

  @override
  Future<void> startEvents() async {
    starts++;
  }

  @override
  Future<void> close() => _events.close();

  void push(SmartDeviceEvent event) => _events.add(event);
}

SmartDevice _device(String state) => SmartDevice(
  id: 'light.kitchen',
  name: 'Kitchen',
  provider: 'fake',
  category: 'light',
  online: true,
  state: {'state': state},
);

Future<void> _waitUntil(bool Function() condition) async {
  for (var i = 0; i < 50; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  fail('condition not reached');
}

void main() {
  test(
    'bridge seeds cache, emits changes once, and starts push source',
    () async {
      final events = EventBus();
      final provider = _FakeProvider('fake', [_device('off')]);
      final received = <Map<String, dynamic>>[];
      final subscription = events.stream.listen((event) {
        if (event.type == 'smart_home.device_changed') {
          received.add(event.data);
        }
      });
      final bridge = SmartHomeEventBridge(
        events: events,
        providers: {'fake': provider},
        pollInterval: const Duration(milliseconds: 40),
        requestTimeout: const Duration(seconds: 1),
      );
      addTearDown(() async {
        await subscription.cancel();
        await bridge.close();
        await provider.close();
        await events.close();
      });

      await bridge.start();
      await _waitUntil(() => provider.starts == 1);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(received, isEmpty);

      provider.devices = [_device('on')];
      await _waitUntil(() => received.length == 1);
      expect(received.single['state'], {'state': 'on'});
      expect(received.single['source'], 'poll');

      provider.push(
        const SmartDeviceEvent(
          deviceId: 'light.kitchen',
          state: {'state': 'on'},
          online: true,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(received, hasLength(1));

      provider.push(
        const SmartDeviceEvent(
          deviceId: 'light.kitchen',
          state: {'state': 'off'},
          online: true,
        ),
      );
      await _waitUntil(() => received.length >= 2);
      final pushEvent = received.lastWhere(
        (event) => event['source'] == 'push',
      );
      expect(pushEvent['state'], {'state': 'off'});
      expect(pushEvent['previous_state'], {'state': 'on'});
    },
  );
}
