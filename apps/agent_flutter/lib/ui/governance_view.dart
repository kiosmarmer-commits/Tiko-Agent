import 'package:flutter/material.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

import '../l10n/loc.dart';
import 'api_error_present.dart';
import 'page_header.dart';
import 'refresh_icon_button.dart';
import 'result_snack.dart';
import 'theme.dart';

class GovernancePage extends StatefulWidget {
  const GovernancePage({
    super.key,
    required this.snapshot,
    required this.online,
    this.loading = false,
    this.error,
    this.onRefresh,
    this.onInitialize,
    this.onCreateIncident,
    this.onResolveIncident,
    this.onRecordEvaluation,
  });

  final Map<String, dynamic>? snapshot;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;
  final Future<Map<String, dynamic>> Function()? onInitialize;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
      onCreateIncident;
  final Future<Map<String, dynamic>> Function(
    String id,
    Map<String, dynamic> body,
  )? onResolveIncident;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
      onRecordEvaluation;

  @override
  State<GovernancePage> createState() => _GovernancePageState();
}

class _GovernancePageState extends State<GovernancePage> {
  bool _busy = false;
  String? _actionError;

  Map<String, dynamic> _map(Object? value) => value is Map
      ? Map<String, dynamic>.from(value)
      : <String, dynamic>{};

  List<Map<String, dynamic>> _list(Object? value) => [
        for (final item in value as List? ?? const [])
          if (item is Map) Map<String, dynamic>.from(item),
      ];

  Future<void> _run(
    Future<Map<String, dynamic>> Function() action,
    String successMessage,
  ) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      await action();
      await widget.onRefresh?.call();
      if (!mounted) return;
      showStatusSnack(context, ok: true, message: successMessage);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _actionError = describeApiError(locOf(context), error);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _initialize() async {
    final action = widget.onInitialize;
    if (action == null) return;
    await _run(action, locOf(context).governanceInitialized);
  }

  Future<void> _createIncident() async {
    final action = widget.onCreateIncident;
    if (action == null) return;
    final loc = locOf(context);
    final formKey = GlobalKey<FormState>();
    final type = TextEditingController(text: 'prompt_injection');
    final severity = ValueNotifier<String>('high');
    final summary = TextEditingController();
    final actor = TextEditingController(text: 'gui');
    var engageEstop = true;
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.governanceCreateIncident),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: type,
                  decoration: InputDecoration(labelText: loc.governanceType),
                  validator: (value) =>
                      value == null || value.trim().isEmpty
                      ? loc.governanceRequired
                      : null,
                ),
                ValueListenableBuilder<String>(
                  valueListenable: severity,
                  builder: (context, value, _) => DropdownButtonFormField<String>(
                    initialValue: value,
                    decoration: InputDecoration(
                      labelText: loc.governanceSeverity,
                    ),
                    items: [
                      for (final item in ['low', 'medium', 'high', 'critical'])
                        DropdownMenuItem(value: item, child: Text(item)),
                    ],
                    onChanged: (next) => severity.value = next ?? 'high',
                  ),
                ),
                TextFormField(
                  controller: summary,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: loc.governanceSummaryLabel,
                  ),
                  validator: (value) =>
                      value == null || value.trim().isEmpty
                      ? loc.governanceRequired
                      : null,
                ),
                TextFormField(
                  controller: actor,
                  decoration: InputDecoration(labelText: loc.governanceActor),
                  validator: (value) =>
                      value == null || value.trim().isEmpty
                      ? loc.governanceRequired
                      : null,
                ),
                StatefulBuilder(
                  builder: (context, setDialogState) => SwitchListTile(
                    title: Text(loc.governanceEngageEstop),
                    value: engageEstop,
                    onChanged: (value) =>
                        setDialogState(() => engageEstop = value),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.pop(dialogContext, {
                'type': type.text.trim(),
                'severity': severity.value,
                'summary': summary.text.trim(),
                'actor': actor.text.trim(),
                'engage_estop': engageEstop,
              });
            },
            child: Text(loc.save),
          ),
        ],
      ),
    );
    type.dispose();
    summary.dispose();
    actor.dispose();
    severity.dispose();
    if (body == null || !mounted) return;
    await _run(
      () => action(body),
      loc.governanceIncidentCreated,
    );
  }

  Future<void> _resolveIncident(Map<String, dynamic> incident) async {
    final action = widget.onResolveIncident;
    if (action == null) return;
    final loc = locOf(context);
    final formKey = GlobalKey<FormState>();
    final resolution = TextEditingController();
    final actor = TextEditingController(text: 'gui');
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.governanceResolveIncident),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: resolution,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: loc.governanceResolution,
                ),
                validator: (value) =>
                    value == null || value.trim().isEmpty
                    ? loc.governanceRequired
                    : null,
              ),
              TextFormField(
                controller: actor,
                decoration: InputDecoration(labelText: loc.governanceActor),
                validator: (value) =>
                    value == null || value.trim().isEmpty
                    ? loc.governanceRequired
                    : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.pop(dialogContext, {
                'resolution': resolution.text.trim(),
                'actor': actor.text.trim(),
              });
            },
            child: Text(loc.save),
          ),
        ],
      ),
    );
    resolution.dispose();
    actor.dispose();
    if (body == null || !mounted) return;
    await _run(
      () => action('${incident['id']}', body),
      loc.governanceIncidentResolved,
    );
  }

  Future<void> _recordEvaluation() async {
    final action = widget.onRecordEvaluation;
    if (action == null) return;
    final loc = locOf(context);
    final formKey = GlobalKey<FormState>();
    final suite = TextEditingController();
    final status = ValueNotifier<String>('pass');
    final score = TextEditingController();
    final baseline = TextEditingController();
    final notes = TextEditingController();
    final actor = TextEditingController(text: 'gui');
    String? validateScore(String? value) {
      final text = value?.trim() ?? '';
      if (text.isEmpty) return null;
      final parsed = num.tryParse(text);
      if (parsed == null || parsed.isNaN || parsed.isInfinite) {
        return loc.governanceInvalidNumber;
      }
      return null;
    }
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.governanceRecordEvaluation),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: suite,
                  decoration: InputDecoration(labelText: loc.governanceSuite),
                  validator: (value) =>
                      value == null || value.trim().isEmpty
                      ? loc.governanceRequired
                      : null,
                ),
                ValueListenableBuilder<String>(
                  valueListenable: status,
                  builder: (context, value, _) => DropdownButtonFormField<String>(
                    initialValue: value,
                    decoration: InputDecoration(labelText: loc.governanceStatus),
                    items: [
                      for (final item in ['pass', 'fail'])
                        DropdownMenuItem(value: item, child: Text(item)),
                    ],
                    onChanged: (next) => status.value = next ?? 'pass',
                  ),
                ),
                TextFormField(
                  controller: score,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: loc.governanceScore),
                  validator: validateScore,
                ),
                TextFormField(
                  controller: baseline,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: loc.governanceBaselineScore,
                  ),
                  validator: validateScore,
                ),
                TextFormField(
                  controller: notes,
                  maxLines: 2,
                  decoration: InputDecoration(labelText: loc.governanceNotes),
                ),
                TextFormField(
                  controller: actor,
                  decoration: InputDecoration(labelText: loc.governanceActor),
                  validator: (value) =>
                      value == null || value.trim().isEmpty
                      ? loc.governanceRequired
                      : null,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.pop(dialogContext, {
                'suite': suite.text.trim(),
                'status': status.value,
                if (score.text.trim().isNotEmpty)
                  'score': num.parse(score.text.trim()),
                if (baseline.text.trim().isNotEmpty)
                  'baseline_score': num.parse(baseline.text.trim()),
                'notes': notes.text.trim(),
                'actor': actor.text.trim(),
              });
            },
            child: Text(loc.save),
          ),
        ],
      ),
    );
    suite.dispose();
    score.dispose();
    baseline.dispose();
    notes.dispose();
    actor.dispose();
    status.dispose();
    if (body == null || !mounted) return;
    await _run(
      () => action(body),
      loc.governanceEvaluationRecorded,
    );
  }

  Widget _section(String title, List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );

  Widget _empty(String message) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(message, style: TextStyle(color: context.simpulMuted)),
  );

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final snapshot = widget.snapshot;
    final summary = _map(snapshot?['summary']);
    final monitoring = _map(snapshot?['monitoring']);
    final policy = _map(snapshot?['policy']);
    final risks = _list(snapshot?['risks']);
    final systems = _list(snapshot?['systems']);
    final incidents = _list(snapshot?['incidents']);
    final evaluations = _list(snapshot?['evaluations']);
    final error = widget.error ?? _actionError;
    return Column(
      children: [
        PageHeader(
          title: loc.governanceTitle,
          subtitle: snapshot == null
              ? loc.governanceSubtitleEmpty
              : loc.governanceSubtitle(
                  (summary['risk_count'] as num?)?.toInt() ?? risks.length,
                  (summary['open_incidents'] as num?)?.toInt() ?? 0,
                  (summary['evaluation_count'] as num?)?.toInt() ??
                      evaluations.length,
                ),
          online: widget.online,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.onInitialize != null &&
                  snapshot?['initialized'] != true)
                IconButton(
                  key: const Key('governance-initialize'),
                  tooltip: loc.governanceInitialize,
                  onPressed: _busy ? null : _initialize,
                  icon: const Icon(Icons.refresh_outlined),
                ),
              if (widget.onRefresh != null)
                RefreshIconButton(
                  tooltip: loc.reloadTooltip,
                  onPressed: _busy ? null : widget.onRefresh,
                  refreshing: widget.loading,
                ),
            ],
          ),
        ),
        if (widget.loading) StatusViews.loadingBanner(context),
        if (error != null)
          StatusViews.errorBanner(context, error, onRetry: widget.onRefresh),
        Expanded(
          child: snapshot == null
              ? StatusViews.empty(context, message: loc.governanceEmpty)
              : ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    if (snapshot['initialized'] != true)
                      _section(loc.governancePolicy, [
                        Text(loc.governanceInitializeHint),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: _busy ? null : _initialize,
                          icon: const Icon(Icons.play_arrow_outlined),
                          label: Text(loc.governanceInitialize),
                        ),
                      ]),
                    _section(loc.governancePolicy, [
                      Text(
                        loc.governancePolicyLine(
                          '${policy['compliance_claim'] ?? 'none'}',
                          '${policy['automated_deletion'] ?? false}',
                        ),
                      ),
                      Text(
                        loc.governanceMonitoringPartial,
                        style: TextStyle(color: context.simpulMuted),
                      ),
                      Text(
                        loc.governanceEstop(
                          '${monitoring['estop_engaged'] == true}',
                        ),
                      ),
                    ]),
                    _section(loc.governanceRisks, [
                      Text(
                        loc.governanceRiskSummary(
                          (summary['risk_count'] as num?)?.toInt() ??
                              risks.length,
                          (summary['high_open_risks'] as num?)?.toInt() ?? 0,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (risks.isEmpty)
                        _empty(loc.governanceNoRisks)
                      else
                        for (final risk in risks)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${risk['id']} · ${risk['title']}'),
                            subtitle: Text(
                              loc.governanceRiskLine(
                                '${risk['likelihood'] ?? 0}',
                                '${risk['impact'] ?? 0}',
                                '${risk['status'] ?? ''}',
                                '${risk['owner'] ?? ''}',
                              ),
                            ),
                          ),
                    ]),
                    _section(loc.governanceSystems, [
                      Text(
                        loc.governanceSystemSummary(
                          (summary['system_count'] as num?)?.toInt() ??
                              systems.length,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (systems.isEmpty)
                        _empty(loc.governanceNoSystems)
                      else
                        for (final system in systems)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${system['id']} · ${system['name']}'),
                            subtitle: Text(
                              loc.governanceSystemLine(
                                '${system['risk_tier'] ?? ''}',
                                '${system['status'] ?? ''}',
                                '${(system['models'] as List? ?? const []).length}',
                              ),
                            ),
                          ),
                    ]),
                    _section(loc.governanceIncidents, [
                      if (widget.onCreateIncident != null)
                        FilledButton.icon(
                          onPressed: _busy ? null : _createIncident,
                          icon: const Icon(Icons.add_alert_outlined),
                          label: Text(loc.governanceCreateIncident),
                        ),
                      const SizedBox(height: 8),
                      if (incidents.isEmpty)
                        _empty(loc.governanceNoIncidents)
                      else
                        for (final incident in incidents)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              '${incident['id']} · ${incident['severity']} · ${incident['status']}',
                            ),
                            subtitle: Text(
                              '${incident['summary']} · ${incident['actor'] ?? ''}',
                            ),
                            trailing: incident['status'] == 'open' &&
                                    widget.onResolveIncident != null
                                ? IconButton(
                                    tooltip: loc.governanceResolveIncident,
                                    onPressed: _busy
                                        ? null
                                        : () => _resolveIncident(incident),
                                    icon: const Icon(Icons.check_circle_outline),
                                  )
                                : null,
                          ),
                    ]),
                    _section(loc.governanceEvaluations, [
                      if (widget.onRecordEvaluation != null)
                        FilledButton.icon(
                          onPressed: _busy ? null : _recordEvaluation,
                          icon: const Icon(Icons.fact_check_outlined),
                          label: Text(loc.governanceRecordEvaluation),
                        ),
                      const SizedBox(height: 8),
                      if (evaluations.isEmpty)
                        _empty(loc.governanceNoEvaluations)
                      else
                        for (final evaluation in evaluations)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              '${evaluation['suite']} · ${evaluation['status']}',
                            ),
                            subtitle: Text(
                              loc.governanceEvaluationLine(
                                '${evaluation['score'] ?? 0}',
                                '${evaluation['baseline_score'] ?? 0}',
                              ),
                            ),
                          ),
                    ]),
                  ],
                ),
        ),
      ],
    );
  }
}
