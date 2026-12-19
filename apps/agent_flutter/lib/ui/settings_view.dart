import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../daemon/desktop_daemon.dart';
import '../daemon/token_secret.dart';
import '../l10n/generated/app_localizations.dart';
import 'page_header.dart';
import 'settings_store.dart';
import 'theme.dart';

/// Callback signature mirroring the existing connection update flow.
typedef OnConnect = FutureOr<void> Function({
  required String base,
  required String tok,
});

/// Unified settings screen (UI-SET) used by the desktop rail, the mobile
/// "More" page and the web build: appearance, connection, behaviour.
class SettingsView extends StatefulWidget {
  const SettingsView({
    super.key,
    required this.settings,
    required this.baseUrl,
    required this.token,
    required this.online,
    required this.onConnect,
    required this.onSettingsChanged,
    this.daemonCard,
    this.backupCard,
    this.voiceCard,
    this.onOpenHooks,
    this.onOpenAgentConfig,
    this.daemonStatus,
    this.profileNames = const [],
  });

  final AppSettings settings;
  final String baseUrl;
  final String token;
  final bool online;
  final OnConnect onConnect;
  final void Function(AppSettings) onSettingsChanged;
  final Widget? daemonCard;

  /// Kartu backup/export settings (GUI-P2): null = sembunyikan section.
  final Widget? backupCard;

  final Widget? voiceCard;

  /// SETTINGS-HOOKS: buka halaman Hooks (null = sembunyikan pintasan).
  final VoidCallback? onOpenHooks;

  /// Fase 56 fase B: buka halaman pengaturan algoritma agent
  /// (null = sembunyikan pintasan).
  final VoidCallback? onOpenAgentConfig;

  /// Status daemon dari `GET /v1/status` (GUI-P1-08): ditampilkan
  /// read-only — config daemon immutable saat hidup (ubah config + restart).
  final Map<String, dynamic>? daemonStatus;

  /// M3 (docs/30): nama profil terdaftar (dari registry). Kosong = sembunyi
  /// (web/Android atau belum ada profil) — perilaku lama tetap utuh.
  final List<String> profileNames;

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  late final _formKey = GlobalKey<FormState>();
  late final baseC = TextEditingController(text: widget.baseUrl);
  late final tokC = TextEditingController(text: widget.token);
  bool _tokenVisible = false;
  bool _connecting = false;
  String? _connectionFeedback;
  bool _connectionFailed = false;

  @override
  void dispose() {
    baseC.dispose();
    tokC.dispose();
    super.dispose();
  }

  void _update(AppSettings next) {
    widget.onSettingsChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final brightness = Theme.of(context).brightness;
    final settings = widget.settings;
    // docs/117: PageHeader — konsistensi hierarki halaman (judul + subtitle
    // + pill online) dengan halaman lain (docs/111).
    return Column(
      children: [
        PageHeader(
          title: loc.navRouteSettings,
          subtitle: loc.settingsSubtitle,
          online: widget.online,
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 980),
              child: ListView(
                padding: const EdgeInsets.all(SimpulTheme.xl),
                children: [
        _scopeCaption(
          context,
          loc.settingsScopeDevice,
        ),
        _sectionTitle(context, loc.sectionAppearance),
        _panel(
          brightness,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.brightness_6_outlined),
                title: Text(loc.themeModeLabel),
                trailing: SegmentedButton<ThemeMode>(
                  segments: [
                    ButtonSegment(
                      value: ThemeMode.system,
                      icon: Icon(Icons.settings_suggest_outlined),
                      label: Text(loc.themeSystem),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      icon: Icon(Icons.dark_mode_outlined),
                      label: Text(loc.themeDark),
                    ),
                    ButtonSegment(
                      value: ThemeMode.light,
                      icon: Icon(Icons.light_mode_outlined),
                      label: Text(loc.themeLight),
                    ),
                  ],
                  selected: {settings.themeMode},
                  onSelectionChanged: (selection) =>
                      _update(settings.copyWith(themeMode: selection.first)),
                ),
              ),
              ListTile(
                key: const Key('settings-text-scale'),
                leading: const Icon(Icons.format_size),
                title: Text(loc.textSizeLabel),
                subtitle: SegmentedButton<double>(
                  segments: [
                    ButtonSegment(
                      value: 0.85,
                      label: Text(loc.textScaleSmall),
                    ),
                    ButtonSegment(
                      value: 1.0,
                      label: Text(loc.textScaleNormal),
                    ),
                    ButtonSegment(
                      value: 1.15,
                      label: Text(loc.textScaleLarge),
                    ),
                    ButtonSegment(
                      value: 1.3,
                      label: Text(loc.textScaleXl),
                    ),
                  ],
                  selected: {settings.textScale},
                  onSelectionChanged: (selection) =>
                      _update(settings.copyWith(textScale: selection.first)),
                ),
              ),
              SwitchListTile(
                key: const Key('settings-high-contrast'),
                secondary: const Icon(Icons.contrast),
                title: Text(loc.highContrastTitle),
                subtitle: Text(loc.highContrastSubtitle),
                value: settings.highContrast,
                onChanged: (v) =>
                    _update(settings.copyWith(highContrast: v)),
              ),
              ListTile(
                leading: const Icon(Icons.color_lens_outlined),
                title: Text(loc.accentColor),
                subtitle: Wrap(
                  spacing: SimpulTheme.m,
                  children: [
                    for (final accent in AppSettings.accents)
                      _accentDot(settings.accent, accent),
                  ],
                ),
              ),
              ListTile(
                key: const Key('settings-language'),
                leading: const Icon(Icons.language),
                title: Text(loc.language),
                trailing: DropdownButton<String>(
                  value: settings.language,
                  items: const [
                    DropdownMenuItem(
                      value: 'id',
                      child: Text('Bahasa Indonesia'),
                    ),
                    DropdownMenuItem(value: 'en', child: Text('English')),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      _update(settings.copyWith(language: value));
                    }
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: SimpulTheme.xxl),
        _scopeCaption(
          context,
          loc.settingsScopeCredentials,
        ),
        _sectionTitle(context, loc.sectionConnection),
        _panel(
          brightness,
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                if (widget.profileNames.isNotEmpty)
                  ListTile(
                    key: const Key('settings-profile'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.account_circle_outlined),
                    title: Text(loc.profileLabel),
                    subtitle: Text(
                      loc.profileRestartHint,
                      style: TextStyle(
                          color: SimpulTheme.mutedText(brightness)),
                    ),
                    trailing: DropdownButton<String>(
                      value: ['', ...widget.profileNames]
                              .contains(widget.settings.activeProfile)
                          ? widget.settings.activeProfile
                          : '',
                      items: [
                        DropdownMenuItem(
                          value: '',
                          child: Text(loc.profileDefault),
                        ),
                        for (final name in widget.profileNames)
                          DropdownMenuItem(value: name, child: Text(name)),
                      ],
                      onChanged: (value) => _update(
                        widget.settings.copyWith(
                            activeProfile: value ?? ''),
                      ),
                    ),
                  ),
                if (!kIsWeb)
                  ListTile(
                    key: const Key('settings-remember-token'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.vpn_key_outlined),
                    title: Text(loc.rememberTokenLabel),
                    subtitle: Text(
                      loc.rememberTokenHint,
                      style: TextStyle(
                          color: SimpulTheme.mutedText(brightness)),
                    ),
                    trailing: Switch(
                      value: widget.settings.rememberToken,
                      onChanged: (value) {
                        _update(
                          widget.settings.copyWith(rememberToken: value),
                        );
                        if (!value) {
                          // Opt-in dimatikan — hapus secret tersimpan
                          // (best-effort, tidak pernah mematikan UI).
                          unawaited(
                            deleteSavedToken(
                              home: DesktopDaemon.secretHome(
                                widget.settings.activeProfile,
                              ),
                            ),
                          );
                        }
                      },
                    ),
                  ),
                TextFormField(
                  controller: baseC,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'API base URL',
                    hintText: 'http://127.0.0.1:8787',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final uri = Uri.tryParse((value ?? '').trim());
                    if (uri == null ||
                        !uri.hasAuthority ||
                        uri.host.isEmpty ||
                        !const ['http', 'https'].contains(uri.scheme) ||
                        uri.userInfo.isNotEmpty ||
                        uri.hasQuery ||
                        uri.hasFragment ||
                        (uri.scheme == 'http' &&
                            !const {
                              '127.0.0.1',
                              'localhost',
                              '::1',
                              '[::1]',
                            }.contains(uri.host))) {
                      return loc.invalidUrl;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: SimpulTheme.l),
                TextFormField(
                  controller: tokC,
                  autocorrect: false,
                  enableSuggestions: false,
                  obscureText: !_tokenVisible,
                  decoration: InputDecoration(
                    labelText: loc.bearerTokenOptional,
                    border: const OutlineInputBorder(),
                    helperText: loc.bearerTokenHelper,
                    suffixIcon: IconButton(
                      tooltip: _tokenVisible ? loc.hide : loc.show,
                      onPressed: () =>
                          setState(() => _tokenVisible = !_tokenVisible),
                      icon: Icon(
                        _tokenVisible
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
                    ),
                  ),
                  validator: null,
                ),
                const SizedBox(height: SimpulTheme.l),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _connecting
                        ? null
                        : () async {
                      if (!_formKey.currentState!.validate()) return;
                      setState(() {
                        _connecting = true;
                        _connectionFailed = false;
                        _connectionFeedback = loc.connecting;
                      });
                      try {
                        await widget.onConnect(
                          base: baseC.text.trim().replaceFirst(
                            RegExp(r'/+$'),
                            '',
                          ),
                          tok: tokC.text.trim(),
                        );
                        // M4 (docs/30): opt-in simpan token terenkripsi di
                        // home profil. Gagal (mis. TIKO_SECRET_PASSPHRASE
                        // kosong) tidak menggagalkan koneksi — feedback
                        // fail-closed.
                        var savedNote = '';
                        if (!kIsWeb &&
                            widget.settings.rememberToken &&
                            tokC.text.trim().isNotEmpty) {
                          final ok = await saveTokenSecret(
                            home: DesktopDaemon.secretHome(
                              widget.settings.activeProfile,
                            ),
                            token: tokC.text.trim(),
                            passphrase: DesktopDaemon.secretPassphrase(),
                          );
                          if (!ok) savedNote = ' ${loc.rememberTokenSaveFailed}';
                        }
                        if (mounted) {
                          setState(() {
                            _connectionFeedback = savedNote.isEmpty
                                ? loc.configUpdated
                                : '${loc.configUpdated}$savedNote';
                          });
                        }
                      } catch (error) {
                        if (mounted) {
                          setState(() {
                            _connectionFailed = true;
                            _connectionFeedback = loc.connectFailed('$error');
                          });
                        }
                      } finally {
                        if (mounted) setState(() => _connecting = false);
                      }
                    },
                    child: _connecting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(loc.saveAndConnect),
                  ),
                ),
                if (_connectionFeedback != null) ...[
                  const SizedBox(height: SimpulTheme.m),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        _connectionFailed
                            ? Icons.error_outline
                            : Icons.info_outline,
                        size: 18,
                        color: _connectionFailed
                            ? context.simpulDanger
                            : context.simpulMuted,
                      ),
                      const SizedBox(width: SimpulTheme.m),
                      Expanded(
                        child: Text(
                          _connectionFeedback!,
                          style: TextStyle(
                            color: _connectionFailed
                                ? context.simpulDanger
                                : context.simpulMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: SimpulTheme.xxl),
        _scopeCaption(context, loc.settingsScopeDeviceShort),
        _sectionTitle(context, loc.sectionBehavior),
        _panel(
          brightness,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.dns_outlined),
                title: Text(loc.ollamaHost),
                subtitle: Text(
                  settings.ollamaHost,
                  style: TextStyle(color: SimpulTheme.mutedText(brightness)),
                ),
                trailing: const Icon(Icons.edit_outlined, size: 18),
                onTap: () => _editText(
                  title: loc.ollamaHost,
                  initial: settings.ollamaHost,
                  onSubmit: (value) =>
                      _update(settings.copyWith(ollamaHost: value)),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(loc.vaultPath),
                subtitle: Text(
                  settings.vaultPath.isEmpty
                      ? loc.notSet
                      : settings.vaultPath,
                  style: TextStyle(color: SimpulTheme.mutedText(brightness)),
                ),
                trailing: const Icon(Icons.edit_outlined, size: 18),
                onTap: () => _editText(
                  title: loc.vaultPath,
                  initial: settings.vaultPath,
                  onSubmit: (value) =>
                      _update(settings.copyWith(vaultPath: value)),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.lock_clock_outlined),
                title: Text(loc.autoLockLabel),
                trailing: SizedBox(
                  width: 96,
                  child: TextFormField(
                    initialValue: '${settings.autoLockMinutes}',
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    onFieldSubmitted: (value) {
                      final minutes = int.tryParse(value.trim()) ?? 0;
                      _update(
                        settings.copyWith(
                          autoLockMinutes: minutes.clamp(0, 240),
                        ),
                      );
                    },
                  ),
                ),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.battery_saver_outlined),
                title: Text(loc.powerSaverTitle),
                subtitle: Text(
                  loc.powerSaverSubtitle,
                  style: TextStyle(color: SimpulTheme.mutedText(brightness)),
                ),
                value: settings.powerSaver,
                onChanged: (value) =>
                    _update(settings.copyWith(powerSaver: value)),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.view_column_outlined),
                title: Text(loc.multiPaneTitle),
                subtitle: Text(
                  loc.multiPaneSubtitle,
                  style: TextStyle(color: SimpulTheme.mutedText(brightness)),
                ),
                value: settings.multiPane,
                onChanged: (value) =>
                    _update(settings.copyWith(multiPane: value)),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.tune),
                title: Text(loc.advancedModeTitle),
                subtitle: Text(
        loc.advancedModeSubtitle,
                  style: TextStyle(color: SimpulTheme.mutedText(brightness)),
                ),
                value: settings.advancedMode,
                onChanged: (value) =>
                    _update(settings.copyWith(advancedMode: value)),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.record_voice_over_outlined),
                title: Text(loc.voiceReplyTitle),
                subtitle: Text(
                  loc.voiceReplySubtitle,
                  style: TextStyle(color: SimpulTheme.mutedText(brightness)),
                ),
                value: settings.voiceReply,
                onChanged: (value) =>
                    _update(settings.copyWith(voiceReply: value)),
              ),
            ],
          ),
        ),
        if (widget.voiceCard != null) ...[
          const SizedBox(height: SimpulTheme.xxl),
          _sectionTitle(context, loc.voiceProviderCatalogTitle),
          widget.voiceCard!,
        ],
        if (widget.daemonCard != null) ...[
          const SizedBox(height: SimpulTheme.xxl),
          _scopeCaption(
            context,
            loc.daemonScopeCaption,
          ),
          _sectionTitle(context, loc.sectionDaemon),
          widget.daemonCard!,
        ],
        if (widget.backupCard != null) ...[
          const SizedBox(height: SimpulTheme.xxl),
          _sectionTitle(context, loc.backupTitle),
          widget.backupCard!,
        ],
        if (widget.daemonStatus != null) ...[
          const SizedBox(height: SimpulTheme.xxl),
          _scopeCaption(context, loc.daemonScopeCaptionShort),
          _sectionTitle(context, loc.daemonStatusSection),
          _panel(
            brightness,
            child: Column(
              children: [
                for (final row in _daemonStatusRows(widget.daemonStatus!, loc))
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.info_outline, size: 18),
                    title: Text(row.key),
                    subtitle: Text(
                      row.value,
                      style: TextStyle(
                        color: SimpulTheme.mutedText(brightness),
                      ),
                    ),
                  ),
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.lock_outline, size: 18),
                  title: Text(loc.daemonConfigTitle),
                  subtitle: Text(
                    loc.daemonConfigSubtitle,
                    style: TextStyle(color: SimpulTheme.mutedText(brightness)),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (widget.onOpenHooks != null) ...[
          const SizedBox(height: SimpulTheme.xxl),
          _scopeCaption(context, loc.hooksScopeCaption),
          _sectionTitle(context, loc.sectionHooks),
          _panel(
            brightness,
            child: ListTile(
              key: const Key('settings-open-hooks'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.webhook_outlined, size: 18),
              title: Text(loc.manageHooks),
              subtitle: Text(
                loc.manageHooksSubtitle,
                style: TextStyle(color: SimpulTheme.mutedText(brightness)),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: widget.onOpenHooks,
            ),
          ),
        ],
        if (widget.onOpenAgentConfig != null) ...[
          const SizedBox(height: SimpulTheme.xxl),
          _sectionTitle(context, loc.sectionAgentConfig),
          _panel(
            brightness,
            child: ListTile(
              key: const Key('settings-open-agent-config'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.tune_outlined, size: 18),
              title: Text(loc.manageAgentConfig),
              subtitle: Text(
                loc.manageAgentConfigSubtitle,
                style: TextStyle(color: SimpulTheme.mutedText(brightness)),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: widget.onOpenAgentConfig,
            ),
          ),
        ],
        const SizedBox(height: SimpulTheme.xl),
        Text(
          loc.footerNote,
          style: TextStyle(
            color: SimpulTheme.mutedText(brightness),
            height: 1.5,
          ),
        ),
        ],
        ),
          ),
        ),
        ),
      ],
    );
  }

  Widget _accentDot(Color current, Color accent) {
    final selected = current.toARGB32() == accent.toARGB32();
    final loc = AppLocalizations.of(context)!;
    final hex = accent.toARGB32().toRadixString(16).padLeft(8, '0').substring(2);
    return Tooltip(
      excludeFromSemantics: true,
      message: selected
          ? loc.accentSelected(hex)
          : loc.accentPick(hex),
      child: Semantics(
        selected: selected,
        label: loc.accentSelected(hex),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => _update(widget.settings.copyWith(accent: accent)),
          child: SizedBox.square(
            dimension: 44,
            child: Center(
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected
                        ? Theme.of(context).colorScheme.onSurface
                        : Colors.transparent,
                    width: 3,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _editText({
    required String title,
    required String initial,
    required void Function(String) onSubmit,
  }) async {
    final loc = AppLocalizations.of(context)!;
    final controller = TextEditingController(text: initial);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: Text(loc.save),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null) return;
    final trimmed = value.trim();
    if (trimmed == initial) return;
    onSubmit(trimmed);
  }

  Widget _panel(Brightness brightness, {required Widget child}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(SimpulTheme.l),
    decoration: SimpulTheme.panelBox(brightness),
    child: Material(type: MaterialType.transparency, child: child),
  );

  Widget _sectionTitle(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.only(bottom: SimpulTheme.m),
    child: Text(
      title,
      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
    ),
  );

  /// Caption scope (GUI-P1-08): memisahkan preferensi perangkat,
  /// kredensial, dan status daemon.
  Widget _scopeCaption(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: SimpulTheme.s),
    child: Row(
      children: [
        const Icon(Icons.rule_outlined, size: 14),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: SimpulTheme.mutedText(Theme.of(context).brightness),
              fontSize: 11,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Rows read-only untuk section "Daemon — status runtime" (GUI-P1-08),
/// diambil dari payload `GET /v1/status` yang sudah tersedia.
List<MapEntry<String, String>> _daemonStatusRows(
  Map<String, dynamic> status,
  AppLocalizations loc,
) {
  String value(Object? key) => '${status[key] ?? '-'}';
  final rows = [
    MapEntry(loc.daemonVersion, value('version')),
    MapEntry(loc.daemonDefaultProvider, value('provider')),
    MapEntry(loc.daemonMemoryBackend, value('memory')),
    MapEntry(loc.safeMode, '${status['safe_mode'] == true}'),
    MapEntry(loc.sandbox, value('sandbox')),
    MapEntry(loc.resourceProfile, value('resource_profile')),
  ];
  // Fase 56 (Fase E) — monitor twin adversarial & sinyal deliberasi;
  // hanya muncul bila daemon sudah mengirim `agent_monitor` (kompatibel
  // dengan daemon lama yang payload-nya belum memuat key ini).
  final monitor = status['agent_monitor'];
  if (monitor is Map) {
    final twin = monitor['adversarial_twin'];
    if (twin is Map) {
      rows.add(MapEntry(
        loc.daemonTwinStatus,
        '${twin['enabled'] == true} '
            '(${twin['calls_today'] ?? 0}/${twin['max_calls_per_day'] ?? '-'})',
      ));
    }
    final deliberation = monitor['deliberation'];
    if (deliberation is Map) {
      rows.add(MapEntry(
        loc.daemonDeliberation,
        '${deliberation['enabled'] == true}',
      ));
    }
  }
  return rows;
}
