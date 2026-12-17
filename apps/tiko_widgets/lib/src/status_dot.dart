import 'package:flutter/material.dart';

/// UI-UX (docs/112): dot status yang warnanya melunak (AnimatedContainer)
/// saat status berganti — dipakai indikator kapabilitas, kesehatan, dan
/// koneksi. Sebelumnya tiap halaman membangun dot statisnya sendiri sehingga
/// perubahan status terlihat seperti lompatan. Animasi hanya transisi warna
/// status yang nyata; tanpa denyut/glow.
class StatusDot extends StatelessWidget {
  const StatusDot({
    super.key,
    required this.color,
    this.size = 8,
    this.margin,
    this.semanticLabel,
  });

  final Color color;

  /// Diameter dot (ukuran logis, bukan radius).
  final double size;

  final EdgeInsetsGeometry? margin;

  /// Aksesibilitas (docs/115): status tidak boleh disampaikan warna saja
  /// (WCAG 1.4.1) — label ini dibacakan screen reader. Null = dot dianggap
  /// dekoratif dan dikecualikan dari semantik (mis. berdampingan teks yang
  /// sudah menjelaskan status).
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final dot = AnimatedContainer(
      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      width: size,
      height: size,
      margin: margin,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
      ),
    );
    return semanticLabel == null
        ? ExcludeSemantics(child: dot)
        : Semantics(label: semanticLabel, child: dot);
  }
}
