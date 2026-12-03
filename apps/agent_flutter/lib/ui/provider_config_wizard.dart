import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n/generated/app_localizations.dart';
import '../l10n/loc.dart';
import '../ui/theme.dart';

/// Wizard tambah/ubah provider AI (GUI-P0): dua langkah ramah pemula —
/// (1) pilih layanan dari katalog preset, (2) isi detail + test koneksi.
///
/// Fail-closed: API key plaintext hanya dikirim sekali ke daemon dan
/// disimpan di env file 0600; config hanya memegang SecretRef `env:VAR`.
/// Return body upsert (`Map`) bila user menekan Simpan, null bila batal.
Future<Map<String, dynamic>?> showProviderConfigWizard(
  BuildContext context, {
  required List<ProviderPresetInfo> presets,
  ProviderConfigEntry? existing,
  required Future<Map<String, dynamic>> Function(Map<String, dynamic> body)
  onTest,
}) {
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (_) => _ProviderConfigWizard(
      presets: presets,
      existing: existing,
      onTest: onTest,
    ),
  );
}

class _ProviderConfigWizard extends StatefulWidget {
  const _ProviderConfigWizard({
    required this.presets,
    required this.onTest,
    this.existing,
  });

  final List<ProviderPresetInfo> presets;
  final ProviderConfigEntry? existing;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body) onTest;

  @override
  State<_ProviderConfigWizard> createState() => _ProviderConfigWizardState();
}

class _ProviderConfigWizardState extends State<_ProviderConfigWizard> {
  static const _noKeyTypes = {'mock', 'ollama_native', 'llamacpp', 'moa'};
  static const _builtinChips = {'ollama_native', 'mock'};

  late final TextEditingController _id;
  late final TextEditingController _baseUrl;
  late final TextEditingController _model;
  late final TextEditingController _apiKey;
  late final TextEditingController? _customType;
  String? _type;
  bool _enabled = true;
  bool _obscureKey = true;
  bool _testing = false;
  String? _testNote;
  bool _testOk = false;
  int _step = 0;
  String? _error;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _id = TextEditingController(text: existing?.id ?? '');
    _baseUrl = TextEditingController(text: existing?.baseUrl ?? '');
    _model = TextEditingController(text: existing?.model ?? '');
    _apiKey = TextEditingController();
    _type = existing?.type;
    _enabled = existing?.enabled ?? true;
    final needsCustomType =
        existing != null && !_isPresetOrBuiltin(existing.type);
    _customType = needsCustomType
        ? TextEditingController(text: existing.type)
        : null;
    if (_editing) _step = 1;
  }

  bool _isPresetOrBuiltin(String type) =>
      _builtinChips.contains(type) || widget.presets.any((p) => p.id == type);

  @override
  void dispose() {
    _id.dispose();
    _baseUrl.dispose();
    _model.dispose();
    _apiKey.dispose();
    _customType?.dispose();
    super.dispose();
  }

  ProviderPresetInfo? get _selectedPreset {
    final type = _type;
    if (type == null) return null;
    for (final p in widget.presets) {
      if (p.id == type) return p;
    }
    return null;
  }

  bool get _needsKey =>
      !_noKeyTypes.contains(_effectiveType) &&
      !(widget.existing?.secretPresent ?? false);

  String get _effectiveType =>
      _type == 'custom' ? (_customType?.text.trim() ?? '') : (_type ?? '');

  void _selectType(String type) {
    setState(() {
      _type = type;
      _error = null;
      _testNote = null;
      final preset = widget.presets.where((p) => p.id == type).firstOrNull;
      if (preset != null) {
        if (_baseUrl.text.trim().isEmpty) _baseUrl.text = preset.baseUrl;
        if (_model.text.trim().isEmpty && preset.defaultModel != null) {
          _model.text = preset.defaultModel!;
        }
        if (_id.text.trim().isEmpty) _id.text = type;
      } else if (type == 'ollama_native') {
        if (_id.text.trim().isEmpty) _id.text = 'ollama_local';
        if (_baseUrl.text.trim().isEmpty) {
          _baseUrl.text = 'http://127.0.0.1:11434';
        }
      } else if (_id.text.trim().isEmpty) {
        _id.text = type;
      }
    });
  }

  Future<void> _runTest() async {
    final type = _effectiveType;
    setState(() {
      _testing = true;
      _testNote = null;
      _error = null;
    });
    try {
      final result = await widget.onTest({
        'type': type,
        if (_baseUrl.text.trim().isNotEmpty) 'base_url': _baseUrl.text.trim(),
        if (_apiKey.text.trim().isNotEmpty) 'api_key': _apiKey.text.trim(),
      });
      if (!mounted) return;
      final ok = result['ok'] == true;
      final skipped = result['skipped'] == true;
      final models = result['models'] is int ? result['models'] as int : 0;
      final loc = locOf(context);
      setState(() {
        _testOk = ok;
        _testNote = skipped
            ? (result['note'] as String? ?? loc.providerWizardTestOkNoModels)
            : ok
            ? (models > 0
                  ? loc.providerWizardTestOk(models)
                  : loc.providerWizardTestOkNoModels)
            : (result['note'] as String? ?? loc.providerWizardTestFail);
      });
    } catch (e) {
      setState(() {
        _testOk = false;
        _testNote = '$e';
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Map<String, dynamic>? _submit() {
    final loc = locOf(context);
    final id = _id.text.trim();
    final type = _effectiveType;
    if (id.isEmpty) {
      setState(() => _error = loc.providerWizardNameInvalid);
      return null;
    }
    if (type.isEmpty) {
      setState(() => _error = loc.providerWizardNameInvalid);
      return null;
    }
    final key = _apiKey.text.trim();
    if (_needsKey && key.isEmpty && !_editing) {
      setState(() => _error = loc.providerWizardKeyRequired);
      return null;
    }
    return {
      'id': id,
      'type': type,
      if (_baseUrl.text.trim().isNotEmpty) 'base_url': _baseUrl.text.trim(),
      if (_model.text.trim().isNotEmpty) 'model': _model.text.trim(),
      if (key.isNotEmpty) 'api_key': key,
      'enabled': _enabled,
    };
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return AlertDialog(
      title: Text(
        _editing
            ? loc.providerWizardTitleEdit(widget.existing!.id)
            : loc.providerWizardTitleAdd,
      ),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!_editing)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _step == 0
                        ? loc.providerWizardStepService
                        : loc.providerWizardStepDetail,
                    style: TextStyle(
                      color: context.simpulMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              if (!_editing && _step == 0) _buildPresetPicker(loc),
              if (!_editing && _step == 0)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _type == null
                        ? null
                        : () => setState(() => _step = 1),
                    child: Text(loc.onboardingNext),
                  ),
                ),
              if (_editing || _step == 1) _buildForm(loc),
            ],
          ),
        ),
      ),
      actions: [
        if ((!_editing && _step == 1))
          TextButton(
            onPressed: () => setState(() {
              _step = 0;
              _error = null;
            }),
            child: Text(loc.onboardingBack),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(loc.providerWizardCancel),
        ),
        if (_editing || _step == 1)
          FilledButton(
            key: const Key('provider-wizard-save'),
            onPressed: () {
              final body = _submit();
              if (body == null) return;
              Navigator.of(context).pop(body);
            },
            child: Text(loc.providerWizardSave),
          ),
      ],
    );
  }

  Widget _buildPresetPicker(AppLocalizations loc) {
    final chips = <Widget>[
      for (final preset in widget.presets)
        Padding(
          padding: const EdgeInsets.only(right: 8, bottom: 8),
          child: ChoiceChip(
            key: Key('provider-preset-${preset.id}'),
            label: Text(preset.id),
            selected: _type == preset.id,
            onSelected: (_) => _selectType(preset.id),
          ),
        ),
      for (final builtin in _builtinChips)
        Padding(
          padding: const EdgeInsets.only(right: 8, bottom: 8),
          child: ChoiceChip(
            key: Key('provider-preset-$builtin'),
            label: Text(
              builtin == 'ollama_native'
                  ? loc.providerWizardOllamaLocal
                  : builtin,
            ),
            selected: _type == builtin,
            onSelected: (_) => _selectType(builtin),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(right: 8, bottom: 8),
        child: ChoiceChip(
          key: const Key('provider-preset-custom'),
          label: Text(loc.providerWizardCustom),
          selected: _type != null && !_isPresetOrBuiltin(_type!),
          onSelected: (_) => setState(() {
            _type = 'custom';
            _customType ??= TextEditingController();
          }),
        ),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          loc.providerWizardServiceHelp,
          style: TextStyle(color: context.simpulMuted, fontSize: 12),
        ),
        const SizedBox(height: SimpulTheme.m),
        Wrap(children: chips),
        if (_type != null && !_isPresetOrBuiltin(_type!)) ...[
          const SizedBox(height: SimpulTheme.m),
          TextField(
            key: const Key('provider-wizard-custom-type'),
            controller: _customType,
            decoration: InputDecoration(
              labelText: loc.providerWizardTypeLabel,
              hintText: 'openai_compat',
              border: const OutlineInputBorder(),
              helperText: loc.providerWizardTypeHelp,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
        if (widget.presets.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              loc.providerConfigLoadFailed,
              style: TextStyle(color: context.simpulMuted, fontSize: 12),
            ),
          ),
      ],
    );
  }

  Widget _buildForm(AppLocalizations loc) {
    final preset = _selectedPreset;
    final needsKeyNow = _needsKey;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: const Key('provider-wizard-id'),
          controller: _id,
          decoration: InputDecoration(
            labelText: loc.providerWizardNameLabel,
            hintText: 'openai-utama',
            border: const OutlineInputBorder(),
            helperText: loc.providerWizardNameHelp,
          ),
        ),
        const SizedBox(height: SimpulTheme.m),
        TextField(
          key: const Key('provider-wizard-base-url'),
          controller: _baseUrl,
          enabled: true,
          decoration: InputDecoration(
            labelText: loc.providerWizardBaseUrlLabel,
            border: const OutlineInputBorder(),
            helperText: preset == null
                ? loc.providerWizardBaseUrlHelp
                : loc.providerWizardBaseUrlPreset(preset.baseUrl),
          ),
        ),
        const SizedBox(height: SimpulTheme.m),
        TextField(
          key: const Key('provider-wizard-model'),
          controller: _model,
          decoration: InputDecoration(
            labelText: loc.providerWizardModelLabel,
            border: const OutlineInputBorder(),
            helperText: loc.providerWizardModelHelp,
          ),
        ),
        const SizedBox(height: SimpulTheme.m),
        TextField(
          key: const Key('provider-wizard-api-key'),
          controller: _apiKey,
          obscureText: _obscureKey,
          enabled: !_noKeyTypes.contains(_effectiveType),
          decoration: InputDecoration(
            labelText: loc.providerWizardApiKeyLabel,
            border: const OutlineInputBorder(),
            helperText: _editing
                ? loc.providerWizardEditKeyHint
                : loc.providerWizardApiKeyHelp,
            suffixIcon: _noKeyTypes.contains(_effectiveType)
                ? null
                : IconButton(
                    tooltip: loc.providerWizardToggleKey,
                    onPressed: () => setState(() => _obscureKey = !_obscureKey),
                    icon: Icon(
                      _obscureKey ? Icons.visibility_off : Icons.visibility,
                    ),
                  ),
          ),
        ),
        if (needsKeyNow && _apiKey.text.trim().isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              loc.providerWizardKeyRequired,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 12,
              ),
            ),
          ),
        const SizedBox(height: SimpulTheme.m),
        SwitchListTile(
          key: const Key('provider-wizard-enabled'),
          contentPadding: EdgeInsets.zero,
          title: Text(loc.providerWizardEnabled),
          value: _enabled,
          onChanged: (v) => setState(() => _enabled = v),
        ),
        const SizedBox(height: SimpulTheme.s),
        Row(
          children: [
            OutlinedButton.icon(
              key: const Key('provider-wizard-test'),
              onPressed: _testing ? null : _runTest,
              icon: _testing
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.wifi_tethering, size: 18),
              label: Text(
                _testing ? loc.providerWizardTesting : loc.providerWizardTest,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _testNote == null
                  ? const SizedBox.shrink()
                  : Text(
                      _testNote!,
                      key: const Key('provider-wizard-test-result'),
                      style: TextStyle(
                        fontSize: 12,
                        color: _testOk
                            ? Colors.green.shade700
                            : Theme.of(context).colorScheme.error,
                      ),
                    ),
            ),
          ],
        ),
        const SizedBox(height: SimpulTheme.s),
        Text(
          loc.providerWizardRestartNote,
          style: TextStyle(color: context.simpulMuted, fontSize: 12),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _error!,
              key: const Key('provider-wizard-error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    );
  }
}
