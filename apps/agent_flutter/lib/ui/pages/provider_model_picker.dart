import 'package:flutter/material.dart';

import '../../data/agent_repository.dart';
import '../../l10n/loc.dart';
import '../result_snack.dart';

/// Bottom sheet katalog provider+model tergrup dari discovery SEMUA provider
/// (endpoint `GET /v1/providers/models`). Memilih satu model otomatis memasang
/// override provider+model untuk sesi — user tidak perlu mengisi manual.
/// Opsi "default" di bagian atas melepas override sesi.
Future<void> showProviderModelPicker(
  BuildContext context,
  AgentRepository repo,
  String sessionKey, {
  String? currentProvider,
}) async {
  final loc = locOf(context);
  Map<String, dynamic> catalog;
  try {
    catalog = await repo.allProviderModels();
  } catch (e) {
    if (context.mounted) {
      showStatusSnack(context, ok: false, message: '$e');
    }
    return;
  }
  final providers = (catalog['providers'] as Map?) ?? const {};
  if (!context.mounted) return;
  final picked = await showModalBottomSheet<(String, String)?>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              loc.pickProviderModelTitle,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ListTile(
            key: const Key('pick-provider-default'),
            dense: true,
            leading: const Icon(Icons.close, size: 18),
            title: Text(loc.providerDefaultTag),
            onTap: () =>
                Navigator.of(sheetContext).pop(('default', '')),
          ),
          for (final entry in providers.entries) ...[
            if (entry.value is Map &&
                ((entry.value as Map)['models'] as List? ?? const [])
                    .isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                  entry.key,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              for (final m
                  in (entry.value as Map)['models'] as List)
                ListTile(
                  key: Key('pick-model-${entry.key}-$m'),
                  dense: true,
                  leading: entry.key == currentProvider
                      ? const Icon(Icons.check_circle, size: 16)
                      : null,
                  title: Text('$m', style: const TextStyle(fontSize: 13)),
                  onTap: () => Navigator.of(sheetContext)
                      .pop((entry.key, '$m')),
                ),
            ],
          ],
        ],
      ),
    ),
  );
  if (picked == null || !context.mounted) return;
  if (picked.$1 == 'default') {
    final ok = await repo.setSessionProvider(sessionKey, 'default');
    if (!context.mounted) return;
    if (!ok) {
      showStatusSnack(
        context,
        ok: false,
        message: locOf(context).providerNotFound('default'),
      );
    }
    return;
  }
  final ok = await repo.setSessionProvider(
    sessionKey,
    picked.$1,
    model: picked.$2,
  );
  if (!context.mounted) return;
  if (!ok) {
    showStatusSnack(
      context,
      ok: false,
      message: locOf(context).providerNotFound(picked.$1),
    );
  } else {
    showStatusSnack(
      context,
      ok: true,
      message: locOf(context).providerSwitched(picked.$1, picked.$2),
    );
  }
}
