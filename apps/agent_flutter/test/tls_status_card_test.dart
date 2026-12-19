// docs/83 — widget test TlsStatusCard: tampil bila status ada, hilang bila
// null, tombol unduh/pasang/terbitkan ter-wiring ke callback (deterministik,
// tanpa jaringan).
import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/ui/tls_status_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

// ignore_for_file: avoid_redundant_argument_values

TlsStatus _status({bool clientCerts = true}) => TlsStatus(
      enabled: true,
      hostname: 'tiko.local',
      tlsPort: 8443,
      clientCerts: clientCerts,
      caNotAfter: '2027-12-15T00:00:00.000Z',
      leafNotAfter: '2027-01-15T00:00:00.000Z',
      caDaysLeft: 365,
      leafDaysLeft: 31,
      renewMarginDays: 14,
    );

void main() {
  testWidgets('status null → kartu disembunyikan (api.tls off)', (tester) async {
    await tester.pumpWidget(_wrap(TlsStatusCard(
      status: null,
      tlsCaUrl: () => Uri.parse('http://x/v1/tls/ca'),
      tlsMobileconfigUrl: () => Uri.parse('http://x/v1/tls/mobileconfig'),
    )));
    expect(find.byKey(const Key('tls-status-card')), findsNothing);
  });

  testWidgets('status ada → kartu tampil + tombol unduh CA & profil iOS',
      (tester) async {
    await tester.pumpWidget(_wrap(TlsStatusCard(
      status: _status(),
      tlsCaUrl: () => Uri.parse('http://x/v1/tls/ca'),
      tlsMobileconfigUrl: () => Uri.parse('http://x/v1/tls/mobileconfig'),
    )));
    expect(find.byKey(const Key('tls-status-card')), findsOneWidget);
    expect(find.byKey(const Key('tls-download-ca')), findsOneWidget);
    expect(find.byKey(const Key('tls-ios-profile')), findsOneWidget);
    expect(find.textContaining('tiko.local:8443'), findsOneWidget);
    // Tanpa callback install/issue → tombol tersebut tidak dirender.
    expect(find.byKey(const Key('tls-install-ca')), findsNothing);
    expect(find.byKey(const Key('tls-issue-client')), findsNothing);
  });

  testWidgets('install-trust gagal → pesan error jujur', (tester) async {
    await tester.pumpWidget(_wrap(TlsStatusCard(
      status: _status(),
      onInstallTrustedCa: () async =>
          {'ok': false, 'error': 'installer exit 1'},
      tlsCaUrl: () => Uri.parse('http://x/v1/tls/ca'),
      tlsMobileconfigUrl: () => Uri.parse('http://x/v1/tls/mobileconfig'),
    )));
    await tester.tap(find.byKey(const Key('tls-install-ca')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Gagal: installer exit 1'), findsOneWidget);
  });

  testWidgets('terbitkan sertifikat klien → pesan sukses + sheet .p12',
      (tester) async {
    final issued = <String>[];
    await tester.pumpWidget(_wrap(TlsStatusCard(
      status: _status(),
      onIssueClientCert: (deviceId, {String password = ''}) async {
        issued.add(deviceId);
        return {
          'ok': true,
          'device_id': deviceId,
          'p12_base64': 'AAAA',
        };
      },
      tlsCaUrl: () => Uri.parse('http://x/v1/tls/ca'),
      tlsMobileconfigUrl: () => Uri.parse('http://x/v1/tls/mobileconfig'),
    )));
    await tester.enterText(
        find.byKey(const Key('tls-client-device')), 'laptop-utama');
    await tester.tap(find.byKey(const Key('tls-issue-client')));
    await tester.pumpAndSettle();
    expect(issued, ['laptop-utama']);
    expect(find.textContaining('diterbitkan'), findsOneWidget);
    // Sheet unduhan .p12 muncul (web/IO helper disuntik via import).
    expect(find.byKey(const Key('tls-p12-copy')), findsOneWidget);
  });

  testWidgets('device_id kosong → validasi lokal tanpa memanggil callback',
      (tester) async {
    var called = false;
    await tester.pumpWidget(_wrap(TlsStatusCard(
      status: _status(),
      onIssueClientCert: (deviceId, {String password = ''}) async {
        called = true;
        return {'ok': true};
      },
      tlsCaUrl: () => Uri.parse('http://x/v1/tls/ca'),
      tlsMobileconfigUrl: () => Uri.parse('http://x/v1/tls/mobileconfig'),
    )));
    await tester.tap(find.byKey(const Key('tls-issue-client')));
    await tester.pumpAndSettle();
    expect(called, isFalse);
    expect(find.textContaining('Isi nama perangkat'), findsOneWidget);
  });

  testWidgets('profil mobileconfig batal → callback tidak dipanggil',
      (tester) async {
    var called = false;
    await tester.pumpWidget(_wrap(TlsStatusCard(
      status: _status(),
      onIssueClientMobileConfig:
          (String deviceId, {String password = '', int days = 365}) async {
        called = true;
        return '<plist/>';
      },
      tlsCaUrl: () => Uri.parse('http://x/v1/tls/ca'),
      tlsMobileconfigUrl: () => Uri.parse('http://x/v1/tls/mobileconfig'),
    )));
    await tester.enterText(
        find.byKey(const Key('tls-client-device')), 'laptop-utama');
    await tester.tap(find.byKey(const Key('tls-issue-mobileconfig')));
    await tester.pump();
    expect(find.byKey(const Key('tls-mobileconfig-confirm')), findsOneWidget);
    await tester.tap(find.byKey(const Key('tls-mobileconfig-cancel')));
    await tester.pumpAndSettle();
    expect(called, isFalse);
  });

  testWidgets('profil mobileconfig dikonfirmasi → unduh tanpa render isi',
      (tester) async {
    const profile = '<plist><dict>PRIVATE_KEY_MUST_NOT_RENDER</dict></plist>';
    final issued = <String>[];
    String? downloadedFilename;
    String? downloadedProfile;
    await tester.pumpWidget(_wrap(TlsStatusCard(
      status: _status(),
      onIssueClientMobileConfig:
          (String deviceId, {String password = '', int days = 365}) async {
        issued.add(deviceId);
        return profile;
      },
      onDownloadMobileConfig: (filename, content) async {
        downloadedFilename = filename;
        downloadedProfile = content;
        return '';
      },
      tlsCaUrl: () => Uri.parse('http://x/v1/tls/ca'),
      tlsMobileconfigUrl: () => Uri.parse('http://x/v1/tls/mobileconfig'),
    )));
    await tester.enterText(
        find.byKey(const Key('tls-client-device')), 'laptop-utama');
    await tester.tap(find.byKey(const Key('tls-issue-mobileconfig')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('tls-mobileconfig-confirm')));
    await tester.pumpAndSettle();
    expect(issued, ['laptop-utama']);
    expect(downloadedFilename, 'laptop-utama.mobileconfig');
    expect(downloadedProfile, profile);
    expect(find.textContaining('PRIVATE_KEY_MUST_NOT_RENDER'), findsNothing);
    expect(find.textContaining('Unduhan profil iOS dimulai'), findsOneWidget);
  });

  testWidgets('mobileconfig device_id kosong → validasi tanpa callback',
      (tester) async {
    var called = false;
    await tester.pumpWidget(_wrap(TlsStatusCard(
      status: _status(),
      onIssueClientMobileConfig:
          (String deviceId, {String password = '', int days = 365}) async {
        called = true;
        return '<plist/>';
      },
      tlsCaUrl: () => Uri.parse('http://x/v1/tls/ca'),
      tlsMobileconfigUrl: () => Uri.parse('http://x/v1/tls/mobileconfig'),
    )));
    await tester.tap(find.byKey(const Key('tls-issue-mobileconfig')));
    await tester.pumpAndSettle();
    expect(called, isFalse);
    expect(find.textContaining('Isi nama perangkat'), findsOneWidget);
  });
}
