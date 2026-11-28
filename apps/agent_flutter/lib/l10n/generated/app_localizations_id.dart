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
}
