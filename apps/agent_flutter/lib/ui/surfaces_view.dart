import 'package:flutter/material.dart';
import 'refresh_icon_button.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import '../ui/theme.dart';
import 'page_header.dart';

/// Halaman Surface A2UI (Fase E4): daftar snapshot surface tersimpan per
/// sesi (`GET /v1/surfaces`), detail yang dirender ulang dari record
/// (`GET /v1/surfaces/<id>`), dan penghapusan (`DELETE /v1/surfaces/<id>`).
class SurfacesPage extends StatelessWidget {
  const SurfacesPage({
    super.key,
    required this.surfaces,
    required this.online,
    required this.loading,
    this.error,
    this.onRefresh,
    this.onShowDetail,
    this.onDelete,
    this.catalogs,
  });

  final List<Map<String, dynamic>>? surfaces;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;
  final Future<Map<String, dynamic>?> Function(String surfaceId)? onShowDetail;
  final Future<bool> Function(String surfaceId)? onDelete;

  /// GUI-P4: katalog komponen A2UI yang diizinkan runtime
  /// (`GET /v1/surfaces/catalogs`); null = belum dimuat.
  final List<SurfaceCatalogInfo>? catalogs;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final list = surfaces;
    return Column(
      children: [
        PageHeader(
          title: 'Surface',
          subtitle: list == null
              ? loc.surfacesSubtitleEmpty
              : loc.surfacesSubtitle(list.length),
          online: online,
          trailing: onRefresh == null
              ? null
              : RefreshIconButton(
                  tooltip: loc.reloadTooltip,
                  onPressed: onRefresh,
                  refreshing: loading,
                ),
        ),
        if (catalogs != null && catalogs!.isNotEmpty)
          _CatalogSection(catalogs: catalogs!),
        if (loading) StatusViews.loadingBanner(context),
        if (error != null)
          StatusViews.errorBanner(context, error!, onRetry: onRefresh),
        Expanded(
          child: list == null
              ? StatusViews.empty(context, message: locOf(context).noSnapshot)
              : list.isEmpty
              ? StatusViews.empty(context, message: locOf(context).noSurfaces)
              : ListView(
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [
                    for (final s in list) _SurfaceTile(s: s, page: this),
                  ],
                ),
        ),
      ],
    );
  }
}

/// Seksi katalog komponen A2UI (GUI-P4): id katalog + jumlah komponen
/// yang diizinkan runtime, sehingga user tahu batasan UI dinamis.
class _CatalogSection extends StatelessWidget {
  const _CatalogSection({required this.catalogs});

  final List<SurfaceCatalogInfo> catalogs;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              loc.surfaceCatalogsTitle,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            for (final c in catalogs)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '· ${c.catalogId} — '
                  '${loc.surfaceCatalogComponents(c.components.length)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SurfaceTile extends StatelessWidget {
  const _SurfaceTile({required this.s, required this.page});

  final Map<String, dynamic> s;
  final SurfacesPage page;

  void _showDetail(BuildContext context) {
    final loader = page.onShowDetail;
    final id = s['surfaceId']?.toString() ?? '';
    if (loader == null) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        builder: (sheetContext, controller) => _SurfaceDetailSheet(
          surfaceId: id,
          loader: loader,
          scrollController: controller,
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final deleter = page.onDelete;
    if (deleter == null) return;
    final loc = locOf(context);
    final id = s['surfaceId']?.toString() ?? '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.deleteSurfaceTitle),
        content: Text(loc.deleteSurfaceBody(id)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(loc.delete),
          ),
        ],
      ),
    );
    if (ok == true) await deleter(id);
  }

  @override
  Widget build(BuildContext context) {
    final id = s['surfaceId']?.toString() ?? locOf(context).noSurfaceId;
    final updated = s['updatedAt']?.toString() ?? '';
    return ListTile(
      dense: true,
      leading: const Icon(Icons.web_asset_outlined),
      title: Text(id, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text('${s['sessionKey'] ?? '-'}\n$updated', maxLines: 2),
      isThreeLine: true,
      onTap: () => _showDetail(context),
      trailing: IconButton(
        tooltip: locOf(context).deleteSurfaceTooltip,
        icon: Icon(Icons.delete_outline, color: context.simpulDanger),
        onPressed: () => _confirmDelete(context),
      ),
    );
  }
}

class _SurfaceDetailSheet extends StatefulWidget {
  const _SurfaceDetailSheet({
    required this.surfaceId,
    required this.loader,
    required this.scrollController,
  });

  final String surfaceId;
  final Future<Map<String, dynamic>?> Function(String surfaceId) loader;
  final ScrollController scrollController;

  @override
  State<_SurfaceDetailSheet> createState() => _SurfaceDetailSheetState();
}

class _SurfaceDetailSheetState extends State<_SurfaceDetailSheet> {
  Map<String, dynamic>? record;
  String? error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      error = null;
      _loading = true;
    });
    try {
      final doc = await widget.loader(widget.surfaceId);
      if (doc == null) {
        if (mounted) {
          setState(
            () => error = locOf(context).surfaceNotFound(widget.surfaceId),
          );
        }
        return;
      }
      if (mounted) setState(() => record = doc);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final rec = record;
    final body = rec?['body'];
    final actions = body is Map ? body['components'] : null;
    Map<String, dynamic> viewRecord = const {};
    if (rec != null) {
      viewRecord = body is Map
          ? {
              for (final entry in body.entries)
                entry.key.toString(): entry.value,
              'sessionKey': rec['sessionKey'],
              'updatedAt': rec['updatedAt'],
            }
          : {
              for (final entry in rec.entries)
                entry.key.toString(): entry.value,
            };
    }
    final catalogId = body is Map ? body['catalogId'] ?? '-' : '-';
    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                loc.surfaceDetailTitle(widget.surfaceId),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            RefreshIconButton(
                  tooltip: loc.reloadTooltip,
                  onPressed: _load,
                  refreshing: _loading,
                ),
            IconButton(
              tooltip: loc.closeButton,
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close_outlined),
            ),
          ],
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          )
        else if (rec == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: StatusViews.skeletonList(context, rows: 4, rowHeight: 56),
          )
        else
          A2uiSurfaceRecordView(record: viewRecord),
        if (rec != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'catalogId: $catalogId'
              ' · ${loc.componentCount(actions is List ? actions.length : 0)}',
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).hintColor,
              ),
            ),
          ),
      ],
    );
  }
}
