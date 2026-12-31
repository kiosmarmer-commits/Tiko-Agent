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
  String artifactAskAgentPrompt(String path) {
    return 'Review artifact \"$path\": analyze its contents, find issues, then provide a summary and recommended fixes.';
  }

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
  String approvalRiskLabel(String risk) {
    return 'Risk: $risk';
  }

  @override
  String get approvalToolUnknown => 'unknown tool';

  @override
  String get undoTurnTooltip => 'Undo this turn\'s file changes (/undo)';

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
    return 'Failed to export: $error';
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
  String get textSizeLabel => 'Text size';

  @override
  String get textScaleSmall => 'Small';

  @override
  String get textScaleNormal => 'Normal';

  @override
  String get textScaleLarge => 'Large';

  @override
  String get textScaleXl => 'Extra large';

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
  String get profileLabel => 'Profile';

  @override
  String get profileDefault => 'Default';

  @override
  String get profileRestartHint => 'Applies after the app restarts.';

  @override
  String get rememberTokenLabel => 'Remember token (encrypted)';

  @override
  String get rememberTokenHint =>
      'Requires TIKO_SECRET_PASSPHRASE; stored encrypted in the profile home.';

  @override
  String get rememberTokenSaveFailed =>
      'token not saved — set TIKO_SECRET_PASSPHRASE';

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
  String get navRouteAgentConfig => 'Agent algorithm';

  @override
  String get sectionAgentConfig => 'Algorithm';

  @override
  String get manageAgentConfig => 'Manage agent algorithm';

  @override
  String get manageAgentConfigSubtitle =>
      'Algorithm flags (S1–S12), deep solve, twin and other sections via API — no manual YAML editing. Applies after daemon restart.';

  @override
  String get agentConfigTitle => 'Agent algorithm';

  @override
  String get agentConfigSubtitle =>
      'Secret-free whitelist config snapshot + validated patch — applies after daemon restart.';

  @override
  String get agentConfigRefreshTooltip => 'Reload config snapshot';

  @override
  String get agentConfigEmpty =>
      'Daemon exposes no algorithm config keys (older server or no config file).';

  @override
  String agentConfigDirtyCount(int count) {
    return '$count unsaved changes';
  }

  @override
  String agentConfigSaved(int revision) {
    return 'Saved (revision $revision) — applies after daemon restart.';
  }

  @override
  String agentConfigSavedLive(int revision) {
    return 'Saved (revision $revision) — live, no restart needed.';
  }

  @override
  String agentConfigSaveError(String error) {
    return 'Failed to save: $error';
  }

  @override
  String get daemonVersion => 'Version';

  @override
  String get daemonDefaultProvider => 'Default provider';

  @override
  String get daemonMemoryBackend => 'Memory backend';

  @override
  String get daemonTwinStatus => 'Adversarial twin';

  @override
  String get daemonDeliberation => 'Deliberation';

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
  String get searchMessagesHint => 'Search message content (Enter)';

  @override
  String searchMessagesFailed(String error) {
    return 'Message search failed: $error';
  }

  @override
  String get searchMessagesNone => 'No message content matches.';

  @override
  String searchMessagesSection(int count) {
    return 'Message content ($count)';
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

  @override
  String get loadingLabel => 'Loading…';

  @override
  String get retryLabel => 'Retry';

  @override
  String get errorPrefix => 'Error';

  @override
  String get reloadSessionsTooltip => 'Reload sessions';

  @override
  String get noSessionsYet => 'No sessions yet.';

  @override
  String get reloadRunsTooltip => 'Reload runs';

  @override
  String get runsTab => 'Runs';

  @override
  String get filesTab => 'Files';

  @override
  String get inspectorTitle => 'Inspector';

  @override
  String get noSnapshotYet => 'No snapshot yet — press reload.';

  @override
  String get noRunsRecorded =>
      'No runs recorded yet. Run your first prompt from the Chat page — run history will appear here.';

  @override
  String get noArtifactsLoaded => 'No artifact files loaded.';

  @override
  String get listTruncatedHint => 'List truncated — open the Artifacts page.';

  @override
  String get badgeRunning => 'RUNNING';

  @override
  String get badgeError => 'ERROR';

  @override
  String get badgeFailed => 'FAILED';

  @override
  String get badgeDone => 'DONE';

  @override
  String get noInput => '(no input)';

  @override
  String stepsCount(int count) {
    return '$count steps';
  }

  @override
  String actionSent(String action, String preview) {
    return 'Action \"$action\" sent$preview';
  }

  @override
  String surfaceActionFailed(String error) {
    return 'Failed to send surface action: $error';
  }

  @override
  String fileDownloaded(String name) {
    return 'File downloaded: $name';
  }

  @override
  String downloadFileFailed(String error) {
    return 'Failed to download file: $error';
  }

  @override
  String get artifactPublishedTitle => 'Artifact published';

  @override
  String get artifactPublishedBody =>
      'A read-only copy is saved in the daemon workspace:';

  @override
  String get copyShareMessage => 'Copy share message';

  @override
  String publishFailed(String error) {
    return 'Failed to publish: $error';
  }

  @override
  String get artifactPublishAsset => 'Publish as a public asset';

  @override
  String artifactAssetPublished(String url) {
    return 'Public asset available: $url';
  }

  @override
  String artifactAssetMimeUnsupported(String name) {
    return 'File type is not supported for public assets: $name';
  }

  @override
  String artifactAssetPublishConfirm(String name) {
    return 'The file will be uploaded as a public asset and its URL can be accessed without authentication: $name';
  }

  @override
  String get layerEntryDeleteFailed =>
      'Layer entry not found or failed to delete.';

  @override
  String modelAvailableTitle(String provider) {
    return 'Available models — $provider';
  }

  @override
  String providerNotFound(String provider) {
    return 'Provider \"$provider\" not found.';
  }

  @override
  String providerSwitchFailed(String error) {
    return 'Failed to switch provider: $error';
  }

  @override
  String openPageHint(String page) {
    return 'Open the $page page';
  }

  @override
  String get reloadAdminData => 'Reload admin data';

  @override
  String get reloadAdminHint => 'All dashboard GETs are re-issued';

  @override
  String approvalStale(String id) {
    return 'Approval $id is no longer pending or has expired.';
  }

  @override
  String approvalDecisionFailed(String error) {
    return 'Failed to send approval decision: $error';
  }

  @override
  String get sessionRenameNotFound => 'Session not found or failed to rename.';

  @override
  String sessionRenameFailed(String error) {
    return 'Failed to rename session: $error';
  }

  @override
  String get sessionDeleteNotFound => 'Session not found or failed to delete.';

  @override
  String sessionDeleteFailed(String error) {
    return 'Failed to delete session: $error';
  }

  @override
  String sessionPinFailed(String error) {
    return 'Failed to update session pin: $error';
  }

  @override
  String sessionArchiveFailed(String error) {
    return 'Failed to update session archive: $error';
  }

  @override
  String sessionDuplicateFailed(String error) {
    return 'Failed to duplicate session: $error';
  }

  @override
  String exportConversationTitle(String format) {
    return 'Export conversation ($format)';
  }

  @override
  String get emptyContent => '(empty)';

  @override
  String sessionExportFailed(String error) {
    return 'Failed to export session: $error';
  }

  @override
  String bulkDeletePartial(int deleted, int total) {
    return 'Some sessions failed to delete ($deleted/$total).';
  }

  @override
  String bulkDeleteFailed(String error) {
    return 'Failed to delete selected sessions: $error';
  }

  @override
  String get memoryDeleteNotFound => 'Memory not found or failed to delete.';

  @override
  String memoryDeleteFailed(String error) {
    return 'Failed to delete memory: $error';
  }

  @override
  String ttsUnavailable(String error) {
    return 'TTS unavailable: $error';
  }

  @override
  String voiceUnavailable(String error) {
    return 'Voice unavailable: $error';
  }

  @override
  String sendMessageFailed(String error) {
    return 'Failed to send message: $error';
  }

  @override
  String get pickModelTooltip => 'Choose the AI model for this session';

  @override
  String contextRefTooltip(String kind, String target) {
    return 'Context reference $kind: $target';
  }

  @override
  String get reloadTooltip => 'Reload';

  @override
  String get noHealthData => 'no health data yet';

  @override
  String get healthy => 'healthy';

  @override
  String get circuitOpen => 'circuit open';

  @override
  String failuresCount(int count) {
    return '$count failures';
  }

  @override
  String get mcpActive => 'active';

  @override
  String get mcpInactive => 'inactive';

  @override
  String get noMcpServers => 'No MCP servers configured.';

  @override
  String get noPendingApprovals => 'Nothing pending';

  @override
  String pendingDecisionCount(int count) {
    return '$count awaiting decision';
  }

  @override
  String get recentEvents => 'Recent events';

  @override
  String get noApprovalRequests => 'No approval requests.';

  @override
  String get historySection => 'History';

  @override
  String get dashboardTitle => 'Dashboard';

  @override
  String get runtimeCard => 'Runtime';

  @override
  String get routingCard => 'Routing';

  @override
  String get mcpCard => 'MCP';

  @override
  String get approvalsCard => 'Approvals';

  @override
  String get doctorCard => 'Doctor';

  @override
  String get moreTitle => 'More';

  @override
  String get daemonManualDetail =>
      'The daemon is not auto-bootstrapped; use the manual connection above.';

  @override
  String get daemonReused => 'daemon running (reused)';

  @override
  String daemonReusedDetail(String url, String home) {
    return 'Connected to an already healthy daemon at $url. Home: $home';
  }

  @override
  String get daemonSpawned => 'daemon auto-spawned';

  @override
  String daemonSpawnedDetail(String pid, String home, String log) {
    return 'Agentd launched from the bundled binary (pid $pid). Home: $home. Log: $log';
  }

  @override
  String daemonLabel(String mode) {
    return 'Daemon: $mode';
  }

  @override
  String get approvalsNeedReview => 'Approvals need review';

  @override
  String approvalsWaitingCount(int count) {
    return '$count approvals waiting';
  }

  @override
  String get approvalsStaleCount =>
      'Update failed · showing the last known count';

  @override
  String get approvalsStatusUnavailable => 'Approval status unavailable';

  @override
  String get approvalsSubtitle => 'Review actions that request permission';

  @override
  String get searchMenuHint => 'Search menu';

  @override
  String get cannotRefreshCount =>
      'Cannot refresh; showing the last known count';

  @override
  String get statusUnavailable => 'Status unavailable';

  @override
  String get loadingApprovalStatus => 'Loading approval status…';

  @override
  String get noActionsWaiting => 'No actions waiting';

  @override
  String actionsWaitingCount(int count) {
    return '$count actions waiting';
  }

  @override
  String get menuNotFound => 'Menu not found.';

  @override
  String turnSummaryTitle(int count, String seconds) {
    return '$count agent steps completed (total ${seconds}s)';
  }

  @override
  String get fileChanged => 'changed';

  @override
  String get openFileInPanel => 'View file contents in the panel';

  @override
  String get viewDiffBackup => 'View diff vs .bak';

  @override
  String pendingCountSubtitle(int count) {
    return '$count pending';
  }

  @override
  String hooksTestSuccess(int index, int count) {
    return 'Hook #$index test succeeded ($count targets)';
  }

  @override
  String hooksTestFailed(int index, String errors) {
    return 'Hook #$index test failed: $errors';
  }

  @override
  String hooksTestError(int index, String error) {
    return 'Failed to test hook #$index: $error';
  }

  @override
  String get deleteHookTitle => 'Delete hook?';

  @override
  String deleteHookBody(int index) {
    return 'Hook #$index will be removed from config and runtime.';
  }

  @override
  String hookDeleted(int index) {
    return 'Hook #$index deleted';
  }

  @override
  String hookDeleteFailed(int index, String error) {
    return 'Failed to delete hook #$index: $error';
  }

  @override
  String hookAdded(String event) {
    return 'Hook $event added';
  }

  @override
  String hookUpdated(int index) {
    return 'Hook #$index updated';
  }

  @override
  String hookSaveFailed(String error) {
    return 'Failed to save hook: $error';
  }

  @override
  String get hooksTitle => 'Hooks';

  @override
  String get hooksSubtitleEmpty => 'Webhook/script event hooks';

  @override
  String hooksSubtitle(int rules, int fires, int failures) {
    return '$rules active hooks · $fires fires · $failures failures';
  }

  @override
  String get addHookTooltip => 'Add hook';

  @override
  String get noHooksData => 'No hooks data yet.';

  @override
  String get noHooksInstalled => 'No hooks installed.';

  @override
  String get hooksEmptyHint =>
      'Add a webhook or script for events such as `model.switched`, or `*`.';

  @override
  String get editHookTooltip => 'Edit hook';

  @override
  String get statFires => 'fires';

  @override
  String lastFireAt(String at) {
    return 'last: $at';
  }

  @override
  String get neverFired => 'never fired';

  @override
  String get addHookTitle => 'Add hook';

  @override
  String editHookTitle(String event) {
    return 'Edit hook $event';
  }

  @override
  String get hookEventLabel => 'Event';

  @override
  String get hookEventHint => 'model.switched or *';

  @override
  String get webhookSegment => 'Webhook';

  @override
  String get scriptSegment => 'Script';

  @override
  String get webhookUrlLabel => 'Webhook URL';

  @override
  String get scriptPathLabel => 'Script path';

  @override
  String get webhookHelper => 'http/https only';

  @override
  String get scriptHelper => 'Workspace-relative path, no ../ or ~';

  @override
  String get timeoutLabel => 'Timeout (seconds)';

  @override
  String get envLabel => 'Env (optional)';

  @override
  String get hookEventRequired => 'Event and target are required';

  @override
  String get hookTimeoutInvalid => 'Timeout must be 1-120 seconds';

  @override
  String get hookEnvInvalid => 'Env must be KEY=VALUE per line';

  @override
  String get botsTitle => 'Bots';

  @override
  String botsSubtitle(int count) {
    return '$count bots · session CRUD & binding';
  }

  @override
  String get createBotTooltip => 'Create new bot';

  @override
  String get filterBotsHint => 'Filter by id, name, or model…';

  @override
  String get noBotsYet => 'No bots yet. Create the first one with the + button';

  @override
  String get noBotsMatch => 'No matching bots.';

  @override
  String botCreated(String id) {
    return 'Bot $id created.';
  }

  @override
  String botCreateFailed(String error) {
    return 'Failed to create bot: $error';
  }

  @override
  String botUpdated(String id) {
    return 'Bot $id updated.';
  }

  @override
  String botUpdateFailed(String id, String error) {
    return 'Failed to update $id: $error';
  }

  @override
  String deleteBotTitle(String id) {
    return 'Delete bot $id?';
  }

  @override
  String deleteBotBody(String id) {
    return 'The profile is deleted and all sessions bound to $id will be unbound. This action cannot be undone.';
  }

  @override
  String botDeleted(String id) {
    return 'Bot $id deleted.';
  }

  @override
  String botNotFound(String id) {
    return 'Bot $id not found.';
  }

  @override
  String botDeleteFailed(String id, String error) {
    return 'Failed to delete $id: $error';
  }

  @override
  String bindingsSheetTitle(String name) {
    return 'Session bindings — $name';
  }

  @override
  String get boundToThis => 'bound to this bot';

  @override
  String boundToBot(String bot) {
    return 'bound to $bot';
  }

  @override
  String get notBound => 'not bound';

  @override
  String get unbindButton => 'Unbind';

  @override
  String get bindButton => 'Bind';

  @override
  String get noBindableSessions => 'No sessions available to bind.';

  @override
  String boundReport(String session, String bot) {
    return '$session bound to $bot.';
  }

  @override
  String unboundReport(String session, String bot) {
    return '$session unbound from $bot.';
  }

  @override
  String bindFailed(String session, String bot) {
    return 'Failed to bind $session to $bot.';
  }

  @override
  String unbindFailed(String session, String bot) {
    return 'Failed to unbind $session from $bot.';
  }

  @override
  String allowlistToolCount(int count) {
    return 'allowlist of $count tools';
  }

  @override
  String boundSessionCount(int count) {
    return '$count sessions bound';
  }

  @override
  String get greetingPresent => 'greeting set';

  @override
  String get bindingsTooltip => 'Session bindings';

  @override
  String get editProfileTooltip => 'Edit profile';

  @override
  String get deleteBotTooltip => 'Delete bot';

  @override
  String get createBotTitle => 'Create new bot';

  @override
  String editBotTitle(String id) {
    return 'Edit bot $id';
  }

  @override
  String get botIdHint => 'my-assistant';

  @override
  String get botNameLabel => 'Name';

  @override
  String get botModelLabel => 'Model (optional)';

  @override
  String get botModelHint => 'leave empty to use the default model';

  @override
  String get botGreetingLabel => 'Greeting (optional)';

  @override
  String get botPersonaLabel => 'Persona (optional)';

  @override
  String get botAllowlistLabel => 'Tool allowlist (comma-separated)';

  @override
  String get botIdInvalid =>
      'Lowercase letters/digits, \"-\" or \"_\", starts with a letter/digit, max 64.';

  @override
  String get createButton => 'Create';

  @override
  String get automationTitle => 'Automation';

  @override
  String get automationSubtitleEmpty => 'Daemon cron job scheduler';

  @override
  String automationSubtitle(int count, int active) {
    return '$count jobs · $active active · stored durably in jobs.json';
  }

  @override
  String get createJobTooltip => 'Create new job';

  @override
  String get noJobsData =>
      'No jobs data yet — press the refresh icon to fetch the first snapshot.';

  @override
  String get jobsEmptyGuide =>
      'No scheduled jobs yet. Create a cron (e.g. 0 9 * * *) and a prompt; the daemon runs the prompt on schedule using any available credentials. Tap the + icon to create the first job.';

  @override
  String get jobsGuide =>
      'A job is a scheduled prompt run by the daemon scheduler (tick ≈ 20s). missed_policy controls behavior while the daemon is down: skip does not resend, run_once runs once after startup, catch_up catches up all missed schedules.';

  @override
  String get jobToggleFailed => 'Failed to update job';

  @override
  String get jobTriggerFailed => 'Failed to trigger job';

  @override
  String get jobNotFoundPending => 'job not found or delivery-pending';

  @override
  String get createJobTitle => 'Create cron job';

  @override
  String get cronLabel => 'Cron (5 fields)';

  @override
  String get cronInvalid => 'a 5-field cron expression is required';

  @override
  String get promptLabel => 'Prompt';

  @override
  String get promptHint => 'Summarize today\'s tech news';

  @override
  String get promptRequired => 'prompt is required';

  @override
  String get channelLabel => 'Channel (default http)';

  @override
  String get channelRequired => 'channel is required';

  @override
  String get timezoneLabel => 'IANA timezone (default UTC)';

  @override
  String get jobCreateFailed => 'Failed to create job';

  @override
  String get deleteJobTitle => 'Delete job?';

  @override
  String deleteJobBody(String id) {
    return 'Job \"$id\" and its schedule will be permanently deleted.';
  }

  @override
  String get jobNotFound => 'job not found';

  @override
  String get jobDeleteFailed => 'Failed to delete job';

  @override
  String get deadLetterTitle => 'Dead-letter queue';

  @override
  String get deadLetterEmpty =>
      'No failed deliveries waiting for operator action.';

  @override
  String get deadLetterReplay => 'Replay';

  @override
  String get deadLetterDiscard => 'Discard';

  @override
  String get deadLetterReplayTitle => 'Replay failed delivery?';

  @override
  String get deadLetterReplayBody =>
      'Re-queue the stored output with the same run ID. Duplicate delivery is still possible.';

  @override
  String get deadLetterDiscardTitle => 'Discard failed delivery?';

  @override
  String get deadLetterDiscardBody =>
      'This permanently discards the stored output. Continue?';

  @override
  String get deadLetterActionFailed =>
      'Failed to update dead-letter delivery';

  @override
  String get deadLetterDone => 'Dead-letter action completed.';

  @override
  String missedAgo(String duration) {
    return 'missed $duration ago';
  }

  @override
  String withinDuration(String duration) {
    return 'in $duration';
  }

  @override
  String lastRunAt(String time) {
    return '· last $time';
  }

  @override
  String durDays(int n) {
    return '$n d';
  }

  @override
  String durHours(int n, int m) {
    return '$n h $m m';
  }

  @override
  String durMinutes(int n) {
    return '$n m';
  }

  @override
  String durSeconds(int n) {
    return '$n s';
  }

  @override
  String noteOpenFailed(String error) {
    return 'Failed to open note: $error';
  }

  @override
  String get savedToast => 'Saved.';

  @override
  String saveFailed(String error) {
    return 'Failed to save: $error';
  }

  @override
  String get paletteTogglePreview => 'Toggle preview';

  @override
  String get paletteSaveNote => 'Save note';

  @override
  String get paletteShowLinks => 'Show links panel (FR-20/21)';

  @override
  String paletteOpen(String path) {
    return 'Open: $path';
  }

  @override
  String get noTemplates => 'No templates yet (.simpul/templates/*.md).';

  @override
  String get pickTemplateTitle => 'Pick a template (FR-43)';

  @override
  String noteTitleFor(String name) {
    return 'Note title ($name)';
  }

  @override
  String noteExists(String name) {
    return 'Note already exists: $name';
  }

  @override
  String noteCreated(String name) {
    return 'Note created: $name';
  }

  @override
  String noteCreateFailed(String error) {
    return 'Failed to create note: $error';
  }

  @override
  String htmlSaved(String path) {
    return 'HTML saved: $path';
  }

  @override
  String get editorTitle => 'Note Editor';

  @override
  String get tooltipSplit => 'Split editor + preview (FR-15)';

  @override
  String get tooltipFocus => 'Focus mode (FR-15)';

  @override
  String get tooltipNoteChat => 'AI chat for this note (AI-U01)';

  @override
  String get tooltipIndexStatus => 'Index status (NFR-O03)';

  @override
  String get tooltipPalette => 'Command palette (Ctrl+K, FR-44)';

  @override
  String get tooltipNewFromTemplate => 'New note from template (FR-43)';

  @override
  String get tooltipExportHtml => 'Export HTML (FR-71)';

  @override
  String get tooltipUndo => 'Undo (FR-16)';

  @override
  String get tooltipRedo => 'Redo (FR-16)';

  @override
  String get tooltipEditMode => 'Edit mode (FR-10)';

  @override
  String get tooltipPreview => 'Preview (FR-10)';

  @override
  String get tooltipSave => 'Atomic save (FR-17)';

  @override
  String get vaultPathHint => 'Local vault path (e.g. ~/vault)';

  @override
  String get openButton => 'Open';

  @override
  String get openToEdit => 'Open a note to start editing.';

  @override
  String get markdownHint => 'Write markdown here…';

  @override
  String linksPanel(int backlinks, int outgoing, int broken) {
    return 'Links (FR-20/21): $backlinks backlinks, $outgoing outgoing, $broken broken';
  }

  @override
  String get backlinksLabel => 'Backlinks';

  @override
  String get outgoingLabel => 'Outgoing links';

  @override
  String curatedSaved(String file) {
    return 'Curation of $file saved';
  }

  @override
  String get addLayerEntry => 'Add layer entry';

  @override
  String get layerFieldLabel => 'Layer';

  @override
  String get textLabel => 'Text';

  @override
  String get tagsLabel => 'Tags (comma separated)';

  @override
  String get addButton => 'Add';

  @override
  String get layerEntryAdded => 'Layer entry added';

  @override
  String memorySubtitle(int facts, int layerEntries, int ragChunks) {
    return '$facts facts · $layerEntries layer entries · $ragChunks RAG chunks';
  }

  @override
  String get factsTab => 'Facts';

  @override
  String get curatedTab => 'Curation';

  @override
  String get layersTab => 'Layers';

  @override
  String get ragTab => 'RAG';

  @override
  String get timelineTab => 'Timeline';

  @override
  String get emptyLabel => 'Empty';

  @override
  String get deleteMemoryTooltip => 'Delete memory';

  @override
  String get deleteMemoryTitle => 'Delete memory?';

  @override
  String get deleteMemoryBody =>
      'This fact will be removed from Tiko\'s storage.';

  @override
  String get rejectMemory => 'Reject';

  @override
  String get memoryReviewSuccess => 'Memory review decision saved.';

  @override
  String memoryReviewFailed(String error) {
    return 'Failed to review memory: $error';
  }

  @override
  String get memoryReviewNotFound => 'Memory not found or already changed.';

  @override
  String get editMemoryTooltip => 'Edit memory';

  @override
  String get editMemoryTitle => 'Edit memory fact';

  @override
  String get editMemoryText => 'Fact text';

  @override
  String get memoryOwnerLabel => 'Owner (required for legacy facts)';

  @override
  String get memoryEditSuccess =>
      'Changes saved as a candidate; review before use.';

  @override
  String get memoryEditInvalid =>
      'Text must not be empty; owner is required for legacy facts.';

  @override
  String get memoryEditNotFound => 'Memory not found or owner mismatch.';

  @override
  String get memoryPendingStatus => 'Pending review';

  @override
  String get memoryRejectedStatus => 'Rejected';

  @override
  String get noSnapshot => 'No snapshot yet — press refresh.';

  @override
  String charsBudget(int used, int budget) {
    return '$used/$budget characters';
  }

  @override
  String get curatedMemoryHint => 'Curated facts';

  @override
  String get curatedUserHint => 'User profile';

  @override
  String get saveButton => 'Save';

  @override
  String get noLayerEntries => 'No layer entries yet.';

  @override
  String layerStatsEntry(String layer, int count) {
    return '$layer: $count entries';
  }

  @override
  String ragSummary(int chunks, int docs) {
    return '$chunks chunks in $docs documents';
  }

  @override
  String get truncatedSuffix => ' (truncated)';

  @override
  String docChunks(int chunks, int chars) {
    return '$chunks chunks · $chars characters';
  }

  @override
  String get deleteLayerTitle => 'Delete layer entry?';

  @override
  String get deleteLayerBody =>
      'The entry will be removed from layered memory.';

  @override
  String get layerEntryDeleted => 'Layer entry deleted';

  @override
  String get noText => '(no text)';

  @override
  String createdAtLabel(String time) {
    return 'created $time';
  }

  @override
  String accessSuffix(int count) {
    return '· accessed ${count}x';
  }

  @override
  String ownerSuffix(String owner) {
    return '· owner $owner';
  }

  @override
  String sessionSuffix(String session) {
    return '· session $session';
  }

  @override
  String get layerEpisodic => 'episodic';

  @override
  String get layerProcedural => 'procedural';

  @override
  String get layerSemantic => 'semantic';

  @override
  String get providersSubtitleEmpty => 'Providers & models';

  @override
  String providersSubtitle(int count, String defaultId, int overrides) {
    return '$count providers · default: $defaultId · $overrides session overrides';
  }

  @override
  String get setSessionOverrideTooltip => 'Set session override';

  @override
  String get noProviderData => 'No provider data yet.';

  @override
  String get tierRoutingTitle => 'Tier routing';

  @override
  String tierRoute(String tier, String target) {
    return 'tier $tier → $target';
  }

  @override
  String sessionOverridesTitle(int count) {
    return 'Session overrides ($count)';
  }

  @override
  String get noOverrides =>
      'No overrides — every session uses the router\'s default provider.';

  @override
  String overrideSuffix(String value) {
    return 'override → $value';
  }

  @override
  String get resetDefault => 'Reset default';

  @override
  String get overridableSessionsTitle => 'Sessions that can be overridden';

  @override
  String get setOverrideTitle => 'Set session override';

  @override
  String get sessionIdLabel => 'Session id';

  @override
  String get providerLabel => 'Provider';

  @override
  String sessionResetToast(String session) {
    return 'Session $session is back on the default provider.';
  }

  @override
  String sessionProviderToast(String session, String provider) {
    return 'Session $session now uses provider: $provider.';
  }

  @override
  String unknownProviderToast(String provider) {
    return 'Unknown provider: $provider.';
  }

  @override
  String setProviderFailed(String session, String error) {
    return 'Failed to set provider for session $session: $error';
  }

  @override
  String resetFailedToast(String session) {
    return 'Failed to reset session $session.';
  }

  @override
  String resetProviderFailed(String session, String error) {
    return 'Failed to reset session $session: $error';
  }

  @override
  String get powerSaverPaused =>
      'Power saver: AI paused until the device is plugged in.';

  @override
  String askFailed(String error) {
    return 'Failed: $error';
  }

  @override
  String get approvalTitle => 'AI approval (AI-41)';

  @override
  String get denyButton => 'Deny';

  @override
  String get allowOnceButton => 'Allow once';

  @override
  String get ramUsageTooltip => 'Process RAM usage (AI-U03)';

  @override
  String get resumeAiTooltip => 'Resume AI';

  @override
  String get pauseAiTooltip => 'Pause AI (AI-U03)';

  @override
  String get aiPaused => 'AI paused (AI-U03).';

  @override
  String get contextScopeLabel => 'Context scope (AI-U01)';

  @override
  String get scopeThisNote => 'This note';

  @override
  String get scopeThisFolder => 'This note\'s folder';

  @override
  String get scopeVault => 'Entire vault';

  @override
  String get askHint => 'Ask about this note...';

  @override
  String get aiPausedShort => 'AI paused';

  @override
  String get powerSaverActiveTooltip => 'Power saver active';

  @override
  String get askLocalAi => 'Ask local AI';

  @override
  String get localAiHint =>
      'Local AI (Ollama) will answer using the note\'s context. Sources and token counts are shown below the answer (AI-U02).';

  @override
  String contextTokens(int tokens) {
    return 'Context: ~$tokens tokens (AI-U02)';
  }

  @override
  String scoreSuffix(String score) {
    return '• score $score';
  }

  @override
  String get insertToNote => 'Insert into note (AI-U05)';

  @override
  String skillsSubtitle(Object count) {
    return '$count skills · lifecycle & feedback';
  }

  @override
  String get filterSkillsHint => 'Filter by slug, name, or status…';

  @override
  String get noSkillsRegistered =>
      'No skills registered yet. Create one from the Training page (skill distillation) or import a .skill package from another team.';

  @override
  String get noSkillsMatch => 'No matching skills.';

  @override
  String actionOkToast(String slug, String stage, String message) {
    return '$slug: $stage OK$message';
  }

  @override
  String actionFailToast(String slug, String message) {
    return '$slug: failed — $message';
  }

  @override
  String lifecycleActionFailed(String action, String slug, String error) {
    return 'Failed to $action $slug: $error';
  }

  @override
  String approvedBy(String by) {
    return 'approved by $by';
  }

  @override
  String usesCount(int n) {
    return 'uses $n';
  }

  @override
  String successPct(String rate) {
    return 'success $rate%';
  }

  @override
  String gateHistoryTitle(String slug) {
    return 'Gate history: $slug';
  }

  @override
  String get noGateHistory => 'No gate history yet.';

  @override
  String feedbackPositiveTooltip(String slug) {
    return 'Positive feedback for $slug';
  }

  @override
  String feedbackNegativeTooltip(String slug) {
    return 'Negative feedback for $slug';
  }

  @override
  String get feedbackNotAllowedTooltip =>
      'Feedback only for trial/approved skills';

  @override
  String get lifecycleActionsTooltip => 'Lifecycle actions';

  @override
  String get evaluateAction => 'Evaluate (scan + golden)';

  @override
  String get approveAction => 'Approve (promote)';

  @override
  String get rollbackAction => 'Rollback to draft';

  @override
  String get graphTitle => 'Vault Graph (Simpul)';

  @override
  String get loadingGraph => 'Loading graph...';

  @override
  String get vaultNotLoaded => 'Vault not loaded';

  @override
  String get loadButton => 'Load';

  @override
  String get filterGraphHint => 'Filter: free text or tag:x (GRA-03)';

  @override
  String get timelineTooltip => 'Note timeline (GRA-05)';

  @override
  String get nodeListTooltip => 'Node list (GRA-R07)';

  @override
  String get jumpHint => 'Search a node then jump (GRA-I03)';

  @override
  String get jumpButton => 'Jump';

  @override
  String get physicsTitle => 'Layout Physics (GRA-17)';

  @override
  String repulsionLabel(String value) {
    return 'Repulsion: $value';
  }

  @override
  String springLengthLabel(String value) {
    return 'Spring length: $value';
  }

  @override
  String degreeSuffix(int degree) {
    return 'degree $degree';
  }

  @override
  String nodeNotFoundToast(String query) {
    return 'Node not found: $query';
  }

  @override
  String get statusLoading => 'Loading...';

  @override
  String get statusNoGraph => 'No graph yet — enter a vault path then Load.';

  @override
  String statusGraph(int nodes, int edges, int iterations, String warm) {
    return 'nodes: $nodes | edges: $edges | iterations: $iterations | warm start: $warm';
  }

  @override
  String get securitySubtitleEmpty => 'Runtime security status';

  @override
  String securitySubtitle(String label, int plugins, int sessions) {
    return '$label · $plugins plugins · $sessions active sessions';
  }

  @override
  String get noSecurityData => 'No security data yet.';

  @override
  String get panicPill => 'PANIC active';

  @override
  String get stopRequestPill => 'stop request active';

  @override
  String get credsEncrypted => 'credentials encrypted at-rest';

  @override
  String get credsPlaintext => 'credentials plaintext (chmod 600)';

  @override
  String activeSessionsLine(int count) {
    return 'Active sessions: $count';
  }

  @override
  String anomalyActive(int used, int max) {
    return 'Detector active · quarantined today $used/$max skills with token spikes (per-skill statistical baseline)';
  }

  @override
  String get anomalyInactive =>
      'Detector inactive (opt-in via config security.token_anomaly)';

  @override
  String baselineSamples(String slug, int samples) {
    return '$slug: $samples baseline samples';
  }

  @override
  String get pendingConsent => 'awaiting consent';

  @override
  String grantedCount(int count) {
    return '$count grants';
  }

  @override
  String get notRegistered => 'not registered';

  @override
  String guardRateLine(int blocked, int sanitized, int max, int window) {
    return 'PromptGuard: $blocked turns blocked, $sanitized turns sanitized (since start) · rate anomaly: >$max messages/${window}s per user is anomalous';
  }

  @override
  String lastAuditTitle(int total) {
    return 'Recent audit ($total entries in memory)';
  }

  @override
  String get noAuditEntries => 'No audit entries yet.';

  @override
  String get artifactsSubtitleEmpty => 'Workspace file browser (read-only)';

  @override
  String filesCount(int count) {
    return '$count files';
  }

  @override
  String get rootDir => 'root';

  @override
  String get sessionLabel => 'Session';

  @override
  String get allSessions => 'All sessions';

  @override
  String get noArtifactData => 'No artifact data yet.';

  @override
  String get upDirectory => '.. (up)';

  @override
  String get devFrameTooltip => 'Frame developer mode (NFR-O01)';

  @override
  String get noPluginsRegistered => 'No plugins registered.';

  @override
  String get runsSubtitleEmpty =>
      'Inspect agent turns: active, tool steps, subagents';

  @override
  String runsSubtitle(int active, int recent, String truncated, int total) {
    return '$active active · $recent history$truncated · $total runs';
  }

  @override
  String get sectionActive => 'ACTIVE';

  @override
  String get sectionHistory => 'HISTORY';

  @override
  String sectionCost(int days) {
    return 'COST/TOKEN ($days DAYS)';
  }

  @override
  String get sectionTeamRuns => 'TEAM RUNS (Phase C)';

  @override
  String get noTeamRuns => 'No team runs recorded yet.';

  @override
  String costSummaryLine(int turns, int tokens, int tools, String rate) {
    return '$turns turns · $tokens tokens · $tools tools · success $rate';
  }

  @override
  String noActivityWindow(int days) {
    return 'No activity in the last $days days.';
  }

  @override
  String get costHeaderTurn => 'TURNS';

  @override
  String get costHeaderToken => 'TOKENS';

  @override
  String get costHeaderSuccess => 'SUCCESS';

  @override
  String get badgeSuccess => 'SUCCESS';

  @override
  String subagentFrom(String parent) {
    return 'subagent of $parent';
  }

  @override
  String tokensSuffix(int n) {
    return '$n tokens';
  }

  @override
  String get noAnswerYet => 'No answer/error yet.';

  @override
  String get noToolCalls => 'No tool calls in this run.';

  @override
  String toolStepsTitle(int count) {
    return 'Tool steps $count:';
  }

  @override
  String get noGoal => '(no goal)';

  @override
  String teamRunSubtitle(String runId, int plan, String tokens) {
    return '$runId · plan of $plan tasks · $tokens tokens';
  }

  @override
  String dagRunTitle(String runId) {
    return 'DAG run $runId';
  }

  @override
  String get closeButton => 'Close';

  @override
  String dagHeaderLine(String goal, String source) {
    return '$goal · plan: $source';
  }

  @override
  String get noDagPlan => 'DAG plan not available in this report.';

  @override
  String get taskOk => 'ok';

  @override
  String get taskFailed => 'failed';

  @override
  String get synthesisTitle => 'Synthesis';

  @override
  String get emptySynthesis => '(empty synthesis)';

  @override
  String get reviewTitle => 'Review';

  @override
  String get surfacesSubtitleEmpty => 'Generative A2UI: refresh to load';

  @override
  String surfacesSubtitle(int count) {
    return '$count stored surfaces · fail-closed';
  }

  @override
  String get noSurfaces =>
      'No surfaces yet. Ask the agent to render UI with the render_a2ui tool.';

  @override
  String get deleteSurfaceTitle => 'Delete surface?';

  @override
  String deleteSurfaceBody(String id) {
    return '$id and its on-disk snapshot will be deleted.';
  }

  @override
  String get deleteSurfaceTooltip => 'Delete surface';

  @override
  String get noSurfaceId => '(no id)';

  @override
  String surfaceNotFound(String id) {
    return 'Surface \"$id\" not found.';
  }

  @override
  String surfaceDetailTitle(String id) {
    return 'Surface $id';
  }

  @override
  String componentCount(int count) {
    return '$count components';
  }

  @override
  String smartHomeExecResult(String device, String result) {
    return 'Executed $device: $result';
  }

  @override
  String smartHomeExecFailed(String error) {
    return 'Execution failed: $error';
  }

  @override
  String smartHomeExecTitle(String device) {
    return 'Execute: $device';
  }

  @override
  String get commandLabel => 'Command (JSON object)';

  @override
  String get sendButton => 'Send';

  @override
  String get smartHomeSubtitleEmpty =>
      'Home Assistant / Tuya / eWeLink devices via agentd';

  @override
  String smartHomeSubtitle(int providers, int devices) {
    return '$providers providers · $devices devices · execution via approval gate';
  }

  @override
  String get smartHomeUnavailable => 'Smart home unavailable.';

  @override
  String get smartHomeNoDevices =>
      'No devices. Make sure provider env (TIKO_HOME_ASSISTANT_URL/TOKEN, TIKO_TUYA_*, TIKO_EWELINK_*) is set on the daemon.';

  @override
  String get pluginsSubtitleEmpty => 'Plugins, tools, MCP';

  @override
  String pluginsSubtitle(int plugins, int pending, int tools, int mcp) {
    return '$plugins plugins ($pending awaiting consent) · $tools tools · $mcp MCP servers';
  }

  @override
  String get noPluginData => 'No plugin data yet.';

  @override
  String toolsRegisteredTitle(int count) {
    return 'Registered tools ($count)';
  }

  @override
  String get emptyToolRegistry => 'Host registry is empty.';

  @override
  String toolTimeoutSuffix(int sec) {
    return 'timeout ${sec}s';
  }

  @override
  String toolDescriptionWithTimeout(String description, int sec) {
    return '$description · timeout ${sec}s';
  }

  @override
  String mcpServersTitle(int count) {
    return 'MCP servers ($count)';
  }

  @override
  String get recentPluginEventsTitle => 'Recent plugin events';

  @override
  String consentFailed(String action, String plugin, String error) {
    return 'Failed to $action consent for $plugin: $error';
  }

  @override
  String grantedBadge(String perm) {
    return 'ok·$perm';
  }

  @override
  String requestedBadge(String perm) {
    return 'requested·$perm';
  }

  @override
  String get approveButton => 'Approve';

  @override
  String get revokeConsentButton => 'Revoke consent';

  @override
  String get statePlanning => 'PLANNING';

  @override
  String get stateRunning => 'RUNNING';

  @override
  String get stateCancelling => 'CANCELLING';

  @override
  String get stateCancelled => 'CANCELLED';

  @override
  String get stateFinished => 'FINISHED';

  @override
  String get stateFailed => 'FAILED';

  @override
  String get stateOk => 'OK';

  @override
  String get statePending => 'QUEUED';

  @override
  String missionRunNotFound(String runId) {
    return 'Run $runId not found or already finished';
  }

  @override
  String stopSignalSent(String runId) {
    return 'Stop signal sent to run $runId';
  }

  @override
  String missionTitleActive(int count) {
    return '$count active runs';
  }

  @override
  String get missionTitleIdle => 'No active runs';

  @override
  String get missionEmptySnapshot =>
      'No snapshot yet — press refresh. Run a team from the Bots page or the CLI `tiko team run`.';

  @override
  String get noTeamRunsRecorded => 'No active/recorded team runs.';

  @override
  String progressLine(int done, int total) {
    return 'Progress: $done/$total nodes done';
  }

  @override
  String get stopTooltip => 'Stop (cooperative)';

  @override
  String get withoutAgent => 'no agent';

  @override
  String get indexStatusTitle => 'Index Status (NFR-O03)';

  @override
  String get rowVault => 'Vault';

  @override
  String get rowIndexedNotes => 'Indexed notes';

  @override
  String get rowTotalWords => 'Total words';

  @override
  String get rowOutgoingLinks => 'Outgoing links';

  @override
  String get rowBrokenLinks => 'Broken links';

  @override
  String get rowUniqueTags => 'Unique tags';

  @override
  String get rowScanDuration => 'Scan duration';

  @override
  String get pluginStatusPending => 'awaiting consent';

  @override
  String get pluginStatusRegistered => 'registered';

  @override
  String get pluginStatusInactive => 'inactive';

  @override
  String eventsSubtitle(int count) {
    return '$count runtime events';
  }

  @override
  String get eventsFeedNote =>
      'The feed refreshes every 15 seconds; approval decisions from all clients appear here.';

  @override
  String get noEvents => 'No events yet.';

  @override
  String get channelsSubtitleEmpty => 'Gateway channel status';

  @override
  String get eventsEmptyHint => 'Events appear while the agent is working';

  @override
  String channelsSubtitle(int total, int active) {
    return '$total channels · $active active · setup via env + restart';
  }

  @override
  String get noChannelData => 'No channel data yet.';

  @override
  String get setupTitle => 'Setup';

  @override
  String get channelsSetupBody =>
      'Channels are configured through environment variables when the daemon starts (telegram/discord/email/whatsapp/slack/signal/matrix/openai). The GUI is read-only: change the env and restart the daemon to apply.';

  @override
  String auditSubtitle(int total, int shown) {
    return '$total matching entries · showing $shown';
  }

  @override
  String get noAuditQuery => 'No audit query yet — press search.';

  @override
  String get noAuditMatches => 'No matching entries.';

  @override
  String get searchTooltip => 'Search';

  @override
  String get searchButton => 'Search';

  @override
  String get auditToolHint => 'tool (e.g. shell)';

  @override
  String get auditSessionHint => 'session (e.g. web:default)';

  @override
  String get auditRiskAll => 'all risk';

  @override
  String get auditVerdictAll => 'all verdicts';

  @override
  String get taintOnlyLabel => 'taint only';

  @override
  String get loadMore => 'Load next';

  @override
  String tasksSubtitle(int count) {
    return '$count tasks';
  }

  @override
  String get kanbanEmpty => '(empty)';

  @override
  String get kanbanBacklog => 'Backlog';

  @override
  String get kanbanDoing => 'Doing';

  @override
  String get kanbanDone => 'Done';

  @override
  String get kanbanFailed => 'Failed';

  @override
  String claimedBy(String who) {
    return 'by $who';
  }

  @override
  String get auditSubtitleEmpty =>
      'Query runtime audit entries (more detailed than the Security summary)';

  @override
  String get paletteHint => 'Type a command or note name...';

  @override
  String get paletteNoMatch => 'No matching commands.';

  @override
  String logsSubtitle(int count) {
    return '$count log files';
  }

  @override
  String get logsSearchHint => 'Search file names or log contents…';

  @override
  String get logsPickFile => 'Select a log file.';

  @override
  String logsTruncated(int bytes) {
    return '[truncated, last $bytes B]';
  }

  @override
  String get noMemoryLayers =>
      'No layered memory to plot yet — add via the Layers tab.';

  @override
  String memoryTimelineHeader(int count) {
    return 'Timeline of $count entries';
  }

  @override
  String memoryTruncatedSuffix(int total) {
    return '(truncated from $total)';
  }

  @override
  String get memorySortedNewest => 'newest first';

  @override
  String dateEntries(String date, int count) {
    return '$date · $count entries';
  }

  @override
  String accessCount(int count) {
    return 'accesses $count';
  }

  @override
  String sourceSessionLabel(String session) {
    return 'session $session';
  }

  @override
  String lastAccessedLabel(String time) {
    return 'last $time';
  }

  @override
  String importanceLabel(String value) {
    return 'importance $value';
  }

  @override
  String get deleteEntryTooltip => 'Delete entry';

  @override
  String get noTimeLabel => '(no time)';

  @override
  String get workspaceFilesTitle => 'Workspace files';

  @override
  String get filesTruncatedSuffix => '(truncated)';

  @override
  String get rootLabel => 'root';

  @override
  String get refreshFilesTooltip => 'Reload file list';

  @override
  String get closePanelTooltip => 'Close file panel';

  @override
  String get sessionThis => 'This session';

  @override
  String get noArtifactListing => 'No artifacts listing yet.';

  @override
  String get upOneLevel => '.. (up)';

  @override
  String get chatTyping => 'Writing…';

  @override
  String chatElapsed(Object seconds) {
    return '$seconds s';
  }

  @override
  String get chatStepThinking => 'Thinking…';

  @override
  String chatStepReadFiles(Object count) {
    return '$count file(s) read';
  }

  @override
  String chatStepWriteFiles(Object count) {
    return '$count file(s) written';
  }

  @override
  String chatStepWebSearch(Object count) {
    return '$count web search(es)';
  }

  @override
  String chatStepShell(Object count) {
    return '$count command(s) run';
  }

  @override
  String chatStepMemory(Object count) {
    return '$count memory access(es)';
  }

  @override
  String chatStepMcp(Object count) {
    return '$count MCP call(s)';
  }

  @override
  String chatProgressRatio(Object done, Object total) {
    return '$done/$total steps';
  }

  @override
  String chatWorkingSummary(Object count, Object seconds) {
    return 'Working $seconds s · $count tool(s)';
  }

  @override
  String get chatTurnFinished => 'Turn finished';

  @override
  String get chatToolStillRunning => 'still running — check again in a moment';

  @override
  String chatToolElapsed(Object seconds, Object tool) {
    return '\"$tool\" running $seconds s';
  }

  @override
  String chatMcpServer(Object id) {
    return 'MCP server $id';
  }

  @override
  String get toolOutputLabel => 'Tool output (sanitized tail)';

  @override
  String get errorNetwork =>
      'Cannot reach the daemon — make sure it is running';

  @override
  String get errorTimeout => 'Timed out — the daemon may be busy; try again';

  @override
  String get errorUnauthorized => 'Daemon token is invalid or expired';

  @override
  String get errorForbidden => 'Access denied by the daemon';

  @override
  String get errorNotFound =>
      'Endpoint not found — the daemon may be an older version';

  @override
  String get errorNotImplemented =>
      'Feature not available in this daemon version';

  @override
  String get errorRateLimited =>
      'Rate limited by the daemon — wait a moment and retry';

  @override
  String get errorServer => 'Internal daemon error';

  @override
  String get settingsSubtitle =>
      'Preferences, daemon connection, and backups — stored per device';

  @override
  String mcpHealthSummaryReady(Object ready) {
    return '$ready ready';
  }

  @override
  String mcpHealthSummaryFailed(Object failed) {
    return '$failed failed';
  }

  @override
  String mcpHealthSummaryOther(Object other) {
    return '$other inactive';
  }

  @override
  String get railConversations => 'Conversations';

  @override
  String get railNewChat => 'New chat';

  @override
  String get railCollapseTooltip => 'Collapse sidebar';

  @override
  String get railExpandTooltip => 'Expand sidebar';

  @override
  String get railSearchHint => 'Search conversations';

  @override
  String get railToday => 'Today';

  @override
  String get railYesterday => 'Yesterday';

  @override
  String get railOlder => 'Older';

  @override
  String get railWork => 'Work';

  @override
  String get railMemory => 'Memory';

  @override
  String get railNoResults => 'No matching conversations';

  @override
  String get stripDetailShow => 'Details';

  @override
  String get stripDetailHide => 'Hide details';

  @override
  String get chatComposing => 'Composing…';

  @override
  String get chatTurnStopped => '(turn stopped)';

  @override
  String get chatTurnDone => '(done)';

  @override
  String get chatDaemonNotStopped =>
      'Daemon has not confirmed the stop. The turn is still running.';

  @override
  String get failedPrefix2 => 'Failed';

  @override
  String get chatFailedConnection =>
      'Failed: connection closed before the turn finished.';

  @override
  String chatDecideSendFailed(String error) {
    return 'Failed to send decision: $error';
  }

  @override
  String chatUiActionSendFailed(String error) {
    return 'Failed to send UI action: $error';
  }

  @override
  String chatTranscriptLoadFailed(String error) {
    return 'Failed to load session transcript: $error';
  }

  @override
  String chatApprovalState(String id, String state) {
    return 'Approval $id: $state.';
  }

  @override
  String chatApprovalExpired(String id) {
    return 'Approval $id is no longer pending or has expired.';
  }

  @override
  String get chatStatusOnline => 'online';

  @override
  String get chatStatusOffline => 'offline';

  @override
  String get capabilityTitle => 'Capability status';

  @override
  String get capabilityDegradedBadge => 'degraded';

  @override
  String get capabilityEmpty => 'Capability data is not available yet.';

  @override
  String get capabilityNoGroups =>
      'No capability groups reported by the daemon yet';

  @override
  String get closeTabTooltip => 'Close tab';

  @override
  String get capabilityLevelAvailable => 'available';

  @override
  String get capabilityLevelConfigured => 'configured';

  @override
  String get capabilityLevelConnected => 'connected';

  @override
  String get capabilityLevelTested => 'tested';

  @override
  String get capabilityLevelDegraded => 'degraded';

  @override
  String get capabilityLevelUnknown => 'unknown';

  @override
  String get capabilityLegendTitle => 'What the status levels mean';

  @override
  String get capabilityLegendAvailable =>
      'Registered and ready to enable, but not configured yet.';

  @override
  String get capabilityLegendConfigured =>
      'Fully configured (endpoint/credentials present) and ready to use.';

  @override
  String get capabilityLegendConnected =>
      'Connection to the external service is currently active.';

  @override
  String get capabilityLegendTested => 'Verified passing checks (doctor/test).';

  @override
  String get capabilityLegendDegraded =>
      'Active but using a fallback/mock — limited, development-grade output.';

  @override
  String get onboardingWelcomeTitle => 'Welcome to Tiko Agent';

  @override
  String get onboardingWelcomeBody =>
      'This app talks to the Tiko Agent daemon that runs the LLM, tools and safety gates. This wizard explains the initial state of your installation.';

  @override
  String get onboardingMockTitle => 'Default provider: mock';

  @override
  String get onboardingMockBodyDegraded =>
      'Without extra configuration the agent uses the \"mock\" provider: replies are synthetic development stubs — not a real language model. Add a real provider (e.g. ollama or openai) on the Models & providers page.';

  @override
  String get onboardingMockBody =>
      'Your chat provider is already configured (not mock). Live capability status is shown below.';

  @override
  String get onboardingFinishTitle => 'You\'re all set';

  @override
  String get onboardingFinishBody =>
      'You can reopen this wizard anytime from Settings. Capability status always stays visible on the dashboard.';

  @override
  String get onboardingNext => 'Next';

  @override
  String get onboardingBack => 'Back';

  @override
  String get onboardingDone => 'Done';

  @override
  String get trainingTitle => 'Local AI training';

  @override
  String get trainingSubtitleOff => 'Training status not loaded yet';

  @override
  String trainingSubtitle(String state, String quality, String format) {
    return 'Training $state · min quality $quality · format $format';
  }

  @override
  String get trainingEnabled => 'on';

  @override
  String get trainingDisabled => 'off';

  @override
  String get noTrainingData =>
      'Training status unavailable — run agentd with --api then refresh.';

  @override
  String get trainingConsentTitle => 'Data consent';

  @override
  String get trainingConsentSubtitle =>
      'Tap a scope to grant/revoke. Every training feature fails closed without explicit consent.';

  @override
  String trainingConsentGranted(String scope) {
    return 'Consent \"$scope\" granted';
  }

  @override
  String trainingConsentRevoked(String scope) {
    return 'Consent \"$scope\" revoked';
  }

  @override
  String trainingGrantTooltip(String scope) {
    return 'Grant $scope consent';
  }

  @override
  String trainingRevokeTooltip(String scope) {
    return 'Revoke $scope consent';
  }

  @override
  String get trainingBuildTitle => 'Build dataset';

  @override
  String get trainingBuildSubtitle =>
      'Consented trajectories + memory + files become a JSONL dataset with secret redaction, dedupe, and a hashed manifest.';

  @override
  String get trainingBuildButton => 'Build dataset';

  @override
  String get trainingOutLabel => 'Output file (.jsonl)';

  @override
  String get trainingFormatLabel => 'Format';

  @override
  String get trainingMinQualityLabel => 'Min quality (0-100)';

  @override
  String get trainingIncludeFailures => 'Include failures';

  @override
  String get trainingIncludeMemory => 'Include memory';

  @override
  String get trainingSensitive => 'Sensitive data';

  @override
  String get trainingJudge => 'LLM judge (DPO)';

  @override
  String trainingBuildDone(String written) {
    return 'Dataset built: $written rows';
  }

  @override
  String get trainingInduceTitle => 'Workflow induction (candidates)';

  @override
  String get trainingInduceSubtitle =>
      'Find repeated tool sequences across successful trajectories. Candidates are review-only — never auto-activated.';

  @override
  String get trainingInduceButton => 'Induce workflows';

  @override
  String get trainingMinOccurrencesLabel => 'Min occurrences';

  @override
  String get trainingMaxCandidatesLabel => 'Max candidates';

  @override
  String get trainingEmitSkillMd => 'Write draft SKILL.md';

  @override
  String trainingInduceDone(String count) {
    return 'Found $count workflow candidates';
  }

  @override
  String trainingCandidatesLabel(String count) {
    return 'Candidates ($count):';
  }

  @override
  String trainingCandidateMeta(String occ, String sessions, String quality) {
    return '${occ}x · $sessions sessions · avg quality $quality';
  }

  @override
  String get trainingReviewOnlyHint =>
      'Activation still goes through review + skill approval (Skills). Tool names only — no arguments or data content.';

  @override
  String get trainingUnlearnTitle => 'Unlearning';

  @override
  String get trainingUnlearnSubtitle =>
      'Revoke consent and delete derived datasets (recorded in the unlearning audit log).';

  @override
  String get trainingUnlearnButton => 'Delete dataset';

  @override
  String get trainingUnlearnDatasetLabel => 'Dataset file (.jsonl)';

  @override
  String get trainingScopeLabel => 'Scope';

  @override
  String get trainingUnlearnConfirmTitle =>
      'Revoke consent and delete dataset?';

  @override
  String trainingUnlearnConfirmBody(String scope, String dataset) {
    return 'Scope $scope: $dataset will be deleted and its consent revoked. This action is recorded in the audit log.';
  }

  @override
  String trainingUnlearnDone(String action) {
    return 'Unlearning finished: $action';
  }

  @override
  String trainingOperationFailed(String error) {
    return 'Operation failed: $error';
  }

  @override
  String get trainingLastResultTitle => 'Last operation result';

  @override
  String get navRouteChat => 'Chat';

  @override
  String get navRouteDashboard => 'Workspace';

  @override
  String get navRouteApprovals => 'Approvals';

  @override
  String get navRouteSurfaces => 'Interactive UI';

  @override
  String get navRouteSessions => 'Chat history';

  @override
  String get navRouteTasks => 'Tasks';

  @override
  String get navRouteSkills => 'Skills';

  @override
  String get navRouteListingDraft => 'Listing drafts';

  @override
  String get listingDraftSubtitle =>
      'Buat paket listing produk untuk 9 marketplace/social — posting manual via deep-link (kepatuhan ToS).';

  @override
  String get listingDraftSubmitting => 'Membuat paket listing…';

  @override
  String get listingDraftPriceInvalid => 'Harga wajib angka >= 0';

  @override
  String get listingDraftName => 'Nama produk';

  @override
  String get listingDraftNameRequired => 'Nama produk wajib diisi';

  @override
  String get listingDraftPrice => 'Harga';

  @override
  String get listingDraftCurrency => 'Mata uang';

  @override
  String get listingDraftCondition => 'Kondisi';

  @override
  String get listingDraftPlatforms => 'Platform';

  @override
  String get listingDraftTags => 'Tag (pisah koma)';

  @override
  String get listingDraftTagsHint => 'handmade, kayu, dekorasi';

  @override
  String get listingDraftLocation => 'Lokasi';

  @override
  String get listingDraftCategory => 'Kategori';

  @override
  String get listingDraftDescription => 'Deskripsi tambahan';

  @override
  String get listingDraftSubmit => 'Buat draft listing';

  @override
  String get listingDraftResultTitle => 'Paket siap posting untuk';

  @override
  String get listingDraftOpenDeepLink => 'Buka form posting';

  @override
  String get navRouteTraining => 'AI training';

  @override
  String get navRouteBots => 'Bots';

  @override
  String get navRouteProviders => 'Models & providers';

  @override
  String get navRoutePlugins => 'Extensions';

  @override
  String get navRouteChannels => 'Messaging channels';

  @override
  String get navRouteSmartHome => 'Smart home';

  @override
  String get navRouteAutomations => 'Automations';

  @override
  String get navRouteSecurity => 'Security';

  @override
  String get navRouteAudit => 'Security activity';

  @override
  String get navRouteArtifacts => 'Files & outputs';

  @override
  String get navRouteRuns => 'Activity';

  @override
  String get navRouteMission => 'Team runs';

  @override
  String get navRouteMissionBoard => 'Mission board';

  @override
  String get navRouteMemory => 'Memory';

  @override
  String get navRouteEvents => 'Events';

  @override
  String get navRouteLogs => 'Logs';

  @override
  String get navRouteHooks => 'Event rules';

  @override
  String get navRouteToolHooks => 'Tool hooks';

  @override
  String get navRouteSettings => 'Settings';

  @override
  String get navSectionWorkspace => 'Workspace';

  @override
  String get navSectionAgents => 'Agents';

  @override
  String get navSectionKnowledge => 'Knowledge';

  @override
  String get navSectionConnections => 'Connections';

  @override
  String get navSectionControl => 'Control';

  @override
  String get navSectionSettings => 'Settings';

  @override
  String get navExplore => 'Explore';

  @override
  String get navMore => 'More';

  @override
  String get appSubtitle => 'Agent workspace';

  @override
  String get moreSubtitle => 'Knowledge, connections, and controls';

  @override
  String get shortcutsTitle => 'Keyboard shortcuts';

  @override
  String get shortcutNewChat => 'New session/chat';

  @override
  String get shortcutOpenHistory => 'Open session history';

  @override
  String get shortcutSwitchSession => 'Previous/next session';

  @override
  String get shortcutComposer => 'Send message / new line in composer';

  @override
  String get shortcutEscape => 'Close active panel/dialog';

  @override
  String get shortcutOpenCheatSheet => 'Keyboard shortcuts';

  @override
  String get navRouteIntegrations => 'Integrations';

  @override
  String get integrationsTitle => 'Integrations';

  @override
  String get integrationsSubtitle =>
      'Webhooks, feeds, and external service connection status.';

  @override
  String get sectionGithubWebhook => 'GitHub webhook';

  @override
  String githubWebhookActive(String route) {
    return 'Active on $route';
  }

  @override
  String githubWebhookInactive(String env) {
    return 'Not active — set env $env (at least 16 characters) then restart the daemon.';
  }

  @override
  String get sectionWebhooksIn => 'Inbound webhooks';

  @override
  String get webhooksInEmpty =>
      'No inbound webhooks yet. Configure in data/webhooks_in.json or see docs 05 §3c.';

  @override
  String webhookInTarget(String target) {
    return 'Target: $target';
  }

  @override
  String webhookInSecret(String masked) {
    return 'Secret: $masked';
  }

  @override
  String get sectionFeeds => 'Watched feeds';

  @override
  String get feedsEmpty => 'No watched feeds yet. Add an RSS/Atom URL.';

  @override
  String get feedUrlLabel => 'RSS/Atom feed URL';

  @override
  String get feedAdd => 'Add';

  @override
  String get feedCheckNow => 'Check now';

  @override
  String feedCheckResult(int count) {
    return '$count new items';
  }

  @override
  String get feedCheckNoNew => 'No new items';

  @override
  String get feedAdded => 'Feed added';

  @override
  String feedAddFailed(String error) {
    return 'Failed to add feed: $error';
  }

  @override
  String get feedDeleted => 'Feed removed';

  @override
  String feedDeleteFailed(String error) {
    return 'Failed to remove feed: $error';
  }

  @override
  String feedCheckFailed(String error) {
    return 'Failed to check feed: $error';
  }

  @override
  String get deleteFeedTitle => 'Remove feed?';

  @override
  String deleteFeedBody(String url) {
    return 'Remove $url from the watchlist?';
  }

  @override
  String get feedCheckRunning => 'Checking…';

  @override
  String get digestCardTitle => 'Daily digest';

  @override
  String get digestEmpty => 'Digest not available yet.';

  @override
  String digestLoadFailed(String error) {
    return 'Failed to load digest: $error';
  }

  @override
  String integrationsLoadFailed(String error) {
    return 'Failed to load integrations: $error';
  }

  @override
  String get refreshLabel => 'Refresh';

  @override
  String get chatSearchTooltip => 'Search in conversation';

  @override
  String get chatSearchHint => 'Search messages…';

  @override
  String get chatSearchNoResults => 'no results';

  @override
  String chatSearchResults(int count) {
    return '$count matches';
  }

  @override
  String get chatSearchClose => 'Close search';

  @override
  String get providerWizardTitleAdd => 'Add AI provider';

  @override
  String providerWizardTitleEdit(String id) {
    return 'Edit provider $id';
  }

  @override
  String get providerWizardStepService => 'Step 1 — choose an AI service';

  @override
  String get providerWizardStepDetail => 'Step 2 — fill in connection details';

  @override
  String get providerWizardServiceHelp =>
      'Pick the service you use. The official endpoint and default model fill in automatically.';

  @override
  String get providerWizardCustom => 'Other / Custom';

  @override
  String get providerWizardOllamaLocal => 'Ollama (local)';

  @override
  String get providerWizardTypeLabel => 'Provider type';

  @override
  String get providerWizardTypeHelp =>
      'Built-in types: openai_compat, anthropic, gemini, ollama_native, mock, etc.';

  @override
  String get providerWizardNameLabel => 'Provider name';

  @override
  String get providerWizardNameHelp =>
      'Lowercase letters, numbers, dashes. Example: openai-main.';

  @override
  String get providerWizardNameInvalid =>
      'Invalid name — use lowercase letters, numbers, dashes.';

  @override
  String get providerWizardBaseUrlLabel => 'Base URL';

  @override
  String get providerWizardBaseUrlHelp =>
      'Leave empty to use the service\'s official endpoint.';

  @override
  String providerWizardBaseUrlPreset(String url) {
    return 'Preset default: $url';
  }

  @override
  String get providerWizardModelLabel => 'Model';

  @override
  String get providerWizardModelHelp =>
      'Optional — falls back to the default model; changeable anytime.';

  @override
  String get providerWizardApiKeyLabel => 'API key';

  @override
  String get providerWizardApiKeyHelp =>
      'Stored safely in the daemon env file (permission 600) — never written to the config.';

  @override
  String get providerWizardEditKeyHint =>
      'Leave empty to keep the current API key.';

  @override
  String get providerWizardToggleKey => 'Show/hide API key';

  @override
  String get providerWizardKeyRequired =>
      'An API key is required for this service.';

  @override
  String get providerWizardEnabled => 'Enable provider';

  @override
  String get providerWizardTest => 'Test connection';

  @override
  String get providerWizardTesting => 'Testing…';

  @override
  String providerWizardTestOk(int models) {
    return 'Connection OK ($models models found).';
  }

  @override
  String get providerWizardTestOkNoModels => 'Connection OK.';

  @override
  String get providerWizardTestFail => 'Connection failed.';

  @override
  String get providerWizardRestartNote =>
      'After saving, restart the daemon to activate the provider.';

  @override
  String get providerWizardSave => 'Save provider';

  @override
  String get providerWizardCancel => 'Cancel';

  @override
  String get providerConfigSectionTitle =>
      'Provider configuration (config/agent.yaml)';

  @override
  String get providerConfigAdd => 'Add provider';

  @override
  String get providerConfigEmpty =>
      'No provider in config yet. Add one to get started.';

  @override
  String get providerConfigKeyOk => 'API key set';

  @override
  String get providerConfigKeyMissing => 'API key missing';

  @override
  String get providerConfigDefaultChip => 'default';

  @override
  String providerConfigDeleteConfirmTitle(String id) {
    return 'Delete provider $id?';
  }

  @override
  String get providerConfigDeleteConfirmBody =>
      'The entry is removed from the config. Revision history is kept and can be rolled back.';

  @override
  String get providerConfigDelete => 'Delete';

  @override
  String get providerConfigEditTooltip => 'Edit provider';

  @override
  String get providerConfigDeleteTooltip => 'Delete provider';

  @override
  String get providerSetDefaultTooltip => 'Make this the default provider';

  @override
  String providerDefaultSetOk(String id) {
    return '$id is now the default provider.';
  }

  @override
  String providerDefaultSetRestart(String id) {
    return '$id saved as the default provider. Restart the daemon to activate.';
  }

  @override
  String providerDefaultSetFailed(String error) {
    return 'Failed to set default provider: $error';
  }

  @override
  String get providerRevisionsTitle => 'Config revision history';

  @override
  String get providerRevisionsEmpty => 'No config revisions yet.';

  @override
  String get providerRollbackTooltip => 'Roll back to this revision';

  @override
  String providerRollbackConfirmTitle(int rev) {
    return 'Roll back to revision r$rev?';
  }

  @override
  String get providerRollbackConfirmBody =>
      'Config will return to that revision state as a new commit. History is preserved.';

  @override
  String get providerRollbackConfirmAction => 'Roll back';

  @override
  String providerRollbackOk(int rev, int newRev) {
    return 'Rollback to r$rev succeeded (new revision r$newRev).';
  }

  @override
  String providerRollbackRestart(int rev) {
    return 'Rollback to r$rev saved. Restart the daemon to activate.';
  }

  @override
  String providerRollbackFailed(String error) {
    return 'Rollback failed: $error';
  }

  @override
  String providerFallbackBanner(String from, String to, String error) {
    return '$from failed: $error — answer from $to (fallback).';
  }

  @override
  String get pickProviderModelTitle => 'Pick provider & model';

  @override
  String providerSwitched(String provider, String model) {
    return 'Provider/model changed: $provider · $model';
  }

  @override
  String get actionChangeModel => 'Change model';

  @override
  String get actionChangeProvider => 'Change provider';

  @override
  String get actionDownloadModel => 'Download model';

  @override
  String pullConfirmTitle(String model) {
    return 'Download model $model?';
  }

  @override
  String get pullConfirmBody => 'The model will be downloaded to local Ollama. This may take time and bandwidth.';

  @override
  String get pullConfirmAction => 'Download';

  @override
  String pullOk(String model) {
    return 'Model $model downloaded successfully.';
  }

  @override
  String pullFailed(String error) {
    return 'Model download failed: $error';
  }

  @override
  String providerConfigSaved(String id, int rev) {
    return 'Provider $id saved (revision r$rev). Restart the daemon to activate it.';
  }

  @override
  String providerConfigDeleted(String id) {
    return 'Provider $id removed from config. Restart the daemon to apply.';
  }

  @override
  String get providerConfigLoadFailed =>
      'Failed to load provider config (older daemon or config unavailable).';

  @override
  String get onboardingProviderTitle => 'Connect an AI provider';

  @override
  String get onboardingProviderBody =>
      'Tiko needs one AI provider to think. Add an API key (OpenAI, Anthropic, Gemini, Groq, etc.) or use a local Ollama model. You can skip this and set it up later in the Providers menu.';

  @override
  String get onboardingProviderSetup => 'Set up provider now';

  @override
  String get onboardingProviderSkip => 'Maybe later';

  @override
  String get mcpWizardTitleAdd => 'Add MCP server';

  @override
  String mcpWizardTitleEdit(String id) {
    return 'Edit MCP server $id';
  }

  @override
  String get mcpWizardHelp =>
      'MCP servers add external tools to Tiko. Pick a type: stdio (local program, e.g. npx) or http (remote endpoint). Secrets you type are stored in a 0600 env file, never in the config file.';

  @override
  String get mcpWizardTypeStdio => 'Local (stdio)';

  @override
  String get mcpWizardTypeHttp => 'Remote (HTTP)';

  @override
  String get mcpWizardIdLabel => 'Server name';

  @override
  String get mcpWizardIdHelp =>
      'lowercase letters, digits, dash/underscore (max 32)';

  @override
  String get mcpWizardIdInvalid =>
      'Server name must be lowercase/digits/dash, start with a letter (max 32 chars).';

  @override
  String get mcpWizardCommandLabel => 'Command';

  @override
  String get mcpWizardCommandHelp => 'Executable to spawn, e.g. npx or uvx';

  @override
  String get mcpWizardCommandRequired =>
      'Command is required for stdio servers.';

  @override
  String get mcpWizardArgsLabel => 'Arguments';

  @override
  String get mcpWizardArgsHelp => 'Arguments separated by spaces';

  @override
  String get mcpWizardUrlLabel => 'MCP endpoint URL';

  @override
  String get mcpWizardUrlHelp => 'Must be HTTP/HTTPS';

  @override
  String get mcpWizardUrlInvalid => 'URL must be a valid http(s):// address.';

  @override
  String get mcpWizardAllowLabel => 'Tool allowlist';

  @override
  String get mcpWizardAllowHelp =>
      'Tool names the server may use, comma separated — required';

  @override
  String get mcpWizardAllowRequired =>
      'Tool allowlist is required (at least one tool name).';

  @override
  String get mcpWizardRiskLabel => 'Risk level';

  @override
  String get mcpWizardRiskHelp =>
      'Minimum risk is medium — determines approval requirement';

  @override
  String get mcpWizardHeadersLabel => 'HTTP headers (optional)';

  @override
  String get mcpWizardHeadersHelp =>
      'One per line, format Name: value. Plaintext values are moved to the env file automatically.';

  @override
  String get mcpWizardEnvLabel => 'Env vars (optional)';

  @override
  String get mcpWizardEnvHelp =>
      'One per line, format NAME: value. Plaintext values are moved to the env file automatically.';

  @override
  String get mcpWizardEnabled => 'Server enabled';

  @override
  String get mcpWizardRestartNote =>
      'Config is validated + versioned on save (rollback supported). Restart the daemon to load the MCP server.';

  @override
  String mcpConfigTitle(int count, int max) {
    return 'MCP servers — config ($count/$max)';
  }

  @override
  String get mcpConfigAdd => 'Add server';

  @override
  String get mcpConfigEmpty =>
      'No MCP servers in config yet. Click \"Add server\" to add one without editing YAML.';

  @override
  String get mcpConfigLoadFailed =>
      'Failed to load MCP config (old daemon or config unavailable).';

  @override
  String mcpConfigSaved(String id, int rev) {
    return 'MCP server $id saved (revision r$rev). Restart the daemon to load it.';
  }

  @override
  String mcpConfigSaveFailed(String error) {
    return 'Failed to save: $error';
  }

  @override
  String mcpConfigDeleteTitle(String id) {
    return 'Delete MCP server $id?';
  }

  @override
  String mcpConfigDeleteBody(String id) {
    return 'The entry is removed from config. Revision history is kept and can be rolled back.';
  }

  @override
  String get mcpConfigDeleteAction => 'Delete';

  @override
  String mcpConfigDeleted(String id) {
    return 'MCP server $id removed from config. Restart the daemon to apply.';
  }

  @override
  String mcpConfigToggled(String id, String state) {
    return 'MCP server $id $state. Restart the daemon to apply.';
  }

  @override
  String get mcpConfigEdit => 'Edit MCP server';

  @override
  String mcpToolsLoaded(int count) {
    return '$count tools loaded';
  }

  @override
  String mcpAllowSummary(int count) {
    return 'allow $count tools';
  }

  @override
  String get toolsToggleHint => 'On/off switches apply immediately';

  @override
  String toolToggled(String name, String state) {
    return 'Tool $name $state.';
  }

  @override
  String toolToggleFailed(String error) {
    return 'Failed to toggle tool: $error';
  }

  @override
  String get stateOn => 'enabled';

  @override
  String get stateOff => 'disabled';

  @override
  String get channelsSetupEditableBody =>
      'Tap the configure icon on a channel to fill its credentials — stored securely in the daemon (gateway.env, 0600) and applied after restart.';

  @override
  String get channelConfigure => 'Configure channel credentials';

  @override
  String channelEnvProgress(int set, int total) {
    return '$set/$total credentials set';
  }

  @override
  String channelEnvSetName(String name) {
    return '$name set';
  }

  @override
  String channelEnvSetUnsetName(String name) {
    return '$name not set';
  }

  @override
  String channelEnvTitle(String channel) {
    return 'Channel credentials: $channel';
  }

  @override
  String get channelEnvHelp =>
      'Fill the variables this channel needs. Leave blank to keep existing values — secrets are stored in the daemon and never sent back to the app.';

  @override
  String get channelEnvAlreadySet => 'Already set in daemon';

  @override
  String get channelEnvNothingToSave => 'Nothing new to save';

  @override
  String channelEnvSaveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String channelEnvSaved(String channel) {
    return '$channel credentials saved. Restart the daemon to apply.';
  }

  @override
  String get channelEnvSave => 'Save';

  @override
  String get backupTitle => 'Backup & export';

  @override
  String get backupHelp =>
      'Create a snapshot of your settings (config YAML + revision history + channel env names) into the daemon data folder.';

  @override
  String get backupButton => 'Create backup now';

  @override
  String backupCreated(String path) {
    return 'Backup created: $path';
  }

  @override
  String backupFailed(String error) {
    return 'Backup failed: $error';
  }

  @override
  String backupListTitle(int count) {
    return 'Available backups ($count)';
  }

  @override
  String get backupExcludedNote => 'Secret values are never included';

  @override
  String get providerReloadTooltip => 'Reload providers without restart';

  @override
  String providerReloaded(int count) {
    return '$count providers applied without restart';
  }

  @override
  String providerReloadFailed(String error) {
    return 'Hot-reload failed: $error';
  }

  @override
  String providerConfigSavedHot(String id) {
    return 'Provider $id saved and active immediately';
  }

  @override
  String providerConfigDeletedHot(String id) {
    return 'Provider $id removed and applied immediately';
  }

  @override
  String get navRouteTeams => 'Bot teams';

  @override
  String get navRouteResearch => 'Research';

  @override
  String get researchTitle => 'Automated research';

  @override
  String researchSubtitle(int count) {
    return '$count runs recorded';
  }

  @override
  String get researchEmpty =>
      'No research runs yet. Start your first research.';

  @override
  String get researchEmptyLoading => 'Loading research runs…';

  @override
  String get researchStartTitle => 'Start new research';

  @override
  String get researchStartButton => 'Start research';

  @override
  String get researchQuestionLabel => 'Research question';

  @override
  String get researchQuestionHint =>
      'e.g. Compare cheapest AI providers for a CS chatbot';

  @override
  String get researchConcurrencyLabel => 'Concurrency (1–4)';

  @override
  String researchStarted(String runId) {
    return 'Research started: $runId';
  }

  @override
  String researchStartFailed(String error) {
    return 'Failed to start research: $error';
  }

  @override
  String researchDetailTitle(String runId) {
    return 'Run $runId details';
  }

  @override
  String get researchNoReport => 'Report not available for this run yet.';

  @override
  String researchRunStats(int tokens, int toolCalls) {
    return '$tokens tokens · $toolCalls tool calls';
  }

  @override
  String get teamsTitle => 'Bot teams';

  @override
  String teamsSubtitle(int count) {
    return '$count teams registered';
  }

  @override
  String get teamsEmpty => 'No bot teams yet. Create your first team.';

  @override
  String get teamsEmptyLoading => 'Loading bot teams…';

  @override
  String get teamsCreateTitle => 'Create new team';

  @override
  String teamsEditTitle(String id) {
    return 'Edit team $id';
  }

  @override
  String get teamsCreateButton => 'Create team';

  @override
  String get teamsIdLabel => 'Team ID (lowercase, numbers, -)';

  @override
  String get teamsNameLabel => 'Team name';

  @override
  String get teamsDescriptionLabel => 'Description';

  @override
  String get teamsMembersLabel => 'Members — one per line: id: prompt';

  @override
  String teamsMemberCount(int count) {
    return '$count members';
  }

  @override
  String teamsRunTitle(String name) {
    return 'Run team $name';
  }

  @override
  String get teamsGoalLabel => 'Team goal';

  @override
  String get teamsVerifyLabel => 'Verify command (optional)';

  @override
  String get teamsConcurrencyLabel => 'Concurrency (1–8)';

  @override
  String get teamsRunButton => 'Run';

  @override
  String teamsRunStarted(String runId) {
    return 'Team run started: $runId';
  }

  @override
  String teamsRunFailed(String error) {
    return 'Failed to run team: $error';
  }

  @override
  String teamsDeleteTitle(String id) {
    return 'Delete team $id?';
  }

  @override
  String teamsDeleteConfirm(String name) {
    return 'Team \"$name\" will be permanently deleted.';
  }

  @override
  String teamsDeleted(String id) {
    return 'Team $id deleted';
  }

  @override
  String teamsDeleteFailed(String id) {
    return 'Failed to delete team $id';
  }

  @override
  String teamsSaved(String id) {
    return 'Team $id saved';
  }

  @override
  String teamsSaveFailed(String error) {
    return 'Failed to save team: $error';
  }

  @override
  String get estopCardTitle => 'Emergency stop';

  @override
  String get estopEngaged => 'ESTOP ENGAGED — new turns paused';

  @override
  String get estopReleased => 'Runtime running normally';

  @override
  String get estopEngageButton => 'Engage ESTOP';

  @override
  String get estopReleaseButton => 'Release ESTOP';

  @override
  String get estopEngageTitle => 'Engage ESTOP?';

  @override
  String get estopReleaseTitle => 'Release ESTOP?';

  @override
  String get estopReleaseConfirm =>
      'The runtime will accept new turns again. In-flight turns are never killed.';

  @override
  String get estopReasonHint => 'Reason (optional)';

  @override
  String estopReasonLabel(String reason) {
    return 'Reason: $reason';
  }

  @override
  String get estopEngagedAtLabel => 'Engaged at';

  @override
  String get estopToggled => 'ESTOP status updated';

  @override
  String get estopToggleFailed => 'Failed to update ESTOP';

  @override
  String get insightsCardTitle => 'Usage insights';

  @override
  String insightsDaysLabel(int days) {
    return '$days days';
  }

  @override
  String get insightsNoData => 'No usage data yet.';

  @override
  String insightsOverviewLine(
    int turns,
    int tokens,
    int toolCalls,
    String cost,
  ) {
    return '$turns turns · $tokens tokens · $toolCalls tool calls · \$$cost';
  }

  @override
  String insightsSuccessRateLine(String rate) {
    return 'Success rate: $rate%';
  }

  @override
  String get insightsTopModelsTitle => 'Top models';

  @override
  String insightsModelTokensLine(int tokens) {
    return '$tokens tokens';
  }

  @override
  String get surfaceCatalogsTitle => 'A2UI component catalogs';

  @override
  String surfaceCatalogComponents(int count) {
    return '$count components allowed';
  }

  @override
  String get compactSessionAction => 'Compact (summarize context)';

  @override
  String compactSessionDone(String message) {
    return 'Compaction finished: $message';
  }

  @override
  String compactSessionFailed(String error) {
    return 'Compaction failed: $error';
  }

  @override
  String get slashHelpTooltip => 'Available slash commands';

  @override
  String get slashHelpTitle => 'Slash commands';

  @override
  String get slashHelpIntro =>
      'Type the commands below directly in the chat input — processed by the runtime.';

  @override
  String get slashHelpBtw =>
      'Ask a quick question without disturbing the active session.';

  @override
  String get slashHelpCompact => 'Summarize session context to save tokens.';

  @override
  String get slashHelpPlan => 'Draft a work plan for a task.';

  @override
  String get slashHelpInsights => 'Usage report (days, default 30).';

  @override
  String get slashHelpPause => 'Pause new turns (ESTOP).';

  @override
  String get slashHelpResume => 'Resume the runtime after a pause.';

  @override
  String get slashHelpFast => 'Switch to a fast provider.';

  @override
  String get slashHelpReasoning => 'Set the reasoning mode.';

  @override
  String get slashHelpFeedback => 'Give feedback on the last turn.';

  @override
  String get editAction => 'Edit';

  @override
  String get backupRestoreButton => 'Restore';

  @override
  String get backupRestoreTitle => 'Restore config from backup';

  @override
  String get backupRestoreEmpty =>
      'No saved backups yet. Create a backup first.';

  @override
  String backupRestored(String name, String revision) {
    return 'Config restored from $name (revision $revision)';
  }

  @override
  String backupRestoreListFailed(String error) {
    return 'Failed to load backup list: $error';
  }

  @override
  String get backupRestoreNote =>
      'Restore overwrites the config YAML; env secrets unchanged';

  @override
  String get backupDataButton => 'Backup data';

  @override
  String backupDataLabel(Object name) {
    return '$name (data)';
  }

  @override
  String get backupRestoreSectionsHint =>
      'Pick sections to restore (empty = all):';

  @override
  String get backupDownloadTooltip => 'Download snapshot to device';

  @override
  String backupDownloaded(String path) {
    return 'Snapshot downloaded: $path';
  }

  @override
  String backupDownloadFailed(String error) {
    return 'Snapshot download failed: $error';
  }

  @override
  String get a2uiSurfaceManage => 'Manage';

  @override
  String get a2uiDeleteSurfaceTitle => 'Delete surface?';

  @override
  String a2uiDeleteSurfaceBody(String id) {
    return '$id will be removed from this page.';
  }

  @override
  String get fileCopied => 'File copied';

  @override
  String get artifactTabPreview => 'Preview';

  @override
  String get artifactTabCode => 'Code';

  @override
  String get artifactTabDiff => 'Diff';

  @override
  String get artifactBinaryPreview =>
      '(Binary file — text preview unavailable)';

  @override
  String get artifactImageNotLoaded => '(Image not loaded...)';

  @override
  String get artifactTruncated => '… (truncated at server limit)';

  @override
  String get artifactNoBakVersion => 'No `.bak` version to compare.';

  @override
  String get artifactDiffTruncated => '… diff truncated at server limit';

  @override
  String deliveryStateLabel(String state) {
    return 'delivery $state';
  }

  @override
  String get runNow => 'Run now';

  @override
  String noteNotFound(String path) {
    return 'Note not found: $path';
  }

  @override
  String get hookTypeWebhook => 'Webhook';

  @override
  String get hookTypeScript => 'Script';

  @override
  String get memoryLayerImportance => 'Importance';

  @override
  String get memoryLayerEpisodic => 'episodic';

  @override
  String get memoryLayerSemantic => 'semantic';

  @override
  String get memoryLayerProcedural => 'procedural';

  @override
  String get retentionPolicyTitle => 'Retention policy (anti-churn)';

  @override
  String get resetAll => 'Reset all';

  @override
  String get unavailableLegacyDaemon => 'Unavailable (old daemon?)';

  @override
  String get scan => 'Scan';

  @override
  String get workOn => 'Work on';

  @override
  String get stopTurn => 'Stop';

  @override
  String get securitySectionSafety => 'Safety';

  @override
  String get securitySectionTokenAnomaly => 'Token anomaly (E1)';

  @override
  String get securitySectionPluginConsent => 'Plugin & consent';

  @override
  String get securitySectionGuardRate => 'Guard & rate';

  @override
  String skillsToolPermissionTitle(String slug) {
    return 'Tool permissions — $slug';
  }

  @override
  String get skillsToolPermissions => 'Tool permissions';

  @override
  String get edit => 'Edit';

  @override
  String get skillsNoCustomPermissions =>
      'No custom tool permissions — the skill uses generally available tools.';

  @override
  String smartHomeCapabilities(String capabilities) {
    return 'capabilities: $capabilities';
  }

  @override
  String get toolHookDeleteTitle => 'Delete tool hook?';

  @override
  String toolHookDeleteBody(int index) {
    return 'Tool hook rule #$index will be deleted permanently.';
  }

  @override
  String toolHookDeleted(int index) {
    return 'Tool hook #$index deleted';
  }

  @override
  String toolHookDeleteFailed(int index, String error) {
    return 'Failed to delete tool hook #$index: $error';
  }

  @override
  String toolHookSaveFailed(String error) {
    return 'Failed to save tool hook: $error';
  }

  @override
  String get toolHookEmpty => 'No tool hooks yet';

  @override
  String get hookPhasePre => 'Pre';

  @override
  String get hookPhasePost => 'Post';

  @override
  String urlCopied(String url) {
    return 'URL copied: $url';
  }

  @override
  String routingDefaultProvider(String provider) {
    return 'default: $provider';
  }

  @override
  String routingTierMapping(String tier, String provider) {
    return 'tier $tier → $provider';
  }

  @override
  String providerDefaultLabel(String id) {
    return 'default ($id)';
  }

  @override
  String get providerDefaultTag => 'default';

  @override
  String toolHookAdded(String tool) {
    return 'Tool hook $tool added';
  }

  @override
  String toolHookUpdated(int index) {
    return 'Tool hook #$index updated';
  }

  @override
  String get toolHookAddTitle => 'Add tool hook';

  @override
  String toolHookEditTitle(String tool) {
    return 'Edit tool hook $tool';
  }

  @override
  String get toolHookToolLabel => 'Tool';

  @override
  String get toolHookToolHint => 'shell, execute_code, or *';

  @override
  String get toolHookScriptPathLabel => 'Script path';

  @override
  String get toolHookScriptPathHint => 'hooks/deny-rm.sh';

  @override
  String get toolHookScriptPathHelper =>
      'Workspace-relative path, without ../ or ~';

  @override
  String get toolHookTimeoutLabel => 'Timeout (seconds)';

  @override
  String get toolHookEnvLabel => 'Env (optional)';

  @override
  String get toolHookEnvHint => 'MODE=strict';

  @override
  String get toolHookEmptyDescription =>
      'Pre/post hook rules run scripts before/after tool use — e.g. block `rm -rf` in pre phase (exit 2).';

  @override
  String get toolHookErrToolRequired => 'Tool name is required (or * for all)';

  @override
  String get toolHookErrScriptRequired => 'Script path is required';

  @override
  String get toolHookErrScriptRelative =>
      'Script must be a workspace-relative path (no ../ ~)';

  @override
  String get toolHookErrTimeout => 'Timeout 1-120 seconds';

  @override
  String get toolHookErrEnvFormat => 'Env must be KEY=VALUE, one per line';

  @override
  String get toolHookPreBehavior =>
      'Exit 2 = tool call rejected; other errors fail open.';

  @override
  String get toolHookPostBehavior =>
      'Observational — does not change tool results.';

  @override
  String a2uiSurfaceHeader(int count) {
    return 'Agent dynamic UI (A2UI) · $count surface(s)';
  }

  @override
  String get a2uiSurfaceRefreshTooltip => 'Reload A2UI surfaces';

  @override
  String get artifactDownloadTooltip => 'Download file';

  @override
  String get artifactPublishTooltip => 'Publish artifact (share)';

  @override
  String auditEntryError(Object error) {
    return 'error: $error';
  }

  @override
  String get missionActionFailed => 'Action failed — see daemon logs';

  @override
  String missionAutopilotStatus(
    String state,
    String scans,
    String proposed,
    String skipped,
  ) {
    return 'Autopilot: $state — scans $scans, proposed $proposed, skipped $skipped';
  }

  @override
  String get missionAutopilotInactive => 'inactive';

  @override
  String get missionAutopilotPaused => 'paused';

  @override
  String get missionAutopilotActive => 'active';

  @override
  String get missionResume => 'Resume';

  @override
  String get missionPause => 'Pause';

  @override
  String get missionAutopilotResumedToast => 'Autopilot resumed';

  @override
  String get missionAutopilotPausedToast => 'Autopilot paused';

  @override
  String get retentionPolicyResetToast => 'Retention policy reset';

  @override
  String get retentionEmpty => 'No entries — no signals throttled yet.';

  @override
  String retentionEntryAdded(String key, String added) {
    return '$key — added $added';
  }

  @override
  String get retentionEntryEscalated => ' (escalated)';

  @override
  String get retentionResetEntryTooltip => 'Reset this entry';

  @override
  String get retentionEntryResetToast => 'Entry reset';

  @override
  String get missionCardsTitle => 'Mission cards';

  @override
  String get missionBoardNoSnapshot => 'No snapshot yet — press reload.';

  @override
  String get missionBoardNoCards =>
      'No mission cards yet. Run a scan or enable autopilot.';

  @override
  String get missionExecuteToast =>
      'Mission execution started — watch the card';

  @override
  String get missionTitlePrefix => 'Mission: ';

  @override
  String get skillsToolNameFieldLabel => 'Tool names (comma separated)';

  @override
  String get skillsToolNameFieldHint => 'shell, browser_open, memory_search';

  @override
  String smartHomeStateLabel(String state) {
    return 'state: $state';
  }

  @override
  String get smartHomeOnline => 'online';

  @override
  String get smartHomeOffline => 'offline';

  @override
  String providerDefaultItem(String id) {
    return 'default ($id)';
  }

  @override
  String providerDefaultSuffix(String id) {
    return '$id (default)';
  }

  @override
  String get highContrastTitle => 'High contrast';

  @override
  String get highContrastSubtitle =>
      'Strengthen borders and secondary text for readability';

  @override
  String get uiuxPaletteHint => 'Command palette (Ctrl+K / Cmd+K)';

  @override
  String get uiuxStudioOpen => 'Open UI Studio';

  @override
  String get uiuxStudioTitle => 'UI Studio';

  @override
  String get uiuxStudioSubtitle =>
      'Theme token & component gallery, plus display density';

  @override
  String get uiuxDensityTitle => 'Display density';

  @override
  String get uiuxDensityComfortable => 'Comfortable';

  @override
  String get uiuxDensityCompact => 'Compact';

  @override
  String get uiuxDensityHint =>
      'Compact shrinks controls for dense workspaces.';

  @override
  String get uiuxSectionTokens => 'Colors & tokens';

  @override
  String get uiuxSectionTypography => 'Typography';

  @override
  String get uiuxSectionComponents => 'Components';

  @override
  String get uiuxSectionBehavior => 'Behavior';

  @override
  String uiuxAlwaysAllowSession(String tool) {
    return 'Always allow \"$tool\" this session';
  }

  @override
  String uiuxSessionAllowApplied(String tool) {
    return '\"$tool\" will be auto-approved this session';
  }

  @override
  String get uiuxApprovalKeysHint =>
      'Keyboard: Y approve · N deny (top request)';

  @override
  String get swarmBoardTitle => 'Swarm board';

  @override
  String swarmBoardSubtitle(int count) {
    return '$count runs recorded';
  }

  @override
  String get swarmBoardEmpty =>
      'No swarm runs yet. Run a bot team to get started.';

  @override
  String get swarmBoardEmptyLoading => 'Loading swarm board…';

  @override
  String swarmBoardNodeCount(int count) {
    return '$count nodes';
  }

  @override
  String get mcpMarketTitle => 'MCP Marketplace';

  @override
  String get mcpMarketSubtitle =>
      'Search and install MCP servers from the official registry';

  @override
  String get mcpMarketSearchLabel => 'Search keyword';

  @override
  String get mcpMarketSearchButton => 'Search';

  @override
  String get mcpMarketEmpty => 'Search for MCP servers to get started.';

  @override
  String get mcpMarketNoResult => 'No matching MCP servers.';

  @override
  String get mcpMarketPreviewShort => 'Preview';

  @override
  String mcpMarketPreviewTitle(String name) {
    return 'Preview $name';
  }

  @override
  String get mcpMarketAllowLabel =>
      'Tool allowlist (comma-separated, required)';

  @override
  String get mcpMarketRiskLabel => 'Risk level';

  @override
  String get mcpMarketPreviewButton => 'Preview config';

  @override
  String get mcpMarketAllowRequired => 'Tool allowlist is required.';

  @override
  String mcpMarketPreviewFailed(String error) {
    return 'Preview failed: $error';
  }

  @override
  String mcpMarketInstallTitle(String id) {
    return 'Install $id';
  }

  @override
  String get mcpMarketInstallButton => 'Install';

  @override
  String mcpMarketInstalled(String id) {
    return 'Server $id installed.';
  }

  @override
  String mcpMarketInstallFailed(String id, String error) {
    return 'Failed to install $id: $error';
  }

  @override
  String get navRouteSwarm => 'Swarm board';

  @override
  String get navRouteMcpMarketplace => 'MCP Marketplace';

  @override
  String get plansSectionTitle => 'Plans awaiting approval';

  @override
  String get plansEmpty => 'No plans awaiting approval.';

  @override
  String get planApprove => 'Approve plan';

  @override
  String get planReject => 'Reject plan';

  @override
  String planStale(String id) {
    return 'Plan $id not found or already decided.';
  }

  @override
  String planDecisionFailed(String error) {
    return 'Failed to send plan decision: $error';
  }

  @override
  String get autonomyCardTitle => 'Autonomy status';

  @override
  String get autonomyProfileLabel => 'Profile';

  @override
  String get autonomyGodmodeLabel => 'Godmode';

  @override
  String get autonomyPermissionModeLabel => 'Permission mode';

  @override
  String get autonomyReportChannelLabel => 'Report channel';

  @override
  String get autonomyActive => 'active';

  @override
  String get autonomyOff => 'off';

  @override
  String get missionReportsTitle => 'Recent autonomous reports';

  @override
  String missionReportItem(String at) {
    return 'Autonomous report received at $at';
  }

  @override
  String get onboardingFirstMessage => 'Send first message';

  @override
  String get onboardingIntroPrompt =>
      'Hi! Introduce yourself and briefly explain what you can do for me.';

  @override
  String get onboardingProviderDemo =>
      'Skip — try without an API key (demo mode)';

  @override
  String get starterDemoNoKey =>
      'Run demo mode without an API key — show me examples of what you can do.';

  @override
  String get starterWebPrompt =>
      'Search the web for the latest AI news, then summarize in 5 points.';

  @override
  String get starterMemoryPrompt =>
      'What do you remember from our previous conversation?';

  @override
  String get starterSchedulePrompt =>
      'Create a daily 09:00 reminder to check my email.';

  @override
  String get starterCapabilitiesPrompt =>
      'What can you do? Give me 5 short examples.';

  @override
  String get attachWorkspaceTitle => 'Attach a file from the workspace';

  @override
  String get attachWorkspaceHint =>
      'Type a path prefix to search, then pick a file (inserted as @file:)';

  @override
  String get attachWorkspaceEmpty => 'No matching files';

  @override
  String get starterCardTitle => 'Start here';

  @override
  String get starterCardBody =>
      'Three quick steps: start chatting, connect an AI provider, or learn the shortcuts.';

  @override
  String get starterCardChat => 'Open Chat';

  @override
  String get starterCardProvider => 'Connect an AI provider';

  @override
  String get starterCardHelp => 'Shortcuts & help';

  @override
  String get starterCardDismiss => 'Don\'t show again';

  @override
  String get openLogs => 'Open logs';

  @override
  String get tooltipAutonomyProfile =>
      'Autonomy profile: autopilot runs missions automatically; off means every risky action asks for your approval.';

  @override
  String get tooltipAutonomyGodmode =>
      'Godmode skips approval for all tools — for isolated environments only.';

  @override
  String get tooltipAutonomyPermissionMode =>
      'The currently effective permission mode (auto/guided/ask/deny).';

  @override
  String get tooltipAutonomyReportChannel =>
      'Destination channel for autonomous mission reports.';

  @override
  String get tooltipMissionReports =>
      'Latest autonomous mission results; full content is available in Events and logs.';

  @override
  String get navRouteLessons => 'Lessons';

  @override
  String get lessonsPageTitle => 'Pelajaran refleksi';

  @override
  String get lessonsSubtitle =>
      'Pelajaran dari loop refleksi; distilasi menjadi draft skill (docs/77).';

  @override
  String get lessonsEmpty =>
      'Belum ada pelajaran refleksi (butuh sesi interaksi).';

  @override
  String get lessonsError => 'Gagal memuat pelajaran';

  @override
  String get lessonsDistillButton => 'Distilasi ke skill';

  @override
  String get lessonsDistilling => 'Mendistilasi…';

  @override
  String lessonsItemLine(String id, String kind, int count) {
    return '$id [$kind] diperkuat ${count}x';
  }

  @override
  String lessonsDistillDone(String summary) {
    return 'Distilasi selesai: $summary';
  }

  @override
  String insightsCacheHitRateLine(String rate) {
    return 'Cache prompt: hit-rate $rate%';
  }

  @override
  String insightsToolCacheLine(int hits, int misses, int entries) {
    return 'Cache tool: $hits hit · $misses miss · $entries entri';
  }

  @override
  String get taskAddTitle => 'Add task';

  @override
  String get taskTitle => 'Title';

  @override
  String get taskAdded => 'Task added';

  @override
  String get taskClaim => 'Claim';

  @override
  String get taskClaimed => 'Task claimed';

  @override
  String get taskCompleteTitle => 'Complete task';

  @override
  String get taskFailTitle => 'Fail task';

  @override
  String get taskResultOptional => 'Result (optional)';

  @override
  String get taskUpdated => 'Task updated';

  @override
  String get taskDeleteTitle => 'Delete task?';

  @override
  String get taskDeleteTooltip => 'Delete task';

  @override
  String get taskDeleted => 'Task deleted';

  @override
  String get navRouteGovernance => 'AI governance';

  @override
  String get governanceTitle => 'AI governance';

  @override
  String get governanceSubtitleEmpty => 'No governance snapshot.';

  @override
  String get governanceEmpty => 'Governance snapshot has not been loaded.';

  @override
  String governanceSubtitle(int risks, int incidents, int evaluations) {
    return '$risks risks · $incidents open incidents · $evaluations evaluations';
  }

  @override
  String get governanceInitialize => 'Initialize draft';

  @override
  String get governanceInitializeHint =>
      'Create draft artifacts without overwriting existing data.';

  @override
  String get governanceInitialized => 'Governance draft initialized.';

  @override
  String get governancePolicy => 'Draft policy';

  @override
  String governancePolicyLine(String compliance, String automated) {
    return 'Compliance: $compliance · automated deletion: $automated';
  }

  @override
  String get governanceMonitoringPartial =>
      'Production monitoring is not active; governance remains draft.';

  @override
  String governanceEstop(String status) {
    return 'ESTOP: $status';
  }

  @override
  String get governanceRisks => 'Risk register';

  @override
  String governanceRiskSummary(int count, int high) {
    return '$count risks · $high high open';
  }

  @override
  String governanceRiskLine(
    String likelihood,
    String impact,
    String status,
    String owner,
  ) {
    return '$likelihood/$impact · $status · $owner';
  }

  @override
  String get governanceNoRisks => 'No risks.';

  @override
  String get governanceSystems => 'System inventory';

  @override
  String governanceSystemSummary(int count) {
    return '$count systems';
  }

  @override
  String governanceSystemLine(String riskTier, String status, String models) {
    return '$riskTier · $status · $models models';
  }

  @override
  String get governanceNoSystems => 'No systems.';

  @override
  String get governanceIncidents => 'Incidents';

  @override
  String get governanceCreateIncident => 'Record incident';

  @override
  String get governanceResolveIncident => 'Resolve incident';

  @override
  String get governanceNoIncidents => 'No incidents.';

  @override
  String get governanceType => 'Type';

  @override
  String get governanceSeverity => 'Severity';

  @override
  String get governanceSummaryLabel => 'Summary';

  @override
  String get governanceActor => 'Actor';

  @override
  String get governanceEngageEstop => 'Engage ESTOP';

  @override
  String get governanceResolution => 'Resolution';

  @override
  String get governanceRequired => 'This field is required.';

  @override
  String get governanceIncidentCreated => 'Incident recorded.';

  @override
  String get governanceIncidentResolved => 'Incident resolved.';

  @override
  String get governanceEvaluations => 'Evaluations';

  @override
  String get governanceRecordEvaluation => 'Record evaluation';

  @override
  String get governanceNoEvaluations => 'No evaluations.';

  @override
  String get governanceSuite => 'Suite';

  @override
  String get governanceStatus => 'Status';

  @override
  String get governanceScore => 'Score';

  @override
  String get governanceBaselineScore => 'Baseline score';

  @override
  String get governanceNotes => 'Notes';

  @override
  String get governanceInvalidNumber => 'Enter a valid number.';

  @override
  String governanceEvaluationLine(String score, String baseline) {
    return 'Score $score/$baseline';
  }

  @override
  String get governanceEvaluationRecorded => 'Evaluation recorded.';

  @override
  String get voiceProviderCatalogTitle => 'Daemon TTS providers';

  @override
  String get voiceProviderCatalogHint =>
      'The active provider is selected by voice.tts_provider in the daemon config and applies after restart.';

  @override
  String get voiceProviderUnavailable =>
      'The daemon TTS catalog is unavailable. Enable voice.* or use local TTS.';

  @override
  String get navRouteDeviceAuth => 'Device authentication';

  @override
  String get deviceAuthTitle => 'Device authentication';

  @override
  String get deviceAuthSubtitle =>
      'Verify ownership of the device private key (proof-of-possession).';

  @override
  String get deviceAuthHint =>
      'Flutter does not extract the private key. Create the nonce signature outside Flutter with the client key, then paste the base64 signature here.';

  @override
  String get deviceAuthDeviceId => 'Device ID';

  @override
  String get deviceAuthRequestChallenge => 'Request challenge';

  @override
  String get deviceAuthNonce => 'Nonce';

  @override
  String get deviceAuthExpires => 'Expires';

  @override
  String get deviceAuthSignature => 'Base64 signature';

  @override
  String get deviceAuthVerify => 'Verify proof';

  @override
  String get deviceAuthSuccess =>
      'Proof accepted. The session token is kept only in this page memory.';

  @override
  String get deviceAuthToken => 'Session token (do not share)';

  @override
  String get deviceAuthCopyToken => 'Copy token';

  @override
  String get tlsMobileconfigDialogTitle => 'Download client iOS profile?';

  @override
  String get tlsMobileconfigDialogWarning =>
      'The profile contains the root CA and client identity (private key). Save the file only on trusted devices.';

  @override
  String get tlsMobileconfigConfirm => 'Download profile';

  @override
  String get tlsMobileconfigButton => 'iOS profile + client certificate';

  @override
  String get tlsMobileconfigPreparing => 'Preparing...';

  @override
  String get tlsMobileconfigDownloadStarted => 'iOS profile download started.';

  @override
  String get tlsMobileconfigSaved => 'iOS profile saved.';

  @override
  String get tlsMobileconfigError =>
      'Failed to issue the iOS profile. Check the connection and TLS configuration.';

  @override
  String get smartHomeAutomationsTitle => 'Device automations';

  @override
  String get smartHomeAutomationsSubtitle => 'Device automation rules';

  @override
  String get smartHomeAutomationsEmpty => 'No device automations yet.';

  @override
  String get smartHomeAutomationCreate => 'Add automation';

  @override
  String get smartHomeAutomationEdit => 'Edit automation';

  @override
  String get smartHomeAutomationName => 'Rule name';

  @override
  String get smartHomeAutomationTrigger => 'Trigger';

  @override
  String get smartHomeAutomationAction => 'Action';

  @override
  String get smartHomeAutomationDevice => 'Device';

  @override
  String get smartHomeAutomationCondition => 'Condition (JSON)';

  @override
  String get smartHomeAutomationConfig => 'Action configuration (JSON)';

  @override
  String get smartHomeAutomationCron => 'Cron for schedule trigger';

  @override
  String get smartHomeAutomationTimezone => 'Timezone';

  @override
  String get smartHomeAutomationEnabled => 'Enabled';

  @override
  String get smartHomeAutomationRun => 'Run';

  @override
  String get smartHomeAutomationCreated => 'Automation created.';

  @override
  String get smartHomeAutomationUpdated => 'Automation updated.';

  @override
  String get smartHomeAutomationDeleted => 'Automation deleted.';

  @override
  String get smartHomeAutomationRunStarted => 'Automation started.';

  @override
  String get smartHomeAutomationInvalidJson => 'Invalid JSON.';

  @override
  String get smartHomeAutomationTriggerDevice => 'Device change';

  @override
  String get smartHomeAutomationTriggerSchedule => 'Cron schedule';

  @override
  String get smartHomeAutomationActionNotify => 'Send message';

  @override
  String get smartHomeAutomationActionAi => 'Run AI';

  @override
  String get smartHomeAutomationActionDevice => 'Control device';

  @override
  String get smartHomeAutomationRunsTitle => 'Run history';

  @override
  String get smartHomeAutomationNoRuns => 'No runs yet.';

  @override
  String get smartHomeDeviceDetails => 'Device details';

  @override
  String get smartHomeDeviceSettings => 'Command settings';

  @override
  String get smartHomeDeviceTurnOn => 'Turn on';

  @override
  String get smartHomeDeviceTurnOff => 'Turn off';

  @override
  String get smartHomeDeviceNoQuickControl =>
      'Use command settings for this device.';

  @override
  String get smartHomeDeviceState => 'State';

  @override
  String get smartHomeRealtime => 'Real-time';

  @override
  String get smartHomeRealtimeConnected => 'Connected';

  @override
  String get smartHomeRealtimeReconnecting => 'Reconnecting';

  @override
  String get smartHomeAutomationFormHint =>
      'Edit condition and command as JSON. device_id, state, and event placeholders are supported in messages/prompts.';

  @override
  String get smartHomeAutomationProvider => 'Provider';
}
