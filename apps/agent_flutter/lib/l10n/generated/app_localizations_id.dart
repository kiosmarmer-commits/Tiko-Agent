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
    return 'Gagal mengekspor sesi: $error';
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
  String get daemonVersion => 'Versi';

  @override
  String get daemonDefaultProvider => 'Provider default';

  @override
  String get daemonMemoryBackend => 'Backend memori';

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
}
