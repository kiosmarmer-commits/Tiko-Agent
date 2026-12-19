import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import 'theme.dart';

class VoiceSettingsCard extends StatelessWidget {
  const VoiceSettingsCard({
    super.key,
    required this.providers,
    this.loading = false,
    this.error,
    this.onRetry,
  });

  final List<TtsProviderInfo>? providers;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRetry;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              loc.voiceProviderCatalogHint,
              style: TextStyle(color: context.simpulMuted),
            ),
            if (loading) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
            if (error != null) ...[
              const SizedBox(height: 12),
              Text(error!, style: TextStyle(color: context.simpulDanger)),
              if (onRetry != null)
                TextButton(
                  onPressed: onRetry,
                  child: Text(loc.retry),
                ),
            ],
            if (providers == null && !loading && error == null) ...[
              const SizedBox(height: 12),
              Text(loc.voiceProviderUnavailable),
            ],
            for (final provider in providers ?? const <TtsProviderInfo>[])
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  provider.active
                      ? Icons.check_circle_outline
                      : Icons.radio_button_unchecked,
                  color: provider.active
                      ? context.simpulSuccess
                      : context.simpulMuted,
                ),
                title: Text(provider.label),
                subtitle: Text('${provider.id} · ${provider.kind}'),
                trailing: Text(
                  provider.active ? loc.mcpActive : loc.mcpInactive,
                  style: TextStyle(
                    color: provider.active
                        ? context.simpulSuccess
                        : context.simpulMuted,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
