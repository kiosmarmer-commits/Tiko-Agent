import 'package:agent_flutter/data/models.dart';
import "dart:async";
import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/ui/capability_status_view.dart';
import 'package:agent_flutter/ui/estop_card.dart';
import 'package:agent_flutter/ui/onboarding_wizard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

Widget _wrapL10n(Widget child, {bool disableAnimations = false}) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('id'),
      home: disableAnimations
          ? MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Scaffold(body: child),
            )
          : Scaffold(body: child),
    );

void main() {
  group('UI-UX docs/112: StatusDot, E-Stop, onboarding', () {
    testWidgets('StatusDot: warna melunak saat status berganti', (tester) async {
      await tester.pumpWidget(_wrapL10n(const StatusDot(
        color: Color(0xFF00FF00),
      )));
      await tester.pump();
      var dot = tester.firstWidget<AnimatedContainer>(
          find.byType(AnimatedContainer));
      expect((dot.decoration as BoxDecoration).color, const Color(0xFF00FF00));

      await tester.pumpWidget(_wrapL10n(const StatusDot(
        color: Color(0xFFFF0000),
      )));
      await tester.pump(const Duration(milliseconds: 80));
      dot = tester.firstWidget<AnimatedContainer>(
          find.byType(AnimatedContainer));
      // Di tengah transisi: target sudah diterapkan pada widget baru.
      expect((dot.decoration as BoxDecoration).color, const Color(0xFFFF0000));
    });

    testWidgets('CapabilityStatusView: dot StatusDot per grup', (tester) async {
      const snapshot = CapabilitySnapshot(
        groups: [
          CapabilityGroup(id: 'a', label: 'Alpha', status: 'ok'),
          CapabilityGroup(id: 'b', label: 'Beta', status: 'degraded'),
        ],
      );
      await tester.pumpWidget(_wrapL10n(
          CapabilityStatusSection(snapshot: snapshot)));
      await tester.pump();
      expect(find.byType(StatusDot), findsNWidgets(2));
    });

    testWidgets('E-Stop: ikon morph saat engaged↔released', (tester) async {
      await tester.pumpWidget(_wrapL10n(const EstopCard(
        snapshot: EstopSnapshot(engaged: false),
      )));
      await tester.pump();
      expect(find.byIcon(Icons.verified_outlined), findsOneWidget);

      await tester.pumpWidget(_wrapL10n(const EstopCard(
        snapshot: EstopSnapshot(engaged: true, reason: 'insiden'),
      )));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.byIcon(Icons.report), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('Onboarding: dots progres ikut langkah', (tester) async {
      final caps = CapabilitySnapshot(
        defaultProviderMock: true,
        groups: const [
          CapabilityGroup(id: 'a', label: 'Alpha', status: 'ok'),
        ],
      );
      late BuildContext captured;
      await tester.pumpWidget(_wrapL10n(Builder(builder: (context) {
        captured = context;
        return const SizedBox.shrink();
      })));
      final future =
          maybeShowOnboardingWizard(captured, onboardingDone: false, caps: caps,
              onComplete: () async {});
      await tester.pumpAndSettle();
      unawaited(future);

      // Langkah 0 dari total 3 langkah (tanpa provider step): dot aktif 18px.
      final dots = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(AnimatedContainer),
      );
      expect(dots, findsNWidgets(3));

      await tester.tap(find.text('Lanjut'));
      await tester.pumpAndSettle();
      // Langkah 1: konten crossfade sudah berganti (belum langkah provider).
      expect(find.text('Lanjut'), findsOneWidget);
    });
  });
}
