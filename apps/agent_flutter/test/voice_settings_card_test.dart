import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/ui/voice_settings_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('menampilkan katalog provider dan provider aktif', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VoiceSettingsCard(
            providers: [
              TtsProviderInfo(
                id: 'edge-tts',
                label: 'Edge TTS',
                kind: 'command',
                requiresApiKey: false,
                active: true,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Edge TTS'), findsOneWidget);
    expect(find.text('edge-tts · command'), findsOneWidget);
    expect(find.text('aktif'), findsOneWidget);
  });
}
