import 'package:flutter_test/flutter_test.dart';

import 'package:agent_flutter/data/models.dart';

void main() {
  test('CapabilitySnapshot mem-parse /v1/capabilities P0.3', () {
    final caps = CapabilitySnapshot.fromMap(<String, dynamic>{
      'ok': true,
      'degraded': true,
      'default_provider': 'mock',
      'default_provider_mock': true,
      'groups': [
        {
          'id': 'chat_provider',
          'label': 'Chat provider',
          'status': 'degraded',
          'detail': 'provider mock',
        },
        {
          'id': 'mcp',
          'label': 'MCP servers',
          'status': 'available',
          'detail': 'kosong',
        },
      ],
    });
    expect(caps.degraded, isTrue);
    expect(caps.defaultProviderMock, isTrue);
    expect(caps.groups.length, 2);
    expect(caps.groups.first.status, 'degraded');
    expect(CapabilitySnapshot.isKnownLevel('degraded'), isTrue);
    expect(CapabilitySnapshot.isKnownLevel('melting'), isFalse);
  });

  test('CapabilitySnapshot.tryFromMap null-safe', () {
    expect(CapabilitySnapshot.tryFromMap(null), isNull);
    expect(CapabilitySnapshot.tryFromMap({'ok': true}), isNull);
    final caps =
        CapabilitySnapshot.tryFromMap({'groups': <Map<String, dynamic>>[]});
    expect(caps, isNotNull);
    expect(caps!.groups, isEmpty);
  });
}
