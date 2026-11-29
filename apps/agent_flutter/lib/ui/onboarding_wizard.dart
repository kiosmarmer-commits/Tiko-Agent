import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import '../ui/capability_status_view.dart';
import '../ui/theme.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

/// P0.3 (Fase F): wizard onboarding first-run — menjelaskan arsitektur
/// daemon + default provider `mock` (jawaban sintetis untuk pengembangan)
/// dan menampilkan status kapabilitas riil dari `GET /v1/capabilities`.
/// Muncul sekali setelah koneksi pertama berhasil; selesai → flag
/// `ui.onboardingDone` disimpan.
Future<void> maybeShowOnboardingWizard(
  BuildContext context, {
  required bool onboardingDone,
  required CapabilitySnapshot? caps,
  required Future<void> Function() onComplete,
}) async {
  if (onboardingDone || caps == null) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => _OnboardingWizard(
      caps: caps,
      onComplete: onComplete,
    ),
  );}

class _OnboardingWizard extends StatefulWidget {
  const _OnboardingWizard({required this.caps, required this.onComplete});

  final CapabilitySnapshot caps;
  final Future<void> Function() onComplete;

  @override
  State<_OnboardingWizard> createState() => _OnboardingWizardState();
}

class _OnboardingWizardState extends State<_OnboardingWizard> {
  int _step = 0;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return AlertDialog(
      title: Text(switch (_step) {
        0 => loc.onboardingWelcomeTitle,
        1 => loc.onboardingMockTitle,
        _ => loc.onboardingFinishTitle,
      }),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(switch (_step) {
              0 => loc.onboardingWelcomeBody,
              1 => widget.caps.defaultProviderMock
                  ? loc.onboardingMockBodyDegraded
                  : loc.onboardingMockBody,
              _ => loc.onboardingFinishBody,
            }),
            const SizedBox(height: 12),
            if (_step >= 1)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.simpulPanel,
                  borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
                  border: Border.all(color: context.simpulBorder),
                ),
                child: CapabilityStatusSection(snapshot: widget.caps),
              ),
          ],
        ),
      ),
      actions: [
        if (_step > 0)
          TextButton(
            onPressed: () => setState(() => _step -= 1),
            child: Text(loc.onboardingBack),
          ),
        FilledButton(
          onPressed: () async {
            if (_step < 2) {
              setState(() => _step += 1);
              return;
            }
            final navigator = Navigator.of(context);
            await widget.onComplete();
            if (!mounted) return;
            navigator.pop();
          },
          child: Text(_step < 2 ? loc.onboardingNext : loc.onboardingDone),
        ),
      ],
    );
  }
}
