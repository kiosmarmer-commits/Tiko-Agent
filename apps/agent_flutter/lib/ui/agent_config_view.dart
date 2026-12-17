import 'package:flutter/material.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

import '../l10n/generated/app_localizations.dart';
import '../l10n/loc.dart';
import 'page_header.dart';
import 'refresh_icon_button.dart';
import 'theme.dart';

/// Pengaturan algoritma agent (fase 56 fase B): render snapshot whitelist
/// dari `GET /v1/config/agent` (toggle bool, input angka ber-rentang,
/// pilihan enum, teks, daftar) dan kirim perubahan via
/// `PATCH /v1/config/agent` — all-or-nothing, berlaku setelah restart
/// daemon (badge disampaikan pada snackbar sukses).
class AgentConfigPage extends StatefulWidget {
  const AgentConfigPage({
    super.key,
    required this.snapshot,
    required this.online,
    required this.loading,
    this.error,
    this.onRefresh,
    this.onPatch,
  });

  /// Body mentah `GET /v1/config/agent` (sections + agent + revision).
  final Map<String, dynamic>? snapshot;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;

  /// updates berupa dotted path → nilai; selesai bila patch sukses.
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> updates)?
  onPatch;

  @override
  State<AgentConfigPage> createState() => _AgentConfigPageState();
}

class _AgentConfigPageState extends State<AgentConfigPage> {
  /// Draft perubahan: dotted path → nilai baru (belum dikirim).
  final Map<String, dynamic> _edits = {};

  bool _saving = false;

  int get _revision => (widget.snapshot?['revision'] as num?)?.toInt() ?? 0;

  Map<String, Map<String, dynamic>> get _groups {
    final snapshot = widget.snapshot;
    if (snapshot == null) return const {};
    final groups = <String, Map<String, dynamic>>{};
    final sections = snapshot['sections'];
    if (sections is Map) {
      for (final e in sections.entries) {
        if (e.value is Map) {
          groups['${e.key}'] = (e.value as Map).cast<String, dynamic>();
        }
      }
    }
    final agent = snapshot['agent'];
    if (agent is Map && agent.isNotEmpty) {
      groups['agent'] = agent.cast<String, dynamic>();
    }
    return groups;
  }

  String _dotted(String group, String key) => '$group.$key';

  void _edit(String path, dynamic value) =>
      setState(() => _edits[path] = value);

  void _discard() => setState(_edits.clear);

  Future<void> _save() async {
    final patch = widget.onPatch;
    if (patch == null || _edits.isEmpty || _saving) return;
    final messenger = ScaffoldMessenger.of(context);
    final loc = locOf(context);
    setState(() => _saving = true);
    try {
      final result = await patch(Map<String, dynamic>.of(_edits));
      if (!mounted) return;
      setState(() {
        _edits.clear();
        _saving = false;
      });
      final revision = (result['revision'] as num?)?.toInt() ?? _revision;
      final live = result['applied'] == 'live';
      messenger.showSnackBar(
        SnackBar(
          key: Key(
            live
                ? 'agent-config-saved-live-snackbar'
                : 'agent-config-saved-snackbar',
          ),
          backgroundColor: context.simpulSuccess,
          content: Text(
            live
                ? loc.agentConfigSavedLive(revision)
                : loc.agentConfigSaved(revision),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(
          key: const Key('agent-config-error-snackbar'),
          backgroundColor: context.simpulDanger,
          content: Text(loc.agentConfigSaveError('$e')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final brightness = Theme.of(context).brightness;
    final snapshot = widget.snapshot;
    return Column(
      children: [
        PageHeader(
          title: loc.agentConfigTitle,
          subtitle: loc.agentConfigSubtitle,
          online: widget.online,
          trailing: (widget.onRefresh == null)
              ? null
              : RefreshIconButton(
                  key: const Key('agent-config-refresh'),
                  tooltip: loc.agentConfigRefreshTooltip,
                  onPressed: widget.loading ? null : widget.onRefresh,
                  refreshing: widget.loading,
                ),
        ),
        if (widget.error != null)
          Padding(
            padding: const EdgeInsets.all(SimpulTheme.l),
            child: Row(
              children: [
                Icon(Icons.error_outline, color: context.simpulDanger),
                const SizedBox(width: SimpulTheme.s),
                Expanded(child: Text('${widget.error}')),
              ],
            ),
          )
        else if (widget.loading && snapshot == null)
          Padding(
            padding: const EdgeInsets.all(SimpulTheme.l),
            child: StatusViews.skeletonList(context, rows: 6, rowHeight: 56),
          )
        else if (snapshot == null || _groups.isEmpty)
          Padding(
            padding: const EdgeInsets.all(SimpulTheme.xl),
            child: Row(
              children: [
                const Icon(Icons.tune_outlined, size: 18),
                const SizedBox(width: SimpulTheme.s),
                Expanded(child: Text(loc.agentConfigEmpty)),
              ],
            ),
          )
        else
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(SimpulTheme.l),
              children: [
                for (final group in _groups.entries) ...[
                  _groupTitle(brightness, group.key),
                  Container(
                    key: Key('agent-config-group-${group.key}'),
                    margin: const EdgeInsets.only(bottom: SimpulTheme.l),
                    padding: const EdgeInsets.all(SimpulTheme.s),
                    decoration: SimpulTheme.panelBox(brightness),
                    child: Material(
                      type: MaterialType.transparency,
                      child: Column(
                        children: [
                          for (final entry in group.value.entries)
                            _row(brightness, group.key, entry.key, entry.value),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        if (_edits.isNotEmpty && snapshot != null && _groups.isNotEmpty)
          _saveBar(brightness, loc),
      ],
    );
  }

  Widget _groupTitle(Brightness brightness, String title) => Padding(
    padding: const EdgeInsets.only(top: SimpulTheme.s, bottom: SimpulTheme.s),
    child: Row(
      children: [
        const Icon(Icons.tune_outlined, size: 14),
        const SizedBox(width: 4),
        Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: SimpulTheme.mutedText(brightness),
          ),
        ),
      ],
    ),
  );

  /// Baris per key: kontrol dipilih dari tipe nilai saat ini (bool → switch,
  /// enum → dropdown, angka → field numerik, list → field CSV, lainnya teks).
  Widget _row(
    Brightness brightness,
    String group,
    String key,
    dynamic current,
  ) {
    final path = _dotted(group, key);
    final value = _edits.containsKey(path) ? _edits[path] : current;
    final subtitle = Text(
      path,
      style: TextStyle(fontSize: 11, color: SimpulTheme.mutedText(brightness)),
    );
    if (current is bool || value is bool) {
      final boolVal = value is bool ? value : (current is bool && current);
      return SwitchListTile(
        key: Key('agent-config-row-$path'),
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(key),
        subtitle: subtitle,
        value: boolVal,
        onChanged: (v) => _edit(path, v),
      );
    }
    if (current is List || value is List) {
      return _textField(
        path: path,
        title: key,
        subtitle: subtitle,
        initial: value is List
            ? value.join(', ')
            : (current is List ? current.join(', ') : ''),
        keyboardType: TextInputType.text,
        parse: (text) => text
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
      );
    }
    if (current is num || value is num) {
      return _textField(
        path: path,
        title: key,
        subtitle: subtitle,
        initial: '${value ?? current}',
        keyboardType: const TextInputType.numberWithOptions(
          decimal: true,
          signed: false,
        ),
        parse: (text) {
          final n = num.tryParse(text.trim());
          if (n == null) throw FormatException('angka tidak valid: $text');
          return (n.truncateToDouble() == n) ? n.toInt() : n;
        },
      );
    }
    if (key == 'speaker_selection' || key == 'mode') {
      return _enumRow(path, key, subtitle, value);
    }
    return _textField(
      path: path,
      title: key,
      subtitle: subtitle,
      initial: '${value ?? current ?? ''}',
      keyboardType: TextInputType.text,
      parse: (text) => text,
    );
  }

  Widget _enumRow(String path, String key, Widget subtitle, dynamic value) {
    final options = key == 'mode'
        ? const ['deterministic', 'llm']
        : const ['auto', 'round_robin'];
    return ListTile(
      key: Key('agent-config-row-$path'),
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(key),
      subtitle: subtitle,
      trailing: DropdownButton<String>(
        key: Key('agent-config-dropdown-$path'),
        value: options.contains(value) ? value as String : null,
        hint: Text(options.first),
        items: [
          for (final o in options)
            DropdownMenuItem<String>(value: o, child: Text(o)),
        ],
        onChanged: (v) {
          if (v != null) _edit(path, v);
        },
      ),
    );
  }

  Widget _textField({
    required String path,
    required String title,
    required Widget subtitle,
    required String initial,
    required TextInputType keyboardType,
    required dynamic Function(String) parse,
  }) {
    return ListTile(
      key: Key('agent-config-row-$path'),
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          subtitle,
          TextFormField(
            key: Key('agent-config-field-$path'),
            initialValue: initial,
            keyboardType: keyboardType,
            style: const TextStyle(fontSize: 13),
            onChanged: (text) {
              try {
                _edit(path, parse(text));
              } on FormatException {
                return;
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _saveBar(Brightness brightness, AppLocalizations loc) => Container(
    key: const Key('agent-config-save-bar'),
    padding: const EdgeInsets.all(SimpulTheme.s),
    decoration: BoxDecoration(
      color: context.simpulPanel,
      border: Border(top: BorderSide(color: context.simpulBorder)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            loc.agentConfigDirtyCount(_edits.length),
            style: TextStyle(color: SimpulTheme.mutedText(brightness)),
          ),
        ),
        TextButton(
          key: const Key('agent-config-discard'),
          onPressed: _saving ? null : _discard,
          child: Text(loc.cancel),
        ),
        const SizedBox(width: SimpulTheme.s),
        FilledButton(
          key: const Key('agent-config-save'),
          onPressed: _saving ? null : _save,
          child: Text(loc.save),
        ),
      ],
    ),
  );
}
