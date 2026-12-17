import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/artifact_saver.dart';
import '../l10n/loc.dart';
import '../ui/theme.dart';

/// Kartu backup/restore settings + data (GUI-P2/P4): tombol buat snapshot
/// config & data, tombol restore dengan dialog pilih snapshot. Snapshot
/// config berisi YAML + meta revisi — **tanpa nilai secret** (gateway.env
/// tidak disertakan). Snapshot data memuat sesi + memori + jobs.
class BackupCard extends StatefulWidget {
  const BackupCard({
    super.key,
    required this.onExport,
    this.onBackups,
    this.onRestore,
    this.onDataExport,
    this.onRestoreData,
    this.onDownload,
  });

  final Future<Map<String, dynamic>> Function() onExport;

  /// GUI-P4 lanjutan: daftar backup tersedia (opsional — tombol restore
  /// disembunyikan bila null): {backups: [nama], details: [meta]}.
  final Future<Map<String, dynamic>> Function()? onBackups;

  /// GUI-P4 lanjutan: restore config dari nama backup terpilih; [sections]
  /// kosong/null = restore penuh, bila diisi hanya section itu yang ditimpa.
  final Future<Map<String, dynamic>> Function(
          String name, List<String>? sections)?
      onRestore;

  /// GUI-P4 lanjutan: backup data pengguna (sesi + memori + jobs).
  final Future<Map<String, dynamic>> Function()? onDataExport;

  /// GUI-P4 lanjutan: restore data pengguna dari snapshot data-*.json.
  final Future<Map<String, dynamic>> Function(String name)? onRestoreData;

  /// GUI-P4 lanjutan: unduh isi snapshot (config atau data) ke perangkat —
  /// kembalikan {content_base64, size_bytes} untuk disimpan lokal.
  final Future<Map<String, dynamic>> Function(String name)? onDownload;

  @override
  State<BackupCard> createState() => _BackupCardState();
}

class _BackupCardState extends State<BackupCard> {
  bool _busy = false;
  String? _lastPath;
  List<String> _backups = const [];
  String? _error;

  Future<void> _export() => _run(() => widget.onExport());
  Future<void> _exportData() => _run(() async {
        final onData = widget.onDataExport;
        if (onData == null) {
          throw StateError('backup data tidak tersedia');
        }
        return onData();
      });

  Future<void> _run(
    Future<Map<String, dynamic>> Function() action,
  ) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await action();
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
    final onRestoreData = widget.onRestoreData;
    if (onBackups == null || onRestore == null) return;
    final loc = locOf(context);
    final messenger = ScaffoldMessenger.of(context);
    Map<String, dynamic> list;
    try {
      list = await onBackups();
    } catch (err) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(loc.backupRestoreListFailed('$err')),
          action: SnackBarAction(
            label: loc.retry,
            onPressed: () => unawaited(_openRestore()),
          ),
        ),
      );
      return;
    }
    if (!mounted) return;
    final selection = await showDialog<({String name, List<String>? sections})>(
      context: context,
      builder: (_) => _RestoreDialog(
        backups: [for (final b in list['backups'] as List? ?? const []) '$b'],
        details: [
          for (final d in list['details'] as List? ?? const [])
            if (d is Map<String, dynamic>) d,
        ],
        onDownload:
            widget.onDownload == null ? null : (n) => _download(n),
      ),
    );
    if (selection == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final isData = selection.name.startsWith('data-');
      final result = isData
          ? (onRestoreData != null
              ? await onRestoreData(selection.name)
              : throw StateError('restore data tidak tersedia'))
          : await onRestore(selection.name, selection.sections);
      if (!mounted) return;
      setState(() => _busy = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(loc.backupRestored(
            '${result['restored_from'] ?? selection.name}',
            '${result['revision'] ?? result['file_count'] ?? '-'}',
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

  Future<void> _download(String name) async {
    final onDownload = widget.onDownload;
    if (onDownload == null) return;
    final loc = locOf(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await onDownload(name);
      final content = result['content_base64'];
      if (content is! String || content.isEmpty) {
        throw StateError('konten backup kosong');
      }
      final filename = 'tiko-$name';
      saveArtifactDownloaded(filename, Uint8List.fromList(base64Decode(content)));
      messenger.showSnackBar(
        SnackBar(content: Text(loc.backupDownloaded(filename))),
      );
    } catch (err) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(loc.backupDownloadFailed('$err')),
          action: SnackBarAction(
            label: loc.retry,
            onPressed: () => unawaited(_download(name)),
          ),
        ),
      );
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
              if (widget.onDataExport != null)
                OutlinedButton.icon(
                  key: const Key('backup-export-data'),
                  onPressed: _busy ? null : _exportData,
                  icon: const Icon(Icons.storage, size: 16),
                  label: Text(loc.backupDataButton),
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
                Icon(Icons.check_circle_outlined,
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

/// Dialog restore (GUI-P4 lanjutan): pilih snapshot config atau data dari
/// daftar yang diambil daemon. Untuk backup config, section top-level
/// dapat dipilih (chips) — kosong = restore penuh. Data backup direstore
/// tanpa pilihan section.
class _RestoreDialog extends StatefulWidget {
  const _RestoreDialog({
    required this.backups,
    required this.details,
    this.onDownload,
  });

  final List<String> backups;
  final List<Map<String, dynamic>> details;

  /// Unduh snapshot terpilih ke perangkat (ikon download per baris).
  final Future<void> Function(String name)? onDownload;

  @override
  State<_RestoreDialog> createState() => _RestoreDialogState();
}

class _RestoreDialogState extends State<_RestoreDialog> {
  String? _selected;
  final Set<String> _sections = {};

  Map<String, dynamic>? get _selectedDetail {
    for (final d in widget.details) {
      if (d['name'] == _selected) return d;
    }
    return null;
  }

  List<String> get _availableSections {
    final raw = _selectedDetail?['sections'];
    return [if (raw is List) for (final s in raw) '$s'];
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final isData = _selected?.startsWith('data-') ?? false;
    final sections = _availableSections;
    return AlertDialog(
      title: Text(loc.backupRestoreTitle),
      content: SizedBox(
        width: 400,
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
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 280),
                    child: SingleChildScrollView(
                      child: RadioGroup<String>(
                        groupValue: _selected,
                        onChanged: (v) =>
                            setState(() {
                              _selected = v;
                              _sections.clear();
                            }),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final b in widget.backups)
                              RadioListTile<String>(
                                key: Key('backup-restore-option-$b'),
                                value: b,
                                dense: true,
                                title: Text(
                                  b.startsWith('data-')
                                      ? loc.backupDataLabel(b)
                                      : b,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13),
                                ),
                                secondary: widget.onDownload == null
                                    ? null
                                    : IconButton(
                                        key: Key('backup-download-$b'),
                                        icon: const Icon(Icons.download,
                                            size: 18),
                                        tooltip: loc.backupDownloadTooltip,
                                        onPressed: () =>
                                            widget.onDownload!(b),
                                      ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (!isData && sections.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      loc.backupRestoreSectionsHint,
                      style: TextStyle(
                          color: context.simpulMuted, fontSize: 11),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 0,
                      children: [
                        for (final s in sections)
                          FilterChip(
                            key: Key('backup-section-$s'),
                            label: Text(s, style: const TextStyle(fontSize: 11)),
                            selected: _sections.contains(s),
                            onSelected: (on) => setState(() {
                              on ? _sections.add(s) : _sections.remove(s);
                            }),
                          ),
                      ],
                    ),
                  ],
                ],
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
          onPressed: _selected == null
              ? null
              : () => Navigator.of(context).pop((
                    name: _selected!,
                    sections: isData ? null : _sections.toList(),
                  )),
          child: Text(loc.backupRestoreButton),
        ),
      ],
    );
  }
}
