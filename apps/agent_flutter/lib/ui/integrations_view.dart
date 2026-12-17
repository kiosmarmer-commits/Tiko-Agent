import 'dart:convert';
import 'refresh_icon_button.dart';

import 'package:flutter/material.dart';

import '../l10n/loc.dart';
import '../ui/theme.dart';
import 'package:tiko_widgets/tiko_widgets.dart';
import 'page_header.dart';

/// Halaman Integrasi (GUI-P0): status webhook GitHub, daftar webhook
/// inbound (secret masked), dan watchlist feed RSS/Atom — lewat REST
/// `GET /v1/integrations`, `GET/POST/DELETE /v1/feeds*`, dan
/// `POST /v1/feeds/{id}/check`.
class IntegrationsPage extends StatefulWidget {
  const IntegrationsPage({
    super.key,
    required this.integrations,
    required this.feeds,
    required this.online,
    required this.loading,
    this.error,
    this.onRefresh,
    this.onAddFeed,
    this.onDeleteFeed,
    this.onCheckFeed,
  });

  final Map<String, dynamic>? integrations;
  final List<Map<String, dynamic>> feeds;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;
  final Future<void> Function(String url)? onAddFeed;
  final Future<void> Function(String id)? onDeleteFeed;
  final Future<Map<String, dynamic>> Function(String id)? onCheckFeed;

  @override
  State<IntegrationsPage> createState() => _IntegrationsPageState();
}

class _IntegrationsPageState extends State<IntegrationsPage> {
  final _urlController = TextEditingController();
  bool _adding = false;
  String _checkingId = '';

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _addFeed() async {
    final callback = widget.onAddFeed;
    final url = _urlController.text.trim();
    if (callback == null || url.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final okColor = context.simpulSuccess;
    final failColor = context.simpulDanger;
    final loc = locOf(context);
    setState(() => _adding = true);
    try {
      await callback(url);
      _urlController.clear();
      messenger.showSnackBar(SnackBar(
        backgroundColor: okColor,
        content: Text(loc.feedAdded),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(
        backgroundColor: failColor,
        content: Text(loc.feedAddFailed('$e')),
      ));
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _deleteFeed(BuildContext context, String id, String url) async {
    final callback = widget.onDeleteFeed;
    if (callback == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final okColor = context.simpulSuccess;
    final failColor = context.simpulDanger;
    final loc = locOf(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.deleteFeedTitle),
        content: Text(loc.deleteFeedBody(url)),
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
    if (confirmed != true) return;
    try {
      await callback(id);
      messenger.showSnackBar(SnackBar(
        backgroundColor: okColor,
        content: Text(loc.feedDeleted),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(
        backgroundColor: failColor,
        content: Text(loc.feedDeleteFailed('$e')),
      ));
    }
  }

  Future<void> _checkFeed(BuildContext context, String id) async {
    final callback = widget.onCheckFeed;
    if (callback == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final okColor = context.simpulSuccess;
    final failColor = context.simpulDanger;
    final loc = locOf(context);
    setState(() => _checkingId = id);
    try {
      final result = await callback(id);
      var newCount = 0;
      try {
        final content = result['content'];
        if (content is String && content.isNotEmpty) {
          final decoded = const JsonDecoder().convert(content);
          if (decoded is Map && decoded['new_count'] is int) {
            newCount = decoded['new_count'] as int;
          }
        }
      } catch (_) {
        // best-effort: konten tidak selalu JSON
      }
      messenger.showSnackBar(SnackBar(
        backgroundColor: okColor,
        content: Text(newCount > 0
            ? loc.feedCheckResult(newCount)
            : loc.feedCheckNoNew),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(
        backgroundColor: failColor,
        content: Text(loc.feedCheckFailed('$e')),
      ));
    } finally {
      if (mounted) setState(() => _checkingId = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final integrations = widget.integrations;
    final github = integrations?['github_webhook'] as Map<String, dynamic>?;
    final webhooksIn =
        (integrations?['webhooks_in'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
    final githubActive = github?['active'] == true;

    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            title: loc.integrationsTitle,
            subtitle: loc.integrationsSubtitle,
            online: widget.online,
            trailing: RefreshIconButton(
                  tooltip: loc.refreshLabel,
                  onPressed: widget.onRefresh,
                  refreshing: widget.loading,
                ),
          ),
          Expanded(
            child: widget.loading
                ? StatusViews.loadingBanner(context)
                : widget.error != null
                    ? StatusViews.errorBanner(
                        context,
                        widget.error!,
                        onRetry: widget.onRefresh,
                      )
                    : ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          _card(
                            title: loc.sectionGithubWebhook,
                            icon: Icons.merge_outlined,
                            child: github == null
                                ? Text(loc.integrationsLoadFailed('-'),
                                    style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant))
                                : Row(
                                    children: [
                                      Icon(
                                        githubActive
                                            ? Icons.check_circle_outlined
                                            : Icons.info_outline,
                                        size: 18,
                                        color: githubActive
                                            ? context.simpulSuccess
                                            : Theme.of(context)
                                                .colorScheme
                                                .onSurfaceVariant,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          githubActive
                                              ? loc.githubWebhookActive(
                                                  '${github['route'] ?? '/webhooks/github'}')
                                              : loc.githubWebhookInactive(
                                                  '${github['secret_env'] ?? 'GITHUB_WEBHOOK_SECRET'}'),
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                          const SizedBox(height: 12),
                          _card(
                            title: loc.sectionWebhooksIn,
                            icon: Icons.sensors_outlined,
                            child: webhooksIn.isEmpty
                                ? Text(
                                    loc.webhooksInEmpty,
                                    style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant),
                                  )
                                : Column(
                                    children: [
                                      for (final wh in webhooksIn)
                                        ListTile(
                                          dense: true,
                                          contentPadding: EdgeInsets.zero,
                                          leading: const Icon(Icons.webhook),
                                          title: Text('${wh['id'] ?? ''}'),
                                          subtitle: Text(
                                              '${loc.webhookInTarget('${wh['target'] ?? ''}')} · ${loc.webhookInSecret('${wh['secret_masked'] ?? '****'}')}'),
                                          trailing: Text(
                                            '${wh['mode'] ?? ''}',
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall,
                                          ),
                                        ),
                                    ],
                                  ),
                          ),
                          const SizedBox(height: 12),
                          _card(
                            title: loc.sectionFeeds,
                            icon: Icons.rss_feed_outlined,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _urlController,
                                        decoration: InputDecoration(
                                          labelText: loc.feedUrlLabel,
                                          isDense: true,
                                          border: const OutlineInputBorder(),
                                        ),
                                        onSubmitted: (_) => _addFeed(),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    FilledButton.icon(
                                      onPressed:
                                          _adding ? null : () => _addFeed(),
                                      icon: _adding
                                          ? const SizedBox(
                                              width: 14,
                                              height: 14,
                                              child:
                                                  CircularProgressIndicator(
                                                      strokeWidth: 2),
                                            )
                                          : const Icon(Icons.add_outlined, size: 16),
                                      label: Text(loc.feedAdd),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                if (widget.feeds.isEmpty)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 8),
                                    child: Text(
                                      loc.feedsEmpty,
                                      style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant),
                                    ),
                                  )
                                else
                                  for (final feed in widget.feeds)
                                    ListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      leading: const Icon(Icons.rss_feed),
                                      title: Text('${feed['url'] ?? ''}'),
                                      subtitle: Text('${feed['added_at'] ?? ''}'),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            tooltip: _checkingId ==
                                                    '${feed['id']}'
                                                ? loc.feedCheckRunning
                                                : loc.feedCheckNow,
                                            onPressed: _checkingId ==
                                                    '${feed['id']}'
                                                ? null
                                                : () => _checkFeed(
                                                    context,
                                                    '${feed['id']}'),
                                            icon: _checkingId == '${feed['id']}'
                                                ? const SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child:
                                                        CircularProgressIndicator(
                                                            strokeWidth: 2),
                                                  )
                                                : const Icon(
                                                    Icons.sync, size: 20),
                                          ),
                                          IconButton(
                                            tooltip: loc.delete,
                                            onPressed: () => _deleteFeed(
                                                context,
                                                '${feed['id']}',
                                                '${feed['url'] ?? ''}'),
                                            icon: const Icon(
                                                Icons.delete_outline,
                                                size: 20),
                                          ),
                                        ],
                                      ),
                                    ),
                              ],
                            ),
                          ),
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  Widget _card({
    required String title,
    required IconData icon,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.simpulBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18),
              const SizedBox(width: 8),
              Text(title,
                  style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}
