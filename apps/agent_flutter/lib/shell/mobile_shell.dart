import 'package:flutter/material.dart';

import '../app/app_routes.dart';
import '../app/route_labels.dart';
import '../l10n/loc.dart';
import '../ui/icons/tiko_icon.dart';
import '../ui/theme.dart';

/// Narrow-layout shell (Android / narrow browser): three daily destinations
/// plus a "More" entry selecting [onSelect] with `null`.
/// Destinations come from the shared route map.
class MobileShell extends StatelessWidget {
  const MobileShell({
    super.key,
    required this.selected,
    required this.onSelect,
    required this.child,
    this.pendingApprovals = 0,
    this.approvalStatusUnavailable = false,
    this.entries = kAppRoutes,
  });

  /// Currently selected primary route, or `null` when the More page is open.
  final AppRoute? selected;
  final ValueChanged<AppRoute?> onSelect;
  final Widget child;

  /// Jumlah approval pending (GUI-P0-06): badge pada More saat Approvals
  /// bukan destinasi primer. Saat status tidak tersedia, More menampilkan !.
  final int pendingApprovals;
  final bool approvalStatusUnavailable;

  /// Destinasi aktif — difilter per mode Simple/Advanced (GUI-P2-01).
  final List<AppRouteInfo> entries;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final primary = mobilePrimaryRoutes(entries);
    final moreIndex = primary.length;
    final currentIndex = selected == null
        ? moreIndex
        : primary.indexWhere((e) => e.route == selected!);
    return Column(
      children: [
        Expanded(child: child),
        NavigationBar(
          backgroundColor: context.simpulPanel,
          selectedIndex: currentIndex.clamp(0, moreIndex),
          onDestinationSelected: (i) {
            if (i >= primary.length) {
              onSelect(null);
            } else {
              onSelect(primary[i].route);
            }
          },
          destinations: [
            for (final entry in primary)
              NavigationDestination(
                icon: _navIcon(
                    entry, pendingApprovals, prefersReducedMotion(context)),
                label: routeLabel(loc, entry.route),
              ),
            NavigationDestination(
              icon: approvalStatusUnavailable
                  ? Semantics(
                      label: loc.approvalsStatusUnavailable,
                      child: const Badge(
                        label: Text('!'),
                        child: Icon(Icons.more_horiz),
                      ),
                    )
                  : pendingApprovals > 0
                  ? Semantics(
                      label:
                          '${loc.navRouteApprovals}: $pendingApprovals',
                      child: Badge(
                        label: Text('$pendingApprovals'),
                        child: const Icon(Icons.more_horiz),
                      ),
                    )
                  : const Icon(Icons.more_horiz),
              label: loc.navMore,
            ),
          ],
        ),
      ],
    );
  }

  static Widget _navIcon(
      AppRouteInfo entry, int pendingApprovals, bool reduceMotion) {
    final icon = TikoIcon(entry.icon);
    if (entry.route == AppRoute.approvals && pendingApprovals > 0) {
      // UI-UX (docs/111): angka badge crossfade saat berubah — paritas
      // dengan rail desktop; reduce motion → tanpa transisi.
      return Badge(
        label: AnimatedSwitcher(
          duration: reduceMotion ? Duration.zero : TikoMotion.durationSm,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(scale: animation, child: child),
          ),
          child: Text('$pendingApprovals', key: ValueKey(pendingApprovals)),
        ),
        child: icon,
      );
    }
    return icon;
  }
}
