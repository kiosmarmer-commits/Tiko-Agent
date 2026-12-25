import 'package:flutter/material.dart';

import 'activity_motion.dart';

/// Kursor streaming (AV-040, tabel T-3): persegi panjang lebar 2 px yang
/// berkedip dengan periode [ActivityMotion.caret] (tampak setengah periode,
/// hilang setengah periode, tanpa transisi). Pada reduce-motion ([animate]
/// salah) kursor selalu tampak.
class StreamingCaret extends StatefulWidget {
  const StreamingCaret({
    super.key,
    required this.height,
    this.color,
    this.animate,
  });

  /// Disarankan 1.1 kali tinggi font teks di sebelahnya.
  final double height;

  /// Null = warna primer tema (aksen).
  final Color? color;

  /// Null = ikuti `MediaQuery.disableAnimationsOf`.
  final bool? animate;

  @override
  State<StreamingCaret> createState() => _StreamingCaretState();
}

class _StreamingCaretState extends State<StreamingCaret>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: ActivityMotion.caret,
  );
  bool _animate = true;

  void _sync() {
    if (_animate) {
      if (!_controller.isAnimating) _controller.repeat();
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
  void didUpdateWidget(StreamingCaret oldWidget) {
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
    final box = SizedBox(
      width: 2,
      height: widget.height,
      child: ColoredBox(color: color),
    );
    return ExcludeSemantics(
      child: KeyedSubtree(
        key: const ValueKey('av-caret'),
        child: _animate
            ? AnimatedBuilder(
                animation: _controller,
                child: box,
                builder: (context, child) => Opacity(
                  opacity: _controller.value < 0.5 ? 1 : 0,
                  child: child,
                ),
              )
            : box,
      ),
    );
  }
}

/// Kursor sebagai span inline di akhir teks pesan (margin kiri 2 px).
InlineSpan streamingCaretSpan({
  required double fontSize,
  Color? color,
  bool? animate,
}) {
  return WidgetSpan(
    alignment: PlaceholderAlignment.middle,
    child: Padding(
      padding: const EdgeInsets.only(left: 2),
      child: StreamingCaret(
        height: fontSize * 1.1,
        color: color,
        animate: animate,
      ),
    ),
  );
}
