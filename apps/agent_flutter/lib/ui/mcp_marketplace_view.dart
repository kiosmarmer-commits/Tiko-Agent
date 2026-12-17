import 'package:flutter/material.dart';

import '../l10n/loc.dart';
import 'page_header.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

/// MCP Marketplace: pencarian read-only di registry resmi
/// (`GET /v1/mcp/registry/search`) + preview config (`POST
/// /v1/mcp/registry/preview`) + pemasangan lewat jalur yang sama dengan
/// wizard (`POST /v1/mcp/config` — [onInstall]). Anti rug-pull: GUI tidak
/// pernah menulis config di luar endpoint yang diaudit, dan pemasangan
/// selalu menampilkan snippet + catatan untuk review operator dulu.
class McpMarketplaceView extends StatefulWidget {
  const McpMarketplaceView({
    super.key,
    required this.online,
    this.onSearch,
    this.onPreview,
    this.onInstall,
  });

  final bool online;
  final Future<Map<String, dynamic>> Function(String query)? onSearch;
  final Future<Map<String, dynamic>> Function(
          String name, List<String> allow, String risk, bool enabled)?
      onPreview;
  final Future<void> Function(Map<String, dynamic> body)? onInstall;

  @override
  State<McpMarketplaceView> createState() => _McpMarketplaceViewState();
}

class _McpMarketplaceViewState extends State<McpMarketplaceView> {
  final TextEditingController _query = TextEditingController();
  List<Map<String, dynamic>>? _results;
  bool _searching = false;
  String? _searchError;
  bool _installing = false;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _query.text.trim();
    if (q.isEmpty || widget.onSearch == null) return;
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final payload = await widget.onSearch!(q);
      if (!mounted) return;
      final servers = payload['servers'];
      setState(() {
        _results = [
          for (final s in (servers is List ? servers : const []))
            if (s is Map<String, dynamic>) s,
        ];
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searchError = '$e';
        _results = null;
      });
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _openPreview(Map<String, dynamic> server) async {
    final loc = locOf(context);
    final name = '${server['name'] ?? ''}';
    if (name.isEmpty || widget.onPreview == null) return;

    final allowController = TextEditingController();
    var risk = 'medium';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(loc.mcpMarketPreviewTitle(name)),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${server['description'] ?? ''}',
                    style: Theme.of(dialogContext).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('mcp-market-allow-field'),
                    controller: allowController,
                    maxLines: 3,
                    minLines: 2,
                    decoration: InputDecoration(
                      labelText: loc.mcpMarketAllowLabel,
                      hintText: 'search, fetch',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(loc.mcpMarketRiskLabel),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final r in const ['medium', 'high'])
                        ChoiceChip(
                          label: Text(r),
                          selected: r == risk,
                          onSelected: (_) => setDialogState(() => risk = r),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(loc.cancel),
            ),
            FilledButton(
              key: const Key('mcp-market-preview-btn'),
              onPressed: () {
                final allowList = [
                  for (final a in allowController.text.split(','))
                    if (a.trim().isNotEmpty) a.trim(),
                ];
                if (allowList.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(loc.mcpMarketAllowRequired)),
                  );
                  return;
                }
                Navigator.of(dialogContext).pop(true);
              },
              child: Text(loc.mcpMarketPreviewButton),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;

    final allow = [
      for (final a in allowController.text.split(','))
        if (a.trim().isNotEmpty) a.trim(),
    ];
    if (allow.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(loc.mcpMarketAllowRequired)),
      );
      return;
    }

    setState(() => _installing = true);
    Map<String, dynamic>? preview;
    String? previewError;
    try {
      preview = await widget.onPreview!(name, allow, risk, true);
    } catch (e) {
      previewError = '$e';
    }
    if (!mounted) return;
    setState(() => _installing = false);
    if (previewError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(loc.mcpMarketPreviewFailed(previewError))),
      );
      return;
    }
    if (preview == null) return;
    if (!mounted) return;
    await _confirmInstall(preview, allow, risk);
  }

  Future<void> _confirmInstall(
    Map<String, dynamic> preview,
    List<String> allow,
    String risk,
  ) async {
    final loc = locOf(context);
    final entry = preview['entry'];
    final configId = '${preview['config_id'] ?? ''}';
    if (entry is! Map<String, dynamic> || configId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            loc.mcpMarketPreviewFailed('${preview['snippet'] ?? '-'}'),
          ),
        ),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.mcpMarketInstallTitle(configId)),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(dialogContext)
                        .colorScheme
                        .surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SelectableText(
                    '${preview['snippet'] ?? ''}',
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                ),
                const SizedBox(height: 12),
                for (final note
                    in (preview['catatan'] is List
                        ? (preview['catatan'] as List)
                        : const []))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '· $note',
                      style: Theme.of(dialogContext).textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(loc.cancel),
          ),
          FilledButton(
            key: const Key('mcp-market-install-btn'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(loc.mcpMarketInstallButton),
          ),
        ],
      ),
    );
    if (ok != true || widget.onInstall == null) return;

    setState(() => _installing = true);
    try {
      await widget.onInstall!({
        'id': configId,
        ...entry,
        'allow': allow,
        'risk': risk,
        'enabled': true,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(loc.mcpMarketInstalled(configId))),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(loc.mcpMarketInstallFailed(configId, '$e'))),
      );
    } finally {
      if (mounted) setState(() => _installing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final results = _results;
    return Column(
      children: [
        PageHeader(
          title: loc.mcpMarketTitle,
          subtitle: loc.mcpMarketSubtitle,
          online: online,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('mcp-market-search-field'),
                  controller: _query,
                  onSubmitted: (_) => _search(),
                  decoration: InputDecoration(
                    labelText: loc.mcpMarketSearchLabel,
                    hintText: 'github, filesystem, sqlite',
                    prefixIcon: const Icon(Icons.search_outlined),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const Key('mcp-market-search-btn'),
                onPressed: _searching ? null : _search,
                icon: _searching
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.travel_explore),
                label: Text(loc.mcpMarketSearchButton),
              ),
            ],
          ),
        ),
        if (_installing) StatusViews.loadingBanner(context),
        if (_searchError != null)
          StatusViews.errorBanner(context, _searchError!,
              onRetry: _search),
        Expanded(
          child: results == null
              ? StatusViews.empty(context, message: loc.mcpMarketEmpty)
              : results.isEmpty
                  ? StatusViews.empty(context, message: loc.mcpMarketNoResult)
                  : RefreshIndicator(
                      onRefresh: () async => await _search(),
                      child: ListView(
                        padding: const EdgeInsets.only(bottom: 16),
                        children: [
                          for (final server in results)
                            _ServerCard(
                              server: server,
                              onPreview: _installing
                                  ? null
                                  : () => _openPreview(server),
                            ),
                        ],
                      ),
                    ),
        ),
      ],
    );
  }

  bool get online => widget.online;
}

class _ServerCard extends StatelessWidget {
  const _ServerCard({required this.server, this.onPreview});

  final Map<String, dynamic> server;
  final VoidCallback? onPreview;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final packages = [
      for (final p in (server['packages'] as List? ?? const []))
        if (p is Map) '${p['identifier'] ?? p}',
    ];
    final remotes = [
      for (final r in (server['remotes'] as List? ?? const []))
        if (r is Map) '${r['url'] ?? r}',
    ];
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: ListTile(
        title: Text(
          '${server['name'] ?? '-'}',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if ('${server['description'] ?? ''}'.isNotEmpty)
              Text(
                '${server['description']}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            const SizedBox(height: 2),
            Text(
              [
                'v${server['version'] ?? '-'}',
                for (final p in packages) p,
                for (final r in remotes) r,
              ].join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        trailing: FilledButton.tonal(
          key: Key('mcp-market-open-${server['name'] ?? ''}'),
          onPressed: onPreview,
          child: Text(loc.mcpMarketPreviewShort),
        ),
      ),
    );
  }
}
