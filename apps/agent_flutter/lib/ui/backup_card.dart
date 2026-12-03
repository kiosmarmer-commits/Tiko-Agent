
import 'package:flutter/material.dart';

import '../l10n/loc.dart';
import '../ui/theme.dart';

/// Kartu backup/export settings (GUI-P2): tombol buat snapshot config +
/// daftar backup terakhir. Snapshot berisi YAML config + meta revisi + nama
/// env channel — **tanpa nilai secret** (gateway.env tidak disertakan).
class BackupCard extends StatefulWidget {
  const BackupCard({
    super.key,
    required this.onExport,
  });

  final Future<Map<String, dynamic>> Function() onExport;

  @override
  State<BackupCard> createState() => _BackupCardState();
}

class _BackupCardState extends State<BackupCard> {
  bool _busy = false;
  String? _lastPath;
  List<String> _backups = const [];
  String? _error;

  Future<void> _export() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.onExport();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _lastPath = '${result['path'] ?? ''}';
        _backups = [
          for (final b in result['backups'] as List? ?? const []) '$b',
        ];
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$err';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return Container(
      key: const Key('backup-card'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
        border: Border.all(color: context.simpulBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            loc.backupHelp,
            style: TextStyle(color: context.simpulMuted, fontSize: 12),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              FilledButton.icon(
                key: const Key('backup-export'),
                onPressed: _busy ? null : _export,
                icon: _busy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child:
                            CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.save_alt, size: 16),
                label: Text(loc.backupButton),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  loc.backupExcludedNote,
                  style: TextStyle(
                      color: context.simpulMuted, fontSize: 11),
                ),
              ),
            ],
          ),
          if (_lastPath != null && _lastPath!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.check_circle,
                    size: 14, color: context.simpulSuccess),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    key: const Key('backup-last-path'),
                    loc.backupCreated(_lastPath!),
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ],
          if (_backups.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              loc.backupListTitle(_backups.length),
              style: const TextStyle(
                  fontWeight: FontWeight.w600, fontSize: 12),
            ),
            const SizedBox(height: 4),
            for (final b in _backups.take(5))
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(
                  children: [
                    Icon(Icons.description,
                        size: 13, color: context.simpulMuted),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(b,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: context.simpulMuted, fontSize: 11)),
                    ),
                  ],
                ),
              ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              loc.backupFailed(_error!),
              style: TextStyle(color: context.simpulDanger, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}
