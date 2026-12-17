import 'dart:convert';
import 'refresh_icon_button.dart';

import 'package:flutter/material.dart';

import '../l10n/loc.dart';
import '../ui/theme.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

import 'page_header.dart';

/// Training pipeline AI lokal (T0–T5, docs/21) di GUI: status consent,
/// grant/revoke scope, build dataset, review kandidat workflow terinduksi
/// (T5), dan unlearning. Semua operasi fail-closed di runtime (consent +
/// `training_data.enabled`); halaman ini hanya pintu antarmuka — kandidat
/// workflow tidak pernah aktif otomatis (review + `tiko skills approve`).
class TrainingPage extends StatefulWidget {
  const TrainingPage({
    super.key,
    required this.status,
    required this.online,
    required this.loading,
    this.error,
    this.onRefresh,
    this.onSetConsent,
    this.onBuild,
    this.onInduce,
    this.onUnlearn,
  });

  final Map<String, dynamic>? status;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;

  /// [action] `grant`|`revoke`, [scope] `chat`|`memory`|`files`.
  final Future<void> Function(String action, String scope)? onSetConsent;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
      onBuild;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
      onInduce;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
      onUnlearn;

  @override
  State<TrainingPage> createState() => _TrainingPageState();
}

class _TrainingPageState extends State<TrainingPage> {
  final _buildOut = TextEditingController(text: 'data/training/dataset.jsonl');
  final _buildMinQuality = TextEditingController(text: '55');
  final _induceOut = TextEditingController(text: 'data/training/workflows.jsonl');
  final _induceMinOccurrences = TextEditingController(text: '3');
  final _induceMaxCandidates = TextEditingController(text: '20');
  final _unlearnDataset =
      TextEditingController(text: 'data/training/dataset.jsonl');
  String _buildFormat = 'messages';
  bool _includeFailures = false;
  bool _includeMemory = false;
  bool _sensitive = false;
  bool _judge = false;
  bool _induceEmitSkills = false;
  String _unlearnScope = 'chat';
  Map<String, dynamic>? _lastResult;
  bool _running = false;

  @override
  void dispose() {
    _buildOut.dispose();
    _buildMinQuality.dispose();
    _induceOut.dispose();
    _induceMinOccurrences.dispose();
    _induceMaxCandidates.dispose();
    _unlearnDataset.dispose();
    super.dispose();
  }

  Map<String, dynamic>? get _scopes =>
      widget.status?['scopes'] as Map<String, dynamic>?;

  bool _allowed(String scope) => _scopes?[scope] == true;

  void _toast(bool ok, String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor:
          ok ? context.simpulSuccess : context.simpulDanger,
      content: Text(message),
    ));
  }

  Future<void> _run(Future<void> Function() op) async {
    if (_running) return;
    final loc = locOf(context);
    setState(() => _running = true);
    try {
      await op();
    } catch (e) {
      if (!mounted) return;
      _toast(false, loc.trainingOperationFailed('$e'));
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _toggleConsent(String scope) async {
    final callback = widget.onSetConsent;
    if (callback == null) return;
    final loc = locOf(context);
    final grant = !_allowed(scope);
    await _run(() async {
      await callback(grant ? 'grant' : 'revoke', scope);
      await widget.onRefresh?.call();
      if (!mounted) return;
      _toast(true, grant
          ? loc.trainingConsentGranted(scope)
          : loc.trainingConsentRevoked(scope));
    });
  }

  Future<void> _build() async {
    final callback = widget.onBuild;
    if (callback == null) return;
    final loc = locOf(context);
    final minQuality = int.tryParse(_buildMinQuality.text.trim()) ?? 55;
    await _run(() async {
      final result = await callback({
        'out': _buildOut.text.trim(),
        'format': _buildFormat,
        'min_quality': minQuality,
        'include_failures': _includeFailures,
        'include_memory': _includeMemory,
        'sensitive': _sensitive,
        if (_buildFormat == 'dpo') 'judge': _judge,
      });
      await widget.onRefresh?.call();
      if (!mounted) return;
      setState(() => _lastResult = result);
      _toast(true, loc.trainingBuildDone(
        ((result['counts'] as Map?)?['written'] ?? 0).toString(),
      ));
    });
  }

  Future<void> _induce() async {
    final callback = widget.onInduce;
    if (callback == null) return;
    final loc = locOf(context);
    await _run(() async {
      final result = await callback({
        'out': _induceOut.text.trim(),
        'min_occurrences': int.tryParse(_induceMinOccurrences.text.trim()) ?? 3,
        'max_candidates': int.tryParse(_induceMaxCandidates.text.trim()) ?? 20,
        if (_induceEmitSkills) 'emit_skill_md': 'skills',
      });
      await widget.onRefresh?.call();
      if (!mounted) return;
      setState(() => _lastResult = result);
      _toast(true, loc.trainingInduceDone(
        ((result['candidates'] as List?)?.length ?? 0).toString(),
      ));
    });
  }

  Future<void> _unlearn() async {
    final callback = widget.onUnlearn;
    if (callback == null) return;
    final loc = locOf(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.trainingUnlearnConfirmTitle),
        content: Text(loc.trainingUnlearnConfirmBody(
          _unlearnScope,
          _unlearnDataset.text.trim(),
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(loc.trainingUnlearnButton),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _run(() async {
      final result = await callback({
        'scope': _unlearnScope,
        'dataset': _unlearnDataset.text.trim(),
        'actor': 'gui',
      });
      await widget.onRefresh?.call();
      if (!mounted) return;
      setState(() => _lastResult = result);
      _toast(true, loc.trainingUnlearnDone(
        result['action']?.toString() ?? 'ok',
      ));
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final status = widget.status;
    final config = status?['config'] as Map<String, dynamic>?;
    final candidates = _lastResult?['candidates'] as List? ?? const [];
    return Column(
      children: [
        PageHeader(
          title: loc.trainingTitle,
          subtitle: config == null
              ? loc.trainingSubtitleOff
              : loc.trainingSubtitle(
                  config['enabled'] == true
                      ? loc.trainingEnabled
                      : loc.trainingDisabled,
                  '${config['min_quality'] ?? 55}',
                  '${config['format'] ?? 'messages'}',
                ),
          online: widget.online,
          trailing: RefreshIconButton(
                  key: const Key('training-refresh'),
                  tooltip: loc.reloadTooltip,
                  onPressed: widget.onRefresh,
                  refreshing: widget.loading,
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
          child: status == null
              ? StatusViews.empty(context, message: loc.noTrainingData)
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _card(
                      title: loc.trainingConsentTitle,
                      subtitle: loc.trainingConsentSubtitle,
                      child: Wrap(
                        spacing: SimpulTheme.m,
                        runSpacing: SimpulTheme.m,
                        children: [
                          for (final scope in const ['chat', 'memory', 'files'])
                            _scopeChip(scope),
                        ],
                      ),
                    ),
                    _card(
                      title: loc.trainingBuildTitle,
                      subtitle: loc.trainingBuildSubtitle,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _textField(
                            loc.trainingOutLabel,
                            _buildOut,
                            key: const Key('training-build-out'),
                          ),
                          const SizedBox(height: SimpulTheme.m),
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: _buildFormat,
                                  decoration: InputDecoration(
                                    labelText: loc.trainingFormatLabel,
                                    border: const OutlineInputBorder(),
                                  ),
                                  items: [
                                    for (final f in const [
                                      'messages',
                                      'sharegpt',
                                      'dpo',
                                      'text',
                                    ])
                                      DropdownMenuItem(
                                          value: f, child: Text(f)),
                                  ],
                                  onChanged: (v) =>
                                      setState(() => _buildFormat = v ?? 'messages'),
                                ),
                              ),
                              const SizedBox(width: SimpulTheme.m),
                              Expanded(
                                child: TextField(
                                  controller: _buildMinQuality,
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    labelText: loc.trainingMinQualityLabel,
                                    border: const OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: SimpulTheme.s),
                          Wrap(
                            spacing: SimpulTheme.s,
                            runSpacing: 0,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _switch(loc.trainingIncludeFailures,
                                  _includeFailures,
                                  (v) => setState(() => _includeFailures = v)),
                              _switch(loc.trainingIncludeMemory, _includeMemory,
                                  (v) => setState(() => _includeMemory = v)),
                              _switch(loc.trainingSensitive, _sensitive,
                                  (v) => setState(() => _sensitive = v)),
                              if (_buildFormat == 'dpo')
                                _switch(loc.trainingJudge, _judge,
                                    (v) => setState(() => _judge = v)),
                            ],
                          ),
                          const SizedBox(height: SimpulTheme.m),
                          FilledButton.icon(
                            key: const Key('training-build-run'),
                            onPressed: _running ? null : _build,
                            icon: const Icon(Icons.build_outlined),
                            label: Text(loc.trainingBuildButton),
                          ),
                        ],
                      ),
                    ),
                    _card(
                      title: loc.trainingInduceTitle,
                      subtitle: loc.trainingInduceSubtitle,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _textField(
                            loc.trainingOutLabel,
                            _induceOut,
                            key: const Key('training-induce-out'),
                          ),
                          const SizedBox(height: SimpulTheme.m),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _induceMinOccurrences,
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    labelText: loc.trainingMinOccurrencesLabel,
                                    border: const OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: SimpulTheme.m),
                              Expanded(
                                child: TextField(
                                  controller: _induceMaxCandidates,
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    labelText: loc.trainingMaxCandidatesLabel,
                                    border: const OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: SimpulTheme.s),
                          _switch(loc.trainingEmitSkillMd, _induceEmitSkills,
                              (v) => setState(() => _induceEmitSkills = v)),
                          const SizedBox(height: SimpulTheme.m),
                          FilledButton.icon(
                            key: const Key('training-induce-run'),
                            onPressed: _running ? null : _induce,
                            icon: const Icon(Icons.account_tree_outlined),
                            label: Text(loc.trainingInduceButton),
                          ),
                          if (candidates.isNotEmpty) ...[
                            const SizedBox(height: SimpulTheme.m),
                            Text(loc.trainingCandidatesLabel(
                                '${candidates.length}')),
                            const SizedBox(height: SimpulTheme.s),
                            for (final c in candidates)
                              if (c is Map)
                                Padding(
                                  padding:
                                      const EdgeInsets.only(bottom: SimpulTheme.s),
                                  child: Container(
                                    padding: const EdgeInsets.all(SimpulTheme.m),
                                    decoration: BoxDecoration(
                                      color: context.simpulPanel,
                                      borderRadius: BorderRadius.circular(
                                          SimpulTheme.radiusSmall),
                                      border: Border.all(
                                          color: context.simpulBorder),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${c['suggested_name'] ?? c['id']}',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w600),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          (c['sequence'] as List? ?? const [])
                                              .join(' → '),
                                          style: TextStyle(
                                              color: context.simpulMuted,
                                              fontSize: 12),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          loc.trainingCandidateMeta(
                                            '${c['occurrences'] ?? 0}',
                                            '${c['sessions'] ?? 0}',
                                            '${c['avg_quality'] ?? 0}',
                                          ),
                                          style: TextStyle(
                                              color: context.simpulMuted,
                                              fontSize: 12),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            Text(
                              loc.trainingReviewOnlyHint,
                              style: TextStyle(
                                  color: context.simpulMuted, fontSize: 12),
                            ),
                          ],
                        ],
                      ),
                    ),
                    _card(
                      title: loc.trainingUnlearnTitle,
                      subtitle: loc.trainingUnlearnSubtitle,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _textField(
                            loc.trainingUnlearnDatasetLabel,
                            _unlearnDataset,
                            key: const Key('training-unlearn-dataset'),
                          ),
                          const SizedBox(height: SimpulTheme.m),
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: _unlearnScope,
                                  decoration: InputDecoration(
                                    labelText: loc.trainingScopeLabel,
                                    border: const OutlineInputBorder(),
                                  ),
                                  items: [
                                    for (final s in const [
                                      'chat',
                                      'memory',
                                      'files',
                                    ])
                                      DropdownMenuItem(value: s, child: Text(s)),
                                  ],
                                  onChanged: (v) =>
                                      setState(() => _unlearnScope = v ?? 'chat'),
                                ),
                              ),
                              const SizedBox(width: SimpulTheme.m),
                              FilledButton.tonalIcon(
                                key: const Key('training-unlearn-run'),
                                onPressed: _running ? null : _unlearn,
                                icon: const Icon(Icons.delete_forever_outlined),
                                label: Text(loc.trainingUnlearnButton),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (_lastResult != null)
                      _card(
                        title: loc.trainingLastResultTitle,
                        subtitle: '',
                        child: SelectableText(
                          const JsonEncoder.withIndent('  ')
                              .convert(_lastResult),
                          style: TextStyle(
                              color: context.simpulMuted, fontSize: 12),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _card({
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: SimpulTheme.l),
      padding: const EdgeInsets.all(SimpulTheme.l),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        borderRadius: BorderRadius.circular(SimpulTheme.radiusLarge),
        border: Border.all(color: context.simpulBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(subtitle,
                style: TextStyle(color: context.simpulMuted, fontSize: 12)),
          ],
          const SizedBox(height: SimpulTheme.m),
          child,
        ],
      ),
    );
  }

  Widget _scopeChip(String scope) {
    final loc = locOf(context);
    final allowed = _allowed(scope);
    return InputChip(
      key: Key('training-scope-$scope'),
      label: Text(scope),
      avatar: Icon(
        allowed ? Icons.check_circle_outlined : Icons.block,
        size: 18,
        color: allowed ? context.simpulSuccess : context.simpulMuted,
      ),
      backgroundColor: context.simpulPanel,
      onPressed: _running ? null : () => _toggleConsent(scope),
      tooltip: allowed
          ? loc.trainingRevokeTooltip(scope)
          : loc.trainingGrantTooltip(scope),
    );
  }

  Widget _switch(String label, bool value, ValueChanged<bool> onChanged) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Switch(value: value, onChanged: onChanged),
        Text(label, style: const TextStyle(fontSize: 13)),
        const SizedBox(width: SimpulTheme.m),
      ],
    );
  }

  Widget _textField(String label, TextEditingController controller,
      {Key? key}) {
    return TextField(
      key: key,
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
    );
  }
}
