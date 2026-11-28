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
}
