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

  /// No description provided for @artifactAskAgentPrompt.
  ///
  /// In id, this message translates to:
  /// **'Tinjau artifact \"{path}\": analisis isinya, temukan masalah, lalu sampaikan ringkasan dan rekomendasi perbaikan.'**
  String artifactAskAgentPrompt(String path);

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

  /// No description provided for @approvalRiskLabel.
  ///
  /// In id, this message translates to:
  /// **'Risiko: {risk}'**
  String approvalRiskLabel(String risk);

  /// No description provided for @approvalToolUnknown.
  ///
  /// In id, this message translates to:
  /// **'tool tidak diketahui'**
  String get approvalToolUnknown;

  /// No description provided for @undoTurnTooltip.
  ///
  /// In id, this message translates to:
  /// **'Batalkan perubahan file turn ini (/undo)'**
  String get undoTurnTooltip;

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
  /// **'Gagal mengekspor: {error}'**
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

  /// No description provided for @textSizeLabel.
  ///
  /// In id, this message translates to:
  /// **'Ukuran teks'**
  String get textSizeLabel;

  /// No description provided for @textScaleSmall.
  ///
  /// In id, this message translates to:
  /// **'Kecil'**
  String get textScaleSmall;

  /// No description provided for @textScaleNormal.
  ///
  /// In id, this message translates to:
  /// **'Normal'**
  String get textScaleNormal;

  /// No description provided for @textScaleLarge.
  ///
  /// In id, this message translates to:
  /// **'Besar'**
  String get textScaleLarge;

  /// No description provided for @textScaleXl.
  ///
  /// In id, this message translates to:
  /// **'Sangat besar'**
  String get textScaleXl;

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

  /// No description provided for @profileLabel.
  ///
  /// In id, this message translates to:
  /// **'Profil'**
  String get profileLabel;

  /// No description provided for @profileDefault.
  ///
  /// In id, this message translates to:
  /// **'Bawaan'**
  String get profileDefault;

  /// No description provided for @profileRestartHint.
  ///
  /// In id, this message translates to:
  /// **'Berlaku setelah aplikasi dimulai ulang.'**
  String get profileRestartHint;

  /// No description provided for @rememberTokenLabel.
  ///
  /// In id, this message translates to:
  /// **'Ingat token (terenkripsi)'**
  String get rememberTokenLabel;

  /// No description provided for @rememberTokenHint.
  ///
  /// In id, this message translates to:
  /// **'Perlu TIKO_SECRET_PASSPHRASE; disimpan terenkripsi di home profil.'**
  String get rememberTokenHint;

  /// No description provided for @rememberTokenSaveFailed.
  ///
  /// In id, this message translates to:
  /// **'token tidak disimpan — setel TIKO_SECRET_PASSPHRASE'**
  String get rememberTokenSaveFailed;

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

  /// No description provided for @navRouteAgentConfig.
  ///
  /// In id, this message translates to:
  /// **'Algoritma agent'**
  String get navRouteAgentConfig;

  /// No description provided for @sectionAgentConfig.
  ///
  /// In id, this message translates to:
  /// **'Algoritma'**
  String get sectionAgentConfig;

  /// No description provided for @manageAgentConfig.
  ///
  /// In id, this message translates to:
  /// **'Kelola algoritma agent'**
  String get manageAgentConfig;

  /// No description provided for @manageAgentConfigSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Flag algoritma (S1–S12), deep solve, twin, dan section lain via API — tanpa edit YAML manual. Berlaku setelah restart daemon.'**
  String get manageAgentConfigSubtitle;

  /// No description provided for @agentConfigTitle.
  ///
  /// In id, this message translates to:
  /// **'Algoritma agent'**
  String get agentConfigTitle;

  /// No description provided for @agentConfigSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Snapshot config whitelist bebas-secret + patch tervalidasi — berlaku setelah restart daemon.'**
  String get agentConfigSubtitle;

  /// No description provided for @agentConfigRefreshTooltip.
  ///
  /// In id, this message translates to:
  /// **'Muat ulang snapshot config'**
  String get agentConfigRefreshTooltip;

  /// No description provided for @agentConfigEmpty.
  ///
  /// In id, this message translates to:
  /// **'Daemon tidak mengekspos key config algoritma (server lama atau tanpa config file).'**
  String get agentConfigEmpty;

  /// No description provided for @agentConfigDirtyCount.
  ///
  /// In id, this message translates to:
  /// **'{count} perubahan belum disimpan'**
  String agentConfigDirtyCount(int count);

  /// No description provided for @agentConfigSaved.
  ///
  /// In id, this message translates to:
  /// **'Tersimpan (revisi {revision}) — berlaku setelah restart daemon.'**
  String agentConfigSaved(int revision);

  /// No description provided for @agentConfigSavedLive.
  ///
  /// In id, this message translates to:
  /// **'Tersimpan (revisi {revision}) — langsung aktif tanpa restart.'**
  String agentConfigSavedLive(int revision);

  /// No description provided for @agentConfigSaveError.
  ///
  /// In id, this message translates to:
  /// **'Gagal menyimpan: {error}'**
  String agentConfigSaveError(String error);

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

  /// No description provided for @daemonTwinStatus.
  ///
  /// In id, this message translates to:
  /// **'Twin adversarial'**
  String get daemonTwinStatus;

  /// No description provided for @daemonDeliberation.
  ///
  /// In id, this message translates to:
  /// **'Deliberasi'**
  String get daemonDeliberation;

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

  /// No description provided for @searchMessagesHint.
  ///
  /// In id, this message translates to:
  /// **'Cari isi pesan lintas sesi (Enter)'**
  String get searchMessagesHint;

  /// No description provided for @searchMessagesFailed.
  ///
  /// In id, this message translates to:
  /// **'Pencarian isi pesan gagal: {error}'**
  String searchMessagesFailed(String error);

  /// No description provided for @searchMessagesNone.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada isi pesan yang cocok.'**
  String get searchMessagesNone;

  /// No description provided for @searchMessagesSection.
  ///
  /// In id, this message translates to:
  /// **'Isi pesan ({count})'**
  String searchMessagesSection(int count);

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

  /// No description provided for @loadingLabel.
  ///
  /// In id, this message translates to:
  /// **'Memuat…'**
  String get loadingLabel;

  /// No description provided for @retryLabel.
  ///
  /// In id, this message translates to:
  /// **'Coba lagi'**
  String get retryLabel;

  /// No description provided for @errorPrefix.
  ///
  /// In id, this message translates to:
  /// **'Error'**
  String get errorPrefix;

  /// No description provided for @reloadSessionsTooltip.
  ///
  /// In id, this message translates to:
  /// **'Muat ulang sesi'**
  String get reloadSessionsTooltip;

  /// No description provided for @noSessionsYet.
  ///
  /// In id, this message translates to:
  /// **'Belum ada sesi.'**
  String get noSessionsYet;

  /// No description provided for @reloadRunsTooltip.
  ///
  /// In id, this message translates to:
  /// **'Muat ulang runs'**
  String get reloadRunsTooltip;

  /// No description provided for @runsTab.
  ///
  /// In id, this message translates to:
  /// **'Runs'**
  String get runsTab;

  /// No description provided for @filesTab.
  ///
  /// In id, this message translates to:
  /// **'Files'**
  String get filesTab;

  /// No description provided for @inspectorTitle.
  ///
  /// In id, this message translates to:
  /// **'Inspector'**
  String get inspectorTitle;

  /// No description provided for @noSnapshotYet.
  ///
  /// In id, this message translates to:
  /// **'Belum ada snapshot — tekan muat ulang.'**
  String get noSnapshotYet;

  /// No description provided for @noRunsRecorded.
  ///
  /// In id, this message translates to:
  /// **'Belum ada run terekam. Jalankan prompt pertama dari halaman Chat — riwayat run tampil di sini.'**
  String get noRunsRecorded;

  /// No description provided for @noArtifactsLoaded.
  ///
  /// In id, this message translates to:
  /// **'Belum ada file artifacts yang dimuat.'**
  String get noArtifactsLoaded;

  /// No description provided for @listTruncatedHint.
  ///
  /// In id, this message translates to:
  /// **'Daftar terpotong — buka halaman Artifacts.'**
  String get listTruncatedHint;

  /// No description provided for @badgeRunning.
  ///
  /// In id, this message translates to:
  /// **'RUNNING'**
  String get badgeRunning;

  /// No description provided for @badgeError.
  ///
  /// In id, this message translates to:
  /// **'ERROR'**
  String get badgeError;

  /// No description provided for @badgeFailed.
  ///
  /// In id, this message translates to:
  /// **'GAGAL'**
  String get badgeFailed;

  /// No description provided for @badgeDone.
  ///
  /// In id, this message translates to:
  /// **'SELESAI'**
  String get badgeDone;

  /// No description provided for @noInput.
  ///
  /// In id, this message translates to:
  /// **'(tanpa input)'**
  String get noInput;

  /// No description provided for @stepsCount.
  ///
  /// In id, this message translates to:
  /// **'{count} langkah'**
  String stepsCount(int count);

  /// No description provided for @actionSent.
  ///
  /// In id, this message translates to:
  /// **'Aksi \"{action}\" terkirim{preview}'**
  String actionSent(String action, String preview);

  /// No description provided for @surfaceActionFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal mengirim aksi surface: {error}'**
  String surfaceActionFailed(String error);

  /// No description provided for @fileDownloaded.
  ///
  /// In id, this message translates to:
  /// **'File terunduh: {name}'**
  String fileDownloaded(String name);

  /// No description provided for @downloadFileFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal mengunduh file: {error}'**
  String downloadFileFailed(String error);

  /// No description provided for @artifactPublishedTitle.
  ///
  /// In id, this message translates to:
  /// **'Artifact dipublikasikan'**
  String get artifactPublishedTitle;

  /// No description provided for @artifactPublishedBody.
  ///
  /// In id, this message translates to:
  /// **'Salinan read-only tersimpan di workspace daemon:'**
  String get artifactPublishedBody;

  /// No description provided for @copyShareMessage.
  ///
  /// In id, this message translates to:
  /// **'Salin pesan share'**
  String get copyShareMessage;

  /// No description provided for @publishFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal mempublikasikan: {error}'**
  String publishFailed(String error);

  /// No description provided for @artifactPublishAsset.
  ///
  /// In id, this message translates to:
  /// **'Publikasikan sebagai aset publik'**
  String get artifactPublishAsset;

  /// No description provided for @artifactAssetPublished.
  ///
  /// In id, this message translates to:
  /// **'Aset publik tersedia: {url}'**
  String artifactAssetPublished(String url);

  /// No description provided for @artifactAssetMimeUnsupported.
  ///
  /// In id, this message translates to:
  /// **'Tipe file tidak didukung untuk aset publik: {name}'**
  String artifactAssetMimeUnsupported(String name);

  /// No description provided for @artifactAssetPublishConfirm.
  ///
  /// In id, this message translates to:
  /// **'File akan diunggah sebagai aset publik dan URL-nya dapat diakses tanpa autentikasi: {name}'**
  String artifactAssetPublishConfirm(String name);

  /// No description provided for @layerEntryDeleteFailed.
  ///
  /// In id, this message translates to:
  /// **'Entri lapisan tidak ditemukan atau gagal dihapus.'**
  String get layerEntryDeleteFailed;

  /// No description provided for @modelAvailableTitle.
  ///
  /// In id, this message translates to:
  /// **'Model tersedia — {provider}'**
  String modelAvailableTitle(String provider);

  /// No description provided for @providerNotFound.
  ///
  /// In id, this message translates to:
  /// **'Provider \"{provider}\" tidak ditemukan.'**
  String providerNotFound(String provider);

  /// No description provided for @providerSwitchFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal mengganti provider: {error}'**
  String providerSwitchFailed(String error);

  /// No description provided for @openPageHint.
  ///
  /// In id, this message translates to:
  /// **'Buka halaman {page}'**
  String openPageHint(String page);

  /// No description provided for @reloadAdminData.
  ///
  /// In id, this message translates to:
  /// **'Muat ulang data admin'**
  String get reloadAdminData;

  /// No description provided for @reloadAdminHint.
  ///
  /// In id, this message translates to:
  /// **'Semua GET dashboard dipanggil ulang'**
  String get reloadAdminHint;

  /// No description provided for @approvalStale.
  ///
  /// In id, this message translates to:
  /// **'Approval {id} tidak lagi pending atau sudah kedaluwarsa.'**
  String approvalStale(String id);

  /// No description provided for @approvalDecisionFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal mengirim keputusan approval: {error}'**
  String approvalDecisionFailed(String error);

  /// No description provided for @sessionRenameNotFound.
  ///
  /// In id, this message translates to:
  /// **'Sesi tidak ditemukan atau gagal diubah.'**
  String get sessionRenameNotFound;

  /// No description provided for @sessionRenameFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal mengubah nama sesi: {error}'**
  String sessionRenameFailed(String error);

  /// No description provided for @sessionDeleteNotFound.
  ///
  /// In id, this message translates to:
  /// **'Sesi tidak ditemukan atau gagal dihapus.'**
  String get sessionDeleteNotFound;

  /// No description provided for @sessionDeleteFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal menghapus sesi: {error}'**
  String sessionDeleteFailed(String error);

  /// No description provided for @sessionPinFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal mengubah sematan sesi: {error}'**
  String sessionPinFailed(String error);

  /// No description provided for @sessionArchiveFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal mengubah arsip sesi: {error}'**
  String sessionArchiveFailed(String error);

  /// No description provided for @sessionDuplicateFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal menduplikat sesi: {error}'**
  String sessionDuplicateFailed(String error);

  /// No description provided for @exportConversationTitle.
  ///
  /// In id, this message translates to:
  /// **'Ekspor percakapan ({format})'**
  String exportConversationTitle(String format);

  /// No description provided for @emptyContent.
  ///
  /// In id, this message translates to:
  /// **'(kosong)'**
  String get emptyContent;

  /// No description provided for @sessionExportFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal mengekspor sesi: {error}'**
  String sessionExportFailed(String error);

  /// No description provided for @bulkDeletePartial.
  ///
  /// In id, this message translates to:
  /// **'Sebagian sesi gagal dihapus ({deleted}/{total}).'**
  String bulkDeletePartial(int deleted, int total);

  /// No description provided for @bulkDeleteFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal menghapus sesi terpilih: {error}'**
  String bulkDeleteFailed(String error);

  /// No description provided for @memoryDeleteNotFound.
  ///
  /// In id, this message translates to:
  /// **'Memori tidak ditemukan atau gagal dihapus.'**
  String get memoryDeleteNotFound;

  /// No description provided for @memoryDeleteFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal menghapus memori: {error}'**
  String memoryDeleteFailed(String error);

  /// No description provided for @ttsUnavailable.
  ///
  /// In id, this message translates to:
  /// **'TTS tidak tersedia: {error}'**
  String ttsUnavailable(String error);

  /// No description provided for @voiceUnavailable.
  ///
  /// In id, this message translates to:
  /// **'Suara tidak tersedia: {error}'**
  String voiceUnavailable(String error);

  /// No description provided for @sendMessageFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal mengirim pesan: {error}'**
  String sendMessageFailed(String error);

  /// No description provided for @pickModelTooltip.
  ///
  /// In id, this message translates to:
  /// **'Pilih model AI untuk sesi ini'**
  String get pickModelTooltip;

  /// No description provided for @contextRefTooltip.
  ///
  /// In id, this message translates to:
  /// **'Context reference {kind}: {target}'**
  String contextRefTooltip(String kind, String target);

  /// No description provided for @reloadTooltip.
  ///
  /// In id, this message translates to:
  /// **'Muat ulang'**
  String get reloadTooltip;

  /// No description provided for @noHealthData.
  ///
  /// In id, this message translates to:
  /// **'belum ada data kesehatan'**
  String get noHealthData;

  /// No description provided for @healthy.
  ///
  /// In id, this message translates to:
  /// **'sehat'**
  String get healthy;

  /// No description provided for @circuitOpen.
  ///
  /// In id, this message translates to:
  /// **'circuit open'**
  String get circuitOpen;

  /// No description provided for @failuresCount.
  ///
  /// In id, this message translates to:
  /// **'{count} gagal'**
  String failuresCount(int count);

  /// No description provided for @mcpActive.
  ///
  /// In id, this message translates to:
  /// **'aktif'**
  String get mcpActive;

  /// No description provided for @mcpInactive.
  ///
  /// In id, this message translates to:
  /// **'nonaktif'**
  String get mcpInactive;

  /// No description provided for @noMcpServers.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada server MCP dikonfigurasi.'**
  String get noMcpServers;

  /// No description provided for @noPendingApprovals.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada pending'**
  String get noPendingApprovals;

  /// No description provided for @pendingDecisionCount.
  ///
  /// In id, this message translates to:
  /// **'{count} menunggu keputusan'**
  String pendingDecisionCount(int count);

  /// No description provided for @recentEvents.
  ///
  /// In id, this message translates to:
  /// **'Events terbaru'**
  String get recentEvents;

  /// No description provided for @noApprovalRequests.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada permintaan izin.'**
  String get noApprovalRequests;

  /// No description provided for @historySection.
  ///
  /// In id, this message translates to:
  /// **'Riwayat'**
  String get historySection;

  /// No description provided for @dashboardTitle.
  ///
  /// In id, this message translates to:
  /// **'Dashboard'**
  String get dashboardTitle;

  /// No description provided for @runtimeCard.
  ///
  /// In id, this message translates to:
  /// **'Runtime'**
  String get runtimeCard;

  /// No description provided for @routingCard.
  ///
  /// In id, this message translates to:
  /// **'Routing'**
  String get routingCard;

  /// No description provided for @mcpCard.
  ///
  /// In id, this message translates to:
  /// **'MCP'**
  String get mcpCard;

  /// No description provided for @approvalsCard.
  ///
  /// In id, this message translates to:
  /// **'Approvals'**
  String get approvalsCard;

  /// No description provided for @doctorCard.
  ///
  /// In id, this message translates to:
  /// **'Doctor'**
  String get doctorCard;

  /// No description provided for @moreTitle.
  ///
  /// In id, this message translates to:
  /// **'More'**
  String get moreTitle;

  /// No description provided for @daemonManualDetail.
  ///
  /// In id, this message translates to:
  /// **'Daemon tidak di-bootstrap otomatis; gunakan koneksi manual di atas.'**
  String get daemonManualDetail;

  /// No description provided for @daemonReused.
  ///
  /// In id, this message translates to:
  /// **'daemon berjalan (reuse)'**
  String get daemonReused;

  /// No description provided for @daemonReusedDetail.
  ///
  /// In id, this message translates to:
  /// **'Terhubung ke daemon yang sudah sehat di {url}. Home: {home}'**
  String daemonReusedDetail(String url, String home);

  /// No description provided for @daemonSpawned.
  ///
  /// In id, this message translates to:
  /// **'daemon di-spawn otomatis'**
  String get daemonSpawned;

  /// No description provided for @daemonSpawnedDetail.
  ///
  /// In id, this message translates to:
  /// **'Agentd diluncurkan dari binary bundled (pid {pid}). Home: {home}. Log: {log}'**
  String daemonSpawnedDetail(String pid, String home, String log);

  /// No description provided for @daemonLabel.
  ///
  /// In id, this message translates to:
  /// **'Daemon: {mode}'**
  String daemonLabel(String mode);

  /// No description provided for @approvalsNeedReview.
  ///
  /// In id, this message translates to:
  /// **'Approval perlu diperiksa'**
  String get approvalsNeedReview;

  /// No description provided for @approvalsWaitingCount.
  ///
  /// In id, this message translates to:
  /// **'{count} approval menunggu'**
  String approvalsWaitingCount(int count);

  /// No description provided for @approvalsStaleCount.
  ///
  /// In id, this message translates to:
  /// **'Gagal diperbarui · menampilkan jumlah terakhir yang diketahui'**
  String get approvalsStaleCount;

  /// No description provided for @approvalsStatusUnavailable.
  ///
  /// In id, this message translates to:
  /// **'Status approval belum tersedia'**
  String get approvalsStatusUnavailable;

  /// No description provided for @approvalsSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Tinjau tindakan yang meminta izin'**
  String get approvalsSubtitle;

  /// No description provided for @searchMenuHint.
  ///
  /// In id, this message translates to:
  /// **'Cari menu'**
  String get searchMenuHint;

  /// No description provided for @cannotRefreshCount.
  ///
  /// In id, this message translates to:
  /// **'Tidak dapat diperbarui; jumlah terakhir ditampilkan'**
  String get cannotRefreshCount;

  /// No description provided for @statusUnavailable.
  ///
  /// In id, this message translates to:
  /// **'Status belum tersedia'**
  String get statusUnavailable;

  /// No description provided for @loadingApprovalStatus.
  ///
  /// In id, this message translates to:
  /// **'Memuat status approval…'**
  String get loadingApprovalStatus;

  /// No description provided for @noActionsWaiting.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada tindakan menunggu'**
  String get noActionsWaiting;

  /// No description provided for @actionsWaitingCount.
  ///
  /// In id, this message translates to:
  /// **'{count} tindakan menunggu'**
  String actionsWaitingCount(int count);

  /// No description provided for @menuNotFound.
  ///
  /// In id, this message translates to:
  /// **'Menu tidak ditemukan.'**
  String get menuNotFound;

  /// No description provided for @turnSummaryTitle.
  ///
  /// In id, this message translates to:
  /// **'{count} langkah agent selesai (total {seconds}s)'**
  String turnSummaryTitle(int count, String seconds);

  /// No description provided for @fileChanged.
  ///
  /// In id, this message translates to:
  /// **'berubah'**
  String get fileChanged;

  /// No description provided for @openFileInPanel.
  ///
  /// In id, this message translates to:
  /// **'Lihat isi file di panel'**
  String get openFileInPanel;

  /// No description provided for @viewDiffBackup.
  ///
  /// In id, this message translates to:
  /// **'Lihat diff vs .bak'**
  String get viewDiffBackup;

  /// No description provided for @pendingCountSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{count} pending'**
  String pendingCountSubtitle(int count);

  /// No description provided for @hooksTestSuccess.
  ///
  /// In id, this message translates to:
  /// **'Test hook #{index} berhasil ({count} target)'**
  String hooksTestSuccess(int index, int count);

  /// No description provided for @hooksTestFailed.
  ///
  /// In id, this message translates to:
  /// **'Test hook #{index} gagal: {errors}'**
  String hooksTestFailed(int index, String errors);

  /// No description provided for @hooksTestError.
  ///
  /// In id, this message translates to:
  /// **'Gagal test hook #{index}: {error}'**
  String hooksTestError(int index, String error);

  /// No description provided for @deleteHookTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus hook?'**
  String get deleteHookTitle;

  /// No description provided for @deleteHookBody.
  ///
  /// In id, this message translates to:
  /// **'Hook #{index} akan dihapus dari config dan runtime.'**
  String deleteHookBody(int index);

  /// No description provided for @hookDeleted.
  ///
  /// In id, this message translates to:
  /// **'Hook #{index} dihapus'**
  String hookDeleted(int index);

  /// No description provided for @hookDeleteFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal hapus hook #{index}: {error}'**
  String hookDeleteFailed(int index, String error);

  /// No description provided for @hookAdded.
  ///
  /// In id, this message translates to:
  /// **'Hook {event} ditambahkan'**
  String hookAdded(String event);

  /// No description provided for @hookUpdated.
  ///
  /// In id, this message translates to:
  /// **'Hook #{index} diperbarui'**
  String hookUpdated(int index);

  /// No description provided for @hookSaveFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal menyimpan hook: {error}'**
  String hookSaveFailed(String error);

  /// No description provided for @hooksTitle.
  ///
  /// In id, this message translates to:
  /// **'Hooks'**
  String get hooksTitle;

  /// No description provided for @hooksSubtitleEmpty.
  ///
  /// In id, this message translates to:
  /// **'Event hooks webhook/script'**
  String get hooksSubtitleEmpty;

  /// No description provided for @hooksSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{rules} hook aktif · {fires} fire · {failures} gagal'**
  String hooksSubtitle(int rules, int fires, int failures);

  /// No description provided for @addHookTooltip.
  ///
  /// In id, this message translates to:
  /// **'Tambah hook'**
  String get addHookTooltip;

  /// No description provided for @noHooksData.
  ///
  /// In id, this message translates to:
  /// **'Belum ada data hooks.'**
  String get noHooksData;

  /// No description provided for @noHooksInstalled.
  ///
  /// In id, this message translates to:
  /// **'Belum ada hook terpasang.'**
  String get noHooksInstalled;

  /// No description provided for @hooksEmptyHint.
  ///
  /// In id, this message translates to:
  /// **'Tambahkan webhook atau script untuk event seperti `model.switched`, atau `*`.'**
  String get hooksEmptyHint;

  /// No description provided for @editHookTooltip.
  ///
  /// In id, this message translates to:
  /// **'Ubah hook'**
  String get editHookTooltip;

  /// No description provided for @statFires.
  ///
  /// In id, this message translates to:
  /// **'fire'**
  String get statFires;

  /// No description provided for @lastFireAt.
  ///
  /// In id, this message translates to:
  /// **'terakhir: {at}'**
  String lastFireAt(String at);

  /// No description provided for @neverFired.
  ///
  /// In id, this message translates to:
  /// **'belum pernah fire'**
  String get neverFired;

  /// No description provided for @addHookTitle.
  ///
  /// In id, this message translates to:
  /// **'Tambah hook'**
  String get addHookTitle;

  /// No description provided for @editHookTitle.
  ///
  /// In id, this message translates to:
  /// **'Ubah hook {event}'**
  String editHookTitle(String event);

  /// No description provided for @hookEventLabel.
  ///
  /// In id, this message translates to:
  /// **'Event'**
  String get hookEventLabel;

  /// No description provided for @hookEventHint.
  ///
  /// In id, this message translates to:
  /// **'model.switched atau *'**
  String get hookEventHint;

  /// No description provided for @webhookSegment.
  ///
  /// In id, this message translates to:
  /// **'Webhook'**
  String get webhookSegment;

  /// No description provided for @scriptSegment.
  ///
  /// In id, this message translates to:
  /// **'Script'**
  String get scriptSegment;

  /// No description provided for @webhookUrlLabel.
  ///
  /// In id, this message translates to:
  /// **'URL webhook'**
  String get webhookUrlLabel;

  /// No description provided for @scriptPathLabel.
  ///
  /// In id, this message translates to:
  /// **'Path script'**
  String get scriptPathLabel;

  /// No description provided for @webhookHelper.
  ///
  /// In id, this message translates to:
  /// **'Hanya http/https'**
  String get webhookHelper;

  /// No description provided for @scriptHelper.
  ///
  /// In id, this message translates to:
  /// **'Path relatif workspace, tanpa ../ atau ~'**
  String get scriptHelper;

  /// No description provided for @timeoutLabel.
  ///
  /// In id, this message translates to:
  /// **'Timeout (detik)'**
  String get timeoutLabel;

  /// No description provided for @envLabel.
  ///
  /// In id, this message translates to:
  /// **'Env (opsional)'**
  String get envLabel;

  /// No description provided for @hookEventRequired.
  ///
  /// In id, this message translates to:
  /// **'Event dan target wajib diisi'**
  String get hookEventRequired;

  /// No description provided for @hookTimeoutInvalid.
  ///
  /// In id, this message translates to:
  /// **'Timeout 1-120 detik'**
  String get hookTimeoutInvalid;

  /// No description provided for @hookEnvInvalid.
  ///
  /// In id, this message translates to:
  /// **'Env harus format KEY=VALUE per baris'**
  String get hookEnvInvalid;

  /// No description provided for @botsTitle.
  ///
  /// In id, this message translates to:
  /// **'Bots'**
  String get botsTitle;

  /// No description provided for @botsSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{count} bot · CRUD & binding sesi'**
  String botsSubtitle(int count);

  /// No description provided for @createBotTooltip.
  ///
  /// In id, this message translates to:
  /// **'Buat bot baru'**
  String get createBotTooltip;

  /// No description provided for @filterBotsHint.
  ///
  /// In id, this message translates to:
  /// **'Saring id, nama, atau model…'**
  String get filterBotsHint;

  /// No description provided for @noBotsYet.
  ///
  /// In id, this message translates to:
  /// **'Belum ada bot. Buat bot pertama lewat tombol +'**
  String get noBotsYet;

  /// No description provided for @noBotsMatch.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada bot yang cocok.'**
  String get noBotsMatch;

  /// No description provided for @botCreated.
  ///
  /// In id, this message translates to:
  /// **'Bot {id} dibuat.'**
  String botCreated(String id);

  /// No description provided for @botCreateFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal membuat bot: {error}'**
  String botCreateFailed(String error);

  /// No description provided for @botUpdated.
  ///
  /// In id, this message translates to:
  /// **'Bot {id} diperbarui.'**
  String botUpdated(String id);

  /// No description provided for @botUpdateFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal memperbarui {id}: {error}'**
  String botUpdateFailed(String id, String error);

  /// No description provided for @deleteBotTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus bot {id}?'**
  String deleteBotTitle(String id);

  /// No description provided for @deleteBotBody.
  ///
  /// In id, this message translates to:
  /// **'Profil dihapus dan semua sesi yang ter-bind ke {id} akan dilepas. Tindakan ini tidak bisa dibatalkan.'**
  String deleteBotBody(String id);

  /// No description provided for @botDeleted.
  ///
  /// In id, this message translates to:
  /// **'Bot {id} dihapus.'**
  String botDeleted(String id);

  /// No description provided for @botNotFound.
  ///
  /// In id, this message translates to:
  /// **'Bot {id} tidak ditemukan.'**
  String botNotFound(String id);

  /// No description provided for @botDeleteFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal menghapus {id}: {error}'**
  String botDeleteFailed(String id, String error);

  /// No description provided for @bindingsSheetTitle.
  ///
  /// In id, this message translates to:
  /// **'Binding sesi — {name}'**
  String bindingsSheetTitle(String name);

  /// No description provided for @boundToThis.
  ///
  /// In id, this message translates to:
  /// **'ter-bind ke bot ini'**
  String get boundToThis;

  /// No description provided for @boundToBot.
  ///
  /// In id, this message translates to:
  /// **'ter-bind ke {bot}'**
  String boundToBot(String bot);

  /// No description provided for @notBound.
  ///
  /// In id, this message translates to:
  /// **'belum ter-bind'**
  String get notBound;

  /// No description provided for @unbindButton.
  ///
  /// In id, this message translates to:
  /// **'Unbind'**
  String get unbindButton;

  /// No description provided for @bindButton.
  ///
  /// In id, this message translates to:
  /// **'Bind'**
  String get bindButton;

  /// No description provided for @noBindableSessions.
  ///
  /// In id, this message translates to:
  /// **'Belum ada sesi yang bisa di-bind.'**
  String get noBindableSessions;

  /// No description provided for @boundReport.
  ///
  /// In id, this message translates to:
  /// **'{session} ter-bind ke {bot}.'**
  String boundReport(String session, String bot);

  /// No description provided for @unboundReport.
  ///
  /// In id, this message translates to:
  /// **'{session} dilepas dari {bot}.'**
  String unboundReport(String session, String bot);

  /// No description provided for @bindFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal bind {session} ke {bot}.'**
  String bindFailed(String session, String bot);

  /// No description provided for @unbindFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal unbind {session} dari {bot}.'**
  String unbindFailed(String session, String bot);

  /// No description provided for @allowlistToolCount.
  ///
  /// In id, this message translates to:
  /// **'allowlist {count} tool'**
  String allowlistToolCount(int count);

  /// No description provided for @boundSessionCount.
  ///
  /// In id, this message translates to:
  /// **'{count} sesi ter-bind'**
  String boundSessionCount(int count);

  /// No description provided for @greetingPresent.
  ///
  /// In id, this message translates to:
  /// **'greeting ada'**
  String get greetingPresent;

  /// No description provided for @bindingsTooltip.
  ///
  /// In id, this message translates to:
  /// **'Binding sesi'**
  String get bindingsTooltip;

  /// No description provided for @editProfileTooltip.
  ///
  /// In id, this message translates to:
  /// **'Edit profil'**
  String get editProfileTooltip;

  /// No description provided for @deleteBotTooltip.
  ///
  /// In id, this message translates to:
  /// **'Hapus bot'**
  String get deleteBotTooltip;

  /// No description provided for @createBotTitle.
  ///
  /// In id, this message translates to:
  /// **'Buat bot baru'**
  String get createBotTitle;

  /// No description provided for @editBotTitle.
  ///
  /// In id, this message translates to:
  /// **'Edit bot {id}'**
  String editBotTitle(String id);

  /// No description provided for @botIdHint.
  ///
  /// In id, this message translates to:
  /// **'asisten-riset'**
  String get botIdHint;

  /// No description provided for @botNameLabel.
  ///
  /// In id, this message translates to:
  /// **'Nama'**
  String get botNameLabel;

  /// No description provided for @botModelLabel.
  ///
  /// In id, this message translates to:
  /// **'Model (opsional)'**
  String get botModelLabel;

  /// No description provided for @botModelHint.
  ///
  /// In id, this message translates to:
  /// **'kosongkan untuk memakai model default'**
  String get botModelHint;

  /// No description provided for @botGreetingLabel.
  ///
  /// In id, this message translates to:
  /// **'Greeting (opsional)'**
  String get botGreetingLabel;

  /// No description provided for @botPersonaLabel.
  ///
  /// In id, this message translates to:
  /// **'Persona (opsional)'**
  String get botPersonaLabel;

  /// No description provided for @botAllowlistLabel.
  ///
  /// In id, this message translates to:
  /// **'Tool allowlist (pisah koma)'**
  String get botAllowlistLabel;

  /// No description provided for @botIdInvalid.
  ///
  /// In id, this message translates to:
  /// **'Huruf kecil/angka, \"-\" atau \"_\", mulai huruf/angka, maks 64.'**
  String get botIdInvalid;

  /// No description provided for @createButton.
  ///
  /// In id, this message translates to:
  /// **'Buat'**
  String get createButton;

  /// No description provided for @automationTitle.
  ///
  /// In id, this message translates to:
  /// **'Automation'**
  String get automationTitle;

  /// No description provided for @automationSubtitleEmpty.
  ///
  /// In id, this message translates to:
  /// **'Cron job scheduler daemon'**
  String get automationSubtitleEmpty;

  /// No description provided for @automationSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{count} job · {active} aktif · disimpan durabel di jobs.json'**
  String automationSubtitle(int count, int active);

  /// No description provided for @createJobTooltip.
  ///
  /// In id, this message translates to:
  /// **'Buat job baru'**
  String get createJobTooltip;

  /// No description provided for @noJobsData.
  ///
  /// In id, this message translates to:
  /// **'Belum ada data job — tekan ikon muat ulang untuk mengambil snapshot pertama.'**
  String get noJobsData;

  /// No description provided for @jobsEmptyGuide.
  ///
  /// In id, this message translates to:
  /// **'Belum ada job terjadwal. Buat cron (mis. 0 9 * * *) dan prompt; daemon menjalankan prompt pada jadwal persetujuan lewat kredensial siapa pun. Klik ikon + untuk membuat job pertama.'**
  String get jobsEmptyGuide;

  /// No description provided for @jobsGuide.
  ///
  /// In id, this message translates to:
  /// **'Job adalah prompt terjadwal yang berjalan pada scheduler daemon (tick ≈ 20 detik). missed_policy menentukan perilaku saat daemon mati: skip tidak mengirim ulang, run_once menjalankan sekali setelah hidup, catch_up mengejar semua jadwal terlewat.'**
  String get jobsGuide;

  /// No description provided for @jobToggleFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal mengubah job'**
  String get jobToggleFailed;

  /// No description provided for @jobTriggerFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal memicu job'**
  String get jobTriggerFailed;

  /// No description provided for @jobNotFoundPending.
  ///
  /// In id, this message translates to:
  /// **'job tidak ditemukan atau sedang delivery-pending'**
  String get jobNotFoundPending;

  /// No description provided for @createJobTitle.
  ///
  /// In id, this message translates to:
  /// **'Buat cron job'**
  String get createJobTitle;

  /// No description provided for @cronLabel.
  ///
  /// In id, this message translates to:
  /// **'Cron (5 field)'**
  String get cronLabel;

  /// No description provided for @cronInvalid.
  ///
  /// In id, this message translates to:
  /// **'wajib ekspresi cron 5 field'**
  String get cronInvalid;

  /// No description provided for @promptLabel.
  ///
  /// In id, this message translates to:
  /// **'Prompt'**
  String get promptLabel;

  /// No description provided for @promptHint.
  ///
  /// In id, this message translates to:
  /// **'Ringkas berita teknologi hari ini'**
  String get promptHint;

  /// No description provided for @promptRequired.
  ///
  /// In id, this message translates to:
  /// **'prompt wajib diisi'**
  String get promptRequired;

  /// No description provided for @channelLabel.
  ///
  /// In id, this message translates to:
  /// **'Channel (default http)'**
  String get channelLabel;

  /// No description provided for @channelRequired.
  ///
  /// In id, this message translates to:
  /// **'channel wajib diisi'**
  String get channelRequired;

  /// No description provided for @timezoneLabel.
  ///
  /// In id, this message translates to:
  /// **'Timezone IANA (default UTC)'**
  String get timezoneLabel;

  /// No description provided for @jobCreateFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal membuat job'**
  String get jobCreateFailed;

  /// No description provided for @deleteJobTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus job?'**
  String get deleteJobTitle;

  /// No description provided for @deleteJobBody.
  ///
  /// In id, this message translates to:
  /// **'Job \"{id}\" beserta jadwalnya dihapus permanen.'**
  String deleteJobBody(String id);

  /// No description provided for @jobNotFound.
  ///
  /// In id, this message translates to:
  /// **'job tidak ditemukan'**
  String get jobNotFound;

  /// No description provided for @jobDeleteFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal menghapus job'**
  String get jobDeleteFailed;

  String get deadLetterTitle;
  String get deadLetterEmpty;
  String get deadLetterReplay;
  String get deadLetterDiscard;
  String get deadLetterReplayTitle;
  String get deadLetterReplayBody;
  String get deadLetterDiscardTitle;
  String get deadLetterDiscardBody;
  String get deadLetterActionFailed;
  String get deadLetterDone;

  /// No description provided for @missedAgo.
  ///
  /// In id, this message translates to:
  /// **'terlewat {duration} lalu'**
  String missedAgo(String duration);

  /// No description provided for @withinDuration.
  ///
  /// In id, this message translates to:
  /// **'dalam {duration}'**
  String withinDuration(String duration);

  /// No description provided for @lastRunAt.
  ///
  /// In id, this message translates to:
  /// **'· terakhir {time}'**
  String lastRunAt(String time);

  /// No description provided for @durDays.
  ///
  /// In id, this message translates to:
  /// **'{n} hr'**
  String durDays(int n);

  /// No description provided for @durHours.
  ///
  /// In id, this message translates to:
  /// **'{n} j {m} m'**
  String durHours(int n, int m);

  /// No description provided for @durMinutes.
  ///
  /// In id, this message translates to:
  /// **'{n} m'**
  String durMinutes(int n);

  /// No description provided for @durSeconds.
  ///
  /// In id, this message translates to:
  /// **'{n} s'**
  String durSeconds(int n);

  /// No description provided for @noteOpenFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal membuka catatan: {error}'**
  String noteOpenFailed(String error);

  /// No description provided for @savedToast.
  ///
  /// In id, this message translates to:
  /// **'Tersimpan.'**
  String get savedToast;

  /// No description provided for @saveFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal menyimpan: {error}'**
  String saveFailed(String error);

  /// No description provided for @paletteTogglePreview.
  ///
  /// In id, this message translates to:
  /// **'Toggle pratinjau'**
  String get paletteTogglePreview;

  /// No description provided for @paletteSaveNote.
  ///
  /// In id, this message translates to:
  /// **'Simpan catatan'**
  String get paletteSaveNote;

  /// No description provided for @paletteShowLinks.
  ///
  /// In id, this message translates to:
  /// **'Tampilkan panel tautan (FR-20/21)'**
  String get paletteShowLinks;

  /// No description provided for @paletteOpen.
  ///
  /// In id, this message translates to:
  /// **'Buka: {path}'**
  String paletteOpen(String path);

  /// No description provided for @noTemplates.
  ///
  /// In id, this message translates to:
  /// **'Belum ada template (.simpul/templates/*.md).'**
  String get noTemplates;

  /// No description provided for @pickTemplateTitle.
  ///
  /// In id, this message translates to:
  /// **'Pilih template (FR-43)'**
  String get pickTemplateTitle;

  /// No description provided for @noteTitleFor.
  ///
  /// In id, this message translates to:
  /// **'Judul catatan ({name})'**
  String noteTitleFor(String name);

  /// No description provided for @noteExists.
  ///
  /// In id, this message translates to:
  /// **'Catatan sudah ada: {name}'**
  String noteExists(String name);

  /// No description provided for @noteCreated.
  ///
  /// In id, this message translates to:
  /// **'Catatan dibuat: {name}'**
  String noteCreated(String name);

  /// No description provided for @noteCreateFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal membuat catatan: {error}'**
  String noteCreateFailed(String error);

  /// No description provided for @htmlSaved.
  ///
  /// In id, this message translates to:
  /// **'HTML tersimpan: {path}'**
  String htmlSaved(String path);

  /// No description provided for @editorTitle.
  ///
  /// In id, this message translates to:
  /// **'Editor Catatan'**
  String get editorTitle;

  /// No description provided for @tooltipSplit.
  ///
  /// In id, this message translates to:
  /// **'Bagi layar editor + pratinjau (FR-15)'**
  String get tooltipSplit;

  /// No description provided for @tooltipFocus.
  ///
  /// In id, this message translates to:
  /// **'Mode fokus (FR-15)'**
  String get tooltipFocus;

  /// No description provided for @tooltipNoteChat.
  ///
  /// In id, this message translates to:
  /// **'Chat AI konteks catatan (AI-U01)'**
  String get tooltipNoteChat;

  /// No description provided for @tooltipIndexStatus.
  ///
  /// In id, this message translates to:
  /// **'Status indeks (NFR-O03)'**
  String get tooltipIndexStatus;

  /// No description provided for @tooltipPalette.
  ///
  /// In id, this message translates to:
  /// **'Command palette (Ctrl+K, FR-44)'**
  String get tooltipPalette;

  /// No description provided for @tooltipNewFromTemplate.
  ///
  /// In id, this message translates to:
  /// **'Catatan baru dari template (FR-43)'**
  String get tooltipNewFromTemplate;

  /// No description provided for @tooltipExportHtml.
  ///
  /// In id, this message translates to:
  /// **'Ekspor HTML (FR-71)'**
  String get tooltipExportHtml;

  /// No description provided for @tooltipUndo.
  ///
  /// In id, this message translates to:
  /// **'Undo (FR-16)'**
  String get tooltipUndo;

  /// No description provided for @tooltipRedo.
  ///
  /// In id, this message translates to:
  /// **'Redo (FR-16)'**
  String get tooltipRedo;

  /// No description provided for @tooltipEditMode.
  ///
  /// In id, this message translates to:
  /// **'Mode edit (FR-10)'**
  String get tooltipEditMode;

  /// No description provided for @tooltipPreview.
  ///
  /// In id, this message translates to:
  /// **'Pratinjau (FR-10)'**
  String get tooltipPreview;

  /// No description provided for @tooltipSave.
  ///
  /// In id, this message translates to:
  /// **'Simpan atomik (FR-17)'**
  String get tooltipSave;

  /// No description provided for @vaultPathHint.
  ///
  /// In id, this message translates to:
  /// **'Path vault lokal (mis. ~/vault)'**
  String get vaultPathHint;

  /// No description provided for @openButton.
  ///
  /// In id, this message translates to:
  /// **'Buka'**
  String get openButton;

  /// No description provided for @openToEdit.
  ///
  /// In id, this message translates to:
  /// **'Buka catatan untuk mulai mengedit.'**
  String get openToEdit;

  /// No description provided for @markdownHint.
  ///
  /// In id, this message translates to:
  /// **'Tulis markdown di sini…'**
  String get markdownHint;

  /// No description provided for @linksPanel.
  ///
  /// In id, this message translates to:
  /// **'Tautan (FR-20/21): {backlinks} backlink, {outgoing} keluar, {broken} rusak'**
  String linksPanel(int backlinks, int outgoing, int broken);

  /// No description provided for @backlinksLabel.
  ///
  /// In id, this message translates to:
  /// **'Backlink'**
  String get backlinksLabel;

  /// No description provided for @outgoingLabel.
  ///
  /// In id, this message translates to:
  /// **'Tautan keluar'**
  String get outgoingLabel;

  /// No description provided for @curatedSaved.
  ///
  /// In id, this message translates to:
  /// **'Kurasi {file} tersimpan'**
  String curatedSaved(String file);

  /// No description provided for @addLayerEntry.
  ///
  /// In id, this message translates to:
  /// **'Tambah entri lapisan'**
  String get addLayerEntry;

  /// No description provided for @layerFieldLabel.
  ///
  /// In id, this message translates to:
  /// **'Lapisan'**
  String get layerFieldLabel;

  /// No description provided for @textLabel.
  ///
  /// In id, this message translates to:
  /// **'Teks'**
  String get textLabel;

  /// No description provided for @tagsLabel.
  ///
  /// In id, this message translates to:
  /// **'Tag (pisahkan koma)'**
  String get tagsLabel;

  /// No description provided for @addButton.
  ///
  /// In id, this message translates to:
  /// **'Tambah'**
  String get addButton;

  /// No description provided for @layerEntryAdded.
  ///
  /// In id, this message translates to:
  /// **'Entri lapisan ditambahkan'**
  String get layerEntryAdded;

  /// No description provided for @memorySubtitle.
  ///
  /// In id, this message translates to:
  /// **'{facts} fakta · {layerEntries} entri berlapis · {ragChunks} chunk RAG'**
  String memorySubtitle(int facts, int layerEntries, int ragChunks);

  /// No description provided for @factsTab.
  ///
  /// In id, this message translates to:
  /// **'Fakta'**
  String get factsTab;

  /// No description provided for @curatedTab.
  ///
  /// In id, this message translates to:
  /// **'Kurasi'**
  String get curatedTab;

  /// No description provided for @layersTab.
  ///
  /// In id, this message translates to:
  /// **'Lapisan'**
  String get layersTab;

  /// No description provided for @ragTab.
  ///
  /// In id, this message translates to:
  /// **'RAG'**
  String get ragTab;

  /// No description provided for @timelineTab.
  ///
  /// In id, this message translates to:
  /// **'Timeline'**
  String get timelineTab;

  /// No description provided for @emptyLabel.
  ///
  /// In id, this message translates to:
  /// **'Kosong'**
  String get emptyLabel;

  /// No description provided for @deleteMemoryTooltip.
  ///
  /// In id, this message translates to:
  /// **'Hapus memori'**
  String get deleteMemoryTooltip;

  /// No description provided for @deleteMemoryTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus memori?'**
  String get deleteMemoryTitle;

  /// No description provided for @deleteMemoryBody.
  ///
  /// In id, this message translates to:
  /// **'Fakta ini akan dihapus dari penyimpanan Tiko.'**
  String get deleteMemoryBody;

  /// No description provided for @rejectMemory.
  ///
  /// In id, this message translates to:
  /// **'Tolak'**
  String get rejectMemory;

  /// No description provided for @memoryReviewSuccess.
  ///
  /// In id, this message translates to:
  /// **'Keputusan tinjau memori tersimpan.'**
  String get memoryReviewSuccess;

  /// No description provided for @memoryReviewFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal meninjau memori: {error}'**
  String memoryReviewFailed(String error);

  /// No description provided for @memoryReviewNotFound.
  ///
  /// In id, this message translates to:
  /// **'Memori tidak ditemukan atau sudah berubah.'**
  String get memoryReviewNotFound;

  /// No description provided for @editMemoryTooltip.
  ///
  /// In id, this message translates to:
  /// **'Edit memori'**
  String get editMemoryTooltip;

  /// No description provided for @editMemoryTitle.
  ///
  /// In id, this message translates to:
  /// **'Edit fakta memori'**
  String get editMemoryTitle;

  /// No description provided for @editMemoryText.
  ///
  /// In id, this message translates to:
  /// **'Teks fakta'**
  String get editMemoryText;

  /// No description provided for @memoryOwnerLabel.
  ///
  /// In id, this message translates to:
  /// **'Owner (wajib untuk fakta legacy)'**
  String get memoryOwnerLabel;

  /// No description provided for @memoryEditSuccess.
  ///
  /// In id, this message translates to:
  /// **'Perubahan tersimpan sebagai kandidat; tinjau sebelum dipakai.'**
  String get memoryEditSuccess;

  /// No description provided for @memoryEditInvalid.
  ///
  /// In id, this message translates to:
  /// **'Teks tidak boleh kosong; owner wajib untuk fakta legacy.'**
  String get memoryEditInvalid;

  /// No description provided for @memoryEditNotFound.
  ///
  /// In id, this message translates to:
  /// **'Memori tidak ditemukan atau owner tidak cocok.'**
  String get memoryEditNotFound;

  /// No description provided for @memoryPendingStatus.
  ///
  /// In id, this message translates to:
  /// **'Menunggu tinjau'**
  String get memoryPendingStatus;

  /// No description provided for @memoryRejectedStatus.
  ///
  /// In id, this message translates to:
  /// **'Ditolak'**
  String get memoryRejectedStatus;

  /// No description provided for @noSnapshot.
  ///
  /// In id, this message translates to:
  /// **'Belum ada snapshot — tekan refresh.'**
  String get noSnapshot;

  /// No description provided for @charsBudget.
  ///
  /// In id, this message translates to:
  /// **'{used}/{budget} karakter'**
  String charsBudget(int used, int budget);

  /// No description provided for @curatedMemoryHint.
  ///
  /// In id, this message translates to:
  /// **'Fakta kurasi'**
  String get curatedMemoryHint;

  /// No description provided for @curatedUserHint.
  ///
  /// In id, this message translates to:
  /// **'Profil pengguna'**
  String get curatedUserHint;

  /// No description provided for @saveButton.
  ///
  /// In id, this message translates to:
  /// **'Simpan'**
  String get saveButton;

  /// No description provided for @noLayerEntries.
  ///
  /// In id, this message translates to:
  /// **'Belum ada entri berlapis.'**
  String get noLayerEntries;

  /// No description provided for @layerStatsEntry.
  ///
  /// In id, this message translates to:
  /// **'{layer}: {count} entri'**
  String layerStatsEntry(String layer, int count);

  /// No description provided for @ragSummary.
  ///
  /// In id, this message translates to:
  /// **'{chunks} chunk dalam {docs} dokumen'**
  String ragSummary(int chunks, int docs);

  /// No description provided for @truncatedSuffix.
  ///
  /// In id, this message translates to:
  /// **' (terpotong)'**
  String get truncatedSuffix;

  /// No description provided for @docChunks.
  ///
  /// In id, this message translates to:
  /// **'{chunks} chunk · {chars} karakter'**
  String docChunks(int chunks, int chars);

  /// No description provided for @deleteLayerTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus entri lapisan?'**
  String get deleteLayerTitle;

  /// No description provided for @deleteLayerBody.
  ///
  /// In id, this message translates to:
  /// **'Entri akan dihapus dari memori berlapis.'**
  String get deleteLayerBody;

  /// No description provided for @layerEntryDeleted.
  ///
  /// In id, this message translates to:
  /// **'Entri lapisan dihapus'**
  String get layerEntryDeleted;

  /// No description provided for @noText.
  ///
  /// In id, this message translates to:
  /// **'(tanpa teks)'**
  String get noText;

  /// No description provided for @createdAtLabel.
  ///
  /// In id, this message translates to:
  /// **'dibuat {time}'**
  String createdAtLabel(String time);

  /// No description provided for @accessSuffix.
  ///
  /// In id, this message translates to:
  /// **'· akses {count}x'**
  String accessSuffix(int count);

  /// No description provided for @ownerSuffix.
  ///
  /// In id, this message translates to:
  /// **'· owner {owner}'**
  String ownerSuffix(String owner);

  /// No description provided for @sessionSuffix.
  ///
  /// In id, this message translates to:
  /// **'· sesi {session}'**
  String sessionSuffix(String session);

  /// No description provided for @layerEpisodic.
  ///
  /// In id, this message translates to:
  /// **'episodik'**
  String get layerEpisodic;

  /// No description provided for @layerProcedural.
  ///
  /// In id, this message translates to:
  /// **'prosedral'**
  String get layerProcedural;

  /// No description provided for @layerSemantic.
  ///
  /// In id, this message translates to:
  /// **'semantik'**
  String get layerSemantic;

  /// No description provided for @providersSubtitleEmpty.
  ///
  /// In id, this message translates to:
  /// **'Provider & model'**
  String get providersSubtitleEmpty;

  /// No description provided for @providersSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{count} provider · default: {defaultId} · {overrides} override sesi'**
  String providersSubtitle(int count, String defaultId, int overrides);

  /// No description provided for @setSessionOverrideTooltip.
  ///
  /// In id, this message translates to:
  /// **'Set override sesi'**
  String get setSessionOverrideTooltip;

  /// No description provided for @noProviderData.
  ///
  /// In id, this message translates to:
  /// **'Belum ada data provider.'**
  String get noProviderData;

  /// No description provided for @tierRoutingTitle.
  ///
  /// In id, this message translates to:
  /// **'Tier routing'**
  String get tierRoutingTitle;

  /// No description provided for @tierRoute.
  ///
  /// In id, this message translates to:
  /// **'tier {tier} → {target}'**
  String tierRoute(String tier, String target);

  /// No description provided for @sessionOverridesTitle.
  ///
  /// In id, this message translates to:
  /// **'Override sesi ({count})'**
  String sessionOverridesTitle(int count);

  /// No description provided for @noOverrides.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada override — semua sesi memakai provider default router.'**
  String get noOverrides;

  /// No description provided for @overrideSuffix.
  ///
  /// In id, this message translates to:
  /// **'override → {value}'**
  String overrideSuffix(String value);

  /// No description provided for @resetDefault.
  ///
  /// In id, this message translates to:
  /// **'Reset default'**
  String get resetDefault;

  /// No description provided for @overridableSessionsTitle.
  ///
  /// In id, this message translates to:
  /// **'Sesi yang bisa di-override'**
  String get overridableSessionsTitle;

  /// No description provided for @setOverrideTitle.
  ///
  /// In id, this message translates to:
  /// **'Set override sesi'**
  String get setOverrideTitle;

  /// No description provided for @sessionIdLabel.
  ///
  /// In id, this message translates to:
  /// **'Session id'**
  String get sessionIdLabel;

  /// No description provided for @providerLabel.
  ///
  /// In id, this message translates to:
  /// **'Provider'**
  String get providerLabel;

  /// No description provided for @sessionResetToast.
  ///
  /// In id, this message translates to:
  /// **'Sesi {session} kembali memakai provider default.'**
  String sessionResetToast(String session);

  /// No description provided for @sessionProviderToast.
  ///
  /// In id, this message translates to:
  /// **'Sesi {session} memakai provider: {provider}.'**
  String sessionProviderToast(String session, String provider);

  /// No description provided for @unknownProviderToast.
  ///
  /// In id, this message translates to:
  /// **'Provider {provider} tidak dikenal.'**
  String unknownProviderToast(String provider);

  /// No description provided for @setProviderFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal set provider sesi {session}: {error}'**
  String setProviderFailed(String session, String error);

  /// No description provided for @resetFailedToast.
  ///
  /// In id, this message translates to:
  /// **'Gagal mereset sesi {session}.'**
  String resetFailedToast(String session);

  /// No description provided for @resetProviderFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal mereset sesi {session}: {error}'**
  String resetProviderFailed(String session, String error);

  /// No description provided for @powerSaverPaused.
  ///
  /// In id, this message translates to:
  /// **'Mode hemat daya: AI dijeda sampai perangkat dicolokkan.'**
  String get powerSaverPaused;

  /// No description provided for @askFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal: {error}'**
  String askFailed(String error);

  /// No description provided for @approvalTitle.
  ///
  /// In id, this message translates to:
  /// **'Persetujuan AI (AI-41)'**
  String get approvalTitle;

  /// No description provided for @denyButton.
  ///
  /// In id, this message translates to:
  /// **'Tolak'**
  String get denyButton;

  /// No description provided for @allowOnceButton.
  ///
  /// In id, this message translates to:
  /// **'Izinkan sekali ini'**
  String get allowOnceButton;

  /// No description provided for @ramUsageTooltip.
  ///
  /// In id, this message translates to:
  /// **'Penggunaan RAM proses (AI-U03)'**
  String get ramUsageTooltip;

  /// No description provided for @resumeAiTooltip.
  ///
  /// In id, this message translates to:
  /// **'Lanjutkan AI'**
  String get resumeAiTooltip;

  /// No description provided for @pauseAiTooltip.
  ///
  /// In id, this message translates to:
  /// **'Jeda AI (AI-U03)'**
  String get pauseAiTooltip;

  /// No description provided for @aiPaused.
  ///
  /// In id, this message translates to:
  /// **'AI dijeda (AI-U03).'**
  String get aiPaused;

  /// No description provided for @contextScopeLabel.
  ///
  /// In id, this message translates to:
  /// **'Cakupan konteks (AI-U01)'**
  String get contextScopeLabel;

  /// No description provided for @scopeThisNote.
  ///
  /// In id, this message translates to:
  /// **'Catatan ini'**
  String get scopeThisNote;

  /// No description provided for @scopeThisFolder.
  ///
  /// In id, this message translates to:
  /// **'Folder catatan ini'**
  String get scopeThisFolder;

  /// No description provided for @scopeVault.
  ///
  /// In id, this message translates to:
  /// **'Seluruh vault'**
  String get scopeVault;

  /// No description provided for @askHint.
  ///
  /// In id, this message translates to:
  /// **'Tanya tentang catatan ini...'**
  String get askHint;

  /// No description provided for @aiPausedShort.
  ///
  /// In id, this message translates to:
  /// **'AI dijeda'**
  String get aiPausedShort;

  /// No description provided for @powerSaverActiveTooltip.
  ///
  /// In id, this message translates to:
  /// **'Mode hemat daya aktif'**
  String get powerSaverActiveTooltip;

  /// No description provided for @askLocalAi.
  ///
  /// In id, this message translates to:
  /// **'Tanya AI lokal'**
  String get askLocalAi;

  /// No description provided for @localAiHint.
  ///
  /// In id, this message translates to:
  /// **'AI lokal (Ollama) akan menjawab memakai konteks catatan. Sumber dan jumlah token ditampilkan di bawah jawaban (AI-U02).'**
  String get localAiHint;

  /// No description provided for @contextTokens.
  ///
  /// In id, this message translates to:
  /// **'Konteks: ~{tokens} token (AI-U02)'**
  String contextTokens(int tokens);

  /// No description provided for @scoreSuffix.
  ///
  /// In id, this message translates to:
  /// **'• skor {score}'**
  String scoreSuffix(String score);

  /// No description provided for @insertToNote.
  ///
  /// In id, this message translates to:
  /// **'Sisipkan ke catatan (AI-U05)'**
  String get insertToNote;

  /// No description provided for @skillsSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{count} skill · lifecycle & feedback'**
  String skillsSubtitle(Object count);

  /// No description provided for @filterSkillsHint.
  ///
  /// In id, this message translates to:
  /// **'Saring slug, nama, atau status…'**
  String get filterSkillsHint;

  /// No description provided for @noSkillsRegistered.
  ///
  /// In id, this message translates to:
  /// **'Belum ada skill terdaftar. Buat dari halaman Training (distilasi skill) atau impor paket .skill dari tim lain.'**
  String get noSkillsRegistered;

  /// No description provided for @noSkillsMatch.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada skill yang cocok.'**
  String get noSkillsMatch;

  /// No description provided for @actionOkToast.
  ///
  /// In id, this message translates to:
  /// **'{slug}: {stage} OK{message}'**
  String actionOkToast(String slug, String stage, String message);

  /// No description provided for @actionFailToast.
  ///
  /// In id, this message translates to:
  /// **'{slug}: gagal — {message}'**
  String actionFailToast(String slug, String message);

  /// No description provided for @lifecycleActionFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal {action} {slug}: {error}'**
  String lifecycleActionFailed(String action, String slug, String error);

  /// No description provided for @approvedBy.
  ///
  /// In id, this message translates to:
  /// **'disetujui oleh {by}'**
  String approvedBy(String by);

  /// No description provided for @usesCount.
  ///
  /// In id, this message translates to:
  /// **'uses {n}'**
  String usesCount(int n);

  /// No description provided for @successPct.
  ///
  /// In id, this message translates to:
  /// **'sukses {rate}%'**
  String successPct(String rate);

  /// No description provided for @gateHistoryTitle.
  ///
  /// In id, this message translates to:
  /// **'Riwayat gate {slug}'**
  String gateHistoryTitle(String slug);

  /// No description provided for @noGateHistory.
  ///
  /// In id, this message translates to:
  /// **'Belum ada riwayat gate.'**
  String get noGateHistory;

  /// No description provided for @feedbackPositiveTooltip.
  ///
  /// In id, this message translates to:
  /// **'Feedback positif untuk {slug}'**
  String feedbackPositiveTooltip(String slug);

  /// No description provided for @feedbackNegativeTooltip.
  ///
  /// In id, this message translates to:
  /// **'Feedback negatif untuk {slug}'**
  String feedbackNegativeTooltip(String slug);

  /// No description provided for @feedbackNotAllowedTooltip.
  ///
  /// In id, this message translates to:
  /// **'Feedback hanya untuk skill trial/approved'**
  String get feedbackNotAllowedTooltip;

  /// No description provided for @lifecycleActionsTooltip.
  ///
  /// In id, this message translates to:
  /// **'Aksi lifecycle'**
  String get lifecycleActionsTooltip;

  /// No description provided for @evaluateAction.
  ///
  /// In id, this message translates to:
  /// **'Evaluate (scan + golden)'**
  String get evaluateAction;

  /// No description provided for @approveAction.
  ///
  /// In id, this message translates to:
  /// **'Approve (promosikan)'**
  String get approveAction;

  /// No description provided for @rollbackAction.
  ///
  /// In id, this message translates to:
  /// **'Rollback ke draft'**
  String get rollbackAction;

  /// No description provided for @graphTitle.
  ///
  /// In id, this message translates to:
  /// **'Graf Vault (Simpul)'**
  String get graphTitle;

  /// No description provided for @loadingGraph.
  ///
  /// In id, this message translates to:
  /// **'Memuat graf...'**
  String get loadingGraph;

  /// No description provided for @vaultNotLoaded.
  ///
  /// In id, this message translates to:
  /// **'Vault belum dimuat'**
  String get vaultNotLoaded;

  /// No description provided for @loadButton.
  ///
  /// In id, this message translates to:
  /// **'Muat'**
  String get loadButton;

  /// No description provided for @filterGraphHint.
  ///
  /// In id, this message translates to:
  /// **'Filter: teks bebas atau tag:x (GRA-03)'**
  String get filterGraphHint;

  /// No description provided for @timelineTooltip.
  ///
  /// In id, this message translates to:
  /// **'Garis waktu catatan (GRA-05)'**
  String get timelineTooltip;

  /// No description provided for @nodeListTooltip.
  ///
  /// In id, this message translates to:
  /// **'Daftar node (GRA-R07)'**
  String get nodeListTooltip;

  /// No description provided for @jumpHint.
  ///
  /// In id, this message translates to:
  /// **'Cari node lalu lompat (GRA-I03)'**
  String get jumpHint;

  /// No description provided for @jumpButton.
  ///
  /// In id, this message translates to:
  /// **'Lompat'**
  String get jumpButton;

  /// No description provided for @physicsTitle.
  ///
  /// In id, this message translates to:
  /// **'Fisika Layout (GRA-17)'**
  String get physicsTitle;

  /// No description provided for @repulsionLabel.
  ///
  /// In id, this message translates to:
  /// **'Repulsi: {value}'**
  String repulsionLabel(String value);

  /// No description provided for @springLengthLabel.
  ///
  /// In id, this message translates to:
  /// **'Panjang pegas: {value}'**
  String springLengthLabel(String value);

  /// No description provided for @degreeSuffix.
  ///
  /// In id, this message translates to:
  /// **'derajat {degree}'**
  String degreeSuffix(int degree);

  /// No description provided for @nodeNotFoundToast.
  ///
  /// In id, this message translates to:
  /// **'Node tidak ditemukan: {query}'**
  String nodeNotFoundToast(String query);

  /// No description provided for @statusLoading.
  ///
  /// In id, this message translates to:
  /// **'Memuat...'**
  String get statusLoading;

  /// No description provided for @statusNoGraph.
  ///
  /// In id, this message translates to:
  /// **'Belum ada graf — isi path vault lalu Muat.'**
  String get statusNoGraph;

  /// No description provided for @statusGraph.
  ///
  /// In id, this message translates to:
  /// **'node: {nodes} | edge: {edges} | iterasi: {iterations} | warm start: {warm}'**
  String statusGraph(int nodes, int edges, int iterations, String warm);

  /// No description provided for @securitySubtitleEmpty.
  ///
  /// In id, this message translates to:
  /// **'Status keamanan runtime'**
  String get securitySubtitleEmpty;

  /// No description provided for @securitySubtitle.
  ///
  /// In id, this message translates to:
  /// **'{label} · {plugins} plugin · {sessions} sesi aktif'**
  String securitySubtitle(String label, int plugins, int sessions);

  /// No description provided for @noSecurityData.
  ///
  /// In id, this message translates to:
  /// **'Belum ada data keamanan.'**
  String get noSecurityData;

  /// No description provided for @panicPill.
  ///
  /// In id, this message translates to:
  /// **'PANIC aktif'**
  String get panicPill;

  /// No description provided for @stopRequestPill.
  ///
  /// In id, this message translates to:
  /// **'stop request aktif'**
  String get stopRequestPill;

  /// No description provided for @credsEncrypted.
  ///
  /// In id, this message translates to:
  /// **'kredensial terenkripsi at-rest'**
  String get credsEncrypted;

  /// No description provided for @credsPlaintext.
  ///
  /// In id, this message translates to:
  /// **'kredensial plaintext (chmod 600)'**
  String get credsPlaintext;

  /// No description provided for @activeSessionsLine.
  ///
  /// In id, this message translates to:
  /// **'Sesi aktif: {count}'**
  String activeSessionsLine(int count);

  /// No description provided for @anomalyActive.
  ///
  /// In id, this message translates to:
  /// **'Detektor aktif · karantina hari ini {used}/{max} skill dengan lonjakan token (baseline statistik per skill)'**
  String anomalyActive(int used, int max);

  /// No description provided for @anomalyInactive.
  ///
  /// In id, this message translates to:
  /// **'Detektor nonaktif (opt-in via config security.token_anomaly)'**
  String get anomalyInactive;

  /// No description provided for @baselineSamples.
  ///
  /// In id, this message translates to:
  /// **'{slug}: {samples} sampel baseline'**
  String baselineSamples(String slug, int samples);

  /// No description provided for @pendingConsent.
  ///
  /// In id, this message translates to:
  /// **'menunggu consent'**
  String get pendingConsent;

  /// No description provided for @grantedCount.
  ///
  /// In id, this message translates to:
  /// **'{count} izin'**
  String grantedCount(int count);

  /// No description provided for @notRegistered.
  ///
  /// In id, this message translates to:
  /// **'tidak terdaftar'**
  String get notRegistered;

  /// No description provided for @guardRateLine.
  ///
  /// In id, this message translates to:
  /// **'PromptGuard: {blocked} turn diblokir, {sanitized} turn disanitasi (sejak start) · rate anomaly: >{max} pesan/{window}s per user dianggap anomali'**
  String guardRateLine(int blocked, int sanitized, int max, int window);

  /// No description provided for @lastAuditTitle.
  ///
  /// In id, this message translates to:
  /// **'Audit terakhir ({total} entri di memori)'**
  String lastAuditTitle(int total);

  /// No description provided for @noAuditEntries.
  ///
  /// In id, this message translates to:
  /// **'Belum ada entri audit.'**
  String get noAuditEntries;

  /// No description provided for @artifactsSubtitleEmpty.
  ///
  /// In id, this message translates to:
  /// **'Browser file workspace (read-only)'**
  String get artifactsSubtitleEmpty;

  /// No description provided for @filesCount.
  ///
  /// In id, this message translates to:
  /// **'{count} file'**
  String filesCount(int count);

  /// No description provided for @rootDir.
  ///
  /// In id, this message translates to:
  /// **'root'**
  String get rootDir;

  /// No description provided for @sessionLabel.
  ///
  /// In id, this message translates to:
  /// **'Sesi'**
  String get sessionLabel;

  /// No description provided for @allSessions.
  ///
  /// In id, this message translates to:
  /// **'Semua sesi'**
  String get allSessions;

  /// No description provided for @noArtifactData.
  ///
  /// In id, this message translates to:
  /// **'Belum ada data artifacts.'**
  String get noArtifactData;

  /// No description provided for @upDirectory.
  ///
  /// In id, this message translates to:
  /// **'.. (naik)'**
  String get upDirectory;

  /// No description provided for @devFrameTooltip.
  ///
  /// In id, this message translates to:
  /// **'Mode pengembang frame (NFR-O01)'**
  String get devFrameTooltip;

  /// No description provided for @noPluginsRegistered.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada plugin terdaftar.'**
  String get noPluginsRegistered;

  /// No description provided for @runsSubtitleEmpty.
  ///
  /// In id, this message translates to:
  /// **'Inspeksi turn agent: aktif, langkah tool, subagent'**
  String get runsSubtitleEmpty;

  /// No description provided for @runsSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{active} aktif · {recent} riwayat{truncated} · {total} run'**
  String runsSubtitle(int active, int recent, String truncated, int total);

  /// No description provided for @sectionActive.
  ///
  /// In id, this message translates to:
  /// **'AKTIF'**
  String get sectionActive;

  /// No description provided for @sectionHistory.
  ///
  /// In id, this message translates to:
  /// **'RIWAYAT'**
  String get sectionHistory;

  /// No description provided for @sectionCost.
  ///
  /// In id, this message translates to:
  /// **'BIAYA/TOKEN ({days} HARI)'**
  String sectionCost(int days);

  /// No description provided for @sectionTeamRuns.
  ///
  /// In id, this message translates to:
  /// **'RUN TEAM (Fase C)'**
  String get sectionTeamRuns;

  /// No description provided for @noTeamRuns.
  ///
  /// In id, this message translates to:
  /// **'Belum ada run tim terekam.'**
  String get noTeamRuns;

  /// No description provided for @costSummaryLine.
  ///
  /// In id, this message translates to:
  /// **'{turns} turn · {tokens} token · {tools} tool · sukses {rate}'**
  String costSummaryLine(int turns, int tokens, int tools, String rate);

  /// No description provided for @noActivityWindow.
  ///
  /// In id, this message translates to:
  /// **'Belum ada aktivitas dalam jendela {days} hari.'**
  String noActivityWindow(int days);

  /// No description provided for @costHeaderTurn.
  ///
  /// In id, this message translates to:
  /// **'TURN'**
  String get costHeaderTurn;

  /// No description provided for @costHeaderToken.
  ///
  /// In id, this message translates to:
  /// **'TOKEN'**
  String get costHeaderToken;

  /// No description provided for @costHeaderSuccess.
  ///
  /// In id, this message translates to:
  /// **'SUKSES'**
  String get costHeaderSuccess;

  /// No description provided for @badgeSuccess.
  ///
  /// In id, this message translates to:
  /// **'SUKSES'**
  String get badgeSuccess;

  /// No description provided for @subagentFrom.
  ///
  /// In id, this message translates to:
  /// **'subagent dari {parent}'**
  String subagentFrom(String parent);

  /// No description provided for @tokensSuffix.
  ///
  /// In id, this message translates to:
  /// **'{n} token'**
  String tokensSuffix(int n);

  /// No description provided for @noAnswerYet.
  ///
  /// In id, this message translates to:
  /// **'Jawaban/kesalahan belum ada.'**
  String get noAnswerYet;

  /// No description provided for @noToolCalls.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada panggilan tool dalam run ini.'**
  String get noToolCalls;

  /// No description provided for @toolStepsTitle.
  ///
  /// In id, this message translates to:
  /// **'Langkah tool {count}:'**
  String toolStepsTitle(int count);

  /// No description provided for @noGoal.
  ///
  /// In id, this message translates to:
  /// **'(tanpa tujuan)'**
  String get noGoal;

  /// No description provided for @teamRunSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{runId} · rencana {plan} tugas · {tokens} token'**
  String teamRunSubtitle(String runId, int plan, String tokens);

  /// No description provided for @dagRunTitle.
  ///
  /// In id, this message translates to:
  /// **'DAG run {runId}'**
  String dagRunTitle(String runId);

  /// No description provided for @closeButton.
  ///
  /// In id, this message translates to:
  /// **'Tutup'**
  String get closeButton;

  /// No description provided for @dagHeaderLine.
  ///
  /// In id, this message translates to:
  /// **'{goal} · rencana: {source}'**
  String dagHeaderLine(String goal, String source);

  /// No description provided for @noDagPlan.
  ///
  /// In id, this message translates to:
  /// **'Rencana DAG tidak tersedia pada laporan ini.'**
  String get noDagPlan;

  /// No description provided for @taskOk.
  ///
  /// In id, this message translates to:
  /// **'ok'**
  String get taskOk;

  /// No description provided for @taskFailed.
  ///
  /// In id, this message translates to:
  /// **'gagal'**
  String get taskFailed;

  /// No description provided for @synthesisTitle.
  ///
  /// In id, this message translates to:
  /// **'Sintesis'**
  String get synthesisTitle;

  /// No description provided for @emptySynthesis.
  ///
  /// In id, this message translates to:
  /// **'(synthesis kosong)'**
  String get emptySynthesis;

  /// No description provided for @reviewTitle.
  ///
  /// In id, this message translates to:
  /// **'Review'**
  String get reviewTitle;

  /// No description provided for @surfacesSubtitleEmpty.
  ///
  /// In id, this message translates to:
  /// **'UI generatif A2UI: perlu refresh untuk memuat'**
  String get surfacesSubtitleEmpty;

  /// No description provided for @surfacesSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{count} surface tersimpan · fail-closed'**
  String surfacesSubtitle(int count);

  /// No description provided for @noSurfaces.
  ///
  /// In id, this message translates to:
  /// **'Belum ada surface. Minta agent merender UI dengan tool render_a2ui.'**
  String get noSurfaces;

  /// No description provided for @deleteSurfaceTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus surface?'**
  String get deleteSurfaceTitle;

  /// No description provided for @deleteSurfaceBody.
  ///
  /// In id, this message translates to:
  /// **'{id} beserta snapshot disk-nya akan dihapus.'**
  String deleteSurfaceBody(String id);

  /// No description provided for @deleteSurfaceTooltip.
  ///
  /// In id, this message translates to:
  /// **'Hapus surface'**
  String get deleteSurfaceTooltip;

  /// No description provided for @noSurfaceId.
  ///
  /// In id, this message translates to:
  /// **'(tanpa id)'**
  String get noSurfaceId;

  /// No description provided for @surfaceNotFound.
  ///
  /// In id, this message translates to:
  /// **'Surface \"{id}\" tidak ditemukan.'**
  String surfaceNotFound(String id);

  /// No description provided for @surfaceDetailTitle.
  ///
  /// In id, this message translates to:
  /// **'Surface {id}'**
  String surfaceDetailTitle(String id);

  /// No description provided for @componentCount.
  ///
  /// In id, this message translates to:
  /// **'{count} komponen'**
  String componentCount(int count);

  /// No description provided for @smartHomeExecResult.
  ///
  /// In id, this message translates to:
  /// **'Eksekusi {device}: {result}'**
  String smartHomeExecResult(String device, String result);

  /// No description provided for @smartHomeExecFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal eksekusi: {error}'**
  String smartHomeExecFailed(String error);

  /// No description provided for @smartHomeExecTitle.
  ///
  /// In id, this message translates to:
  /// **'Eksekusi: {device}'**
  String smartHomeExecTitle(String device);

  /// No description provided for @commandLabel.
  ///
  /// In id, this message translates to:
  /// **'Perintah (JSON objek)'**
  String get commandLabel;

  /// No description provided for @sendButton.
  ///
  /// In id, this message translates to:
  /// **'Kirim'**
  String get sendButton;

  /// No description provided for @smartHomeSubtitleEmpty.
  ///
  /// In id, this message translates to:
  /// **'Perangkat Home Assistant / Tuya / eWeLink via agentd'**
  String get smartHomeSubtitleEmpty;

  /// No description provided for @smartHomeSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{providers} provider · {devices} perangkat · eksekusi lewat approval gate'**
  String smartHomeSubtitle(int providers, int devices);

  /// No description provided for @smartHomeUnavailable.
  ///
  /// In id, this message translates to:
  /// **'Smart-home tidak tersedia.'**
  String get smartHomeUnavailable;

  /// No description provided for @smartHomeNoDevices.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada perangkat. Pastikan env provider (TIKO_HOME_ASSISTANT_URL/TOKEN, TIKO_TUYA_*, TIKO_EWELINK_*) terpasang di daemon.'**
  String get smartHomeNoDevices;

  /// No description provided for @pluginsSubtitleEmpty.
  ///
  /// In id, this message translates to:
  /// **'Plugin, tools, MCP'**
  String get pluginsSubtitleEmpty;

  /// No description provided for @pluginsSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{plugins} plugin ({pending} menunggu consent) · {tools} tools · {mcp} server MCP'**
  String pluginsSubtitle(int plugins, int pending, int tools, int mcp);

  /// No description provided for @noPluginData.
  ///
  /// In id, this message translates to:
  /// **'Belum ada data plugin.'**
  String get noPluginData;

  /// No description provided for @toolsRegisteredTitle.
  ///
  /// In id, this message translates to:
  /// **'Tools terdaftar ({count})'**
  String toolsRegisteredTitle(int count);

  /// No description provided for @emptyToolRegistry.
  ///
  /// In id, this message translates to:
  /// **'Registry host kosong.'**
  String get emptyToolRegistry;

  /// No description provided for @toolTimeoutSuffix.
  ///
  /// In id, this message translates to:
  /// **'timeout {sec}s'**
  String toolTimeoutSuffix(int sec);

  /// No description provided for @toolDescriptionWithTimeout.
  ///
  /// In id, this message translates to:
  /// **'{description} · timeout {sec}s'**
  String toolDescriptionWithTimeout(String description, int sec);

  /// No description provided for @mcpServersTitle.
  ///
  /// In id, this message translates to:
  /// **'Server MCP ({count})'**
  String mcpServersTitle(int count);

  /// No description provided for @recentPluginEventsTitle.
  ///
  /// In id, this message translates to:
  /// **'Event plugin terakhir'**
  String get recentPluginEventsTitle;

  /// No description provided for @consentFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal consent {action} untuk {plugin}: {error}'**
  String consentFailed(String action, String plugin, String error);

  /// No description provided for @grantedBadge.
  ///
  /// In id, this message translates to:
  /// **'ok·{perm}'**
  String grantedBadge(String perm);

  /// No description provided for @requestedBadge.
  ///
  /// In id, this message translates to:
  /// **'diminta·{perm}'**
  String requestedBadge(String perm);

  /// No description provided for @approveButton.
  ///
  /// In id, this message translates to:
  /// **'Setujui'**
  String get approveButton;

  /// No description provided for @revokeConsentButton.
  ///
  /// In id, this message translates to:
  /// **'Cabut consent'**
  String get revokeConsentButton;

  /// No description provided for @statePlanning.
  ///
  /// In id, this message translates to:
  /// **'MERENCANAKAN'**
  String get statePlanning;

  /// No description provided for @stateRunning.
  ///
  /// In id, this message translates to:
  /// **'BERJALAN'**
  String get stateRunning;

  /// No description provided for @stateCancelling.
  ///
  /// In id, this message translates to:
  /// **'MEMBATALKAN'**
  String get stateCancelling;

  /// No description provided for @stateCancelled.
  ///
  /// In id, this message translates to:
  /// **'DIBATALKAN'**
  String get stateCancelled;

  /// No description provided for @stateFinished.
  ///
  /// In id, this message translates to:
  /// **'SELESAI'**
  String get stateFinished;

  /// No description provided for @stateFailed.
  ///
  /// In id, this message translates to:
  /// **'GAGAL'**
  String get stateFailed;

  /// No description provided for @stateOk.
  ///
  /// In id, this message translates to:
  /// **'OK'**
  String get stateOk;

  /// No description provided for @statePending.
  ///
  /// In id, this message translates to:
  /// **'ANTRI'**
  String get statePending;

  /// No description provided for @missionRunNotFound.
  ///
  /// In id, this message translates to:
  /// **'Run {runId} tidak ditemukan atau sudah selesai'**
  String missionRunNotFound(String runId);

  /// No description provided for @stopSignalSent.
  ///
  /// In id, this message translates to:
  /// **'Sinyal stop dikirim ke run {runId}'**
  String stopSignalSent(String runId);

  /// No description provided for @missionTitleActive.
  ///
  /// In id, this message translates to:
  /// **'{count} run aktif'**
  String missionTitleActive(int count);

  /// No description provided for @missionTitleIdle.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada run aktif'**
  String get missionTitleIdle;

  /// No description provided for @missionEmptySnapshot.
  ///
  /// In id, this message translates to:
  /// **'Belum ada snapshot — tekan refresh. Jalankan tim dari halaman Bots atau CLI `tiko team run`.'**
  String get missionEmptySnapshot;

  /// No description provided for @noTeamRunsRecorded.
  ///
  /// In id, this message translates to:
  /// **'Belum ada run tim aktif/terekam.'**
  String get noTeamRunsRecorded;

  /// No description provided for @progressLine.
  ///
  /// In id, this message translates to:
  /// **'Progress: {done}/{total} node selesai'**
  String progressLine(int done, int total);

  /// No description provided for @stopTooltip.
  ///
  /// In id, this message translates to:
  /// **'Stop (kooperatif)'**
  String get stopTooltip;

  /// No description provided for @withoutAgent.
  ///
  /// In id, this message translates to:
  /// **'tanpa agent'**
  String get withoutAgent;

  /// No description provided for @indexStatusTitle.
  ///
  /// In id, this message translates to:
  /// **'Status Indeks (NFR-O03)'**
  String get indexStatusTitle;

  /// No description provided for @rowVault.
  ///
  /// In id, this message translates to:
  /// **'Vault'**
  String get rowVault;

  /// No description provided for @rowIndexedNotes.
  ///
  /// In id, this message translates to:
  /// **'Catatan terindeks'**
  String get rowIndexedNotes;

  /// No description provided for @rowTotalWords.
  ///
  /// In id, this message translates to:
  /// **'Total kata'**
  String get rowTotalWords;

  /// No description provided for @rowOutgoingLinks.
  ///
  /// In id, this message translates to:
  /// **'Tautan keluar'**
  String get rowOutgoingLinks;

  /// No description provided for @rowBrokenLinks.
  ///
  /// In id, this message translates to:
  /// **'Tautan rusak'**
  String get rowBrokenLinks;

  /// No description provided for @rowUniqueTags.
  ///
  /// In id, this message translates to:
  /// **'Tag unik'**
  String get rowUniqueTags;

  /// No description provided for @rowScanDuration.
  ///
  /// In id, this message translates to:
  /// **'Durasi scan'**
  String get rowScanDuration;

  /// No description provided for @pluginStatusPending.
  ///
  /// In id, this message translates to:
  /// **'menunggu consent'**
  String get pluginStatusPending;

  /// No description provided for @pluginStatusRegistered.
  ///
  /// In id, this message translates to:
  /// **'terdaftar'**
  String get pluginStatusRegistered;

  /// No description provided for @pluginStatusInactive.
  ///
  /// In id, this message translates to:
  /// **'tidak aktif'**
  String get pluginStatusInactive;

  /// No description provided for @eventsSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{count} event runtime'**
  String eventsSubtitle(int count);

  /// No description provided for @eventsFeedNote.
  ///
  /// In id, this message translates to:
  /// **'Feed diperbarui tiap 15 detik; keputusan approval muncul di sini dari semua client.'**
  String get eventsFeedNote;

  /// No description provided for @noEvents.
  ///
  /// In id, this message translates to:
  /// **'Belum ada event.'**
  String get noEvents;

  /// No description provided for @channelsSubtitleEmpty.
  ///
  /// In id, this message translates to:
  /// **'Status channel gateway'**
  String get channelsSubtitleEmpty;

  /// No description provided for @eventsEmptyHint.
  ///
  /// In id, this message translates to:
  /// **'Event muncul saat agent sedang bekerja'**
  String get eventsEmptyHint;

  /// No description provided for @channelsSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{total} channel · {active} aktif · setup via env + restart'**
  String channelsSubtitle(int total, int active);

  /// No description provided for @noChannelData.
  ///
  /// In id, this message translates to:
  /// **'Belum ada data channel.'**
  String get noChannelData;

  /// No description provided for @setupTitle.
  ///
  /// In id, this message translates to:
  /// **'Setup'**
  String get setupTitle;

  /// No description provided for @channelsSetupBody.
  ///
  /// In id, this message translates to:
  /// **'Channel dikonfigurasi lewat variabel environment saat daemon start (telegram/discord/email/whatsapp/slack/signal/matrix/openai). GUI bersifat read-only: ubah env lalu restart daemon untuk menerapkan.'**
  String get channelsSetupBody;

  /// No description provided for @auditSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{total} entri cocok · menampilkan {shown}'**
  String auditSubtitle(int total, int shown);

  /// No description provided for @noAuditQuery.
  ///
  /// In id, this message translates to:
  /// **'Belum ada query audit — tekan cari.'**
  String get noAuditQuery;

  /// No description provided for @noAuditMatches.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada entri yang cocok.'**
  String get noAuditMatches;

  /// No description provided for @searchTooltip.
  ///
  /// In id, this message translates to:
  /// **'Cari'**
  String get searchTooltip;

  /// No description provided for @searchButton.
  ///
  /// In id, this message translates to:
  /// **'Cari'**
  String get searchButton;

  /// No description provided for @auditToolHint.
  ///
  /// In id, this message translates to:
  /// **'tool (mis. shell)'**
  String get auditToolHint;

  /// No description provided for @auditSessionHint.
  ///
  /// In id, this message translates to:
  /// **'session (mis. web:default)'**
  String get auditSessionHint;

  /// No description provided for @auditRiskAll.
  ///
  /// In id, this message translates to:
  /// **'risk semua'**
  String get auditRiskAll;

  /// No description provided for @auditVerdictAll.
  ///
  /// In id, this message translates to:
  /// **'verdict semua'**
  String get auditVerdictAll;

  /// No description provided for @taintOnlyLabel.
  ///
  /// In id, this message translates to:
  /// **'taint saja'**
  String get taintOnlyLabel;

  /// No description provided for @loadMore.
  ///
  /// In id, this message translates to:
  /// **'Muat selanjutnya'**
  String get loadMore;

  /// No description provided for @tasksSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{count} tugas'**
  String tasksSubtitle(int count);

  /// No description provided for @kanbanEmpty.
  ///
  /// In id, this message translates to:
  /// **'(kosong)'**
  String get kanbanEmpty;

  /// No description provided for @kanbanBacklog.
  ///
  /// In id, this message translates to:
  /// **'Belum dikerjakan'**
  String get kanbanBacklog;

  /// No description provided for @kanbanDoing.
  ///
  /// In id, this message translates to:
  /// **'Dikerjakan'**
  String get kanbanDoing;

  /// No description provided for @kanbanDone.
  ///
  /// In id, this message translates to:
  /// **'Selesai'**
  String get kanbanDone;

  /// No description provided for @kanbanFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal'**
  String get kanbanFailed;

  /// No description provided for @claimedBy.
  ///
  /// In id, this message translates to:
  /// **'by {who}'**
  String claimedBy(String who);

  /// No description provided for @auditSubtitleEmpty.
  ///
  /// In id, this message translates to:
  /// **'Query entri audit runtime (lebih detail dari ringkasan Security)'**
  String get auditSubtitleEmpty;

  /// No description provided for @paletteHint.
  ///
  /// In id, this message translates to:
  /// **'Ketik perintah atau nama catatan...'**
  String get paletteHint;

  /// No description provided for @paletteNoMatch.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada perintah yang cocok.'**
  String get paletteNoMatch;

  /// No description provided for @logsSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{count} file log'**
  String logsSubtitle(int count);

  /// No description provided for @logsSearchHint.
  ///
  /// In id, this message translates to:
  /// **'Cari nama file atau isi log…'**
  String get logsSearchHint;

  /// No description provided for @logsPickFile.
  ///
  /// In id, this message translates to:
  /// **'Pilih file log.'**
  String get logsPickFile;

  /// No description provided for @logsTruncated.
  ///
  /// In id, this message translates to:
  /// **'[dipotong, terakhir {bytes} B]'**
  String logsTruncated(int bytes);

  /// No description provided for @noMemoryLayers.
  ///
  /// In id, this message translates to:
  /// **'Belum ada memori berlapis untuk digambarkan — tambah lewat tab Lapisan.'**
  String get noMemoryLayers;

  /// No description provided for @memoryTimelineHeader.
  ///
  /// In id, this message translates to:
  /// **'Timeline {count} entri'**
  String memoryTimelineHeader(int count);

  /// No description provided for @memoryTruncatedSuffix.
  ///
  /// In id, this message translates to:
  /// **'(terpotong dari {total})'**
  String memoryTruncatedSuffix(int total);

  /// No description provided for @memorySortedNewest.
  ///
  /// In id, this message translates to:
  /// **'diurutkan terbaru'**
  String get memorySortedNewest;

  /// No description provided for @dateEntries.
  ///
  /// In id, this message translates to:
  /// **'{date} · {count} entri'**
  String dateEntries(String date, int count);

  /// No description provided for @accessCount.
  ///
  /// In id, this message translates to:
  /// **'akses {count}'**
  String accessCount(int count);

  /// No description provided for @sourceSessionLabel.
  ///
  /// In id, this message translates to:
  /// **'sesi {session}'**
  String sourceSessionLabel(String session);

  /// No description provided for @lastAccessedLabel.
  ///
  /// In id, this message translates to:
  /// **'terakhir {time}'**
  String lastAccessedLabel(String time);

  /// No description provided for @importanceLabel.
  ///
  /// In id, this message translates to:
  /// **'importance {value}'**
  String importanceLabel(String value);

  /// No description provided for @deleteEntryTooltip.
  ///
  /// In id, this message translates to:
  /// **'Hapus entri'**
  String get deleteEntryTooltip;

  /// No description provided for @noTimeLabel.
  ///
  /// In id, this message translates to:
  /// **'(tanpa waktu)'**
  String get noTimeLabel;

  /// No description provided for @workspaceFilesTitle.
  ///
  /// In id, this message translates to:
  /// **'File workspace'**
  String get workspaceFilesTitle;

  /// No description provided for @filesTruncatedSuffix.
  ///
  /// In id, this message translates to:
  /// **'(terpotong)'**
  String get filesTruncatedSuffix;

  /// No description provided for @rootLabel.
  ///
  /// In id, this message translates to:
  /// **'root'**
  String get rootLabel;

  /// No description provided for @refreshFilesTooltip.
  ///
  /// In id, this message translates to:
  /// **'Muat ulang daftar file'**
  String get refreshFilesTooltip;

  /// No description provided for @closePanelTooltip.
  ///
  /// In id, this message translates to:
  /// **'Tutup panel file'**
  String get closePanelTooltip;

  /// No description provided for @sessionThis.
  ///
  /// In id, this message translates to:
  /// **'Sesi ini'**
  String get sessionThis;

  /// No description provided for @noArtifactListing.
  ///
  /// In id, this message translates to:
  /// **'Belum ada daftar file artifacts.'**
  String get noArtifactListing;

  /// No description provided for @upOneLevel.
  ///
  /// In id, this message translates to:
  /// **'.. (naik)'**
  String get upOneLevel;

  /// No description provided for @chatTyping.
  ///
  /// In id, this message translates to:
  /// **'Menulis…'**
  String get chatTyping;

  /// No description provided for @chatElapsed.
  ///
  /// In id, this message translates to:
  /// **'{seconds} dtk'**
  String chatElapsed(Object seconds);

  /// No description provided for @chatStepThinking.
  ///
  /// In id, this message translates to:
  /// **'Sedang berpikir…'**
  String get chatStepThinking;

  /// No description provided for @chatStepReadFiles.
  ///
  /// In id, this message translates to:
  /// **'{count} file dibaca'**
  String chatStepReadFiles(Object count);

  /// No description provided for @chatStepWriteFiles.
  ///
  /// In id, this message translates to:
  /// **'{count} file ditulis'**
  String chatStepWriteFiles(Object count);

  /// No description provided for @chatStepWebSearch.
  ///
  /// In id, this message translates to:
  /// **'{count} pencarian web'**
  String chatStepWebSearch(Object count);

  /// No description provided for @chatStepShell.
  ///
  /// In id, this message translates to:
  /// **'{count} perintah dijalankan'**
  String chatStepShell(Object count);

  /// No description provided for @chatStepMemory.
  ///
  /// In id, this message translates to:
  /// **'{count} akses memori'**
  String chatStepMemory(Object count);

  /// No description provided for @chatStepMcp.
  ///
  /// In id, this message translates to:
  /// **'{count} panggilan MCP'**
  String chatStepMcp(Object count);

  /// No description provided for @chatProgressRatio.
  ///
  /// In id, this message translates to:
  /// **'{done}/{total} langkah'**
  String chatProgressRatio(Object done, Object total);

  /// No description provided for @chatWorkingSummary.
  ///
  /// In id, this message translates to:
  /// **'Bekerja {seconds} dtk · {count} alat'**
  String chatWorkingSummary(Object count, Object seconds);

  /// No description provided for @chatTurnFinished.
  ///
  /// In id, this message translates to:
  /// **'Turn selesai'**
  String get chatTurnFinished;

  /// No description provided for @chatToolStillRunning.
  ///
  /// In id, this message translates to:
  /// **'masih berjalan — cek lagi sesaat'**
  String get chatToolStillRunning;

  /// No description provided for @chatToolElapsed.
  ///
  /// In id, this message translates to:
  /// **'\"{tool}\" berjalan {seconds} dtk'**
  String chatToolElapsed(Object seconds, Object tool);

  /// No description provided for @chatMcpServer.
  ///
  /// In id, this message translates to:
  /// **'server MCP {id}'**
  String chatMcpServer(Object id);

  /// No description provided for @toolOutputLabel.
  ///
  /// In id, this message translates to:
  /// **'Output tool (ekor tersanitasi)'**
  String get toolOutputLabel;

  /// No description provided for @errorNetwork.
  ///
  /// In id, this message translates to:
  /// **'Tidak bisa terhubung ke daemon — pastikan daemon berjalan'**
  String get errorNetwork;

  /// No description provided for @errorTimeout.
  ///
  /// In id, this message translates to:
  /// **'Waktu tunggu habis — daemon mungkin sibuk; coba lagi'**
  String get errorTimeout;

  /// No description provided for @errorUnauthorized.
  ///
  /// In id, this message translates to:
  /// **'Token daemon tidak valid atau kadaluarsa'**
  String get errorUnauthorized;

  /// No description provided for @errorForbidden.
  ///
  /// In id, this message translates to:
  /// **'Akses ditolak daemon'**
  String get errorForbidden;

  /// No description provided for @errorNotFound.
  ///
  /// In id, this message translates to:
  /// **'Endpoint tidak ditemukan — versi daemon mungkin lebih lama'**
  String get errorNotFound;

  /// No description provided for @errorNotImplemented.
  ///
  /// In id, this message translates to:
  /// **'Fitur belum tersedia di versi daemon ini'**
  String get errorNotImplemented;

  /// No description provided for @errorRateLimited.
  ///
  /// In id, this message translates to:
  /// **'Dibatasi daemon — tunggu sebentar lalu coba lagi'**
  String get errorRateLimited;

  /// No description provided for @errorServer.
  ///
  /// In id, this message translates to:
  /// **'Kesalahan internal daemon'**
  String get errorServer;

  /// No description provided for @settingsSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Preferensi aplikasi, koneksi daemon, dan backup — tersimpan per perangkat'**
  String get settingsSubtitle;

  /// No description provided for @mcpHealthSummaryReady.
  ///
  /// In id, this message translates to:
  /// **'{ready} siap'**
  String mcpHealthSummaryReady(Object ready);

  /// No description provided for @mcpHealthSummaryFailed.
  ///
  /// In id, this message translates to:
  /// **'{failed} gagal'**
  String mcpHealthSummaryFailed(Object failed);

  /// No description provided for @mcpHealthSummaryOther.
  ///
  /// In id, this message translates to:
  /// **'{other} nonaktif'**
  String mcpHealthSummaryOther(Object other);

  /// No description provided for @railConversations.
  ///
  /// In id, this message translates to:
  /// **'Percakapan'**
  String get railConversations;

  /// No description provided for @railNewChat.
  ///
  /// In id, this message translates to:
  /// **'Percakapan baru'**
  String get railNewChat;

  /// No description provided for @railCollapseTooltip.
  ///
  /// In id, this message translates to:
  /// **'Ciutkan sidebar'**
  String get railCollapseTooltip;

  /// No description provided for @railExpandTooltip.
  ///
  /// In id, this message translates to:
  /// **'Bentangkan sidebar'**
  String get railExpandTooltip;

  /// No description provided for @railSearchHint.
  ///
  /// In id, this message translates to:
  /// **'Cari percakapan'**
  String get railSearchHint;

  /// No description provided for @railToday.
  ///
  /// In id, this message translates to:
  /// **'Hari ini'**
  String get railToday;

  /// No description provided for @railYesterday.
  ///
  /// In id, this message translates to:
  /// **'Kemarin'**
  String get railYesterday;

  /// No description provided for @railOlder.
  ///
  /// In id, this message translates to:
  /// **'Lebih lama'**
  String get railOlder;

  /// No description provided for @railWork.
  ///
  /// In id, this message translates to:
  /// **'Kerja'**
  String get railWork;

  /// No description provided for @railMemory.
  ///
  /// In id, this message translates to:
  /// **'Memori'**
  String get railMemory;

  /// No description provided for @railNoResults.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada utas yang cocok'**
  String get railNoResults;

  /// No description provided for @stripDetailShow.
  ///
  /// In id, this message translates to:
  /// **'Detail'**
  String get stripDetailShow;

  /// No description provided for @stripDetailHide.
  ///
  /// In id, this message translates to:
  /// **'Tutup detail'**
  String get stripDetailHide;

  /// No description provided for @chatComposing.
  ///
  /// In id, this message translates to:
  /// **'Menyusun…'**
  String get chatComposing;

  /// No description provided for @chatTurnStopped.
  ///
  /// In id, this message translates to:
  /// **'(turn dihentikan)'**
  String get chatTurnStopped;

  /// No description provided for @chatTurnDone.
  ///
  /// In id, this message translates to:
  /// **'(selesai)'**
  String get chatTurnDone;

  /// No description provided for @chatDaemonNotStopped.
  ///
  /// In id, this message translates to:
  /// **'Daemon belum mengonfirmasi penghentian. Turn masih berjalan.'**
  String get chatDaemonNotStopped;

  /// No description provided for @failedPrefix2.
  ///
  /// In id, this message translates to:
  /// **'Gagal'**
  String get failedPrefix2;

  /// No description provided for @chatFailedConnection.
  ///
  /// In id, this message translates to:
  /// **'Gagal: koneksi ditutup sebelum turn selesai.'**
  String get chatFailedConnection;

  /// No description provided for @chatDecideSendFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal mengirim keputusan: {error}'**
  String chatDecideSendFailed(String error);

  /// No description provided for @chatUiActionSendFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal mengirim aksi UI: {error}'**
  String chatUiActionSendFailed(String error);

  /// No description provided for @chatTranscriptLoadFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal memuat transcript sesi: {error}'**
  String chatTranscriptLoadFailed(String error);

  /// No description provided for @chatApprovalState.
  ///
  /// In id, this message translates to:
  /// **'Persetujuan {id}: {state}.'**
  String chatApprovalState(String id, String state);

  /// No description provided for @chatApprovalExpired.
  ///
  /// In id, this message translates to:
  /// **'Persetujuan {id} tidak lagi pending atau sudah kedaluwarsa.'**
  String chatApprovalExpired(String id);

  /// No description provided for @chatStatusOnline.
  ///
  /// In id, this message translates to:
  /// **'online'**
  String get chatStatusOnline;

  /// No description provided for @chatStatusOffline.
  ///
  /// In id, this message translates to:
  /// **'offline'**
  String get chatStatusOffline;

  /// No description provided for @capabilityTitle.
  ///
  /// In id, this message translates to:
  /// **'Status kapabilitas'**
  String get capabilityTitle;

  /// No description provided for @capabilityDegradedBadge.
  ///
  /// In id, this message translates to:
  /// **'menurun'**
  String get capabilityDegradedBadge;

  /// No description provided for @capabilityEmpty.
  ///
  /// In id, this message translates to:
  /// **'Data kapabilitas belum tersedia.'**
  String get capabilityEmpty;

  /// No description provided for @capabilityNoGroups.
  ///
  /// In id, this message translates to:
  /// **'Belum ada grup kapabilitas yang dilaporkan daemon'**
  String get capabilityNoGroups;

  /// No description provided for @closeTabTooltip.
  ///
  /// In id, this message translates to:
  /// **'Tutup tab'**
  String get closeTabTooltip;

  /// No description provided for @capabilityLevelAvailable.
  ///
  /// In id, this message translates to:
  /// **'tersedia'**
  String get capabilityLevelAvailable;

  /// No description provided for @capabilityLevelConfigured.
  ///
  /// In id, this message translates to:
  /// **'terkonfigurasi'**
  String get capabilityLevelConfigured;

  /// No description provided for @capabilityLevelConnected.
  ///
  /// In id, this message translates to:
  /// **'terhubung'**
  String get capabilityLevelConnected;

  /// No description provided for @capabilityLevelTested.
  ///
  /// In id, this message translates to:
  /// **'teruji'**
  String get capabilityLevelTested;

  /// No description provided for @capabilityLevelDegraded.
  ///
  /// In id, this message translates to:
  /// **'menurun'**
  String get capabilityLevelDegraded;

  /// No description provided for @capabilityLevelUnknown.
  ///
  /// In id, this message translates to:
  /// **'tidak diketahui'**
  String get capabilityLevelUnknown;

  /// No description provided for @capabilityLegendTitle.
  ///
  /// In id, this message translates to:
  /// **'Arti level status'**
  String get capabilityLegendTitle;

  /// No description provided for @capabilityLegendAvailable.
  ///
  /// In id, this message translates to:
  /// **'Fitur terdaftar dan siap diaktifkan, tetapi belum dikonfigurasi.'**
  String get capabilityLegendAvailable;

  /// No description provided for @capabilityLegendConfigured.
  ///
  /// In id, this message translates to:
  /// **'Konfigurasi lengkap (endpoint/kredensial ada) dan siap dipakai.'**
  String get capabilityLegendConfigured;

  /// No description provided for @capabilityLegendConnected.
  ///
  /// In id, this message translates to:
  /// **'Koneksi ke layanan eksternal sedang aktif.'**
  String get capabilityLegendConnected;

  /// No description provided for @capabilityLegendTested.
  ///
  /// In id, this message translates to:
  /// **'Sudah diverifikasi lulus pemeriksaan (doctor/test).'**
  String get capabilityLegendTested;

  /// No description provided for @capabilityLegendDegraded.
  ///
  /// In id, this message translates to:
  /// **'Aktif, tetapi memakai fallback/mock — hasil terbatas untuk pengembangan.'**
  String get capabilityLegendDegraded;

  /// No description provided for @onboardingWelcomeTitle.
  ///
  /// In id, this message translates to:
  /// **'Selamat datang di Tiko Agent'**
  String get onboardingWelcomeTitle;

  /// No description provided for @onboardingWelcomeBody.
  ///
  /// In id, this message translates to:
  /// **'Aplikasi ini berkomunikasi dengan daemon Tiko Agent yang menjalankan LLM, tools, dan gate keamanan. Wizard ini menjelaskan kondisi awal instalasi Anda.'**
  String get onboardingWelcomeBody;

  /// No description provided for @onboardingMockTitle.
  ///
  /// In id, this message translates to:
  /// **'Provider default: mock'**
  String get onboardingMockTitle;

  /// No description provided for @onboardingMockBodyDegraded.
  ///
  /// In id, this message translates to:
  /// **'Tanpa konfigurasi tambahan, agent memakai provider \"mock\": jawaban bersifat sintetis untuk pengembangan — bukan model bahasa sungguhan. Tambahkan provider nyata (mis. ollama atau openai) di halaman Models & providers.'**
  String get onboardingMockBodyDegraded;

  /// No description provided for @onboardingMockBody.
  ///
  /// In id, this message translates to:
  /// **'Provider chat sudah dikonfigurasi (bukan mock). Status tiap kapabilitas ditampilkan di bawah ini.'**
  String get onboardingMockBody;

  /// No description provided for @onboardingFinishTitle.
  ///
  /// In id, this message translates to:
  /// **'Semua siap'**
  String get onboardingFinishTitle;

  /// No description provided for @onboardingFinishBody.
  ///
  /// In id, this message translates to:
  /// **'Anda bisa membuka wizard ini lagi kapan saja dari Settings. Status kapabilitas selalu terlihat di dashboard.'**
  String get onboardingFinishBody;

  /// No description provided for @onboardingNext.
  ///
  /// In id, this message translates to:
  /// **'Lanjut'**
  String get onboardingNext;

  /// No description provided for @onboardingBack.
  ///
  /// In id, this message translates to:
  /// **'Kembali'**
  String get onboardingBack;

  /// No description provided for @onboardingDone.
  ///
  /// In id, this message translates to:
  /// **'Selesai'**
  String get onboardingDone;

  /// No description provided for @trainingTitle.
  ///
  /// In id, this message translates to:
  /// **'Training AI lokal'**
  String get trainingTitle;

  /// No description provided for @trainingSubtitleOff.
  ///
  /// In id, this message translates to:
  /// **'Status training belum dimuat'**
  String get trainingSubtitleOff;

  /// No description provided for @trainingSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Training {state} · kualitas minimal {quality} · format {format}'**
  String trainingSubtitle(String state, String quality, String format);

  /// No description provided for @trainingEnabled.
  ///
  /// In id, this message translates to:
  /// **'aktif'**
  String get trainingEnabled;

  /// No description provided for @trainingDisabled.
  ///
  /// In id, this message translates to:
  /// **'nonaktif'**
  String get trainingDisabled;

  /// No description provided for @noTrainingData.
  ///
  /// In id, this message translates to:
  /// **'Status training tidak tersedia — jalankan agentd dengan --api lalu muat ulang.'**
  String get noTrainingData;

  /// No description provided for @trainingConsentTitle.
  ///
  /// In id, this message translates to:
  /// **'Izin data (consent)'**
  String get trainingConsentTitle;

  /// No description provided for @trainingConsentSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Ketuk scope untuk memberi/menarik izin. Semua fitur training gagal tertutup tanpa izin eksplisit.'**
  String get trainingConsentSubtitle;

  /// No description provided for @trainingConsentGranted.
  ///
  /// In id, this message translates to:
  /// **'Izin \"{scope}\" diberikan'**
  String trainingConsentGranted(String scope);

  /// No description provided for @trainingConsentRevoked.
  ///
  /// In id, this message translates to:
  /// **'Izin \"{scope}\" ditarik'**
  String trainingConsentRevoked(String scope);

  /// No description provided for @trainingGrantTooltip.
  ///
  /// In id, this message translates to:
  /// **'Beri izin {scope}'**
  String trainingGrantTooltip(String scope);

  /// No description provided for @trainingRevokeTooltip.
  ///
  /// In id, this message translates to:
  /// **'Tarik izin {scope}'**
  String trainingRevokeTooltip(String scope);

  /// No description provided for @trainingBuildTitle.
  ///
  /// In id, this message translates to:
  /// **'Bangun dataset'**
  String get trainingBuildTitle;

  /// No description provided for @trainingBuildSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Trayektori + memori + file ber-izin menjadi dataset JSONL dengan redaksi secret, dedupe, dan manifest hash.'**
  String get trainingBuildSubtitle;

  /// No description provided for @trainingBuildButton.
  ///
  /// In id, this message translates to:
  /// **'Bangun dataset'**
  String get trainingBuildButton;

  /// No description provided for @trainingOutLabel.
  ///
  /// In id, this message translates to:
  /// **'File output (.jsonl)'**
  String get trainingOutLabel;

  /// No description provided for @trainingFormatLabel.
  ///
  /// In id, this message translates to:
  /// **'Format'**
  String get trainingFormatLabel;

  /// No description provided for @trainingMinQualityLabel.
  ///
  /// In id, this message translates to:
  /// **'Kualitas minimal (0-100)'**
  String get trainingMinQualityLabel;

  /// No description provided for @trainingIncludeFailures.
  ///
  /// In id, this message translates to:
  /// **'Sertakan gagal'**
  String get trainingIncludeFailures;

  /// No description provided for @trainingIncludeMemory.
  ///
  /// In id, this message translates to:
  /// **'Sertakan memori'**
  String get trainingIncludeMemory;

  /// No description provided for @trainingSensitive.
  ///
  /// In id, this message translates to:
  /// **'Data sensitif'**
  String get trainingSensitive;

  /// No description provided for @trainingJudge.
  ///
  /// In id, this message translates to:
  /// **'Judge LLM (DPO)'**
  String get trainingJudge;

  /// No description provided for @trainingBuildDone.
  ///
  /// In id, this message translates to:
  /// **'Dataset dibuat: {written} baris'**
  String trainingBuildDone(String written);

  /// No description provided for @trainingInduceTitle.
  ///
  /// In id, this message translates to:
  /// **'Induksi workflow (kandidat)'**
  String get trainingInduceTitle;

  /// No description provided for @trainingInduceSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Cari urutan tool yang berulang di trayektori sukses. Kandidat hanya review — tidak pernah aktif otomatis.'**
  String get trainingInduceSubtitle;

  /// No description provided for @trainingInduceButton.
  ///
  /// In id, this message translates to:
  /// **'Induksi workflow'**
  String get trainingInduceButton;

  /// No description provided for @trainingMinOccurrencesLabel.
  ///
  /// In id, this message translates to:
  /// **'Kemunculan minimal'**
  String get trainingMinOccurrencesLabel;

  /// No description provided for @trainingMaxCandidatesLabel.
  ///
  /// In id, this message translates to:
  /// **'Maks kandidat'**
  String get trainingMaxCandidatesLabel;

  /// No description provided for @trainingEmitSkillMd.
  ///
  /// In id, this message translates to:
  /// **'Tulis draft SKILL.md'**
  String get trainingEmitSkillMd;

  /// No description provided for @trainingInduceDone.
  ///
  /// In id, this message translates to:
  /// **'{count} kandidat workflow ditemukan'**
  String trainingInduceDone(String count);

  /// No description provided for @trainingCandidatesLabel.
  ///
  /// In id, this message translates to:
  /// **'Kandidat ({count}):'**
  String trainingCandidatesLabel(String count);

  /// No description provided for @trainingCandidateMeta.
  ///
  /// In id, this message translates to:
  /// **'{occ}x · {sessions} sesi · kualitas rata-rata {quality}'**
  String trainingCandidateMeta(String occ, String sessions, String quality);

  /// No description provided for @trainingReviewOnlyHint.
  ///
  /// In id, this message translates to:
  /// **'Aktivasi tetap lewat review + approval skill (Skills). Nama tool saja — tanpa argumen atau isi data.'**
  String get trainingReviewOnlyHint;

  /// No description provided for @trainingUnlearnTitle.
  ///
  /// In id, this message translates to:
  /// **'Unlearning'**
  String get trainingUnlearnTitle;

  /// No description provided for @trainingUnlearnSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Tarik izin dan hapus dataset turunan (tercatat di audit log unlearning).'**
  String get trainingUnlearnSubtitle;

  /// No description provided for @trainingUnlearnButton.
  ///
  /// In id, this message translates to:
  /// **'Hapus dataset'**
  String get trainingUnlearnButton;

  /// No description provided for @trainingUnlearnDatasetLabel.
  ///
  /// In id, this message translates to:
  /// **'File dataset (.jsonl)'**
  String get trainingUnlearnDatasetLabel;

  /// No description provided for @trainingScopeLabel.
  ///
  /// In id, this message translates to:
  /// **'Scope'**
  String get trainingScopeLabel;

  /// No description provided for @trainingUnlearnConfirmTitle.
  ///
  /// In id, this message translates to:
  /// **'Tarik izin & hapus dataset?'**
  String get trainingUnlearnConfirmTitle;

  /// No description provided for @trainingUnlearnConfirmBody.
  ///
  /// In id, this message translates to:
  /// **'Scope {scope}: {dataset} akan dihapus dan consent ditarik. Tindakan ini tercatat di audit log.'**
  String trainingUnlearnConfirmBody(String scope, String dataset);

  /// No description provided for @trainingUnlearnDone.
  ///
  /// In id, this message translates to:
  /// **'Unlearning selesai: {action}'**
  String trainingUnlearnDone(String action);

  /// No description provided for @trainingOperationFailed.
  ///
  /// In id, this message translates to:
  /// **'Operasi gagal: {error}'**
  String trainingOperationFailed(String error);

  /// No description provided for @trainingLastResultTitle.
  ///
  /// In id, this message translates to:
  /// **'Hasil operasi terakhir'**
  String get trainingLastResultTitle;

  /// No description provided for @navRouteChat.
  ///
  /// In id, this message translates to:
  /// **'Chat'**
  String get navRouteChat;

  /// No description provided for @navRouteDashboard.
  ///
  /// In id, this message translates to:
  /// **'Workspace'**
  String get navRouteDashboard;

  /// No description provided for @navRouteApprovals.
  ///
  /// In id, this message translates to:
  /// **'Approvals'**
  String get navRouteApprovals;

  /// No description provided for @navRouteSurfaces.
  ///
  /// In id, this message translates to:
  /// **'UI Interaktif'**
  String get navRouteSurfaces;

  /// No description provided for @navRouteSessions.
  ///
  /// In id, this message translates to:
  /// **'Riwayat chat'**
  String get navRouteSessions;

  /// No description provided for @navRouteTasks.
  ///
  /// In id, this message translates to:
  /// **'Tugas'**
  String get navRouteTasks;

  /// No description provided for @navRouteSkills.
  ///
  /// In id, this message translates to:
  /// **'Skill'**
  String get navRouteSkills;

  /// No description provided for @navRouteListingDraft.
  ///
  /// In id, this message translates to:
  /// **'Draft listing'**
  String get navRouteListingDraft;

  /// No description provided for @listingDraftSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Buat paket listing produk untuk 9 marketplace/media sosial — posting manual via tautan (patuh ToS).'**
  String get listingDraftSubtitle;

  /// No description provided for @listingDraftSubmitting.
  ///
  /// In id, this message translates to:
  /// **'Membuat paket listing…'**
  String get listingDraftSubmitting;

  /// No description provided for @listingDraftPriceInvalid.
  ///
  /// In id, this message translates to:
  /// **'Harga wajib angka >= 0'**
  String get listingDraftPriceInvalid;

  /// No description provided for @listingDraftName.
  ///
  /// In id, this message translates to:
  /// **'Nama produk'**
  String get listingDraftName;

  /// No description provided for @listingDraftNameRequired.
  ///
  /// In id, this message translates to:
  /// **'Nama produk wajib diisi'**
  String get listingDraftNameRequired;

  /// No description provided for @listingDraftPrice.
  ///
  /// In id, this message translates to:
  /// **'Harga'**
  String get listingDraftPrice;

  /// No description provided for @listingDraftCurrency.
  ///
  /// In id, this message translates to:
  /// **'Mata uang'**
  String get listingDraftCurrency;

  /// No description provided for @listingDraftCondition.
  ///
  /// In id, this message translates to:
  /// **'Kondisi'**
  String get listingDraftCondition;

  /// No description provided for @listingDraftPlatforms.
  ///
  /// In id, this message translates to:
  /// **'Platform'**
  String get listingDraftPlatforms;

  /// No description provided for @listingDraftTags.
  ///
  /// In id, this message translates to:
  /// **'Tag (pisah koma)'**
  String get listingDraftTags;

  /// No description provided for @listingDraftTagsHint.
  ///
  /// In id, this message translates to:
  /// **'handmade, kayu, dekorasi'**
  String get listingDraftTagsHint;

  /// No description provided for @listingDraftLocation.
  ///
  /// In id, this message translates to:
  /// **'Lokasi'**
  String get listingDraftLocation;

  /// No description provided for @listingDraftCategory.
  ///
  /// In id, this message translates to:
  /// **'Kategori'**
  String get listingDraftCategory;

  /// No description provided for @listingDraftDescription.
  ///
  /// In id, this message translates to:
  /// **'Deskripsi tambahan'**
  String get listingDraftDescription;

  /// No description provided for @listingDraftSubmit.
  ///
  /// In id, this message translates to:
  /// **'Buat draft listing'**
  String get listingDraftSubmit;

  /// No description provided for @listingDraftResultTitle.
  ///
  /// In id, this message translates to:
  /// **'Paket siap posting untuk'**
  String get listingDraftResultTitle;

  /// No description provided for @listingDraftOpenDeepLink.
  ///
  /// In id, this message translates to:
  /// **'Buka form posting'**
  String get listingDraftOpenDeepLink;

  /// No description provided for @navRouteTraining.
  ///
  /// In id, this message translates to:
  /// **'Pelatihan AI'**
  String get navRouteTraining;

  /// No description provided for @navRouteBots.
  ///
  /// In id, this message translates to:
  /// **'Bot'**
  String get navRouteBots;

  /// No description provided for @navRouteProviders.
  ///
  /// In id, this message translates to:
  /// **'Model & penyedia'**
  String get navRouteProviders;

  /// No description provided for @navRoutePlugins.
  ///
  /// In id, this message translates to:
  /// **'Ekstensi'**
  String get navRoutePlugins;

  /// No description provided for @navRouteChannels.
  ///
  /// In id, this message translates to:
  /// **'Kanal pesan'**
  String get navRouteChannels;

  /// No description provided for @navRouteSmartHome.
  ///
  /// In id, this message translates to:
  /// **'Rumah pintar'**
  String get navRouteSmartHome;

  /// No description provided for @navRouteAutomations.
  ///
  /// In id, this message translates to:
  /// **'Otomatisasi'**
  String get navRouteAutomations;

  /// No description provided for @navRouteSecurity.
  ///
  /// In id, this message translates to:
  /// **'Keamanan'**
  String get navRouteSecurity;

  /// No description provided for @navRouteAudit.
  ///
  /// In id, this message translates to:
  /// **'Aktivitas keamanan'**
  String get navRouteAudit;

  /// No description provided for @navRouteArtifacts.
  ///
  /// In id, this message translates to:
  /// **'File & output'**
  String get navRouteArtifacts;

  /// No description provided for @navRouteRuns.
  ///
  /// In id, this message translates to:
  /// **'Aktivitas'**
  String get navRouteRuns;

  /// No description provided for @navRouteMission.
  ///
  /// In id, this message translates to:
  /// **'Run tim'**
  String get navRouteMission;

  /// No description provided for @navRouteMissionBoard.
  ///
  /// In id, this message translates to:
  /// **'Papan misi'**
  String get navRouteMissionBoard;

  /// No description provided for @navRouteMemory.
  ///
  /// In id, this message translates to:
  /// **'Memori'**
  String get navRouteMemory;

  /// No description provided for @navRouteEvents.
  ///
  /// In id, this message translates to:
  /// **'Peristiwa'**
  String get navRouteEvents;

  /// No description provided for @navRouteLogs.
  ///
  /// In id, this message translates to:
  /// **'Log'**
  String get navRouteLogs;

  /// No description provided for @navRouteHooks.
  ///
  /// In id, this message translates to:
  /// **'Aturan peristiwa'**
  String get navRouteHooks;

  /// No description provided for @navRouteToolHooks.
  ///
  /// In id, this message translates to:
  /// **'Tool hooks'**
  String get navRouteToolHooks;

  /// No description provided for @navRouteSettings.
  ///
  /// In id, this message translates to:
  /// **'Pengaturan'**
  String get navRouteSettings;

  /// No description provided for @navSectionWorkspace.
  ///
  /// In id, this message translates to:
  /// **'Workspace'**
  String get navSectionWorkspace;

  /// No description provided for @navSectionAgents.
  ///
  /// In id, this message translates to:
  /// **'Agen'**
  String get navSectionAgents;

  /// No description provided for @navSectionKnowledge.
  ///
  /// In id, this message translates to:
  /// **'Pengetahuan'**
  String get navSectionKnowledge;

  /// No description provided for @navSectionConnections.
  ///
  /// In id, this message translates to:
  /// **'Koneksi'**
  String get navSectionConnections;

  /// No description provided for @navSectionControl.
  ///
  /// In id, this message translates to:
  /// **'Kontrol'**
  String get navSectionControl;

  /// No description provided for @navSectionSettings.
  ///
  /// In id, this message translates to:
  /// **'Pengaturan'**
  String get navSectionSettings;

  /// No description provided for @navExplore.
  ///
  /// In id, this message translates to:
  /// **'Jelajahi'**
  String get navExplore;

  /// No description provided for @navMore.
  ///
  /// In id, this message translates to:
  /// **'Lainnya'**
  String get navMore;

  /// No description provided for @appSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Ruang kerja agen'**
  String get appSubtitle;

  /// No description provided for @moreSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Pengetahuan, koneksi, dan kontrol'**
  String get moreSubtitle;

  /// No description provided for @shortcutsTitle.
  ///
  /// In id, this message translates to:
  /// **'Shortcut keyboard'**
  String get shortcutsTitle;

  /// No description provided for @shortcutNewChat.
  ///
  /// In id, this message translates to:
  /// **'Sesi/chat baru'**
  String get shortcutNewChat;

  /// No description provided for @shortcutOpenHistory.
  ///
  /// In id, this message translates to:
  /// **'Buka riwayat sesi'**
  String get shortcutOpenHistory;

  /// No description provided for @shortcutSwitchSession.
  ///
  /// In id, this message translates to:
  /// **'Pindah sesi sebelumnya/berikutnya'**
  String get shortcutSwitchSession;

  /// No description provided for @shortcutComposer.
  ///
  /// In id, this message translates to:
  /// **'Kirim pesan / baris baru di composer'**
  String get shortcutComposer;

  /// No description provided for @shortcutEscape.
  ///
  /// In id, this message translates to:
  /// **'Tutup panel/dialog aktif'**
  String get shortcutEscape;

  /// No description provided for @shortcutOpenCheatSheet.
  ///
  /// In id, this message translates to:
  /// **'Shortcut keyboard'**
  String get shortcutOpenCheatSheet;

  /// No description provided for @navRouteIntegrations.
  ///
  /// In id, this message translates to:
  /// **'Integrasi'**
  String get navRouteIntegrations;

  /// No description provided for @integrationsTitle.
  ///
  /// In id, this message translates to:
  /// **'Integrasi'**
  String get integrationsTitle;

  /// No description provided for @integrationsSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Webhook, feed, dan status koneksi layanan eksternal.'**
  String get integrationsSubtitle;

  /// No description provided for @sectionGithubWebhook.
  ///
  /// In id, this message translates to:
  /// **'Webhook GitHub'**
  String get sectionGithubWebhook;

  /// No description provided for @githubWebhookActive.
  ///
  /// In id, this message translates to:
  /// **'Aktif di {route}'**
  String githubWebhookActive(String route);

  /// No description provided for @githubWebhookInactive.
  ///
  /// In id, this message translates to:
  /// **'Belum aktif — set env {env} (minimal 16 karakter) lalu restart daemon.'**
  String githubWebhookInactive(String env);

  /// No description provided for @sectionWebhooksIn.
  ///
  /// In id, this message translates to:
  /// **'Webhook inbound'**
  String get sectionWebhooksIn;

  /// No description provided for @webhooksInEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada webhook inbound. Konfigurasi di data/webhooks_in.json atau lewat dokumen 05 §3c.'**
  String get webhooksInEmpty;

  /// No description provided for @webhookInTarget.
  ///
  /// In id, this message translates to:
  /// **'Target: {target}'**
  String webhookInTarget(String target);

  /// No description provided for @webhookInSecret.
  ///
  /// In id, this message translates to:
  /// **'Secret: {masked}'**
  String webhookInSecret(String masked);

  /// No description provided for @sectionFeeds.
  ///
  /// In id, this message translates to:
  /// **'Feed pantauan'**
  String get sectionFeeds;

  /// No description provided for @feedsEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada feed pantauan. Tambahkan URL RSS/Atom.'**
  String get feedsEmpty;

  /// No description provided for @feedUrlLabel.
  ///
  /// In id, this message translates to:
  /// **'URL feed RSS/Atom'**
  String get feedUrlLabel;

  /// No description provided for @feedAdd.
  ///
  /// In id, this message translates to:
  /// **'Tambah'**
  String get feedAdd;

  /// No description provided for @feedCheckNow.
  ///
  /// In id, this message translates to:
  /// **'Cek sekarang'**
  String get feedCheckNow;

  /// No description provided for @feedCheckResult.
  ///
  /// In id, this message translates to:
  /// **'{count} item baru'**
  String feedCheckResult(int count);

  /// No description provided for @feedCheckNoNew.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada item baru'**
  String get feedCheckNoNew;

  /// No description provided for @feedAdded.
  ///
  /// In id, this message translates to:
  /// **'Feed ditambahkan'**
  String get feedAdded;

  /// No description provided for @feedAddFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal tambah feed: {error}'**
  String feedAddFailed(String error);

  /// No description provided for @feedDeleted.
  ///
  /// In id, this message translates to:
  /// **'Feed dihapus'**
  String get feedDeleted;

  /// No description provided for @feedDeleteFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal hapus feed: {error}'**
  String feedDeleteFailed(String error);

  /// No description provided for @feedCheckFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal cek feed: {error}'**
  String feedCheckFailed(String error);

  /// No description provided for @deleteFeedTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus feed?'**
  String get deleteFeedTitle;

  /// No description provided for @deleteFeedBody.
  ///
  /// In id, this message translates to:
  /// **'Hapus {url} dari daftar pantauan?'**
  String deleteFeedBody(String url);

  /// No description provided for @feedCheckRunning.
  ///
  /// In id, this message translates to:
  /// **'Mengecek…'**
  String get feedCheckRunning;

  /// No description provided for @digestCardTitle.
  ///
  /// In id, this message translates to:
  /// **'Digest harian'**
  String get digestCardTitle;

  /// No description provided for @digestEmpty.
  ///
  /// In id, this message translates to:
  /// **'Digest belum tersedia.'**
  String get digestEmpty;

  /// No description provided for @digestLoadFailed.
  ///
  /// In id, this message translates to:
  /// **'Digest gagal dimuat: {error}'**
  String digestLoadFailed(String error);

  /// No description provided for @integrationsLoadFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal memuat integrasi: {error}'**
  String integrationsLoadFailed(String error);

  /// No description provided for @refreshLabel.
  ///
  /// In id, this message translates to:
  /// **'Muat ulang'**
  String get refreshLabel;

  /// No description provided for @chatSearchTooltip.
  ///
  /// In id, this message translates to:
  /// **'Cari dalam percakapan'**
  String get chatSearchTooltip;

  /// No description provided for @chatSearchHint.
  ///
  /// In id, this message translates to:
  /// **'Cari pesan…'**
  String get chatSearchHint;

  /// No description provided for @chatSearchNoResults.
  ///
  /// In id, this message translates to:
  /// **'tidak ada hasil'**
  String get chatSearchNoResults;

  /// No description provided for @chatSearchResults.
  ///
  /// In id, this message translates to:
  /// **'{count} cocok'**
  String chatSearchResults(int count);

  /// No description provided for @chatSearchClose.
  ///
  /// In id, this message translates to:
  /// **'Tutup pencarian'**
  String get chatSearchClose;

  /// No description provided for @providerWizardTitleAdd.
  ///
  /// In id, this message translates to:
  /// **'Tambah Provider AI'**
  String get providerWizardTitleAdd;

  /// No description provided for @providerWizardTitleEdit.
  ///
  /// In id, this message translates to:
  /// **'Ubah provider {id}'**
  String providerWizardTitleEdit(String id);

  /// No description provided for @providerWizardStepService.
  ///
  /// In id, this message translates to:
  /// **'Langkah 1 — pilih layanan AI'**
  String get providerWizardStepService;

  /// No description provided for @providerWizardStepDetail.
  ///
  /// In id, this message translates to:
  /// **'Langkah 2 — isi detail koneksi'**
  String get providerWizardStepDetail;

  /// No description provided for @providerWizardServiceHelp.
  ///
  /// In id, this message translates to:
  /// **'Pilih layanan yang kamu pakai. Alamat resmi dan model default akan terisi otomatis.'**
  String get providerWizardServiceHelp;

  /// No description provided for @providerWizardCustom.
  ///
  /// In id, this message translates to:
  /// **'Lainnya / Custom'**
  String get providerWizardCustom;

  /// No description provided for @providerWizardOllamaLocal.
  ///
  /// In id, this message translates to:
  /// **'Ollama (lokal)'**
  String get providerWizardOllamaLocal;

  /// No description provided for @providerWizardTypeLabel.
  ///
  /// In id, this message translates to:
  /// **'Tipe provider'**
  String get providerWizardTypeLabel;

  /// No description provided for @providerWizardTypeHelp.
  ///
  /// In id, this message translates to:
  /// **'Tipe bawaan: openai_compat, anthropic, gemini, ollama_native, mock, dll.'**
  String get providerWizardTypeHelp;

  /// No description provided for @providerWizardNameLabel.
  ///
  /// In id, this message translates to:
  /// **'Nama provider'**
  String get providerWizardNameLabel;

  /// No description provided for @providerWizardNameHelp.
  ///
  /// In id, this message translates to:
  /// **'Huruf kecil, angka, dan dash. Contoh: openai-utama.'**
  String get providerWizardNameHelp;

  /// No description provided for @providerWizardNameInvalid.
  ///
  /// In id, this message translates to:
  /// **'Nama tidak valid — gunakan huruf kecil, angka, dash.'**
  String get providerWizardNameInvalid;

  /// No description provided for @providerWizardBaseUrlLabel.
  ///
  /// In id, this message translates to:
  /// **'Base URL'**
  String get providerWizardBaseUrlLabel;

  /// No description provided for @providerWizardBaseUrlHelp.
  ///
  /// In id, this message translates to:
  /// **'Kosongkan untuk memakai alamat resmi layanan.'**
  String get providerWizardBaseUrlHelp;

  /// No description provided for @providerWizardBaseUrlPreset.
  ///
  /// In id, this message translates to:
  /// **'Default preset: {url}'**
  String providerWizardBaseUrlPreset(String url);

  /// No description provided for @providerWizardModelLabel.
  ///
  /// In id, this message translates to:
  /// **'Model'**
  String get providerWizardModelLabel;

  /// No description provided for @providerWizardModelHelp.
  ///
  /// In id, this message translates to:
  /// **'Boleh dikosongkan untuk memakai model default; bisa diganti kapan saja.'**
  String get providerWizardModelHelp;

  /// No description provided for @providerWizardApiKeyLabel.
  ///
  /// In id, this message translates to:
  /// **'API key'**
  String get providerWizardApiKeyLabel;

  /// No description provided for @providerWizardApiKeyHelp.
  ///
  /// In id, this message translates to:
  /// **'Disimpan aman di file env daemon (permission 600) — tidak pernah ditulis ke config.'**
  String get providerWizardApiKeyHelp;

  /// No description provided for @providerWizardEditKeyHint.
  ///
  /// In id, this message translates to:
  /// **'Biarkan kosong bila tidak ingin mengganti API key.'**
  String get providerWizardEditKeyHint;

  /// No description provided for @providerWizardToggleKey.
  ///
  /// In id, this message translates to:
  /// **'Tampil/sembunyikan API key'**
  String get providerWizardToggleKey;

  /// No description provided for @providerWizardKeyRequired.
  ///
  /// In id, this message translates to:
  /// **'API key wajib diisi untuk layanan ini.'**
  String get providerWizardKeyRequired;

  /// No description provided for @providerWizardEnabled.
  ///
  /// In id, this message translates to:
  /// **'Aktifkan provider'**
  String get providerWizardEnabled;

  /// No description provided for @providerWizardTest.
  ///
  /// In id, this message translates to:
  /// **'Test koneksi'**
  String get providerWizardTest;

  /// No description provided for @providerWizardTesting.
  ///
  /// In id, this message translates to:
  /// **'Menguji…'**
  String get providerWizardTesting;

  /// No description provided for @providerWizardTestOk.
  ///
  /// In id, this message translates to:
  /// **'Koneksi berhasil ({models} model ditemukan).'**
  String providerWizardTestOk(int models);

  /// No description provided for @providerWizardTestOkNoModels.
  ///
  /// In id, this message translates to:
  /// **'Koneksi berhasil.'**
  String get providerWizardTestOkNoModels;

  /// No description provided for @providerWizardTestFail.
  ///
  /// In id, this message translates to:
  /// **'Koneksi gagal.'**
  String get providerWizardTestFail;

  /// No description provided for @providerWizardRestartNote.
  ///
  /// In id, this message translates to:
  /// **'Setelah disimpan, restart daemon agar provider aktif.'**
  String get providerWizardRestartNote;

  /// No description provided for @providerWizardSave.
  ///
  /// In id, this message translates to:
  /// **'Simpan provider'**
  String get providerWizardSave;

  /// No description provided for @providerWizardCancel.
  ///
  /// In id, this message translates to:
  /// **'Batal'**
  String get providerWizardCancel;

  /// No description provided for @providerConfigSectionTitle.
  ///
  /// In id, this message translates to:
  /// **'Konfigurasi Provider (config/agent.yaml)'**
  String get providerConfigSectionTitle;

  /// No description provided for @providerConfigAdd.
  ///
  /// In id, this message translates to:
  /// **'Tambah Provider'**
  String get providerConfigAdd;

  /// No description provided for @providerConfigEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada provider di config. Tambahkan untuk mulai.'**
  String get providerConfigEmpty;

  /// No description provided for @providerConfigKeyOk.
  ///
  /// In id, this message translates to:
  /// **'API key terpasang'**
  String get providerConfigKeyOk;

  /// No description provided for @providerConfigKeyMissing.
  ///
  /// In id, this message translates to:
  /// **'API key belum di-set'**
  String get providerConfigKeyMissing;

  /// No description provided for @providerConfigDefaultChip.
  ///
  /// In id, this message translates to:
  /// **'default'**
  String get providerConfigDefaultChip;

  /// No description provided for @providerConfigDeleteConfirmTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus provider {id}?'**
  String providerConfigDeleteConfirmTitle(String id);

  /// No description provided for @providerConfigDeleteConfirmBody.
  ///
  /// In id, this message translates to:
  /// **'Entry dihapus dari config. Riwayat revisi tersimpan dan dapat di-rollback.'**
  String get providerConfigDeleteConfirmBody;

  /// No description provided for @providerConfigDelete.
  ///
  /// In id, this message translates to:
  /// **'Hapus'**
  String get providerConfigDelete;

  /// No description provided for @providerConfigEditTooltip.
  ///
  /// In id, this message translates to:
  /// **'Ubah provider'**
  String get providerConfigEditTooltip;

  /// No description provided for @providerConfigDeleteTooltip.
  ///
  /// In id, this message translates to:
  /// **'Hapus provider'**
  String get providerConfigDeleteTooltip;

  /// No description provided for @providerSetDefaultTooltip.
  ///
  /// In id, this message translates to:
  /// **'Jadikan provider default'**
  String get providerSetDefaultTooltip;

  /// No description provided for @providerDefaultSetOk.
  ///
  /// In id, this message translates to:
  /// **'{id} sekarang jadi provider default.'**
  String providerDefaultSetOk(String id);

  /// No description provided for @providerDefaultSetRestart.
  ///
  /// In id, this message translates to:
  /// **'{id} tersimpan sebagai provider default. Restart daemon agar aktif.'**
  String providerDefaultSetRestart(String id);

  /// No description provided for @providerDefaultSetFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal mengatur provider default: {error}'**
  String providerDefaultSetFailed(String error);

  /// No description provided for @providerRevisionsTitle.
  ///
  /// In id, this message translates to:
  /// **'Riwayat revisi config'**
  String get providerRevisionsTitle;

  /// No description provided for @providerRevisionsEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada revisi config.'**
  String get providerRevisionsEmpty;

  /// No description provided for @providerRollbackTooltip.
  ///
  /// In id, this message translates to:
  /// **'Rollback ke revisi ini'**
  String get providerRollbackTooltip;

  /// No description provided for @providerRollbackConfirmTitle.
  ///
  /// In id, this message translates to:
  /// **'Rollback ke revisi r{rev}?'**
  String providerRollbackConfirmTitle(int rev);

  /// No description provided for @providerRollbackConfirmBody.
  ///
  /// In id, this message translates to:
  /// **'Config akan kembali ke state revisi tersebut sebagai commit baru. Riwayat tetap tersimpan.'**
  String get providerRollbackConfirmBody;

  /// No description provided for @providerRollbackConfirmAction.
  ///
  /// In id, this message translates to:
  /// **'Rollback'**
  String get providerRollbackConfirmAction;

  /// No description provided for @providerRollbackOk.
  ///
  /// In id, this message translates to:
  /// **'Rollback ke r{rev} berhasil (revisi baru r{newRev}).'**
  String providerRollbackOk(int rev, int newRev);

  /// No description provided for @providerRollbackRestart.
  ///
  /// In id, this message translates to:
  /// **'Rollback ke r{rev} tersimpan. Restart daemon agar aktif.'**
  String providerRollbackRestart(int rev);

  /// No description provided for @providerRollbackFailed.
  ///
  /// In id, this message translates to:
  /// **'Rollback gagal: {error}'**
  String providerRollbackFailed(String error);

  /// No description provided for @providerFallbackBanner.
  ///
  /// In id, this message translates to:
  /// **'{from} gagal: {error} — jawaban dari {to} (fallback).'**
  String providerFallbackBanner(String from, String to, String error);

  /// No description provided for @pickProviderModelTitle.
  ///
  /// In id, this message translates to:
  /// **'Pilih provider & model'**
  String get pickProviderModelTitle;

  /// No description provided for @providerSwitched.
  ///
  /// In id, this message translates to:
  /// **'Provider/model diubah: {provider} · {model}'**
  String providerSwitched(String provider, String model);

  /// No description provided for @actionChangeModel.
  ///
  /// In id, this message translates to:
  /// **'Ganti model'**
  String get actionChangeModel;

  /// No description provided for @actionChangeProvider.
  ///
  /// In id, this message translates to:
  /// **'Ganti provider'**
  String get actionChangeProvider;

  /// No description provided for @actionDownloadModel.
  ///
  /// In id, this message translates to:
  /// **'Download model'**
  String get actionDownloadModel;

  /// No description provided for @pullConfirmTitle.
  ///
  /// In id, this message translates to:
  /// **'Download model {model}?'**
  String pullConfirmTitle(String model);

  /// No description provided for @pullConfirmBody.
  ///
  /// In id, this message translates to:
  /// **'Model akan diunduh ke Ollama lokal. Proses bisa memakan waktu dan kuota.'**
  String get pullConfirmBody;

  /// No description provided for @pullConfirmAction.
  ///
  /// In id, this message translates to:
  /// **'Download'**
  String get pullConfirmAction;

  /// No description provided for @pullOk.
  ///
  /// In id, this message translates to:
  /// **'Model {model} berhasil diunduh.'**
  String pullOk(String model);

  /// No description provided for @pullFailed.
  ///
  /// In id, this message translates to:
  /// **'Download model gagal: {error}'**
  String pullFailed(String error);

  /// No description provided for @providerConfigSaved.
  ///
  /// In id, this message translates to:
  /// **'Provider {id} tersimpan (revisi r{rev}). Restart daemon agar aktif.'**
  String providerConfigSaved(String id, int rev);

  /// No description provided for @providerConfigDeleted.
  ///
  /// In id, this message translates to:
  /// **'Provider {id} dihapus dari config. Restart daemon agar aktif.'**
  String providerConfigDeleted(String id);

  /// No description provided for @providerConfigLoadFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal memuat config provider (daemon lama atau config tidak tersedia).'**
  String get providerConfigLoadFailed;

  /// No description provided for @onboardingProviderTitle.
  ///
  /// In id, this message translates to:
  /// **'Hubungkan provider AI'**
  String get onboardingProviderTitle;

  /// No description provided for @onboardingProviderBody.
  ///
  /// In id, this message translates to:
  /// **'Tiko perlu satu provider AI untuk berpikir. Tambahkan API key (OpenAI, Anthropic, Gemini, Groq, dll.) atau pakai model lokal Ollama. Bisa dilewati dan diatur nanti di menu Providers.'**
  String get onboardingProviderBody;

  /// No description provided for @onboardingProviderSetup.
  ///
  /// In id, this message translates to:
  /// **'Setup provider sekarang'**
  String get onboardingProviderSetup;

  /// No description provided for @onboardingProviderSkip.
  ///
  /// In id, this message translates to:
  /// **'Nanti saja'**
  String get onboardingProviderSkip;

  /// No description provided for @mcpWizardTitleAdd.
  ///
  /// In id, this message translates to:
  /// **'Tambah server MCP'**
  String get mcpWizardTitleAdd;

  /// No description provided for @mcpWizardTitleEdit.
  ///
  /// In id, this message translates to:
  /// **'Ubah server MCP {id}'**
  String mcpWizardTitleEdit(String id);

  /// No description provided for @mcpWizardHelp.
  ///
  /// In id, this message translates to:
  /// **'Server MCP menambahkan tool eksternal ke Tiko. Pilih tipe: stdio (program lokal, mis. npx) atau http (endpoint remote). Secret yang Anda ketik disimpan di file env 0600, tidak pernah di file config.'**
  String get mcpWizardHelp;

  /// No description provided for @mcpWizardTypeStdio.
  ///
  /// In id, this message translates to:
  /// **'Lokal (stdio)'**
  String get mcpWizardTypeStdio;

  /// No description provided for @mcpWizardTypeHttp.
  ///
  /// In id, this message translates to:
  /// **'Remote (HTTP)'**
  String get mcpWizardTypeHttp;

  /// No description provided for @mcpWizardIdLabel.
  ///
  /// In id, this message translates to:
  /// **'Nama server'**
  String get mcpWizardIdLabel;

  /// No description provided for @mcpWizardIdHelp.
  ///
  /// In id, this message translates to:
  /// **'huruf kecil, angka, dash/underscore (maks. 32)'**
  String get mcpWizardIdHelp;

  /// No description provided for @mcpWizardIdInvalid.
  ///
  /// In id, this message translates to:
  /// **'Nama server wajib huruf kecil/angka/dash dan diawali huruf (maks. 32 karakter).'**
  String get mcpWizardIdInvalid;

  /// No description provided for @mcpWizardCommandLabel.
  ///
  /// In id, this message translates to:
  /// **'Perintah (command)'**
  String get mcpWizardCommandLabel;

  /// No description provided for @mcpWizardCommandHelp.
  ///
  /// In id, this message translates to:
  /// **'Executable yang di-spawn, mis. npx atau uvx'**
  String get mcpWizardCommandHelp;

  /// No description provided for @mcpWizardCommandRequired.
  ///
  /// In id, this message translates to:
  /// **'Perintah (command) wajib diisi untuk server stdio.'**
  String get mcpWizardCommandRequired;

  /// No description provided for @mcpWizardArgsLabel.
  ///
  /// In id, this message translates to:
  /// **'Argumen'**
  String get mcpWizardArgsLabel;

  /// No description provided for @mcpWizardArgsHelp.
  ///
  /// In id, this message translates to:
  /// **'Argumen dipisah spasi'**
  String get mcpWizardArgsHelp;

  /// No description provided for @mcpWizardUrlLabel.
  ///
  /// In id, this message translates to:
  /// **'URL endpoint MCP'**
  String get mcpWizardUrlLabel;

  /// No description provided for @mcpWizardUrlHelp.
  ///
  /// In id, this message translates to:
  /// **'Harus HTTP/HTTPS'**
  String get mcpWizardUrlHelp;

  /// No description provided for @mcpWizardUrlInvalid.
  ///
  /// In id, this message translates to:
  /// **'URL wajib berformat http(s):// yang valid.'**
  String get mcpWizardUrlInvalid;

  /// No description provided for @mcpWizardAllowLabel.
  ///
  /// In id, this message translates to:
  /// **'Allowlist tool'**
  String get mcpWizardAllowLabel;

  /// No description provided for @mcpWizardAllowHelp.
  ///
  /// In id, this message translates to:
  /// **'Nama tool yang boleh dipakai, pisahkan dengan koma — wajib diisi'**
  String get mcpWizardAllowHelp;

  /// No description provided for @mcpWizardAllowRequired.
  ///
  /// In id, this message translates to:
  /// **'Allowlist tool wajib diisi (minimal satu nama tool).'**
  String get mcpWizardAllowRequired;

  /// No description provided for @mcpWizardRiskLabel.
  ///
  /// In id, this message translates to:
  /// **'Tingkat risiko'**
  String get mcpWizardRiskLabel;

  /// No description provided for @mcpWizardRiskHelp.
  ///
  /// In id, this message translates to:
  /// **'Risiko minimal medium — menentukan wajib approval atau tidak'**
  String get mcpWizardRiskHelp;

  /// No description provided for @mcpWizardHeadersLabel.
  ///
  /// In id, this message translates to:
  /// **'Header HTTP (opsional)'**
  String get mcpWizardHeadersLabel;

  /// No description provided for @mcpWizardHeadersHelp.
  ///
  /// In id, this message translates to:
  /// **'Satu per baris, format Nama: nilai. Nilai plaintext otomatis dipindah ke env file.'**
  String get mcpWizardHeadersHelp;

  /// No description provided for @mcpWizardEnvLabel.
  ///
  /// In id, this message translates to:
  /// **'Env var (opsional)'**
  String get mcpWizardEnvLabel;

  /// No description provided for @mcpWizardEnvHelp.
  ///
  /// In id, this message translates to:
  /// **'Satu per baris, format NAMA: nilai. Nilai plaintext otomatis dipindah ke env file.'**
  String get mcpWizardEnvHelp;

  /// No description provided for @mcpWizardEnabled.
  ///
  /// In id, this message translates to:
  /// **'Server aktif'**
  String get mcpWizardEnabled;

  /// No description provided for @mcpWizardRestartNote.
  ///
  /// In id, this message translates to:
  /// **'Config tersimpan tervalidasi + versi (bisa di-rollback). Restart daemon agar server MCP dimuat.'**
  String get mcpWizardRestartNote;

  /// No description provided for @mcpConfigTitle.
  ///
  /// In id, this message translates to:
  /// **'Server MCP — config ({count}/{max})'**
  String mcpConfigTitle(int count, int max);

  /// No description provided for @mcpConfigAdd.
  ///
  /// In id, this message translates to:
  /// **'Tambah server'**
  String get mcpConfigAdd;

  /// No description provided for @mcpConfigEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada server MCP di config. Klik \"Tambah server\" untuk menambahkan tanpa edit file YAML.'**
  String get mcpConfigEmpty;

  /// No description provided for @mcpConfigLoadFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal memuat config MCP (daemon lama atau config tidak tersedia).'**
  String get mcpConfigLoadFailed;

  /// No description provided for @mcpConfigSaved.
  ///
  /// In id, this message translates to:
  /// **'Server MCP {id} tersimpan (revisi r{rev}). Restart daemon agar dimuat.'**
  String mcpConfigSaved(String id, int rev);

  /// No description provided for @mcpConfigSaveFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal menyimpan: {error}'**
  String mcpConfigSaveFailed(String error);

  /// No description provided for @mcpConfigDeleteTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus server MCP {id}?'**
  String mcpConfigDeleteTitle(String id);

  /// No description provided for @mcpConfigDeleteBody.
  ///
  /// In id, this message translates to:
  /// **'Entry dihapus dari config. Riwayat revisi tersimpan dan dapat di-rollback.'**
  String mcpConfigDeleteBody(String id);

  /// No description provided for @mcpConfigDeleteAction.
  ///
  /// In id, this message translates to:
  /// **'Hapus'**
  String get mcpConfigDeleteAction;

  /// No description provided for @mcpConfigDeleted.
  ///
  /// In id, this message translates to:
  /// **'Server MCP {id} dihapus dari config. Restart daemon agar berlaku.'**
  String mcpConfigDeleted(String id);

  /// No description provided for @mcpConfigToggled.
  ///
  /// In id, this message translates to:
  /// **'Server MCP {id} {state}. Restart daemon agar berlaku.'**
  String mcpConfigToggled(String id, String state);

  /// No description provided for @mcpConfigEdit.
  ///
  /// In id, this message translates to:
  /// **'Ubah server MCP'**
  String get mcpConfigEdit;

  /// No description provided for @mcpToolsLoaded.
  ///
  /// In id, this message translates to:
  /// **'{count} tool dimuat'**
  String mcpToolsLoaded(int count);

  /// No description provided for @mcpAllowSummary.
  ///
  /// In id, this message translates to:
  /// **'allow {count} tool'**
  String mcpAllowSummary(int count);

  /// No description provided for @toolsToggleHint.
  ///
  /// In id, this message translates to:
  /// **'Saklar aktif/nonaktif langsung berlaku'**
  String get toolsToggleHint;

  /// No description provided for @toolToggled.
  ///
  /// In id, this message translates to:
  /// **'Tool {name} {state}.'**
  String toolToggled(String name, String state);

  /// No description provided for @toolToggleFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal mengubah tool: {error}'**
  String toolToggleFailed(String error);

  /// No description provided for @stateOn.
  ///
  /// In id, this message translates to:
  /// **'diaktifkan'**
  String get stateOn;

  /// No description provided for @stateOff.
  ///
  /// In id, this message translates to:
  /// **'dinonaktifkan'**
  String get stateOff;

  /// No description provided for @channelsSetupEditableBody.
  ///
  /// In id, this message translates to:
  /// **'Klik ikon konfigurasi pada channel untuk mengisi kredensial — tersimpan aman di daemon (gateway.env, izin 0600) dan aktif setelah restart.'**
  String get channelsSetupEditableBody;

  /// No description provided for @channelConfigure.
  ///
  /// In id, this message translates to:
  /// **'Konfigurasi kredensial channel'**
  String get channelConfigure;

  /// No description provided for @channelEnvProgress.
  ///
  /// In id, this message translates to:
  /// **'{set}/{total} kredensial terisi'**
  String channelEnvProgress(int set, int total);

  /// No description provided for @channelEnvSetName.
  ///
  /// In id, this message translates to:
  /// **'{name} terisi'**
  String channelEnvSetName(String name);

  /// No description provided for @channelEnvSetUnsetName.
  ///
  /// In id, this message translates to:
  /// **'{name} belum diisi'**
  String channelEnvSetUnsetName(String name);

  /// No description provided for @channelEnvTitle.
  ///
  /// In id, this message translates to:
  /// **'Kredensial channel {channel}'**
  String channelEnvTitle(String channel);

  /// No description provided for @channelEnvHelp.
  ///
  /// In id, this message translates to:
  /// **'Isi variabel yang dibutuhkan channel ini. Kosongkan yang tidak ingin diubah — nilai tersimpan di daemon dan tidak pernah dikirim balik ke aplikasi.'**
  String get channelEnvHelp;

  /// No description provided for @channelEnvAlreadySet.
  ///
  /// In id, this message translates to:
  /// **'Sudah diisi di daemon'**
  String get channelEnvAlreadySet;

  /// No description provided for @channelEnvNothingToSave.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada nilai baru untuk disimpan'**
  String get channelEnvNothingToSave;

  /// No description provided for @channelEnvSaveFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal menyimpan: {error}'**
  String channelEnvSaveFailed(String error);

  /// No description provided for @channelEnvSaved.
  ///
  /// In id, this message translates to:
  /// **'Kredensial {channel} tersimpan. Restart daemon agar aktif.'**
  String channelEnvSaved(String channel);

  /// No description provided for @channelEnvSave.
  ///
  /// In id, this message translates to:
  /// **'Simpan'**
  String get channelEnvSave;

  /// No description provided for @backupTitle.
  ///
  /// In id, this message translates to:
  /// **'Backup & export'**
  String get backupTitle;

  /// No description provided for @backupHelp.
  ///
  /// In id, this message translates to:
  /// **'Buat snapshot pengaturan (config YAML + riwayat revisi + daftar env channel) ke folder data daemon.'**
  String get backupHelp;

  /// No description provided for @backupButton.
  ///
  /// In id, this message translates to:
  /// **'Buat backup sekarang'**
  String get backupButton;

  /// No description provided for @backupCreated.
  ///
  /// In id, this message translates to:
  /// **'Backup dibuat: {path}'**
  String backupCreated(String path);

  /// No description provided for @backupFailed.
  ///
  /// In id, this message translates to:
  /// **'Backup gagal: {error}'**
  String backupFailed(String error);

  /// No description provided for @backupListTitle.
  ///
  /// In id, this message translates to:
  /// **'Backup tersedia ({count})'**
  String backupListTitle(int count);

  /// No description provided for @backupExcludedNote.
  ///
  /// In id, this message translates to:
  /// **'Nilai secret tidak ikut disimpan'**
  String get backupExcludedNote;

  /// No description provided for @providerReloadTooltip.
  ///
  /// In id, this message translates to:
  /// **'Muat ulang provider tanpa restart'**
  String get providerReloadTooltip;

  /// No description provided for @providerReloaded.
  ///
  /// In id, this message translates to:
  /// **'{count} provider aktif tanpa restart'**
  String providerReloaded(int count);

  /// No description provided for @providerReloadFailed.
  ///
  /// In id, this message translates to:
  /// **'Hot-reload gagal: {error}'**
  String providerReloadFailed(String error);

  /// No description provided for @providerConfigSavedHot.
  ///
  /// In id, this message translates to:
  /// **'Provider {id} tersimpan dan langsung aktif'**
  String providerConfigSavedHot(String id);

  /// No description provided for @providerConfigDeletedHot.
  ///
  /// In id, this message translates to:
  /// **'Provider {id} dihapus dan langsung diterapkan'**
  String providerConfigDeletedHot(String id);

  /// No description provided for @navRouteTeams.
  ///
  /// In id, this message translates to:
  /// **'Tim bot'**
  String get navRouteTeams;

  /// No description provided for @navRouteResearch.
  ///
  /// In id, this message translates to:
  /// **'Riset'**
  String get navRouteResearch;

  /// No description provided for @researchTitle.
  ///
  /// In id, this message translates to:
  /// **'Riset otomatis'**
  String get researchTitle;

  /// No description provided for @researchSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{count} run tercatat'**
  String researchSubtitle(int count);

  /// No description provided for @researchEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada run riset. Mulai riset pertama Anda.'**
  String get researchEmpty;

  /// No description provided for @researchEmptyLoading.
  ///
  /// In id, this message translates to:
  /// **'Memuat run riset…'**
  String get researchEmptyLoading;

  /// No description provided for @researchStartTitle.
  ///
  /// In id, this message translates to:
  /// **'Mulai riset baru'**
  String get researchStartTitle;

  /// No description provided for @researchStartButton.
  ///
  /// In id, this message translates to:
  /// **'Mulai riset'**
  String get researchStartButton;

  /// No description provided for @researchQuestionLabel.
  ///
  /// In id, this message translates to:
  /// **'Pertanyaan riset'**
  String get researchQuestionLabel;

  /// No description provided for @researchQuestionHint.
  ///
  /// In id, this message translates to:
  /// **'mis. Bandingkan provider AI termurah untuk chatbot CS'**
  String get researchQuestionHint;

  /// No description provided for @researchConcurrencyLabel.
  ///
  /// In id, this message translates to:
  /// **'Paralelisme (1–4)'**
  String get researchConcurrencyLabel;

  /// No description provided for @researchStarted.
  ///
  /// In id, this message translates to:
  /// **'Riset dimulai: {runId}'**
  String researchStarted(String runId);

  /// No description provided for @researchStartFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal memulai riset: {error}'**
  String researchStartFailed(String error);

  /// No description provided for @researchDetailTitle.
  ///
  /// In id, this message translates to:
  /// **'Detail run {runId}'**
  String researchDetailTitle(String runId);

  /// No description provided for @researchNoReport.
  ///
  /// In id, this message translates to:
  /// **'Laporan belum tersedia untuk run ini.'**
  String get researchNoReport;

  /// No description provided for @researchRunStats.
  ///
  /// In id, this message translates to:
  /// **'{tokens} token · {toolCalls} pemanggilan tool'**
  String researchRunStats(int tokens, int toolCalls);

  /// No description provided for @teamsTitle.
  ///
  /// In id, this message translates to:
  /// **'Tim bot'**
  String get teamsTitle;

  /// No description provided for @teamsSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{count} tim terdaftar'**
  String teamsSubtitle(int count);

  /// No description provided for @teamsEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada tim bot. Buat tim pertama Anda.'**
  String get teamsEmpty;

  /// No description provided for @teamsEmptyLoading.
  ///
  /// In id, this message translates to:
  /// **'Memuat tim bot…'**
  String get teamsEmptyLoading;

  /// No description provided for @teamsCreateTitle.
  ///
  /// In id, this message translates to:
  /// **'Buat tim baru'**
  String get teamsCreateTitle;

  /// No description provided for @teamsEditTitle.
  ///
  /// In id, this message translates to:
  /// **'Edit tim {id}'**
  String teamsEditTitle(String id);

  /// No description provided for @teamsCreateButton.
  ///
  /// In id, this message translates to:
  /// **'Buat tim'**
  String get teamsCreateButton;

  /// No description provided for @teamsIdLabel.
  ///
  /// In id, this message translates to:
  /// **'ID tim (huruf kecil, angka, -)'**
  String get teamsIdLabel;

  /// No description provided for @teamsNameLabel.
  ///
  /// In id, this message translates to:
  /// **'Nama tim'**
  String get teamsNameLabel;

  /// No description provided for @teamsDescriptionLabel.
  ///
  /// In id, this message translates to:
  /// **'Deskripsi'**
  String get teamsDescriptionLabel;

  /// No description provided for @teamsMembersLabel.
  ///
  /// In id, this message translates to:
  /// **'Anggota — satu per baris: id: prompt'**
  String get teamsMembersLabel;

  /// No description provided for @teamsMemberCount.
  ///
  /// In id, this message translates to:
  /// **'{count} anggota'**
  String teamsMemberCount(int count);

  /// No description provided for @teamsRunTitle.
  ///
  /// In id, this message translates to:
  /// **'Jalankan tim {name}'**
  String teamsRunTitle(String name);

  /// No description provided for @teamsGoalLabel.
  ///
  /// In id, this message translates to:
  /// **'Tujuan/goal tim'**
  String get teamsGoalLabel;

  /// No description provided for @teamsVerifyLabel.
  ///
  /// In id, this message translates to:
  /// **'Perintah verifikasi (opsional)'**
  String get teamsVerifyLabel;

  /// No description provided for @teamsConcurrencyLabel.
  ///
  /// In id, this message translates to:
  /// **'Paralelisme (1–8)'**
  String get teamsConcurrencyLabel;

  /// No description provided for @teamsRunButton.
  ///
  /// In id, this message translates to:
  /// **'Jalankan'**
  String get teamsRunButton;

  /// No description provided for @teamsRunStarted.
  ///
  /// In id, this message translates to:
  /// **'Run tim dimulai: {runId}'**
  String teamsRunStarted(String runId);

  /// No description provided for @teamsRunFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal menjalankan tim: {error}'**
  String teamsRunFailed(String error);

  /// No description provided for @teamsDeleteTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus tim {id}?'**
  String teamsDeleteTitle(String id);

  /// No description provided for @teamsDeleteConfirm.
  ///
  /// In id, this message translates to:
  /// **'Tim \"{name}\" akan dihapus permanen.'**
  String teamsDeleteConfirm(String name);

  /// No description provided for @teamsDeleted.
  ///
  /// In id, this message translates to:
  /// **'Tim {id} dihapus'**
  String teamsDeleted(String id);

  /// No description provided for @teamsDeleteFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal menghapus tim {id}'**
  String teamsDeleteFailed(String id);

  /// No description provided for @teamsSaved.
  ///
  /// In id, this message translates to:
  /// **'Tim {id} tersimpan'**
  String teamsSaved(String id);

  /// No description provided for @teamsSaveFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal menyimpan tim: {error}'**
  String teamsSaveFailed(String error);

  /// No description provided for @estopCardTitle.
  ///
  /// In id, this message translates to:
  /// **'ESTOP darurat'**
  String get estopCardTitle;

  /// No description provided for @estopEngaged.
  ///
  /// In id, this message translates to:
  /// **'ESTOP AKTIF — turn baru dijeda'**
  String get estopEngaged;

  /// No description provided for @estopReleased.
  ///
  /// In id, this message translates to:
  /// **'Runtime berjalan normal'**
  String get estopReleased;

  /// No description provided for @estopEngageButton.
  ///
  /// In id, this message translates to:
  /// **'Aktifkan ESTOP'**
  String get estopEngageButton;

  /// No description provided for @estopReleaseButton.
  ///
  /// In id, this message translates to:
  /// **'Lepaskan ESTOP'**
  String get estopReleaseButton;

  /// No description provided for @estopEngageTitle.
  ///
  /// In id, this message translates to:
  /// **'Aktifkan ESTOP?'**
  String get estopEngageTitle;

  /// No description provided for @estopReleaseTitle.
  ///
  /// In id, this message translates to:
  /// **'Lepaskan ESTOP?'**
  String get estopReleaseTitle;

  /// No description provided for @estopReleaseConfirm.
  ///
  /// In id, this message translates to:
  /// **'Runtime akan menerima turn baru kembali. Turn yang sedang berjalan tidak pernah dibunuh.'**
  String get estopReleaseConfirm;

  /// No description provided for @estopReasonHint.
  ///
  /// In id, this message translates to:
  /// **'Alasan (opsional)'**
  String get estopReasonHint;

  /// No description provided for @estopReasonLabel.
  ///
  /// In id, this message translates to:
  /// **'Alasan: {reason}'**
  String estopReasonLabel(String reason);

  /// No description provided for @estopEngagedAtLabel.
  ///
  /// In id, this message translates to:
  /// **'Diaktifkan pada'**
  String get estopEngagedAtLabel;

  /// No description provided for @estopToggled.
  ///
  /// In id, this message translates to:
  /// **'Status ESTOP diperbarui'**
  String get estopToggled;

  /// No description provided for @estopToggleFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal memperbarui ESTOP'**
  String get estopToggleFailed;

  /// No description provided for @insightsCardTitle.
  ///
  /// In id, this message translates to:
  /// **'Insight pemakaian'**
  String get insightsCardTitle;

  /// No description provided for @insightsDaysLabel.
  ///
  /// In id, this message translates to:
  /// **'{days} hari'**
  String insightsDaysLabel(int days);

  /// No description provided for @insightsNoData.
  ///
  /// In id, this message translates to:
  /// **'Belum ada data pemakaian.'**
  String get insightsNoData;

  /// No description provided for @insightsOverviewLine.
  ///
  /// In id, this message translates to:
  /// **'{turns} turn · {tokens} token · {toolCalls} tool call · \$\${cost}'**
  String insightsOverviewLine(
    int turns,
    int tokens,
    int toolCalls,
    String cost,
  );

  /// No description provided for @insightsSuccessRateLine.
  ///
  /// In id, this message translates to:
  /// **'Tingkat sukses: {rate}%'**
  String insightsSuccessRateLine(String rate);

  /// No description provided for @insightsTopModelsTitle.
  ///
  /// In id, this message translates to:
  /// **'Model teratas'**
  String get insightsTopModelsTitle;

  /// No description provided for @insightsModelTokensLine.
  ///
  /// In id, this message translates to:
  /// **'{tokens} token'**
  String insightsModelTokensLine(int tokens);

  /// No description provided for @surfaceCatalogsTitle.
  ///
  /// In id, this message translates to:
  /// **'Katalog komponen A2UI'**
  String get surfaceCatalogsTitle;

  /// No description provided for @surfaceCatalogComponents.
  ///
  /// In id, this message translates to:
  /// **'{count} komponen diizinkan'**
  String surfaceCatalogComponents(int count);

  /// No description provided for @compactSessionAction.
  ///
  /// In id, this message translates to:
  /// **'Compact (ringkas konteks)'**
  String get compactSessionAction;

  /// No description provided for @compactSessionDone.
  ///
  /// In id, this message translates to:
  /// **'Kompaksi selesai: {message}'**
  String compactSessionDone(String message);

  /// No description provided for @compactSessionFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal kompaksi: {error}'**
  String compactSessionFailed(String error);

  /// No description provided for @slashHelpTooltip.
  ///
  /// In id, this message translates to:
  /// **'Perintah slash yang tersedia'**
  String get slashHelpTooltip;

  /// No description provided for @slashHelpTitle.
  ///
  /// In id, this message translates to:
  /// **'Perintah slash'**
  String get slashHelpTitle;

  /// No description provided for @slashHelpIntro.
  ///
  /// In id, this message translates to:
  /// **'Ketik perintah berikut langsung di kolom chat — diproses internal runtime.'**
  String get slashHelpIntro;

  /// No description provided for @slashHelpBtw.
  ///
  /// In id, this message translates to:
  /// **'Tanya sekilas tanpa mengganggu sesi aktif.'**
  String get slashHelpBtw;

  /// No description provided for @slashHelpCompact.
  ///
  /// In id, this message translates to:
  /// **'Ringkas konteks sesi untuk hemat token.'**
  String get slashHelpCompact;

  /// No description provided for @slashHelpPlan.
  ///
  /// In id, this message translates to:
  /// **'Susun rencana kerja untuk sebuah tugas.'**
  String get slashHelpPlan;

  /// No description provided for @slashHelpInsights.
  ///
  /// In id, this message translates to:
  /// **'Laporan pemakaian (hari, default 30).'**
  String get slashHelpInsights;

  /// No description provided for @slashHelpPause.
  ///
  /// In id, this message translates to:
  /// **'Hentikan sementara turn baru (ESTOP).'**
  String get slashHelpPause;

  /// No description provided for @slashHelpResume.
  ///
  /// In id, this message translates to:
  /// **'Lanjutkan runtime setelah pause.'**
  String get slashHelpResume;

  /// No description provided for @slashHelpFast.
  ///
  /// In id, this message translates to:
  /// **'Ganti ke provider cepat.'**
  String get slashHelpFast;

  /// No description provided for @slashHelpReasoning.
  ///
  /// In id, this message translates to:
  /// **'Atur mode reasoning.'**
  String get slashHelpReasoning;

  /// No description provided for @slashHelpFeedback.
  ///
  /// In id, this message translates to:
  /// **'Beri feedback turn terakhir.'**
  String get slashHelpFeedback;

  /// No description provided for @editAction.
  ///
  /// In id, this message translates to:
  /// **'Edit'**
  String get editAction;

  /// No description provided for @backupRestoreButton.
  ///
  /// In id, this message translates to:
  /// **'Restore'**
  String get backupRestoreButton;

  /// No description provided for @backupRestoreTitle.
  ///
  /// In id, this message translates to:
  /// **'Restore config dari backup'**
  String get backupRestoreTitle;

  /// No description provided for @backupRestoreEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada backup tersimpan. Buat backup terlebih dahulu.'**
  String get backupRestoreEmpty;

  /// No description provided for @backupRestored.
  ///
  /// In id, this message translates to:
  /// **'Config direstore dari {name} (revisi {revision})'**
  String backupRestored(String name, String revision);

  /// No description provided for @backupRestoreListFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal memuat daftar backup: {error}'**
  String backupRestoreListFailed(String error);

  /// No description provided for @backupRestoreNote.
  ///
  /// In id, this message translates to:
  /// **'Restore menimpa config YAML; secret env tidak berubah'**
  String get backupRestoreNote;

  /// No description provided for @backupDataButton.
  ///
  /// In id, this message translates to:
  /// **'Backup data'**
  String get backupDataButton;

  /// No description provided for @backupDataLabel.
  ///
  /// In id, this message translates to:
  /// **'{name} (data)'**
  String backupDataLabel(Object name);

  /// No description provided for @backupRestoreSectionsHint.
  ///
  /// In id, this message translates to:
  /// **'Pilih section yang direstore (kosong = semua):'**
  String get backupRestoreSectionsHint;

  /// No description provided for @backupDownloadTooltip.
  ///
  /// In id, this message translates to:
  /// **'Unduh snapshot ke perangkat'**
  String get backupDownloadTooltip;

  /// No description provided for @backupDownloaded.
  ///
  /// In id, this message translates to:
  /// **'Snapshot diunduh: {path}'**
  String backupDownloaded(String path);

  /// No description provided for @backupDownloadFailed.
  ///
  /// In id, this message translates to:
  /// **'Unduh snapshot gagal: {error}'**
  String backupDownloadFailed(String error);

  /// No description provided for @a2uiSurfaceManage.
  ///
  /// In id, this message translates to:
  /// **'Kelola'**
  String get a2uiSurfaceManage;

  /// No description provided for @a2uiDeleteSurfaceTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus surface?'**
  String get a2uiDeleteSurfaceTitle;

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'{id} akan dihapus dari halaman ini.'**
  String a2uiDeleteSurfaceBody(String id);

  /// No description provided for @fileCopied.
  ///
  /// In id, this message translates to:
  /// **'File tersalin'**
  String get fileCopied;

  /// No description provided for @artifactTabPreview.
  ///
  /// In id, this message translates to:
  /// **'Preview'**
  String get artifactTabPreview;

  /// No description provided for @artifactTabCode.
  ///
  /// In id, this message translates to:
  /// **'Code'**
  String get artifactTabCode;

  /// No description provided for @artifactTabDiff.
  ///
  /// In id, this message translates to:
  /// **'Diff'**
  String get artifactTabDiff;

  /// No description provided for @artifactBinaryPreview.
  ///
  /// In id, this message translates to:
  /// **'(File biner — pratinjau teks tidak tersedia)'**
  String get artifactBinaryPreview;

  /// No description provided for @artifactImageNotLoaded.
  ///
  /// In id, this message translates to:
  /// **'(Gambar belum termuat...)'**
  String get artifactImageNotLoaded;

  /// No description provided for @artifactTruncated.
  ///
  /// In id, this message translates to:
  /// **'… (terpotong di batas server)'**
  String get artifactTruncated;

  /// No description provided for @artifactNoBakVersion.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada versi `.bak` untuk dibandingkan.'**
  String get artifactNoBakVersion;

  /// No description provided for @artifactDiffTruncated.
  ///
  /// In id, this message translates to:
  /// **'… diff terpotong di batas server'**
  String get artifactDiffTruncated;

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'delivery {state}'**
  String deliveryStateLabel(String state);

  /// No description provided for @runNow.
  ///
  /// In id, this message translates to:
  /// **'Jalankan sekarang'**
  String get runNow;

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'Catatan tidak ditemukan: {path}'**
  String noteNotFound(String path);

  /// No description provided for @hookTypeWebhook.
  ///
  /// In id, this message translates to:
  /// **'Webhook'**
  String get hookTypeWebhook;

  /// No description provided for @hookTypeScript.
  ///
  /// In id, this message translates to:
  /// **'Script'**
  String get hookTypeScript;

  /// No description provided for @memoryLayerImportance.
  ///
  /// In id, this message translates to:
  /// **'Importance'**
  String get memoryLayerImportance;

  /// No description provided for @memoryLayerEpisodic.
  ///
  /// In id, this message translates to:
  /// **'episodic'**
  String get memoryLayerEpisodic;

  /// No description provided for @memoryLayerSemantic.
  ///
  /// In id, this message translates to:
  /// **'semantic'**
  String get memoryLayerSemantic;

  /// No description provided for @memoryLayerProcedural.
  ///
  /// In id, this message translates to:
  /// **'procedural'**
  String get memoryLayerProcedural;

  /// No description provided for @retentionPolicyTitle.
  ///
  /// In id, this message translates to:
  /// **'Kebijakan retensi (anti-churn)'**
  String get retentionPolicyTitle;

  /// No description provided for @resetAll.
  ///
  /// In id, this message translates to:
  /// **'Reset semua'**
  String get resetAll;

  /// No description provided for @unavailableLegacyDaemon.
  ///
  /// In id, this message translates to:
  /// **'Belum tersedia (daemon lama?)'**
  String get unavailableLegacyDaemon;

  /// No description provided for @scan.
  ///
  /// In id, this message translates to:
  /// **'Scan'**
  String get scan;

  /// No description provided for @workOn.
  ///
  /// In id, this message translates to:
  /// **'Kerjakan'**
  String get workOn;

  /// No description provided for @stopTurn.
  ///
  /// In id, this message translates to:
  /// **'Stop'**
  String get stopTurn;

  /// No description provided for @securitySectionSafety.
  ///
  /// In id, this message translates to:
  /// **'Safety'**
  String get securitySectionSafety;

  /// No description provided for @securitySectionTokenAnomaly.
  ///
  /// In id, this message translates to:
  /// **'Token anomaly (E1)'**
  String get securitySectionTokenAnomaly;

  /// No description provided for @securitySectionPluginConsent.
  ///
  /// In id, this message translates to:
  /// **'Plugin & consent'**
  String get securitySectionPluginConsent;

  /// No description provided for @securitySectionGuardRate.
  ///
  /// In id, this message translates to:
  /// **'Guard & rate'**
  String get securitySectionGuardRate;

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'Izin tools — {slug}'**
  String skillsToolPermissionTitle(String slug);

  /// No description provided for @skillsToolPermissions.
  ///
  /// In id, this message translates to:
  /// **'Izin tools'**
  String get skillsToolPermissions;

  /// No description provided for @edit.
  ///
  /// In id, this message translates to:
  /// **'Edit'**
  String get edit;

  /// No description provided for @skillsNoCustomPermissions.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada izin tools khusus — skill memakai tool yang tersedia umum.'**
  String get skillsNoCustomPermissions;

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'kapabilitas: {capabilities}'**
  String smartHomeCapabilities(String capabilities);

  /// No description provided for @toolHookDeleteTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus tool hook?'**
  String get toolHookDeleteTitle;

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'Aturan tool hook #{index} akan dihapus permanen.'**
  String toolHookDeleteBody(int index);

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'Tool hook #{index} dihapus'**
  String toolHookDeleted(int index);

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'Gagal hapus tool hook #{index}: {error}'**
  String toolHookDeleteFailed(int index, String error);

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'Gagal simpan tool hook: {error}'**
  String toolHookSaveFailed(String error);

  /// No description provided for @toolHookEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada tool hook'**
  String get toolHookEmpty;

  /// No description provided for @hookPhasePre.
  ///
  /// In id, this message translates to:
  /// **'Pre'**
  String get hookPhasePre;

  /// No description provided for @hookPhasePost.
  ///
  /// In id, this message translates to:
  /// **'Post'**
  String get hookPhasePost;

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'URL disalin: {url}'**
  String urlCopied(String url);

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'default: {provider}'**
  String routingDefaultProvider(String provider);

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'tier {tier} → {provider}'**
  String routingTierMapping(String tier, String provider);

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'default ({id})'**
  String providerDefaultLabel(String id);

  /// No description provided for @providerDefaultTag.
  ///
  /// In id, this message translates to:
  /// **'default'**
  String get providerDefaultTag;

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'Tool hook {tool} ditambahkan'**
  String toolHookAdded(String tool);

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'Tool hook #{index} diperbarui'**
  String toolHookUpdated(int index);

  /// No description provided for @toolHookAddTitle.
  ///
  /// In id, this message translates to:
  /// **'Tambah tool hook'**
  String get toolHookAddTitle;

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'Ubah tool hook {tool}'**
  String toolHookEditTitle(String tool);

  /// No description provided for @toolHookToolLabel.
  ///
  /// In id, this message translates to:
  /// **'Tool'**
  String get toolHookToolLabel;

  /// No description provided for @toolHookToolHint.
  ///
  /// In id, this message translates to:
  /// **'shell, execute_code, atau *'**
  String get toolHookToolHint;

  /// No description provided for @toolHookScriptPathLabel.
  ///
  /// In id, this message translates to:
  /// **'Path script'**
  String get toolHookScriptPathLabel;

  /// No description provided for @toolHookScriptPathHint.
  ///
  /// In id, this message translates to:
  /// **'hooks/deny-rm.sh'**
  String get toolHookScriptPathHint;

  /// No description provided for @toolHookScriptPathHelper.
  ///
  /// In id, this message translates to:
  /// **'Path relatif workspace, tanpa ../ atau ~'**
  String get toolHookScriptPathHelper;

  /// No description provided for @toolHookTimeoutLabel.
  ///
  /// In id, this message translates to:
  /// **'Timeout (detik)'**
  String get toolHookTimeoutLabel;

  /// No description provided for @toolHookEnvLabel.
  ///
  /// In id, this message translates to:
  /// **'Env (opsional)'**
  String get toolHookEnvLabel;

  /// No description provided for @toolHookEnvHint.
  ///
  /// In id, this message translates to:
  /// **'MODE=strict'**
  String get toolHookEnvHint;

  /// No description provided for @toolHookEmptyDescription.
  ///
  /// In id, this message translates to:
  /// **'Aturan pre/post hook menjalankan script sebelum/sesudah tool dipakai — mis. blokir `rm -rf` di fase pre (exit 2).'**
  String get toolHookEmptyDescription;

  /// No description provided for @toolHookErrToolRequired.
  ///
  /// In id, this message translates to:
  /// **'Nama tool wajib diisi (atau * untuk semua)'**
  String get toolHookErrToolRequired;

  /// No description provided for @toolHookErrScriptRequired.
  ///
  /// In id, this message translates to:
  /// **'Path script wajib diisi'**
  String get toolHookErrScriptRequired;

  /// No description provided for @toolHookErrScriptRelative.
  ///
  /// In id, this message translates to:
  /// **'Script harus path relatif workspace (tanpa ../ ~)'**
  String get toolHookErrScriptRelative;

  /// No description provided for @toolHookErrTimeout.
  ///
  /// In id, this message translates to:
  /// **'Timeout 1-120 detik'**
  String get toolHookErrTimeout;

  /// No description provided for @toolHookErrEnvFormat.
  ///
  /// In id, this message translates to:
  /// **'Env harus format KEY=VALUE per baris'**
  String get toolHookErrEnvFormat;

  /// No description provided for @toolHookPreBehavior.
  ///
  /// In id, this message translates to:
  /// **'Exit 2 = tool call ditolak; error lain fail-open.'**
  String get toolHookPreBehavior;

  /// No description provided for @toolHookPostBehavior.
  ///
  /// In id, this message translates to:
  /// **'Observasional — tidak mengubah hasil tool.'**
  String get toolHookPostBehavior;

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'UI dinamis agent (A2UI) · {count} surface'**
  String a2uiSurfaceHeader(int count);

  /// No description provided for @a2uiSurfaceRefreshTooltip.
  ///
  /// In id, this message translates to:
  /// **'Muat ulang surface A2UI'**
  String get a2uiSurfaceRefreshTooltip;

  /// No description provided for @artifactDownloadTooltip.
  ///
  /// In id, this message translates to:
  /// **'Unduh file'**
  String get artifactDownloadTooltip;

  /// No description provided for @artifactPublishTooltip.
  ///
  /// In id, this message translates to:
  /// **'Publikasikan artifact (share)'**
  String get artifactPublishTooltip;

  /// No description provided for @auditEntryError.
  ///
  /// In id, this message translates to:
  /// **'error: {error}'**
  String auditEntryError(Object error);

  /// No description provided for @missionActionFailed.
  ///
  /// In id, this message translates to:
  /// **'Aksi gagal — lihat log daemon'**
  String get missionActionFailed;

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'Autopilot: {state} — scan {scans}, usul {proposed}, lewati {skipped}'**
  String missionAutopilotStatus(
    String state,
    String scans,
    String proposed,
    String skipped,
  );

  /// No description provided for @missionAutopilotInactive.
  ///
  /// In id, this message translates to:
  /// **'nonaktif'**
  String get missionAutopilotInactive;

  /// No description provided for @missionAutopilotPaused.
  ///
  /// In id, this message translates to:
  /// **'dijeda'**
  String get missionAutopilotPaused;

  /// No description provided for @missionAutopilotActive.
  ///
  /// In id, this message translates to:
  /// **'aktif'**
  String get missionAutopilotActive;

  /// No description provided for @missionResume.
  ///
  /// In id, this message translates to:
  /// **'Lanjut'**
  String get missionResume;

  /// No description provided for @missionPause.
  ///
  /// In id, this message translates to:
  /// **'Jeda'**
  String get missionPause;

  /// No description provided for @missionAutopilotResumedToast.
  ///
  /// In id, this message translates to:
  /// **'Autopilot dilanjutkan'**
  String get missionAutopilotResumedToast;

  /// No description provided for @missionAutopilotPausedToast.
  ///
  /// In id, this message translates to:
  /// **'Autopilot dijeda'**
  String get missionAutopilotPausedToast;

  /// No description provided for @retentionPolicyResetToast.
  ///
  /// In id, this message translates to:
  /// **'Kebijakan retensi direset'**
  String get retentionPolicyResetToast;

  /// No description provided for @retentionEmpty.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada entri — belum ada sinyal yang dibatasi.'**
  String get retentionEmpty;

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'{key} — ditambahkan {added}'**
  String retentionEntryAdded(String key, String added);

  /// No description provided for @retentionEntryEscalated.
  ///
  /// In id, this message translates to:
  /// **' (tereskalasi)'**
  String get retentionEntryEscalated;

  /// No description provided for @retentionResetEntryTooltip.
  ///
  /// In id, this message translates to:
  /// **'Reset entri ini'**
  String get retentionResetEntryTooltip;

  /// No description provided for @retentionEntryResetToast.
  ///
  /// In id, this message translates to:
  /// **'Entri direset'**
  String get retentionEntryResetToast;

  /// No description provided for @missionCardsTitle.
  ///
  /// In id, this message translates to:
  /// **'Kartu misi'**
  String get missionCardsTitle;

  /// No description provided for @missionBoardNoSnapshot.
  ///
  /// In id, this message translates to:
  /// **'Belum ada snapshot — tekan muat ulang.'**
  String get missionBoardNoSnapshot;

  /// No description provided for @missionBoardNoCards.
  ///
  /// In id, this message translates to:
  /// **'Belum ada kartu misi. Jalankan scan atau aktifkan autopilot.'**
  String get missionBoardNoCards;

  /// No description provided for @missionExecuteToast.
  ///
  /// In id, this message translates to:
  /// **'Eksekusi misi dimulai — pantau di kartu'**
  String get missionExecuteToast;

  /// No description provided for @missionTitlePrefix.
  ///
  /// In id, this message translates to:
  /// **'Misi: '**
  String get missionTitlePrefix;

  /// No description provided for @skillsToolNameFieldLabel.
  ///
  /// In id, this message translates to:
  /// **'Nama tool (pisahkan dengan koma)'**
  String get skillsToolNameFieldLabel;

  /// No description provided for @skillsToolNameFieldHint.
  ///
  /// In id, this message translates to:
  /// **'shell, browser_open, memory_search'**
  String get skillsToolNameFieldHint;

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'state: {state}'**
  String smartHomeStateLabel(String state);

  /// No description provided for @smartHomeOnline.
  ///
  /// In id, this message translates to:
  /// **'online'**
  String get smartHomeOnline;

  /// No description provided for @smartHomeOffline.
  ///
  /// In id, this message translates to:
  /// **'offline'**
  String get smartHomeOffline;

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'default ({id})'**
  String providerDefaultItem(String id);

  /// UI/UX audit: migrated from hardcoded string.
  ///
  /// In id, this message translates to:
  /// **'{id} (default)'**
  String providerDefaultSuffix(String id);

  /// No description provided for @highContrastTitle.
  ///
  /// In id, this message translates to:
  /// **'Kontras tinggi'**
  String get highContrastTitle;

  /// No description provided for @highContrastSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Perkuat border dan teks sekunder untuk keterbacaan'**
  String get highContrastSubtitle;

  /// No description provided for @uiuxPaletteHint.
  ///
  /// In id, this message translates to:
  /// **'Command palette (Ctrl+K / Cmd+K)'**
  String get uiuxPaletteHint;

  /// No description provided for @uiuxStudioOpen.
  ///
  /// In id, this message translates to:
  /// **'Buka Studio UI'**
  String get uiuxStudioOpen;

  /// No description provided for @uiuxStudioTitle.
  ///
  /// In id, this message translates to:
  /// **'Studio UI'**
  String get uiuxStudioTitle;

  /// No description provided for @uiuxStudioSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Galeri token tema & komponen, plus kepadatan tampilan'**
  String get uiuxStudioSubtitle;

  /// No description provided for @uiuxDensityTitle.
  ///
  /// In id, this message translates to:
  /// **'Kepadatan tampilan'**
  String get uiuxDensityTitle;

  /// No description provided for @uiuxDensityComfortable.
  ///
  /// In id, this message translates to:
  /// **'Nyaman'**
  String get uiuxDensityComfortable;

  /// No description provided for @uiuxDensityCompact.
  ///
  /// In id, this message translates to:
  /// **'Padat'**
  String get uiuxDensityCompact;

  /// No description provided for @uiuxDensityHint.
  ///
  /// In id, this message translates to:
  /// **'Padat memperkecil ukuran kontrol untuk workspace yang rapat.'**
  String get uiuxDensityHint;

  /// No description provided for @uiuxSectionTokens.
  ///
  /// In id, this message translates to:
  /// **'Warna & token'**
  String get uiuxSectionTokens;

  /// No description provided for @uiuxSectionTypography.
  ///
  /// In id, this message translates to:
  /// **'Tipografi'**
  String get uiuxSectionTypography;

  /// No description provided for @uiuxSectionComponents.
  ///
  /// In id, this message translates to:
  /// **'Komponen'**
  String get uiuxSectionComponents;

  /// No description provided for @uiuxSectionBehavior.
  ///
  /// In id, this message translates to:
  /// **'Perilaku'**
  String get uiuxSectionBehavior;

  /// UIUX-41: migrasi UiuxLabels ke ARB.
  ///
  /// In id, this message translates to:
  /// **'Selalu izinkan \"{tool}\" di sesi ini'**
  String uiuxAlwaysAllowSession(String tool);

  /// UIUX-41: migrasi UiuxLabels ke ARB.
  ///
  /// In id, this message translates to:
  /// **'\"{tool}\" otomatis disetujui untuk sesi ini'**
  String uiuxSessionAllowApplied(String tool);

  /// No description provided for @uiuxApprovalKeysHint.
  ///
  /// In id, this message translates to:
  /// **'Keyboard: Y setujui · N tolak (request teratas)'**
  String get uiuxApprovalKeysHint;

  /// No description provided for @swarmBoardTitle.
  ///
  /// In id, this message translates to:
  /// **'Papan Swarm'**
  String get swarmBoardTitle;

  /// No description provided for @swarmBoardSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{count} run tercatat'**
  String swarmBoardSubtitle(int count);

  /// No description provided for @swarmBoardEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada run swarm. Jalankan tim bot untuk memulai.'**
  String get swarmBoardEmpty;

  /// No description provided for @swarmBoardEmptyLoading.
  ///
  /// In id, this message translates to:
  /// **'Memuat papan swarm…'**
  String get swarmBoardEmptyLoading;

  /// No description provided for @swarmBoardNodeCount.
  ///
  /// In id, this message translates to:
  /// **'{count} node'**
  String swarmBoardNodeCount(int count);

  /// No description provided for @mcpMarketTitle.
  ///
  /// In id, this message translates to:
  /// **'MCP Marketplace'**
  String get mcpMarketTitle;

  /// No description provided for @mcpMarketSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Cari dan pasang server MCP dari registry resmi'**
  String get mcpMarketSubtitle;

  /// No description provided for @mcpMarketSearchLabel.
  ///
  /// In id, this message translates to:
  /// **'Kata kunci pencarian'**
  String get mcpMarketSearchLabel;

  /// No description provided for @mcpMarketSearchButton.
  ///
  /// In id, this message translates to:
  /// **'Cari'**
  String get mcpMarketSearchButton;

  /// No description provided for @mcpMarketEmpty.
  ///
  /// In id, this message translates to:
  /// **'Cari server MCP untuk memulai.'**
  String get mcpMarketEmpty;

  /// No description provided for @mcpMarketNoResult.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada server MCP yang cocok.'**
  String get mcpMarketNoResult;

  /// No description provided for @mcpMarketPreviewShort.
  ///
  /// In id, this message translates to:
  /// **'Preview'**
  String get mcpMarketPreviewShort;

  /// No description provided for @mcpMarketPreviewTitle.
  ///
  /// In id, this message translates to:
  /// **'Preview {name}'**
  String mcpMarketPreviewTitle(String name);

  /// No description provided for @mcpMarketAllowLabel.
  ///
  /// In id, this message translates to:
  /// **'Allowlist tool (dipisah koma, wajib)'**
  String get mcpMarketAllowLabel;

  /// No description provided for @mcpMarketRiskLabel.
  ///
  /// In id, this message translates to:
  /// **'Level risiko'**
  String get mcpMarketRiskLabel;

  /// No description provided for @mcpMarketPreviewButton.
  ///
  /// In id, this message translates to:
  /// **'Preview config'**
  String get mcpMarketPreviewButton;

  /// No description provided for @mcpMarketAllowRequired.
  ///
  /// In id, this message translates to:
  /// **'Allowlist tool wajib diisi.'**
  String get mcpMarketAllowRequired;

  /// No description provided for @mcpMarketPreviewFailed.
  ///
  /// In id, this message translates to:
  /// **'Preview gagal: {error}'**
  String mcpMarketPreviewFailed(String error);

  /// No description provided for @mcpMarketInstallTitle.
  ///
  /// In id, this message translates to:
  /// **'Pasang {id}'**
  String mcpMarketInstallTitle(String id);

  /// No description provided for @mcpMarketInstallButton.
  ///
  /// In id, this message translates to:
  /// **'Pasang'**
  String get mcpMarketInstallButton;

  /// No description provided for @mcpMarketInstalled.
  ///
  /// In id, this message translates to:
  /// **'Server {id} dipasang.'**
  String mcpMarketInstalled(String id);

  /// No description provided for @mcpMarketInstallFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal memasang {id}: {error}'**
  String mcpMarketInstallFailed(String id, String error);

  /// No description provided for @navRouteSwarm.
  ///
  /// In id, this message translates to:
  /// **'Papan Swarm'**
  String get navRouteSwarm;

  /// No description provided for @navRouteMcpMarketplace.
  ///
  /// In id, this message translates to:
  /// **'Marketplace MCP'**
  String get navRouteMcpMarketplace;

  /// No description provided for @plansSectionTitle.
  ///
  /// In id, this message translates to:
  /// **'Rencana menunggu persetujuan'**
  String get plansSectionTitle;

  /// No description provided for @plansEmpty.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada rencana yang menunggu persetujuan.'**
  String get plansEmpty;

  /// No description provided for @planApprove.
  ///
  /// In id, this message translates to:
  /// **'Setujui rencana'**
  String get planApprove;

  /// No description provided for @planReject.
  ///
  /// In id, this message translates to:
  /// **'Tolak rencana'**
  String get planReject;

  /// No description provided for @planStale.
  ///
  /// In id, this message translates to:
  /// **'Rencana {id} tidak ditemukan atau sudah diputuskan.'**
  String planStale(String id);

  /// No description provided for @planDecisionFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal mengirim keputusan rencana: {error}'**
  String planDecisionFailed(String error);

  /// No description provided for @autonomyCardTitle.
  ///
  /// In id, this message translates to:
  /// **'Status otonomi'**
  String get autonomyCardTitle;

  /// No description provided for @autonomyProfileLabel.
  ///
  /// In id, this message translates to:
  /// **'Profil'**
  String get autonomyProfileLabel;

  /// No description provided for @autonomyGodmodeLabel.
  ///
  /// In id, this message translates to:
  /// **'Godmode'**
  String get autonomyGodmodeLabel;

  /// No description provided for @autonomyPermissionModeLabel.
  ///
  /// In id, this message translates to:
  /// **'Mode izin'**
  String get autonomyPermissionModeLabel;

  /// No description provided for @autonomyReportChannelLabel.
  ///
  /// In id, this message translates to:
  /// **'Kanal laporan'**
  String get autonomyReportChannelLabel;

  /// No description provided for @autonomyActive.
  ///
  /// In id, this message translates to:
  /// **'aktif'**
  String get autonomyActive;

  /// No description provided for @autonomyOff.
  ///
  /// In id, this message translates to:
  /// **'off'**
  String get autonomyOff;

  /// No description provided for @missionReportsTitle.
  ///
  /// In id, this message translates to:
  /// **'Laporan otonom terbaru'**
  String get missionReportsTitle;

  /// No description provided for @missionReportItem.
  ///
  /// In id, this message translates to:
  /// **'Laporan otonom masuk pada {at}'**
  String missionReportItem(String at);

  /// No description provided for @onboardingFirstMessage.
  ///
  /// In id, this message translates to:
  /// **'Kirim pesan pertama'**
  String get onboardingFirstMessage;

  /// No description provided for @onboardingIntroPrompt.
  ///
  /// In id, this message translates to:
  /// **'Halo! Perkenalkan dirimu dan jelaskan singkat apa yang bisa kamu lakukan untuk saya.'**
  String get onboardingIntroPrompt;

  /// No description provided for @onboardingProviderDemo.
  ///
  /// In id, this message translates to:
  /// **'Lewati — coba tanpa API key (mode demo)'**
  String get onboardingProviderDemo;

  /// No description provided for @starterDemoNoKey.
  ///
  /// In id, this message translates to:
  /// **'Jalankan mode demo tanpa API key — tunjukkan contoh apa yang bisa kamu lakukan.'**
  String get starterDemoNoKey;

  /// No description provided for @starterWebPrompt.
  ///
  /// In id, this message translates to:
  /// **'Cari berita AI terbaru di web, lalu rangkum dalam 5 poin.'**
  String get starterWebPrompt;

  /// No description provided for @starterMemoryPrompt.
  ///
  /// In id, this message translates to:
  /// **'Apa yang kamu ingat dari percakapan kita sebelumnya?'**
  String get starterMemoryPrompt;

  /// No description provided for @starterSchedulePrompt.
  ///
  /// In id, this message translates to:
  /// **'Buatkan pengingat harian jam 09.00 untuk cek email.'**
  String get starterSchedulePrompt;

  /// No description provided for @starterCapabilitiesPrompt.
  ///
  /// In id, this message translates to:
  /// **'Apa saja yang bisa kamu lakukan? Sebutkan 5 contoh singkat.'**
  String get starterCapabilitiesPrompt;

  /// No description provided for @attachWorkspaceTitle.
  ///
  /// In id, this message translates to:
  /// **'Lampirkan file dari workspace'**
  String get attachWorkspaceTitle;

  /// No description provided for @attachWorkspaceHint.
  ///
  /// In id, this message translates to:
  /// **'Ketik awalan path untuk mencari, lalu pilih file (disisipkan sebagai @file:)'**
  String get attachWorkspaceHint;

  /// No description provided for @attachWorkspaceEmpty.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada file yang cocok'**
  String get attachWorkspaceEmpty;

  /// No description provided for @starterCardTitle.
  ///
  /// In id, this message translates to:
  /// **'Mulai di sini'**
  String get starterCardTitle;

  /// No description provided for @starterCardBody.
  ///
  /// In id, this message translates to:
  /// **'Tiga langkah cepat: mulai chat, hubungkan provider AI, atau pelajari pintasan.'**
  String get starterCardBody;

  /// No description provided for @starterCardChat.
  ///
  /// In id, this message translates to:
  /// **'Buka Chat'**
  String get starterCardChat;

  /// No description provided for @starterCardProvider.
  ///
  /// In id, this message translates to:
  /// **'Hubungkan provider AI'**
  String get starterCardProvider;

  /// No description provided for @starterCardHelp.
  ///
  /// In id, this message translates to:
  /// **'Pintasan & bantuan'**
  String get starterCardHelp;

  /// No description provided for @starterCardDismiss.
  ///
  /// In id, this message translates to:
  /// **'Jangan tampilkan lagi'**
  String get starterCardDismiss;

  /// No description provided for @openLogs.
  ///
  /// In id, this message translates to:
  /// **'Buka log'**
  String get openLogs;

  /// No description provided for @tooltipAutonomyProfile.
  ///
  /// In id, this message translates to:
  /// **'Profil otonomi: autopilot menjalankan misi otomatis; off berarti setiap aksi berisiko butuh persetujuan Anda.'**
  String get tooltipAutonomyProfile;

  /// No description provided for @tooltipAutonomyGodmode.
  ///
  /// In id, this message translates to:
  /// **'Godmode melewati persetujuan untuk semua tool — hanya untuk lingkungan terisolasi.'**
  String get tooltipAutonomyGodmode;

  /// No description provided for @tooltipAutonomyPermissionMode.
  ///
  /// In id, this message translates to:
  /// **'Mode izin efektif saat ini (auto/guided/ask/deny).'**
  String get tooltipAutonomyPermissionMode;

  /// No description provided for @tooltipAutonomyReportChannel.
  ///
  /// In id, this message translates to:
  /// **'Kanal tujuan laporan hasil misi otonom.'**
  String get tooltipAutonomyReportChannel;

  /// No description provided for @tooltipMissionReports.
  ///
  /// In id, this message translates to:
  /// **'Hasil misi otonom terbaru; isi lengkap tersedia di halaman Events dan log.'**
  String get tooltipMissionReports;

  /// No description provided for @navRouteLessons.
  ///
  /// In id, this message translates to:
  /// **'Lessons'**
  String get navRouteLessons;

  /// No description provided for @lessonsPageTitle.
  ///
  /// In id, this message translates to:
  /// **'Pelajaran refleksi'**
  String get lessonsPageTitle;

  /// No description provided for @lessonsSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Pelajaran dari loop refleksi; distilasi menjadi draft skill (docs/77).'**
  String get lessonsSubtitle;

  /// No description provided for @lessonsEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada pelajaran refleksi (butuh sesi interaksi).'**
  String get lessonsEmpty;

  /// No description provided for @lessonsError.
  ///
  /// In id, this message translates to:
  /// **'Gagal memuat pelajaran'**
  String get lessonsError;

  /// No description provided for @lessonsDistillButton.
  ///
  /// In id, this message translates to:
  /// **'Distilasi ke skill'**
  String get lessonsDistillButton;

  /// No description provided for @lessonsDistilling.
  ///
  /// In id, this message translates to:
  /// **'Mendistilasi…'**
  String get lessonsDistilling;

  /// No description provided for @lessonsItemLine.
  ///
  /// In id, this message translates to:
  /// **'{id} [{kind}] diperkuat {count}x'**
  String lessonsItemLine(String id, String kind, int count);

  /// No description provided for @lessonsDistillDone.
  ///
  /// In id, this message translates to:
  /// **'Distilasi selesai: {summary}'**
  String lessonsDistillDone(String summary);

  /// No description provided for @insightsCacheHitRateLine.
  ///
  /// In id, this message translates to:
  /// **'Cache prompt: hit-rate {rate}%'**
  String insightsCacheHitRateLine(String rate);

  /// No description provided for @insightsToolCacheLine.
  ///
  /// In id, this message translates to:
  /// **'Cache tool: {hits} hit · {misses} miss · {entries} entri'**
  String insightsToolCacheLine(int hits, int misses, int entries);

  /// No description provided for @taskAddTitle.
  ///
  /// In id, this message translates to:
  /// **'Tambah tugas'**
  String get taskAddTitle;

  /// No description provided for @taskTitle.
  ///
  /// In id, this message translates to:
  /// **'Judul'**
  String get taskTitle;

  /// No description provided for @taskAdded.
  ///
  /// In id, this message translates to:
  /// **'Tugas ditambahkan'**
  String get taskAdded;

  /// No description provided for @taskClaim.
  ///
  /// In id, this message translates to:
  /// **'Klaim'**
  String get taskClaim;

  /// No description provided for @taskClaimed.
  ///
  /// In id, this message translates to:
  /// **'Tugas diklaim'**
  String get taskClaimed;

  /// No description provided for @taskCompleteTitle.
  ///
  /// In id, this message translates to:
  /// **'Selesaikan tugas'**
  String get taskCompleteTitle;

  /// No description provided for @taskFailTitle.
  ///
  /// In id, this message translates to:
  /// **'Tandai gagal'**
  String get taskFailTitle;

  /// No description provided for @taskResultOptional.
  ///
  /// In id, this message translates to:
  /// **'Hasil (opsional)'**
  String get taskResultOptional;

  /// No description provided for @taskUpdated.
  ///
  /// In id, this message translates to:
  /// **'Tugas diperbarui'**
  String get taskUpdated;

  /// No description provided for @taskDeleteTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus tugas?'**
  String get taskDeleteTitle;

  /// No description provided for @taskDeleteTooltip.
  ///
  /// In id, this message translates to:
  /// **'Hapus tugas'**
  String get taskDeleteTooltip;

  /// No description provided for @taskDeleted.
  ///
  /// In id, this message translates to:
  /// **'Tugas dihapus'**
  String get taskDeleted;

  /// No description provided for @navRouteGovernance.
  ///
  /// In id, this message translates to:
  /// **'AI governance'**
  String get navRouteGovernance;

  /// No description provided for @governanceTitle.
  ///
  /// In id, this message translates to:
  /// **'AI governance'**
  String get governanceTitle;

  /// No description provided for @governanceSubtitleEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada snapshot governance.'**
  String get governanceSubtitleEmpty;

  /// No description provided for @governanceEmpty.
  ///
  /// In id, this message translates to:
  /// **'Snapshot governance belum dimuat.'**
  String get governanceEmpty;

  /// No description provided for @governanceSubtitle.
  ///
  /// In id, this message translates to:
  /// **'{risks} risiko · {incidents} insiden terbuka · {evaluations} evaluasi'**
  String governanceSubtitle(int risks, int incidents, int evaluations);

  /// No description provided for @governanceInitialize.
  ///
  /// In id, this message translates to:
  /// **'Inisialisasi draft'**
  String get governanceInitialize;

  /// No description provided for @governanceInitializeHint.
  ///
  /// In id, this message translates to:
  /// **'Buat artifact draft tanpa menimpa data yang sudah ada.'**
  String get governanceInitializeHint;

  /// No description provided for @governanceInitialized.
  ///
  /// In id, this message translates to:
  /// **'Governance draft telah diinisialisasi.'**
  String get governanceInitialized;

  /// No description provided for @governancePolicy.
  ///
  /// In id, this message translates to:
  /// **'Policy draft'**
  String get governancePolicy;

  /// No description provided for @governancePolicyLine.
  ///
  /// In id, this message translates to:
  /// **'Compliance: {compliance} · automated deletion: {automated}'**
  String governancePolicyLine(String compliance, String automated);

  /// No description provided for @governanceMonitoringPartial.
  ///
  /// In id, this message translates to:
  /// **'Monitoring produksi belum aktif; governance tetap draft.'**
  String get governanceMonitoringPartial;

  /// No description provided for @governanceEstop.
  ///
  /// In id, this message translates to:
  /// **'ESTOP: {status}'**
  String governanceEstop(String status);

  /// No description provided for @governanceRisks.
  ///
  /// In id, this message translates to:
  /// **'Risk register'**
  String get governanceRisks;

  /// No description provided for @governanceRiskSummary.
  ///
  /// In id, this message translates to:
  /// **'{count} risiko · {high} tinggi terbuka'**
  String governanceRiskSummary(int count, int high);

  /// No description provided for @governanceRiskLine.
  ///
  /// In id, this message translates to:
  /// **'{likelihood}/{impact} · {status} · {owner}'**
  String governanceRiskLine(
    String likelihood,
    String impact,
    String status,
    String owner,
  );

  /// No description provided for @governanceNoRisks.
  ///
  /// In id, this message translates to:
  /// **'Belum ada risiko.'**
  String get governanceNoRisks;

  /// No description provided for @governanceSystems.
  ///
  /// In id, this message translates to:
  /// **'System inventory'**
  String get governanceSystems;

  /// No description provided for @governanceSystemSummary.
  ///
  /// In id, this message translates to:
  /// **'{count} sistem'**
  String governanceSystemSummary(int count);

  /// No description provided for @governanceSystemLine.
  ///
  /// In id, this message translates to:
  /// **'{riskTier} · {status} · {models} model'**
  String governanceSystemLine(String riskTier, String status, String models);

  /// No description provided for @governanceNoSystems.
  ///
  /// In id, this message translates to:
  /// **'Belum ada sistem.'**
  String get governanceNoSystems;

  /// No description provided for @governanceIncidents.
  ///
  /// In id, this message translates to:
  /// **'Insiden'**
  String get governanceIncidents;

  /// No description provided for @governanceCreateIncident.
  ///
  /// In id, this message translates to:
  /// **'Catat insiden'**
  String get governanceCreateIncident;

  /// No description provided for @governanceResolveIncident.
  ///
  /// In id, this message translates to:
  /// **'Selesaikan insiden'**
  String get governanceResolveIncident;

  /// No description provided for @governanceNoIncidents.
  ///
  /// In id, this message translates to:
  /// **'Belum ada insiden.'**
  String get governanceNoIncidents;

  /// No description provided for @governanceType.
  ///
  /// In id, this message translates to:
  /// **'Tipe'**
  String get governanceType;

  /// No description provided for @governanceSeverity.
  ///
  /// In id, this message translates to:
  /// **'Severity'**
  String get governanceSeverity;

  /// No description provided for @governanceSummaryLabel.
  ///
  /// In id, this message translates to:
  /// **'Ringkasan'**
  String get governanceSummaryLabel;

  /// No description provided for @governanceActor.
  ///
  /// In id, this message translates to:
  /// **'Actor'**
  String get governanceActor;

  /// No description provided for @governanceEngageEstop.
  ///
  /// In id, this message translates to:
  /// **'Aktifkan ESTOP'**
  String get governanceEngageEstop;

  /// No description provided for @governanceResolution.
  ///
  /// In id, this message translates to:
  /// **'Resolusi'**
  String get governanceResolution;

  /// No description provided for @governanceRequired.
  ///
  /// In id, this message translates to:
  /// **'Field wajib diisi.'**
  String get governanceRequired;

  /// No description provided for @governanceIncidentCreated.
  ///
  /// In id, this message translates to:
  /// **'Insiden berhasil dicatat.'**
  String get governanceIncidentCreated;

  /// No description provided for @governanceIncidentResolved.
  ///
  /// In id, this message translates to:
  /// **'Insiden berhasil diselesaikan.'**
  String get governanceIncidentResolved;

  /// No description provided for @governanceEvaluations.
  ///
  /// In id, this message translates to:
  /// **'Evaluasi'**
  String get governanceEvaluations;

  /// No description provided for @governanceRecordEvaluation.
  ///
  /// In id, this message translates to:
  /// **'Catat evaluasi'**
  String get governanceRecordEvaluation;

  /// No description provided for @governanceNoEvaluations.
  ///
  /// In id, this message translates to:
  /// **'Belum ada evaluasi.'**
  String get governanceNoEvaluations;

  /// No description provided for @governanceSuite.
  ///
  /// In id, this message translates to:
  /// **'Suite'**
  String get governanceSuite;

  /// No description provided for @governanceStatus.
  ///
  /// In id, this message translates to:
  /// **'Status'**
  String get governanceStatus;

  /// No description provided for @governanceScore.
  ///
  /// In id, this message translates to:
  /// **'Skor'**
  String get governanceScore;

  /// No description provided for @governanceBaselineScore.
  ///
  /// In id, this message translates to:
  /// **'Baseline skor'**
  String get governanceBaselineScore;

  /// No description provided for @governanceNotes.
  ///
  /// In id, this message translates to:
  /// **'Catatan'**
  String get governanceNotes;

  /// No description provided for @governanceInvalidNumber.
  ///
  /// In id, this message translates to:
  /// **'Masukkan angka yang valid.'**
  String get governanceInvalidNumber;

  /// No description provided for @governanceEvaluationLine.
  ///
  /// In id, this message translates to:
  /// **'Skor {score}/{baseline}'**
  String governanceEvaluationLine(String score, String baseline);

  /// No description provided for @governanceEvaluationRecorded.
  ///
  /// In id, this message translates to:
  /// **'Evaluasi berhasil dicatat.'**
  String get governanceEvaluationRecorded;

  /// No description provided for @voiceProviderCatalogTitle.
  ///
  /// In id, this message translates to:
  /// **'Provider TTS daemon'**
  String get voiceProviderCatalogTitle;

  /// No description provided for @voiceProviderCatalogHint.
  ///
  /// In id, this message translates to:
  /// **'Provider aktif ditentukan oleh voice.tts_provider di config daemon; perubahan berlaku setelah restart.'**
  String get voiceProviderCatalogHint;

  /// No description provided for @voiceProviderUnavailable.
  ///
  /// In id, this message translates to:
  /// **'Katalog TTS daemon tidak tersedia. Aktifkan voice.* atau gunakan TTS lokal.'**
  String get voiceProviderUnavailable;

  /// No description provided for @navRouteDeviceAuth.
  ///
  /// In id, this message translates to:
  /// **'Autentikasi perangkat'**
  String get navRouteDeviceAuth;

  /// No description provided for @deviceAuthTitle.
  ///
  /// In id, this message translates to:
  /// **'Autentikasi perangkat'**
  String get deviceAuthTitle;

  /// No description provided for @deviceAuthSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Verifikasi kepemilikan key privat perangkat (proof-of-possession).'**
  String get deviceAuthSubtitle;

  /// No description provided for @deviceAuthHint.
  ///
  /// In id, this message translates to:
  /// **'GUI tidak mengekstrak key privat. Buat signature nonce di luar Flutter dengan key klien, lalu tempel signature base64 di sini.'**
  String get deviceAuthHint;

  /// No description provided for @deviceAuthDeviceId.
  ///
  /// In id, this message translates to:
  /// **'ID perangkat'**
  String get deviceAuthDeviceId;

  /// No description provided for @deviceAuthRequestChallenge.
  ///
  /// In id, this message translates to:
  /// **'Minta challenge'**
  String get deviceAuthRequestChallenge;

  /// No description provided for @deviceAuthNonce.
  ///
  /// In id, this message translates to:
  /// **'Nonce'**
  String get deviceAuthNonce;

  /// No description provided for @deviceAuthExpires.
  ///
  /// In id, this message translates to:
  /// **'Kedaluwarsa'**
  String get deviceAuthExpires;

  /// No description provided for @deviceAuthSignature.
  ///
  /// In id, this message translates to:
  /// **'Signature base64'**
  String get deviceAuthSignature;

  /// No description provided for @deviceAuthVerify.
  ///
  /// In id, this message translates to:
  /// **'Verifikasi proof'**
  String get deviceAuthVerify;

  /// No description provided for @deviceAuthSuccess.
  ///
  /// In id, this message translates to:
  /// **'Proof diterima. Token sesi hanya disimpan di memori halaman ini.'**
  String get deviceAuthSuccess;

  /// No description provided for @deviceAuthToken.
  ///
  /// In id, this message translates to:
  /// **'Token sesi (jangan dibagikan)'**
  String get deviceAuthToken;

  /// No description provided for @deviceAuthCopyToken.
  ///
  /// In id, this message translates to:
  /// **'Salin token'**
  String get deviceAuthCopyToken;

  /// No description provided for @tlsMobileconfigDialogTitle.
  ///
  /// In id, this message translates to:
  /// **'Unduh profil iOS klien?'**
  String get tlsMobileconfigDialogTitle;

  /// No description provided for @tlsMobileconfigDialogWarning.
  ///
  /// In id, this message translates to:
  /// **'Profil berisi root CA dan identitas klien (private key). Simpan file hanya di perangkat yang dipercaya.'**
  String get tlsMobileconfigDialogWarning;

  /// No description provided for @tlsMobileconfigConfirm.
  ///
  /// In id, this message translates to:
  /// **'Unduh profil'**
  String get tlsMobileconfigConfirm;

  /// No description provided for @tlsMobileconfigButton.
  ///
  /// In id, this message translates to:
  /// **'Profil iOS + sertifikat klien'**
  String get tlsMobileconfigButton;

  /// No description provided for @tlsMobileconfigPreparing.
  ///
  /// In id, this message translates to:
  /// **'Mempersiapkan...'**
  String get tlsMobileconfigPreparing;

  /// No description provided for @tlsMobileconfigDownloadStarted.
  ///
  /// In id, this message translates to:
  /// **'Unduhan profil iOS dimulai.'**
  String get tlsMobileconfigDownloadStarted;

  /// No description provided for @tlsMobileconfigSaved.
  ///
  /// In id, this message translates to:
  /// **'Profil iOS disimpan.'**
  String get tlsMobileconfigSaved;

  /// No description provided for @tlsMobileconfigError.
  ///
  /// In id, this message translates to:
  /// **'Gagal menerbitkan profil iOS. Periksa koneksi dan konfigurasi TLS.'**
  String get tlsMobileconfigError;

  /// No description provided for @smartHomeAutomationsTitle.
  ///
  /// In id, this message translates to:
  /// **'Automasi perangkat'**
  String get smartHomeAutomationsTitle;

  /// No description provided for @smartHomeAutomationsSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Aturan automasi perangkat'**
  String get smartHomeAutomationsSubtitle;

  /// No description provided for @smartHomeAutomationsEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada automasi perangkat.'**
  String get smartHomeAutomationsEmpty;

  /// No description provided for @smartHomeAutomationCreate.
  ///
  /// In id, this message translates to:
  /// **'Tambah automasi'**
  String get smartHomeAutomationCreate;

  /// No description provided for @smartHomeAutomationEdit.
  ///
  /// In id, this message translates to:
  /// **'Ubah automasi'**
  String get smartHomeAutomationEdit;

  /// No description provided for @smartHomeAutomationName.
  ///
  /// In id, this message translates to:
  /// **'Nama aturan'**
  String get smartHomeAutomationName;

  /// No description provided for @smartHomeAutomationTrigger.
  ///
  /// In id, this message translates to:
  /// **'Trigger'**
  String get smartHomeAutomationTrigger;

  /// No description provided for @smartHomeAutomationAction.
  ///
  /// In id, this message translates to:
  /// **'Aksi'**
  String get smartHomeAutomationAction;

  /// No description provided for @smartHomeAutomationDevice.
  ///
  /// In id, this message translates to:
  /// **'Perangkat'**
  String get smartHomeAutomationDevice;

  /// No description provided for @smartHomeAutomationCondition.
  ///
  /// In id, this message translates to:
  /// **'Kondisi (JSON)'**
  String get smartHomeAutomationCondition;

  /// No description provided for @smartHomeAutomationConfig.
  ///
  /// In id, this message translates to:
  /// **'Konfigurasi aksi (JSON)'**
  String get smartHomeAutomationConfig;

  /// No description provided for @smartHomeAutomationCron.
  ///
  /// In id, this message translates to:
  /// **'Cron untuk trigger jadwal'**
  String get smartHomeAutomationCron;

  /// No description provided for @smartHomeAutomationTimezone.
  ///
  /// In id, this message translates to:
  /// **'Timezone'**
  String get smartHomeAutomationTimezone;

  /// No description provided for @smartHomeAutomationEnabled.
  ///
  /// In id, this message translates to:
  /// **'Aktif'**
  String get smartHomeAutomationEnabled;

  /// No description provided for @smartHomeAutomationRun.
  ///
  /// In id, this message translates to:
  /// **'Jalankan'**
  String get smartHomeAutomationRun;

  /// No description provided for @smartHomeAutomationCreated.
  ///
  /// In id, this message translates to:
  /// **'Automasi dibuat.'**
  String get smartHomeAutomationCreated;

  /// No description provided for @smartHomeAutomationUpdated.
  ///
  /// In id, this message translates to:
  /// **'Automasi diperbarui.'**
  String get smartHomeAutomationUpdated;

  /// No description provided for @smartHomeAutomationDeleted.
  ///
  /// In id, this message translates to:
  /// **'Automasi dihapus.'**
  String get smartHomeAutomationDeleted;

  /// No description provided for @smartHomeAutomationRunStarted.
  ///
  /// In id, this message translates to:
  /// **'Automasi dijalankan.'**
  String get smartHomeAutomationRunStarted;

  /// No description provided for @smartHomeAutomationInvalidJson.
  ///
  /// In id, this message translates to:
  /// **'JSON tidak valid.'**
  String get smartHomeAutomationInvalidJson;

  /// No description provided for @smartHomeAutomationTriggerDevice.
  ///
  /// In id, this message translates to:
  /// **'Perubahan perangkat'**
  String get smartHomeAutomationTriggerDevice;

  /// No description provided for @smartHomeAutomationTriggerSchedule.
  ///
  /// In id, this message translates to:
  /// **'Jadwal cron'**
  String get smartHomeAutomationTriggerSchedule;

  /// No description provided for @smartHomeAutomationActionNotify.
  ///
  /// In id, this message translates to:
  /// **'Kirim pesan'**
  String get smartHomeAutomationActionNotify;

  /// No description provided for @smartHomeAutomationActionAi.
  ///
  /// In id, this message translates to:
  /// **'Jalankan AI'**
  String get smartHomeAutomationActionAi;

  /// No description provided for @smartHomeAutomationActionDevice.
  ///
  /// In id, this message translates to:
  /// **'Kontrol perangkat'**
  String get smartHomeAutomationActionDevice;

  /// No description provided for @smartHomeAutomationRunsTitle.
  ///
  /// In id, this message translates to:
  /// **'Riwayat run'**
  String get smartHomeAutomationRunsTitle;

  /// No description provided for @smartHomeAutomationNoRuns.
  ///
  /// In id, this message translates to:
  /// **'Belum ada run.'**
  String get smartHomeAutomationNoRuns;

  /// No description provided for @smartHomeDeviceDetails.
  ///
  /// In id, this message translates to:
  /// **'Detail perangkat'**
  String get smartHomeDeviceDetails;

  /// No description provided for @smartHomeDeviceSettings.
  ///
  /// In id, this message translates to:
  /// **'Pengaturan perintah'**
  String get smartHomeDeviceSettings;

  /// No description provided for @smartHomeDeviceTurnOn.
  ///
  /// In id, this message translates to:
  /// **'Nyalakan'**
  String get smartHomeDeviceTurnOn;

  /// No description provided for @smartHomeDeviceTurnOff.
  ///
  /// In id, this message translates to:
  /// **'Matikan'**
  String get smartHomeDeviceTurnOff;

  /// No description provided for @smartHomeDeviceNoQuickControl.
  ///
  /// In id, this message translates to:
  /// **'Gunakan pengaturan perintah untuk perangkat ini.'**
  String get smartHomeDeviceNoQuickControl;

  /// No description provided for @smartHomeDeviceState.
  ///
  /// In id, this message translates to:
  /// **'State'**
  String get smartHomeDeviceState;

  /// No description provided for @smartHomeRealtime.
  ///
  /// In id, this message translates to:
  /// **'Real-time'**
  String get smartHomeRealtime;

  /// No description provided for @smartHomeRealtimeConnected.
  ///
  /// In id, this message translates to:
  /// **'Terhubung'**
  String get smartHomeRealtimeConnected;

  /// No description provided for @smartHomeRealtimeReconnecting.
  ///
  /// In id, this message translates to:
  /// **'Menyambung ulang'**
  String get smartHomeRealtimeReconnecting;

  /// No description provided for @smartHomeAutomationFormHint.
  ///
  /// In id, this message translates to:
  /// **'Condition dan command dapat diedit sebagai JSON. Placeholder device_id, state, dan event didukung di pesan/prompt.'**
  String get smartHomeAutomationFormHint;

  /// No description provided for @smartHomeAutomationProvider.
  ///
  /// In id, this message translates to:
  /// **'Provider'**
  String get smartHomeAutomationProvider;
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
