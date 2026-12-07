import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

void main() {
  group('TikoWidgetLabels: default Indonesia (fallback tanpa scope)', () {
    test('nilai default sesuai bahasa repo', () {
      const labels = TikoWidgetLabels.fallback;
      expect(labels.sendTooltip, 'Kirim');
      expect(labels.sendButton, 'Kirim');
      expect(labels.busyHint, 'Memproses…');
      expect(labels.codeCopyTooltip, 'Salin kode');
      expect(labels.codeCopied, 'Kode tersalin');
      expect(labels.imageFailed, '[gambar gagal dimuat]');
      expect(labels.videoLabel, 'Video');
      expect(labels.audioLabel, 'Audio');
      expect(labels.a2uiBuilding, contains('A2UI'));
      expect(labels.modalDefaultTitle, 'Detail');
      expect(labels.buttonDefaultLabel, 'Aksi');
      expect(labels.dateDefaultLabel, 'Waktu');
      expect(labels.dateNotSet, 'belum diatur');
    });

    test('string parameterized terformat benar', () {
      const labels = TikoWidgetLabels.fallback;
      expect(labels.imagePlaceholder('logo'), '[gambar: logo]');
      expect(labels.imagePlaceholder(''), '[gambar gagal dimuat]');
      expect(
        labels.unknownGenUiType('Widget'),
        'genui: tipe tidak dikenal (Widget)',
      );
      expect(
        labels.genUiRenderFailedMessage('schema rusak'),
        'genui: spesifikasi tidak dapat dirender (schema rusak)',
      );
      expect(
        labels.genUiRenderFailedMessage(),
        'genui: spesifikasi tidak dapat dirender',
      );
      expect(
        labels.a2uiRenderFailedMessage('pesan tidak valid'),
        'a2ui: surface tidak dapat dirender (pesan tidak valid)',
      );
      expect(
        labels.a2uiRenderFailedMessage(),
        'a2ui: surface tidak dapat dirender',
      );
      expect(labels.a2uiError('surface tanpa root'), 'a2ui: surface tanpa root');
      expect(
        labels.unsupportedA2uiComponent('Gauge'),
        'komponen tidak didukung (Gauge)',
      );
      expect(labels.fieldRequired('Nama'), 'Nama wajib diisi');
      expect(labels.choiceRequired('Bahasa'), 'Bahasa wajib dipilih');
      expect(labels.mustBeNumber('Umur'), 'Umur harus angka');
    });
  });

  group('TikoWidgetLabels: widget membaca scope host', () {
    testWidgets('tanpa scope: TikoChatInterface memakai fallback', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TikoChatInterface(
              messages: const [],
              busy: true,
              onSend: (_) {},
            ),
          ),
        ),
      );
      expect(find.text('Memproses…'), findsOneWidget);
    });

    testWidgets('dengan scope: host menimpa label bahasa lain', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TikoWidgetLabelsScope(
            labels: const TikoWidgetLabels(
              sendTooltip: 'Send',
              sendButton: 'Send',
              busyHint: 'Working…',
            ),
            child: Scaffold(
              body: TikoChatInterface(
                messages: const [],
                busy: true,
                onSend: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('Working…'), findsOneWidget);
      final iconButton = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.send),
      );
      expect(iconButton.tooltip, 'Send');
    });

    testWidgets('dengan scope: label host terbaca dari context turunan', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TikoWidgetLabelsScope(
            labels: const TikoWidgetLabels(sendButton: 'Submit'),
            child: const Scaffold(body: SizedBox()),
          ),
        ),
      );
      expect(
        TikoWidgetLabels.of(tester.element(find.byType(Scaffold))).sendButton,
        'Submit',
      );
    });
  });
}
