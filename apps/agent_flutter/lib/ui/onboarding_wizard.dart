import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import '../ui/capability_status_view.dart';
import '../ui/provider_config_wizard.dart';
import '../ui/shortcut_cheatsheet.dart';
import '../ui/theme.dart';

/// P0.3 (Fase F): wizard onboarding first-run — menjelaskan arsitektur
/// daemon + default provider `mock` (jawaban sintetis untuk pengembangan)
/// dan menampilkan status kapabilitas riil dari `GET /v1/capabilities`.
/// Muncul sekali setelah koneksi pertama berhasil; selesai → flag
/// `ui.onboardingDone` disimpan.
///
/// GUI-P0: langkah opsional "Hubungkan provider AI" (hanya bila
/// [onSetupProvider] tersedia) membuka wizard provider — bisa dilewati.
///
/// UIUX-NEWUSER: [onStartChat] bila tersedia menambah CTA "Kirim pesan
/// pertama" pada langkah terakhir — wizard berakhir dengan aksi nyata
/// (prefill composer chat dengan prompt intro) alih-alih sekadar tutup.
Future<void> maybeShowOnboardingWizard(
  BuildContext context, {
  required bool onboardingDone,
  required CapabilitySnapshot? caps,
  required Future<void> Function() onComplete,
  Future<Map<String, dynamic>?> Function(Map<String, dynamic> body)?
  onSetupProvider,
  List<ProviderPresetInfo> presets = const [],
  Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  onTestProvider,
  Future<void> Function(String prompt)? onStartChat,
}) async {
  if (onboardingDone || caps == null) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => _OnboardingWizard(
      caps: caps,
      onComplete: onComplete,
      onSetupProvider: onSetupProvider,
      presets: presets,
      onTestProvider: onTestProvider,
      onStartChat: onStartChat,
    ),
  );
}

class _OnboardingWizard extends StatefulWidget {
  const _OnboardingWizard({
    required this.caps,
    required this.onComplete,
    this.onSetupProvider,
    this.presets = const [],
    this.onTestProvider,
    this.onStartChat,
  });

  final CapabilitySnapshot caps;
  final Future<void> Function() onComplete;
  final Future<Map<String, dynamic>?> Function(Map<String, dynamic> body)?
  onSetupProvider;
  final List<ProviderPresetInfo> presets;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  onTestProvider;
  final Future<void> Function(String prompt)? onStartChat;

  @override
  State<_OnboardingWizard> createState() => _OnboardingWizardState();
}

class _OnboardingWizardState extends State<_OnboardingWizard> {
  int _step = 0;

  bool get _hasProviderStep =>
      widget.onSetupProvider != null && widget.onTestProvider != null;

  int get _lastStep => _hasProviderStep ? 3 : 2;

  Future<void> _openProviderSetup() async {
    final setup = widget.onSetupProvider;
    final test = widget.onTestProvider;
    if (setup == null || test == null) return;
    final body = await showProviderConfigWizard(
      context,
      presets: widget.presets,
      onTest: test,
    );
    if (body == null) return;
    await setup(body);
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    // UI-UX (docs/112): pergantian langkah wizard kini crossfade (sebelumnya
    // swap instan) + dots progres langkah di bawah judul.
    final reduceMotion = prefersReducedMotion(context);
    final lastStep = _lastStep;
    return AlertDialog(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnimatedSwitcher(
            duration: reduceMotion ? Duration.zero : TikoMotion.durationSm,
            transitionBuilder: (child, animation) =>
                FadeTransition(opacity: animation, child: child),
            child: Text(switch (_step) {
              0 => loc.onboardingWelcomeTitle,
              1 => loc.onboardingMockTitle,
              2 => loc.onboardingProviderTitle,
              _ => loc.onboardingFinishTitle,
            }, key: ValueKey(_step)),
          ),
          const SizedBox(height: 8),
          Semantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i <= lastStep; i++)
                  AnimatedContainer(
                    duration: reduceMotion
                        ? Duration.zero
                        : TikoMotion.durationSm,
                    curve: TikoMotion.easeOut,
                    width: i == _step ? 18 : 6,
                    height: 6,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: i == _step
                          ? context.simpulAccent
                          : context.simpulBorder,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: AnimatedSwitcher(
          duration: reduceMotion ? Duration.zero : TikoMotion.durationSm,
          transitionBuilder: (child, animation) =>
              FadeTransition(opacity: animation, child: child),
          child: KeyedSubtree(
            key: ValueKey('onboarding-body-$_step'),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(switch (_step) {
                  0 => loc.onboardingWelcomeBody,
                  1 =>
                    widget.caps.defaultProviderMock
                        ? loc.onboardingMockBodyDegraded
                        : loc.onboardingMockBody,
                  2 => loc.onboardingProviderBody,
                  _ => loc.onboardingFinishBody,
                }),
                const SizedBox(height: 12),
                if (_step >= 1 && _step != 2)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: context.simpulPanel,
                      borderRadius: BorderRadius.circular(
                        SimpulTheme.radiusSmall,
                      ),
                      border: Border.all(color: context.simpulBorder),
                    ),
                    child: CapabilityStatusSection(snapshot: widget.caps),
                  ),
                if (_step == 2 && _hasProviderStep)
                  Align(
                    alignment: Alignment.center,
                    child: FilledButton.icon(
                      key: const Key('onboarding-provider-setup'),
                      onPressed: _openProviderSetup,
                      icon: const Icon(Icons.key),
                      label: Text(loc.onboardingProviderSetup),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (_step > 0)
          TextButton(
            onPressed: () => setState(() => _step -= 1),
            child: Text(loc.onboardingBack),
          ),
        if (_step == 2 && _hasProviderStep)
          TextButton(
            onPressed: () => setState(() => _step = 3),
            child: Text(
              widget.caps.defaultProviderMock
                  ? loc.onboardingProviderDemo
                  : loc.onboardingProviderSkip,
            ),
          ),
        if (_step == _lastStep && widget.onStartChat != null) ...[
          FilledButton.tonal(
            key: const Key('onboarding-first-message'),
            onPressed: () async {
              final startChat = widget.onStartChat;
              if (startChat == null) return;
              final navigator = Navigator.of(context);
              await widget.onComplete();
              if (!mounted) return;
              navigator.pop();
              await startChat(loc.onboardingIntroPrompt);
            },
            child: Text(loc.onboardingFirstMessage),
          ),
          TextButton(
            key: const Key('onboarding-shortcuts'),
            onPressed: () => showShortcutCheatSheet(context),
            child: Text(loc.shortcutsTitle),
          ),
        ],
        FilledButton(
          onPressed: () async {
            if (_step < _lastStep) {
              setState(() => _step += 1);
              return;
            }
            final navigator = Navigator.of(context);
            await widget.onComplete();
            if (!mounted) return;
            navigator.pop();
          },
          child: Text(
            _step < _lastStep ? loc.onboardingNext : loc.onboardingDone,
          ),
        ),
      ],
    );
  }
}
