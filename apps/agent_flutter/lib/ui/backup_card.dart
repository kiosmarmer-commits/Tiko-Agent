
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
    this.onBackups,
    this.onRestore,
  });

  final Future<Map<String, dynamic>> Function() onExport;

  /// GUI-P4 lanjutan: daftar backup tersedia (opsional — tombol restore
  /// disembunyikan bila null).
  final Future<List<String>> Function()? onBackups;

  /// GUI-P4 lanjutan: restore config dari nama backup terpilih.
  final Future<Map<String, dynamic>> Function(String name)? onRestore;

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

  Future<void> _openRestore() async {
    final onBackups = widget.onBackups;
    final onRestore = widget.onRestore;
    if (onBackups == null || onRestore == null) return;
    final loc = locOf(context);
    final messenger = ScaffoldMessenger.of(context);
    List<String> backups;
    try {
      backups = await onBackups();
    } catch (err) {
      messenger.showSnackBar(
        SnackBar(content: Text(loc.backupRestoreListFailed('$err'))),
      );
      return;
    }
    if (!mounted) return;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RestoreDialog(backups: backups),
    );
    if (name == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await onRestore(name);
      if (!mounted) return;
      setState(() => _busy = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(loc.backupRestored(
            '${result['restored_from'] ?? name}',
            '${result['revision'] ?? '-'}',
          )),
        ),
      );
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
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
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
              if (widget.onRestore != null)
                OutlinedButton.icon(
                  key: const Key('backup-restore'),
                  onPressed: _busy ? null : _openRestore,
                  icon: const Icon(Icons.restore, size: 16),
                  label: Text(loc.backupRestoreButton),
                ),
              Text(
                loc.backupExcludedNote,
                style: TextStyle(
                    color: context.simpulMuted, fontSize: 11),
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

/// Dialog restore (GUI-P4 lanjutan): pilih snapshot backup dari daftar
/// yang diambil daemon, lalu konfirmasi sebelum restore.
class _RestoreDialog extends StatefulWidget {
  const _RestoreDialog({required this.backups});

  final List<String> backups;

  @override
  State<_RestoreDialog> createState() => _RestoreDialogState();
}

class _RestoreDialogState extends State<_RestoreDialog> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return AlertDialog(
      title: Text(loc.backupRestoreTitle),
      content: SizedBox(
        width: 360,
        child: widget.backups.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  key: const Key('backup-restore-empty'),
                  loc.backupRestoreEmpty,
                  style: TextStyle(
                      color: context.simpulMuted, fontSize: 13),
                ),
              )
            : ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: SingleChildScrollView(
                  child: RadioGroup<String>(
                    groupValue: _selected,
                    onChanged: (v) => setState(() => _selected = v),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final b in widget.backups)
                          RadioListTile<String>(
                            key: Key('backup-restore-option-$b'),
                            value: b,
                            dense: true,
                            title: Text(
                              b,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
      actions: [
        TextButton(
          key: const Key('backup-restore-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(loc.cancel),
        ),
        FilledButton(
          key: const Key('backup-restore-confirm'),
          onPressed:
              _selected == null ? null : () => Navigator.of(context).pop(_selected),
          child: Text(loc.backupRestoreButton),
        ),
      ],
    );
  }
}
