import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/ui/mcp_server_wizard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Wizard server MCP (GUI-P1): pilih tipe stdio/http, isi detail,
/// allowlist wajib, secret header/env — return body upsert.
void main() {
  Future<List<Map<String, dynamic>?>> openWizard(
    WidgetTester tester, {
    McpConfigEntry? existing,
  }) async {
    final holder = <Map<String, dynamic>?>[];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () async {
                final popped = await showMcpServerWizard(
                  context,
                  existing: existing,
                );
                holder.add(popped);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return holder;
  }

  Future<void> enterText(
    WidgetTester tester,
    Key key,
    String text,
  ) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.enterText(find.byKey(key), text);
    await tester.pumpAndSettle();
  }

  testWidgets('stdio: isi command + allowlist -> simpan body upsert',
      (tester) async {
    final holder = await openWizard(tester);
    await enterText(tester, const Key('mcp-wizard-id'), 'local-tools');
    await enterText(tester, const Key('mcp-wizard-command'), 'npx');
    await enterText(
        tester, const Key('mcp-wizard-args'), '-y server-filesystem');
    await enterText(tester, const Key('mcp-wizard-allow'), 'read_file, list_dir');
    await tester.tap(find.byKey(const Key('mcp-wizard-save')));
    await tester.pumpAndSettle();

    expect(holder, hasLength(1));
    final body = holder.first!;
    expect(body['id'], 'local-tools');
    expect(body['type'], 'stdio');
    expect(body['command'], 'npx');
    expect(body['args'], ['-y', 'server-filesystem']);
    expect(body['allow'], ['read_file', 'list_dir']);
    expect(body['enabled'], isTrue);
  });

  testWidgets('http: alihkan tipe -> url wajib; secret header diteruskan',
      (tester) async {
    final holder = await openWizard(tester);
    await tester.tap(find.byKey(const Key('mcp-wizard-type')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remote (HTTP)'));
    await tester.pumpAndSettle();

    await enterText(tester, const Key('mcp-wizard-id'), 'remote');
    await enterText(tester, const Key('mcp-wizard-allow'), 'search');

    // URL kosong -> error client-side.
    await tester.tap(find.byKey(const Key('mcp-wizard-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mcp-wizard-error')), findsOneWidget);
    expect(holder, isEmpty);

    await enterText(tester, const Key('mcp-wizard-url'), 'https://mcp.example.com');
    await enterText(
        tester, const Key('mcp-wizard-headers'), 'Authorization: Bearer ghp_x');
    await tester.tap(find.byKey(const Key('mcp-wizard-save')));
    await tester.pumpAndSettle();

    expect(holder, hasLength(1));
    final body = holder.first!;
    expect(body['type'], 'http');
    expect(body['url'], 'https://mcp.example.com');
    expect((body['headers'] as Map)['Authorization'], 'Bearer ghp_x');
  });

  testWidgets('allowlist kosong ditolak; id invalid ditolak', (tester) async {
    final holder = await openWizard(tester);
    await enterText(tester, const Key('mcp-wizard-id'), 'Bad Id');
    await enterText(tester, const Key('mcp-wizard-command'), 'npx');
    await tester.tap(find.byKey(const Key('mcp-wizard-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mcp-wizard-error')), findsOneWidget);
    expect(holder, isEmpty);

    await enterText(tester, const Key('mcp-wizard-id'), 'good-id');
    await tester.tap(find.byKey(const Key('mcp-wizard-save')));
    await tester.pumpAndSettle();
    // Masih error: allowlist kosong.
    expect(find.byKey(const Key('mcp-wizard-error')), findsOneWidget);
    expect(holder, isEmpty);
  });

  testWidgets('edit mode: prefill dari existing + SecretRef dipertahankan',
      (tester) async {
    final holder = await openWizard(
      tester,
      existing: const McpConfigEntry(
        id: 'remote',
        type: 'http',
        url: 'https://mcp.example.com',
        allow: ['search'],
        risk: 'medium',
        enabled: false,
        headers: {'Authorization': 'TIKO_MCP_REMOTE_HEADER_AUTHORIZATION'},
      ),
    );
    expect(find.text('Ubah server MCP remote'), findsOneWidget);
    expect(
      find.text('Authorization: env:TIKO_MCP_REMOTE_HEADER_AUTHORIZATION',
          findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('mcp-wizard-save')));
    await tester.pumpAndSettle();

    expect(holder, hasLength(1));
    final body = holder.first!;
    expect(body['id'], 'remote');
    expect(body['enabled'], isFalse);
    expect(body['risk'], 'medium');
    expect(
      (body['headers'] as Map)['Authorization'],
      'env:TIKO_MCP_REMOTE_HEADER_AUTHORIZATION',
    );
  });
}
