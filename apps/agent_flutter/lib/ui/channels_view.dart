import 'package:flutter/material.dart';
import 'refresh_icon_button.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import '../ui/theme.dart';
import 'page_header.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

/// Channels setup (GUI-P1-07 + GUI-P2): status channel gateway aktif + nama
/// variabel env yang mengonfigurasinya, plus form kredensial per channel —
/// nilai disimpan daemon ke gateway.env (0600) lalu restart. Nilai rahasia
/// tidak pernah ditampilkan/dikirim balik ke GUI.
class ChannelsPage extends StatelessWidget {
  const ChannelsPage({
    super.key,
    required this.snapshot,
    required this.online,
    required this.loading,
    this.error,
    this.onRefresh,
    this.onSetChannelEnv,
  });

  final ChannelsSnapshot? snapshot;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;

  /// GUI-P2: simpan env var channel (null = sembunyikan tombol konfigurasi).
  final Future<Map<String, dynamic>> Function(
    String channel,
    Map<String, String> values,
  )?
  onSetChannelEnv;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final snapshot = this.snapshot;
    final activeCount = snapshot?.channels.where((c) => c.active).length ?? 0;
    return Column(
      children: [
        PageHeader(
          title: 'Channels',
          subtitle: snapshot == null
              ? loc.channelsSubtitleEmpty
              : loc.channelsSubtitle(snapshot.channels.length, activeCount),
          online: online,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (onRefresh != null)
                RefreshIconButton(
                  tooltip: loc.reloadTooltip,
                  onPressed: onRefresh,
                  refreshing: loading,
                ),
            ],
          ),
        ),
        if (loading) StatusViews.loadingBanner(context),
        if (error != null)
          StatusViews.errorBanner(context, error!, onRetry: onRefresh),
        Expanded(
          child: snapshot == null
              ? StatusViews.empty(context, message: loc.noChannelData)
              : ListView(
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [
                    _SectionCard(
                      title: loc.setupTitle,
                      child: Text(
                        onSetChannelEnv == null
                            ? loc.channelsSetupBody
                            : loc.channelsSetupEditableBody,
                        style: TextStyle(
                          color: context.simpulMuted,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    ...snapshot.channels.map(
                      (c) => _ChannelCard(
                        channel: c,
                        onSetEnv: onSetChannelEnv == null
                            ? null
                            : (values) => onSetChannelEnv!(c.channel, values),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _ChannelCard extends StatelessWidget {
  const _ChannelCard({required this.channel, this.onSetEnv});

  final ChannelInfo channel;
  final Future<Map<String, dynamic>> Function(Map<String, String> values)?
  onSetEnv;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final color = channel.active ? context.simpulSuccess : context.simpulMuted;
    final setCount = channel.envSet.values.where((s) => s).length;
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
              Icon(_iconFor(channel.channel), size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    channel.channel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  channel.active ? loc.mcpActive : loc.mcpInactive,
                  style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (onSetEnv != null) ...[
                const SizedBox(width: 8),
                IconButton(
                  key: Key('channel-env-open-${channel.channel}'),
                  tooltip: loc.channelConfigure,
                  icon: const Icon(Icons.tune, size: 18),
                  onPressed: () => _openEnvDialog(context),
                ),
              ],
            ],
          ),
          if (channel.env.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final e in channel.env)
                  _EnvChip(name: e, set: channel.envSet[e] ?? false),
              ],
            ),
            if (onSetEnv != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  loc.channelEnvProgress(setCount, channel.env.length),
                  style: TextStyle(color: context.simpulMuted, fontSize: 11),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _openEnvDialog(BuildContext context) async {
    final result = await showChannelEnvDialog(
      context,
      channel: channel,
      onSetEnv: onSetEnv!,
    );
    if (result != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(locOf(context).channelEnvSaved(channel.channel)),
        ),
      );
    }
  }

  IconData _iconFor(String channel) => switch (channel) {
    'telegram' => Icons.send_outlined,
    'discord' => Icons.forum_outlined,
    'email' || 'imap' => Icons.alternate_email,
    'whatsapp' => Icons.chat_outlined,
    'slack' => Icons.workspaces_outlined,
    'signal' => Icons.wifi_tethering_outlined,
    'matrix' => Icons.grid_view_outlined,
    'openai' => Icons.api_outlined,
    'http' => Icons.public_outlined,
    _ => Icons.more_horiz,
  };
}

/// Chip status env var: nama + indikator sudah/belum diisi (tanpa nilai).
class _EnvChip extends StatelessWidget {
  const _EnvChip({required this.name, required this.set});

  final String name;
  final bool set;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final color = set ? context.simpulSuccess : context.simpulMuted;
    return Container(
      key: Key('channel-env-chip-$name'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            set ? Icons.check_circle_outlined : Icons.radio_button_unchecked,
            size: 12,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            set
                ? loc.channelEnvSetName(name)
                : loc.channelEnvSetUnsetName(name),
            style: TextStyle(color: color, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

/// Dialog form kredensial channel (GUI-P2): satu TextField per env var.
/// Field secret (TOKEN/SECRET/PASSWORD/KEY) ditutupi; nilai kosong tidak
/// dikirim (env lama di daemon tetap terjaga). Hasil non-null berarti sukses.
Future<Map<String, dynamic>?> showChannelEnvDialog(
  BuildContext context, {
  required ChannelInfo channel,
  required Future<Map<String, dynamic>> Function(Map<String, String> values)
  onSetEnv,
}) {
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (dialogContext) =>
        _ChannelEnvDialog(channel: channel, onSetEnv: onSetEnv),
  );
}

class _ChannelEnvDialog extends StatefulWidget {
  const _ChannelEnvDialog({required this.channel, required this.onSetEnv});

  final ChannelInfo channel;
  final Future<Map<String, dynamic>> Function(Map<String, String> values)
  onSetEnv;

  bool _isSecret(String name) {
    final upper = name.toUpperCase();
    return upper.contains('TOKEN') ||
        upper.contains('SECRET') ||
        upper.contains('PASSWORD') ||
        upper.contains('KEY');
  }

  @override
  State<_ChannelEnvDialog> createState() => _ChannelEnvDialogState();
}

class _ChannelEnvDialogState extends State<_ChannelEnvDialog> {
  late final Map<String, TextEditingController> _controllers = {
    for (final name in widget.channel.env) name: TextEditingController(),
  };
  final _visible = <String, bool>{};
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final values = <String, String>{
      for (final e in _controllers.entries)
        if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
    };
    if (values.isEmpty) {
      setState(() => _error = locOf(context).channelEnvNothingToSave);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await widget.onSetEnv(values);
      if (mounted) Navigator.of(context).pop(result);
    } catch (err) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$err';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return AlertDialog(
      key: const Key('channel-env-dialog'),
      title: Text(loc.channelEnvTitle(widget.channel.channel)),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              loc.channelEnvHelp,
              style: TextStyle(color: context.simpulMuted, fontSize: 12),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final name in widget.channel.env) ...[
                      TextFormField(
                        key: Key('channel-env-field-$name'),
                        controller: _controllers[name],
                        obscureText:
                            widget._isSecret(name) &&
                            !(_visible[name] ?? false),
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(
                          labelText: name,
                          suffixIcon: widget._isSecret(name)
                              ? IconButton(
                                  tooltip: (_visible[name] ?? false)
                                      ? loc.hide
                                      : loc.show,
                                  icon: Icon(
                                    (_visible[name] ?? false)
                                        ? Icons.visibility_off
                                        : Icons.visibility,
                                    size: 18,
                                  ),
                                  onPressed: () => setState(
                                    () => _visible[name] =
                                        !(_visible[name] ?? false),
                                  ),
                                )
                              : (widget.channel.envSet[name] ?? false)
                              ? Icon(
                                  Icons.check_circle_outlined,
                                  size: 18,
                                  color: context.simpulSuccess,
                                )
                              : null,
                          helperText: (widget.channel.envSet[name] ?? false)
                              ? loc.channelEnvAlreadySet
                              : null,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                loc.channelEnvSaveFailed(_error!),
                style: TextStyle(color: context.simpulDanger, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('channel-env-cancel'),
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: Text(loc.cancel),
        ),
        FilledButton(
          key: const Key('channel-env-save'),
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(loc.channelEnvSave),
        ),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child});

  final String title;
  final Widget child;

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
          Semantics(
            header: true,
            child: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
          const SizedBox(height: 4),
          child,
        ],
      ),
    );
  }
}
