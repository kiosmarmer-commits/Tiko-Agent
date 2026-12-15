// docs/82 — helper murni LocalCaManager (argumen command openssl, ekstensi
// leaf, parser notAfter, keputusan renewal) selalu diuji; round-trip
// bootstrap+issue+renewal diuji bila binary openssl tersedia di runner
// (dilewati dengan pesan jujur bila tidak — CI Termux tanpa openssl).
import 'dart:convert';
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

  group('helper murni docs/83 (klien + profil iOS)', () {
    test('clientCertSlug: deterministik + sanitasi', () {
      expect(clientCertSlug('Laptop Utama'), 'laptop-utama');
      expect(clientCertSlug('  HP..Kantor_1 '), 'hp.kantor_1');
      expect(clientCertSlug('a--b'), 'a-b');
      expect(clientCertSlug('***'), '');
    });

    test('pemToDerBase64: buang header/footer + whitespace nyasar', () {
      final pem = '-----BEGIN CERTIFICATE-----\nAA\n BB\n-----END CERTIFICATE-----';
      expect(pemToDerBase64(pem), base64Encode(base64Decode('AABB')));
    });

    test('plistEscape + clientCertExtensions', () {
      expect(plistEscape('<Tiko & Co>'), '&lt;Tiko &amp; Co&gt;');
      final ext = clientCertExtensions();
      expect(ext, contains('extendedKeyUsage=clientAuth'));
      expect(ext, isNot(contains('serverAuth')));
    });

    test('mobileconfig: plist + payload root + DER base64', () {
      final profile = buildIosMobileconfig(
        caPem:
            '-----BEGIN CERTIFICATE-----\nAA\n-----END CERTIFICATE-----',
      );
      expect(profile, contains('<plist'));
      expect(profile, contains('com.apple.security.root'));
      expect(profile, contains('<data>AA==</data>'));
    });

    test('pkcs12ExportArgs: passout + friendly name', () {
      final args = pkcs12ExportArgs(
        'openssl',
        keyPath: '/tmp/c.key',
        certPath: '/tmp/c.crt',
        caCrtPath: '/tmp/ca.crt',
        outPath: '/tmp/c.p12',
        password: 'rahasia',
        friendlyName: 'Laptop',
      );
      expect(args, containsAll(['pkcs12', '-export', 'pass:rahasia']));
      expect(args, contains('Laptop'));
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

    test('issueClientCert: crt + p12 dibuat, list terisi, slug sanitasi',
        () async {
      if (!await opensslAvailable()) {
        markTestSkipped('openssl tidak tersedia di runner ini');
        return;
      }
      final dir = Directory('${temp.path}/clients-ca');
      final ca = LocalCaManager(
        caDir: dir.path,
        hostname: 'tiko.local',
        ipAddresses: const ['127.0.0.1'],
        now: () => DateTime.now().toUtc(),
      );
      expect(await ca.ensure(), isNull);
      expect(
        await ca.issueClientCert(deviceId: 'Laptop Utama'),
        isNull,
      );
      final crt = File('${dir.path}/clients/laptop-utama.crt');
      final p12 = File('${dir.path}/clients/laptop-utama.p12');
      expect(crt.existsSync(), isTrue);
      expect(p12.existsSync(), isTrue);
      expect(p12.readAsBytesSync(), isNotEmpty);
      expect(crt.readAsStringSync(), contains('BEGIN CERTIFICATE'));
      expect(File('${dir.path}/clients/laptop-utama.csr').existsSync(),
          isFalse);

      final clients = await ca.listClientCerts();
      expect(clients.length, 1);
      expect(clients.first['device_id'], 'laptop-utama');
      expect(clients.first['expired'], isFalse);

      final status = await ca.status(
        tlsEnabled: true,
        tlsPort: 8443,
        clientCertsEnabled: true,
        hostname: 'tiko.local',
      );
      expect(status['enabled'], isTrue);
      expect(status['leaf_days_left'], isNotNull);

      final der = ca.caCertDerBase64();
      expect(der, isNotNull);
      expect(base64Decode(der!), isNotEmpty);
      expect(ca.iosMobileconfig(), contains('<plist'));
    });

    test('clientMobileconfig: CA belum siap → StateError (fail-closed)',
        () async {
      final dir = await Directory.systemTemp.createTemp('tiko_ca_noca_');
      addTearDown(() => dir.delete(recursive: true));
      final ca = LocalCaManager(
        caDir: dir.path,
        hostname: 'tiko.local',
        now: () => DateTime.now().toUtc(),
      );
      await expectLater(
        ca.clientMobileconfig(deviceId: 'laptop'),
        throwsStateError,
      );
    });

    test('clientMobileconfig round-trip: profil gabungan root + identitas p12',
        () async {
      if (!await opensslAvailable()) {
        markTestSkipped('openssl tidak tersedia di runner ini');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('tiko_ca_ident_');
      addTearDown(() => dir.delete(recursive: true));
      final ca = LocalCaManager(
        caDir: dir.path,
        hostname: 'tiko.local',
        ipAddresses: const ['127.0.0.1'],
        now: () => DateTime.now().toUtc(),
      );
      expect(await ca.ensure(), isNull);
      final profile = await ca.clientMobileconfig(
        deviceId: 'iPad Kantor',
        p12Password: 'rahasia',
      );
      expect(profile, contains('<plist'));
      expect(profile, contains('com.apple.security.root'));
      expect(profile, contains('com.apple.security.pkcs12'));
      expect(profile, contains('rahasia'));
    });
  });

  group('docs/84 — device auth proof-of-possession', () {
    test('issueChallenge: device_id kosong ditolak; nonce unik + TTL',
        () async {
      final dir = await Directory.systemTemp.createTemp('tiko_pop_');
      addTearDown(() => dir.delete(recursive: true));
      final ca = LocalCaManager(
        caDir: dir.path,
        hostname: 'tiko.local',
        now: () => DateTime.now().toUtc(),
      );
      expect(
        () => ca.issueChallenge(deviceId: '   '),
        throwsArgumentError,
      );
      final a = ca.issueChallenge(deviceId: 'Laptop');
      final b = ca.issueChallenge(deviceId: 'Laptop');
      expect(a['nonce'], isNot(b['nonce']));
      expect(a['device_id'], 'laptop');
      final expires = DateTime.parse(a['expires_at'] as String);
      expect(
        expires.difference(DateTime.now().toUtc()).inMinutes,
        inInclusiveRange(4, 5),
      );
    });

    test('verifyProof fail-closed: nonce asing, signature salah, replay, '
        'base64 rusak, device tanpa sertifikat', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_pop2_');
      addTearDown(() => dir.delete(recursive: true));
      final ca = LocalCaManager(
        caDir: dir.path,
        hostname: 'tiko.local',
        now: () => DateTime.now().toUtc(),
      );
      final challenge = ca.issueChallenge(deviceId: 'laptop');
      final nonce = challenge['nonce'] as String;

      expect(
        await ca.verifyProof(
          deviceId: 'laptop',
          nonce: 'nonce-asing',
          signatureBase64: 'QQ==',
        ),
        isFalse,
      );
      expect(
        await ca.verifyProof(
          deviceId: 'laptop',
          nonce: nonce,
          signatureBase64: '!!!bukan-base64!!!',
        ),
        isFalse,
      );
      // Nonce di atas sudah dikonsumsi (sekali-pakai) meski signature rusak.
      expect(
        await ca.verifyProof(
          deviceId: 'laptop',
          nonce: nonce,
          signatureBase64: 'QQ==',
        ),
        isFalse,
      );
      expect(
        await ca.verifyProof(
          deviceId: 'tanpa-sertifikat',
          nonce: ca.issueChallenge(deviceId: 'tanpa-sertifikat')['nonce']
              as String,
          signatureBase64: 'QQ==',
        ),
        isFalse,
      );
    });

    test('round-trip PoP: sign key privat klien → verifyProof sukses',
        () async {
      if (!await opensslAvailable()) {
        markTestSkipped('openssl tidak tersedia di runner ini');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('tiko_pop_ca_');
      addTearDown(() => dir.delete(recursive: true));
      final ca = LocalCaManager(
        caDir: dir.path,
        hostname: 'tiko.local',
        ipAddresses: const ['127.0.0.1'],
        now: () => DateTime.now().toUtc(),
      );
      expect(await ca.ensure(), isNull);
      expect(await ca.issueClientCert(deviceId: 'gadget'), isNull);

      final challenge = ca.issueChallenge(deviceId: 'gadget');
      final nonce = challenge['nonce'] as String;
      final tmp = await Directory.systemTemp.createTemp('tiko_pop_sign_');
      addTearDown(() => tmp.delete(recursive: true));
      final nonceFile = File('${tmp.path}/nonce.bin');
      final sigFile = File('${tmp.path}/sig.bin');
      nonceFile.writeAsBytesSync(utf8.encode(nonce));
      final sign = await Process.run('openssl', <String>[
        'dgst',
        '-sha256',
        '-sign',
        '${dir.path}/clients/gadget.key',
        '-out',
        sigFile.path,
        nonceFile.path,
      ]);
      expect(sign.exitCode, 0, reason: '${sign.stderr}');
      expect(
        await ca.verifyProof(
          deviceId: 'gadget',
          nonce: nonce,
          signatureBase64: base64Encode(sigFile.readAsBytesSync()),
        ),
        isTrue,
      );
      // Sekali-pakai: nonce yang sama ditolak walau signature benar.
      expect(
        await ca.verifyProof(
          deviceId: 'gadget',
          nonce: nonce,
          signatureBase64: base64Encode(sigFile.readAsBytesSync()),
        ),
        isFalse,
      );
    });
  });
}
