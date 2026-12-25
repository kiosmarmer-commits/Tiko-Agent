import 'package:flutter/material.dart';

import 'activity_glyph.dart';
import 'activity_motion.dart';
import 'tool_activity_kind.dart';

/// Status satu langkah tool pada timeline (AV-030). Nilainya sama dengan
/// `status` pada `lastTurnTrace`: running, complete, failed, interrupted.
enum TraceStepStatus { running, complete, failed, interrupted }

/// Model tampilan satu baris timeline. BUKAN model domain: strip membuatnya
/// dari entri `lastTurnTrace` memakai `_friendlyToolName` dan `_clipPath` yang
/// sudah ada, sehingga widget ini tidak menduplikasi logika tersebut.
class TraceStep {
  const TraceStep({
    required this.id,
    required this.label,
    required this.kind,
    required this.status,
    this.path,
    this.durationMs,
  });

  /// Kunci stabil agar baris yang sudah ada tidak beranimasi ulang.
  final String id;

  /// Nama ramah tool (mis. "Read File"); WAJIB tetap karena test mencarinya.
  final String label;
  final ToolActivityKind kind;
  final TraceStepStatus status;

  /// Path yang sudah dipotong pemanggil. Tampil mono 10 px, maks 140 px.
  final String? path;

  /// Ditampilkan sebagai "NNN ms" hanya bila lebih dari 0.
  final int? durationMs;
}

/// Timeline langkah tool (AV-030..032): terbaru di atas, maksimal [maxItems].
///
/// [steps] diberikan berurutan kronologis (lama ke baru), sama seperti
/// `lastTurnTrace`; widget membaliknya dan mengambil [maxItems] teratas.
class LiveTraceTimeline extends StatelessWidget {
  const LiveTraceTimeline({
    super.key,
    required this.steps,
    this.maxItems = 4,
    this.animate,
    this.accentColor,
    this.mutedColor,
    this.dangerColor,
    this.warnColor,
  });

  final List<TraceStep> steps;
  final int maxItems;

  /// Null = ikuti `MediaQuery.disableAnimationsOf`.
  final bool? animate;
  final Color? accentColor;
  final Color? mutedColor;
  final Color? dangerColor;
  final Color? warnColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final animated = animate ?? !MediaQuery.disableAnimationsOf(context);
    final visible = steps.reversed.take(maxItems).toList();
    return Column(
      key: const ValueKey('av-timeline'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final step in visible)
          KeyedSubtree(
            key: ValueKey('av-step-${step.id}'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: _TraceRow(
                step: step,
                animate: animated,
                accent: accentColor ?? scheme.primary,
                muted: mutedColor ?? scheme.onSurfaceVariant,
                danger: dangerColor ?? scheme.error,
                warn: warnColor ?? scheme.tertiary,
              ),
            ),
          ),
      ],
    );
  }
}

class _TraceRow extends StatelessWidget {
  const _TraceRow({
    required this.step,
    required this.animate,
    required this.accent,
    required this.muted,
    required this.danger,
    required this.warn,
  });

  final TraceStep step;
  final bool animate;
  final Color accent;
  final Color muted;
  final Color danger;
  final Color warn;

  @override
  Widget build(BuildContext context) {
    final Widget leading = switch (step.status) {
      TraceStepStatus.running =>
        ActivityGlyph(step.kind, size: 16, color: accent, animate: animate),
      TraceStepStatus.complete => _AnimatedCheck(color: muted, animate: animate),
      TraceStepStatus.failed =>
        Icon(Icons.error_outline, size: 16, color: danger),
      TraceStepStatus.interrupted =>
        Icon(Icons.pause_circle_outline, size: 16, color: warn),
    };
    final labelColor = switch (step.status) {
      TraceStepStatus.running => accent,
      TraceStepStatus.failed => danger,
      _ => muted,
    };
    final path = step.path;
    final durationMs = step.durationMs;

    final row = Row(
      children: [
        SizedBox(width: 16, height: 16, child: leading),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            step.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: labelColor),
          ),
        ),
        if (path != null && path.isNotEmpty) ...[
          const SizedBox(width: 4),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Text(
                path,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 10,
                  color: muted,
                ),
              ),
            ),
          ),
        ],
        const Spacer(),
        if (durationMs != null && durationMs > 0)
          Text(
            '$durationMs ms',
            style: TextStyle(fontSize: 11, color: muted),
          ),
      ],
    );

    if (!animate) return row;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: ActivityMotion.stepEnter,
      curve: Curves.easeOutCubic,
      child: row,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - value)),
          child: child,
        ),
      ),
    );
  }
}

/// Centang langkah selesai (AV-032): path (7,12) (10.5,15.5) (17,8.5) di kotak
/// 24, tergambar dalam [ActivityMotion.check].
class _AnimatedCheck extends StatelessWidget {
  const _AnimatedCheck({required this.color, required this.animate});

  final Color color;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    if (!animate) {
      return CustomPaint(
        size: const Size.square(16),
        painter: _CheckPainter(1, color),
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: ActivityMotion.check,
      curve: Curves.easeOut,
      builder: (context, value, _) => CustomPaint(
        size: const Size.square(16),
        painter: _CheckPainter(value, color),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  const _CheckPainter(this.progress, this.color);

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 24;
    canvas.save();
    canvas.scale(scale, scale);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final check = Path()
      ..moveTo(7, 12)
      ..lineTo(10.5, 15.5)
      ..lineTo(17, 8.5);
    final metric = check.computeMetrics().first;
    canvas.drawPath(metric.extractPath(0, metric.length * progress), paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CheckPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
