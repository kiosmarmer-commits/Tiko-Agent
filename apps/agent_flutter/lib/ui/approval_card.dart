import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';
import 'chat_controller.dart';
import 'theme.dart';

/// R2 (UX agent, paper arXiv 2512.00742): kartu persetujuan yang netral dan
/// terinformasi — nama tool + chip level risiko + args tampil jelas, dengan
/// tombol approve/deny berbobot visual SETARA (tanpa nudge ke approve).
///
/// Data (tool/risk/args) berasal dari event `approval.pending` yang dibawa
/// frame `confirm` WS; kosong bila transport lama tidak menyediakannya.
///
/// UI-UX (docs/109): masuk dengan slide-up + fade 200ms dan denyut halus
/// pada ikon shield selama menunggu keputusan (menandai "perlu aksi anda"
/// tanpa menggeser bobot approve/deny). Reduce motion → kartu langsung
/// tampil, shield statis.
class ApprovalCard extends StatelessWidget {
  const ApprovalCard({
    super.key,
    required this.confirm,
    required this.onAllow,
    required this.onDeny,
  });

  final ConfirmRequest confirm;
  final VoidCallback onAllow;
  final VoidCallback onDeny;

  Color _riskColor(BuildContext context) => switch (confirm.risk) {
        'high' || 'critical' => context.simpulDanger,
        'medium' => context.simpulWarn,
        'low' => context.simpulSuccess,
        _ => context.simpulMuted,
      };

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final riskColor = _riskColor(context);
    final prompt = confirm.prompt;
    return Semantics(
      liveRegion: true,
      label: loc.approvalWaiting(prompt),
      child: _ApprovalEntrance(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.simpulPanel,
            border: Border(top: BorderSide(color: context.simpulBorder)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _PulsingShield(color: riskColor),
                  const SizedBox(width: 10),
                  if (confirm.risk.isNotEmpty) ...[
                    Container(
                      key: const Key('chip-approval-risk'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: riskColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        loc.approvalRiskLabel(confirm.risk),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: riskColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      confirm.tool.isEmpty
                          ? loc.approvalToolUnknown
                          : confirm.tool,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ],
              ),
              if (confirm.args.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  confirm.args,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    color: context.simpulMuted,
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Text(
                loc.confirmPrompt(prompt),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.simpulWarn, fontSize: 12),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    key: const Key('btn-approval-deny'),
                    onPressed: onDeny,
                    child: Text(loc.deny),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    key: const Key('btn-approval-allow'),
                    onPressed: onAllow,
                    child: Text(loc.allow),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Entrance kartu: slide-up 6% + fade, `durationMd` (200 ms). Reduce motion
/// → child langsung tampil.
class _ApprovalEntrance extends StatefulWidget {
  const _ApprovalEntrance({required this.child});

  final Widget child;

  @override
  State<_ApprovalEntrance> createState() => _ApprovalEntranceState();
}

class _ApprovalEntranceState extends State<_ApprovalEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: TikoMotion.durationMd,
  );

  late final Animation<double> _fade = CurvedAnimation(
    parent: _controller,
    curve: TikoMotion.easeOut,
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!prefersReducedMotion(context)) {
      _controller.forward();
    } else {
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_controller.value == 1) return widget.child;
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.06),
          end: Offset.zero,
        ).animate(_fade),
        child: widget.child,
      ),
    );
  }
}

/// Denyut halus ikon shield (opacity 1.0 → 0.55, 900 ms bolak-balik) selama
/// persetujuan menunggu keputusan. Reduce motion → ikon statis penuh.
class _PulsingShield extends StatefulWidget {
  const _PulsingShield({required this.color});

  final Color color;

  @override
  State<_PulsingShield> createState() => _PulsingShieldState();
}

class _PulsingShieldState extends State<_PulsingShield>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: TikoMotion.durationTypingWave,
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!prefersReducedMotion(context)) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = _controller.duration == null ||
        prefersReducedMotion(context) ||
        !_controller.isAnimating;
    if (reduce) {
      return Icon(Icons.shield_outlined, size: 20, color: widget.color);
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => Opacity(
        opacity: 1.0 - (0.45 * _controller.value),
        child: Icon(Icons.shield_outlined, size: 20, color: widget.color),
      ),
    );
  }
}
