import 'package:flutter/material.dart';

import '../l10n/loc.dart';
import 'theme.dart';

/// C3 Chat-UX: kartu ringkas file yang disentuh tool turn aktif — pola
/// review-before-apply (serupa kartu file/diff Cursor). Tombol "Lihat"
/// membuka isi file di panel chat; "Diff" membuka perbandingan vs `.bak`
/// bila ada. Kartu hanya tampil bila data file tersedia dari turn; sumber
/// otomatisnya menyusul di C4 (WS frames dari tool trace).

class FileCard extends StatelessWidget {
  const FileCard({
    super.key,
    required this.path,
    required this.changed,
    this.onOpen,
    this.onOpenDiff,
  });

  final String path;
  final bool changed;
  final VoidCallback? onOpen;
  final VoidCallback? onOpenDiff;

  @override
  Widget build(BuildContext context) {
    final safePath = path.trim();
    if (safePath.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
        border: Border.all(color: context.simpulBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            changed
                ? Icons.difference_outlined
                : Icons.insert_drive_file_outlined,
            size: 16,
            color: changed ? context.simpulWarn : context.simpulMuted,
          ),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: Text(
              safePath,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            ),
          ),
          if (changed)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Text(
                locOf(context).fileChanged,
                style: TextStyle(fontSize: 10, color: context.simpulWarn),
              ),
            ),
          if (onOpen != null)
            IconButton(
              tooltip: locOf(context).openFileInPanel,
              icon: const Icon(Icons.visibility_outlined, size: 16),
              onPressed: onOpen,
            ),
          if (onOpenDiff != null)
            IconButton(
              tooltip: locOf(context).viewDiffBackup,
              icon: const Icon(Icons.difference_outlined, size: 16),
              onPressed: onOpenDiff,
            ),
        ],
      ),
    );
  }
}
