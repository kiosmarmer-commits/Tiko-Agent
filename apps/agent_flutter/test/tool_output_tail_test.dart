import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/ui/tool_output_tail.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(Widget child) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('id'),
      home: Scaffold(body: child),
    );

/// docs/115: ekor output tool — widget lipat 2 baris, ketuk untuk buka
/// penuh (dapat diseleksi); model run step mem-parsing `output_tail`
/// fail-open.
void main() {
  testWidgets('ToolOutputTail: dilipat lalu terbuka saat diketuk', (
    tester,
  ) async {
    final tail = '${'baris\n' * 6}AKHIR';
    await tester.pumpWidget(_wrap(ToolOutputTail(tail: tail)));
    await tester.pumpAndSettle();

    // Dilipat: state crossfade showFirst (SelectableText offstage —
    // AnimatedCrossFade mempertahankan kedua child di tree).
    var fade = tester.widget<AnimatedCrossFade>(
      find.byType(AnimatedCrossFade),
    );
    expect(fade.crossFadeState, CrossFadeState.showFirst);
    final collapsed = tester.widget<Text>(find.byType(Text).first);
    expect(collapsed.maxLines, 2);
    expect(collapsed.overflow, TextOverflow.ellipsis);

    await tester.tap(find.byType(ToolOutputTail));
    await tester.pumpAndSettle();
    fade = tester.widget<AnimatedCrossFade>(find.byType(AnimatedCrossFade));
    expect(fade.crossFadeState, CrossFadeState.showSecond);
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      tail,
    );
  });

  /// docs/118: teks lipat kini bisa diaktifkan dari keyboard — fokus ke
  /// widget lalu tekan Enter harus membuka penuh, tanpa sentuhan mouse.
  testWidgets('ToolOutputTail: aktivasi keyboard (Enter) membuka penuh', (
    tester,
  ) async {
    final tail = '${'baris\\n' * 6}AKHIR';
    await tester.pumpWidget(_wrap(ToolOutputTail(tail: tail)));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    final fade = tester.widget<AnimatedCrossFade>(
      find.byType(AnimatedCrossFade),
    );
    expect(fade.crossFadeState, CrossFadeState.showSecond);
  });

  test('RunStepEntry.fromMap mem-parsing output_tail (fail-open null)', () {
    final withTail = RunStepEntry.fromMap({
      'tool': 'read_file',
      'verdict': 'allowed',
      'is_error': false,
      'duration_ms': 5,
      'at': '2026-12-16T00:00:00Z',
      'output_tail': 'isi ekor',
    });
    expect(withTail.outputTail, 'isi ekor');

    final withoutTail = RunStepEntry.fromMap({
      'tool': 'datetime',
      'verdict': 'allowed',
      'is_error': false,
      'duration_ms': 1,
      'at': '2026-12-16T00:00:00Z',
    });
    expect(withoutTail.outputTail, isNull);
  });
}
