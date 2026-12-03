import 'package:agent_flutter/ui/integrations_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// GUI-P0 Integrations — halaman status webhook GitHub, webhook inbound
/// (secret masked), dan watchlist feed (add/check/delete).
void main() {
  final integrations = <String, dynamic>{
    'github_webhook': {
      'active': true,
      'route': '/webhooks/github',
      'secret_env': 'GITHUB_WEBHOOK_SECRET',
    },
    'webhooks_in': [
      {
        'id': 'ci',
        'mode': 'session',
        'target': 'ops-main',
        'secret_masked': '****xyz9',
      },
    ],
    'feeds': {'count': 1, 'max': 100},
  };

  final feeds = <Map<String, dynamic>>[
    {
      'id': 'abc123',
      'url': 'https://contoh.test/feed.xml',
      'added_at': '2026-12-02T00:00:00Z',
    },
  ];

  Widget host(IntegrationsPage page) => MaterialApp(home: Scaffold(body: page));

  testWidgets('render status github webhook + webhook inbound + feed',
      (tester) async {
    await tester.pumpWidget(host(IntegrationsPage(
      integrations: integrations,
      feeds: feeds,
      online: true,
      loading: false,
    )));
    expect(find.text('Webhook GitHub'), findsOneWidget);
    expect(find.text('Aktif di /webhooks/github'), findsOneWidget);
    expect(find.text('ci'), findsOneWidget);
    expect(find.textContaining('****xyz9'), findsOneWidget);
    expect(find.text('https://contoh.test/feed.xml'), findsOneWidget);
  });

  testWidgets('github webhook nonaktif menampilkan hint env', (tester) async {
    await tester.pumpWidget(host(IntegrationsPage(
      integrations: {
        ...integrations,
        'github_webhook': {
          'active': false,
          'route': '/webhooks/github',
          'secret_env': 'GITHUB_WEBHOOK_SECRET',
        },
      },
      feeds: const [],
      online: true,
      loading: false,
    )));
    expect(find.textContaining('GITHUB_WEBHOOK_SECRET'), findsOneWidget);
  });

  testWidgets('feed kosong menampilkan empty state', (tester) async {
    await tester.pumpWidget(host(IntegrationsPage(
      integrations: integrations,
      feeds: const [],
      online: true,
      loading: false,
    )));
    expect(find.text('Belum ada feed pantauan. Tambahkan URL RSS/Atom.'),
        findsOneWidget);
  });

  testWidgets('tambah feed memanggil callback dengan url', (tester) async {
    var added = '';
    await tester.pumpWidget(host(IntegrationsPage(
      integrations: integrations,
      feeds: feeds,
      online: true,
      loading: false,
      onAddFeed: (url) async => added = url,
    )));
    await tester.enterText(
        find.byType(TextField), 'https://baru.test/rss.xml');
    await tester.tap(find.widgetWithText(FilledButton, 'Tambah'));
    await tester.pumpAndSettle();
    expect(added, 'https://baru.test/rss.xml');
    expect(find.text('Feed ditambahkan'), findsOneWidget);
  });

  testWidgets('check now memanggil callback dan menampilkan hasil',
      (tester) async {
    await tester.pumpWidget(host(IntegrationsPage(
      integrations: integrations,
      feeds: feeds,
      online: true,
      loading: false,
      onCheckFeed: (id) async => {
        'status': 'ok',
        'content': '{"ok":true,"new_count":2,"items":[]}',
      },
    )));
    await tester.tap(find.byTooltip('Cek sekarang'));
    await tester.pumpAndSettle();
    expect(find.text('2 item baru'), findsOneWidget);
  });

  testWidgets('error banner + retry tampil saat error', (tester) async {
    var refreshed = false;
    await tester.pumpWidget(host(IntegrationsPage(
      integrations: null,
      feeds: const [],
      online: true,
      loading: false,
      error: 'boom',
      onRefresh: () async => refreshed = true,
    )));
    expect(find.text('boom'), findsOneWidget);
    await tester.tap(find.byKey(const Key('status_views_retry')));
    await tester.pumpAndSettle();
    expect(refreshed, isTrue);
  });
}
