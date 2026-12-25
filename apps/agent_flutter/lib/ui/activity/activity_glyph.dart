import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'activity_motion.dart';
import 'tool_activity_kind.dart';

/// Glyph aktivitas beranimasi (AV-020). Geometri dan gerak mengikuti tabel T-2
/// spesifikasi AV v1.1: kotak 24x24, stroke 1.8, ujung dan sambungan bulat.
///
/// Satu [AnimationController] per glyph (AV-060), dihentikan saat [animate]
/// salah atau saat `TickerMode` mati. Bila [animate] null, animasi mati ketika
/// `MediaQuery.disableAnimationsOf(context)` benar (frame statis T-2).
class ActivityGlyph extends StatefulWidget {
  const ActivityGlyph(
    this.kind, {
    super.key,
    this.size = 18,
    this.color,
    this.animate,
  });

  final ToolActivityKind kind;
  final double size;

  /// Null = warna primer tema. Pemanggil strip sebaiknya memberi aksen tema.
  final Color? color;

  /// Null = ikuti `MediaQuery.disableAnimationsOf`.
  final bool? animate;

  @override
  State<ActivityGlyph> createState() => _ActivityGlyphState();
}

class _ActivityGlyphState extends State<ActivityGlyph>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  bool _animate = true;

  /// Periode satu siklus penuh. Jenis `alternate` memakai dua kali durasi satu
  /// arah supaya gelombang segitiga dihitung di painter (tanpa `reverse`).
  static Duration _periodFor(ToolActivityKind kind) => switch (kind) {
        ToolActivityKind.fileRead => ActivityMotion.activity * 2,
        ToolActivityKind.fileWrite => ActivityMotion.activity,
        ToolActivityKind.web => ActivityMotion.activitySlow,
        ToolActivityKind.shell => ActivityMotion.caret,
        ToolActivityKind.mcp => ActivityMotion.activity,
        ToolActivityKind.memory => ActivityMotion.activity * 2,
        ToolActivityKind.approval => ActivityMotion.activitySlow * 2,
        ToolActivityKind.generic => ActivityMotion.activity * 2,
      };

  void _sync() {
    final period = _periodFor(widget.kind);
    final changed = _controller.duration != period;
    if (changed) _controller.duration = period;
    if (_animate) {
      if (changed || !_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animate = widget.animate ?? !MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(ActivityGlyph oldWidget) {
    super.didUpdateWidget(oldWidget);
    _animate = widget.animate ?? !MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox.square(
          key: ValueKey('av-glyph-${widget.kind.name}'),
          dimension: widget.size,
          child: CustomPaint(
            painter: _ActivityGlyphPainter(
              kind: widget.kind,
              color: color,
              animation: _animate ? _controller : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// Gelombang segitiga 0..1..0 dari fase 0..1.
double _tri(double phase) => phase < 0.5 ? phase * 2 : (1 - phase) * 2;

/// Bagian pecahan dari [value] (selalu 0..1).
double _wrap(double value) => value - value.floorToDouble();

/// Fraksi garis yang tergambar pada animasi fileWrite (dash 8 -> 0 -> 8).
double _writeFraction(double t) {
  if (t < 0.55) return Curves.easeOut.transform(t / 0.55);
  if (t < 0.9) return 1;
  return 1 - Curves.easeOut.transform((t - 0.9) / 0.1);
}

class _ActivityGlyphPainter extends CustomPainter {
  _ActivityGlyphPainter({
    required this.kind,
    required this.color,
    this.animation,
  }) : super(repaint: animation);

  final ToolActivityKind kind;
  final Color color;

  /// Null = frame statis (reduce-motion).
  final Animation<double>? animation;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 24;
    canvas.save();
    canvas.scale(scale, scale);

    final double? t = animation?.value;

    Paint strokePaint([double opacity = 1]) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      paint.color =
          opacity >= 1 ? color : color.withValues(alpha: color.a * opacity);
      return paint;
    }

    final stroke = strokePaint();
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    void line(double x1, double y1, double x2, double y2, [Paint? paint]) =>
        canvas.drawLine(Offset(x1, y1), Offset(x2, y2), paint ?? stroke);
    void circle(double x, double y, double radius, [Paint? paint]) =>
        canvas.drawCircle(Offset(x, y), radius, paint ?? stroke);
    void rect(double l, double t0, double r, double b, double radius) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(l, t0, r, b),
            Radius.circular(radius),
          ),
          stroke,
        );
    void path(List<Offset> points, {bool close = false, Paint? paint}) {
      final shape = Path()..moveTo(points.first.dx, points.first.dy);
      for (final point in points.skip(1)) {
        shape.lineTo(point.dx, point.dy);
      }
      if (close) shape.close();
      canvas.drawPath(shape, paint ?? stroke);
    }

    void fileOutline() {
      path(
        const [Offset(6, 3), Offset(15, 3), Offset(20, 8), Offset(20, 21), Offset(6, 21)],
        close: true,
      );
      path(const [Offset(15, 3), Offset(15, 8), Offset(20, 8)]);
    }

    switch (kind) {
      case ToolActivityKind.fileRead:
        fileOutline();
        line(9, 13, 17, 13);
        line(9, 16.5, 17, 16.5);
        final scanEase = t == null ? 0.0 : Curves.easeInOut.transform(_tri(t));
        line(8.5, 9 + 9 * scanEase, 17.5, 9 + 9 * scanEase);
      case ToolActivityKind.fileWrite:
        fileOutline();
        final f1 = t == null ? 1.0 : _writeFraction(t);
        final f2 = t == null ? 1.0 : _writeFraction(_wrap(t - 1 / 6));
        if (f1 > 0.001) line(9, 13, 9 + 8 * f1, 13);
        if (f2 > 0.001) line(9, 16.5, 9 + 8 * f2, 16.5);
      case ToolActivityKind.web:
        circle(12, 12, 9);
        path(const [Offset(3, 12), Offset(21, 12)]);
        path(const [Offset(12, 3), Offset(9, 7), Offset(8, 12), Offset(9, 17), Offset(12, 21)]);
        path(const [Offset(12, 3), Offset(15, 7), Offset(16, 12), Offset(15, 17), Offset(12, 21)]);
        final angle = t == null ? 0.0 : 2 * math.pi * t;
        circle(12 + 9 * math.sin(angle), 12 - 9 * math.cos(angle), 1.4, fill);
      case ToolActivityKind.shell:
        rect(2.5, 3.5, 21.5, 20.5, 2);
        path(const [Offset(6, 9), Offset(10, 12), Offset(6, 15)]);
        line(12, 15, 18, 15);
        if (t == null || t < 0.5) {
          canvas.drawRect(const Rect.fromLTWH(19, 13.4, 1.8, 3.2), fill);
        }
      case ToolActivityKind.mcp:
        rect(2.5, 8, 9, 16, 1.5);
        rect(15, 8, 21.5, 16, 1.5);
        final shift = t == null ? 0.0 : (t * 10) % 5;
        for (var start = shift - 5; start < 6; start += 5) {
          final a = start < 0 ? 0.0 : start;
          final b = start + 2 > 6 ? 6.0 : start + 2;
          if (b > a) line(9 + a, 12, 9 + b, 12);
        }
      case ToolActivityKind.memory:
        canvas.drawOval(const Rect.fromLTWH(4, 4, 16, 5), stroke);
        path(const [Offset(4, 6.5), Offset(4, 17), Offset(12, 21), Offset(20, 17), Offset(20, 6.5)]);
        final o1 = t == null
            ? 1.0
            : 0.35 + 0.65 * Curves.easeInOut.transform(_tri(t));
        final o2 = t == null
            ? 1.0
            : 0.35 + 0.65 * Curves.easeInOut.transform(_tri(_wrap(t - 0.125)));
        path(const [Offset(4, 11), Offset(12, 15), Offset(20, 11)], paint: strokePaint(o1));
        path(const [Offset(4, 15), Offset(12, 19), Offset(20, 15)], paint: strokePaint(o2));
      case ToolActivityKind.approval:
        final pulseEase = t == null ? 0.0 : Curves.easeInOut.transform(_tri(t));
        final shieldPaint = strokePaint(t == null ? 1.0 : 0.75 + 0.25 * pulseEase);
        canvas.save();
        canvas.translate(12, 12);
        canvas.scale(1 + 0.08 * pulseEase);
        canvas.translate(-12, -12);
        path(
          const [Offset(12, 3), Offset(20, 6), Offset(19, 14), Offset(12, 21), Offset(5, 14), Offset(4, 6)],
          close: true,
          paint: shieldPaint,
        );
        path(const [Offset(8, 12), Offset(11, 15), Offset(16, 9)], paint: shieldPaint);
        canvas.restore();
      case ToolActivityKind.generic:
        final fadeEase = t == null ? 1.0 : Curves.easeInOut.transform(_tri(t));
        final toolPaint = strokePaint(t == null ? 1.0 : 0.55 + 0.45 * fadeEase);
        path(
          const [Offset(14, 4), Offset(18, 3), Offset(21, 6), Offset(20, 10), Offset(16, 11), Offset(13, 8), Offset(8, 13)],
          paint: toolPaint,
        );
        line(8, 13, 4, 17, toolPaint);
        circle(5, 19, 1.5, toolPaint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ActivityGlyphPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.color != color ||
      oldDelegate.animation != animation;
}
