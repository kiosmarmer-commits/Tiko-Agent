import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import '../ui/theme.dart';

/// Wizard tambah/ubah server MCP (GUI-P1): satu langkah ramah pemula —
/// pilih tipe (stdio lokal / http remote), isi detail, allowlist tool,
/// dan secret header/env opsional.
///
/// Fail-closed: nilai secret plaintext hanya dikirim sekali ke daemon dan
/// disimpan di env file 0600; config hanya memegang SecretRef `env:VAR`.
/// Return body upsert (`Map`) bila user menekan Simpan, null bila batal.
Future<Map<String, dynamic>?> showMcpServerWizard(
  BuildContext context, {
  McpConfigEntry? existing,
}) {
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (_) => _McpServerWizard(existing: existing),
  );
}

/// Parse baris `Nama: nilai` (satu per baris) dari textarea header/env.
Map<String, String> parseKvLines(String raw) {
  final out = <String, String>{};
  for (final line in raw.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final idx = trimmed.indexOf(':');
    if (idx <= 0) continue;
    final key = trimmed.substring(0, idx).trim();
    final value = trimmed.substring(idx + 1).trim();
    if (key.isEmpty || value.isEmpty) continue;
    out[key] = value;
  }
  return out;
}

class _McpServerWizard extends StatefulWidget {
  const _McpServerWizard({this.existing});

  final McpConfigEntry? existing;

  @override
  State<_McpServerWizard> createState() => _McpServerWizardState();
}

class _McpServerWizardState extends State<_McpServerWizard> {
  static final _idRe = RegExp(r'^[a-z][a-z0-9_-]{0,31}$');

  late final TextEditingController _id;
  late final TextEditingController _command;
  late final TextEditingController _args;
  late final TextEditingController _url;
  late final TextEditingController _allow;
  late final TextEditingController _headers;
  late final TextEditingController _env;
  String _type = 'stdio';
  String _risk = 'high';
  bool _enabled = true;
  String? _error;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _id = TextEditingController(text: existing?.id ?? '');
    _command = TextEditingController(text: existing?.command ?? '');
    _args = TextEditingController(text: existing?.args.join(' ') ?? '');
    _url = TextEditingController(text: existing?.url ?? '');
    _allow = TextEditingController(text: existing?.allow.join(', ') ?? '');
    // Edit mode: secret plaintext tidak dikirim balik ke GUI — prefill
    // SecretRef `env:VAR` (dipakai apa adanya backend, secret tidak berubah
    // kecuali user menimpa nilainya).
    _headers = TextEditingController(
      text: [
        for (final e in existing?.headers.entries ?? const <MapEntry<String, String>>[])
          '${e.key}: env:${e.value}',
      ].join('\n'),
    );
    _env = TextEditingController(
      text: [
        for (final e in existing?.envVars.entries ?? const <MapEntry<String, String>>[])
          '${e.key}: env:${e.value}',
      ].join('\n'),
    );
    _type = existing?.type ?? 'stdio';
    _risk = existing?.risk ?? 'high';
    _enabled = existing?.enabled ?? true;
  }

  @override
  void dispose() {
    _id.dispose();
    _command.dispose();
    _args.dispose();
    _url.dispose();
    _allow.dispose();
    _headers.dispose();
    _env.dispose();
    super.dispose();
  }

  Map<String, dynamic>? _submit() {
    final loc = locOf(context);
    final id = _id.text.trim();
    if (!_idRe.hasMatch(id)) {
      setState(() => _error = loc.mcpWizardIdInvalid);
      return null;
    }
    final type = _type;
    final command = _command.text.trim();
    final url = _url.text.trim();
    if (type == 'stdio' && command.isEmpty) {
      setState(() => _error = loc.mcpWizardCommandRequired);
      return null;
    }
    if (type == 'http') {
      final uri = Uri.tryParse(url);
      if (url.isEmpty ||
          uri == null ||
          !const {'http', 'https'}.contains(uri.scheme) ||
          uri.host.isEmpty) {
        setState(() => _error = loc.mcpWizardUrlInvalid);
        return null;
      }
    }
    final allow = [
      for (final part in _allow.text.split(',')) part.trim(),
    ]..removeWhere((a) => a.isEmpty);
    if (allow.isEmpty) {
      setState(() => _error = loc.mcpWizardAllowRequired);
      return null;
    }
    return {
      'id': id,
      'type': type,
      if (type == 'stdio') 'command': command,
      if (type == 'stdio')
        'args': [for (final a in _args.text.trim().split(RegExp(r'\s+'))) if (a.isNotEmpty) a],
      if (type == 'http') 'url': url,
      'allow': allow,
      'risk': _risk,
      'enabled': _enabled,
      if (parseKvLines(_headers.text).isNotEmpty)
        'headers': parseKvLines(_headers.text),
      if (parseKvLines(_env.text).isNotEmpty) 'env': parseKvLines(_env.text),
    };
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return AlertDialog(
      title: Text(
        _editing ? loc.mcpWizardTitleEdit(widget.existing!.id) : loc.mcpWizardTitleAdd,
      ),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                loc.mcpWizardHelp,
                style: TextStyle(color: context.simpulMuted, fontSize: 12),
              ),
              const SizedBox(height: SimpulTheme.m),
              SegmentedButton<String>(
                key: const Key('mcp-wizard-type'),
                segments: [
                  ButtonSegment(
                    value: 'stdio',
                    label: Text(loc.mcpWizardTypeStdio),
                    icon: const Icon(Icons.terminal, size: 18),
                  ),
                  ButtonSegment(
                    value: 'http',
                    label: Text(loc.mcpWizardTypeHttp),
                    icon: const Icon(Icons.public, size: 18),
                  ),
                ],
                selected: {_type},
                onSelectionChanged: (s) => setState(() {
                  _type = s.first;
                  _error = null;
                }),
              ),
              const SizedBox(height: SimpulTheme.m),
              TextField(
                key: const Key('mcp-wizard-id'),
                controller: _id,
                decoration: InputDecoration(
                  labelText: loc.mcpWizardIdLabel,
                  hintText: 'github-remote',
                  border: const OutlineInputBorder(),
                  helperText: loc.mcpWizardIdHelp,
                ),
              ),
              const SizedBox(height: SimpulTheme.m),
              if (_type == 'stdio') ...[
                TextField(
                  key: const Key('mcp-wizard-command'),
                  controller: _command,
                  decoration: InputDecoration(
                    labelText: loc.mcpWizardCommandLabel,
                    hintText: 'npx',
                    border: const OutlineInputBorder(),
                    helperText: loc.mcpWizardCommandHelp,
                  ),
                ),
                const SizedBox(height: SimpulTheme.m),
                TextField(
                  key: const Key('mcp-wizard-args'),
                  controller: _args,
                  decoration: InputDecoration(
                    labelText: loc.mcpWizardArgsLabel,
                    hintText: '-y @modelcontextprotocol/server-github',
                    border: const OutlineInputBorder(),
                    helperText: loc.mcpWizardArgsHelp,
                  ),
                ),
              ] else ...[
                TextField(
                  key: const Key('mcp-wizard-url'),
                  controller: _url,
                  decoration: InputDecoration(
                    labelText: loc.mcpWizardUrlLabel,
                    hintText: 'https://mcp.example.com/mcp',
                    border: const OutlineInputBorder(),
                    helperText: loc.mcpWizardUrlHelp,
                  ),
                ),
              ],
              const SizedBox(height: SimpulTheme.m),
              TextField(
                key: const Key('mcp-wizard-allow'),
                controller: _allow,
                decoration: InputDecoration(
                  labelText: loc.mcpWizardAllowLabel,
                  hintText: 'search_file, read_file',
                  border: const OutlineInputBorder(),
                  helperText: loc.mcpWizardAllowHelp,
                ),
              ),
              const SizedBox(height: SimpulTheme.m),
              DropdownButtonFormField<String>(
                key: const Key('mcp-wizard-risk'),
                initialValue: _risk,
                decoration: InputDecoration(
                  labelText: loc.mcpWizardRiskLabel,
                  border: const OutlineInputBorder(),
                  helperText: loc.mcpWizardRiskHelp,
                ),
                items: [
                  for (final r in const ['medium', 'high', 'critical'])
                    DropdownMenuItem(value: r, child: Text(r)),
                ],
                onChanged: (v) => setState(() => _risk = v ?? 'high'),
              ),
              const SizedBox(height: SimpulTheme.m),
              TextField(
                key: const Key('mcp-wizard-headers'),
                controller: _headers,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: loc.mcpWizardHeadersLabel,
                  hintText: 'Authorization: Bearer ghp_xxx',
                  border: const OutlineInputBorder(),
                  helperText: loc.mcpWizardHeadersHelp,
                ),
              ),
              const SizedBox(height: SimpulTheme.m),
              TextField(
                key: const Key('mcp-wizard-env'),
                controller: _env,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: loc.mcpWizardEnvLabel,
                  hintText: 'GITHUB_PERSONAL_ACCESS_TOKEN: ghp_xxx',
                  border: const OutlineInputBorder(),
                  helperText: loc.mcpWizardEnvHelp,
                ),
              ),
              const SizedBox(height: SimpulTheme.s),
              SwitchListTile(
                key: const Key('mcp-wizard-enabled'),
                contentPadding: EdgeInsets.zero,
                title: Text(loc.mcpWizardEnabled),
                value: _enabled,
                onChanged: (v) => setState(() => _enabled = v),
              ),
              const SizedBox(height: SimpulTheme.s),
              Text(
                loc.mcpWizardRestartNote,
                style: TextStyle(color: context.simpulMuted, fontSize: 12),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    key: const Key('mcp-wizard-error'),
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(loc.providerWizardCancel),
        ),
        FilledButton(
          key: const Key('mcp-wizard-save'),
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
}
