import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';
import '../l10n/loc.dart';
import 'theme.dart';

/// Cheat-sheet shortcut keyboard (discoverability): diakses dari command
/// palette (aksi "Shortcut keyboard") atau Shift+/ di layar utama.
///
/// Daftar harus sinkron dengan [GlobalShortcuts] dan binding composer —
/// ini sumber dokumentasi user-facing, bukan sumber perilaku.
class ShortcutRow {
  const ShortcutRow(this.keys, this.description);
  final String keys;
  final String description;
}

List<ShortcutRow> shortcutRows(AppLocalizations loc) => [
      ShortcutRow('Ctrl/Cmd+K, Ctrl/Cmd+P', loc.paletteHint),
      ShortcutRow('Ctrl/Cmd+N', loc.shortcutNewChat),
      ShortcutRow('Ctrl/Cmd+H', loc.shortcutOpenHistory),
      ShortcutRow('Ctrl/Cmd+Alt+\u2191 / \u2193', loc.shortcutSwitchSession),
      ShortcutRow('Enter / Shift+Enter', loc.shortcutComposer),
      ShortcutRow('Esc', loc.shortcutEscape),
    ];

Future<void> showShortcutCheatSheet(BuildContext context) {
  final loc = locOf(context);
  return showDialog<void>(
    context: context,
    builder: (_) => SimpleDialog(
      title: Text(loc.shortcutsTitle),
      backgroundColor: context.simpulPanel,
      children: [
        for (final row in shortcutRows(loc))
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
            child: Semantics(
              label: '${row.keys}: ${row.description}',
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: context.simpulSurfaceHover,
                      borderRadius:
                          BorderRadius.circular(SimpulTheme.radiusSmall),
                      border: Border.all(color: context.simpulBorder),
                    ),
                    child: Text(
                      row.keys,
                      style: const TextStyle(
                        fontFeatures: [],
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(row.description)),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}
