import 'result_snack.dart';
import 'package:flutter/material.dart';
import 'refresh_icon_button.dart';

import '../data/models.dart';
import '../l10n/generated/app_localizations.dart';
import '../l10n/loc.dart';
import '../ui/theme.dart';
import 'page_header.dart';
import 'provider_config_wizard.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

/// Provider & Model Manager (GUI-P1-05): daftar provider chat + health
/// circuit breaker, mapping tier router, dan override `/model` per sesi —
/// paritas dengan command `/model` di chat, lewat REST
/// `GET /v1/providers` + `POST /v1/providers/session`.
///
/// GUI-P0 wizard: section Konfigurasi Provider di atas daftar — tambah/
/// ubah/hapus entry `providers.chat` di config (atomic + revisi) via
/// callback opsional; null → section tersembunyi (daemon lama).
class ProviderManagerPage extends StatefulWidget {
  const ProviderManagerPage({
    super.key,
    required this.snapshot,
    required this.availableSessions,
    required this.online,
    required this.loading,
    this.error,
    this.onRefresh,
    this.onSetSessionProvider,
    this.loadProviderConfig,
    this.onUpsertProviderConfig,
    this.onSetDefaultProvider,
    this.loadProviderRevisions,
    this.onRollbackProviderConfig,
    this.onDeleteProviderConfig,
    this.onTestProvider,
    this.onReloadProviders,
  });

  final ProvidersSnapshot? snapshot;
  final List<String> availableSessions;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;

  /// [sessionId] + argumen provider (id atau `default`). False bila provider
  /// tidak dikenal.
  final Future<bool> Function(String sessionId, String providerArg)?
  onSetSessionProvider;

  /// Provider config wizard (GUI-P0). Null → section config disembunyikan.
  final Future<ProviderConfigSnapshot?> Function()? loadProviderConfig;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  onUpsertProviderConfig;
  /// Jadikan entry sebagai `providers.default_chat` (GUI-P3). Null → tombol
  /// jadikan-default disembunyikan (daemon lama).
  final Future<Map<String, dynamic>> Function(String id)?
  onSetDefaultProvider;
  /// Riwayat revisi config untuk section rollback. Null → section disembunyikan.
  final Future<List<Map<String, dynamic>>?> Function()? loadProviderRevisions;
  final Future<Map<String, dynamic>> Function(int revision)?
  onRollbackProviderConfig;
  final Future<Map<String, dynamic>> Function(String id)?
  onDeleteProviderConfig;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  onTestProvider;

  /// Hot-reload provider config (GUI-P3): apply tanpa restart. Null →
  /// perubahan tetap butuh restart daemon.
  final Future<Map<String, dynamic>> Function()? onReloadProviders;

  @override
  State<ProviderManagerPage> createState() => _ProviderManagerPageState();
}

class _ProviderManagerPageState extends State<ProviderManagerPage> {
  ProviderConfigSnapshot? _config;
  bool _configLoading = false;
  bool _configUnavailable = false;
  String? _configError;
  List<Map<String, dynamic>>? _revisions;
  bool _revisionsLoading = false;

  @override
  void initState() {
    super.initState();
    if (widget.loadProviderConfig != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reloadConfig());
    }
    if (widget.loadProviderRevisions != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reloadRevisions());
    }
  }

  Future<void> _reloadRevisions() async {
    final loader = widget.loadProviderRevisions;
    if (loader == null || _revisionsLoading) return;
    setState(() => _revisionsLoading = true);
    try {
      final list = await loader();
      if (!mounted) return;
      setState(() => _revisions = list);
    } catch (_) {
      if (mounted) setState(() => _revisions = null);
    } finally {
      if (mounted) setState(() => _revisionsLoading = false);
    }
  }

  Future<void> _reloadConfig() async {
    final loader = widget.loadProviderConfig;
    if (loader == null || _configLoading) return;
    setState(() {
      _configLoading = true;
      _configError = null;
    });
    try {
      final snap = await loader();
      if (!mounted) return;
      setState(() {
        _config = snap;
        _configUnavailable = snap == null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _configUnavailable = true;
        _configError = '$e';
      });
    } finally {
      if (mounted) setState(() => _configLoading = false);
    }
  }

  Future<void> _openWizard({ProviderConfigEntry? existing}) async {
    final loc = locOf(context);
    final upsert = widget.onUpsertProviderConfig;
    final test = widget.onTestProvider;
    if (upsert == null || test == null) return;
    final presets = _config?.presets ?? const <ProviderPresetInfo>[];
    final body = await showProviderConfigWizard(
      context,
      presets: presets,
      existing: existing,
      onTest: test,
    );
    if (body == null || !mounted) return;
    try {
      final result = await upsert(body);
      await _reloadConfig();
      final id = '${result['id'] ?? body['id']}';
      final revision = result['revision'] is int
          ? result['revision'] as int
          : 0;
      final hotApplied = await _tryHotReload();
      if (!mounted) return;
      showStatusSnack(
        context,
        ok: true,
        message: hotApplied
            ? loc.providerConfigSavedHot(id)
            : loc.providerConfigSaved(id, revision),
      );
    } catch (e) {
      if (!mounted) return;
      showStatusSnack(context, ok: false, message: '$e');
    }
  }

  /// Jadikan provider sebagai default_chat. Tersimpan via daemon lalu dicoba
  /// hot-reload; bila reload gagal, perubahan tetap tersimpan (restart needed).
  Future<void> _setDefault(ProviderConfigEntry entry) async {
    final loc = locOf(context);
    final setter = widget.onSetDefaultProvider;
    if (setter == null) return;
    try {
      await setter(entry.id);
      await _reloadConfig();
      final hotApplied = await _tryHotReload();
      if (!mounted) return;
      showStatusSnack(
        context,
        ok: true,
        message: hotApplied
            ? loc.providerDefaultSetOk(entry.id)
            : loc.providerDefaultSetRestart(entry.id),
      );
    } catch (e) {
      if (!mounted) return;
      showStatusSnack(
        context,
        ok: false,
        message: loc.providerDefaultSetFailed('$e'),
      );
    }
  }

  /// Hot-reload provider (GUI-P3). Return true bila berhasil di-apply tanpa
  /// restart; false bila callback tak tersedia/gagal (perubahan tetap
  /// tersimpan — berlaku setelah restart).
  Future<bool> _tryHotReload() async {
    final reload = widget.onReloadProviders;
    if (reload == null) return false;
    try {
      await reload();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _hotReloadManual() async {
    final loc = locOf(context);
    final reload = widget.onReloadProviders;
    if (reload == null) return;
    setState(() => _configLoading = true);
    try {
      final result = await reload();
      final count = result['providers'] is List
          ? (result['providers'] as List).length
          : 0;
      await _reloadConfig();
      if (!mounted) return;
      showStatusSnack(context, ok: true, message: loc.providerReloaded(count));
    } catch (e) {
      if (!mounted) return;
      showStatusSnack(context, ok: false, message: loc.providerReloadFailed('$e'));
    } finally {
      if (mounted) setState(() => _configLoading = false);
    }
  }

  Future<void> _deleteProvider(ProviderConfigEntry entry) async {
    final loc = locOf(context);
    final deleter = widget.onDeleteProviderConfig;
    if (deleter == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.providerConfigDeleteConfirmTitle(entry.id)),
        content: Text(loc.providerConfigDeleteConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(loc.cancel),
          ),
          FilledButton(
            key: const Key('provider-config-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(loc.providerConfigDelete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final result = await deleter(entry.id);
      await _reloadConfig();
      final id = '${result['id'] ?? entry.id}';
      final hotApplied = await _tryHotReload();
      if (!mounted) return;
      showStatusSnack(
        context,
        ok: true,
        message: hotApplied
            ? loc.providerConfigDeletedHot(id)
            : loc.providerConfigDeleted(id),
      );
    } catch (e) {
      if (!mounted) return;
      showStatusSnack(context, ok: false, message: '$e');
    }
  }

  /// Rollback config ke revisi terpilih setelah konfirmasi. Commit baru
  /// dibuat dengan actor 'rollback'; riwayat tetap append-only.
  Future<void> _rollbackRevision(Map<String, dynamic> entry) async {
    final loc = locOf(context);
    final setter = widget.onRollbackProviderConfig;
    if (setter == null) return;
    final rev = (entry['revision'] as num?)?.toInt() ?? 0;
    if (rev <= 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.providerRollbackConfirmTitle(rev)),
        content: Text(loc.providerRollbackConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(loc.providerRollbackConfirmAction),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final result = await setter(rev);
      await _reloadConfig();
      await _reloadRevisions();
      final hotApplied = await _tryHotReload();
      if (!mounted) return;
      final newRev = result['revision'] is int
          ? result['revision'] as int
          : rev;
      showStatusSnack(
        context,
        ok: true,
        message: hotApplied
            ? loc.providerRollbackOk(rev, newRev)
            : loc.providerRollbackRestart(rev),
      );
    } catch (e) {
      if (!mounted) return;
      showStatusSnack(
        context,
        ok: false,
        message: loc.providerRollbackFailed('$e'),
      );
    }
  }

  Widget _buildConfigSection(AppLocalizations loc) {
    if (widget.loadProviderConfig == null) return const SizedBox.shrink();
    if (_configUnavailable) {
      return _SectionCard(
        title: loc.providerConfigSectionTitle,
        child: Text(
          _configError ?? loc.providerConfigLoadFailed,
          style: TextStyle(color: context.simpulMuted, fontSize: 12),
        ),
      );
    }
    final config = _config;
    return _SectionCard(
      title: loc.providerConfigSectionTitle,
      trailing: _configLoading
          ? const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.onReloadProviders != null)
                  IconButton(
                    key: const Key('provider-config-reload'),
                    tooltip: loc.providerReloadTooltip,
                    onPressed: _hotReloadManual,
                    icon: const Icon(Icons.sync),
                  ),
                IconButton(
                  key: const Key('provider-config-add'),
                  tooltip: loc.providerConfigAdd,
                  onPressed: () => _openWizard(),
                  icon: const Icon(Icons.add_outlined),
                ),
              ],
            ),
      child: config == null
          ? Text(
              loc.loadingLabel,
              style: TextStyle(color: context.simpulMuted, fontSize: 12),
            )
          : config.providers.isEmpty
          ? Text(
              loc.providerConfigEmpty,
              style: TextStyle(color: context.simpulMuted, fontSize: 12),
            )
          : Column(
              children: [
                for (final entry in config.providers)
                  ListTile(
                    key: Key('provider-config-${entry.id}'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      entry.enabled ? Icons.check_circle_outlined : Icons.pause_circle,
                      size: 18,
                      color: entry.enabled
                          ? context.simpulSuccess
                          : context.simpulMuted,
                    ),
                    title: Text(entry.id, style: const TextStyle(fontSize: 13)),
                    subtitle: Text(
                      [
                        entry.type,
                        if (entry.model != null) entry.model!,
                        entry.secretPresent
                            ? loc.providerConfigKeyOk
                            : loc.providerConfigKeyMissing,
                      ].join(' · '),
                      style: TextStyle(
                        color: context.simpulMuted,
                        fontSize: 11,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (entry.id == config.defaultId)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: context.simpulAccent.withValues(
                                alpha: 0.15,
                              ),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              loc.providerConfigDefaultChip,
                              style: TextStyle(
                                color: context.simpulAccentText,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        if (entry.id != config.defaultId &&
                            widget.onSetDefaultProvider != null)
                          IconButton(
                            key: Key(
                              'provider-config-set-default-${entry.id}',
                            ),
                            tooltip: loc.providerSetDefaultTooltip,
                            onPressed: () => _setDefault(entry),
                            icon: const Icon(Icons.star_border, size: 18),
                          ),
                        IconButton(
                          tooltip: loc.providerConfigEditTooltip,
                          onPressed: () => _openWizard(existing: entry),
                          icon: const Icon(Icons.edit, size: 18),
                        ),
                        if (entry.id != config.defaultId)
                          IconButton(
                            tooltip: loc.providerConfigDeleteTooltip,
                            onPressed: () => _deleteProvider(entry),
                            icon: const Icon(Icons.delete_outline, size: 18),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  /// Section riwayat revisi config dengan aksi rollback per revisi (GUI-P3).
  /// Revisi paling baru (HEAD) tidak menampilkan tombol rollback.
  Widget _buildRevisionsSection(AppLocalizations loc) {
    if (widget.loadProviderRevisions == null) return const SizedBox.shrink();
    final revisions = _revisions;
    return _SectionCard(
      title: loc.providerRevisionsTitle,
      trailing: _revisionsLoading
          ? const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : IconButton(
              key: const Key('provider-revisions-reload'),
              tooltip: loc.reloadTooltip,
              onPressed: _reloadRevisions,
              icon: const Icon(Icons.sync, size: 18),
            ),
      child: revisions == null
          ? Text(
              loc.providerConfigLoadFailed,
              style: TextStyle(color: context.simpulMuted, fontSize: 12),
            )
          : revisions.isEmpty
              ? Text(
                  loc.providerRevisionsEmpty,
                  style: TextStyle(color: context.simpulMuted, fontSize: 12),
                )
              : Column(
                  children: [
                    for (var i = 0; i < revisions.length; i++) ...[
                      ListTile(
                        key: Key('provider-revision-${revisions[i]['revision']}'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.history,
                          size: 18,
                          color: context.simpulMuted,
                        ),
                        title: Text(
                          'r${revisions[i]['revision']}',
                          style: const TextStyle(fontSize: 13),
                        ),
                        subtitle: Text(
                          [
                            '${revisions[i]['actor'] ?? '-'}',
                            if (revisions[i]['note'] != null)
                              '${revisions[i]['note']}',
                            if (revisions[i]['at'] != null)
                              '${revisions[i]['at']}',
                          ].join(' · '),
                          style: TextStyle(
                            color: context.simpulMuted,
                            fontSize: 11,
                          ),
                        ),
                        trailing: i > 0 &&
                                widget.onRollbackProviderConfig != null
                            ? IconButton(
                                key: Key(
                                  'provider-revision-rollback-${revisions[i]['revision']}',
                                ),
                                tooltip: loc.providerRollbackTooltip,
                                onPressed: () => _rollbackRevision(revisions[i]),
                                icon: const Icon(Icons.undo, size: 18),
                              )
                            : null,
                      ),
                      const Divider(height: 1),
                    ],
                  ],
                ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final snapshot = widget.snapshot;
    return Column(
      children: [
        PageHeader(
          title: 'Providers',
          subtitle: snapshot == null
              ? loc.providersSubtitleEmpty
              : loc.providersSubtitle(
                  snapshot.providers.length,
                  snapshot.defaultId ?? '-',
                  snapshot.sessionOverrides.length,
                ),
          online: widget.online,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.onSetSessionProvider != null)
                IconButton(
                  tooltip: loc.setSessionOverrideTooltip,
                  onPressed: () => _openOverrideDialog(context),
                  icon: const Icon(Icons.add_outlined),
                ),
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
              ? StatusViews.empty(context, message: loc.noProviderData)
              : ListView(
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [
                    _buildConfigSection(loc),
                    _buildRevisionsSection(loc),
                    ...snapshot.providers.map(
                      (p) => _ProviderCard(
                        provider: p,
                        isDefault: p.id == snapshot.defaultId,
                      ),
                    ),
                    if (snapshot.tiers.isNotEmpty)
                      _SectionCard(
                        title: loc.tierRoutingTitle,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            for (final e in snapshot.tiers.entries)
                              Text(
                                loc.tierRoute(e.key, e.value),
                                style: TextStyle(
                                  color: context.simpulMuted,
                                  fontSize: 12,
                                ),
                              ),
                          ],
                        ),
                      ),
                    _SectionCard(
                      title: loc.sessionOverridesTitle(
                        snapshot.sessionOverrides.length,
                      ),
                      child: snapshot.sessionOverrides.isEmpty
                          ? Text(
                              loc.noOverrides,
                              style: TextStyle(
                                color: context.simpulMuted,
                                fontSize: 12,
                              ),
                            )
                          : Column(
                              children: [
                                for (final e
                                    in snapshot.sessionOverrides.entries)
                                  ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: const Icon(
                                      Icons.model_training,
                                      size: 18,
                                    ),
                                    title: Text(e.key),
                                    subtitle: Text(loc.overrideSuffix(e.value)),
                                    trailing:
                                        widget.onSetSessionProvider == null
                                        ? null
                                        : TextButton(
                                            onPressed: () =>
                                                _setProvider(e.key, 'default'),
                                            child: Text(loc.resetDefault),
                                          ),
                                  ),
                              ],
                            ),
                    ),
                    if (widget.availableSessions.isNotEmpty)
                      _SectionCard(
                        title: loc.overridableSessionsTitle,
                        child: Wrap(
                          spacing: 8,
                          children: [
                            for (final session in widget.availableSessions)
                              if (!snapshot.sessionOverrides.containsKey(
                                session,
                              ))
                                ActionChip(
                                  label: Text(
                                    session,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  onPressed: widget.onSetSessionProvider == null
                                      ? null
                                      : () => _openOverrideDialog(
                                          context,
                                          initialSession: session,
                                        ),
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

  Future<void> _openOverrideDialog(
    BuildContext context, {
    String? initialSession,
  }) async {
    final loc = locOf(context);
    final snapshot = widget.snapshot;
    if (snapshot == null) return;
    final setter = widget.onSetSessionProvider;
    if (setter == null) return;

    final sessionController = TextEditingController(
      text:
          initialSession ??
          (widget.availableSessions.isEmpty
              ? ''
              : widget.availableSessions.first),
    );
    String providerArg = snapshot.defaultId ?? 'default';
    final result = await showDialog<(String, String)?>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.setOverrideTitle),
        content: StatefulBuilder(
          builder: (context, setDialogState) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: sessionController,
                decoration: InputDecoration(
                  labelText: loc.sessionIdLabel,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: providerArg,
                decoration: InputDecoration(
                  labelText: loc.providerLabel,
                  border: const OutlineInputBorder(),
                ),
                items: [
                  if (snapshot.defaultId != null)
                    DropdownMenuItem(
                      value: 'default',
                      child: Text(
                        locOf(context).providerDefaultItem(snapshot.defaultId!),
                      ),
                    ),
                  for (final p in snapshot.providers)
                    DropdownMenuItem(
                      value: p.id,
                      child: Text(
                        p.id == snapshot.defaultId
                            ? locOf(context).providerDefaultSuffix(p.id)
                            : p.id,
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) setDialogState(() => providerArg = v);
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () {
              final session = sessionController.text.trim();
              if (session.isEmpty) return;
              Navigator.of(dialogContext).pop((session, providerArg));
            },
            child: Text(loc.saveButton),
          ),
        ],
      ),
    );
    if (result == null) return;
    final (session, arg) = result;
    try {
      final ok = await setter(session, arg);
      if (!context.mounted) return;
      showStatusSnack(
        context,
        ok: ok,
        message: ok
            ? (arg == 'default'
                  ? loc.sessionResetToast(session)
                  : loc.sessionProviderToast(session, arg))
            : loc.unknownProviderToast(arg),
      );
    } catch (e) {
      if (!context.mounted) return;
      showStatusSnack(context, ok: false, message: loc.setProviderFailed(session, e.toString()));
    }
  }

  Future<void> _setProvider(String sessionId, String arg) async {
    final loc = locOf(context);
    final setter = widget.onSetSessionProvider;
    if (setter == null) return;
    try {
      final ok = await setter(sessionId, arg);
      if (!mounted) return;
      showStatusSnack(
        context,
        ok: ok,
        message: ok
            ? loc.sessionResetToast(sessionId)
            : loc.resetFailedToast(sessionId),
      );
    } catch (e) {
      if (!mounted) return;
      showStatusSnack(context, ok: false, message: loc.resetProviderFailed(sessionId, e.toString()));
    }
  }
}

class _ProviderCard extends StatelessWidget {
  const _ProviderCard({required this.provider, required this.isDefault});

  final ProviderItem provider;
  final bool isDefault;

  @override
  Widget build(BuildContext context) {
    final health = provider.health;
    final phaseColor = switch (health?.phase) {
      'closed' => context.simpulSuccess,
      'half_open' => context.simpulWarn,
      'open' => context.simpulDanger,
      _ => context.simpulMuted,
    };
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
                    provider.id,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
              if (isDefault)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: phaseColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    locOf(context).providerDefaultTag,
                    style: TextStyle(
                      color: context.simpulAccentText,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: phaseColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  health?.phase ?? 'unknown',
                  style: TextStyle(
                    color: phaseColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              'tools ${provider.toolCalling ? '\u2713' : '\u2717'}',
              'vision ${provider.vision ? '\u2713' : '\u2717'}',
              'streaming ${provider.streaming ? '\u2713' : '\u2717'}',
              if (provider.maxContext > 0) 'context ${provider.maxContext}',
            ].join(' \u00b7 '),
            style: TextStyle(color: context.simpulMuted, fontSize: 12),
          ),
          if (health != null) ...[
            const SizedBox(height: 4),
            Text(
              [
                'sukses ${health.successes}',
                'gagal ${health.failures}',
                'latensi ${health.lastLatencyMs.toStringAsFixed(0)}ms',
                if (health.lastError != null) 'error terakhir ada',
              ].join(' \u00b7 '),
              style: TextStyle(color: context.simpulMuted, fontSize: 12),
            ),
            if (health.lastError != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  health.lastError!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: context.simpulDanger, fontSize: 12),
                ),
              ),
          ],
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
