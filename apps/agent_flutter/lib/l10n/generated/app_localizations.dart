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

  /// No description provided for @settingsScopeDevice.
  ///
  /// In id, this message translates to:
  /// **'Perangkat — tersimpan lokal di perangkat ini (shared_preferences)'**
  String get settingsScopeDevice;

  /// No description provided for @sectionAppearance.
  ///
  /// In id, this message translates to:
  /// **'Tampilan'**
  String get sectionAppearance;

  /// No description provided for @themeModeLabel.
  ///
  /// In id, this message translates to:
  /// **'Mode tema'**
  String get themeModeLabel;

  /// No description provided for @themeSystem.
  ///
  /// In id, this message translates to:
  /// **'Sistem'**
  String get themeSystem;

  /// No description provided for @themeDark.
  ///
  /// In id, this message translates to:
  /// **'Gelap'**
  String get themeDark;

  /// No description provided for @themeLight.
  ///
  /// In id, this message translates to:
  /// **'Terang'**
  String get themeLight;

  /// No description provided for @accentColor.
  ///
  /// In id, this message translates to:
  /// **'Warna aksen'**
  String get accentColor;

  /// No description provided for @settingsScopeCredentials.
  ///
  /// In id, this message translates to:
  /// **'Kredensial — hanya di memori sesi, tidak pernah dipersist'**
  String get settingsScopeCredentials;

  /// No description provided for @sectionConnection.
  ///
  /// In id, this message translates to:
  /// **'Koneksi'**
  String get sectionConnection;

  /// No description provided for @invalidUrl.
  ///
  /// In id, this message translates to:
  /// **'Masukkan URL HTTP(S) yang valid.'**
  String get invalidUrl;

  /// No description provided for @bearerTokenOptional.
  ///
  /// In id, this message translates to:
  /// **'Bearer token (opsional)'**
  String get bearerTokenOptional;

  /// No description provided for @bearerTokenHelper.
  ///
  /// In id, this message translates to:
  /// **'Tidak diperlukan saat UI ini dilayani langsung oleh daemon (sama-origin) — koneksi memakai sesi cookie otomatis. Hanya di memori sesi; tidak disimpan ke penyimpanan perangkat.'**
  String get bearerTokenHelper;

  /// No description provided for @hide.
  ///
  /// In id, this message translates to:
  /// **'Sembunyikan'**
  String get hide;

  /// No description provided for @show.
  ///
  /// In id, this message translates to:
  /// **'Tampilkan'**
  String get show;

  /// No description provided for @connecting.
  ///
  /// In id, this message translates to:
  /// **'Menghubungkan ke daemon…'**
  String get connecting;

  /// No description provided for @configUpdated.
  ///
  /// In id, this message translates to:
  /// **'Konfigurasi diperbarui. Status sedang diperiksa…'**
  String get configUpdated;

  /// No description provided for @connectFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal menghubungkan: {error}'**
  String connectFailed(String error);

  /// No description provided for @saveAndConnect.
  ///
  /// In id, this message translates to:
  /// **'Simpan & hubungkan'**
  String get saveAndConnect;

  /// No description provided for @settingsScopeDeviceShort.
  ///
  /// In id, this message translates to:
  /// **'Perangkat — tersimpan lokal'**
  String get settingsScopeDeviceShort;

  /// No description provided for @sectionBehavior.
  ///
  /// In id, this message translates to:
  /// **'Perilaku'**
  String get sectionBehavior;

  /// No description provided for @ollamaHost.
  ///
  /// In id, this message translates to:
  /// **'Host Ollama'**
  String get ollamaHost;

  /// No description provided for @vaultPath.
  ///
  /// In id, this message translates to:
  /// **'Path vault'**
  String get vaultPath;

  /// No description provided for @notSet.
  ///
  /// In id, this message translates to:
  /// **'(belum diatur)'**
  String get notSet;

  /// No description provided for @autoLockLabel.
  ///
  /// In id, this message translates to:
  /// **'Auto-lock (menit, 0 = mati)'**
  String get autoLockLabel;

  /// No description provided for @powerSaverTitle.
  ///
  /// In id, this message translates to:
  /// **'Mode hemat daya (AI-U04)'**
  String get powerSaverTitle;

  /// No description provided for @powerSaverSubtitle.
  ///
  /// In id, this message translates to:
  /// **'AI (embedding/LLM) hanya berjalan saat perangkat dicolokkan.'**
  String get powerSaverSubtitle;

  /// No description provided for @multiPaneTitle.
  ///
  /// In id, this message translates to:
  /// **'Multi-pane workspace (GUI-P2-03)'**
  String get multiPaneTitle;

  /// No description provided for @multiPaneSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Layar lebar: pane sesi + chat + inspector berdampingan.'**
  String get multiPaneSubtitle;

  /// No description provided for @advancedModeTitle.
  ///
  /// In id, this message translates to:
  /// **'Mode Advanced (GUI-P2-01)'**
  String get advancedModeTitle;

  /// No description provided for @advancedModeSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Simple: Chat, Workspace, Activity, Approvals, Chat history, Tasks, Memory, dan Settings. Advanced: semua modul.'**
  String get advancedModeSubtitle;

  /// No description provided for @voiceReplyTitle.
  ///
  /// In id, this message translates to:
  /// **'Balasan suara (Voice UI)'**
  String get voiceReplyTitle;

  /// No description provided for @voiceReplySubtitle.
  ///
  /// In id, this message translates to:
  /// **'Bacakan balasan Tiko dengan TTS perangkat; dikte tersedia via tombol mic.'**
  String get voiceReplySubtitle;

  /// No description provided for @daemonScopeCaption.
  ///
  /// In id, this message translates to:
  /// **'Daemon — status runtime, read-only (config immutable: ubah config + restart)'**
  String get daemonScopeCaption;

  /// No description provided for @sectionDaemon.
  ///
  /// In id, this message translates to:
  /// **'Daemon'**
  String get sectionDaemon;

  /// No description provided for @daemonScopeCaptionShort.
  ///
  /// In id, this message translates to:
  /// **'Daemon — status runtime, read-only'**
  String get daemonScopeCaptionShort;

  /// No description provided for @daemonStatusSection.
  ///
  /// In id, this message translates to:
  /// **'Daemon — status runtime'**
  String get daemonStatusSection;

  /// No description provided for @daemonConfigTitle.
  ///
  /// In id, this message translates to:
  /// **'Konfigurasi daemon'**
  String get daemonConfigTitle;

  /// No description provided for @daemonConfigSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Config immutable saat daemon hidup — ubah file config lalu restart; override provider per sesi ada di halaman Providers.'**
  String get daemonConfigSubtitle;

  /// No description provided for @hooksScopeCaption.
  ///
  /// In id, this message translates to:
  /// **'Event hooks webhook/script — read/write via API'**
  String get hooksScopeCaption;

  /// No description provided for @manageHooks.
  ///
  /// In id, this message translates to:
  /// **'Kelola hooks'**
  String get manageHooks;

  /// No description provided for @manageHooksSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Lihat hook aktif, webhook/script, statistik sukses/gagal, dan test fire.'**
  String get manageHooksSubtitle;

  /// No description provided for @footerNote.
  ///
  /// In id, this message translates to:
  /// **'GUI-P1-08: tiga scope terpisah — preferensi perangkat (tersimpan lokal), kredensial (memori sesi saja), dan status daemon (read-only dari API). Bearer token tidak pernah ditulis ke shared_preferences atau localStorage.'**
  String get footerNote;

  /// No description provided for @accentSelected.
  ///
  /// In id, this message translates to:
  /// **'Warna aksen #{hex} dipilih'**
  String accentSelected(String hex);

  /// No description provided for @accentPick.
  ///
  /// In id, this message translates to:
  /// **'Pilih warna aksen #{hex}'**
  String accentPick(String hex);

  /// No description provided for @save.
  ///
  /// In id, this message translates to:
  /// **'Simpan'**
  String get save;

  /// No description provided for @daemonVersion.
  ///
  /// In id, this message translates to:
  /// **'Versi'**
  String get daemonVersion;

  /// No description provided for @daemonDefaultProvider.
  ///
  /// In id, this message translates to:
  /// **'Provider default'**
  String get daemonDefaultProvider;

  /// No description provided for @daemonMemoryBackend.
  ///
  /// In id, this message translates to:
  /// **'Backend memori'**
  String get daemonMemoryBackend;

  /// No description provided for @safeMode.
  ///
  /// In id, this message translates to:
  /// **'Safe mode'**
  String get safeMode;

  /// No description provided for @sandbox.
  ///
  /// In id, this message translates to:
  /// **'Sandbox'**
  String get sandbox;

  /// No description provided for @resourceProfile.
  ///
  /// In id, this message translates to:
  /// **'Profil resource'**
  String get resourceProfile;

  /// No description provided for @sectionHooks.
  ///
  /// In id, this message translates to:
  /// **'Hooks'**
  String get sectionHooks;

  /// No description provided for @back.
  ///
  /// In id, this message translates to:
  /// **'Kembali'**
  String get back;

  /// No description provided for @statusOnline.
  ///
  /// In id, this message translates to:
  /// **'Online'**
  String get statusOnline;

  /// No description provided for @statusOffline.
  ///
  /// In id, this message translates to:
  /// **'Offline'**
  String get statusOffline;

  /// No description provided for @connectionStatus.
  ///
  /// In id, this message translates to:
  /// **'Status koneksi'**
  String get connectionStatus;

  /// No description provided for @selectedCount.
  ///
  /// In id, this message translates to:
  /// **'{count} dipilih'**
  String selectedCount(int count);

  /// No description provided for @historyTitle.
  ///
  /// In id, this message translates to:
  /// **'History'**
  String get historyTitle;

  /// No description provided for @visibleConversations.
  ///
  /// In id, this message translates to:
  /// **'{count} percakapan terlihat'**
  String visibleConversations(int count);

  /// No description provided for @savedConversations.
  ///
  /// In id, this message translates to:
  /// **'{count} percakapan tersimpan'**
  String savedConversations(int count);

  /// No description provided for @deselectTooltip.
  ///
  /// In id, this message translates to:
  /// **'Batal pilih'**
  String get deselectTooltip;

  /// No description provided for @selectConversationsTooltip.
  ///
  /// In id, this message translates to:
  /// **'Pilih percakapan'**
  String get selectConversationsTooltip;

  /// No description provided for @deleteSelectedTooltip.
  ///
  /// In id, this message translates to:
  /// **'Hapus yang dipilih'**
  String get deleteSelectedTooltip;

  /// No description provided for @newChatButton.
  ///
  /// In id, this message translates to:
  /// **'Chat baru'**
  String get newChatButton;

  /// No description provided for @refreshHistoryTooltip.
  ///
  /// In id, this message translates to:
  /// **'Muat ulang history'**
  String get refreshHistoryTooltip;

  /// No description provided for @searchHistoryHint.
  ///
  /// In id, this message translates to:
  /// **'Cari percakapan…'**
  String get searchHistoryHint;

  /// No description provided for @clearSearchTooltip.
  ///
  /// In id, this message translates to:
  /// **'Hapus pencarian'**
  String get clearSearchTooltip;

  /// No description provided for @searchResults.
  ///
  /// In id, this message translates to:
  /// **'{count} hasil untuk “{query}”'**
  String searchResults(int count, String query);

  /// No description provided for @pinnedGroup.
  ///
  /// In id, this message translates to:
  /// **'Disematkan'**
  String get pinnedGroup;

  /// No description provided for @allFilter.
  ///
  /// In id, this message translates to:
  /// **'Semua'**
  String get allFilter;

  /// No description provided for @archivedFilter.
  ///
  /// In id, this message translates to:
  /// **'Arsip'**
  String get archivedFilter;

  /// No description provided for @allChannelsFilter.
  ///
  /// In id, this message translates to:
  /// **'Semua channel'**
  String get allChannelsFilter;

  /// No description provided for @allProviderModelFilter.
  ///
  /// In id, this message translates to:
  /// **'Semua provider/model'**
  String get allProviderModelFilter;

  /// No description provided for @resetFilters.
  ///
  /// In id, this message translates to:
  /// **'Reset filter'**
  String get resetFilters;

  /// No description provided for @deleteSelectedTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus {count} percakapan?'**
  String deleteSelectedTitle(int count);

  /// No description provided for @deleteSelectedBody.
  ///
  /// In id, this message translates to:
  /// **'Percakapan yang dipilih akan dihapus permanen dari history.'**
  String get deleteSelectedBody;

  /// No description provided for @delete.
  ///
  /// In id, this message translates to:
  /// **'Hapus'**
  String get delete;

  /// No description provided for @renameConversationTitle.
  ///
  /// In id, this message translates to:
  /// **'Beri nama percakapan'**
  String get renameConversationTitle;

  /// No description provided for @renameHint.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Riset produk'**
  String get renameHint;

  /// No description provided for @deleteConversationTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus percakapan?'**
  String get deleteConversationTitle;

  /// No description provided for @deleteConversationBody.
  ///
  /// In id, this message translates to:
  /// **'\"{title}\" akan dihapus dari history.'**
  String deleteConversationBody(String title);

  /// No description provided for @untitledConversation.
  ///
  /// In id, this message translates to:
  /// **'Percakapan tanpa judul'**
  String get untitledConversation;

  /// No description provided for @localChannel.
  ///
  /// In id, this message translates to:
  /// **'lokal'**
  String get localChannel;

  /// No description provided for @activeStatus.
  ///
  /// In id, this message translates to:
  /// **'Aktif'**
  String get activeStatus;

  /// No description provided for @failedStatus.
  ///
  /// In id, this message translates to:
  /// **'gagal'**
  String get failedStatus;

  /// No description provided for @turnCount.
  ///
  /// In id, this message translates to:
  /// **'{count} turn'**
  String turnCount(int count);

  /// No description provided for @activeSessionSemantic.
  ///
  /// In id, this message translates to:
  /// **'{title}, sesi aktif'**
  String activeSessionSemantic(String title);

  /// No description provided for @conversationOptions.
  ///
  /// In id, this message translates to:
  /// **'Opsi percakapan'**
  String get conversationOptions;

  /// No description provided for @renameAction.
  ///
  /// In id, this message translates to:
  /// **'Beri nama'**
  String get renameAction;

  /// No description provided for @unpinAction.
  ///
  /// In id, this message translates to:
  /// **'Lepas sematan'**
  String get unpinAction;

  /// No description provided for @pinAction.
  ///
  /// In id, this message translates to:
  /// **'Sematkan (pin)'**
  String get pinAction;

  /// No description provided for @unarchiveAction.
  ///
  /// In id, this message translates to:
  /// **'Keluarkan dari arsip'**
  String get unarchiveAction;

  /// No description provided for @archiveAction.
  ///
  /// In id, this message translates to:
  /// **'Arsipkan'**
  String get archiveAction;

  /// No description provided for @duplicateForkAction.
  ///
  /// In id, this message translates to:
  /// **'Duplikat fork'**
  String get duplicateForkAction;

  /// No description provided for @exportMdAction.
  ///
  /// In id, this message translates to:
  /// **'Ekspor Markdown'**
  String get exportMdAction;

  /// No description provided for @exportJsonAction.
  ///
  /// In id, this message translates to:
  /// **'Ekspor JSON'**
  String get exportJsonAction;

  /// No description provided for @exportTxtAction.
  ///
  /// In id, this message translates to:
  /// **'Ekspor teks'**
  String get exportTxtAction;

  /// No description provided for @emptyHistory.
  ///
  /// In id, this message translates to:
  /// **'Belum ada percakapan'**
  String get emptyHistory;

  /// No description provided for @noResults.
  ///
  /// In id, this message translates to:
  /// **'Tidak ditemukan'**
  String get noResults;

  /// No description provided for @emptyHistoryDetail.
  ///
  /// In id, this message translates to:
  /// **'Mulai chat baru untuk melihatnya di sini.'**
  String get emptyHistoryDetail;

  /// No description provided for @noResultsDetail.
  ///
  /// In id, this message translates to:
  /// **'Coba kata kunci lain.'**
  String get noResultsDetail;

  /// No description provided for @unknownTime.
  ///
  /// In id, this message translates to:
  /// **'Waktu tidak diketahui'**
  String get unknownTime;

  /// No description provided for @justNow.
  ///
  /// In id, this message translates to:
  /// **'Baru saja'**
  String get justNow;

  /// No description provided for @minutesAgo.
  ///
  /// In id, this message translates to:
  /// **'{count} m lalu'**
  String minutesAgo(int count);

  /// No description provided for @hoursAgo.
  ///
  /// In id, this message translates to:
  /// **'{count} j lalu'**
  String hoursAgo(int count);

  /// No description provided for @daysAgo.
  ///
  /// In id, this message translates to:
  /// **'{count} hari lalu'**
  String daysAgo(int count);

  /// No description provided for @noDateGroup.
  ///
  /// In id, this message translates to:
  /// **'Tanpa tanggal'**
  String get noDateGroup;

  /// No description provided for @todayGroup.
  ///
  /// In id, this message translates to:
  /// **'Hari ini'**
  String get todayGroup;

  /// No description provided for @yesterdayGroup.
  ///
  /// In id, this message translates to:
  /// **'Kemarin'**
  String get yesterdayGroup;

  /// No description provided for @thisWeekGroup.
  ///
  /// In id, this message translates to:
  /// **'Minggu ini'**
  String get thisWeekGroup;

  /// No description provided for @olderGroup.
  ///
  /// In id, this message translates to:
  /// **'Lebih lama'**
  String get olderGroup;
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
