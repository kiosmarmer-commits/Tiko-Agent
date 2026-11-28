import 'package:flutter/material.dart';

/// Label status yang bisa dipasok aplikasi host via [StatusLabelsScope]
/// supaya banner StatusViews ikut terlokalisasi tanpa mengubah 40+ call site.
class StatusLabels {
  const StatusLabels({
    required this.loading,
    required this.retry,
    required this.errorPrefix,
  });

  final String loading;
  final String retry;
  final String errorPrefix;

  static const fallback = StatusLabels(
    loading: 'Memuat…',
    retry: 'Coba lagi',
    errorPrefix: 'Error',
  );

  static StatusLabels of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<StatusLabelsScope>();
    return scope?.labels ?? fallback;
  }
}

class StatusLabelsScope extends InheritedWidget {
  const StatusLabelsScope({
    super.key,
    required this.labels,
    required super.child,
  });

  final StatusLabels labels;

  @override
  bool updateShouldNotify(StatusLabelsScope oldWidget) =>
      labels != oldWidget.labels;
}

/// Komponen status bersama untuk seluruh halaman: loading, error, dan empty.
/// Dipakai agar gaya pesan, tombol retry, dan tampilan kosong konsisten
/// antarhalaman. Semua token warna berasal dari Material colorScheme supaya
/// bebas dari ketergantungan tema aplikasi dan aman untuk high contrast.
abstract final class StatusViews {
  /// Banner loading ramping berisi indikator progres + label opsional.
  /// Sertakan [Semantics] agar screen reader mengumumkan status memuat.
  static Widget loadingBanner(BuildContext context, {String? label}) {
    final resolved = label ?? StatusLabels.of(context).loading;
    return Semantics(
      liveRegion: true,
      label: resolved,
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            const ExcludeSemantics(
              child: SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ExcludeSemantics(
                child: Text(
                  resolved,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Banner error dengan ikon, pesan, dan tombol "Coba lagi" bila [onRetry]
  /// diisi. Ditandai [Semantics] liveRegion supaya screen reader membacakan
  /// pesan error seketika.
  static Widget errorBanner(
    BuildContext context,
    String message, {
    VoidCallback? onRetry,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final labels = StatusLabels.of(context);
    return Semantics(
      liveRegion: true,
      container: true,
      label: '${labels.errorPrefix}: $message',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: colorScheme.errorContainer.withValues(alpha: 0.35),
          border: Border(left: BorderSide(color: colorScheme.error, width: 3)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Icon(Icons.error_outline, size: 16, color: colorScheme.error),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ExcludeSemantics(
                child: Text(
                  message,
                  style: TextStyle(color: colorScheme.error),
                ),
              ),
            ),
            if (onRetry != null)
              TextButton(
                key: const ValueKey('status_views_retry'),
                onPressed: onRetry,
                child: Text(labels.retry),
              ),
          ],
        ),
      ),
    );
  }

  /// Tampilan kosong terpusat: ikon + pesan + detail opsional + aksi opsional.
  static Widget empty(
    BuildContext context, {
    required String message,
    String? detail,
    IconData icon = Icons.inbox_outlined,
    Widget? action,
  }) {
    final hintColor = Theme.of(context).colorScheme.onSurfaceVariant;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Icon(icon, size: 36, color: hintColor),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: hintColor),
            ),
            if (detail != null) const SizedBox(height: 6),
            if (detail != null)
              Text(
                detail,
                textAlign: TextAlign.center,
                style: TextStyle(color: hintColor, fontSize: 12),
              ),
            if (action != null) const SizedBox(height: 12),
            if (action != null) action,
          ],
        ),
      ),
    );
  }
}
