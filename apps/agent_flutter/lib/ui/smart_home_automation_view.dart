import 'dart:convert';

import 'package:flutter/material.dart';

import '../data/agent_repository.dart';
import '../data/models.dart';
import '../l10n/loc.dart';
import 'page_header.dart';
import 'result_snack.dart';
import 'refresh_icon_button.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

/// Halaman CRUD rule automasi smart-home. Halaman ini dipisah dari cron job
/// umum agar trigger perangkat tidak tertukar dengan scheduler lama.
class SmartHomeAutomationPage extends StatefulWidget {
  const SmartHomeAutomationPage({
    super.key,
    required this.repo,
    required this.online,
  });

  final AgentRepository repo;
  final bool online;

  @override
  State<SmartHomeAutomationPage> createState() =>
      _SmartHomeAutomationPageState();
}

class _SmartHomeAutomationPageState extends State<SmartHomeAutomationPage> {
  List<SmartHomeAutomationRuleInfo> _rules = const [];
  List<Map<String, dynamic>> _runs = const [];
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading || !mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await Future.wait([
        widget.repo.smartHomeAutomations(),
        widget.repo.smartHomeAutomationRuns(),
      ]);
      if (!mounted) return;
      setState(() {
        _rules = result[0] as List<SmartHomeAutomationRuleInfo>;
        _runs = result[1] as List<Map<String, dynamic>>;
      });
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit(SmartHomeAutomationRuleInfo? rule) async {
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => _RuleEditorDialog(rule: rule),
    );
    if (body == null || !mounted) return;
    try {
      if (rule == null) {
        await widget.repo.createSmartHomeAutomation(body);
      } else {
        await widget.repo.updateSmartHomeAutomation(rule.id, body);
      }
      await _load();
      if (!mounted) return;
      showStatusSnack(
        context,
        ok: true,
        message: rule == null
            ? locOf(context).smartHomeAutomationCreated
            : locOf(context).smartHomeAutomationUpdated,
      );
    } catch (error) {
      if (mounted) {
        showStatusSnack(context, ok: false, message: '$error');
      }
    }
  }

  Future<void> _delete(SmartHomeAutomationRuleInfo rule) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${locOf(context).delete}: ${rule.name}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(locOf(context).cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(locOf(context).delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.repo.deleteSmartHomeAutomation(rule.id);
      await _load();
      if (mounted) {
        showStatusSnack(
          context,
          ok: true,
          message: locOf(context).smartHomeAutomationDeleted,
        );
      }
    } catch (error) {
      if (mounted) showStatusSnack(context, ok: false, message: '$error');
    }
  }

  Future<void> _run(SmartHomeAutomationRuleInfo rule) async {
    try {
      await widget.repo.runSmartHomeAutomation(rule.id);
      await _load();
      if (mounted) {
        showStatusSnack(
          context,
          ok: true,
          message: locOf(context).smartHomeAutomationRunStarted,
        );
      }
    } catch (error) {
      if (mounted) showStatusSnack(context, ok: false, message: '$error');
    }
  }

  Future<void> _setEnabled(
    SmartHomeAutomationRuleInfo rule,
    bool enabled,
  ) async {
    try {
      await widget.repo.updateSmartHomeAutomation(rule.id, {
        'enabled': enabled,
      });
      await _load();
    } catch (error) {
      if (mounted) showStatusSnack(context, ok: false, message: '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final active = _rules.where((rule) => rule.enabled).length;
    return Column(
      children: [
        PageHeader(
          title: loc.smartHomeAutomationsTitle,
          subtitle:
              '${loc.smartHomeAutomationsSubtitle} · ${_rules.length} · $active',
          online: widget.online,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: loc.smartHomeAutomationCreate,
                onPressed: widget.online ? () => _edit(null) : null,
                icon: const Icon(Icons.add_outlined),
              ),
              RefreshIconButton(
                tooltip: loc.reloadTooltip,
                onPressed: _loading ? null : _load,
                refreshing: _loading,
              ),
            ],
          ),
        ),
        if (_loading) StatusViews.loadingBanner(context),
        if (_error != null)
          StatusViews.errorBanner(context, _error!, onRetry: _load),
        Expanded(
          child: _rules.isEmpty && !_loading
              ? StatusViews.empty(
                  context,
                  message: _error == null
                      ? loc.smartHomeAutomationsEmpty
                      : _error!,
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    ..._rules.map(
                      (rule) => Card(
                        key: Key('automation-${rule.id}'),
                        child: ListTile(
                          leading: Icon(_actionIcon(rule.action)),
                          title: Text(rule.name),
                          subtitle: Text(_ruleSubtitle(context, rule)),
                          trailing: SizedBox(
                            width: 160,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Switch(
                                  value: rule.enabled,
                                  onChanged: widget.online
                                      ? (value) => _setEnabled(rule, value)
                                      : null,
                                ),
                                IconButton(
                                  tooltip: loc.smartHomeAutomationRun,
                                  onPressed: widget.online
                                      ? () => _run(rule)
                                      : null,
                                  icon: const Icon(Icons.play_arrow_outlined),
                                ),
                                PopupMenuButton<String>(
                                  onSelected: (value) {
                                    if (value == 'edit') {
                                      _edit(rule);
                                    } else if (value == 'delete') {
                                      _delete(rule);
                                    }
                                  },
                                  itemBuilder: (context) => [
                                    PopupMenuItem(
                                      value: 'edit',
                                      child: Text(loc.edit),
                                    ),
                                    PopupMenuItem(
                                      value: 'delete',
                                      child: Text(loc.delete),
                                    ),
                                  ],
                                  icon: const Icon(Icons.more_vert),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_runs.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        loc.smartHomeAutomationRunsTitle,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      ..._runs
                          .take(10)
                          .map(
                            (run) => ListTile(
                              dense: true,
                              leading: Icon(
                                run['status'] == 'completed'
                                    ? Icons.check_circle_outline
                                    : run['status'] == 'failed'
                                    ? Icons.error_outline
                                    : Icons.schedule_outlined,
                              ),
                              title: Text(
                                '${run['rule_name']} · ${run['status']}',
                              ),
                              subtitle: Text('${run['at']}'),
                            ),
                          ),
                    ] else
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(loc.smartHomeAutomationNoRuns),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  IconData _actionIcon(String action) => switch (action) {
    'ai' => Icons.smart_toy_outlined,
    'device_command' => Icons.power_outlined,
    _ => Icons.send_outlined,
  };

  String _ruleSubtitle(BuildContext context, SmartHomeAutomationRuleInfo rule) {
    final loc = locOf(context);
    final trigger = rule.trigger == 'schedule'
        ? loc.smartHomeAutomationTriggerSchedule
        : loc.smartHomeAutomationTriggerDevice;
    final action = switch (rule.action) {
      'ai' => loc.smartHomeAutomationActionAi,
      'device_command' => loc.smartHomeAutomationActionDevice,
      _ => loc.smartHomeAutomationActionNotify,
    };
    final target = rule.provider.isEmpty
        ? ''
        : ' · ${rule.provider}/${rule.deviceId}';
    final schedule = rule.trigger == 'schedule'
        ? ' · ${rule.cron} (${rule.timezone})'
        : '';
    return '$trigger · $action$target$schedule';
  }
}

class _RuleEditorDialog extends StatefulWidget {
  const _RuleEditorDialog({this.rule});

  final SmartHomeAutomationRuleInfo? rule;

  @override
  State<_RuleEditorDialog> createState() => _RuleEditorDialogState();
}

class _RuleEditorDialogState extends State<_RuleEditorDialog> {
  late final TextEditingController _name;
  late final TextEditingController _provider;
  late final TextEditingController _device;
  late final TextEditingController _condition;
  late final TextEditingController _config;
  late final TextEditingController _cron;
  late final TextEditingController _timezone;
  late String _trigger;
  late String _action;

  @override
  void initState() {
    super.initState();
    final rule = widget.rule;
    _name = TextEditingController(text: rule?.name ?? '');
    _provider = TextEditingController(text: rule?.provider ?? '');
    _device = TextEditingController(text: rule?.deviceId ?? '');
    _condition = TextEditingController(
      text: jsonEncode(rule?.condition ?? <String, Object?>{}),
    );
    _config = TextEditingController(
      text: jsonEncode(rule?.config ?? _defaultConfig('notify')),
    );
    _cron = TextEditingController(text: rule?.cron ?? '* * * * *');
    _timezone = TextEditingController(text: rule?.timezone ?? 'UTC');
    _trigger = rule?.trigger ?? 'device_changed';
    _action = rule?.action ?? 'notify';
  }

  @override
  void dispose() {
    _name.dispose();
    _provider.dispose();
    _device.dispose();
    _condition.dispose();
    _config.dispose();
    _cron.dispose();
    _timezone.dispose();
    super.dispose();
  }

  static Map<String, Object?> _defaultConfig(String action) => switch (action) {
    'ai' => {'prompt': ''},
    'device_command' => {'command': <String, Object?>{}},
    _ => {'channel': '', 'session_key': '', 'message': ''},
  };

  Map<String, Object?>? _object(String source) {
    try {
      final decoded = jsonDecode(source);
      return decoded is Map
          ? {for (final entry in decoded.entries) '${entry.key}': entry.value}
          : null;
    } catch (_) {
      return null;
    }
  }

  void _submit() {
    final loc = locOf(context);
    final condition = _object(_condition.text);
    final config = _object(_config.text);
    if (_name.text.trim().isEmpty || condition == null || config == null) {
      showStatusSnack(
        context,
        ok: false,
        message: loc.smartHomeAutomationInvalidJson,
      );
      return;
    }
    Navigator.pop(context, {
      'name': _name.text.trim(),
      'trigger': _trigger,
      'action': _action,
      'enabled': widget.rule?.enabled ?? true,
      'provider': _provider.text.trim(),
      'device_id': _device.text.trim(),
      'condition': _trigger == 'schedule' ? <String, Object?>{} : condition,
      'config': config,
      'cron': _trigger == 'schedule' ? _cron.text.trim() : null,
      'timezone': _timezone.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final rule = widget.rule;
    return AlertDialog(
      title: Text(
        rule == null
            ? loc.smartHomeAutomationCreate
            : loc.smartHomeAutomationEdit,
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                decoration: InputDecoration(
                  labelText: loc.smartHomeAutomationName,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('trigger-$_trigger'),
                initialValue: _trigger,
                decoration: InputDecoration(
                  labelText: loc.smartHomeAutomationTrigger,
                ),
                items: [
                  DropdownMenuItem(
                    value: 'device_changed',
                    child: Text(loc.smartHomeAutomationTriggerDevice),
                  ),
                  DropdownMenuItem(
                    value: 'schedule',
                    child: Text(loc.smartHomeAutomationTriggerSchedule),
                  ),
                ],
                onChanged: (value) => setState(() => _trigger = value!),
              ),
              DropdownButtonFormField<String>(
                key: ValueKey('action-$_action'),
                initialValue: _action,
                decoration: InputDecoration(
                  labelText: loc.smartHomeAutomationAction,
                ),
                items: [
                  DropdownMenuItem(
                    value: 'notify',
                    child: Text(loc.smartHomeAutomationActionNotify),
                  ),
                  DropdownMenuItem(
                    value: 'ai',
                    child: Text(loc.smartHomeAutomationActionAi),
                  ),
                  DropdownMenuItem(
                    value: 'device_command',
                    child: Text(loc.smartHomeAutomationActionDevice),
                  ),
                ],
                onChanged: (value) => setState(() {
                  _action = value!;
                  _config.text = jsonEncode(_defaultConfig(_action));
                }),
              ),
              if (_trigger == 'device_changed' ||
                  _action == 'device_command') ...[
                TextFormField(
                  controller: _provider,
                  decoration: InputDecoration(
                    labelText: loc.smartHomeAutomationProvider,
                  ),
                ),
                TextFormField(
                  controller: _device,
                  decoration: InputDecoration(
                    labelText: loc.smartHomeAutomationDevice,
                  ),
                ),
              ],
              if (_trigger == 'device_changed') ...[
                TextFormField(
                  controller: _condition,
                  minLines: 2,
                  maxLines: 5,
                  decoration: InputDecoration(
                    labelText: loc.smartHomeAutomationCondition,
                  ),
                ),
              ] else ...[
                TextFormField(
                  controller: _cron,
                  decoration: InputDecoration(
                    labelText: loc.smartHomeAutomationCron,
                  ),
                ),
                TextFormField(
                  controller: _timezone,
                  decoration: InputDecoration(
                    labelText: loc.smartHomeAutomationTimezone,
                  ),
                ),
              ],
              TextFormField(
                controller: _config,
                minLines: 4,
                maxLines: 8,
                decoration: InputDecoration(
                  labelText: loc.smartHomeAutomationConfig,
                  hintText: loc.smartHomeAutomationFormHint,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(loc.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(loc.save)),
      ],
    );
  }
}
