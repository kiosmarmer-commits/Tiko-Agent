import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_id.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('id'),
  ];

  /// No description provided for @daemonUnreachable.
  ///
  /// In id, this message translates to:
  /// **'Daemon tidak terjangkau'**
  String get daemonUnreachable;

  /// No description provided for @daemonUnreachableHint.
  ///
  /// In id, this message translates to:
  /// **'Periksa daemon agentd atau pengaturan koneksi, lalu coba lagi.'**
  String get daemonUnreachableHint;

  /// No description provided for @checkConnection.
  ///
  /// In id, this message translates to:
  /// **'Periksa koneksi'**
  String get checkConnection;

  /// No description provided for @startConversation.
  ///
  /// In id, this message translates to:
  /// **'Mulai percakapan dengan Tiko'**
  String get startConversation;

  /// No description provided for @riskyToolApproval.
  ///
  /// In id, this message translates to:
  /// **'Tool berisiko akan meminta approval Anda'**
  String get riskyToolApproval;

  /// No description provided for @tryStartHere.
  ///
  /// In id, this message translates to:
  /// **'Coba mulai dari sini'**
  String get tryStartHere;

  /// No description provided for @starterSummarizeWorkspace.
  ///
  /// In id, this message translates to:
  /// **'Ringkas workspace saya'**
  String get starterSummarizeWorkspace;

  /// No description provided for @starterUnderstandProject.
  ///
  /// In id, this message translates to:
  /// **'Bantu saya memahami project ini'**
  String get starterUnderstandProject;

  /// No description provided for @starterAgentStatus.
  ///
  /// In id, this message translates to:
  /// **'Tampilkan status agent'**
  String get starterAgentStatus;

  /// No description provided for @starterSecurityAudit.
  ///
  /// In id, this message translates to:
  /// **'Audit keamanan config saya'**
  String get starterSecurityAudit;

  /// No description provided for @starterRecentChanges.
  ///
  /// In id, this message translates to:
  /// **'Rangkum perubahan terakhir di repo'**
  String get starterRecentChanges;

  /// No description provided for @starterDailyTasks.
  ///
  /// In id, this message translates to:
  /// **'Buat tugas harian untuk proyek saya'**
  String get starterDailyTasks;

  /// No description provided for @newChatTooltip.
  ///
  /// In id, this message translates to:
  /// **'Chat baru'**
  String get newChatTooltip;

  /// No description provided for @exportConversationTooltip.
  ///
  /// In id, this message translates to:
  /// **'Ekspor percakapan'**
  String get exportConversationTooltip;

  /// No description provided for @openFilesPanel.
  ///
  /// In id, this message translates to:
  /// **'Buka panel file workspace'**
  String get openFilesPanel;

  /// No description provided for @closeFilesPanel.
  ///
  /// In id, this message translates to:
  /// **'Tutup panel file workspace'**
  String get closeFilesPanel;

  /// No description provided for @openInspector.
  ///
  /// In id, this message translates to:
  /// **'Buka inspector'**
  String get openInspector;

  /// No description provided for @closeInspector.
  ///
  /// In id, this message translates to:
  /// **'Tutup inspector'**
  String get closeInspector;

  /// No description provided for @modelPickerTooltip.
  ///
  /// In id, this message translates to:
  /// **'Pilih model AI untuk sesi ini'**
  String get modelPickerTooltip;

  /// No description provided for @jumpToLastMessage.
  ///
  /// In id, this message translates to:
  /// **'Ke pesan terakhir'**
  String get jumpToLastMessage;

  /// No description provided for @attachTooltip.
  ///
  /// In id, this message translates to:
  /// **'Lampirkan file (maks 4, 2 MiB; teks dan gambar)'**
  String get attachTooltip;

  /// No description provided for @dictationStop.
  ///
  /// In id, this message translates to:
  /// **'Hentikan dikte'**
  String get dictationStop;

  /// No description provided for @dictationStart.
  ///
  /// In id, this message translates to:
  /// **'Dikte suara'**
  String get dictationStart;

  /// No description provided for @listeningHint.
  ///
  /// In id, this message translates to:
  /// **'Mendengarkan… (bicara sekarang)'**
  String get listeningHint;

  /// No description provided for @messageHint.
  ///
  /// In id, this message translates to:
  /// **'Pesan ke Tiko…'**
  String get messageHint;

  /// No description provided for @sendMessage.
  ///
  /// In id, this message translates to:
  /// **'Kirim pesan'**
  String get sendMessage;

  /// No description provided for @sendingRequest.
  ///
  /// In id, this message translates to:
  /// **'Mengirim permintaan…'**
  String get sendingRequest;

  /// No description provided for @processingRequest.
  ///
  /// In id, this message translates to:
  /// **'Memproses permintaan…'**
  String get processingRequest;

  /// No description provided for @writingAnswer.
  ///
  /// In id, this message translates to:
  /// **'Menulis jawaban…'**
  String get writingAnswer;

  /// No description provided for @runningToolsParallel.
  ///
  /// In id, this message translates to:
  /// **'Menjalankan {count} tool secara paralel…'**
  String runningToolsParallel(int count);

  /// No description provided for @runningTool.
  ///
  /// In id, this message translates to:
  /// **'Menjalankan {tool}…'**
  String runningTool(String tool);

  /// No description provided for @waitingApproval.
  ///
  /// In id, this message translates to:
  /// **'Menunggu persetujuan…'**
  String get waitingApproval;

  /// No description provided for @stopping.
  ///
  /// In id, this message translates to:
  /// **'Menghentikan…'**
  String get stopping;

  /// No description provided for @waitingAgentStop.
  ///
  /// In id, this message translates to:
  /// **'Menunggu agent berhenti'**
  String get waitingAgentStop;

  /// No description provided for @stopAgent.
  ///
  /// In id, this message translates to:
  /// **'Hentikan proses agent'**
  String get stopAgent;

  /// No description provided for @agentStatus.
  ///
  /// In id, this message translates to:
  /// **'Status agent: {label}'**
  String agentStatus(String label);

  /// No description provided for @approvalWaiting.
  ///
  /// In id, this message translates to:
  /// **'Menunggu persetujuan: {prompt}'**
  String approvalWaiting(String prompt);

  /// No description provided for @confirmPrompt.
  ///
  /// In id, this message translates to:
  /// **'Konfirmasi: {prompt}'**
  String confirmPrompt(String prompt);

  /// No description provided for @allow.
  ///
  /// In id, this message translates to:
  /// **'Izinkan'**
  String get allow;

  /// No description provided for @deny.
  ///
  /// In id, this message translates to:
  /// **'Tolak'**
  String get deny;

  /// No description provided for @stoppedByUser.
  ///
  /// In id, this message translates to:
  /// **'Dihentikan pengguna'**
  String get stoppedByUser;

  /// No description provided for @listen.
  ///
  /// In id, this message translates to:
  /// **'Dengarkan'**
  String get listen;

  /// No description provided for @stopAudio.
  ///
  /// In id, this message translates to:
  /// **'Hentikan audio'**
  String get stopAudio;

  /// No description provided for @editResend.
  ///
  /// In id, this message translates to:
  /// **'Edit & kirim ulang'**
  String get editResend;

  /// No description provided for @retry.
  ///
  /// In id, this message translates to:
  /// **'Coba lagi'**
  String get retry;

  /// No description provided for @regenerateAnswer.
  ///
  /// In id, this message translates to:
  /// **'Regenerate jawaban'**
  String get regenerateAnswer;

  /// No description provided for @copyMessage.
  ///
  /// In id, this message translates to:
  /// **'Salin pesan'**
  String get copyMessage;

  /// No description provided for @feedbackGood.
  ///
  /// In id, this message translates to:
  /// **'Feedback: bagus'**
  String get feedbackGood;

  /// No description provided for @feedbackBad.
  ///
  /// In id, this message translates to:
  /// **'Feedback: kurang'**
  String get feedbackBad;

  /// No description provided for @feedbackSentGood.
  ///
  /// In id, this message translates to:
  /// **'Feedback terkirim: bagus'**
  String get feedbackSentGood;

  /// No description provided for @feedbackSentBad.
  ///
  /// In id, this message translates to:
  /// **'Feedback terkirim: kurang'**
  String get feedbackSentBad;

  /// No description provided for @variantPrev.
  ///
  /// In id, this message translates to:
  /// **'Jawaban sebelumnya'**
  String get variantPrev;

  /// No description provided for @variantNext.
  ///
  /// In id, this message translates to:
  /// **'Jawaban berikutnya'**
  String get variantNext;

  /// No description provided for @tokenCount.
  ///
  /// In id, this message translates to:
  /// **'{count} token'**
  String tokenCount(int count);

  /// No description provided for @exportTitleMd.
  ///
  /// In id, this message translates to:
  /// **'Ekspor percakapan (md)'**
  String get exportTitleMd;

  /// No description provided for @copyToClipboard.
  ///
  /// In id, this message translates to:
  /// **'Salin ke clipboard'**
  String get copyToClipboard;

  /// No description provided for @close.
  ///
  /// In id, this message translates to:
  /// **'Tutup'**
  String get close;

  /// No description provided for @exportFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal mengekspor sesi: {error}'**
  String exportFailed(String error);

  /// No description provided for @copiedMessage.
  ///
  /// In id, this message translates to:
  /// **'Pesan tersalin'**
  String get copiedMessage;

  /// No description provided for @editPromptTitle.
  ///
  /// In id, this message translates to:
  /// **'Edit prompt'**
  String get editPromptTitle;

  /// No description provided for @rewritePromptHint.
  ///
  /// In id, this message translates to:
  /// **'Tulis ulang prompt…'**
  String get rewritePromptHint;

  /// No description provided for @cancel.
  ///
  /// In id, this message translates to:
  /// **'Batal'**
  String get cancel;

  /// No description provided for @resend.
  ///
  /// In id, this message translates to:
  /// **'Kirim ulang'**
  String get resend;

  /// No description provided for @language.
  ///
  /// In id, this message translates to:
  /// **'Bahasa'**
  String get language;

  /// No description provided for @insertFormat.
  ///
  /// In id, this message translates to:
  /// **'Sisipkan {format}'**
  String insertFormat(String format);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'id'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'id':
      return AppLocalizationsId();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
