// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Indonesian (`id`).
class AppLocalizationsId extends AppLocalizations {
  AppLocalizationsId([String locale = 'id']) : super(locale);

  @override
  String get daemonUnreachable => 'Daemon tidak terjangkau';

  @override
  String get daemonUnreachableHint =>
      'Periksa daemon agentd atau pengaturan koneksi, lalu coba lagi.';

  @override
  String get checkConnection => 'Periksa koneksi';

  @override
  String get startConversation => 'Mulai percakapan dengan Tiko';

  @override
  String artifactAskAgentPrompt(String path) {
    return 'Tinjau artifact \"$path\": analisis isinya, temukan masalah, lalu sampaikan ringkasan dan rekomendasi perbaikan.';
  }

  @override
  String get riskyToolApproval => 'Tool berisiko akan meminta approval Anda';

  @override
  String get tryStartHere => 'Coba mulai dari sini';

  @override
  String get starterSummarizeWorkspace => 'Ringkas workspace saya';

  @override
  String get starterUnderstandProject => 'Bantu saya memahami project ini';

  @override
  String get starterAgentStatus => 'Tampilkan status agent';

  @override
  String get starterSecurityAudit => 'Audit keamanan config saya';

  @override
  String get starterRecentChanges => 'Rangkum perubahan terakhir di repo';

  @override
  String get starterDailyTasks => 'Buat tugas harian untuk proyek saya';

  @override
  String get newChatTooltip => 'Chat baru';

  @override
  String get exportConversationTooltip => 'Ekspor percakapan';

  @override
  String get openFilesPanel => 'Buka panel file workspace';

  @override
  String get closeFilesPanel => 'Tutup panel file workspace';

  @override
  String get openInspector => 'Buka inspector';

  @override
  String get closeInspector => 'Tutup inspector';

  @override
  String get modelPickerTooltip => 'Pilih model AI untuk sesi ini';

  @override
  String get jumpToLastMessage => 'Ke pesan terakhir';

  @override
  String get attachTooltip => 'Lampirkan file (maks 4, 2 MiB; teks dan gambar)';

  @override
  String get dictationStop => 'Hentikan dikte';

  @override
  String get dictationStart => 'Dikte suara';

  @override
  String get listeningHint => 'Mendengarkan… (bicara sekarang)';

  @override
  String get messageHint => 'Pesan ke Tiko…';

  @override
  String get sendMessage => 'Kirim pesan';

  @override
  String get sendingRequest => 'Mengirim permintaan…';

  @override
  String get processingRequest => 'Memproses permintaan…';

  @override
  String get writingAnswer => 'Menulis jawaban…';

  @override
  String runningToolsParallel(int count) {
    return 'Menjalankan $count tool secara paralel…';
  }

  @override
  String runningTool(String tool) {
    return 'Menjalankan $tool…';
  }

  @override
  String get waitingApproval => 'Menunggu persetujuan…';

  @override
  String get stopping => 'Menghentikan…';

  @override
  String get waitingAgentStop => 'Menunggu agent berhenti';

  @override
  String get stopAgent => 'Hentikan proses agent';

  @override
  String agentStatus(String label) {
    return 'Status agent: $label';
  }

  @override
  String approvalWaiting(String prompt) {
    return 'Menunggu persetujuan: $prompt';
  }

  @override
  String confirmPrompt(String prompt) {
    return 'Konfirmasi: $prompt';
  }

  @override
  String get allow => 'Izinkan';

  @override
  String get deny => 'Tolak';

  @override
  String approvalRiskLabel(String risk) {
    return 'Risiko: $risk';
  }

  @override
  String get approvalToolUnknown => 'tool tidak diketahui';

  @override
  String get undoTurnTooltip => 'Batalkan perubahan file turn ini (/undo)';

  @override
  String get stoppedByUser => 'Dihentikan pengguna';

  @override
  String get listen => 'Dengarkan';

  @override
  String get stopAudio => 'Hentikan audio';

  @override
  String get editResend => 'Edit & kirim ulang';

  @override
  String get retry => 'Coba lagi';

  @override
  String get regenerateAnswer => 'Regenerate jawaban';

  @override
  String get copyMessage => 'Salin pesan';

  @override
  String get feedbackGood => 'Feedback: bagus';

  @override
  String get feedbackBad => 'Feedback: kurang';

  @override
  String get feedbackSentGood => 'Feedback terkirim: bagus';

  @override
  String get feedbackSentBad => 'Feedback terkirim: kurang';

  @override
  String get variantPrev => 'Jawaban sebelumnya';

  @override
  String get variantNext => 'Jawaban berikutnya';

  @override
  String tokenCount(int count) {
    return '$count token';
  }

  @override
  String get exportTitleMd => 'Ekspor percakapan (md)';

  @override
  String get copyToClipboard => 'Salin ke clipboard';

  @override
  String get close => 'Tutup';

  @override
  String exportFailed(String error) {
    return 'Gagal mengekspor: $error';
  }

  @override
  String get copiedMessage => 'Pesan tersalin';

  @override
  String get editPromptTitle => 'Edit prompt';

  @override
  String get rewritePromptHint => 'Tulis ulang prompt…';

  @override
  String get cancel => 'Batal';

  @override
  String get resend => 'Kirim ulang';

  @override
  String get language => 'Bahasa';

  @override
  String insertFormat(String format) {
    return 'Sisipkan $format';
  }

  @override
  String get settingsScopeDevice =>
      'Perangkat — tersimpan lokal di perangkat ini (shared_preferences)';

  @override
  String get sectionAppearance => 'Tampilan';

  @override
  String get themeModeLabel => 'Mode tema';

  @override
  String get textSizeLabel => 'Ukuran teks';

  @override
  String get textScaleSmall => 'Kecil';

  @override
  String get textScaleNormal => 'Normal';

  @override
  String get textScaleLarge => 'Besar';

  @override
  String get textScaleXl => 'Sangat besar';

  @override
  String get themeSystem => 'Sistem';

  @override
  String get themeDark => 'Gelap';

  @override
  String get themeLight => 'Terang';

  @override
  String get accentColor => 'Warna aksen';

  @override
  String get settingsScopeCredentials =>
      'Kredensial — hanya di memori sesi, tidak pernah dipersist';

  @override
  String get sectionConnection => 'Koneksi';

  @override
  String get profileLabel => 'Profil';

  @override
  String get profileDefault => 'Bawaan';

  @override
  String get profileRestartHint => 'Berlaku setelah aplikasi dimulai ulang.';

  @override
  String get rememberTokenLabel => 'Ingat token (terenkripsi)';

  @override
  String get rememberTokenHint =>
      'Perlu TIKO_SECRET_PASSPHRASE; disimpan terenkripsi di home profil.';

  @override
  String get rememberTokenSaveFailed =>
      'token tidak disimpan — setel TIKO_SECRET_PASSPHRASE';

  @override
  String get invalidUrl => 'Masukkan URL HTTP(S) yang valid.';

  @override
  String get bearerTokenOptional => 'Bearer token (opsional)';

  @override
  String get bearerTokenHelper =>
      'Tidak diperlukan saat UI ini dilayani langsung oleh daemon (sama-origin) — koneksi memakai sesi cookie otomatis. Hanya di memori sesi; tidak disimpan ke penyimpanan perangkat.';

  @override
  String get hide => 'Sembunyikan';

  @override
  String get show => 'Tampilkan';

  @override
  String get connecting => 'Menghubungkan ke daemon…';

  @override
  String get configUpdated =>
      'Konfigurasi diperbarui. Status sedang diperiksa…';

  @override
  String connectFailed(String error) {
    return 'Gagal menghubungkan: $error';
  }

  @override
  String get saveAndConnect => 'Simpan & hubungkan';

  @override
  String get settingsScopeDeviceShort => 'Perangkat — tersimpan lokal';

  @override
  String get sectionBehavior => 'Perilaku';

  @override
  String get ollamaHost => 'Host Ollama';

  @override
  String get vaultPath => 'Path vault';

  @override
  String get notSet => '(belum diatur)';

  @override
  String get autoLockLabel => 'Auto-lock (menit, 0 = mati)';

  @override
  String get powerSaverTitle => 'Mode hemat daya (AI-U04)';

  @override
  String get powerSaverSubtitle =>
      'AI (embedding/LLM) hanya berjalan saat perangkat dicolokkan.';

  @override
  String get multiPaneTitle => 'Multi-pane workspace (GUI-P2-03)';

  @override
  String get multiPaneSubtitle =>
      'Layar lebar: pane sesi + chat + inspector berdampingan.';

  @override
  String get advancedModeTitle => 'Mode Advanced (GUI-P2-01)';

  @override
  String get advancedModeSubtitle =>
      'Simple: Chat, Workspace, Activity, Approvals, Chat history, Tasks, Memory, dan Settings. Advanced: semua modul.';

  @override
  String get voiceReplyTitle => 'Balasan suara (Voice UI)';

  @override
  String get voiceReplySubtitle =>
      'Bacakan balasan Tiko dengan TTS perangkat; dikte tersedia via tombol mic.';

  @override
  String get daemonScopeCaption =>
      'Daemon — status runtime, read-only (config immutable: ubah config + restart)';

  @override
  String get sectionDaemon => 'Daemon';

  @override
  String get daemonScopeCaptionShort => 'Daemon — status runtime, read-only';

  @override
  String get daemonStatusSection => 'Daemon — status runtime';

  @override
  String get daemonConfigTitle => 'Konfigurasi daemon';

  @override
  String get daemonConfigSubtitle =>
      'Config immutable saat daemon hidup — ubah file config lalu restart; override provider per sesi ada di halaman Providers.';

  @override
  String get hooksScopeCaption =>
      'Event hooks webhook/script — read/write via API';

  @override
  String get manageHooks => 'Kelola hooks';

  @override
  String get manageHooksSubtitle =>
      'Lihat hook aktif, webhook/script, statistik sukses/gagal, dan test fire.';

  @override
  String get footerNote =>
      'GUI-P1-08: tiga scope terpisah — preferensi perangkat (tersimpan lokal), kredensial (memori sesi saja), dan status daemon (read-only dari API). Bearer token tidak pernah ditulis ke shared_preferences atau localStorage.';

  @override
  String accentSelected(String hex) {
    return 'Warna aksen #$hex dipilih';
  }

  @override
  String accentPick(String hex) {
    return 'Pilih warna aksen #$hex';
  }

  @override
  String get save => 'Simpan';

  @override
  String get navRouteAgentConfig => 'Algoritma agent';

  @override
  String get sectionAgentConfig => 'Algoritma';

  @override
  String get manageAgentConfig => 'Kelola algoritma agent';

  @override
  String get manageAgentConfigSubtitle =>
      'Flag algoritma (S1–S12), deep solve, twin, dan section lain via API — tanpa edit YAML manual. Berlaku setelah restart daemon.';

  @override
  String get agentConfigTitle => 'Algoritma agent';

  @override
  String get agentConfigSubtitle =>
      'Snapshot config whitelist bebas-secret + patch tervalidasi — berlaku setelah restart daemon.';

  @override
  String get agentConfigRefreshTooltip => 'Muat ulang snapshot config';

  @override
  String get agentConfigEmpty =>
      'Daemon tidak mengekspos key config algoritma (server lama atau tanpa config file).';

  @override
  String agentConfigDirtyCount(int count) {
    return '$count perubahan belum disimpan';
  }

  @override
  String agentConfigSaved(int revision) {
    return 'Tersimpan (revisi $revision) — berlaku setelah restart daemon.';
  }

  @override
  String agentConfigSavedLive(int revision) {
    return 'Tersimpan (revisi $revision) — langsung aktif tanpa restart.';
  }

  @override
  String agentConfigSaveError(String error) {
    return 'Gagal menyimpan: $error';
  }

  @override
  String get daemonVersion => 'Versi';

  @override
  String get daemonDefaultProvider => 'Provider default';

  @override
  String get daemonMemoryBackend => 'Backend memori';

  @override
  String get daemonTwinStatus => 'Twin adversarial';

  @override
  String get daemonDeliberation => 'Deliberasi';

  @override
  String get safeMode => 'Safe mode';

  @override
  String get sandbox => 'Sandbox';

  @override
  String get resourceProfile => 'Profil resource';

  @override
  String get sectionHooks => 'Hooks';

  @override
  String get back => 'Kembali';

  @override
  String get statusOnline => 'Online';

  @override
  String get statusOffline => 'Offline';

  @override
  String get connectionStatus => 'Status koneksi';

  @override
  String selectedCount(int count) {
    return '$count dipilih';
  }

  @override
  String get historyTitle => 'History';

  @override
  String visibleConversations(int count) {
    return '$count percakapan terlihat';
  }

  @override
  String savedConversations(int count) {
    return '$count percakapan tersimpan';
  }

  @override
  String get deselectTooltip => 'Batal pilih';

  @override
  String get selectConversationsTooltip => 'Pilih percakapan';

  @override
  String get deleteSelectedTooltip => 'Hapus yang dipilih';

  @override
  String get newChatButton => 'Chat baru';

  @override
  String get refreshHistoryTooltip => 'Muat ulang history';

  @override
  String get searchHistoryHint => 'Cari percakapan…';

  @override
  String get clearSearchTooltip => 'Hapus pencarian';

  @override
  String searchResults(int count, String query) {
    return '$count hasil untuk “$query”';
  }

  @override
  String get searchMessagesHint => 'Cari isi pesan lintas sesi (Enter)';

  @override
  String searchMessagesFailed(String error) {
    return 'Pencarian isi pesan gagal: $error';
  }

  @override
  String get searchMessagesNone => 'Tidak ada isi pesan yang cocok.';

  @override
  String searchMessagesSection(int count) {
    return 'Isi pesan ($count)';
  }

  @override
  String get pinnedGroup => 'Disematkan';

  @override
  String get allFilter => 'Semua';

  @override
  String get archivedFilter => 'Arsip';

  @override
  String get allChannelsFilter => 'Semua channel';

  @override
  String get allProviderModelFilter => 'Semua provider/model';

  @override
  String get resetFilters => 'Reset filter';

  @override
  String deleteSelectedTitle(int count) {
    return 'Hapus $count percakapan?';
  }

  @override
  String get deleteSelectedBody =>
      'Percakapan yang dipilih akan dihapus permanen dari history.';

  @override
  String get delete => 'Hapus';

  @override
  String get renameConversationTitle => 'Beri nama percakapan';

  @override
  String get renameHint => 'Contoh: Riset produk';

  @override
  String get deleteConversationTitle => 'Hapus percakapan?';

  @override
  String deleteConversationBody(String title) {
    return '\"$title\" akan dihapus dari history.';
  }

  @override
  String get untitledConversation => 'Percakapan tanpa judul';

  @override
  String get localChannel => 'lokal';

  @override
  String get activeStatus => 'Aktif';

  @override
  String get failedStatus => 'gagal';

  @override
  String turnCount(int count) {
    return '$count turn';
  }

  @override
  String activeSessionSemantic(String title) {
    return '$title, sesi aktif';
  }

  @override
  String get conversationOptions => 'Opsi percakapan';

  @override
  String get renameAction => 'Beri nama';

  @override
  String get unpinAction => 'Lepas sematan';

  @override
  String get pinAction => 'Sematkan (pin)';

  @override
  String get unarchiveAction => 'Keluarkan dari arsip';

  @override
  String get archiveAction => 'Arsipkan';

  @override
  String get duplicateForkAction => 'Duplikat fork';

  @override
  String get exportMdAction => 'Ekspor Markdown';

  @override
  String get exportJsonAction => 'Ekspor JSON';

  @override
  String get exportTxtAction => 'Ekspor teks';

  @override
  String get emptyHistory => 'Belum ada percakapan';

  @override
  String get noResults => 'Tidak ditemukan';

  @override
  String get emptyHistoryDetail => 'Mulai chat baru untuk melihatnya di sini.';

  @override
  String get noResultsDetail => 'Coba kata kunci lain.';

  @override
  String get unknownTime => 'Waktu tidak diketahui';

  @override
  String get justNow => 'Baru saja';

  @override
  String minutesAgo(int count) {
    return '$count m lalu';
  }

  @override
  String hoursAgo(int count) {
    return '$count j lalu';
  }

  @override
  String daysAgo(int count) {
    return '$count hari lalu';
  }

  @override
  String get noDateGroup => 'Tanpa tanggal';

  @override
  String get todayGroup => 'Hari ini';

  @override
  String get yesterdayGroup => 'Kemarin';

  @override
  String get thisWeekGroup => 'Minggu ini';

  @override
  String get olderGroup => 'Lebih lama';

  @override
  String get loadingLabel => 'Memuat…';

  @override
  String get retryLabel => 'Coba lagi';

  @override
  String get errorPrefix => 'Error';

  @override
  String get reloadSessionsTooltip => 'Muat ulang sesi';

  @override
  String get noSessionsYet => 'Belum ada sesi.';

  @override
  String get reloadRunsTooltip => 'Muat ulang runs';

  @override
  String get runsTab => 'Runs';

  @override
  String get filesTab => 'Files';

  @override
  String get inspectorTitle => 'Inspector';

  @override
  String get noSnapshotYet => 'Belum ada snapshot — tekan muat ulang.';

  @override
  String get noRunsRecorded =>
      'Belum ada run terekam. Jalankan prompt pertama dari halaman Chat — riwayat run tampil di sini.';

  @override
  String get noArtifactsLoaded => 'Belum ada file artifacts yang dimuat.';

  @override
  String get listTruncatedHint => 'Daftar terpotong — buka halaman Artifacts.';

  @override
  String get badgeRunning => 'RUNNING';

  @override
  String get badgeError => 'ERROR';

  @override
  String get badgeFailed => 'GAGAL';

  @override
  String get badgeDone => 'SELESAI';

  @override
  String get noInput => '(tanpa input)';

  @override
  String stepsCount(int count) {
    return '$count langkah';
  }

  @override
  String actionSent(String action, String preview) {
    return 'Aksi \"$action\" terkirim$preview';
  }

  @override
  String surfaceActionFailed(String error) {
    return 'Gagal mengirim aksi surface: $error';
  }

  @override
  String fileDownloaded(String name) {
    return 'File terunduh: $name';
  }

  @override
  String downloadFileFailed(String error) {
    return 'Gagal mengunduh file: $error';
  }

  @override
  String get artifactPublishedTitle => 'Artifact dipublikasikan';

  @override
  String get artifactPublishedBody =>
      'Salinan read-only tersimpan di workspace daemon:';

  @override
  String get copyShareMessage => 'Salin pesan share';

  @override
  String publishFailed(String error) {
    return 'Gagal mempublikasikan: $error';
  }

  @override
  String get artifactPublishAsset => 'Publikasikan sebagai aset publik';

  @override
  String artifactAssetPublished(String url) {
    return 'Aset publik tersedia: $url';
  }

  @override
  String artifactAssetMimeUnsupported(String name) {
    return 'Tipe file tidak didukung untuk aset publik: $name';
  }

  @override
  String artifactAssetPublishConfirm(String name) {
    return 'File akan diunggah sebagai aset publik dan URL-nya dapat diakses tanpa autentikasi: $name';
  }

  @override
  String get layerEntryDeleteFailed =>
      'Entri lapisan tidak ditemukan atau gagal dihapus.';

  @override
  String modelAvailableTitle(String provider) {
    return 'Model tersedia — $provider';
  }

  @override
  String providerNotFound(String provider) {
    return 'Provider \"$provider\" tidak ditemukan.';
  }

  @override
  String providerSwitchFailed(String error) {
    return 'Gagal mengganti provider: $error';
  }

  @override
  String openPageHint(String page) {
    return 'Buka halaman $page';
  }

  @override
  String get reloadAdminData => 'Muat ulang data admin';

  @override
  String get reloadAdminHint => 'Semua GET dashboard dipanggil ulang';

  @override
  String approvalStale(String id) {
    return 'Approval $id tidak lagi pending atau sudah kedaluwarsa.';
  }

  @override
  String approvalDecisionFailed(String error) {
    return 'Gagal mengirim keputusan approval: $error';
  }

  @override
  String get sessionRenameNotFound => 'Sesi tidak ditemukan atau gagal diubah.';

  @override
  String sessionRenameFailed(String error) {
    return 'Gagal mengubah nama sesi: $error';
  }

  @override
  String get sessionDeleteNotFound =>
      'Sesi tidak ditemukan atau gagal dihapus.';

  @override
  String sessionDeleteFailed(String error) {
    return 'Gagal menghapus sesi: $error';
  }

  @override
  String sessionPinFailed(String error) {
    return 'Gagal mengubah sematan sesi: $error';
  }

  @override
  String sessionArchiveFailed(String error) {
    return 'Gagal mengubah arsip sesi: $error';
  }

  @override
  String sessionDuplicateFailed(String error) {
    return 'Gagal menduplikat sesi: $error';
  }

  @override
  String exportConversationTitle(String format) {
    return 'Ekspor percakapan ($format)';
  }

  @override
  String get emptyContent => '(kosong)';

  @override
  String sessionExportFailed(String error) {
    return 'Gagal mengekspor sesi: $error';
  }

  @override
  String bulkDeletePartial(int deleted, int total) {
    return 'Sebagian sesi gagal dihapus ($deleted/$total).';
  }

  @override
  String bulkDeleteFailed(String error) {
    return 'Gagal menghapus sesi terpilih: $error';
  }

  @override
  String get memoryDeleteNotFound =>
      'Memori tidak ditemukan atau gagal dihapus.';

  @override
  String memoryDeleteFailed(String error) {
    return 'Gagal menghapus memori: $error';
  }

  @override
  String ttsUnavailable(String error) {
    return 'TTS tidak tersedia: $error';
  }

  @override
  String voiceUnavailable(String error) {
    return 'Suara tidak tersedia: $error';
  }

  @override
  String sendMessageFailed(String error) {
    return 'Gagal mengirim pesan: $error';
  }

  @override
  String get pickModelTooltip => 'Pilih model AI untuk sesi ini';

  @override
  String contextRefTooltip(String kind, String target) {
    return 'Context reference $kind: $target';
  }

  @override
  String get reloadTooltip => 'Muat ulang';

  @override
  String get noHealthData => 'belum ada data kesehatan';

  @override
  String get healthy => 'sehat';

  @override
  String get circuitOpen => 'circuit open';

  @override
  String failuresCount(int count) {
    return '$count gagal';
  }

  @override
  String get mcpActive => 'aktif';

  @override
  String get mcpInactive => 'nonaktif';

  @override
  String get noMcpServers => 'Tidak ada server MCP dikonfigurasi.';

  @override
  String get noPendingApprovals => 'Tidak ada pending';

  @override
  String pendingDecisionCount(int count) {
    return '$count menunggu keputusan';
  }

  @override
  String get recentEvents => 'Events terbaru';

  @override
  String get noApprovalRequests => 'Tidak ada permintaan izin.';

  @override
  String get historySection => 'Riwayat';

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
      'Daemon tidak di-bootstrap otomatis; gunakan koneksi manual di atas.';

  @override
  String get daemonReused => 'daemon berjalan (reuse)';

  @override
  String daemonReusedDetail(String url, String home) {
    return 'Terhubung ke daemon yang sudah sehat di $url. Home: $home';
  }

  @override
  String get daemonSpawned => 'daemon di-spawn otomatis';

  @override
  String daemonSpawnedDetail(String pid, String home, String log) {
    return 'Agentd diluncurkan dari binary bundled (pid $pid). Home: $home. Log: $log';
  }

  @override
  String daemonLabel(String mode) {
    return 'Daemon: $mode';
  }

  @override
  String get approvalsNeedReview => 'Approval perlu diperiksa';

  @override
  String approvalsWaitingCount(int count) {
    return '$count approval menunggu';
  }

  @override
  String get approvalsStaleCount =>
      'Gagal diperbarui · menampilkan jumlah terakhir yang diketahui';

  @override
  String get approvalsStatusUnavailable => 'Status approval belum tersedia';

  @override
  String get approvalsSubtitle => 'Tinjau tindakan yang meminta izin';

  @override
  String get searchMenuHint => 'Cari menu';

  @override
  String get cannotRefreshCount =>
      'Tidak dapat diperbarui; jumlah terakhir ditampilkan';

  @override
  String get statusUnavailable => 'Status belum tersedia';

  @override
  String get loadingApprovalStatus => 'Memuat status approval…';

  @override
  String get noActionsWaiting => 'Tidak ada tindakan menunggu';

  @override
  String actionsWaitingCount(int count) {
    return '$count tindakan menunggu';
  }

  @override
  String get menuNotFound => 'Menu tidak ditemukan.';

  @override
  String turnSummaryTitle(int count, String seconds) {
    return '$count langkah agent selesai (total ${seconds}s)';
  }

  @override
  String get fileChanged => 'berubah';

  @override
  String get openFileInPanel => 'Lihat isi file di panel';

  @override
  String get viewDiffBackup => 'Lihat diff vs .bak';

  @override
  String pendingCountSubtitle(int count) {
    return '$count pending';
  }

  @override
  String hooksTestSuccess(int index, int count) {
    return 'Test hook #$index berhasil ($count target)';
  }

  @override
  String hooksTestFailed(int index, String errors) {
    return 'Test hook #$index gagal: $errors';
  }

  @override
  String hooksTestError(int index, String error) {
    return 'Gagal test hook #$index: $error';
  }

  @override
  String get deleteHookTitle => 'Hapus hook?';

  @override
  String deleteHookBody(int index) {
    return 'Hook #$index akan dihapus dari config dan runtime.';
  }

  @override
  String hookDeleted(int index) {
    return 'Hook #$index dihapus';
  }

  @override
  String hookDeleteFailed(int index, String error) {
    return 'Gagal hapus hook #$index: $error';
  }

  @override
  String hookAdded(String event) {
    return 'Hook $event ditambahkan';
  }

  @override
  String hookUpdated(int index) {
    return 'Hook #$index diperbarui';
  }

  @override
  String hookSaveFailed(String error) {
    return 'Gagal menyimpan hook: $error';
  }

  @override
  String get hooksTitle => 'Hooks';

  @override
  String get hooksSubtitleEmpty => 'Event hooks webhook/script';

  @override
  String hooksSubtitle(int rules, int fires, int failures) {
    return '$rules hook aktif · $fires fire · $failures gagal';
  }

  @override
  String get addHookTooltip => 'Tambah hook';

  @override
  String get noHooksData => 'Belum ada data hooks.';

  @override
  String get noHooksInstalled => 'Belum ada hook terpasang.';

  @override
  String get hooksEmptyHint =>
      'Tambahkan webhook atau script untuk event seperti `model.switched`, atau `*`.';

  @override
  String get editHookTooltip => 'Ubah hook';

  @override
  String get statFires => 'fire';

  @override
  String lastFireAt(String at) {
    return 'terakhir: $at';
  }

  @override
  String get neverFired => 'belum pernah fire';

  @override
  String get addHookTitle => 'Tambah hook';

  @override
  String editHookTitle(String event) {
    return 'Ubah hook $event';
  }

  @override
  String get hookEventLabel => 'Event';

  @override
  String get hookEventHint => 'model.switched atau *';

  @override
  String get webhookSegment => 'Webhook';

  @override
  String get scriptSegment => 'Script';

  @override
  String get webhookUrlLabel => 'URL webhook';

  @override
  String get scriptPathLabel => 'Path script';

  @override
  String get webhookHelper => 'Hanya http/https';

  @override
  String get scriptHelper => 'Path relatif workspace, tanpa ../ atau ~';

  @override
  String get timeoutLabel => 'Timeout (detik)';

  @override
  String get envLabel => 'Env (opsional)';

  @override
  String get hookEventRequired => 'Event dan target wajib diisi';

  @override
  String get hookTimeoutInvalid => 'Timeout 1-120 detik';

  @override
  String get hookEnvInvalid => 'Env harus format KEY=VALUE per baris';

  @override
  String get botsTitle => 'Bots';

  @override
  String botsSubtitle(int count) {
    return '$count bot · CRUD & binding sesi';
  }

  @override
  String get createBotTooltip => 'Buat bot baru';

  @override
  String get filterBotsHint => 'Saring id, nama, atau model…';

  @override
  String get noBotsYet => 'Belum ada bot. Buat bot pertama lewat tombol +';

  @override
  String get noBotsMatch => 'Tidak ada bot yang cocok.';

  @override
  String botCreated(String id) {
    return 'Bot $id dibuat.';
  }

  @override
  String botCreateFailed(String error) {
    return 'Gagal membuat bot: $error';
  }

  @override
  String botUpdated(String id) {
    return 'Bot $id diperbarui.';
  }

  @override
  String botUpdateFailed(String id, String error) {
    return 'Gagal memperbarui $id: $error';
  }

  @override
  String deleteBotTitle(String id) {
    return 'Hapus bot $id?';
  }

  @override
  String deleteBotBody(String id) {
    return 'Profil dihapus dan semua sesi yang ter-bind ke $id akan dilepas. Tindakan ini tidak bisa dibatalkan.';
  }

  @override
  String botDeleted(String id) {
    return 'Bot $id dihapus.';
  }

  @override
  String botNotFound(String id) {
    return 'Bot $id tidak ditemukan.';
  }

  @override
  String botDeleteFailed(String id, String error) {
    return 'Gagal menghapus $id: $error';
  }

  @override
  String bindingsSheetTitle(String name) {
    return 'Binding sesi — $name';
  }

  @override
  String get boundToThis => 'ter-bind ke bot ini';

  @override
  String boundToBot(String bot) {
    return 'ter-bind ke $bot';
  }

  @override
  String get notBound => 'belum ter-bind';

  @override
  String get unbindButton => 'Unbind';

  @override
  String get bindButton => 'Bind';

  @override
  String get noBindableSessions => 'Belum ada sesi yang bisa di-bind.';

  @override
  String boundReport(String session, String bot) {
    return '$session ter-bind ke $bot.';
  }

  @override
  String unboundReport(String session, String bot) {
    return '$session dilepas dari $bot.';
  }

  @override
  String bindFailed(String session, String bot) {
    return 'Gagal bind $session ke $bot.';
  }

  @override
  String unbindFailed(String session, String bot) {
    return 'Gagal unbind $session dari $bot.';
  }

  @override
  String allowlistToolCount(int count) {
    return 'allowlist $count tool';
  }

  @override
  String boundSessionCount(int count) {
    return '$count sesi ter-bind';
  }

  @override
  String get greetingPresent => 'greeting ada';

  @override
  String get bindingsTooltip => 'Binding sesi';

  @override
  String get editProfileTooltip => 'Edit profil';

  @override
  String get deleteBotTooltip => 'Hapus bot';

  @override
  String get createBotTitle => 'Buat bot baru';

  @override
  String editBotTitle(String id) {
    return 'Edit bot $id';
  }

  @override
  String get botIdHint => 'asisten-riset';

  @override
  String get botNameLabel => 'Nama';

  @override
  String get botModelLabel => 'Model (opsional)';

  @override
  String get botModelHint => 'kosongkan untuk memakai model default';

  @override
  String get botGreetingLabel => 'Greeting (opsional)';

  @override
  String get botPersonaLabel => 'Persona (opsional)';

  @override
  String get botAllowlistLabel => 'Tool allowlist (pisah koma)';

  @override
  String get botIdInvalid =>
      'Huruf kecil/angka, \"-\" atau \"_\", mulai huruf/angka, maks 64.';

  @override
  String get createButton => 'Buat';

  @override
  String get automationTitle => 'Automation';

  @override
  String get automationSubtitleEmpty => 'Cron job scheduler daemon';

  @override
  String automationSubtitle(int count, int active) {
    return '$count job · $active aktif · disimpan durabel di jobs.json';
  }

  @override
  String get createJobTooltip => 'Buat job baru';

  @override
  String get noJobsData =>
      'Belum ada data job — tekan ikon muat ulang untuk mengambil snapshot pertama.';

  @override
  String get jobsEmptyGuide =>
      'Belum ada job terjadwal. Buat cron (mis. 0 9 * * *) dan prompt; daemon menjalankan prompt pada jadwal persetujuan lewat kredensial siapa pun. Klik ikon + untuk membuat job pertama.';

  @override
  String get jobsGuide =>
      'Job adalah prompt terjadwal yang berjalan pada scheduler daemon (tick ≈ 20 detik). missed_policy menentukan perilaku saat daemon mati: skip tidak mengirim ulang, run_once menjalankan sekali setelah hidup, catch_up mengejar semua jadwal terlewat.';

  @override
  String get jobToggleFailed => 'Gagal mengubah job';

  @override
  String get jobTriggerFailed => 'Gagal memicu job';

  @override
  String get jobNotFoundPending =>
      'job tidak ditemukan atau sedang delivery-pending';

  @override
  String get createJobTitle => 'Buat cron job';

  @override
  String get cronLabel => 'Cron (5 field)';

  @override
  String get cronInvalid => 'wajib ekspresi cron 5 field';

  @override
  String get promptLabel => 'Prompt';

  @override
  String get promptHint => 'Ringkas berita teknologi hari ini';

  @override
  String get promptRequired => 'prompt wajib diisi';

  @override
  String get channelLabel => 'Channel (default http)';

  @override
  String get channelRequired => 'channel wajib diisi';

  @override
  String get timezoneLabel => 'Timezone IANA (default UTC)';

  @override
  String get jobCreateFailed => 'Gagal membuat job';

  @override
  String get deleteJobTitle => 'Hapus job?';

  @override
  String deleteJobBody(String id) {
    return 'Job \"$id\" beserta jadwalnya dihapus permanen.';
  }

  @override
  String get jobNotFound => 'job tidak ditemukan';

  @override
  String get jobDeleteFailed => 'Gagal menghapus job';

  @override
  String get deadLetterTitle => 'Antrean dead-letter';

  @override
  String get deadLetterEmpty =>
      'Tidak ada delivery gagal yang menunggu tindakan operator.';

  @override
  String get deadLetterReplay => 'Kirim ulang';

  @override
  String get deadLetterDiscard => 'Buang';

  @override
  String get deadLetterReplayTitle => 'Kirim ulang delivery gagal?';

  @override
  String get deadLetterReplayBody =>
      'Antrekan ulang output dengan run ID yang sama. Duplikasi delivery masih mungkin terjadi.';

  @override
  String get deadLetterDiscardTitle => 'Buang delivery gagal?';

  @override
  String get deadLetterDiscardBody =>
      'Output yang tersimpan akan dibuang permanen. Lanjutkan?';

  @override
  String get deadLetterActionFailed =>
      'Gagal mengubah delivery dead-letter';

  @override
  String get deadLetterDone => 'Aksi dead-letter selesai.';

  @override
  String missedAgo(String duration) {
    return 'terlewat $duration lalu';
  }

  @override
  String withinDuration(String duration) {
    return 'dalam $duration';
  }

  @override
  String lastRunAt(String time) {
    return '· terakhir $time';
  }

  @override
  String durDays(int n) {
    return '$n hr';
  }

  @override
  String durHours(int n, int m) {
    return '$n j $m m';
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
    return 'Gagal membuka catatan: $error';
  }

  @override
  String get savedToast => 'Tersimpan.';

  @override
  String saveFailed(String error) {
    return 'Gagal menyimpan: $error';
  }

  @override
  String get paletteTogglePreview => 'Toggle pratinjau';

  @override
  String get paletteSaveNote => 'Simpan catatan';

  @override
  String get paletteShowLinks => 'Tampilkan panel tautan (FR-20/21)';

  @override
  String paletteOpen(String path) {
    return 'Buka: $path';
  }

  @override
  String get noTemplates => 'Belum ada template (.simpul/templates/*.md).';

  @override
  String get pickTemplateTitle => 'Pilih template (FR-43)';

  @override
  String noteTitleFor(String name) {
    return 'Judul catatan ($name)';
  }

  @override
  String noteExists(String name) {
    return 'Catatan sudah ada: $name';
  }

  @override
  String noteCreated(String name) {
    return 'Catatan dibuat: $name';
  }

  @override
  String noteCreateFailed(String error) {
    return 'Gagal membuat catatan: $error';
  }

  @override
  String htmlSaved(String path) {
    return 'HTML tersimpan: $path';
  }

  @override
  String get editorTitle => 'Editor Catatan';

  @override
  String get tooltipSplit => 'Bagi layar editor + pratinjau (FR-15)';

  @override
  String get tooltipFocus => 'Mode fokus (FR-15)';

  @override
  String get tooltipNoteChat => 'Chat AI konteks catatan (AI-U01)';

  @override
  String get tooltipIndexStatus => 'Status indeks (NFR-O03)';

  @override
  String get tooltipPalette => 'Command palette (Ctrl+K, FR-44)';

  @override
  String get tooltipNewFromTemplate => 'Catatan baru dari template (FR-43)';

  @override
  String get tooltipExportHtml => 'Ekspor HTML (FR-71)';

  @override
  String get tooltipUndo => 'Undo (FR-16)';

  @override
  String get tooltipRedo => 'Redo (FR-16)';

  @override
  String get tooltipEditMode => 'Mode edit (FR-10)';

  @override
  String get tooltipPreview => 'Pratinjau (FR-10)';

  @override
  String get tooltipSave => 'Simpan atomik (FR-17)';

  @override
  String get vaultPathHint => 'Path vault lokal (mis. ~/vault)';

  @override
  String get openButton => 'Buka';

  @override
  String get openToEdit => 'Buka catatan untuk mulai mengedit.';

  @override
  String get markdownHint => 'Tulis markdown di sini…';

  @override
  String linksPanel(int backlinks, int outgoing, int broken) {
    return 'Tautan (FR-20/21): $backlinks backlink, $outgoing keluar, $broken rusak';
  }

  @override
  String get backlinksLabel => 'Backlink';

  @override
  String get outgoingLabel => 'Tautan keluar';

  @override
  String curatedSaved(String file) {
    return 'Kurasi $file tersimpan';
  }

  @override
  String get addLayerEntry => 'Tambah entri lapisan';

  @override
  String get layerFieldLabel => 'Lapisan';

  @override
  String get textLabel => 'Teks';

  @override
  String get tagsLabel => 'Tag (pisahkan koma)';

  @override
  String get addButton => 'Tambah';

  @override
  String get layerEntryAdded => 'Entri lapisan ditambahkan';

  @override
  String memorySubtitle(int facts, int layerEntries, int ragChunks) {
    return '$facts fakta · $layerEntries entri berlapis · $ragChunks chunk RAG';
  }

  @override
  String get factsTab => 'Fakta';

  @override
  String get curatedTab => 'Kurasi';

  @override
  String get layersTab => 'Lapisan';

  @override
  String get ragTab => 'RAG';

  @override
  String get timelineTab => 'Timeline';

  @override
  String get emptyLabel => 'Kosong';

  @override
  String get deleteMemoryTooltip => 'Hapus memori';

  @override
  String get deleteMemoryTitle => 'Hapus memori?';

  @override
  String get deleteMemoryBody =>
      'Fakta ini akan dihapus dari penyimpanan Tiko.';

  @override
  String get rejectMemory => 'Tolak';

  @override
  String get memoryReviewSuccess => 'Keputusan tinjau memori tersimpan.';

  @override
  String memoryReviewFailed(String error) {
    return 'Gagal meninjau memori: $error';
  }

  @override
  String get memoryReviewNotFound =>
      'Memori tidak ditemukan atau sudah berubah.';

  @override
  String get editMemoryTooltip => 'Edit memori';

  @override
  String get editMemoryTitle => 'Edit fakta memori';

  @override
  String get editMemoryText => 'Teks fakta';

  @override
  String get memoryOwnerLabel => 'Owner (wajib untuk fakta legacy)';

  @override
  String get memoryEditSuccess =>
      'Perubahan tersimpan sebagai kandidat; tinjau sebelum dipakai.';

  @override
  String get memoryEditInvalid =>
      'Teks tidak boleh kosong; owner wajib untuk fakta legacy.';

  @override
  String get memoryEditNotFound =>
      'Memori tidak ditemukan atau owner tidak cocok.';

  @override
  String get memoryPendingStatus => 'Menunggu tinjau';

  @override
  String get memoryRejectedStatus => 'Ditolak';

  @override
  String get noSnapshot => 'Belum ada snapshot — tekan refresh.';

  @override
  String charsBudget(int used, int budget) {
    return '$used/$budget karakter';
  }

  @override
  String get curatedMemoryHint => 'Fakta kurasi';

  @override
  String get curatedUserHint => 'Profil pengguna';

  @override
  String get saveButton => 'Simpan';

  @override
  String get noLayerEntries => 'Belum ada entri berlapis.';

  @override
  String layerStatsEntry(String layer, int count) {
    return '$layer: $count entri';
  }

  @override
  String ragSummary(int chunks, int docs) {
    return '$chunks chunk dalam $docs dokumen';
  }

  @override
  String get truncatedSuffix => ' (terpotong)';

  @override
  String docChunks(int chunks, int chars) {
    return '$chunks chunk · $chars karakter';
  }

  @override
  String get deleteLayerTitle => 'Hapus entri lapisan?';

  @override
  String get deleteLayerBody => 'Entri akan dihapus dari memori berlapis.';

  @override
  String get layerEntryDeleted => 'Entri lapisan dihapus';

  @override
  String get noText => '(tanpa teks)';

  @override
  String createdAtLabel(String time) {
    return 'dibuat $time';
  }

  @override
  String accessSuffix(int count) {
    return '· akses ${count}x';
  }

  @override
  String ownerSuffix(String owner) {
    return '· owner $owner';
  }

  @override
  String sessionSuffix(String session) {
    return '· sesi $session';
  }

  @override
  String get layerEpisodic => 'episodik';

  @override
  String get layerProcedural => 'prosedral';

  @override
  String get layerSemantic => 'semantik';

  @override
  String get providersSubtitleEmpty => 'Provider & model';

  @override
  String providersSubtitle(int count, String defaultId, int overrides) {
    return '$count provider · default: $defaultId · $overrides override sesi';
  }

  @override
  String get setSessionOverrideTooltip => 'Set override sesi';

  @override
  String get noProviderData => 'Belum ada data provider.';

  @override
  String get tierRoutingTitle => 'Tier routing';

  @override
  String tierRoute(String tier, String target) {
    return 'tier $tier → $target';
  }

  @override
  String sessionOverridesTitle(int count) {
    return 'Override sesi ($count)';
  }

  @override
  String get noOverrides =>
      'Tidak ada override — semua sesi memakai provider default router.';

  @override
  String overrideSuffix(String value) {
    return 'override → $value';
  }

  @override
  String get resetDefault => 'Reset default';

  @override
  String get overridableSessionsTitle => 'Sesi yang bisa di-override';

  @override
  String get setOverrideTitle => 'Set override sesi';

  @override
  String get sessionIdLabel => 'Session id';

  @override
  String get providerLabel => 'Provider';

  @override
  String sessionResetToast(String session) {
    return 'Sesi $session kembali memakai provider default.';
  }

  @override
  String sessionProviderToast(String session, String provider) {
    return 'Sesi $session memakai provider: $provider.';
  }

  @override
  String unknownProviderToast(String provider) {
    return 'Provider $provider tidak dikenal.';
  }

  @override
  String setProviderFailed(String session, String error) {
    return 'Gagal set provider sesi $session: $error';
  }

  @override
  String resetFailedToast(String session) {
    return 'Gagal mereset sesi $session.';
  }

  @override
  String resetProviderFailed(String session, String error) {
    return 'Gagal mereset sesi $session: $error';
  }

  @override
  String get powerSaverPaused =>
      'Mode hemat daya: AI dijeda sampai perangkat dicolokkan.';

  @override
  String askFailed(String error) {
    return 'Gagal: $error';
  }

  @override
  String get approvalTitle => 'Persetujuan AI (AI-41)';

  @override
  String get denyButton => 'Tolak';

  @override
  String get allowOnceButton => 'Izinkan sekali ini';

  @override
  String get ramUsageTooltip => 'Penggunaan RAM proses (AI-U03)';

  @override
  String get resumeAiTooltip => 'Lanjutkan AI';

  @override
  String get pauseAiTooltip => 'Jeda AI (AI-U03)';

  @override
  String get aiPaused => 'AI dijeda (AI-U03).';

  @override
  String get contextScopeLabel => 'Cakupan konteks (AI-U01)';

  @override
  String get scopeThisNote => 'Catatan ini';

  @override
  String get scopeThisFolder => 'Folder catatan ini';

  @override
  String get scopeVault => 'Seluruh vault';

  @override
  String get askHint => 'Tanya tentang catatan ini...';

  @override
  String get aiPausedShort => 'AI dijeda';

  @override
  String get powerSaverActiveTooltip => 'Mode hemat daya aktif';

  @override
  String get askLocalAi => 'Tanya AI lokal';

  @override
  String get localAiHint =>
      'AI lokal (Ollama) akan menjawab memakai konteks catatan. Sumber dan jumlah token ditampilkan di bawah jawaban (AI-U02).';

  @override
  String contextTokens(int tokens) {
    return 'Konteks: ~$tokens token (AI-U02)';
  }

  @override
  String scoreSuffix(String score) {
    return '• skor $score';
  }

  @override
  String get insertToNote => 'Sisipkan ke catatan (AI-U05)';

  @override
  String skillsSubtitle(Object count) {
    return '$count skill · lifecycle & feedback';
  }

  @override
  String get filterSkillsHint => 'Saring slug, nama, atau status…';

  @override
  String get noSkillsRegistered =>
      'Belum ada skill terdaftar. Buat dari halaman Training (distilasi skill) atau impor paket .skill dari tim lain.';

  @override
  String get noSkillsMatch => 'Tidak ada skill yang cocok.';

  @override
  String actionOkToast(String slug, String stage, String message) {
    return '$slug: $stage OK$message';
  }

  @override
  String actionFailToast(String slug, String message) {
    return '$slug: gagal — $message';
  }

  @override
  String lifecycleActionFailed(String action, String slug, String error) {
    return 'Gagal $action $slug: $error';
  }

  @override
  String approvedBy(String by) {
    return 'disetujui oleh $by';
  }

  @override
  String usesCount(int n) {
    return 'uses $n';
  }

  @override
  String successPct(String rate) {
    return 'sukses $rate%';
  }

  @override
  String gateHistoryTitle(String slug) {
    return 'Riwayat gate $slug';
  }

  @override
  String get noGateHistory => 'Belum ada riwayat gate.';

  @override
  String feedbackPositiveTooltip(String slug) {
    return 'Feedback positif untuk $slug';
  }

  @override
  String feedbackNegativeTooltip(String slug) {
    return 'Feedback negatif untuk $slug';
  }

  @override
  String get feedbackNotAllowedTooltip =>
      'Feedback hanya untuk skill trial/approved';

  @override
  String get lifecycleActionsTooltip => 'Aksi lifecycle';

  @override
  String get evaluateAction => 'Evaluate (scan + golden)';

  @override
  String get approveAction => 'Approve (promosikan)';

  @override
  String get rollbackAction => 'Rollback ke draft';

  @override
  String get graphTitle => 'Graf Vault (Simpul)';

  @override
  String get loadingGraph => 'Memuat graf...';

  @override
  String get vaultNotLoaded => 'Vault belum dimuat';

  @override
  String get loadButton => 'Muat';

  @override
  String get filterGraphHint => 'Filter: teks bebas atau tag:x (GRA-03)';

  @override
  String get timelineTooltip => 'Garis waktu catatan (GRA-05)';

  @override
  String get nodeListTooltip => 'Daftar node (GRA-R07)';

  @override
  String get jumpHint => 'Cari node lalu lompat (GRA-I03)';

  @override
  String get jumpButton => 'Lompat';

  @override
  String get physicsTitle => 'Fisika Layout (GRA-17)';

  @override
  String repulsionLabel(String value) {
    return 'Repulsi: $value';
  }

  @override
  String springLengthLabel(String value) {
    return 'Panjang pegas: $value';
  }

  @override
  String degreeSuffix(int degree) {
    return 'derajat $degree';
  }

  @override
  String nodeNotFoundToast(String query) {
    return 'Node tidak ditemukan: $query';
  }

  @override
  String get statusLoading => 'Memuat...';

  @override
  String get statusNoGraph => 'Belum ada graf — isi path vault lalu Muat.';

  @override
  String statusGraph(int nodes, int edges, int iterations, String warm) {
    return 'node: $nodes | edge: $edges | iterasi: $iterations | warm start: $warm';
  }

  @override
  String get securitySubtitleEmpty => 'Status keamanan runtime';

  @override
  String securitySubtitle(String label, int plugins, int sessions) {
    return '$label · $plugins plugin · $sessions sesi aktif';
  }

  @override
  String get noSecurityData => 'Belum ada data keamanan.';

  @override
  String get panicPill => 'PANIC aktif';

  @override
  String get stopRequestPill => 'stop request aktif';

  @override
  String get credsEncrypted => 'kredensial terenkripsi at-rest';

  @override
  String get credsPlaintext => 'kredensial plaintext (chmod 600)';

  @override
  String activeSessionsLine(int count) {
    return 'Sesi aktif: $count';
  }

  @override
  String anomalyActive(int used, int max) {
    return 'Detektor aktif · karantina hari ini $used/$max skill dengan lonjakan token (baseline statistik per skill)';
  }

  @override
  String get anomalyInactive =>
      'Detektor nonaktif (opt-in via config security.token_anomaly)';

  @override
  String baselineSamples(String slug, int samples) {
    return '$slug: $samples sampel baseline';
  }

  @override
  String get pendingConsent => 'menunggu consent';

  @override
  String grantedCount(int count) {
    return '$count izin';
  }

  @override
  String get notRegistered => 'tidak terdaftar';

  @override
  String guardRateLine(int blocked, int sanitized, int max, int window) {
    return 'PromptGuard: $blocked turn diblokir, $sanitized turn disanitasi (sejak start) · rate anomaly: >$max pesan/${window}s per user dianggap anomali';
  }

  @override
  String lastAuditTitle(int total) {
    return 'Audit terakhir ($total entri di memori)';
  }

  @override
  String get noAuditEntries => 'Belum ada entri audit.';

  @override
  String get artifactsSubtitleEmpty => 'Browser file workspace (read-only)';

  @override
  String filesCount(int count) {
    return '$count file';
  }

  @override
  String get rootDir => 'root';

  @override
  String get sessionLabel => 'Sesi';

  @override
  String get allSessions => 'Semua sesi';

  @override
  String get noArtifactData => 'Belum ada data artifacts.';

  @override
  String get upDirectory => '.. (naik)';

  @override
  String get devFrameTooltip => 'Mode pengembang frame (NFR-O01)';

  @override
  String get noPluginsRegistered => 'Tidak ada plugin terdaftar.';

  @override
  String get runsSubtitleEmpty =>
      'Inspeksi turn agent: aktif, langkah tool, subagent';

  @override
  String runsSubtitle(int active, int recent, String truncated, int total) {
    return '$active aktif · $recent riwayat$truncated · $total run';
  }

  @override
  String get sectionActive => 'AKTIF';

  @override
  String get sectionHistory => 'RIWAYAT';

  @override
  String sectionCost(int days) {
    return 'BIAYA/TOKEN ($days HARI)';
  }

  @override
  String get sectionTeamRuns => 'RUN TEAM (Fase C)';

  @override
  String get noTeamRuns => 'Belum ada run tim terekam.';

  @override
  String costSummaryLine(int turns, int tokens, int tools, String rate) {
    return '$turns turn · $tokens token · $tools tool · sukses $rate';
  }

  @override
  String noActivityWindow(int days) {
    return 'Belum ada aktivitas dalam jendela $days hari.';
  }

  @override
  String get costHeaderTurn => 'TURN';

  @override
  String get costHeaderToken => 'TOKEN';

  @override
  String get costHeaderSuccess => 'SUKSES';

  @override
  String get badgeSuccess => 'SUKSES';

  @override
  String subagentFrom(String parent) {
    return 'subagent dari $parent';
  }

  @override
  String tokensSuffix(int n) {
    return '$n token';
  }

  @override
  String get noAnswerYet => 'Jawaban/kesalahan belum ada.';

  @override
  String get noToolCalls => 'Tidak ada panggilan tool dalam run ini.';

  @override
  String toolStepsTitle(int count) {
    return 'Langkah tool $count:';
  }

  @override
  String get noGoal => '(tanpa tujuan)';

  @override
  String teamRunSubtitle(String runId, int plan, String tokens) {
    return '$runId · rencana $plan tugas · $tokens token';
  }

  @override
  String dagRunTitle(String runId) {
    return 'DAG run $runId';
  }

  @override
  String get closeButton => 'Tutup';

  @override
  String dagHeaderLine(String goal, String source) {
    return '$goal · rencana: $source';
  }

  @override
  String get noDagPlan => 'Rencana DAG tidak tersedia pada laporan ini.';

  @override
  String get taskOk => 'ok';

  @override
  String get taskFailed => 'gagal';

  @override
  String get synthesisTitle => 'Sintesis';

  @override
  String get emptySynthesis => '(synthesis kosong)';

  @override
  String get reviewTitle => 'Review';

  @override
  String get surfacesSubtitleEmpty =>
      'UI generatif A2UI: perlu refresh untuk memuat';

  @override
  String surfacesSubtitle(int count) {
    return '$count surface tersimpan · fail-closed';
  }

  @override
  String get noSurfaces =>
      'Belum ada surface. Minta agent merender UI dengan tool render_a2ui.';

  @override
  String get deleteSurfaceTitle => 'Hapus surface?';

  @override
  String deleteSurfaceBody(String id) {
    return '$id beserta snapshot disk-nya akan dihapus.';
  }

  @override
  String get deleteSurfaceTooltip => 'Hapus surface';

  @override
  String get noSurfaceId => '(tanpa id)';

  @override
  String surfaceNotFound(String id) {
    return 'Surface \"$id\" tidak ditemukan.';
  }

  @override
  String surfaceDetailTitle(String id) {
    return 'Surface $id';
  }

  @override
  String componentCount(int count) {
    return '$count komponen';
  }

  @override
  String smartHomeExecResult(String device, String result) {
    return 'Eksekusi $device: $result';
  }

  @override
  String smartHomeExecFailed(String error) {
    return 'Gagal eksekusi: $error';
  }

  @override
  String smartHomeExecTitle(String device) {
    return 'Eksekusi: $device';
  }

  @override
  String get commandLabel => 'Perintah (JSON objek)';

  @override
  String get sendButton => 'Kirim';

  @override
  String get smartHomeSubtitleEmpty =>
      'Perangkat Home Assistant / Tuya / eWeLink via agentd';

  @override
  String smartHomeSubtitle(int providers, int devices) {
    return '$providers provider · $devices perangkat · eksekusi lewat approval gate';
  }

  @override
  String get smartHomeUnavailable => 'Smart-home tidak tersedia.';

  @override
  String get smartHomeNoDevices =>
      'Tidak ada perangkat. Pastikan env provider (TIKO_HOME_ASSISTANT_URL/TOKEN, TIKO_TUYA_*, TIKO_EWELINK_*) terpasang di daemon.';

  @override
  String get pluginsSubtitleEmpty => 'Plugin, tools, MCP';

  @override
  String pluginsSubtitle(int plugins, int pending, int tools, int mcp) {
    return '$plugins plugin ($pending menunggu consent) · $tools tools · $mcp server MCP';
  }

  @override
  String get noPluginData => 'Belum ada data plugin.';

  @override
  String toolsRegisteredTitle(int count) {
    return 'Tools terdaftar ($count)';
  }

  @override
  String get emptyToolRegistry => 'Registry host kosong.';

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
    return 'Server MCP ($count)';
  }

  @override
  String get recentPluginEventsTitle => 'Event plugin terakhir';

  @override
  String consentFailed(String action, String plugin, String error) {
    return 'Gagal consent $action untuk $plugin: $error';
  }

  @override
  String grantedBadge(String perm) {
    return 'ok·$perm';
  }

  @override
  String requestedBadge(String perm) {
    return 'diminta·$perm';
  }

  @override
  String get approveButton => 'Setujui';

  @override
  String get revokeConsentButton => 'Cabut consent';

  @override
  String get statePlanning => 'MERENCANAKAN';

  @override
  String get stateRunning => 'BERJALAN';

  @override
  String get stateCancelling => 'MEMBATALKAN';

  @override
  String get stateCancelled => 'DIBATALKAN';

  @override
  String get stateFinished => 'SELESAI';

  @override
  String get stateFailed => 'GAGAL';

  @override
  String get stateOk => 'OK';

  @override
  String get statePending => 'ANTRI';

  @override
  String missionRunNotFound(String runId) {
    return 'Run $runId tidak ditemukan atau sudah selesai';
  }

  @override
  String stopSignalSent(String runId) {
    return 'Sinyal stop dikirim ke run $runId';
  }

  @override
  String missionTitleActive(int count) {
    return '$count run aktif';
  }

  @override
  String get missionTitleIdle => 'Tidak ada run aktif';

  @override
  String get missionEmptySnapshot =>
      'Belum ada snapshot — tekan refresh. Jalankan tim dari halaman Bots atau CLI `tiko team run`.';

  @override
  String get noTeamRunsRecorded => 'Belum ada run tim aktif/terekam.';

  @override
  String progressLine(int done, int total) {
    return 'Progress: $done/$total node selesai';
  }

  @override
  String get stopTooltip => 'Stop (kooperatif)';

  @override
  String get withoutAgent => 'tanpa agent';

  @override
  String get indexStatusTitle => 'Status Indeks (NFR-O03)';

  @override
  String get rowVault => 'Vault';

  @override
  String get rowIndexedNotes => 'Catatan terindeks';

  @override
  String get rowTotalWords => 'Total kata';

  @override
  String get rowOutgoingLinks => 'Tautan keluar';

  @override
  String get rowBrokenLinks => 'Tautan rusak';

  @override
  String get rowUniqueTags => 'Tag unik';

  @override
  String get rowScanDuration => 'Durasi scan';

  @override
  String get pluginStatusPending => 'menunggu consent';

  @override
  String get pluginStatusRegistered => 'terdaftar';

  @override
  String get pluginStatusInactive => 'tidak aktif';

  @override
  String eventsSubtitle(int count) {
    return '$count event runtime';
  }

  @override
  String get eventsFeedNote =>
      'Feed diperbarui tiap 15 detik; keputusan approval muncul di sini dari semua client.';

  @override
  String get noEvents => 'Belum ada event.';

  @override
  String get channelsSubtitleEmpty => 'Status channel gateway';

  @override
  String get eventsEmptyHint => 'Event muncul saat agent sedang bekerja';

  @override
  String channelsSubtitle(int total, int active) {
    return '$total channel · $active aktif · setup via env + restart';
  }

  @override
  String get noChannelData => 'Belum ada data channel.';

  @override
  String get setupTitle => 'Setup';

  @override
  String get channelsSetupBody =>
      'Channel dikonfigurasi lewat variabel environment saat daemon start (telegram/discord/email/whatsapp/slack/signal/matrix/openai). GUI bersifat read-only: ubah env lalu restart daemon untuk menerapkan.';

  @override
  String auditSubtitle(int total, int shown) {
    return '$total entri cocok · menampilkan $shown';
  }

  @override
  String get noAuditQuery => 'Belum ada query audit — tekan cari.';

  @override
  String get noAuditMatches => 'Tidak ada entri yang cocok.';

  @override
  String get searchTooltip => 'Cari';

  @override
  String get searchButton => 'Cari';

  @override
  String get auditToolHint => 'tool (mis. shell)';

  @override
  String get auditSessionHint => 'session (mis. web:default)';

  @override
  String get auditRiskAll => 'risk semua';

  @override
  String get auditVerdictAll => 'verdict semua';

  @override
  String get taintOnlyLabel => 'taint saja';

  @override
  String get loadMore => 'Muat selanjutnya';

  @override
  String tasksSubtitle(int count) {
    return '$count tugas';
  }

  @override
  String get kanbanEmpty => '(kosong)';

  @override
  String get kanbanBacklog => 'Belum dikerjakan';

  @override
  String get kanbanDoing => 'Dikerjakan';

  @override
  String get kanbanDone => 'Selesai';

  @override
  String get kanbanFailed => 'Gagal';

  @override
  String claimedBy(String who) {
    return 'by $who';
  }

  @override
  String get auditSubtitleEmpty =>
      'Query entri audit runtime (lebih detail dari ringkasan Security)';

  @override
  String get paletteHint => 'Ketik perintah atau nama catatan...';

  @override
  String get paletteNoMatch => 'Tidak ada perintah yang cocok.';

  @override
  String logsSubtitle(int count) {
    return '$count file log';
  }

  @override
  String get logsSearchHint => 'Cari nama file atau isi log…';

  @override
  String get logsPickFile => 'Pilih file log.';

  @override
  String logsTruncated(int bytes) {
    return '[dipotong, terakhir $bytes B]';
  }

  @override
  String get noMemoryLayers =>
      'Belum ada memori berlapis untuk digambarkan — tambah lewat tab Lapisan.';

  @override
  String memoryTimelineHeader(int count) {
    return 'Timeline $count entri';
  }

  @override
  String memoryTruncatedSuffix(int total) {
    return '(terpotong dari $total)';
  }

  @override
  String get memorySortedNewest => 'diurutkan terbaru';

  @override
  String dateEntries(String date, int count) {
    return '$date · $count entri';
  }

  @override
  String accessCount(int count) {
    return 'akses $count';
  }

  @override
  String sourceSessionLabel(String session) {
    return 'sesi $session';
  }

  @override
  String lastAccessedLabel(String time) {
    return 'terakhir $time';
  }

  @override
  String importanceLabel(String value) {
    return 'importance $value';
  }

  @override
  String get deleteEntryTooltip => 'Hapus entri';

  @override
  String get noTimeLabel => '(tanpa waktu)';

  @override
  String get workspaceFilesTitle => 'File workspace';

  @override
  String get filesTruncatedSuffix => '(terpotong)';

  @override
  String get rootLabel => 'root';

  @override
  String get refreshFilesTooltip => 'Muat ulang daftar file';

  @override
  String get closePanelTooltip => 'Tutup panel file';

  @override
  String get sessionThis => 'Sesi ini';

  @override
  String get noArtifactListing => 'Belum ada daftar file artifacts.';

  @override
  String get upOneLevel => '.. (naik)';

  @override
  String get chatTyping => 'Menulis…';

  @override
  String chatElapsed(Object seconds) {
    return '$seconds dtk';
  }

  @override
  String get chatStepThinking => 'Sedang berpikir…';

  @override
  String chatStepReadFiles(Object count) {
    return '$count file dibaca';
  }

  @override
  String chatStepWriteFiles(Object count) {
    return '$count file ditulis';
  }

  @override
  String chatStepWebSearch(Object count) {
    return '$count pencarian web';
  }

  @override
  String chatStepShell(Object count) {
    return '$count perintah dijalankan';
  }

  @override
  String chatStepMemory(Object count) {
    return '$count akses memori';
  }

  @override
  String chatStepMcp(Object count) {
    return '$count panggilan MCP';
  }

  @override
  String chatProgressRatio(Object done, Object total) {
    return '$done/$total langkah';
  }

  @override
  String chatWorkingSummary(Object count, Object seconds) {
    return 'Bekerja $seconds dtk · $count alat';
  }

  @override
  String get chatTurnFinished => 'Turn selesai';

  @override
  String get chatToolStillRunning => 'masih berjalan — cek lagi sesaat';

  @override
  String chatToolElapsed(Object seconds, Object tool) {
    return '\"$tool\" berjalan $seconds dtk';
  }

  @override
  String chatMcpServer(Object id) {
    return 'server MCP $id';
  }

  @override
  String get toolOutputLabel => 'Output tool (ekor tersanitasi)';

  @override
  String get errorNetwork =>
      'Tidak bisa terhubung ke daemon — pastikan daemon berjalan';

  @override
  String get errorTimeout =>
      'Waktu tunggu habis — daemon mungkin sibuk; coba lagi';

  @override
  String get errorUnauthorized => 'Token daemon tidak valid atau kadaluarsa';

  @override
  String get errorForbidden => 'Akses ditolak daemon';

  @override
  String get errorNotFound =>
      'Endpoint tidak ditemukan — versi daemon mungkin lebih lama';

  @override
  String get errorNotImplemented => 'Fitur belum tersedia di versi daemon ini';

  @override
  String get errorRateLimited =>
      'Dibatasi daemon — tunggu sebentar lalu coba lagi';

  @override
  String get errorServer => 'Kesalahan internal daemon';

  @override
  String get settingsSubtitle =>
      'Preferensi aplikasi, koneksi daemon, dan backup — tersimpan per perangkat';

  @override
  String mcpHealthSummaryReady(Object ready) {
    return '$ready siap';
  }

  @override
  String mcpHealthSummaryFailed(Object failed) {
    return '$failed gagal';
  }

  @override
  String mcpHealthSummaryOther(Object other) {
    return '$other nonaktif';
  }

  @override
  String get railConversations => 'Percakapan';

  @override
  String get railNewChat => 'Percakapan baru';

  @override
  String get railCollapseTooltip => 'Ciutkan sidebar';

  @override
  String get railExpandTooltip => 'Bentangkan sidebar';

  @override
  String get railSearchHint => 'Cari percakapan';

  @override
  String get railToday => 'Hari ini';

  @override
  String get railYesterday => 'Kemarin';

  @override
  String get railOlder => 'Lebih lama';

  @override
  String get railWork => 'Kerja';

  @override
  String get railMemory => 'Memori';

  @override
  String get railNoResults => 'Tidak ada utas yang cocok';

  @override
  String get stripDetailShow => 'Detail';

  @override
  String get stripDetailHide => 'Tutup detail';

  @override
  String get chatComposing => 'Menyusun…';

  @override
  String get chatTurnStopped => '(turn dihentikan)';

  @override
  String get chatTurnDone => '(selesai)';

  @override
  String get chatDaemonNotStopped =>
      'Daemon belum mengonfirmasi penghentian. Turn masih berjalan.';

  @override
  String get failedPrefix2 => 'Gagal';

  @override
  String get chatFailedConnection =>
      'Gagal: koneksi ditutup sebelum turn selesai.';

  @override
  String chatDecideSendFailed(String error) {
    return 'Gagal mengirim keputusan: $error';
  }

  @override
  String chatUiActionSendFailed(String error) {
    return 'Gagal mengirim aksi UI: $error';
  }

  @override
  String chatTranscriptLoadFailed(String error) {
    return 'Gagal memuat transcript sesi: $error';
  }

  @override
  String chatApprovalState(String id, String state) {
    return 'Persetujuan $id: $state.';
  }

  @override
  String chatApprovalExpired(String id) {
    return 'Persetujuan $id tidak lagi pending atau sudah kedaluwarsa.';
  }

  @override
  String get chatStatusOnline => 'online';

  @override
  String get chatStatusOffline => 'offline';

  @override
  String get capabilityTitle => 'Status kapabilitas';

  @override
  String get capabilityDegradedBadge => 'menurun';

  @override
  String get capabilityEmpty => 'Data kapabilitas belum tersedia.';

  @override
  String get capabilityNoGroups =>
      'Belum ada grup kapabilitas yang dilaporkan daemon';

  @override
  String get closeTabTooltip => 'Tutup tab';

  @override
  String get capabilityLevelAvailable => 'tersedia';

  @override
  String get capabilityLevelConfigured => 'terkonfigurasi';

  @override
  String get capabilityLevelConnected => 'terhubung';

  @override
  String get capabilityLevelTested => 'teruji';

  @override
  String get capabilityLevelDegraded => 'menurun';

  @override
  String get capabilityLevelUnknown => 'tidak diketahui';

  @override
  String get capabilityLegendTitle => 'Arti level status';

  @override
  String get capabilityLegendAvailable =>
      'Fitur terdaftar dan siap diaktifkan, tetapi belum dikonfigurasi.';

  @override
  String get capabilityLegendConfigured =>
      'Konfigurasi lengkap (endpoint/kredensial ada) dan siap dipakai.';

  @override
  String get capabilityLegendConnected =>
      'Koneksi ke layanan eksternal sedang aktif.';

  @override
  String get capabilityLegendTested =>
      'Sudah diverifikasi lulus pemeriksaan (doctor/test).';

  @override
  String get capabilityLegendDegraded =>
      'Aktif, tetapi memakai fallback/mock — hasil terbatas untuk pengembangan.';

  @override
  String get onboardingWelcomeTitle => 'Selamat datang di Tiko Agent';

  @override
  String get onboardingWelcomeBody =>
      'Aplikasi ini berkomunikasi dengan daemon Tiko Agent yang menjalankan LLM, tools, dan gate keamanan. Wizard ini menjelaskan kondisi awal instalasi Anda.';

  @override
  String get onboardingMockTitle => 'Provider default: mock';

  @override
  String get onboardingMockBodyDegraded =>
      'Tanpa konfigurasi tambahan, agent memakai provider \"mock\": jawaban bersifat sintetis untuk pengembangan — bukan model bahasa sungguhan. Tambahkan provider nyata (mis. ollama atau openai) di halaman Models & providers.';

  @override
  String get onboardingMockBody =>
      'Provider chat sudah dikonfigurasi (bukan mock). Status tiap kapabilitas ditampilkan di bawah ini.';

  @override
  String get onboardingFinishTitle => 'Semua siap';

  @override
  String get onboardingFinishBody =>
      'Anda bisa membuka wizard ini lagi kapan saja dari Settings. Status kapabilitas selalu terlihat di dashboard.';

  @override
  String get onboardingNext => 'Lanjut';

  @override
  String get onboardingBack => 'Kembali';

  @override
  String get onboardingDone => 'Selesai';

  @override
  String get trainingTitle => 'Training AI lokal';

  @override
  String get trainingSubtitleOff => 'Status training belum dimuat';

  @override
  String trainingSubtitle(String state, String quality, String format) {
    return 'Training $state · kualitas minimal $quality · format $format';
  }

  @override
  String get trainingEnabled => 'aktif';

  @override
  String get trainingDisabled => 'nonaktif';

  @override
  String get noTrainingData =>
      'Status training tidak tersedia — jalankan agentd dengan --api lalu muat ulang.';

  @override
  String get trainingConsentTitle => 'Izin data (consent)';

  @override
  String get trainingConsentSubtitle =>
      'Ketuk scope untuk memberi/menarik izin. Semua fitur training gagal tertutup tanpa izin eksplisit.';

  @override
  String trainingConsentGranted(String scope) {
    return 'Izin \"$scope\" diberikan';
  }

  @override
  String trainingConsentRevoked(String scope) {
    return 'Izin \"$scope\" ditarik';
  }

  @override
  String trainingGrantTooltip(String scope) {
    return 'Beri izin $scope';
  }

  @override
  String trainingRevokeTooltip(String scope) {
    return 'Tarik izin $scope';
  }

  @override
  String get trainingBuildTitle => 'Bangun dataset';

  @override
  String get trainingBuildSubtitle =>
      'Trayektori + memori + file ber-izin menjadi dataset JSONL dengan redaksi secret, dedupe, dan manifest hash.';

  @override
  String get trainingBuildButton => 'Bangun dataset';

  @override
  String get trainingOutLabel => 'File output (.jsonl)';

  @override
  String get trainingFormatLabel => 'Format';

  @override
  String get trainingMinQualityLabel => 'Kualitas minimal (0-100)';

  @override
  String get trainingIncludeFailures => 'Sertakan gagal';

  @override
  String get trainingIncludeMemory => 'Sertakan memori';

  @override
  String get trainingSensitive => 'Data sensitif';

  @override
  String get trainingJudge => 'Judge LLM (DPO)';

  @override
  String trainingBuildDone(String written) {
    return 'Dataset dibuat: $written baris';
  }

  @override
  String get trainingInduceTitle => 'Induksi workflow (kandidat)';

  @override
  String get trainingInduceSubtitle =>
      'Cari urutan tool yang berulang di trayektori sukses. Kandidat hanya review — tidak pernah aktif otomatis.';

  @override
  String get trainingInduceButton => 'Induksi workflow';

  @override
  String get trainingMinOccurrencesLabel => 'Kemunculan minimal';

  @override
  String get trainingMaxCandidatesLabel => 'Maks kandidat';

  @override
  String get trainingEmitSkillMd => 'Tulis draft SKILL.md';

  @override
  String trainingInduceDone(String count) {
    return '$count kandidat workflow ditemukan';
  }

  @override
  String trainingCandidatesLabel(String count) {
    return 'Kandidat ($count):';
  }

  @override
  String trainingCandidateMeta(String occ, String sessions, String quality) {
    return '${occ}x · $sessions sesi · kualitas rata-rata $quality';
  }

  @override
  String get trainingReviewOnlyHint =>
      'Aktivasi tetap lewat review + approval skill (Skills). Nama tool saja — tanpa argumen atau isi data.';

  @override
  String get trainingUnlearnTitle => 'Unlearning';

  @override
  String get trainingUnlearnSubtitle =>
      'Tarik izin dan hapus dataset turunan (tercatat di audit log unlearning).';

  @override
  String get trainingUnlearnButton => 'Hapus dataset';

  @override
  String get trainingUnlearnDatasetLabel => 'File dataset (.jsonl)';

  @override
  String get trainingScopeLabel => 'Scope';

  @override
  String get trainingUnlearnConfirmTitle => 'Tarik izin & hapus dataset?';

  @override
  String trainingUnlearnConfirmBody(String scope, String dataset) {
    return 'Scope $scope: $dataset akan dihapus dan consent ditarik. Tindakan ini tercatat di audit log.';
  }

  @override
  String trainingUnlearnDone(String action) {
    return 'Unlearning selesai: $action';
  }

  @override
  String trainingOperationFailed(String error) {
    return 'Operasi gagal: $error';
  }

  @override
  String get trainingLastResultTitle => 'Hasil operasi terakhir';

  @override
  String get navRouteChat => 'Chat';

  @override
  String get navRouteDashboard => 'Workspace';

  @override
  String get navRouteApprovals => 'Approvals';

  @override
  String get navRouteSurfaces => 'UI Interaktif';

  @override
  String get navRouteSessions => 'Riwayat chat';

  @override
  String get navRouteTasks => 'Tugas';

  @override
  String get navRouteSkills => 'Skill';

  @override
  String get navRouteListingDraft => 'Draft listing';

  @override
  String get listingDraftSubtitle =>
      'Buat paket listing produk untuk 9 marketplace/media sosial — posting manual via tautan (patuh ToS).';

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
  String get navRouteTraining => 'Pelatihan AI';

  @override
  String get navRouteBots => 'Bot';

  @override
  String get navRouteProviders => 'Model & penyedia';

  @override
  String get navRoutePlugins => 'Ekstensi';

  @override
  String get navRouteChannels => 'Kanal pesan';

  @override
  String get navRouteSmartHome => 'Rumah pintar';

  @override
  String get navRouteAutomations => 'Otomatisasi';

  @override
  String get navRouteSecurity => 'Keamanan';

  @override
  String get navRouteAudit => 'Aktivitas keamanan';

  @override
  String get navRouteArtifacts => 'File & output';

  @override
  String get navRouteRuns => 'Aktivitas';

  @override
  String get navRouteMission => 'Run tim';

  @override
  String get navRouteMissionBoard => 'Papan misi';

  @override
  String get navRouteMemory => 'Memori';

  @override
  String get navRouteEvents => 'Peristiwa';

  @override
  String get navRouteLogs => 'Log';

  @override
  String get navRouteHooks => 'Aturan peristiwa';

  @override
  String get navRouteToolHooks => 'Tool hooks';

  @override
  String get navRouteSettings => 'Pengaturan';

  @override
  String get navSectionWorkspace => 'Workspace';

  @override
  String get navSectionAgents => 'Agen';

  @override
  String get navSectionKnowledge => 'Pengetahuan';

  @override
  String get navSectionConnections => 'Koneksi';

  @override
  String get navSectionControl => 'Kontrol';

  @override
  String get navSectionSettings => 'Pengaturan';

  @override
  String get navExplore => 'Jelajahi';

  @override
  String get navMore => 'Lainnya';

  @override
  String get appSubtitle => 'Ruang kerja agen';

  @override
  String get moreSubtitle => 'Pengetahuan, koneksi, dan kontrol';

  @override
  String get shortcutsTitle => 'Shortcut keyboard';

  @override
  String get shortcutNewChat => 'Sesi/chat baru';

  @override
  String get shortcutOpenHistory => 'Buka riwayat sesi';

  @override
  String get shortcutSwitchSession => 'Pindah sesi sebelumnya/berikutnya';

  @override
  String get shortcutComposer => 'Kirim pesan / baris baru di composer';

  @override
  String get shortcutEscape => 'Tutup panel/dialog aktif';

  @override
  String get shortcutOpenCheatSheet => 'Shortcut keyboard';

  @override
  String get navRouteIntegrations => 'Integrasi';

  @override
  String get integrationsTitle => 'Integrasi';

  @override
  String get integrationsSubtitle =>
      'Webhook, feed, dan status koneksi layanan eksternal.';

  @override
  String get sectionGithubWebhook => 'Webhook GitHub';

  @override
  String githubWebhookActive(String route) {
    return 'Aktif di $route';
  }

  @override
  String githubWebhookInactive(String env) {
    return 'Belum aktif — set env $env (minimal 16 karakter) lalu restart daemon.';
  }

  @override
  String get sectionWebhooksIn => 'Webhook inbound';

  @override
  String get webhooksInEmpty =>
      'Belum ada webhook inbound. Konfigurasi di data/webhooks_in.json atau lewat dokumen 05 §3c.';

  @override
  String webhookInTarget(String target) {
    return 'Target: $target';
  }

  @override
  String webhookInSecret(String masked) {
    return 'Secret: $masked';
  }

  @override
  String get sectionFeeds => 'Feed pantauan';

  @override
  String get feedsEmpty => 'Belum ada feed pantauan. Tambahkan URL RSS/Atom.';

  @override
  String get feedUrlLabel => 'URL feed RSS/Atom';

  @override
  String get feedAdd => 'Tambah';

  @override
  String get feedCheckNow => 'Cek sekarang';

  @override
  String feedCheckResult(int count) {
    return '$count item baru';
  }

  @override
  String get feedCheckNoNew => 'Tidak ada item baru';

  @override
  String get feedAdded => 'Feed ditambahkan';

  @override
  String feedAddFailed(String error) {
    return 'Gagal tambah feed: $error';
  }

  @override
  String get feedDeleted => 'Feed dihapus';

  @override
  String feedDeleteFailed(String error) {
    return 'Gagal hapus feed: $error';
  }

  @override
  String feedCheckFailed(String error) {
    return 'Gagal cek feed: $error';
  }

  @override
  String get deleteFeedTitle => 'Hapus feed?';

  @override
  String deleteFeedBody(String url) {
    return 'Hapus $url dari daftar pantauan?';
  }

  @override
  String get feedCheckRunning => 'Mengecek…';

  @override
  String get digestCardTitle => 'Digest harian';

  @override
  String get digestEmpty => 'Digest belum tersedia.';

  @override
  String digestLoadFailed(String error) {
    return 'Digest gagal dimuat: $error';
  }

  @override
  String integrationsLoadFailed(String error) {
    return 'Gagal memuat integrasi: $error';
  }

  @override
  String get refreshLabel => 'Muat ulang';

  @override
  String get chatSearchTooltip => 'Cari dalam percakapan';

  @override
  String get chatSearchHint => 'Cari pesan…';

  @override
  String get chatSearchNoResults => 'tidak ada hasil';

  @override
  String chatSearchResults(int count) {
    return '$count cocok';
  }

  @override
  String get chatSearchClose => 'Tutup pencarian';

  @override
  String get providerWizardTitleAdd => 'Tambah Provider AI';

  @override
  String providerWizardTitleEdit(String id) {
    return 'Ubah provider $id';
  }

  @override
  String get providerWizardStepService => 'Langkah 1 — pilih layanan AI';

  @override
  String get providerWizardStepDetail => 'Langkah 2 — isi detail koneksi';

  @override
  String get providerWizardServiceHelp =>
      'Pilih layanan yang kamu pakai. Alamat resmi dan model default akan terisi otomatis.';

  @override
  String get providerWizardCustom => 'Lainnya / Custom';

  @override
  String get providerWizardOllamaLocal => 'Ollama (lokal)';

  @override
  String get providerWizardTypeLabel => 'Tipe provider';

  @override
  String get providerWizardTypeHelp =>
      'Tipe bawaan: openai_compat, anthropic, gemini, ollama_native, mock, dll.';

  @override
  String get providerWizardNameLabel => 'Nama provider';

  @override
  String get providerWizardNameHelp =>
      'Huruf kecil, angka, dan dash. Contoh: openai-utama.';

  @override
  String get providerWizardNameInvalid =>
      'Nama tidak valid — gunakan huruf kecil, angka, dash.';

  @override
  String get providerWizardBaseUrlLabel => 'Base URL';

  @override
  String get providerWizardBaseUrlHelp =>
      'Kosongkan untuk memakai alamat resmi layanan.';

  @override
  String providerWizardBaseUrlPreset(String url) {
    return 'Default preset: $url';
  }

  @override
  String get providerWizardModelLabel => 'Model';

  @override
  String get providerWizardModelHelp =>
      'Boleh dikosongkan untuk memakai model default; bisa diganti kapan saja.';

  @override
  String get providerWizardApiKeyLabel => 'API key';

  @override
  String get providerWizardApiKeyHelp =>
      'Disimpan aman di file env daemon (permission 600) — tidak pernah ditulis ke config.';

  @override
  String get providerWizardEditKeyHint =>
      'Biarkan kosong bila tidak ingin mengganti API key.';

  @override
  String get providerWizardToggleKey => 'Tampil/sembunyikan API key';

  @override
  String get providerWizardKeyRequired =>
      'API key wajib diisi untuk layanan ini.';

  @override
  String get providerWizardEnabled => 'Aktifkan provider';

  @override
  String get providerWizardTest => 'Test koneksi';

  @override
  String get providerWizardTesting => 'Menguji…';

  @override
  String providerWizardTestOk(int models) {
    return 'Koneksi berhasil ($models model ditemukan).';
  }

  @override
  String get providerWizardTestOkNoModels => 'Koneksi berhasil.';

  @override
  String get providerWizardTestFail => 'Koneksi gagal.';

  @override
  String get providerWizardRestartNote =>
      'Setelah disimpan, restart daemon agar provider aktif.';

  @override
  String get providerWizardSave => 'Simpan provider';

  @override
  String get providerWizardCancel => 'Batal';

  @override
  String get providerConfigSectionTitle =>
      'Konfigurasi Provider (config/agent.yaml)';

  @override
  String get providerConfigAdd => 'Tambah Provider';

  @override
  String get providerConfigEmpty =>
      'Belum ada provider di config. Tambahkan untuk mulai.';

  @override
  String get providerConfigKeyOk => 'API key terpasang';

  @override
  String get providerConfigKeyMissing => 'API key belum di-set';

  @override
  String get providerConfigDefaultChip => 'default';

  @override
  String providerConfigDeleteConfirmTitle(String id) {
    return 'Hapus provider $id?';
  }

  @override
  String get providerConfigDeleteConfirmBody =>
      'Entry dihapus dari config. Riwayat revisi tersimpan dan dapat di-rollback.';

  @override
  String get providerConfigDelete => 'Hapus';

  @override
  String get providerConfigEditTooltip => 'Ubah provider';

  @override
  String get providerConfigDeleteTooltip => 'Hapus provider';

  @override
  String get providerSetDefaultTooltip => 'Jadikan provider default';

  @override
  String providerDefaultSetOk(String id) {
    return '$id sekarang jadi provider default.';
  }

  @override
  String providerDefaultSetRestart(String id) {
    return '$id tersimpan sebagai provider default. Restart daemon agar aktif.';
  }

  @override
  String providerDefaultSetFailed(String error) {
    return 'Gagal mengatur provider default: $error';
  }

  @override
  String get providerRevisionsTitle => 'Riwayat revisi config';

  @override
  String get providerRevisionsEmpty => 'Belum ada revisi config.';

  @override
  String get providerRollbackTooltip => 'Rollback ke revisi ini';

  @override
  String providerRollbackConfirmTitle(int rev) {
    return 'Rollback ke revisi r$rev?';
  }

  @override
  String get providerRollbackConfirmBody =>
      'Config akan kembali ke state revisi tersebut sebagai commit baru. Riwayat tetap tersimpan.';

  @override
  String get providerRollbackConfirmAction => 'Rollback';

  @override
  String providerRollbackOk(int rev, int newRev) {
    return 'Rollback ke r$rev berhasil (revisi baru r$newRev).';
  }

  @override
  String providerRollbackRestart(int rev) {
    return 'Rollback ke r$rev tersimpan. Restart daemon agar aktif.';
  }

  @override
  String providerRollbackFailed(String error) {
    return 'Rollback gagal: $error';
  }

  @override
  String providerFallbackBanner(String from, String to, String error) {
    return '$from gagal: $error — jawaban dari $to (fallback).';
  }

  @override
  String get pickProviderModelTitle => 'Pilih provider & model';

  @override
  String providerSwitched(String provider, String model) {
    return 'Provider/model diubah: $provider · $model';
  }

  @override
  String get actionChangeModel => 'Ganti model';

  @override
  String get actionChangeProvider => 'Ganti provider';

  @override
  String get actionDownloadModel => 'Download model';

  @override
  String pullConfirmTitle(String model) {
    return 'Download model $model?';
  }

  @override
  String get pullConfirmBody => 'Model akan diunduh ke Ollama lokal. Proses bisa memakan waktu dan kuota.';

  @override
  String get pullConfirmAction => 'Download';

  @override
  String pullOk(String model) {
    return 'Model $model berhasil diunduh.';
  }

  @override
  String pullFailed(String error) {
    return 'Download model gagal: $error';
  }

  @override
  String providerConfigSaved(String id, int rev) {
    return 'Provider $id tersimpan (revisi r$rev). Restart daemon agar aktif.';
  }

  @override
  String providerConfigDeleted(String id) {
    return 'Provider $id dihapus dari config. Restart daemon agar aktif.';
  }

  @override
  String get providerConfigLoadFailed =>
      'Gagal memuat config provider (daemon lama atau config tidak tersedia).';

  @override
  String get onboardingProviderTitle => 'Hubungkan provider AI';

  @override
  String get onboardingProviderBody =>
      'Tiko perlu satu provider AI untuk berpikir. Tambahkan API key (OpenAI, Anthropic, Gemini, Groq, dll.) atau pakai model lokal Ollama. Bisa dilewati dan diatur nanti di menu Providers.';

  @override
  String get onboardingProviderSetup => 'Setup provider sekarang';

  @override
  String get onboardingProviderSkip => 'Nanti saja';

  @override
  String get mcpWizardTitleAdd => 'Tambah server MCP';

  @override
  String mcpWizardTitleEdit(String id) {
    return 'Ubah server MCP $id';
  }

  @override
  String get mcpWizardHelp =>
      'Server MCP menambahkan tool eksternal ke Tiko. Pilih tipe: stdio (program lokal, mis. npx) atau http (endpoint remote). Secret yang Anda ketik disimpan di file env 0600, tidak pernah di file config.';

  @override
  String get mcpWizardTypeStdio => 'Lokal (stdio)';

  @override
  String get mcpWizardTypeHttp => 'Remote (HTTP)';

  @override
  String get mcpWizardIdLabel => 'Nama server';

  @override
  String get mcpWizardIdHelp =>
      'huruf kecil, angka, dash/underscore (maks. 32)';

  @override
  String get mcpWizardIdInvalid =>
      'Nama server wajib huruf kecil/angka/dash dan diawali huruf (maks. 32 karakter).';

  @override
  String get mcpWizardCommandLabel => 'Perintah (command)';

  @override
  String get mcpWizardCommandHelp =>
      'Executable yang di-spawn, mis. npx atau uvx';

  @override
  String get mcpWizardCommandRequired =>
      'Perintah (command) wajib diisi untuk server stdio.';

  @override
  String get mcpWizardArgsLabel => 'Argumen';

  @override
  String get mcpWizardArgsHelp => 'Argumen dipisah spasi';

  @override
  String get mcpWizardUrlLabel => 'URL endpoint MCP';

  @override
  String get mcpWizardUrlHelp => 'Harus HTTP/HTTPS';

  @override
  String get mcpWizardUrlInvalid =>
      'URL wajib berformat http(s):// yang valid.';

  @override
  String get mcpWizardAllowLabel => 'Allowlist tool';

  @override
  String get mcpWizardAllowHelp =>
      'Nama tool yang boleh dipakai, pisahkan dengan koma — wajib diisi';

  @override
  String get mcpWizardAllowRequired =>
      'Allowlist tool wajib diisi (minimal satu nama tool).';

  @override
  String get mcpWizardRiskLabel => 'Tingkat risiko';

  @override
  String get mcpWizardRiskHelp =>
      'Risiko minimal medium — menentukan wajib approval atau tidak';

  @override
  String get mcpWizardHeadersLabel => 'Header HTTP (opsional)';

  @override
  String get mcpWizardHeadersHelp =>
      'Satu per baris, format Nama: nilai. Nilai plaintext otomatis dipindah ke env file.';

  @override
  String get mcpWizardEnvLabel => 'Env var (opsional)';

  @override
  String get mcpWizardEnvHelp =>
      'Satu per baris, format NAMA: nilai. Nilai plaintext otomatis dipindah ke env file.';

  @override
  String get mcpWizardEnabled => 'Server aktif';

  @override
  String get mcpWizardRestartNote =>
      'Config tersimpan tervalidasi + versi (bisa di-rollback). Restart daemon agar server MCP dimuat.';

  @override
  String mcpConfigTitle(int count, int max) {
    return 'Server MCP — config ($count/$max)';
  }

  @override
  String get mcpConfigAdd => 'Tambah server';

  @override
  String get mcpConfigEmpty =>
      'Belum ada server MCP di config. Klik \"Tambah server\" untuk menambahkan tanpa edit file YAML.';

  @override
  String get mcpConfigLoadFailed =>
      'Gagal memuat config MCP (daemon lama atau config tidak tersedia).';

  @override
  String mcpConfigSaved(String id, int rev) {
    return 'Server MCP $id tersimpan (revisi r$rev). Restart daemon agar dimuat.';
  }

  @override
  String mcpConfigSaveFailed(String error) {
    return 'Gagal menyimpan: $error';
  }

  @override
  String mcpConfigDeleteTitle(String id) {
    return 'Hapus server MCP $id?';
  }

  @override
  String mcpConfigDeleteBody(String id) {
    return 'Entry dihapus dari config. Riwayat revisi tersimpan dan dapat di-rollback.';
  }

  @override
  String get mcpConfigDeleteAction => 'Hapus';

  @override
  String mcpConfigDeleted(String id) {
    return 'Server MCP $id dihapus dari config. Restart daemon agar berlaku.';
  }

  @override
  String mcpConfigToggled(String id, String state) {
    return 'Server MCP $id $state. Restart daemon agar berlaku.';
  }

  @override
  String get mcpConfigEdit => 'Ubah server MCP';

  @override
  String mcpToolsLoaded(int count) {
    return '$count tool dimuat';
  }

  @override
  String mcpAllowSummary(int count) {
    return 'allow $count tool';
  }

  @override
  String get toolsToggleHint => 'Saklar aktif/nonaktif langsung berlaku';

  @override
  String toolToggled(String name, String state) {
    return 'Tool $name $state.';
  }

  @override
  String toolToggleFailed(String error) {
    return 'Gagal mengubah tool: $error';
  }

  @override
  String get stateOn => 'diaktifkan';

  @override
  String get stateOff => 'dinonaktifkan';

  @override
  String get channelsSetupEditableBody =>
      'Klik ikon konfigurasi pada channel untuk mengisi kredensial — tersimpan aman di daemon (gateway.env, izin 0600) dan aktif setelah restart.';

  @override
  String get channelConfigure => 'Konfigurasi kredensial channel';

  @override
  String channelEnvProgress(int set, int total) {
    return '$set/$total kredensial terisi';
  }

  @override
  String channelEnvSetName(String name) {
    return '$name terisi';
  }

  @override
  String channelEnvSetUnsetName(String name) {
    return '$name belum diisi';
  }

  @override
  String channelEnvTitle(String channel) {
    return 'Kredensial channel $channel';
  }

  @override
  String get channelEnvHelp =>
      'Isi variabel yang dibutuhkan channel ini. Kosongkan yang tidak ingin diubah — nilai tersimpan di daemon dan tidak pernah dikirim balik ke aplikasi.';

  @override
  String get channelEnvAlreadySet => 'Sudah diisi di daemon';

  @override
  String get channelEnvNothingToSave => 'Tidak ada nilai baru untuk disimpan';

  @override
  String channelEnvSaveFailed(String error) {
    return 'Gagal menyimpan: $error';
  }

  @override
  String channelEnvSaved(String channel) {
    return 'Kredensial $channel tersimpan. Restart daemon agar aktif.';
  }

  @override
  String get channelEnvSave => 'Simpan';

  @override
  String get backupTitle => 'Backup & export';

  @override
  String get backupHelp =>
      'Buat snapshot pengaturan (config YAML + riwayat revisi + daftar env channel) ke folder data daemon.';

  @override
  String get backupButton => 'Buat backup sekarang';

  @override
  String backupCreated(String path) {
    return 'Backup dibuat: $path';
  }

  @override
  String backupFailed(String error) {
    return 'Backup gagal: $error';
  }

  @override
  String backupListTitle(int count) {
    return 'Backup tersedia ($count)';
  }

  @override
  String get backupExcludedNote => 'Nilai secret tidak ikut disimpan';

  @override
  String get providerReloadTooltip => 'Muat ulang provider tanpa restart';

  @override
  String providerReloaded(int count) {
    return '$count provider aktif tanpa restart';
  }

  @override
  String providerReloadFailed(String error) {
    return 'Hot-reload gagal: $error';
  }

  @override
  String providerConfigSavedHot(String id) {
    return 'Provider $id tersimpan dan langsung aktif';
  }

  @override
  String providerConfigDeletedHot(String id) {
    return 'Provider $id dihapus dan langsung diterapkan';
  }

  @override
  String get navRouteTeams => 'Tim bot';

  @override
  String get navRouteResearch => 'Riset';

  @override
  String get researchTitle => 'Riset otomatis';

  @override
  String researchSubtitle(int count) {
    return '$count run tercatat';
  }

  @override
  String get researchEmpty => 'Belum ada run riset. Mulai riset pertama Anda.';

  @override
  String get researchEmptyLoading => 'Memuat run riset…';

  @override
  String get researchStartTitle => 'Mulai riset baru';

  @override
  String get researchStartButton => 'Mulai riset';

  @override
  String get researchQuestionLabel => 'Pertanyaan riset';

  @override
  String get researchQuestionHint =>
      'mis. Bandingkan provider AI termurah untuk chatbot CS';

  @override
  String get researchConcurrencyLabel => 'Paralelisme (1–4)';

  @override
  String researchStarted(String runId) {
    return 'Riset dimulai: $runId';
  }

  @override
  String researchStartFailed(String error) {
    return 'Gagal memulai riset: $error';
  }

  @override
  String researchDetailTitle(String runId) {
    return 'Detail run $runId';
  }

  @override
  String get researchNoReport => 'Laporan belum tersedia untuk run ini.';

  @override
  String researchRunStats(int tokens, int toolCalls) {
    return '$tokens token · $toolCalls pemanggilan tool';
  }

  @override
  String get teamsTitle => 'Tim bot';

  @override
  String teamsSubtitle(int count) {
    return '$count tim terdaftar';
  }

  @override
  String get teamsEmpty => 'Belum ada tim bot. Buat tim pertama Anda.';

  @override
  String get teamsEmptyLoading => 'Memuat tim bot…';

  @override
  String get teamsCreateTitle => 'Buat tim baru';

  @override
  String teamsEditTitle(String id) {
    return 'Edit tim $id';
  }

  @override
  String get teamsCreateButton => 'Buat tim';

  @override
  String get teamsIdLabel => 'ID tim (huruf kecil, angka, -)';

  @override
  String get teamsNameLabel => 'Nama tim';

  @override
  String get teamsDescriptionLabel => 'Deskripsi';

  @override
  String get teamsMembersLabel => 'Anggota — satu per baris: id: prompt';

  @override
  String teamsMemberCount(int count) {
    return '$count anggota';
  }

  @override
  String teamsRunTitle(String name) {
    return 'Jalankan tim $name';
  }

  @override
  String get teamsGoalLabel => 'Tujuan/goal tim';

  @override
  String get teamsVerifyLabel => 'Perintah verifikasi (opsional)';

  @override
  String get teamsConcurrencyLabel => 'Paralelisme (1–8)';

  @override
  String get teamsRunButton => 'Jalankan';

  @override
  String teamsRunStarted(String runId) {
    return 'Run tim dimulai: $runId';
  }

  @override
  String teamsRunFailed(String error) {
    return 'Gagal menjalankan tim: $error';
  }

  @override
  String teamsDeleteTitle(String id) {
    return 'Hapus tim $id?';
  }

  @override
  String teamsDeleteConfirm(String name) {
    return 'Tim \"$name\" akan dihapus permanen.';
  }

  @override
  String teamsDeleted(String id) {
    return 'Tim $id dihapus';
  }

  @override
  String teamsDeleteFailed(String id) {
    return 'Gagal menghapus tim $id';
  }

  @override
  String teamsSaved(String id) {
    return 'Tim $id tersimpan';
  }

  @override
  String teamsSaveFailed(String error) {
    return 'Gagal menyimpan tim: $error';
  }

  @override
  String get estopCardTitle => 'ESTOP darurat';

  @override
  String get estopEngaged => 'ESTOP AKTIF — turn baru dijeda';

  @override
  String get estopReleased => 'Runtime berjalan normal';

  @override
  String get estopEngageButton => 'Aktifkan ESTOP';

  @override
  String get estopReleaseButton => 'Lepaskan ESTOP';

  @override
  String get estopEngageTitle => 'Aktifkan ESTOP?';

  @override
  String get estopReleaseTitle => 'Lepaskan ESTOP?';

  @override
  String get estopReleaseConfirm =>
      'Runtime akan menerima turn baru kembali. Turn yang sedang berjalan tidak pernah dibunuh.';

  @override
  String get estopReasonHint => 'Alasan (opsional)';

  @override
  String estopReasonLabel(String reason) {
    return 'Alasan: $reason';
  }

  @override
  String get estopEngagedAtLabel => 'Diaktifkan pada';

  @override
  String get estopToggled => 'Status ESTOP diperbarui';

  @override
  String get estopToggleFailed => 'Gagal memperbarui ESTOP';

  @override
  String get insightsCardTitle => 'Insight pemakaian';

  @override
  String insightsDaysLabel(int days) {
    return '$days hari';
  }

  @override
  String get insightsNoData => 'Belum ada data pemakaian.';

  @override
  String insightsOverviewLine(
    int turns,
    int tokens,
    int toolCalls,
    String cost,
  ) {
    return '$turns turn · $tokens token · $toolCalls tool call · \$\$$cost';
  }

  @override
  String insightsSuccessRateLine(String rate) {
    return 'Tingkat sukses: $rate%';
  }

  @override
  String get insightsTopModelsTitle => 'Model teratas';

  @override
  String insightsModelTokensLine(int tokens) {
    return '$tokens token';
  }

  @override
  String get surfaceCatalogsTitle => 'Katalog komponen A2UI';

  @override
  String surfaceCatalogComponents(int count) {
    return '$count komponen diizinkan';
  }

  @override
  String get compactSessionAction => 'Compact (ringkas konteks)';

  @override
  String compactSessionDone(String message) {
    return 'Kompaksi selesai: $message';
  }

  @override
  String compactSessionFailed(String error) {
    return 'Gagal kompaksi: $error';
  }

  @override
  String get slashHelpTooltip => 'Perintah slash yang tersedia';

  @override
  String get slashHelpTitle => 'Perintah slash';

  @override
  String get slashHelpIntro =>
      'Ketik perintah berikut langsung di kolom chat — diproses internal runtime.';

  @override
  String get slashHelpBtw => 'Tanya sekilas tanpa mengganggu sesi aktif.';

  @override
  String get slashHelpCompact => 'Ringkas konteks sesi untuk hemat token.';

  @override
  String get slashHelpPlan => 'Susun rencana kerja untuk sebuah tugas.';

  @override
  String get slashHelpInsights => 'Laporan pemakaian (hari, default 30).';

  @override
  String get slashHelpPause => 'Hentikan sementara turn baru (ESTOP).';

  @override
  String get slashHelpResume => 'Lanjutkan runtime setelah pause.';

  @override
  String get slashHelpFast => 'Ganti ke provider cepat.';

  @override
  String get slashHelpReasoning => 'Atur mode reasoning.';

  @override
  String get slashHelpFeedback => 'Beri feedback turn terakhir.';

  @override
  String get editAction => 'Edit';

  @override
  String get backupRestoreButton => 'Restore';

  @override
  String get backupRestoreTitle => 'Restore config dari backup';

  @override
  String get backupRestoreEmpty =>
      'Belum ada backup tersimpan. Buat backup terlebih dahulu.';

  @override
  String backupRestored(String name, String revision) {
    return 'Config direstore dari $name (revisi $revision)';
  }

  @override
  String backupRestoreListFailed(String error) {
    return 'Gagal memuat daftar backup: $error';
  }

  @override
  String get backupRestoreNote =>
      'Restore menimpa config YAML; secret env tidak berubah';

  @override
  String get backupDataButton => 'Backup data';

  @override
  String backupDataLabel(Object name) {
    return '$name (data)';
  }

  @override
  String get backupRestoreSectionsHint =>
      'Pilih section yang direstore (kosong = semua):';

  @override
  String get backupDownloadTooltip => 'Unduh snapshot ke perangkat';

  @override
  String backupDownloaded(String path) {
    return 'Snapshot diunduh: $path';
  }

  @override
  String backupDownloadFailed(String error) {
    return 'Unduh snapshot gagal: $error';
  }

  @override
  String get a2uiSurfaceManage => 'Kelola';

  @override
  String get a2uiDeleteSurfaceTitle => 'Hapus surface?';

  @override
  String a2uiDeleteSurfaceBody(String id) {
    return '$id akan dihapus dari halaman ini.';
  }

  @override
  String get fileCopied => 'File tersalin';

  @override
  String get artifactTabPreview => 'Preview';

  @override
  String get artifactTabCode => 'Code';

  @override
  String get artifactTabDiff => 'Diff';

  @override
  String get artifactBinaryPreview =>
      '(File biner — pratinjau teks tidak tersedia)';

  @override
  String get artifactImageNotLoaded => '(Gambar belum termuat...)';

  @override
  String get artifactTruncated => '… (terpotong di batas server)';

  @override
  String get artifactNoBakVersion =>
      'Tidak ada versi `.bak` untuk dibandingkan.';

  @override
  String get artifactDiffTruncated => '… diff terpotong di batas server';

  @override
  String deliveryStateLabel(String state) {
    return 'delivery $state';
  }

  @override
  String get runNow => 'Jalankan sekarang';

  @override
  String noteNotFound(String path) {
    return 'Catatan tidak ditemukan: $path';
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
  String get retentionPolicyTitle => 'Kebijakan retensi (anti-churn)';

  @override
  String get resetAll => 'Reset semua';

  @override
  String get unavailableLegacyDaemon => 'Belum tersedia (daemon lama?)';

  @override
  String get scan => 'Scan';

  @override
  String get workOn => 'Kerjakan';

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
    return 'Izin tools — $slug';
  }

  @override
  String get skillsToolPermissions => 'Izin tools';

  @override
  String get edit => 'Edit';

  @override
  String get skillsNoCustomPermissions =>
      'Tidak ada izin tools khusus — skill memakai tool yang tersedia umum.';

  @override
  String smartHomeCapabilities(String capabilities) {
    return 'kapabilitas: $capabilities';
  }

  @override
  String get toolHookDeleteTitle => 'Hapus tool hook?';

  @override
  String toolHookDeleteBody(int index) {
    return 'Aturan tool hook #$index akan dihapus permanen.';
  }

  @override
  String toolHookDeleted(int index) {
    return 'Tool hook #$index dihapus';
  }

  @override
  String toolHookDeleteFailed(int index, String error) {
    return 'Gagal hapus tool hook #$index: $error';
  }

  @override
  String toolHookSaveFailed(String error) {
    return 'Gagal simpan tool hook: $error';
  }

  @override
  String get toolHookEmpty => 'Belum ada tool hook';

  @override
  String get hookPhasePre => 'Pre';

  @override
  String get hookPhasePost => 'Post';

  @override
  String urlCopied(String url) {
    return 'URL disalin: $url';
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
    return 'Tool hook $tool ditambahkan';
  }

  @override
  String toolHookUpdated(int index) {
    return 'Tool hook #$index diperbarui';
  }

  @override
  String get toolHookAddTitle => 'Tambah tool hook';

  @override
  String toolHookEditTitle(String tool) {
    return 'Ubah tool hook $tool';
  }

  @override
  String get toolHookToolLabel => 'Tool';

  @override
  String get toolHookToolHint => 'shell, execute_code, atau *';

  @override
  String get toolHookScriptPathLabel => 'Path script';

  @override
  String get toolHookScriptPathHint => 'hooks/deny-rm.sh';

  @override
  String get toolHookScriptPathHelper =>
      'Path relatif workspace, tanpa ../ atau ~';

  @override
  String get toolHookTimeoutLabel => 'Timeout (detik)';

  @override
  String get toolHookEnvLabel => 'Env (opsional)';

  @override
  String get toolHookEnvHint => 'MODE=strict';

  @override
  String get toolHookEmptyDescription =>
      'Aturan pre/post hook menjalankan script sebelum/sesudah tool dipakai — mis. blokir `rm -rf` di fase pre (exit 2).';

  @override
  String get toolHookErrToolRequired =>
      'Nama tool wajib diisi (atau * untuk semua)';

  @override
  String get toolHookErrScriptRequired => 'Path script wajib diisi';

  @override
  String get toolHookErrScriptRelative =>
      'Script harus path relatif workspace (tanpa ../ ~)';

  @override
  String get toolHookErrTimeout => 'Timeout 1-120 detik';

  @override
  String get toolHookErrEnvFormat => 'Env harus format KEY=VALUE per baris';

  @override
  String get toolHookPreBehavior =>
      'Exit 2 = tool call ditolak; error lain fail-open.';

  @override
  String get toolHookPostBehavior =>
      'Observasional — tidak mengubah hasil tool.';

  @override
  String a2uiSurfaceHeader(int count) {
    return 'UI dinamis agent (A2UI) · $count surface';
  }

  @override
  String get a2uiSurfaceRefreshTooltip => 'Muat ulang surface A2UI';

  @override
  String get artifactDownloadTooltip => 'Unduh file';

  @override
  String get artifactPublishTooltip => 'Publikasikan artifact (share)';

  @override
  String auditEntryError(Object error) {
    return 'error: $error';
  }

  @override
  String get missionActionFailed => 'Aksi gagal — lihat log daemon';

  @override
  String missionAutopilotStatus(
    String state,
    String scans,
    String proposed,
    String skipped,
  ) {
    return 'Autopilot: $state — scan $scans, usul $proposed, lewati $skipped';
  }

  @override
  String get missionAutopilotInactive => 'nonaktif';

  @override
  String get missionAutopilotPaused => 'dijeda';

  @override
  String get missionAutopilotActive => 'aktif';

  @override
  String get missionResume => 'Lanjut';

  @override
  String get missionPause => 'Jeda';

  @override
  String get missionAutopilotResumedToast => 'Autopilot dilanjutkan';

  @override
  String get missionAutopilotPausedToast => 'Autopilot dijeda';

  @override
  String get retentionPolicyResetToast => 'Kebijakan retensi direset';

  @override
  String get retentionEmpty =>
      'Tidak ada entri — belum ada sinyal yang dibatasi.';

  @override
  String retentionEntryAdded(String key, String added) {
    return '$key — ditambahkan $added';
  }

  @override
  String get retentionEntryEscalated => ' (tereskalasi)';

  @override
  String get retentionResetEntryTooltip => 'Reset entri ini';

  @override
  String get retentionEntryResetToast => 'Entri direset';

  @override
  String get missionCardsTitle => 'Kartu misi';

  @override
  String get missionBoardNoSnapshot => 'Belum ada snapshot — tekan muat ulang.';

  @override
  String get missionBoardNoCards =>
      'Belum ada kartu misi. Jalankan scan atau aktifkan autopilot.';

  @override
  String get missionExecuteToast => 'Eksekusi misi dimulai — pantau di kartu';

  @override
  String get missionTitlePrefix => 'Misi: ';

  @override
  String get skillsToolNameFieldLabel => 'Nama tool (pisahkan dengan koma)';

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
  String get highContrastTitle => 'Kontras tinggi';

  @override
  String get highContrastSubtitle =>
      'Perkuat border dan teks sekunder untuk keterbacaan';

  @override
  String get uiuxPaletteHint => 'Command palette (Ctrl+K / Cmd+K)';

  @override
  String get uiuxStudioOpen => 'Buka Studio UI';

  @override
  String get uiuxStudioTitle => 'Studio UI';

  @override
  String get uiuxStudioSubtitle =>
      'Galeri token tema & komponen, plus kepadatan tampilan';

  @override
  String get uiuxDensityTitle => 'Kepadatan tampilan';

  @override
  String get uiuxDensityComfortable => 'Nyaman';

  @override
  String get uiuxDensityCompact => 'Padat';

  @override
  String get uiuxDensityHint =>
      'Padat memperkecil ukuran kontrol untuk workspace yang rapat.';

  @override
  String get uiuxSectionTokens => 'Warna & token';

  @override
  String get uiuxSectionTypography => 'Tipografi';

  @override
  String get uiuxSectionComponents => 'Komponen';

  @override
  String get uiuxSectionBehavior => 'Perilaku';

  @override
  String uiuxAlwaysAllowSession(String tool) {
    return 'Selalu izinkan \"$tool\" di sesi ini';
  }

  @override
  String uiuxSessionAllowApplied(String tool) {
    return '\"$tool\" otomatis disetujui untuk sesi ini';
  }

  @override
  String get uiuxApprovalKeysHint =>
      'Keyboard: Y setujui · N tolak (request teratas)';

  @override
  String get swarmBoardTitle => 'Papan Swarm';

  @override
  String swarmBoardSubtitle(int count) {
    return '$count run tercatat';
  }

  @override
  String get swarmBoardEmpty =>
      'Belum ada run swarm. Jalankan tim bot untuk memulai.';

  @override
  String get swarmBoardEmptyLoading => 'Memuat papan swarm…';

  @override
  String swarmBoardNodeCount(int count) {
    return '$count node';
  }

  @override
  String get mcpMarketTitle => 'MCP Marketplace';

  @override
  String get mcpMarketSubtitle =>
      'Cari dan pasang server MCP dari registry resmi';

  @override
  String get mcpMarketSearchLabel => 'Kata kunci pencarian';

  @override
  String get mcpMarketSearchButton => 'Cari';

  @override
  String get mcpMarketEmpty => 'Cari server MCP untuk memulai.';

  @override
  String get mcpMarketNoResult => 'Tidak ada server MCP yang cocok.';

  @override
  String get mcpMarketPreviewShort => 'Preview';

  @override
  String mcpMarketPreviewTitle(String name) {
    return 'Preview $name';
  }

  @override
  String get mcpMarketAllowLabel => 'Allowlist tool (dipisah koma, wajib)';

  @override
  String get mcpMarketRiskLabel => 'Level risiko';

  @override
  String get mcpMarketPreviewButton => 'Preview config';

  @override
  String get mcpMarketAllowRequired => 'Allowlist tool wajib diisi.';

  @override
  String mcpMarketPreviewFailed(String error) {
    return 'Preview gagal: $error';
  }

  @override
  String mcpMarketInstallTitle(String id) {
    return 'Pasang $id';
  }

  @override
  String get mcpMarketInstallButton => 'Pasang';

  @override
  String mcpMarketInstalled(String id) {
    return 'Server $id dipasang.';
  }

  @override
  String mcpMarketInstallFailed(String id, String error) {
    return 'Gagal memasang $id: $error';
  }

  @override
  String get navRouteSwarm => 'Papan Swarm';

  @override
  String get navRouteMcpMarketplace => 'Marketplace MCP';

  @override
  String get plansSectionTitle => 'Rencana menunggu persetujuan';

  @override
  String get plansEmpty => 'Tidak ada rencana yang menunggu persetujuan.';

  @override
  String get planApprove => 'Setujui rencana';

  @override
  String get planReject => 'Tolak rencana';

  @override
  String planStale(String id) {
    return 'Rencana $id tidak ditemukan atau sudah diputuskan.';
  }

  @override
  String planDecisionFailed(String error) {
    return 'Gagal mengirim keputusan rencana: $error';
  }

  @override
  String get autonomyCardTitle => 'Status otonomi';

  @override
  String get autonomyProfileLabel => 'Profil';

  @override
  String get autonomyGodmodeLabel => 'Godmode';

  @override
  String get autonomyPermissionModeLabel => 'Mode izin';

  @override
  String get autonomyReportChannelLabel => 'Kanal laporan';

  @override
  String get autonomyActive => 'aktif';

  @override
  String get autonomyOff => 'off';

  @override
  String get missionReportsTitle => 'Laporan otonom terbaru';

  @override
  String missionReportItem(String at) {
    return 'Laporan otonom masuk pada $at';
  }

  @override
  String get onboardingFirstMessage => 'Kirim pesan pertama';

  @override
  String get onboardingIntroPrompt =>
      'Halo! Perkenalkan dirimu dan jelaskan singkat apa yang bisa kamu lakukan untuk saya.';

  @override
  String get onboardingProviderDemo =>
      'Lewati — coba tanpa API key (mode demo)';

  @override
  String get starterDemoNoKey =>
      'Jalankan mode demo tanpa API key — tunjukkan contoh apa yang bisa kamu lakukan.';

  @override
  String get starterWebPrompt =>
      'Cari berita AI terbaru di web, lalu rangkum dalam 5 poin.';

  @override
  String get starterMemoryPrompt =>
      'Apa yang kamu ingat dari percakapan kita sebelumnya?';

  @override
  String get starterSchedulePrompt =>
      'Buatkan pengingat harian jam 09.00 untuk cek email.';

  @override
  String get starterCapabilitiesPrompt =>
      'Apa saja yang bisa kamu lakukan? Sebutkan 5 contoh singkat.';

  @override
  String get attachWorkspaceTitle => 'Lampirkan file dari workspace';

  @override
  String get attachWorkspaceHint =>
      'Ketik awalan path untuk mencari, lalu pilih file (disisipkan sebagai @file:)';

  @override
  String get attachWorkspaceEmpty => 'Tidak ada file yang cocok';

  @override
  String get starterCardTitle => 'Mulai di sini';

  @override
  String get starterCardBody =>
      'Tiga langkah cepat: mulai chat, hubungkan provider AI, atau pelajari pintasan.';

  @override
  String get starterCardChat => 'Buka Chat';

  @override
  String get starterCardProvider => 'Hubungkan provider AI';

  @override
  String get starterCardHelp => 'Pintasan & bantuan';

  @override
  String get starterCardDismiss => 'Jangan tampilkan lagi';

  @override
  String get openLogs => 'Buka log';

  @override
  String get tooltipAutonomyProfile =>
      'Profil otonomi: autopilot menjalankan misi otomatis; off berarti setiap aksi berisiko butuh persetujuan Anda.';

  @override
  String get tooltipAutonomyGodmode =>
      'Godmode melewati persetujuan untuk semua tool — hanya untuk lingkungan terisolasi.';

  @override
  String get tooltipAutonomyPermissionMode =>
      'Mode izin efektif saat ini (auto/guided/ask/deny).';

  @override
  String get tooltipAutonomyReportChannel =>
      'Kanal tujuan laporan hasil misi otonom.';

  @override
  String get tooltipMissionReports =>
      'Hasil misi otonom terbaru; isi lengkap tersedia di halaman Events dan log.';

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
  String get taskAddTitle => 'Tambah tugas';

  @override
  String get taskTitle => 'Judul';

  @override
  String get taskAdded => 'Tugas ditambahkan';

  @override
  String get taskClaim => 'Klaim';

  @override
  String get taskClaimed => 'Tugas diklaim';

  @override
  String get taskCompleteTitle => 'Selesaikan tugas';

  @override
  String get taskFailTitle => 'Tandai gagal';

  @override
  String get taskResultOptional => 'Hasil (opsional)';

  @override
  String get taskUpdated => 'Tugas diperbarui';

  @override
  String get taskDeleteTitle => 'Hapus tugas?';

  @override
  String get taskDeleteTooltip => 'Hapus tugas';

  @override
  String get taskDeleted => 'Tugas dihapus';

  @override
  String get navRouteGovernance => 'AI governance';

  @override
  String get governanceTitle => 'AI governance';

  @override
  String get governanceSubtitleEmpty => 'Belum ada snapshot governance.';

  @override
  String get governanceEmpty => 'Snapshot governance belum dimuat.';

  @override
  String governanceSubtitle(int risks, int incidents, int evaluations) {
    return '$risks risiko · $incidents insiden terbuka · $evaluations evaluasi';
  }

  @override
  String get governanceInitialize => 'Inisialisasi draft';

  @override
  String get governanceInitializeHint =>
      'Buat artifact draft tanpa menimpa data yang sudah ada.';

  @override
  String get governanceInitialized => 'Governance draft telah diinisialisasi.';

  @override
  String get governancePolicy => 'Policy draft';

  @override
  String governancePolicyLine(String compliance, String automated) {
    return 'Compliance: $compliance · automated deletion: $automated';
  }

  @override
  String get governanceMonitoringPartial =>
      'Monitoring produksi belum aktif; governance tetap draft.';

  @override
  String governanceEstop(String status) {
    return 'ESTOP: $status';
  }

  @override
  String get governanceRisks => 'Risk register';

  @override
  String governanceRiskSummary(int count, int high) {
    return '$count risiko · $high tinggi terbuka';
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
  String get governanceNoRisks => 'Belum ada risiko.';

  @override
  String get governanceSystems => 'System inventory';

  @override
  String governanceSystemSummary(int count) {
    return '$count sistem';
  }

  @override
  String governanceSystemLine(String riskTier, String status, String models) {
    return '$riskTier · $status · $models model';
  }

  @override
  String get governanceNoSystems => 'Belum ada sistem.';

  @override
  String get governanceIncidents => 'Insiden';

  @override
  String get governanceCreateIncident => 'Catat insiden';

  @override
  String get governanceResolveIncident => 'Selesaikan insiden';

  @override
  String get governanceNoIncidents => 'Belum ada insiden.';

  @override
  String get governanceType => 'Tipe';

  @override
  String get governanceSeverity => 'Severity';

  @override
  String get governanceSummaryLabel => 'Ringkasan';

  @override
  String get governanceActor => 'Actor';

  @override
  String get governanceEngageEstop => 'Aktifkan ESTOP';

  @override
  String get governanceResolution => 'Resolusi';

  @override
  String get governanceRequired => 'Field wajib diisi.';

  @override
  String get governanceIncidentCreated => 'Insiden berhasil dicatat.';

  @override
  String get governanceIncidentResolved => 'Insiden berhasil diselesaikan.';

  @override
  String get governanceEvaluations => 'Evaluasi';

  @override
  String get governanceRecordEvaluation => 'Catat evaluasi';

  @override
  String get governanceNoEvaluations => 'Belum ada evaluasi.';

  @override
  String get governanceSuite => 'Suite';

  @override
  String get governanceStatus => 'Status';

  @override
  String get governanceScore => 'Skor';

  @override
  String get governanceBaselineScore => 'Baseline skor';

  @override
  String get governanceNotes => 'Catatan';

  @override
  String get governanceInvalidNumber => 'Masukkan angka yang valid.';

  @override
  String governanceEvaluationLine(String score, String baseline) {
    return 'Skor $score/$baseline';
  }

  @override
  String get governanceEvaluationRecorded => 'Evaluasi berhasil dicatat.';

  @override
  String get voiceProviderCatalogTitle => 'Provider TTS daemon';

  @override
  String get voiceProviderCatalogHint =>
      'Provider aktif ditentukan oleh voice.tts_provider di config daemon; perubahan berlaku setelah restart.';

  @override
  String get voiceProviderUnavailable =>
      'Katalog TTS daemon tidak tersedia. Aktifkan voice.* atau gunakan TTS lokal.';

  @override
  String get navRouteDeviceAuth => 'Autentikasi perangkat';

  @override
  String get deviceAuthTitle => 'Autentikasi perangkat';

  @override
  String get deviceAuthSubtitle =>
      'Verifikasi kepemilikan key privat perangkat (proof-of-possession).';

  @override
  String get deviceAuthHint =>
      'GUI tidak mengekstrak key privat. Buat signature nonce di luar Flutter dengan key klien, lalu tempel signature base64 di sini.';

  @override
  String get deviceAuthDeviceId => 'ID perangkat';

  @override
  String get deviceAuthRequestChallenge => 'Minta challenge';

  @override
  String get deviceAuthNonce => 'Nonce';

  @override
  String get deviceAuthExpires => 'Kedaluwarsa';

  @override
  String get deviceAuthSignature => 'Signature base64';

  @override
  String get deviceAuthVerify => 'Verifikasi proof';

  @override
  String get deviceAuthSuccess =>
      'Proof diterima. Token sesi hanya disimpan di memori halaman ini.';

  @override
  String get deviceAuthToken => 'Token sesi (jangan dibagikan)';

  @override
  String get deviceAuthCopyToken => 'Salin token';

  @override
  String get tlsMobileconfigDialogTitle => 'Unduh profil iOS klien?';

  @override
  String get tlsMobileconfigDialogWarning =>
      'Profil berisi root CA dan identitas klien (private key). Simpan file hanya di perangkat yang dipercaya.';

  @override
  String get tlsMobileconfigConfirm => 'Unduh profil';

  @override
  String get tlsMobileconfigButton => 'Profil iOS + sertifikat klien';

  @override
  String get tlsMobileconfigPreparing => 'Mempersiapkan...';

  @override
  String get tlsMobileconfigDownloadStarted => 'Unduhan profil iOS dimulai.';

  @override
  String get tlsMobileconfigSaved => 'Profil iOS disimpan.';

  @override
  String get tlsMobileconfigError =>
      'Gagal menerbitkan profil iOS. Periksa koneksi dan konfigurasi TLS.';

  @override
  String get smartHomeAutomationsTitle => 'Automasi perangkat';

  @override
  String get smartHomeAutomationsSubtitle => 'Aturan automasi perangkat';

  @override
  String get smartHomeAutomationsEmpty => 'Belum ada automasi perangkat.';

  @override
  String get smartHomeAutomationCreate => 'Tambah automasi';

  @override
  String get smartHomeAutomationEdit => 'Ubah automasi';

  @override
  String get smartHomeAutomationName => 'Nama aturan';

  @override
  String get smartHomeAutomationTrigger => 'Trigger';

  @override
  String get smartHomeAutomationAction => 'Aksi';

  @override
  String get smartHomeAutomationDevice => 'Perangkat';

  @override
  String get smartHomeAutomationCondition => 'Kondisi (JSON)';

  @override
  String get smartHomeAutomationConfig => 'Konfigurasi aksi (JSON)';

  @override
  String get smartHomeAutomationCron => 'Cron untuk trigger jadwal';

  @override
  String get smartHomeAutomationTimezone => 'Timezone';

  @override
  String get smartHomeAutomationEnabled => 'Aktif';

  @override
  String get smartHomeAutomationRun => 'Jalankan';

  @override
  String get smartHomeAutomationCreated => 'Automasi dibuat.';

  @override
  String get smartHomeAutomationUpdated => 'Automasi diperbarui.';

  @override
  String get smartHomeAutomationDeleted => 'Automasi dihapus.';

  @override
  String get smartHomeAutomationRunStarted => 'Automasi dijalankan.';

  @override
  String get smartHomeAutomationInvalidJson => 'JSON tidak valid.';

  @override
  String get smartHomeAutomationTriggerDevice => 'Perubahan perangkat';

  @override
  String get smartHomeAutomationTriggerSchedule => 'Jadwal cron';

  @override
  String get smartHomeAutomationActionNotify => 'Kirim pesan';

  @override
  String get smartHomeAutomationActionAi => 'Jalankan AI';

  @override
  String get smartHomeAutomationActionDevice => 'Kontrol perangkat';

  @override
  String get smartHomeAutomationRunsTitle => 'Riwayat run';

  @override
  String get smartHomeAutomationNoRuns => 'Belum ada run.';

  @override
  String get smartHomeDeviceDetails => 'Detail perangkat';

  @override
  String get smartHomeDeviceSettings => 'Pengaturan perintah';

  @override
  String get smartHomeDeviceTurnOn => 'Nyalakan';

  @override
  String get smartHomeDeviceTurnOff => 'Matikan';

  @override
  String get smartHomeDeviceNoQuickControl =>
      'Gunakan pengaturan perintah untuk perangkat ini.';

  @override
  String get smartHomeDeviceState => 'State';

  @override
  String get smartHomeRealtime => 'Real-time';

  @override
  String get smartHomeRealtimeConnected => 'Terhubung';

  @override
  String get smartHomeRealtimeReconnecting => 'Menyambung ulang';

  @override
  String get smartHomeAutomationFormHint =>
      'Condition dan command dapat diedit sebagai JSON. Placeholder device_id, state, dan event didukung di pesan/prompt.';

  @override
  String get smartHomeAutomationProvider => 'Provider';
}
