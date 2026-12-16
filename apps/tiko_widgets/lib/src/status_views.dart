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

  /// UI-UX-03: placeholder baris ber-shimmer (skeleton) untuk daftar yang
  /// sedang dimuat — memberi umpan balik struktur konten, bukan sekadar
  /// spinner. Shimmer dibuat pure-Dart (AnimatedBuilder + LinearGradient
  /// bergeser) tanpa dependency; hormat pada "reduce motion" perangkat
  /// dengan menampilkan blok statis; pembaca layar mendapat label memuat.
  static Widget skeletonList(
    BuildContext context, {
    int rows = 5,
    double rowHeight = 56,
  }) {
    return SkeletonListView(rows: rows, rowHeight: rowHeight);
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

/// Stateful host untuk shimmer [StatusViews.skeletonList] — memegang
/// [AnimationController] dan membuangnya saat widget dilepas.
class SkeletonListView extends StatefulWidget {
  const SkeletonListView({
    super.key,
    this.rows = 5,
    this.rowHeight = 56,
  });

  final int rows;
  final double rowHeight;

  @override
  State<SkeletonListView> createState() => _SkeletonListViewState();
}

class _SkeletonListViewState extends State<SkeletonListView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    _controller.repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final base = colorScheme.surfaceContainerHighest.withValues(alpha: 0.6);
    final highlight = colorScheme.onSurface.withValues(alpha: 0.06);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      liveRegion: true,
      container: true,
      label: StatusLabels.of(context).loading,
      child: ExcludeSemantics(
        // Kolom skeleton dipagasi SingleChildScrollView non-interaktif:
        // jumlah baris bisa melebihi tinggi viewport kecil (mis. 8 baris
        // di panel pendek) — tanpa ini RenderFlex overflow saat layout.
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          child: Column(
            children: [
              for (var i = 0; i < widget.rows; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: SizedBox(
                    height: widget.rowHeight,
                    child: AnimatedBuilder(
                      animation: _controller,
                      builder: (context, _) {
                        final t = reducedMotion ? 0.25 : _controller.value;
                        return DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            gradient: LinearGradient(
                              begin: Alignment(-1 + 2 * t, 0),
                              end: Alignment(0 + 2 * t, 0),
                              colors: [base, highlight, base],
                              stops: const [0.0, 0.5, 1.0],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
