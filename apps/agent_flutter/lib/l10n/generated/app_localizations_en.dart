// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get daemonUnreachable => 'Daemon unreachable';

  @override
  String get daemonUnreachableHint =>
      'Check the agentd daemon or the connection settings, then try again.';

  @override
  String get checkConnection => 'Check connection';

  @override
  String get startConversation => 'Start a conversation with Tiko';

  @override
  String get riskyToolApproval => 'Risky tools will ask for your approval';

  @override
  String get tryStartHere => 'Try starting here';

  @override
  String get starterSummarizeWorkspace => 'Summarize my workspace';

  @override
  String get starterUnderstandProject => 'Help me understand this project';

  @override
  String get starterAgentStatus => 'Show agent status';

  @override
  String get starterSecurityAudit => 'Audit my config security';

  @override
  String get starterRecentChanges => 'Summarize recent repo changes';

  @override
  String get starterDailyTasks => 'Create daily tasks for my project';

  @override
  String get newChatTooltip => 'New chat';

  @override
  String get exportConversationTooltip => 'Export conversation';

  @override
  String get openFilesPanel => 'Open workspace file panel';

  @override
  String get closeFilesPanel => 'Close workspace file panel';

  @override
  String get openInspector => 'Open inspector';

  @override
  String get closeInspector => 'Close inspector';

  @override
  String get modelPickerTooltip => 'Pick the AI model for this session';

  @override
  String get jumpToLastMessage => 'Jump to last message';

  @override
  String get attachTooltip => 'Attach files (max 4, 2 MiB; text and images)';

  @override
  String get dictationStop => 'Stop dictation';

  @override
  String get dictationStart => 'Voice dictation';

  @override
  String get listeningHint => 'Listening… (speak now)';

  @override
  String get messageHint => 'Message Tiko…';

  @override
  String get sendMessage => 'Send message';

  @override
  String get sendingRequest => 'Sending request…';

  @override
  String get processingRequest => 'Processing request…';

  @override
  String get writingAnswer => 'Writing answer…';

  @override
  String runningToolsParallel(int count) {
    return 'Running $count tools in parallel…';
  }

  @override
  String runningTool(String tool) {
    return 'Running $tool…';
  }

  @override
  String get waitingApproval => 'Waiting for approval…';

  @override
  String get stopping => 'Stopping…';

  @override
  String get waitingAgentStop => 'Waiting for agent to stop';

  @override
  String get stopAgent => 'Stop the agent';

  @override
  String agentStatus(String label) {
    return 'Agent status: $label';
  }

  @override
  String approvalWaiting(String prompt) {
    return 'Waiting for approval: $prompt';
  }

  @override
  String confirmPrompt(String prompt) {
    return 'Confirm: $prompt';
  }

  @override
  String get allow => 'Allow';

  @override
  String get deny => 'Deny';

  @override
  String get stoppedByUser => 'Stopped by user';

  @override
  String get listen => 'Listen';

  @override
  String get stopAudio => 'Stop audio';

  @override
  String get editResend => 'Edit & resend';

  @override
  String get retry => 'Retry';

  @override
  String get regenerateAnswer => 'Regenerate answer';

  @override
  String get copyMessage => 'Copy message';

  @override
  String get feedbackGood => 'Feedback: good';

  @override
  String get feedbackBad => 'Feedback: poor';

  @override
  String get feedbackSentGood => 'Feedback sent: good';

  @override
  String get feedbackSentBad => 'Feedback sent: poor';

  @override
  String get variantPrev => 'Previous answer';

  @override
  String get variantNext => 'Next answer';

  @override
  String tokenCount(int count) {
    return '$count tokens';
  }

  @override
  String get exportTitleMd => 'Export conversation (md)';

  @override
  String get copyToClipboard => 'Copy to clipboard';

  @override
  String get close => 'Close';

  @override
  String exportFailed(String error) {
    return 'Failed to export session: $error';
  }

  @override
  String get copiedMessage => 'Message copied';

  @override
  String get editPromptTitle => 'Edit prompt';

  @override
  String get rewritePromptHint => 'Rewrite prompt…';

  @override
  String get cancel => 'Cancel';

  @override
  String get resend => 'Resend';

  @override
  String get language => 'Language';

  @override
  String insertFormat(String format) {
    return 'Insert $format';
  }

  @override
  String get settingsScopeDevice =>
      'Device — stored locally on this device (shared_preferences)';

  @override
  String get sectionAppearance => 'Appearance';

  @override
  String get themeModeLabel => 'Theme mode';

  @override
  String get themeSystem => 'System';

  @override
  String get themeDark => 'Dark';

  @override
  String get themeLight => 'Light';

  @override
  String get accentColor => 'Accent color';

  @override
  String get settingsScopeCredentials =>
      'Credentials — session memory only, never persisted';

  @override
  String get sectionConnection => 'Connection';

  @override
  String get invalidUrl => 'Enter a valid HTTP(S) URL.';

  @override
  String get bearerTokenOptional => 'Bearer token (optional)';

  @override
  String get bearerTokenHelper =>
      'Not needed when this UI is served directly by the daemon (same-origin) — the connection uses the automatic cookie session. Session memory only; never written to device storage.';

  @override
  String get hide => 'Hide';

  @override
  String get show => 'Show';

  @override
  String get connecting => 'Connecting to daemon…';

  @override
  String get configUpdated => 'Configuration updated. Checking status…';

  @override
  String connectFailed(String error) {
    return 'Failed to connect: $error';
  }

  @override
  String get saveAndConnect => 'Save & connect';

  @override
  String get settingsScopeDeviceShort => 'Device — stored locally';

  @override
  String get sectionBehavior => 'Behavior';

  @override
  String get ollamaHost => 'Ollama host';

  @override
  String get vaultPath => 'Vault path';

  @override
  String get notSet => '(not set)';

  @override
  String get autoLockLabel => 'Auto-lock (minutes, 0 = off)';

  @override
  String get powerSaverTitle => 'Power saver mode (AI-U04)';

  @override
  String get powerSaverSubtitle =>
      'AI (embedding/LLM) runs only while the device is plugged in.';

  @override
  String get multiPaneTitle => 'Multi-pane workspace (GUI-P2-03)';

  @override
  String get multiPaneSubtitle =>
      'Wide screens: sessions pane + chat + inspector side by side.';

  @override
  String get advancedModeTitle => 'Advanced mode (GUI-P2-01)';

  @override
  String get advancedModeSubtitle =>
      'Simple: Chat, Workspace, Activity, Approvals, Chat history, Tasks, Memory, and Settings. Advanced: all modules.';

  @override
  String get voiceReplyTitle => 'Voice reply (Voice UI)';

  @override
  String get voiceReplySubtitle =>
      'Read Tiko replies with device TTS; dictation available via the mic button.';

  @override
  String get daemonScopeCaption =>
      'Daemon — runtime status, read-only (immutable config: change config + restart)';

  @override
  String get sectionDaemon => 'Daemon';

  @override
  String get daemonScopeCaptionShort => 'Daemon — runtime status, read-only';

  @override
  String get daemonStatusSection => 'Daemon — runtime status';

  @override
  String get daemonConfigTitle => 'Daemon configuration';

  @override
  String get daemonConfigSubtitle =>
      'Config is immutable while the daemon is running — edit the config file then restart; per-session provider overrides live in the Providers page.';

  @override
  String get hooksScopeCaption =>
      'Webhook/script event hooks — read/write via API';

  @override
  String get manageHooks => 'Manage hooks';

  @override
  String get manageHooksSubtitle =>
      'View active hooks, webhooks/scripts, success/failure stats, and test fires.';

  @override
  String get footerNote =>
      'GUI-P1-08: three separate scopes — device preferences (stored locally), credentials (session memory only), and daemon status (read-only from the API). The bearer token is never written to shared_preferences or localStorage.';

  @override
  String accentSelected(String hex) {
    return 'Accent color #$hex selected';
  }

  @override
  String accentPick(String hex) {
    return 'Pick accent color #$hex';
  }

  @override
  String get save => 'Save';

  @override
  String get daemonVersion => 'Version';

  @override
  String get daemonDefaultProvider => 'Default provider';

  @override
  String get daemonMemoryBackend => 'Memory backend';

  @override
  String get safeMode => 'Safe mode';

  @override
  String get sandbox => 'Sandbox';

  @override
  String get resourceProfile => 'Resource profile';

  @override
  String get sectionHooks => 'Hooks';

  @override
  String get back => 'Back';

  @override
  String get statusOnline => 'Online';

  @override
  String get statusOffline => 'Offline';

  @override
  String get connectionStatus => 'Connection status';

  @override
  String selectedCount(int count) {
    return '$count selected';
  }

  @override
  String get historyTitle => 'History';

  @override
  String visibleConversations(int count) {
    return '$count conversations visible';
  }

  @override
  String savedConversations(int count) {
    return '$count conversations saved';
  }

  @override
  String get deselectTooltip => 'Cancel selection';

  @override
  String get selectConversationsTooltip => 'Select conversations';

  @override
  String get deleteSelectedTooltip => 'Delete selected';

  @override
  String get newChatButton => 'New chat';

  @override
  String get refreshHistoryTooltip => 'Reload history';

  @override
  String get searchHistoryHint => 'Search conversations…';

  @override
  String get clearSearchTooltip => 'Clear search';

  @override
  String searchResults(int count, String query) {
    return '$count results for “$query”';
  }

  @override
  String get pinnedGroup => 'Pinned';

  @override
  String get allFilter => 'All';

  @override
  String get archivedFilter => 'Archive';

  @override
  String get allChannelsFilter => 'All channels';

  @override
  String get allProviderModelFilter => 'All providers/models';

  @override
  String get resetFilters => 'Reset filters';

  @override
  String deleteSelectedTitle(int count) {
    return 'Delete $count conversations?';
  }

  @override
  String get deleteSelectedBody =>
      'Selected conversations will be permanently removed from history.';

  @override
  String get delete => 'Delete';

  @override
  String get renameConversationTitle => 'Rename conversation';

  @override
  String get renameHint => 'Example: Product research';

  @override
  String get deleteConversationTitle => 'Delete conversation?';

  @override
  String deleteConversationBody(String title) {
    return '\"$title\" will be removed from history.';
  }

  @override
  String get untitledConversation => 'Untitled conversation';

  @override
  String get localChannel => 'local';

  @override
  String get activeStatus => 'Active';

  @override
  String get failedStatus => 'failed';

  @override
  String turnCount(int count) {
    return '$count turns';
  }

  @override
  String activeSessionSemantic(String title) {
    return '$title, active session';
  }

  @override
  String get conversationOptions => 'Conversation options';

  @override
  String get renameAction => 'Rename';

  @override
  String get unpinAction => 'Unpin';

  @override
  String get pinAction => 'Pin';

  @override
  String get unarchiveAction => 'Unarchive';

  @override
  String get archiveAction => 'Archive';

  @override
  String get duplicateForkAction => 'Duplicate fork';

  @override
  String get exportMdAction => 'Export Markdown';

  @override
  String get exportJsonAction => 'Export JSON';

  @override
  String get exportTxtAction => 'Export text';

  @override
  String get emptyHistory => 'No conversations yet';

  @override
  String get noResults => 'No results';

  @override
  String get emptyHistoryDetail => 'Start a new chat to see it here.';

  @override
  String get noResultsDetail => 'Try different keywords.';

  @override
  String get unknownTime => 'Unknown time';

  @override
  String get justNow => 'Just now';

  @override
  String minutesAgo(int count) {
    return '$count m ago';
  }

  @override
  String hoursAgo(int count) {
    return '$count h ago';
  }

  @override
  String daysAgo(int count) {
    return '$count days ago';
  }

  @override
  String get noDateGroup => 'No date';

  @override
  String get todayGroup => 'Today';

  @override
  String get yesterdayGroup => 'Yesterday';

  @override
  String get thisWeekGroup => 'This week';

  @override
  String get olderGroup => 'Older';
}
