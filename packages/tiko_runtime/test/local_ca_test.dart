// docs/82 — helper murni LocalCaManager (argumen command openssl, ekstensi
// leaf, parser notAfter, keputusan renewal) selalu diuji; round-trip
// bootstrap+issue+renewal diuji bila binary openssl tersedia di runner
// (dilewati dengan pesan jujur bila tidak — CI Termux tanpa openssl).
import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

Future<bool> opensslAvailable() async {
  try {
    final result = await Process.run('openssl', const <String>['version']);
    return result.exitCode == 0;
  } catch (_) {
    return false; // best-effort: skip round-trip di runner tanpa openssl
  }
}

void main() {
  group('helper murni', () {
    test('leafExtensions: hostname utama didahulukan, IP + DNS tambahan',
        () {
      final ext = leafExtensions(
        hostname: 'tiko.local',
        extraDns: const ['localhost', ''],
        ips: const ['192.168.1.10', '127.0.0.1'],
      );
      expect(ext, contains('basicConstraints=CA:FALSE'));
      expect(ext, contains('extendedKeyUsage=serverAuth'));
      expect(
        ext,
        contains('subjectAltName=DNS:tiko.local,DNS:localhost,'
            'IP:192.168.1.10,IP:127.0.0.1'),
      );
    });

    test('parseNotAfter: format openssl GMT, hari satu digit', () {
      expect(
        parseNotAfter('Dec  1 02:03:04 2027 GMT'),
        DateTime.utc(2027, 12, 1, 2, 3, 4),
      );
      expect(
        parseNotAfter('Jan 31 23:59:59 2028 GMT'),
        DateTime.utc(2028, 1, 31, 23, 59, 59),
      );
      expect(parseNotAfter('bukan tanggal'), isNull);
      expect(parseNotAfter('Foo  1 02:03:04 2027 GMT'), isNull);
    });

    test('shouldRenew: kedaluwarsa atau sisa < margin', () {
      final now = DateTime.utc(2026, 12, 15);
      expect(
        shouldRenew(
          notAfter: DateTime.utc(2027, 3, 15),
          now: now,
          margin: const Duration(days: 14),
        ),
        isFalse,
      );
      expect(
        shouldRenew(
          notAfter: DateTime.utc(2026, 12, 20),
          now: now,
          margin: const Duration(days: 14),
        ),
        isTrue,
      );
      expect(
        shouldRenew(
          notAfter: DateTime.utc(2026, 12, 1),
          now: now,
          margin: const Duration(days: 14),
        ),
        isTrue,
      );
    });

    test('argumen command openssl: subj + SAN via extfile, bukan inline',
        () {
      final caSign = caSelfSignArgs(
        'openssl',
        keyPath: '/tmp/ca.key',
        outPath: '/tmp/ca.crt',
        days: 3650,
      );
      expect(caSign, containsAll(['req', '-x509', '-days', '3650']));
      expect(caSign.join(' '), contains('basicConstraints=critical,CA:TRUE'));

      final leafSign = serverSignArgs(
        'openssl',
        csrPath: '/tmp/s.csr',
        caCrtPath: '/tmp/ca.crt',
        caKeyPath: '/tmp/ca.key',
        extPath: '/tmp/s.ext',
        outPath: '/tmp/s.crt',
        days: 90,
      );
      expect(leafSign, containsAll(['x509', '-req', '-extfile', '/tmp/s.ext']));

      final csr = serverCsrArgs(
        'openssl',
        keyPath: '/tmp/s.key',
        csrPath: '/tmp/s.csr',
        hostname: 'tiko.local',
      );
      expect(csr.join(' '), contains('/CN=tiko.local'));
    });
  });

  group('round-trip openssl (dilewati bila binary tidak ada)', () {
    late Directory temp;

    setUpAll(() async {
      temp = await Directory.systemTemp.createTemp('tiko_local_ca_');
    });

    tearDownAll(() async {
      await temp.delete(recursive: true);
    });

    test('bootstrap + issue + tanpa reissue + renewal terpaksa', () async {
      if (!await opensslAvailable()) {
        markTestSkipped('openssl tidak tersedia di runner ini');
        return;
      }
      final ca = LocalCaManager(
        caDir: temp.path,
        hostname: 'tiko.local',
        ipAddresses: const ['127.0.0.1'],
        leafValidityDays: 90,
        // openssl memakai jam sistem saat issuance — inject jam sistem juga
        // agar keputusan renewal tidak drift terhadap notAfter.
        now: () => DateTime.now().toUtc(),
      );
      expect(await ca.ensure(), isNull);
      final caPem = ca.caCertPem();
      expect(caPem, contains('BEGIN CERTIFICATE'));
      expect(File('${temp.path}/server.crt').existsSync(), isTrue);
      expect(File('${temp.path}/server-chain.crt').existsSync(), isTrue);
      expect(File('${temp.path}/server.ext').existsSync(), isTrue);
      expect(
        File('${temp.path}/server-chain.crt').readAsStringSync(),
        contains('BEGIN CERTIFICATE'),
      );

      final notAfter = await ca.leafNotAfter();
      expect(notAfter, isNotNull);
      // openssl memakai jam sistem saat issuance (bukan `now` inject) —
      // bandingkan dengan waktu nyata: leaf ~90 hari.
      expect(
        notAfter!.difference(DateTime.now().toUtc()).inDays,
        inInclusiveRange(88, 91),
      );

      final ctx = ca.buildSecurityContext();
      expect(ctx, isA<SecurityContext>());

      final before = File('${temp.path}/server.crt').readAsStringSync();
      expect(await ca.ensure(), isNull); // belum mendekati expiry → no-op
      expect(File('${temp.path}/server.crt').readAsStringSync(), before);

      final renewed = await ca.ensure(forceRenew: true);
      expect(renewed, isNull);
      expect(File('${temp.path}/server.crt').readAsStringSync(),
          isNot(before));
      expect(File('${temp.path}/server.csr').existsSync(), isFalse);
    });
  });
}
