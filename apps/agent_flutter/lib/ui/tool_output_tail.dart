import 'package:flutter/material.dart';

import '../l10n/loc.dart';
import 'theme.dart';

/// UI-UX (docs/115): ekor output tool yang tersanitasi runtime — data nyata
/// dari frame `chat.tool` (`output_tail`) atau run inspector, bukan simulasi.
/// Dilipat 2 baris; ketuk untuk membuka penuh (dapat diseleksi). Reduce
/// motion → crossfade dilepas (langsung ganti).
class ToolOutputTail extends StatefulWidget {
  const ToolOutputTail({super.key, required this.tail, this.compact = false});

  /// Ekor output tersanitasi dari runtime (maks 400 karakter terakhir).
  final String tail;

  /// Compact: dipakai di run inspector (font lebih kecil, tanpa label ikon).
  final bool compact;

  @override
  State<ToolOutputTail> createState() => _ToolOutputTailState();
}

class _ToolOutputTailState extends State<ToolOutputTail> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = prefersReducedMotion(context);
    final loc = locOf(context);
    return Semantics(
      label: loc.toolOutputLabel,
      expanded: _expanded,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _expanded = !_expanded),
        child: AnimatedCrossFade(
          duration: reduceMotion ? Duration.zero : TikoMotion.durationSm,
          firstChild: Text(
            widget.tail,
            maxLines: widget.compact ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            style: _mono(context),
          ),
          secondChild: SelectableText(widget.tail, style: _mono(context)),
          crossFadeState: _expanded
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
        ),
      ),
    );
  }

  TextStyle _mono(BuildContext context) => TikoTheme.mono.copyWith(
        fontSize: widget.compact ? 10 : 11,
        color: context.simpulMuted,
      );
}
