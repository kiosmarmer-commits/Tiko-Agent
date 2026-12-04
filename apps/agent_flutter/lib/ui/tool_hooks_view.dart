import 'package:flutter/material.dart';

import '../data/models.dart';
import '../ui/theme.dart';
import 'page_header.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

/// Tool hooks (GUI-PH, docs/26 §4): kelola aturan hook pre/post tool —
/// paritas Claude Code PreToolUse/PostToolUse — lewat REST
/// `GET/POST/PATCH/DELETE /v1/tool-hooks*`. Fase `pre` dengan exit 2
/// menolak tool call; fase `post` observasional.
class ToolHooksPage extends StatefulWidget {
  const ToolHooksPage({
    super.key,
    required this.snapshot,
    required this.online,
    required this.loading,
    this.error,
    this.onRefresh,
    this.onAdd,
    this.onUpdate,
    this.onDelete,
  });

  final ToolHooksSnapshot? snapshot;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;

  /// Body berbentuk [ToolHookRuleInfo.toPayload]; mengembalikan Future yang
  /// selesai bila mutasi sukses (error dilempar ke pemanggil halaman).
  final Future<void> Function(Map<String, dynamic> body)? onAdd;
  final Future<void> Function(int index, Map<String, dynamic> body)? onUpdate;
  final Future<void> Function(int index)? onDelete;

  @override
  State<ToolHooksPage> createState() => _ToolHooksPageState();
}

class _ToolHooksPageState extends State<ToolHooksPage> {
  Future<void> _delete(BuildContext context, int index) async {
    final callback = widget.onDelete;
    if (callback == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final okColor = context.simpulSuccess;
    final failColor = context.simpulDanger;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hapus tool hook?'),
        content: Text('Aturan tool hook #$index akan dihapus permanen.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await callback(index);
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        backgroundColor: okColor,
        content: Text('Tool hook #$index dihapus'),
      ));
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        backgroundColor: failColor,
        content: Text('Gagal hapus tool hook #$index: $e'),
      ));
    }
  }

  Future<void> _openForm(BuildContext context, {int? index}) async {
    final existing = index == null ? null : widget.snapshot!.rules[index];
    final Future<void> Function(Map<String, dynamic> body)? callback =
        index == null ? widget.onAdd : (b) => widget.onUpdate!(index, b);
    if (callback == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final okColor = context.simpulSuccess;
    final failColor = context.simpulDanger;
    final rule = await showDialog<ToolHookRuleInfo>(
      context: context,
      builder: (_) => _ToolHookFormDialog(existing: existing),
    );
    if (rule == null) return;
    try {
      await callback(rule.toPayload());
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        backgroundColor: okColor,
        content: Text(index == null
            ? 'Tool hook ${rule.tool} ditambahkan'
            : 'Tool hook #$index diperbarui'),
      ));
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        backgroundColor: failColor,
        content: Text('Gagal simpan tool hook: $e'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    return Column(
      children: [
        PageHeader(
          title: 'Tool hooks',
          subtitle: snapshot == null
              ? 'Belum terhubung ke daemon'
              : '${snapshot.rules.length} aturan \u00b7 '
                  '${snapshot.live ? 'berlaku live' : 'berlaku setelah restart'}',
          online: widget.online,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.onAdd != null)
                IconButton(
                  key: const Key('tool-hooks-add'),
                  tooltip: 'Tambah tool hook',
                  onPressed: () => _openForm(context),
                  icon: const Icon(Icons.add),
                ),
              if (widget.onRefresh != null)
                IconButton(
                  key: const Key('tool-hooks-refresh'),
                  tooltip: 'Muat ulang',
                  onPressed: widget.onRefresh,
                  icon: const Icon(Icons.refresh),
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
              ? StatusViews.empty(context, message: 'Belum ada data tool hooks')
              : snapshot.rules.isEmpty
                  ? ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Container(
                          padding: const EdgeInsets.all(SimpulTheme.xl),
                          decoration: BoxDecoration(
                            color: context.simpulPanel,
                            borderRadius:
                                BorderRadius.circular(SimpulTheme.radiusSmall),
                            border: Border.all(color: context.simpulBorder),
                          ),
                          child: Column(
                            children: [
                              Icon(Icons.handyman_outlined,
                                  size: 32, color: context.simpulMuted),
                              const SizedBox(height: SimpulTheme.m),
                              Text('Belum ada tool hook',
                                  style: TextStyle(color: context.simpulMuted)),
                              Text(
                                'Aturan pre/post hook menjalankan script '
                                'sebelum/sesudah tool dipakai \u2014 mis. '
                                'blokir `rm -rf` di fase pre (exit 2).',
                                style: TextStyle(
                                    color: context.simpulMuted, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : ListView(
                      padding: const EdgeInsets.only(bottom: 16),
                      children: [
                        for (var i = 0; i < snapshot.rules.length; i++)
                          _ToolHookCard(
                            key: Key('tool-hook-card-$i'),
                            index: i,
                            rule: snapshot.rules[i],
                            onEdit: () => _openForm(context, index: i),
                            onDelete: () => _delete(context, i),
                          ),
                      ],
                    ),
        ),
      ],
    );
  }
}

class _ToolHookCard extends StatelessWidget {
  const _ToolHookCard({
    super.key,
    required this.index,
    required this.rule,
    this.onEdit,
    this.onDelete,
  });

  final int index;
  final ToolHookRuleInfo rule;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final pre = rule.phase == 'pre';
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
              const Icon(Icons.handyman_outlined, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  rule.tool == '*' ? 'Semua tool' : rule.tool,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, fontSize: 14),
                ),
              ),
              IconButton(
                key: Key('tool-hook-edit-$index'),
                tooltip: 'Ubah tool hook',
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 18),
              ),
              IconButton(
                key: Key('tool-hook-delete-$index'),
                tooltip: 'Hapus tool hook',
                onPressed: onDelete,
                icon: Icon(Icons.delete_outline,
                    size: 18, color: context.simpulDanger),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _Chip(
                label: pre ? 'pre' : 'post',
                danger: pre,
              ),
              _Chip(label: 'script \u00b7 ${rule.script}'),
              _Chip(label: 'timeout \u00b7 ${rule.timeoutSec}s'),
            ],
          ),
          if (rule.env.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'env: ${rule.env.keys.join(', ')}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: context.simpulMuted, fontSize: 11),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            pre
                ? 'Exit 2 = tool call ditolak; error lain fail-open.'
                : 'Observasional \u2014 tidak mengubah hasil tool.',
            style: TextStyle(color: context.simpulMuted, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, this.danger = false});

  final String label;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? context.simpulDanger : context.simpulAccent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _ToolHookFormDialog extends StatefulWidget {
  const _ToolHookFormDialog({this.existing});

  final ToolHookRuleInfo? existing;

  @override
  State<_ToolHookFormDialog> createState() => _ToolHookFormDialogState();
}

class _ToolHookFormDialogState extends State<_ToolHookFormDialog> {
  static const _toolSuggestions = [
    'shell',
    'execute_code',
    'web_fetch',
    'memory_search',
  ];

  late final TextEditingController _tool;
  late final TextEditingController _script;
  late final TextEditingController _timeout;
  late final TextEditingController _env;
  bool _pre = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _tool = TextEditingController(text: existing?.tool ?? '*');
    _pre = existing == null || existing.phase == 'pre';
    _script = TextEditingController(text: existing?.script ?? '');
    _timeout = TextEditingController(
        text: existing == null ? '30' : '${existing.timeoutSec}');
    _env = TextEditingController(
        text: existing == null
            ? ''
            : existing.env.entries.map((e) => '${e.key}=${e.value}').join('\n'));
  }

  @override
  void dispose() {
    _tool.dispose();
    _script.dispose();
    _timeout.dispose();
    _env.dispose();
    super.dispose();
  }

  ToolHookRuleInfo? _submit() {
    final tool = _tool.text.trim();
    final script = _script.text.trim();
    if (tool.isEmpty) {
      setState(() => _error = 'Nama tool wajib diisi (atau * untuk semua)');
      return null;
    }
    if (script.isEmpty) {
      setState(() => _error = 'Path script wajib diisi');
      return null;
    }
    if (script.startsWith('/') ||
        script.startsWith('~') ||
        script.split('/').contains('..')) {
      setState(
          () => _error = 'Script harus path relatif workspace (tanpa ../ ~)');
      return null;
    }
    final timeout = int.tryParse(_timeout.text.trim());
    if (timeout == null || timeout < 1 || timeout > 120) {
      setState(() => _error = 'Timeout 1-120 detik');
      return null;
    }
    final env = <String, String>{};
    for (final line in _env.text.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final eq = trimmed.indexOf('=');
      if (eq <= 0) {
        setState(() => _error = 'Env harus format KEY=VALUE per baris');
        return null;
      }
      env[trimmed.substring(0, eq).trim()] = trimmed.substring(eq + 1).trim();
    }
    return ToolHookRuleInfo(
      phase: _pre ? 'pre' : 'post',
      tool: tool,
      script: script,
      timeoutSec: timeout,
      env: env,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null
          ? 'Tambah tool hook'
          : 'Ubah tool hook ${widget.existing!.tool}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const Key('tool-hook-form-tool'),
              controller: _tool,
              decoration: const InputDecoration(
                labelText: 'Tool',
                hintText: 'shell, execute_code, atau *',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: SimpulTheme.m),
            Wrap(
              spacing: 6,
              children: [
                for (final t in _toolSuggestions)
                  if (t != _tool.text.trim())
                    ActionChip(
                      label: Text(t, style: const TextStyle(fontSize: 11)),
                      onPressed: () => setState(() => _tool.text = t),
                    ),
              ],
            ),
            const SizedBox(height: SimpulTheme.m),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Pre')),
                ButtonSegment(value: false, label: Text('Post')),
              ],
              selected: {_pre},
              onSelectionChanged: (selection) =>
                  setState(() => _pre = selection.first),
            ),
            const SizedBox(height: SimpulTheme.m),
            TextField(
              key: const Key('tool-hook-form-script'),
              controller: _script,
              decoration: const InputDecoration(
                labelText: 'Path script',
                hintText: 'hooks/deny-rm.sh',
                helperText: 'Path relatif workspace, tanpa ../ atau ~',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: SimpulTheme.m),
            TextField(
              key: const Key('tool-hook-form-timeout'),
              controller: _timeout,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Timeout (detik)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: SimpulTheme.m),
            TextField(
              key: const Key('tool-hook-form-env'),
              controller: _env,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Env (opsional)',
                hintText: 'MODE=strict',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: SimpulTheme.m),
              Text(_error!, style: TextStyle(color: context.simpulDanger)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: const Key('tool-hook-form-save'),
          onPressed: () {
            final rule = _submit();
            if (rule != null) Navigator.pop(context, rule);
          },
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
