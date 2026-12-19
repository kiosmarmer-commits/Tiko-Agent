import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../data/agent_repository.dart';
import '../data/models.dart';
import '../l10n/loc.dart';
import '../ui/theme.dart';
import 'page_header.dart';
import 'refresh_icon_button.dart';
import 'smart_home_automation_view.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

typedef SmartHomeRuntimeEventSource = Stream<Map<String, dynamic>> Function();

final _sensitiveStateKey = RegExp(
  'token|secret|password|passwd|credential|private.?key|access.?key|authorization',
  caseSensitive: false,
);

Map<String, Object?> _visibleDeviceState(Map<String, Object?> state) => {
  for (final entry in state.entries)
    if (!_sensitiveStateKey.hasMatch(entry.key)) entry.key: entry.value,
};

/// Smart home device list, detail, quick controls, and real-time updates.
class SmartHomePage extends StatefulWidget {
  const SmartHomePage({
    super.key,
    required this.repo,
    required this.online,
    this.eventSource,
  });

  final AgentRepository repo;
  final bool online;
  final SmartHomeRuntimeEventSource? eventSource;

  @override
  State<SmartHomePage> createState() => _SmartHomePageState();
}

class _SmartHomePageState extends State<SmartHomePage> {
  SmartHomeSnapshot? _providers;
  List<SmartDeviceInfo> _devices = const [];
  String _providerFilter = '';
  bool _loading = false;
  bool _executing = false;
  String? _error;
  String? _lastResult;
  StreamSubscription<Map<String, dynamic>>? _eventSubscription;
  Timer? _eventRetry;
  bool _realtimeConnected = false;

  @override
  void initState() {
    super.initState();
    _refresh();
    if (widget.eventSource != null) _listenEvents();
  }

  @override
  void dispose() {
    _eventRetry?.cancel();
    unawaited(_eventSubscription?.cancel());
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!mounted || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final providers = await widget.repo.smartHome();
      final devices = await widget.repo.smartHomeDevices(
        provider: _providerFilter.isEmpty ? null : _providerFilter,
      );
      if (!mounted) return;
      setState(() {
        _providers = providers;
        _devices = devices;
      });
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _listenEvents() {
    final source = widget.eventSource;
    if (source == null || !mounted) return;
    _eventRetry?.cancel();
    unawaited(_eventSubscription?.cancel());
    if (mounted) setState(() => _realtimeConnected = true);
    _eventSubscription = source().listen(
      _onRuntimeEvent,
      onError: (_) => _onRealtimeDisconnected(),
      onDone: _onRealtimeDisconnected,
    );
  }

  void _onRealtimeDisconnected() {
    if (!mounted) return;
    setState(() => _realtimeConnected = false);
    _eventRetry?.cancel();
    _eventRetry = Timer(const Duration(seconds: 2), _listenEvents);
  }

  void _onRuntimeEvent(Map<String, dynamic> event) {
    if (event['type'] != 'smart_home.device_changed' || !mounted) return;
    final provider = '${event['provider'] ?? ''}';
    final deviceId = '${event['device_id'] ?? ''}';
    final index = _devices.indexWhere(
      (device) => device.provider == provider && device.id == deviceId,
    );
    setState(() => _realtimeConnected = true);
    if (index < 0) {
      unawaited(_refresh());
      return;
    }
    final device = _devices[index];
    final incoming = event['state'];
    final state = incoming is Map
        ? <String, Object?>{
            ...device.state,
            for (final entry in incoming.entries) '${entry.key}': entry.value,
          }
        : device.state;
    _devices[index] = device.withState(state, online: event['online'] as bool?);
  }

  Future<void> _setFilter(String provider) async {
    if (_providerFilter == provider) return;
    setState(() => _providerFilter = provider);
    await _refresh();
  }

  Future<void> _executeDevice(SmartDeviceInfo device) async {
    final command = await _askCommand(device);
    if (command != null && mounted) {
      await _executeCommand(device, command);
    }
  }

  Future<void> _executeCommand(
    SmartDeviceInfo device,
    Map<String, dynamic> command,
  ) async {
    final loc = locOf(context);
    setState(() {
      _executing = true;
      _lastResult = null;
    });
    try {
      final result = await widget.repo.smartHomeExecute(
        device.provider,
        device.id,
        command,
      );
      if (!mounted) return;
      setState(() {
        _lastResult = loc.smartHomeExecResult(device.name, result.toString());
      });
      await _refresh();
    } catch (error) {
      if (mounted) {
        setState(() {
          _lastResult = null;
          _error = loc.smartHomeExecFailed('$error');
        });
      }
    } finally {
      if (mounted) setState(() => _executing = false);
    }
  }

  Future<Map<String, dynamic>?> _askCommand(SmartDeviceInfo device) {
    final loc = locOf(context);
    final controller = TextEditingController(
      text: device.capabilities.contains('switch')
          ? '{"action": "on"}'
          : '{"action": "toggle"}',
    );
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.smartHomeExecTitle(device.name)),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 1,
          maxLines: 4,
          decoration: InputDecoration(
            labelText: loc.commandLabel,
            hintText: '{"action": "on"}',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () {
              try {
                final decoded = jsonDecode(controller.text);
                if (decoded is Map && decoded.isNotEmpty) {
                  Navigator.pop(dialogContext, {
                    for (final entry in decoded.entries)
                      '${entry.key}': entry.value,
                  });
                }
              } catch (_) {
                // JSON invalid: dialog tetap terbuka agar user memperbaiki.
              }
            },
            child: Text(loc.sendButton),
          ),
        ],
      ),
    );
  }

  Future<void> _showDetails(SmartDeviceInfo device) async {
    final loc = locOf(context);
    final visibleState = _visibleDeviceState(device.state);
    final onCommand = _quickCommand(device, true);
    final offCommand = _quickCommand(device, false);
    final result = await showDialog<Object>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${loc.smartHomeDeviceDetails}: ${device.name}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${device.provider} · ${device.id}'),
              if (device.category != null) Text(device.category!),
              Text(
                device.online == true
                    ? loc.smartHomeOnline
                    : loc.smartHomeOffline,
              ),
              if (device.capabilities.isNotEmpty)
                Text(loc.smartHomeCapabilities(device.capabilities.join(', '))),
              const SizedBox(height: 12),
              Text(
                loc.smartHomeDeviceState,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              ...visibleState.entries.map(
                (entry) => ListTile(
                  dense: true,
                  title: Text(entry.key),
                  subtitle: Text('${entry.value}'),
                ),
              ),
              if (onCommand == null && offCommand == null)
                Text(loc.smartHomeDeviceNoQuickControl),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'settings'),
            child: Text(loc.smartHomeDeviceSettings),
          ),
          if (offCommand != null)
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, offCommand),
              child: Text(loc.smartHomeDeviceTurnOff),
            ),
          if (onCommand != null)
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, onCommand),
              child: Text(loc.smartHomeDeviceTurnOn),
            ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    if (result == 'settings') {
      await _executeDevice(device);
    } else if (result is Map) {
      await _executeCommand(device, Map<String, dynamic>.from(result));
    }
  }

  Map<String, dynamic>? _quickCommand(SmartDeviceInfo device, bool turnOn) {
    final domain = device.category ?? device.id.split('.').first;
    if (device.provider == 'home_assistant') {
      if (domain == 'light' || domain == 'switch' || domain == 'fan') {
        return {
          'service': '$domain.turn_${turnOn ? 'on' : 'off'}',
          'entity_id': device.id,
        };
      }
      if (domain == 'lock') {
        return {
          'service': turnOn ? 'lock.lock' : 'lock.unlock',
          'entity_id': device.id,
        };
      }
      if (domain == 'cover') {
        return {
          'service': turnOn ? 'cover.open_cover' : 'cover.close_cover',
          'entity_id': device.id,
        };
      }
    }
    if (device.provider == 'google_home') {
      final supportsOnOff = device.capabilities.any(
        (capability) => capability.contains('OnOff'),
      );
      if (supportsOnOff) {
        return {
          'command': 'sdm.devices.commands.OnOff.SetOnOff',
          'params': {'on': turnOn},
        };
      }
    }
    if (device.provider == 'ewelink_cube' &&
        (device.state.containsKey('power') ||
            device.capabilities.contains('power'))) {
      return {
        'state': {
          'power': {'powerState': turnOn ? 'on' : 'off'},
        },
      };
    }
    if (device.provider == 'tuya') {
      String? code;
      for (final key in device.state.keys) {
        if (key.startsWith('switch_')) {
          code = key;
          break;
        }
      }
      code ??= device.capabilities
          .where((capability) => capability.startsWith('switch_'))
          .firstOrNull;
      if (code != null) {
        return {
          'commands': [
            {'code': code, 'value': turnOn},
          ],
        };
      }
    }
    return null;
  }

  void _openAutomations() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          body: SmartHomeAutomationPage(
            repo: widget.repo,
            online: widget.online,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final providers = _providers?.providers ?? const <String>[];
    return Column(
      children: [
        PageHeader(
          title: 'Smart home',
          subtitle: _providers == null
              ? loc.smartHomeSubtitleEmpty
              : loc.smartHomeSubtitle(providers.length, _devices.length),
          online: widget.online,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.eventSource != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    _realtimeConnected
                        ? loc.smartHomeRealtimeConnected
                        : loc.smartHomeRealtimeReconnecting,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              IconButton(
                tooltip: loc.smartHomeAutomationsTitle,
                onPressed: _openAutomations,
                icon: const Icon(Icons.rule_outlined),
              ),
              RefreshIconButton(
                tooltip: loc.reloadTooltip,
                onPressed: _loading ? null : _refresh,
                refreshing: _loading,
              ),
            ],
          ),
        ),
        if (_loading) StatusViews.loadingBanner(context),
        if (_error != null)
          StatusViews.errorBanner(context, _error!, onRetry: _refresh),
        if (providers.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final provider in providers)
                  ChoiceChip(
                    key: Key('chip-provider-$provider'),
                    label: Text(provider),
                    selected: _providerFilter == provider,
                    onSelected: (_) => unawaited(
                      _setFilter(_providerFilter == provider ? '' : provider),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: _devices.isEmpty && !_loading
              ? StatusViews.empty(
                  context,
                  message: _error != null
                      ? loc.smartHomeUnavailable
                      : loc.smartHomeNoDevices,
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _devices.length,
                  itemBuilder: (context, index) {
                    final device = _devices[index];
                    return _DeviceCard(
                      device: device,
                      executing: _executing,
                      onExecute: () => unawaited(_executeDevice(device)),
                      onTap: () => unawaited(_showDetails(device)),
                    );
                  },
                ),
        ),
        if (_lastResult != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              _lastResult!,
              key: const Key('text-smart-home-result'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({
    required this.device,
    required this.executing,
    required this.onExecute,
    required this.onTap,
  });

  final SmartDeviceInfo device;
  final bool executing;
  final VoidCallback onExecute;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final online = device.online;
    final visibleState = _visibleDeviceState(device.state);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        key: Key('device-${device.provider}-${device.id}'),
        onTap: onTap,
        leading: Icon(switch (device.category) {
          'light' => Icons.lightbulb_outline,
          'switch' || 'socket' => Icons.power_outlined,
          'climate' => Icons.thermostat_outlined,
          'cover' => Icons.blinds_outlined,
          _ => Icons.devices_other_outlined,
        }, color: online == false ? context.simpulMuted : context.simpulAccent),
        title: Text(device.name),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${device.provider} · ${device.id}'
              '${online == null
                  ? ''
                  : online == true
                  ? ' · ${locOf(context).smartHomeOnline}'
                  : ' · ${locOf(context).smartHomeOffline}'}',
            ),
            if (device.capabilities.isNotEmpty)
              Text(
                locOf(
                  context,
                ).smartHomeCapabilities(device.capabilities.join(', ')),
              ),
            if (visibleState.isNotEmpty)
              Text(
                locOf(context).smartHomeStateLabel(
                  visibleState.entries
                      .take(4)
                      .map((entry) => '${entry.key}=${entry.value}')
                      .join(', '),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        trailing: executing
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : IconButton(
                key: Key('btn-execute-${device.id}'),
                tooltip: 'Kirim perintah',
                onPressed: onExecute,
                icon: const Icon(Icons.bolt_outlined),
              ),
      ),
    );
  }
}
