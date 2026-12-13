part of 'tiko_runtime.dart';

/// F17 (docs/15 §17) — mission executor: mengubah kartu misi di papan
/// Kanban menjadi pekerjaan nyata. Satu kartu misi (judul berawalan
/// [missionCardPrefix]) diklaim atomik dari backlog, dikerjakan sebagai
/// satu turn agen ber-tool penuh yang bounded, lalu kartu dimutasi ke
/// `done`/`failed` dengan ringkasan hasil yang jujur.
///
/// Konvensi repo:
/// - **Bounded:** satu kartu per panggilan, iterasi/wall-clock/token di-cap
///   ketat via `AgentConfig`.
/// - **Klaim atomik lintas proses:** [KanbanBoard.claim] gagal bila kartu
///   sudah diklaim proses lain — jujur dilaporkan, tidak pernah menimpa.
/// - **Never-raises:** semua kegagalan menjadi [MissionExecuteReport]
///   dengan `ok: false`/`success: false` + pesan; event `mission.executed`
///   dipancarkan untuk observability.
class MissionExecuteReport {
  const MissionExecuteReport({
    required this.ok,
    required this.success,
    this.error,
    this.cardId,
    this.title,
    this.summary,
    this.tokensUsed = 0,
    this.toolCallCount = 0,
  });

  /// false = eksekusi tidak berjalan (tak ada kartu, klaim gagal, dll).
  final bool ok;

  /// true = turn agen sukses dan kartu dimutasi ke `done`.
  final bool success;
  final String? error;
  final String? cardId;
  final String? title;
  final String? summary;
  final int tokensUsed;
  final int toolCallCount;

  Map<String, dynamic> toJson() => {
        'ok': ok,
        'success': success,
        if (error != null) 'error': error,
        if (cardId != null) 'card_id': cardId,
        if (title != null) 'title': title,
        if (summary != null) 'summary': summary,
        'tokens_used': tokensUsed,
        'tool_call_count': toolCallCount,
      };
}

String missionExecPrompt(String title, String detail) {
  return 'Kamu menjalankan satu misi otonom dari papan misi.\n\n'
      'Misi: $title\n'
      '${detail.isEmpty ? '' : 'Konteks: $detail\n\n'}'
      'Langkah:\n'
      '1. Pahami misi; periksa workspace seperlunya (baca, grep, list).\n'
      '2. Laksanakan perubahan yang diperlukan (patch/write) atau kerjakan '
      'investigasi bila misi bukan pekerjaan kode.\n'
      '3. Verifikasi hasil dengan tool verify_project atau perintah verifikasi '
      'yang relevan untuk proyek ini.\n'
      '4. Akhiri dengan ringkasan hasil 1-3 kalimat: apa yang dilakukan, '
      'bukti verifikasi, dan sisa risiko (jika ada).';
}

extension MissionExecutor on TikoRuntime {
  /// Pilih kartu misi: [cardId] eksplisit, atau kartu backlog misi terlama
  /// (FIFO berdasar updatedAt). Null bila tidak ada kandidat.
  Future<KanbanTask?> _pickMissionCard(String? cardId) async {
    final board = KanbanBoard(p.join(dataDir, 'kanban.json'));
    if (cardId != null && cardId.trim().isNotEmpty) {
      final tasks = await board.list();
      for (final t in tasks) {
        if (t.id == cardId.trim()) return t;
      }
      return null;
    }
    final backlog = (await board.list(state: KanbanState.backlog))
        .where((t) => t.title.startsWith(missionCardPrefix))
        .toList()
      ..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
    return backlog.isEmpty ? null : backlog.first;
  }

  /// Jalankan satu kartu misi end-to-end: klaim → turn agen ber-tool →
  /// mutasi kartu → event. Never-raises.
  Future<MissionExecuteReport> runMissionExecute({String? cardId}) async {
    final board = KanbanBoard(p.join(dataDir, 'kanban.json'));
    final KanbanTask? picked;
    try {
      picked = await _pickMissionCard(cardId);
    } catch (e) {
      return MissionExecuteReport(
        ok: false,
        success: false,
        error: 'gagal membaca papan misi: $e',
      );
    }
    if (picked == null) {
      final idTrim = cardId?.trim() ?? '';
      return MissionExecuteReport(
        ok: false,
        success: false,
        error: idTrim.isEmpty
            ? 'tidak ada kartu misi di backlog (scan dulu via mission_board '
                'action=scan)'
            : 'kartu "$idTrim" tidak dikenal',
      );
    }
    final claimed = await board.claim(picked.id, claimer: 'mission-executor');
    if (claimed == null) {
      return MissionExecuteReport(
        ok: false,
        success: false,
        error: 'kartu "${picked.title}" tidak bisa diklaim '
            '(sudah diambil atau bukan backlog)',
        cardId: picked.id,
        title: picked.title,
      );
    }
    events.emit('mission.executing', {
      'card_id': claimed.id,
      'title': claimed.title,
    });

    var tokens = 0;
    var toolCalls = 0;
    try {
      final run = await chatWithStatus(
        missionExecPrompt(
          claimed.title,
          claimed.result.isEmpty ? '' : claimed.result,
        ),
        sessionId: 'mission:exec:${claimed.id}',
        channel: 'mission',
        userKey: 'mission',
        internalCommand: true,
        configOverride: const AgentConfig(
          maxIterations: 12,
          maxToolCalls: 40,
          maxTokensPerTask: 30000,
          maxWallClockSec: 900,
        ),
      );
      tokens = run.tokensUsed;
      toolCalls = run.toolCallCount;
      final summary = run.text.trim().isEmpty
          ? '(tanpa ringkasan dari agen)'
          : _missionClamp(run.text.trim(), 500);
      if (run.success) {
        await board.complete(claimed.id, result: summary);
        events.emit('mission.executed', {
          'card_id': claimed.id,
          'title': claimed.title,
          'success': true,
        });
        // docs/60 — sinyal laporan otonom (host/webhook yang mendengarkan).
        events.emit('report.ready', {
          'source': 'mission',
          'card_id': claimed.id,
          'title': claimed.title,
          'success': true,
          'summary': summary,
        });
        return MissionExecuteReport(
          ok: true,
          success: true,
          cardId: claimed.id,
          title: claimed.title,
          summary: summary,
          tokensUsed: tokens,
          toolCallCount: toolCalls,
        );
      }
      final failTail = _missionClamp(
        'turn agen tidak sukses: ${run.text.trim().isEmpty ? '(kosong)' : run.text.trim()}',
        500,
      );
      await board.fail(claimed.id, result: failTail);
      events.emit('mission.executed', {
        'card_id': claimed.id,
        'title': claimed.title,
        'success': false,
      });
      // docs/60 — laporan kegagalan otonom tetap dilaporkan (jujur).
      events.emit('report.ready', {
        'source': 'mission',
        'card_id': claimed.id,
        'title': claimed.title,
        'success': false,
        'summary': failTail,
      });
      return MissionExecuteReport(
        ok: true,
        success: false,
        error: failTail,
        cardId: claimed.id,
        title: claimed.title,
        tokensUsed: tokens,
        toolCallCount: toolCalls,
      );
    } catch (e) {
      final failTail = _missionClamp('ekseksi misi gagal: $e', 500);
      try {
        await board.fail(claimed.id, result: failTail);
      } catch (_) {} // best-effort
      events.emit('mission.executed', {
        'card_id': claimed.id,
        'title': claimed.title,
        'success': false,
        'error': failTail,
      });
      // docs/60 — laporan kegagalan otonom tetap dilaporkan (jujur).
      events.emit('report.ready', {
        'source': 'mission',
        'card_id': claimed.id,
        'title': claimed.title,
        'success': false,
        'summary': failTail,
      });
      return MissionExecuteReport(
        ok: true,
        success: false,
        error: failTail,
        cardId: claimed.id,
        title: claimed.title,
        tokensUsed: tokens,
        toolCallCount: toolCalls,
      );
    }
  }
}
