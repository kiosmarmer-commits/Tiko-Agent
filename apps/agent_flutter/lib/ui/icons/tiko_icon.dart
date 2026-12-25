import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Internal 24-unit flat icon set (r3). It deliberately uses no third-party
/// icon pack, emoji, or platform font glyphs. Every shape is painted from
/// vectors.
///
/// r3 changes vs r2: [TikoIcon] now resolves color, size and opacity from
/// [IconTheme] (like [Icon]) so ListTile / NavigationBar selected colors
/// apply; sin/cos come from dart:math; redundant `break` statements removed.
enum TikoGlyph {
  home,
  workspace,
  project,
  task,
  agent,
  team,
  automation,
  integrations,
  provider,
  model,
  tool,
  server,
  skill,
  memory,
  browser,
  terminal,
  code,
  git,
  file,
  image,
  search,
  web,
  workflow,
  schedule,
  approval,
  pause,
  stop,
  retry,
  download,
  upload,
  settings,
  security,
  activity,
  logs,
  notification,
  more,
  close,
  expand,
  external,
  chat,
  research,
  channels,
  governance,
  events,
  info,
  warning,
}

class TikoIcon extends StatelessWidget {
  const TikoIcon(this.glyph, {super.key, this.size, this.color, this.semanticLabel});

  final TikoGlyph glyph;

  /// Null = take the size from the ambient [IconTheme] (24 if unset).
  final double? size;

  /// Null = take the color from the ambient [IconTheme].
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final resolvedSize = size ?? iconTheme.size ?? 24.0;
    var resolvedColor = color ?? iconTheme.color ?? Colors.black;
    final opacity = iconTheme.opacity ?? 1.0;
    if (opacity < 1.0) {
      resolvedColor = resolvedColor.withValues(alpha: resolvedColor.a * opacity);
    }
    final icon = SizedBox.square(
      dimension: resolvedSize,
      child: CustomPaint(painter: _TikoIconPainter(glyph, resolvedColor)),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: icon);
    return Semantics(image: true, label: semanticLabel, child: icon);
  }
}

class _TikoIconPainter extends CustomPainter {
  const _TikoIconPainter(this.glyph, this.color);

  final TikoGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 24;
    canvas.save();
    canvas.scale(scale, scale);

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    void line(double x1, double y1, double x2, double y2) =>
        canvas.drawLine(Offset(x1, y1), Offset(x2, y2), stroke);
    void circle(double x, double y, double radius, {bool filled = false}) =>
        canvas.drawCircle(Offset(x, y), radius, filled ? fill : stroke);
    void rect(double l, double t, double r, double b, {double radius = 2}) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(l, t, r, b),
            Radius.circular(radius),
          ),
          stroke,
        );
    void path(List<Offset> points, {bool close = false}) {
      if (points.isEmpty) return;
      final shape = Path()..moveTo(points.first.dx, points.first.dy);
      for (final point in points.skip(1)) {
        shape.lineTo(point.dx, point.dy);
      }
      if (close) shape.close();
      canvas.drawPath(shape, stroke);
    }

    switch (glyph) {
      case TikoGlyph.home:
        path(const [Offset(3, 10), Offset(12, 3), Offset(21, 10)]);
        path(const [Offset(5.5, 9.5), Offset(5.5, 20), Offset(18.5, 20), Offset(18.5, 9.5)]);
        path(const [Offset(10, 20), Offset(10, 14), Offset(14, 14), Offset(14, 20)]);
      case TikoGlyph.workspace:
        rect(3, 4, 21, 20, radius: 2.5);
        line(3, 9, 21, 9);
        line(9, 9, 9, 20);
        line(13, 13, 18, 13);
        line(13, 16.5, 18, 16.5);
      case TikoGlyph.project:
        path(const [Offset(3, 7), Offset(9, 7), Offset(11, 9), Offset(21, 9), Offset(21, 19), Offset(3, 19), Offset(3, 7)], close: true);
        line(3, 10, 21, 10);
      case TikoGlyph.task:
        for (final y in const <double>[6.5, 12, 17.5]) {
          rect(3.5, y - 2, 8, y + 2, radius: 0.8);
          line(11, y, 20.5, y);
        }
        line(4.5, 6.5, 5.5, 7.5);
        line(5.5, 7.5, 7.2, 5.4);
      case TikoGlyph.agent:
        circle(12, 12, 3.2);
        circle(5, 5, 1.5, filled: true);
        circle(19, 5, 1.5, filled: true);
        circle(5, 19, 1.5, filled: true);
        circle(19, 19, 1.5, filled: true);
        line(9.8, 9.8, 6, 6);
        line(14.2, 9.8, 18, 6);
        line(9.8, 14.2, 6, 18);
        line(14.2, 14.2, 18, 18);
      case TikoGlyph.team:
        circle(12, 7, 3);
        circle(5, 9, 2.2);
        circle(19, 9, 2.2);
        path(const [Offset(5, 19), Offset(5, 17), Offset(6.5, 14), Offset(9, 12.8), Offset(15, 12.8), Offset(17.5, 14), Offset(19, 17), Offset(19, 19)]);
        path(const [Offset(1.5, 18), Offset(1.5, 16), Offset(3, 13.5), Offset(6, 12.5)]);
        path(const [Offset(22.5, 18), Offset(22.5, 16), Offset(21, 13.5), Offset(18, 12.5)]);
      case TikoGlyph.automation:
        path(const [Offset(7, 5), Offset(3.5, 8.5), Offset(7, 12)]);
        path(const [Offset(17, 19), Offset(20.5, 15.5), Offset(17, 12)]);
        path(const [Offset(5, 8.5), Offset(9, 5), Offset(15, 5), Offset(18, 8)]);
        path(const [Offset(19, 15.5), Offset(15, 19), Offset(9, 19), Offset(6, 16)]);
      case TikoGlyph.integrations:
        rect(2.5, 8, 9, 16, radius: 1.5);
        rect(15, 8, 21.5, 16, radius: 1.5);
        line(9, 12, 15, 12);
        line(12, 9, 12, 15);
      case TikoGlyph.provider:
        rect(4, 4, 20, 9, radius: 1.3);
        rect(4, 11, 20, 16, radius: 1.3);
        rect(4, 18, 20, 22, radius: 1.3);
        for (final y in const <double>[6.5, 13.5, 20]) {
          circle(7, y, 0.8, filled: true);
          line(10, y, 17, y);
        }
      case TikoGlyph.model:
        path(const [Offset(12, 3), Offset(20, 7), Offset(12, 11), Offset(4, 7), Offset(12, 3)], close: true);
        path(const [Offset(4, 12), Offset(12, 16), Offset(20, 12)]);
        path(const [Offset(4, 17), Offset(12, 21), Offset(20, 17)]);
      case TikoGlyph.tool:
        path(const [Offset(14, 4), Offset(18, 3), Offset(21, 6), Offset(20, 10), Offset(16, 11), Offset(13, 8), Offset(8, 13)]);
        line(8, 13, 4, 17);
        circle(5, 19, 1.5);
      case TikoGlyph.server:
        rect(3, 3, 21, 10, radius: 2);
        rect(3, 14, 21, 21, radius: 2);
        circle(7, 6.5, 0.8, filled: true);
        circle(7, 17.5, 0.8, filled: true);
        line(11, 6.5, 18, 6.5);
        line(11, 17.5, 18, 17.5);
      case TikoGlyph.skill:
        path(const [Offset(4, 4), Offset(10, 4), Offset(12, 6), Offset(14, 4), Offset(20, 4), Offset(20, 20), Offset(14, 20), Offset(12, 22), Offset(10, 20), Offset(4, 20), Offset(4, 4)], close: true);
        line(12, 6, 12, 20);
        line(6.5, 9, 9.5, 9);
        line(14.5, 9, 17.5, 9);
        line(6.5, 13, 9.5, 13);
        line(14.5, 13, 17.5, 13);
      case TikoGlyph.memory:
        canvas.drawOval(const Rect.fromLTWH(4, 4, 16, 5), stroke);
        path(const [Offset(4, 6.5), Offset(4, 17), Offset(12, 21), Offset(20, 17), Offset(20, 6.5)]);
        path(const [Offset(4, 11), Offset(12, 15), Offset(20, 11)]);
        path(const [Offset(4, 15), Offset(12, 19), Offset(20, 15)]);
      case TikoGlyph.browser:
        rect(2.5, 3.5, 21.5, 20.5, radius: 2);
        line(2.5, 8, 21.5, 8);
        circle(5.5, 5.8, 0.6, filled: true);
        circle(8, 5.8, 0.6, filled: true);
        line(5, 12, 19, 12);
        line(5, 15.5, 15, 15.5);
      case TikoGlyph.terminal:
        rect(2.5, 3.5, 21.5, 20.5, radius: 2);
        path(const [Offset(6, 9), Offset(10, 12), Offset(6, 15)]);
        line(12, 15, 18, 15);
      case TikoGlyph.code:
        path(const [Offset(9, 6), Offset(4, 12), Offset(9, 18)]);
        path(const [Offset(15, 6), Offset(20, 12), Offset(15, 18)]);
        line(13.5, 5, 10.5, 19);
      case TikoGlyph.git:
        path(const [Offset(7, 4), Offset(7, 19), Offset(17, 19), Offset(17, 9)]);
        line(7, 10, 17, 10);
        circle(7, 4, 1.7);
        circle(7, 10, 1.7);
        circle(17, 9, 1.7);
        circle(17, 19, 1.7);
      case TikoGlyph.file:
        path(const [Offset(6, 3), Offset(15, 3), Offset(20, 8), Offset(20, 21), Offset(6, 21), Offset(6, 3)], close: true);
        path(const [Offset(15, 3), Offset(15, 8), Offset(20, 8)]);
        line(9, 13, 17, 13);
        line(9, 16.5, 17, 16.5);
      case TikoGlyph.image:
        rect(2.5, 4, 21.5, 20, radius: 2);
        circle(8, 9, 1.5);
        path(const [Offset(4, 17), Offset(9, 12), Offset(12, 15), Offset(15, 11), Offset(20, 17)]);
      case TikoGlyph.search:
        circle(10.5, 10.5, 6.5);
        line(15.5, 15.5, 21, 21);
      case TikoGlyph.web:
        circle(12, 12, 9);
        path(const [Offset(3, 12), Offset(21, 12)]);
        path(const [Offset(12, 3), Offset(9, 7), Offset(8, 12), Offset(9, 17), Offset(12, 21)]);
        path(const [Offset(12, 3), Offset(15, 7), Offset(16, 12), Offset(15, 17), Offset(12, 21)]);
      case TikoGlyph.workflow:
        rect(2.5, 4, 8, 9, radius: 1.5);
        rect(16, 4, 21.5, 9, radius: 1.5);
        rect(9.25, 16, 14.75, 21, radius: 1.5);
        line(8, 6.5, 16, 6.5);
        path(const [Offset(19, 9), Offset(19, 12), Offset(12, 12), Offset(12, 16)]);
      case TikoGlyph.schedule:
        rect(3, 5, 21, 21, radius: 2);
        line(3, 9, 21, 9);
        line(8, 3, 8, 7);
        line(16, 3, 16, 7);
        for (final x in const <double>[8, 12, 16]) {
          circle(x, 13, 0.65, filled: true);
          circle(x, 17, 0.65, filled: true);
        }
      case TikoGlyph.approval:
        circle(12, 12, 9);
        path(const [Offset(7, 12), Offset(10.5, 15.5), Offset(17, 8.5)]);
      case TikoGlyph.pause:
        rect(5, 4, 9, 20, radius: 1);
        rect(15, 4, 19, 20, radius: 1);
      case TikoGlyph.stop:
        rect(4.5, 4.5, 19.5, 19.5, radius: 2);
      case TikoGlyph.retry:
        path(const [Offset(20, 9), Offset(20, 4), Offset(15, 4)]);
        path(const [Offset(19.5, 8), Offset(16, 5), Offset(11, 4), Offset(6, 6), Offset(4, 11), Offset(5, 16), Offset(9, 19), Offset(14, 19)]);
        path(const [Offset(14, 15), Offset(19, 19), Offset(20, 14)]);
      case TikoGlyph.download:
        path(const [Offset(12, 3), Offset(12, 15)]);
        path(const [Offset(7, 11), Offset(12, 16), Offset(17, 11)]);
        path(const [Offset(4, 17), Offset(4, 21), Offset(20, 21), Offset(20, 17)]);
      case TikoGlyph.upload:
        path(const [Offset(12, 17), Offset(12, 5)]);
        path(const [Offset(7, 9), Offset(12, 4), Offset(17, 9)]);
        path(const [Offset(4, 17), Offset(4, 21), Offset(20, 21), Offset(20, 17)]);
      case TikoGlyph.settings:
        circle(12, 12, 3.2);
        for (var i = 0; i < 8; i++) {
          final angle = i * math.pi / 4;
          final cosA = math.cos(angle);
          final sinA = math.sin(angle);
          line(12 + 6.2 * cosA, 12 + 6.2 * sinA, 12 + 9 * cosA, 12 + 9 * sinA);
        }
      case TikoGlyph.security:
        path(const [Offset(12, 3), Offset(20, 6), Offset(19, 14), Offset(12, 21), Offset(5, 14), Offset(4, 6), Offset(12, 3)], close: true);
        path(const [Offset(8, 12), Offset(11, 15), Offset(16, 9)]);
      case TikoGlyph.activity:
        path(const [Offset(3, 13), Offset(7, 13), Offset(9, 7), Offset(12, 18), Offset(15, 10), Offset(17, 13), Offset(21, 13)]);
      case TikoGlyph.logs:
        for (final y in const <double>[6, 12, 18]) {
          circle(4.5, y, 0.8, filled: true);
          line(8, y, 20, y);
        }
      case TikoGlyph.notification:
        path(const [Offset(5, 17), Offset(6, 15), Offset(6, 10), Offset(8, 6), Offset(12, 4), Offset(16, 6), Offset(18, 10), Offset(18, 15), Offset(19, 17), Offset(5, 17)], close: true);
        path(const [Offset(10, 20), Offset(12, 21), Offset(14, 20)]);
      case TikoGlyph.more:
        for (final x in const <double>[6, 12, 18]) {
          circle(x, 12, 1.25, filled: true);
        }
      case TikoGlyph.close:
        line(6, 6, 18, 18);
        line(18, 6, 6, 18);
      case TikoGlyph.expand:
        path(const [Offset(4, 9), Offset(4, 4), Offset(9, 4)]);
        path(const [Offset(15, 4), Offset(20, 4), Offset(20, 9)]);
        path(const [Offset(20, 15), Offset(20, 20), Offset(15, 20)]);
        path(const [Offset(9, 20), Offset(4, 20), Offset(4, 15)]);
      case TikoGlyph.external:
        path(const [Offset(12, 4), Offset(20, 4), Offset(20, 12)]);
        line(20, 4, 11, 13);
        path(const [Offset(18, 13), Offset(18, 20), Offset(4, 20), Offset(4, 6), Offset(11, 6)]);
      case TikoGlyph.chat:
        path(const [Offset(4, 5), Offset(20, 5), Offset(20, 16), Offset(11, 16), Offset(6, 20), Offset(6, 16), Offset(4, 16), Offset(4, 5)], close: true);
        for (final x in const <double>[8, 12, 16]) {
          circle(x, 10.5, 0.7, filled: true);
        }
      case TikoGlyph.research:
        circle(10, 10, 6);
        line(14.5, 14.5, 20.5, 20.5);
        line(7, 10, 13, 10);
        line(10, 7, 10, 13);
      case TikoGlyph.channels:
        rect(2.5, 4, 15, 15, radius: 2);
        path(const [Offset(6, 15), Offset(6, 19), Offset(10, 15)]);
        rect(10, 10, 21.5, 20, radius: 2);
        path(const [Offset(15, 20), Offset(17, 22), Offset(17, 20)]);
      case TikoGlyph.governance:
        rect(4, 3, 20, 21, radius: 2);
        for (final y in const <double>[8, 12, 16]) {
          path([Offset(7, y), Offset(8, y + 1), Offset(10, y - 1)]);
          line(12, y, 17, y);
        }
      case TikoGlyph.events:
        path(const [Offset(3, 13), Offset(7, 13), Offset(9, 7), Offset(12, 18), Offset(15, 9), Offset(17, 13), Offset(21, 13)]);
      case TikoGlyph.info:
        circle(12, 12, 9);
        circle(12, 7.5, 0.7, filled: true);
        line(12, 11, 12, 17);
      case TikoGlyph.warning:
        path(const [Offset(12, 3), Offset(22, 20), Offset(2, 20), Offset(12, 3)]);
        line(12, 9, 12, 14);
        circle(12, 17, 0.7, filled: true);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TikoIconPainter oldDelegate) =>
      oldDelegate.glyph != glyph || oldDelegate.color != color;
}
