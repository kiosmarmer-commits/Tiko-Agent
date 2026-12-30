library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:shared_preferences/shared_preferences.dart';

import 'agent_api_client.dart';
import 'asset_upload.dart';
import 'app/app_routes.dart';
import 'app/route_labels.dart';
import 'connection/api_base_validator.dart';
import 'daemon/desktop_daemon.dart';
import 'daemon/token_secret.dart';
import 'data/admin_event_feed.dart';
import 'data/agent_repository.dart';
import 'data/artifact_saver.dart';
import 'data/models.dart';
import 'shell/desktop_shell.dart';
import 'shell/mobile_shell.dart';
import 'ui/chat_controller.dart';
import 'ui/command_palette.dart';
import 'ui/api_error_present.dart';
import 'ui/draft_store.dart';
import 'ui/global_shortcuts.dart';
import 'ui/logs_view.dart';
import 'l10n/generated/app_localizations.dart';
import 'ui/link_launcher.dart';
import 'l10n/loc.dart';
import 'ui/result_snack.dart';
import 'ui/route_fade.dart';
import 'ui/shortcut_cheatsheet.dart';
import 'ui/bot_manager_view.dart';
import 'ui/provider_manager_view.dart';
import 'ui/plugin_manager_view.dart';
import 'ui/channels_view.dart';
import 'ui/backup_card.dart';
import 'ui/agent_config_view.dart';
import 'ui/hooks_view.dart';
import 'ui/tool_hooks_view.dart';
import 'ui/integrations_view.dart';
import 'ui/automation_view.dart';
import 'ui/artifact_view.dart';
import 'ui/a2ui_page_surface_section.dart';
import 'ui/audit_page.dart';
import 'ui/governance_view.dart';
import 'ui/device_auth_view.dart';
import 'ui/memory_explorer_page.dart';
import 'ui/multi_pane_view.dart';
import 'ui/mission_board_view.dart';
import 'ui/mission_control_view.dart';
import 'ui/research_view.dart';
import 'ui/teams_view.dart';
import 'ui/swarm_board_view.dart';
import 'ui/mcp_marketplace_view.dart';
import 'ui/runs_page.dart';
import 'ui/surfaces_view.dart';
import 'ui/security_view.dart';
import 'ui/skills_view.dart';
import 'ui/lessons_view.dart';
import 'ui/listing_draft_view.dart';
import 'ui/training_view.dart';
import 'ui/onboarding_wizard.dart';
import 'ui/settings_store.dart';
import 'ui/settings_view.dart';
import 'ui/smart_home_view.dart';
import 'ui/uiux_studio.dart';
import 'ui/pages/chat_page.dart';
import 'ui/pages/provider_model_picker.dart';
import 'ui/pages/shell_pages.dart';

import 'ui/theme.dart';
import 'ui/tasks_view.dart';
import 'ui/dashboard_page.dart';
import 'ui/events_view.dart';
import 'ui/voice_service.dart';
import 'ui/voice_settings_card.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

part 'app_state.dart';

AppLocalizations _locOf(BuildContext context) => locOf(context);

ChatLabels _chatLabels(AppLocalizations loc) => ChatLabels(
  typing: loc.chatTyping,
  composing: loc.chatComposing,
  turnStopped: loc.chatTurnStopped,
  turnDone: loc.chatTurnDone,
  daemonNotStopped: loc.chatDaemonNotStopped,
  failedPrefix: loc.failedPrefix2,
  failedConnection: loc.chatFailedConnection,
  decideSendFailed: (error) => loc.chatDecideSendFailed('$error'),
  uiActionSendFailed: (error) => loc.chatUiActionSendFailed('$error'),
  transcriptLoadFailed: (error) => loc.chatTranscriptLoadFailed('$error'),
  approvalState: (id, state) => loc.chatApprovalState(id, state),
  approvalExpired: (id) => loc.chatApprovalExpired(id),
  statusOnline: loc.chatStatusOnline,
  statusOffline: loc.chatStatusOffline,
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  var token = const String.fromEnvironment('API_TOKEN', defaultValue: '');
  final configuredBase = const String.fromEnvironment('API_BASE');
  var base = configuredBase;
  if (base.isEmpty) {
    // Jalur A fase 1: saat dilayani agentd (same-origin), pakai origin
    // halaman; di luar web, fallback ke daemon loopback default.
    base = kIsWeb ? Uri.base.origin : 'http://127.0.0.1:8787';
  }
  if (configuredBase.isNotEmpty && !validateApiBase(configuredBase).isValid) {
    throw ArgumentError(
      'API_BASE tidak valid atau menggunakan HTTP non-loopback',
    );
  }
  // Self-contained desktop bootstrap (Hermes-parity): spawn/reuse the bundled
  // agentd daemon so the app works without a manually started daemon. Falls
  // back to the dart-define connection settings when bootstrap does not apply
  // (web/Android) or fails.
  final settings = await AppSettings.load();
  // M3 (docs/30): profil aktif menentukan home daemon yang di-bootstrap
  // (config/data/secret terisolasi per profil). Null = home default.
  final profileHomePath = kIsWeb
      ? null
      : DesktopDaemon.profileHome(settings.activeProfile);
  try {
    final conn = await DesktopDaemon.ensure(
      homeOverride: profileHomePath,
      binaryOverride: const String.fromEnvironment(
        'AGENTD_BIN',
        defaultValue: '',
      ),
    );
    if (conn != null) {
      base = conn.baseUrl;
      token = conn.token;
    }
  } catch (_) {
    // Bootstrap is best-effort; the manual connection settings still work.
  }
  // M3 (docs/30): daftar profil untuk dropdown Settings — best-effort,
  // kosong di web/Android atau tanpa registry.
  final profileNames = kIsWeb ? const <String>[] : DesktopDaemon.listProfiles();
  // M4 (docs/30): opt-in — token tersimpan terenkripsi hanya dipakai bila
  // tidak ada token dari daemon/dart-define; gagal baca = tanpa token
  // (fail-closed, minta input ulang).
  if (!kIsWeb && token.isEmpty && settings.rememberToken) {
    final saved = await readSavedToken(
      home: DesktopDaemon.secretHome(settings.activeProfile),
      passphrase: DesktopDaemon.secretPassphrase(),
    );
    if (saved != null && saved.isNotEmpty) token = saved;
  }
  runApp(
    AgentApp(
      initialBaseUrl: base,
      initialToken: token,
      initialSettings: settings,
      initialProfileNames: profileNames,
    ),
  );
}

class AgentApp extends StatefulWidget {
  const AgentApp({
    super.key,
    required this.initialBaseUrl,
    required this.initialToken,
    required this.initialSettings,
    this.initialProfileNames = const [],
  });

  final String initialBaseUrl;
  final String initialToken;
  final AppSettings initialSettings;

  /// M3 (docs/30): daftar profil dari registry untuk dropdown Settings
  /// (kosong di web/Android atau tanpa registry).
  final List<String> initialProfileNames;

  @override
  State<AgentApp> createState() => _AgentAppState();
}
