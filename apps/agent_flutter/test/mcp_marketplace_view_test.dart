import 'package:agent_flutter/ui/mcp_marketplace_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// MCP Marketplace: pencarian registry, preview config, dan pemasangan
/// lewat jalur upsert yang diaudit (anti rug-pull).
void main() {
  final servers = [
    {
      'name': 'io.github.example/filesystem',
      'description': 'Akses file lokal',
      'version': '1.2.0',
      'packages': [
        {'registryType': 'npm', 'identifier': '@example/filesystem'},
      ],
    },
  ];

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
    await tester.pump();
  }

  Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(
      find.byKey(const Key('mcp-market-search-field')),
      query,
    );
    await tester.tap(find.byKey(const Key('mcp-market-search-btn')));
    await tester.pumpAndSettle();
  }

  testWidgets('empty state sebelum pencarian', (tester) async {
    await pump(
      tester,
      McpMarketplaceView(online: true, onSearch: (q) async => servers.first),
    );
    expect(find.textContaining('Cari server MCP'), findsOneWidget);
  });

  testWidgets('pencarian menampilkan hasil', (tester) async {
    var queried = '';
    await pump(
      tester,
      McpMarketplaceView(
        online: true,
        onSearch: (q) async {
          queried = q;
          return {'count': servers.length, 'servers': servers};
        },
      ),
    );
    await search(tester, 'filesystem');
    expect(queried, 'filesystem');
    expect(find.text('io.github.example/filesystem'), findsOneWidget);
    expect(find.textContaining('@example/filesystem'), findsOneWidget);
  });

  testWidgets('preview tanpa allowlist: snackbar, tanpa dialog instal',
      (tester) async {
    var previews = 0;
    await pump(
      tester,
      McpMarketplaceView(
        online: true,
        onSearch: (q) async => {'count': servers.length, 'servers': servers},
        onPreview: (name, allow, risk, enabled) async {
          previews++;
          return {'snippet': 'x'};
        },
      ),
    );
    await search(tester, 'filesystem');
    await tester.tap(
      find.byKey(const Key('mcp-market-open-io.github.example/filesystem')),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('mcp-market-preview-btn')));
    await tester.pumpAndSettle();
    expect(previews, 0);
    expect(find.textContaining('Allowlist tool wajib'), findsOneWidget);
    expect(find.byKey(const Key('mcp-market-install-btn')), findsNothing);

    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
  });

  testWidgets('preview + pasang via upsert (jalur audit)', (tester) async {
    final installed = <Map<String, dynamic>>[];
    await pump(
      tester,
      McpMarketplaceView(
        online: true,
        onSearch: (q) async => {'count': servers.length, 'servers': servers},
        onPreview: (name, allow, risk, enabled) async {
          expect(name, 'io.github.example/filesystem');
          return {
            'registry_name': name,
            'config_id': 'filesystem',
            'entry': {
              'type': 'stdio',
              'command': 'npx',
              'args': ['-y', '@example/filesystem'],
            },
            'snippet': "filesystem:\n  type: stdio\n  command: npx\n",
            'catatan': ['Review & pasang manual.'],
          };
        },
        onInstall: (body) async {
          installed.add(body);
        },
      ),
    );
    await search(tester, 'filesystem');
    await tester.tap(
      find.byKey(const Key('mcp-market-open-io.github.example/filesystem')),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('mcp-market-allow-field')),
      'read_file, list_files',
    );
    await tester.tap(find.byKey(const Key('mcp-market-preview-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mcp-market-install-btn')), findsOneWidget);
    expect(find.textContaining('npx'), findsWidgets);

    await tester.tap(find.byKey(const Key('mcp-market-install-btn')));
    await tester.pumpAndSettle();
    expect(installed, hasLength(1));
    expect(installed.single['id'], 'filesystem');
    expect(installed.single['type'], 'stdio');
    expect(installed.single['allow'], ['read_file', 'list_files']);
    expect(installed.single['risk'], 'medium');
    expect(installed.single['enabled'], true);
    expect(find.textContaining('filesystem dipasang'), findsOneWidget);
  });
}
