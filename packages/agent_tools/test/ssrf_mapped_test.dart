import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  group('SSRF: alamat tersembunyi di balik IPv6', () {
    test('IPv4-mapped ::ffff:0:0/96 dicek ulang sebagai IPv4', () {
      expect(
        SsrfGuard.isPrivateOrReserved(InternetAddress('::ffff:127.0.0.1')),
        isTrue,
        reason: 'mapped loopback tidak boleh menembus guard di stack '
            'dual-stack',
      );
      expect(
        SsrfGuard.isPrivateOrReserved(
          InternetAddress('::ffff:169.254.169.254'),
        ),
        isTrue,
        reason: 'mapped link-local (cloud metadata) harus terdeteksi',
      );
      expect(
        SsrfGuard.isPrivateOrReserved(InternetAddress('::ffff:10.1.2.3')),
        isTrue,
      );
    });

    test('NAT64 well-known prefix 64:ff9b::/96 dicek ulang sebagai IPv4', () {
      expect(
        SsrfGuard.isPrivateOrReserved(InternetAddress('64:ff9b::a9fe:a9fe')),
        isTrue,
        reason: 'a9fe:a9fe = 169.254.169.254 (metadata)',
      );
      expect(
        SsrfGuard.isPrivateOrReserved(InternetAddress('64:ff9b::7f00:1')),
        isTrue,
        reason: '7f00:1 = 127.0.0.1 (loopback)',
      );
    });

    test('alamat IPv6 reserved lain terdeteksi', () {
      expect(
        SsrfGuard.isPrivateOrReserved(InternetAddress('::')),
        isTrue,
        reason: 'unspecified address',
      );
      expect(
        SsrfGuard.isPrivateOrReserved(InternetAddress('fd00::1')),
        isTrue,
        reason: 'fc00::/7 unique local',
      );
    });

    test('alamat publik sah tetap lolos guard', () {
      expect(SsrfGuard.isPrivateOrReserved(InternetAddress('8.8.8.8')),
          isFalse);
      expect(SsrfGuard.isPrivateOrReserved(InternetAddress('2600::1')),
          isFalse);
      expect(
        SsrfGuard.isPrivateOrReserved(InternetAddress('1.2.3.4')),
        isFalse,
      );
    });
  });
}
