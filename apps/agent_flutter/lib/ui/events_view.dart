import 'package:flutter/material.dart';
import 'refresh_icon_button.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import '../ui/theme.dart';
import 'page_header.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

/// Runtime event feed (GUI-P1-02): live via WebSocket `/v1/stream`
/// (AdminEventFeed — event masuk instan, refresh admin ter-debounce, plus
/// reconnect backoff), dapat difilter berdasarkan tipe event. Event
/// terbaru di atas.
class EventsPage extends StatelessWidget {
  const EventsPage({
    super.key,
    required this.events,
    required this.online,
    required this.loading,
    this.error,
    this.onRefresh,
  });

  final List<RuntimeEvent> events;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final newestFirst = events.reversed.toList();
    return Column(
      children: [
        PageHeader(
          title: 'Events',
          subtitle: loc.eventsSubtitle(events.length),
          online: online,
          trailing:
              onRefresh == null ? null : RefreshIconButton(
                  tooltip: loc.reloadTooltip,
                  onPressed: onRefresh,
                  refreshing: loading,
                ),
        ),
        if (loading) StatusViews.loadingBanner(context),
        if (error != null)
            StatusViews.errorBanner(context, error!, onRetry: onRefresh),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Text(
            loc.eventsFeedNote,
            style: TextStyle(color: context.simpulMuted, fontSize: 12),
          ),
        ),
        Expanded(
          child: newestFirst.isEmpty
              ? StatusViews.empty(context, message: loc.noEvents)
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 16),
                  itemCount: newestFirst.length,
                  itemBuilder: (context, i) {
                    final event = newestFirst[i];
                    // UI-UX (docs/111): ikon per kategori event — data
                    // `event.type` nyata; sebelumnya semua event memakai
                    // ikon bolt yang sama sehingga jenis kejadian tak
                    // terbedakan sekilas.
                    final type = event.type;
                    final (icon, iconColor) = type.startsWith('approval.')
                        ? (Icons.shield_outlined, context.simpulWarn)
                        : type.contains('error') || type.contains('fail')
                            ? (Icons.error_outline, context.simpulDanger)
                            : type.startsWith('mcp')
                                ? (Icons.cable_outlined, context.simpulAccent)
                                : type.startsWith('tool')
                                    ? (Icons.handyman_outlined,
                                        context.simpulAccent)
                                    : (Icons.bolt_outlined,
                                        context.simpulAccent);
                    return ListTile(
                      dense: true,
                      leading: Icon(icon, color: iconColor),
                      title: Text(event.type,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(event.at,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
