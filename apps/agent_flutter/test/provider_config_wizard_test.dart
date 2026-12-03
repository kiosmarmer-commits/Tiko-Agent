import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/ui/provider_config_wizard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Wizard provider (GUI-P0): pilih preset → isi detail → test koneksi →
/// simpan (return body upsert). Validasi client-side + API key opsional
/// saat edit.
void main() {
  final presets = [
    const ProviderPresetInfo(
      id: 'openai',
      baseUrl: 'https://api.openai.com/v1',
      defaultModel: 'gpt-4o',
    ),
    const ProviderPresetInfo(
      id: 'deepseek',
      baseUrl: 'https://api.deepseek.com/v1',
      defaultModel: 'deepseek-chat',
    ),
  ];

  /// Buka wizard; hasil `pop` dikumpulkan di [holder] (by reference) karena
  /// helper kembali saat dialog masih terbuka.
  Future<List<Map<String, dynamic>?>> openWizard(
    WidgetTester tester, {
    Future<Map<String, dynamic>> Function(Map<String, dynamic>)? onTest,
    ProviderConfigEntry? existing,
  }) async {
    final holder = <Map<String, dynamic>?>[];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () async {
                final popped = await showProviderConfigWizard(
                  context,
                  presets: presets,
                  existing: existing,
                  onTest: onTest ??
                      ((body) async =>
                          <String, dynamic>{'ok': true, 'models': 2}),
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

  Future<void> tapVisible(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  testWidgets('pilih preset → isi API key → simpan body upsert',
      (tester) async {
    final holder = await openWizard(tester);
    await tapVisible(tester, const Key('provider-preset-openai'));
    await tester.tap(find.text('Lanjut'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('provider-wizard-api-key')),
      'sk-test-123',
    );
    await tapVisible(tester, const Key('provider-wizard-test'));
    expect(
      find.byKey(const Key('provider-wizard-test-result')),
      findsOneWidget,
    );

    await tapVisible(tester, const Key('provider-wizard-save'));
    expect(holder, isNotEmpty);
    final body = holder.last!;
    expect(body['id'], 'openai');
    expect(body['type'], 'openai');
    expect(body['base_url'], 'https://api.openai.com/v1');
    expect(body['model'], 'gpt-4o');
    expect(body['api_key'], 'sk-test-123');
    expect(body['enabled'], isTrue);
  });

  testWidgets('API key wajib untuk preset ber-key', (tester) async {
    final holder = await openWizard(tester);
    await tester.tap(find.byKey(const Key('provider-preset-openai')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lanjut'));
    await tester.pumpAndSettle();
    await tapVisible(tester, const Key('provider-wizard-save'));
    expect(find.byKey(const Key('provider-wizard-error')), findsOneWidget);
    expect(holder, isEmpty);
  });

  testWidgets('preset tanpa key (ollama) bisa disimpan langsung',
      (tester) async {
    final holder = await openWizard(
      tester,
      onTest: (body) async => <String, dynamic>{'ok': true, 'skipped': true},
    );
    await tapVisible(tester, const Key('provider-preset-ollama_native'));
    await tester.tap(find.text('Lanjut'));
    await tester.pumpAndSettle();
    await tapVisible(tester, const Key('provider-wizard-save'));
    expect(holder, isNotEmpty);
    final body = holder.last!;
    expect(body['type'], 'ollama_native');
    expect(body.containsKey('api_key'), isFalse);
  });

  testWidgets('mode edit: judul memuat id, key opsional', (tester) async {
    const existing = ProviderConfigEntry(
      id: 'deepseek-utama',
      type: 'deepseek',
      model: 'deepseek-chat',
      secretEnvVar: 'TIKO_PROVIDER_DEEPSEEK-UTAMA_API_KEY',
      secretPresent: true,
    );
    final holder = await openWizard(tester, existing: existing);
    expect(find.text('Ubah provider deepseek-utama'), findsOneWidget);
    await tapVisible(tester, const Key('provider-wizard-save'));
    expect(holder, isNotEmpty);
    final body = holder.last!;
    expect(body['id'], 'deepseek-utama');
    expect(body.containsKey('api_key'), isFalse);
  });
}
