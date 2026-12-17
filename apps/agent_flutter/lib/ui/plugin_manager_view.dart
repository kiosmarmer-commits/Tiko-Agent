import 'package:flutter/material.dart';
import 'refresh_icon_button.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import '../ui/theme.dart';
import 'mcp_server_wizard.dart';
import 'page_header.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

/// Plugin & Tools Manager (GUI-P1-06): status plugin + capability consent
/// (grant/revoke paritas `/plugin consent`), katalog tool registry host
/// dengan toggle enable/disable, dan pengelolaan server MCP (tambah/ubah/
/// hapus/aktifkan lewat wizard) — lewat REST `GET /v1/plugins`,
/// `POST /v1/plugins/consent`, `/v1/mcp/config`, dan `/v1/tools/enabled`.
class PluginManagerPage extends StatefulWidget {
  const PluginManagerPage({
    super.key,
    required this.snapshot,
    required this.online,
    required this.loading,
    this.error,
    this.onRefresh,
    this.onConsent,
    this.loadMcpConfig,
    this.onUpsertMcpServer,
    this.onDeleteMcpServer,
    this.onSetMcpServerEnabled,
    this.onSetToolEnabled,
  });

  final PluginsToolsSnapshot? snapshot;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;

  /// [plugin] + [action] (`grant`/`revoke`); mengembalikan pesan server atau
  /// melempar error bila gagal.
  final Future<String> Function(String plugin, String action)? onConsent;

  /// MCP config manager (GUI-P1). Null = daemon tidak mendukung (501) —
  /// seksi konfigurasi disembunyikan.
  final Future<McpConfigSnapshot?> Function()? loadMcpConfig;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  onUpsertMcpServer;
  final Future<Map<String, dynamic>> Function(String id)? onDeleteMcpServer;
  final Future<Map<String, dynamic>> Function(String id, bool enabled)?
  onSetMcpServerEnabled;
  final Future<Map<String, dynamic>> Function(String tool, bool enabled)?
  onSetToolEnabled;

  @override
  State<PluginManagerPage> createState() => _PluginManagerPageState();
}

class _PluginManagerPageState extends State<PluginManagerPage> {
  McpConfigSnapshot? _mcpConfig;
  bool _mcpConfigLoading = false;
  bool _mcpConfigUnavailable = false;

  @override
  void initState() {
    super.initState();
    if (widget.loadMcpConfig != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reloadMcpConfig());
    }
  }

  Future<void> _reloadMcpConfig() async {
    final load = widget.loadMcpConfig;
    if (load == null || _mcpConfigLoading) return;
    setState(() => _mcpConfigLoading = true);
    try {
      final config = await load();
      if (!mounted) return;
      setState(() {
        _mcpConfig = config;
        _mcpConfigUnavailable = config == null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _mcpConfigUnavailable = true);
    } finally {
      if (mounted) setState(() => _mcpConfigLoading = false);
    }
  }

  Future<void> _openMcpWizard({McpConfigEntry? existing}) async {
    final upsert = widget.onUpsertMcpServer;
    if (upsert == null || !mounted) return;
    final loc = locOf(context);
    final messenger = ScaffoldMessenger.of(context);
    final body = await showMcpServerWizard(context, existing: existing);
    if (body == null || !mounted) return;
    try {
      final result = await upsert(body);
      await _reloadMcpConfig();
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: context.simpulSuccess,
          content: Text(
            loc.mcpConfigSaved(
              '${result['id'] ?? body['id'] ?? ''}',
              result['revision'] is int ? result['revision'] as int : 0,
            ),
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: context.simpulDanger,
          content: Text(loc.mcpConfigSaveFailed(e.toString())),
        ),
      );
    }
  }

  Future<void> _deleteMcpServer(McpConfigEntry server) async {
    final del = widget.onDeleteMcpServer;
    if (del == null || !mounted) return;
    final loc = locOf(context);
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.mcpConfigDeleteTitle(server.id)),
        content: Text(loc.mcpConfigDeleteBody(server.id)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(loc.providerWizardCancel),
          ),
          FilledButton(
            key: const Key('mcp-config-delete-confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(loc.mcpConfigDeleteAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await del(server.id);
      await _reloadMcpConfig();
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: context.simpulSuccess,
          content: Text(loc.mcpConfigDeleted(server.id)),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: context.simpulDanger,
          content: Text(loc.mcpConfigSaveFailed(e.toString())),
        ),
      );
    }
  }

  Future<void> _toggleMcpServer(McpConfigEntry server, bool enabled) async {
    final toggle = widget.onSetMcpServerEnabled;
    if (toggle == null) return;
    final loc = locOf(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await toggle(server.id, enabled);
      await _reloadMcpConfig();
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: context.simpulSuccess,
          content: Text(
            loc.mcpConfigToggled(
              server.id,
              enabled ? loc.stateOn : loc.stateOff,
            ),
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: context.simpulDanger,
          content: Text(loc.mcpConfigSaveFailed(e.toString())),
        ),
      );
      if (mounted) setState(() {});
    }
  }

  Future<void> _toggleTool(ToolInfo tool, bool enabled) async {
    final toggle = widget.onSetToolEnabled;
    if (toggle == null) return;
    final loc = locOf(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await toggle(tool.name, enabled);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: context.simpulSuccess,
          content: Text(
            loc.toolToggled(tool.name, enabled ? loc.stateOn : loc.stateOff),
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: context.simpulDanger,
          content: Text(loc.toolToggleFailed(e.toString())),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final snapshot = widget.snapshot;
    final pendingCount = snapshot?.plugins.where((p) => p.pending).length ?? 0;
    return Column(
      children: [
        PageHeader(
          title: 'Plugins',
          subtitle: snapshot == null
              ? loc.pluginsSubtitleEmpty
              : loc.pluginsSubtitle(
                  snapshot.plugins.length,
                  pendingCount,
                  snapshot.tools.length,
                  snapshot.mcp?.configured.length ?? 0,
                ),
          online: widget.online,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.onRefresh != null)
                RefreshIconButton(
                  tooltip: loc.reloadTooltip,
                  onPressed: widget.onRefresh,
                  refreshing: widget.loading,
                ),
            ],
          ),
        ),
        if (widget.loading) StatusViews.loadingBanner(context),
        if (widget.error != null)
          StatusViews.errorBanner(
            context,
            widget.error!,
            onRetry: widget.onRefresh,
          ),
        Expanded(
          child: snapshot == null
              ? StatusViews.empty(context, message: loc.noPluginData)
              : ListView(
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [
                    ...snapshot.plugins.map(
                      (p) =>
                          _PluginCard(plugin: p, onConsent: widget.onConsent),
                    ),
                    _SectionCard(
                      title: loc.toolsRegisteredTitle(snapshot.tools.length),
                      trailing: widget.onSetToolEnabled == null
                          ? null
                          : Text(
                              loc.toolsToggleHint,
                              style: TextStyle(
                                color: context.simpulMuted,
                                fontSize: 11,
                              ),
                            ),
                      child: snapshot.tools.isEmpty
                          ? Text(
                              loc.emptyToolRegistry,
                              style: TextStyle(
                                color: context.simpulMuted,
                                fontSize: 12,
                              ),
                            )
                          : Column(
                              children: [
                                for (final t in snapshot.tools)
                                  ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            t.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w500,
                                              color: t.disabled
                                                  ? context.simpulMuted
                                                  : null,
                                              decoration: t.disabled
                                                  ? TextDecoration.lineThrough
                                                  : null,
                                            ),
                                          ),
                                        ),
                                        _RiskBadge(risk: t.risk),
                                      ],
                                    ),
                                    subtitle: Text(
                                      t.description.isEmpty
                                          ? loc.toolTimeoutSuffix(t.timeoutSec)
                                          : loc.toolDescriptionWithTimeout(
                                              t.description,
                                              t.timeoutSec,
                                            ),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: context.simpulMuted,
                                        fontSize: 11,
                                      ),
                                    ),
                                    trailing: widget.onSetToolEnabled == null
                                        ? null
                                        : Switch(
                                            key: Key('tool-toggle-${t.name}'),
                                            value: !t.disabled,
                                            onChanged: (v) => _toggleTool(t, v),
                                          ),
                                  ),
                              ],
                            ),
                    ),
                    if (widget.loadMcpConfig != null) ...[
                      _SectionCard(
                        title: loc.mcpConfigTitle(
                          _mcpConfig?.servers.length ?? 0,
                          _mcpConfig?.maxServers ?? 8,
                        ),
                        trailing: _mcpConfigLoading || _mcpConfigUnavailable
                            ? null
                            : FilledButton.tonalIcon(
                                key: const Key('mcp-config-add'),
                                onPressed: () => _openMcpWizard(),
                                icon: const Icon(Icons.add_outlined, size: 18),
                                label: Text(loc.mcpConfigAdd),
                              ),
                        child: _mcpConfigUnavailable
                            ? Text(
                                loc.mcpConfigLoadFailed,                                style: TextStyle(
                                  color: context.simpulMuted,
                                  fontSize: 12,
                                ),
                              )
                            : _mcpConfig == null
                            ? const Padding(
                                padding: EdgeInsets.symmetric(vertical: 8),
                                child: LinearProgressIndicator(minHeight: 2),
                              )
                            : (_mcpConfig!.servers.isEmpty
                                  ? Text(
                                      loc.mcpConfigEmpty,
                                      style: TextStyle(
                                        color: context.simpulMuted,
                                        fontSize: 12,
                                      ),
                                    )
                                  : Column(
                                      children: [
                                        // docs/115: ringkasan health server
                                        // MCP — StatusDot + hitungan dari
                                        // status loader nyata (bukan
                                        // simulasi).
                                        if (snapshot.mcp?.loader
                                            .isNotEmpty ?? false)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: 6,
                                            ),
                                            child: _McpHealthSummary(
                                              loader: snapshot.mcp!.loader,
                                            ),
                                          ),
                                        for (final server
                                            in _mcpConfig!.servers)
                                          _McpConfigTile(
                                            server: server,
                                            loaderStatus: snapshot.mcp?.loader
                                                .where(
                                                  (s) =>
                                                      '${s['id']}' == server.id,
                                                )
                                                .toList()
                                                .firstOrNull,
                                            onEdit: () => _openMcpWizard(
                                              existing: server,
                                            ),
                                            onDelete: () =>
                                                _deleteMcpServer(server),
                                            onToggle: (v) =>
                                                _toggleMcpServer(server, v),
                                          ),
                                      ],
                                    )),
                      ),
                    ] else
                      _SectionCard(
                        title: loc.mcpServersTitle(
                          snapshot.mcp?.configured.length ?? 0,
                        ),
                        child: (snapshot.mcp?.configured.isEmpty ?? true)
                            ? Text(
                                loc.noMcpServers,
                                style: TextStyle(
                                  color: context.simpulMuted,
                                  fontSize: 12,
                                ),
                              )
                            : Column(
                                children: [
                                  for (final server in snapshot.mcp!.configured)
                                    _McpTile(
                                      server: server,
                                      mcp: snapshot.mcp!,
                                    ),
                                ],
                              ),
                      ),
                    if (snapshot.events.isNotEmpty)
                      _SectionCard(
                        title: loc.recentPluginEventsTitle,
                        child: Column(
                          children: [
                            for (final e in snapshot.events)
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  '${e.plugin} \u00b7 ${e.hook}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                subtitle: e.error != null
                                    ? Text(
                                        e.error!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: context.simpulDanger,
                                          fontSize: 11,
                                        ),
                                      )
                                    : (e.detail == null
                                          ? null
                                          : Text(
                                              e.detail!,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: context.simpulMuted,
                                                fontSize: 11,
                                              ),
                                            )),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _PluginCard extends StatelessWidget {
  const _PluginCard({required this.plugin, this.onConsent});

  final PluginItem plugin;
  final Future<String> Function(String plugin, String action)? onConsent;

  Future<void> _submit(BuildContext context, String action) async {
    final callback = onConsent;
    if (callback == null) return;
    final loc = locOf(context);
    final messenger = ScaffoldMessenger.of(context);
    final okColor = context.simpulSuccess;
    final failColor = context.simpulDanger;
    try {
      final message = await callback(plugin.id, action);
      messenger.showSnackBar(
        SnackBar(backgroundColor: okColor, content: Text(message)),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: failColor,
          content: Text(loc.consentFailed(action, plugin.id, e.toString())),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
        border: Border.all(color: context.simpulBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.extension_outlined, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    plugin.id,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
              _StatusBadge(plugin: plugin),
            ],
          ),
          if (plugin.granted.isNotEmpty || plugin.requested.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final p in plugin.granted)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: context.simpulSuccess.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      loc.grantedBadge(p),
                      style: TextStyle(
                        color: context.simpulSuccess,
                        fontSize: 11,
                      ),
                    ),
                  ),
                for (final p in plugin.requested.where(
                  (p) => !plugin.granted.contains(p),
                ))
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: context.simpulWarn.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      loc.requestedBadge(p),
                      style: TextStyle(color: context.simpulWarn, fontSize: 11),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              const Spacer(),
              if (onConsent != null) ...[
                if (plugin.pending)
                  FilledButton(
                    onPressed: () => _submit(context, 'grant'),
                    child: Text(loc.approveButton),
                  )
                else
                  TextButton(
                    onPressed: () => _submit(context, 'revoke'),
                    child: Text(loc.revokeConsentButton),
                  ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.plugin});

  final PluginItem plugin;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final (label, color) = plugin.pending
        ? (loc.pluginStatusPending, context.simpulWarn)
        : (
            plugin.registered
                ? loc.pluginStatusRegistered
                : loc.pluginStatusInactive,
            plugin.registered ? context.simpulSuccess : context.simpulMuted,
          );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _RiskBadge extends StatelessWidget {
  const _RiskBadge({required this.risk});

  final String risk;

  @override
  Widget build(BuildContext context) {
    final color = switch (risk) {
      'low' => context.simpulSuccess,
      'medium' => context.simpulWarn,
      _ => context.simpulDanger,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(risk, style: TextStyle(color: color, fontSize: 10)),
    );
  }
}

/// docs/115: ringkasan health server MCP — StatusDot + hitungan per
/// kategori status loader nyata (`ready` / gagal / lainnya). Read-only,
/// dari snapshot plugin; tanpa data simulasi.
class _McpHealthSummary extends StatelessWidget {
  const _McpHealthSummary({required this.loader});

  final List<Map<String, dynamic>> loader;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final ready = loader.where((s) => s['status'] == 'ready').length;
    final failed = loader
        .where((s) => s['status'] == 'failed' || s['status'] == 'invalid')
        .length;
    final other = loader.length - ready - failed;
    return Semantics(
      label: [
        if (ready > 0) loc.mcpHealthSummaryReady(ready),
        if (failed > 0) loc.mcpHealthSummaryFailed(failed),
        if (other > 0) loc.mcpHealthSummaryOther(other),
      ].join(', '),
      child: Row(
        children: [
          if (ready > 0)
            _McpHealthCount(
              color: context.simpulSuccess,
              label: loc.mcpHealthSummaryReady(ready),
            ),
          if (failed > 0) ...[
            const SizedBox(width: 10),
            _McpHealthCount(
              color: context.simpulDanger,
              label: loc.mcpHealthSummaryFailed(failed),
            ),
          ],
          if (other > 0) ...[
            const SizedBox(width: 10),
            _McpHealthCount(
              color: context.simpulMuted,
              label: loc.mcpHealthSummaryOther(other),
            ),
          ],
        ],
      ),
    );
  }
}

class _McpHealthCount extends StatelessWidget {
  const _McpHealthCount({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        StatusDot(color: color, size: 6),
        const SizedBox(width: 4),
        ExcludeSemantics(
          child: Text(
            label,
            style: TextStyle(fontSize: 11, color: context.simpulMuted),
          ),
        ),
      ],
    );
  }
}

class _McpTile extends StatelessWidget {
  const _McpTile({required this.server, required this.mcp});
  final McpServerInfo server;
  final McpStatusInfo mcp;

  @override
  Widget build(BuildContext context) {
    final status = mcp.loader
        .where((s) => '${s['id']}' == server.id)
        .toList()
        .firstOrNull;
    final statusLabel =
        '${status?['status'] ?? (server.enabled ? 'unknown' : 'disabled')}';
    final statusColor = switch (statusLabel) {
      'ready' => context.simpulSuccess,
      'failed' || 'invalid' => context.simpulDanger,
      'disabled' || 'empty' => context.simpulMuted,
      _ => context.simpulWarn,
    };
    final detail = '${status?['detail'] ?? ''}';
    final tools = status?['tools'];
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Row(
        children: [
          Expanded(
            child: Text(
              '${server.id} (${server.type})',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              statusLabel,
              style: TextStyle(color: statusColor, fontSize: 10),
            ),
          ),
        ],
      ),
      subtitle: Text(
        [
          'risk ${server.risk}',
          if (tools is num) 'tools ${tools.toInt()}',
          if (detail.isNotEmpty) detail,
          if (server.allow.isNotEmpty) 'allow ${server.allow.join(",")}',
        ].join(' \u00b7 '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: context.simpulMuted, fontSize: 11),
      ),
    );
  }
}

class _McpConfigTile extends StatelessWidget {
  const _McpConfigTile({
    required this.server,
    this.loaderStatus,
    required this.onEdit,
    required this.onDelete,
    required this.onToggle,
  });

  final McpConfigEntry server;
  final Map<String, dynamic>? loaderStatus;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final statusLabel =
        '${loaderStatus?['status'] ?? (server.enabled ? 'unknown' : 'disabled')}';
    final statusColor = switch (statusLabel) {
      'ready' => context.simpulSuccess,
      'failed' || 'invalid' => context.simpulDanger,
      'disabled' || 'empty' => context.simpulMuted,
      _ => context.simpulWarn,
    };
    final detail = '${loaderStatus?['detail'] ?? ''}';
    final tools = loaderStatus?['tools'];
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Row(
        children: [
          Expanded(
            child: Text(
              '${server.id} (${server.type})',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
          ),
          _RiskBadge(risk: server.risk),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              statusLabel,
              style: TextStyle(color: statusColor, fontSize: 10),
            ),
          ),
        ],
      ),
      subtitle: Text(
        [
          if (server.command != null) server.command!,
          if (server.url != null) server.url!,
          if (tools is num) loc.mcpToolsLoaded(tools.toInt()),
          if (detail.isNotEmpty) detail,
          loc.mcpAllowSummary(server.allow.length),
        ].join(' \u00b7 '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: context.simpulMuted, fontSize: 11),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            key: Key('mcp-config-toggle-${server.id}'),
            value: server.enabled,
            onChanged: onToggle,
          ),
          IconButton(
            key: Key('mcp-config-edit-${server.id}'),
            tooltip: loc.mcpConfigEdit,
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined, size: 18),
          ),
          IconButton(
            key: Key('mcp-config-delete-${server.id}'),
            tooltip: loc.mcpConfigDeleteAction,
            onPressed: onDelete,
            icon: Icon(
              Icons.delete_outline,
              size: 18,
              color: context.simpulDanger,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child, this.trailing});

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
        border: Border.all(color: context.simpulBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 4),
          child,
        ],
      ),
    );
  }
}
