import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../agent_api_client.dart' show ChatAttachmentPayload;
import '../data/agent_repository.dart';
import '../data/api_error.dart';
import 'draft_store.dart';
import 'api_error_present.dart';

/// best-effort: derivasi id server MCP dari nama tool daemon
/// `mcp_<serverId>_<suffix>` (registry_mcp.dart memakai pola ini). Id server
/// dan nama tool sama-sama boleh mengandung underscore, jadi heuristik ini
/// mengambil segmen sampai underscore pertama — id yang mengandung
/// underscore bisa terpotong. Null bila nama bukan tool MCP (fail-open:
/// chip server tidak ditampilkan).
String? mcpServerIdFromToolName(String name) {
  if (!name.startsWith('mcp_')) return null;
  final rest = name.substring(4);
  final idx = rest.indexOf('_');
  if (idx <= 0) return null;
  return rest.substring(0, idx);
}

class ChatMessageVm {
  ChatMessageVm({required this.role, required this.text, DateTime? at})
    : at = at ?? DateTime.now();

  final String role; // user | assistant | system
  String text;
  final DateTime at;
}

class ConfirmRequest {
  ConfirmRequest({
    required this.id,
    required this.prompt,
    this.tool = '',
    this.risk = '',
    this.args = '',
  });
  final String id;
  final String prompt;

  /// R2 (paper 2512.00742): konteks approval — nama tool, level risiko,
  /// dan args dari event `approval.pending` yang dibawa frame `confirm`
  /// (`approval` field). Kosong bila transport tidak menyediakannya.
  final String tool;
  final String risk;
  final String args;
}

enum AgentActivityPhase {
  idle,
  submitting,
  processing,
  writing,
  tool,
  approval,
  stopping,
  complete,
  failed,
  cancelled,
}

/// Label user-facing yang dipakai ChatController. Karena controller berada
/// di luar widget tree (tanpa BuildContext), label diinjeksi dari lapisan UI
/// saat locale berubah; default memakai bahasa Indonesia (locale template).
class ChatLabels {
  ChatLabels({
    this.typing = 'Menulis…',
    this.composing = 'Menyusun…',
    this.turnStopped = '(turn dihentikan)',
    this.turnDone = '(selesai)',
    this.daemonNotStopped =
        'Daemon belum mengonfirmasi penghentian. Turn masih berjalan.',
    this.failedPrefix = 'Gagal',
    this.failedConnection =
        'Gagal: koneksi ditutup sebelum turn selesai.',
    String Function(Object error)? decideSendFailed,
    String Function(Object error)? uiActionSendFailed,
    String Function(Object error)? transcriptLoadFailed,
    String Function(String id, String state)? approvalState,
    String Function(String id)? approvalExpired,
    this.statusOnline = 'online',
    this.statusOffline = 'offline',
  })  : decideSendFailed = decideSendFailed ??
            ((error) => 'Gagal mengirim keputusan: $error'),
        uiActionSendFailed = uiActionSendFailed ??
            ((error) => 'Gagal mengirim aksi UI: $error'),
        transcriptLoadFailed = transcriptLoadFailed ??
            ((error) => 'Gagal memuat transcript sesi: $error'),
        approvalState = approvalState ??
            ((id, state) => 'Persetujuan $id: $state.'),
        approvalExpired = approvalExpired ??
            ((id) => 'Persetujuan $id tidak lagi pending atau sudah kedaluwarsa.');

  final String typing;
  final String composing;
  final String turnStopped;
  final String turnDone;
  final String daemonNotStopped;
  final String failedPrefix;
  final String failedConnection;
  final String Function(Object error) decideSendFailed;
  final String Function(Object error) uiActionSendFailed;
  final String Function(Object error) transcriptLoadFailed;
  final String Function(String id, String state) approvalState;
  final String Function(String id) approvalExpired;
  final String statusOnline;
  final String statusOffline;

  String failed(Object error) => '$failedPrefix: $error';
}

class ChatController extends ChangeNotifier {
  ChatController(this.repo, {this.sessionKey = 'flutter:default'});

  AgentRepository repo;
  String sessionKey;

  /// Label terlokalisasi; di-assign ulang oleh UI saat locale berubah.
  ChatLabels labels = ChatLabels();

  final messages = <Map<String, String>>[];
  bool busy = false;
  AgentActivityPhase activityPhase = AgentActivityPhase.idle;
  bool online = false;
  String? statusLabel;
  ConfirmRequest? pendingConfirm;
  bool useStreaming = true;

  /// C4 Chat-UX: status strip turn aktif — nama tool yang sedang dieksekusi
  /// (dari frame `chat.toolStart`) dan sinyal stop yang sudah dikirim.
  String? activeTool;
  final Map<String, String> _activeToolCalls = {};
  int _legacyToolCallId = 0;
  int get activeToolCount => _activeToolCalls.length;
  bool stopRequested = false;

  /// UI-UX (docs/109): waktu mulai tool aktif terakhir — sumber detik
  /// per-tool di strip (durasi ms hanya muncul setelah tool selesai; tanpa
  /// ini tool yang menggantung tidak bisa dibedakan dari yang normal).
  /// Map per callId mendukung tool paralel: chip menampilkan tool terbaru.
  final Map<String, DateTime> _toolCallSince = {};
  DateTime? get activeToolSince =>
      _toolCallSince.values.isEmpty ? null : _toolCallSince.values.last;

  /// Test-only: geser waktu mulai tool aktif — simulasi tool yang berjalan
  /// lama tanpa menunggu nyata di widget test.
  @visibleForTesting
  void debugAdjustToolSinceForTest(DateTime value) {
    for (final key in _toolCallSince.keys.toList()) {
      _toolCallSince[key] = value;
    }
  }

  /// UI-UX (docs/110): id server MCP dari tool aktif — dipakai strip untuk
  /// chip "server `<id>`" (data nyata dari nama frame `chat.toolStart`,
  /// bukan simulasi). Null bila tool aktif bukan MCP.
  String? get activeMcpServer =>
      activeTool == null ? null : mcpServerIdFromToolName(activeTool!);
  
    /// P2 (UX agent): waktu mulai turn aktif — sumber timer elapsed strip
    /// (tunggu ter-ukur terasa lebih pendek; Myers, CHI 1985).
    DateTime? busySince;
  
    /// P2 (UX agent): progres determinate opsional (k/N) dari frame
    /// `chat.toolProgress`; null = tidak diketahui (indikator tetap
    /// indeterminate — fail-open untuk daemon lama).
    int? activeProgressDone;
    int? activeProgressTotal;
  String? _activeSessionKey;

  /// LEARN-01: key sesi turn aktif (fallback ke [sessionKey]) — dipakai
  /// UI untuk feedback 👍/👎 tingkat turn.
  String get activeSessionKey => _activeSessionKey ?? sessionKey;

  /// C4 Chat-UX: trace tool turn terakhir (`chat.tool`) untuk ringkasan
  /// collapsible + kartu file otomatis; nama + durasi + status error.
  final List<Map<String, dynamic>> lastTurnTrace = [];
  
    /// P4 (UX agent): coalescing delta streaming — teks dibuffer lalu
    /// di-flush maksimal sekali per [deltaFlushInterval] (atau saat frame
    /// non-delta datang) supaya rebuild/re-parse markdown terjadi
    /// per-frame, bukan per-token.
    static const deltaFlushInterval = Duration(milliseconds: 50);
    final StringBuffer _deltaBuffer = StringBuffer();
    Timer? _deltaFlushTimer;

  /// Prompt terakhir yang gagal dikirim. UI menawarkan retry eksplisit;
  /// tidak ada replay otomatis karena request bisa saja sudah diterima daemon.
  String? retryText;
  List<ChatAttachmentPayload> retryAttachments = const [];

  /// Error provider terakhir yang memicu fallback (event `provider.fallback`
  /// dari daemon). Null berarti tidak ada banner error aktif di chat.
  Map<String, dynamic>? providerError;

  void dismissProviderError() {
    providerError = null;
    notifyListeners();
  }

  /// Akumulasi jawaban lama yang menunggu dititipkan sebagai varian turn
  /// (dari [regenerateLast]); ditulis ke pesan user (`variants`) saat
  /// jawaban baru selesai, dibuang saat turn gagal/dihentikan. Dibawa
  /// lintas regenerate karena pesan user lama ikut dibuang.
  List<String>? _pendingVariants;

  /// Draft composer per sesi (in-memory): teks yang sedang diketik tidak
  /// hilang saat pindah sesi/route. Bersih otomatis setelah pesan terkirim.
  final Map<String, String> drafts = {};

  /// Usage token turn terakhir (frame `chat.usage` dari daemon): total
  /// `tokens` + rincian `prompt`/`completion` bila tersedia. Null bila
  /// daemon tidak mengirim usage untuk turn tersebut.
  Map<String, int>? lastTurnUsage;

  /// Persistensi draft (opsional): dipasang host setelah storage siap.
  DraftStore? draftStore;

  /// Memicu penyimpanan draft tanpa notifyListeners — draft tidak dirender
  /// widget lain, jadi tiap ketikan tidak boleh memicu rebuild chat penuh.
  void notifyDraftsChanged() {
    unawaited(draftStore?.save(drafts));
  }

  /// C4: minta daemon menghentikan turn aktif (kooperatif via cancel token
  /// runtime). Tidak ada jaminan langsung; UI menampilkan "Menghentikan…"
  /// sampai frame akhir (done/error) datang.
  Future<void> stop() async {
    if (!busy || stopRequested) return;
    stopRequested = true;
    activityPhase = AgentActivityPhase.stopping;
    notifyListeners();
    try {
      final accepted = await repo.cancelTurn(_activeSessionKey ?? sessionKey);
      if (!accepted && busy) {
        _reportStopNotAccepted();
      }
    } catch (_) {
      if (busy) _reportStopNotAccepted();
    }
  }

  void _reportStopNotAccepted() {
    stopRequested = false;
    if (activityPhase == AgentActivityPhase.stopping) {
      activityPhase = _activeToolCalls.isEmpty
          ? AgentActivityPhase.processing
          : AgentActivityPhase.tool;
      activeTool = _activeToolCalls.isEmpty
          ? null
          : _activeToolCalls.values.last;
    }
    messages.add({
      'role': 'system',
      'text': labels.daemonNotStopped,
    });
    notifyListeners();
  }

  Future<void> checkOnline() async {
    online = await repo.health();
    if (online) {
      try {
        final s = await repo.status();
        final p = s['provider'];
        statusLabel = p != null
            ? '${labels.statusOnline} · $p'
            : labels.statusOnline;
      } catch (_) {
        statusLabel = labels.statusOnline;
      }
    } else {
      statusLabel = labels.statusOffline;
    }
    notifyListeners();
  }

    /// P4: antrikan teks delta; timer sekali-jalan di-flush saat frame
    /// non-delta berikutnya atau saat [deltaFlushInterval] habis.
    void _queueDelta(int aiIndex, String d) {
      _deltaBuffer.write(d);
      _deltaFlushTimer ??= Timer(deltaFlushInterval, () => _flushDelta(aiIndex));
    }
  
    /// P4: gabungkan seluruh buffer delta ke pesan AI [aiIndex]. Aman
    /// dipanggil kapan pun (no-op saat buffer kosong).
    void _flushDelta(int aiIndex) {
      _deltaFlushTimer?.cancel();
      _deltaFlushTimer = null;
      final d = _deltaBuffer.toString();
      _deltaBuffer.clear();
      if (d.isEmpty) return;
      if (aiIndex < 0 || aiIndex >= messages.length) return;
      final m = messages[aiIndex];
      final placeholder = m['pending'] == '1';
      final cur = m['text'] ?? '';
      m
        ..remove('pending')
        ..remove('error');
      m['text'] = placeholder ? d : '$cur$d';
      if (!stopRequested) activityPhase = AgentActivityPhase.writing;
      notifyListeners();
    }
  
  Future<void> send(
    String text, {
    String? sessionKey,
    List<ChatAttachmentPayload> attachments = const [],
  }) async {
    final sk = sessionKey ?? this.sessionKey;
    final t = text.trim();
    if (t.isEmpty || busy) return;
    busy = true; busySince = DateTime.now();
    _activeSessionKey = sk;
    activityPhase = AgentActivityPhase.submitting;
    // C2 Chat-UX: teks pesan user tetap murni prompt — lampiran dirender
    // terpisah dari `message['attachments']` (chip file / thumbnail gambar)
    // sehingga tidak ada ringkasan yang tertanam di teks (dan tidak ikut
    // terkirim ulang saat edit-resend/regenerate).
    // Gambar disimpan sebagai data URI agar bubble user menampilkan
    // pratinjau thumbnail, bukan hanya nama file.
    messages.add({
      'role': 'user',
      'text': t,
      'ts': DateTime.now().toIso8601String(),
      if (attachments.isNotEmpty)
        'attachments': jsonEncode([
          for (final a in attachments)
            {'name': a.name, 'mime': a.mime, 'data_base64': a.dataBase64},
        ]),
    });
    messages.add({
      'role': 'assistant',
      'text': '…',
      'pending': '1',
      'ts': DateTime.now().toIso8601String(),
    });
    notifyListeners();
    final aiIndex = messages.length - 1;
    activeTool = null;
    _activeToolCalls.clear();
    _toolCallSince.clear();
    stopRequested = false;
    lastTurnTrace.clear();
    lastTurnUsage = null;
    retryText = null;
    retryAttachments = const [];
    var failed = false;
    var receivedTerminalFrame = false;

    try {
      if (useStreaming) {
        await for (final ev in repo.streamChat(
          t,
          sessionKey: sk,
          attachments: attachments,
        )) {
          final type = ev['type'] as String? ?? '';
          if (type == 'typing') {
          _flushDelta(aiIndex);
            activityPhase = AgentActivityPhase.writing;
            messages[aiIndex]['text'] = labels.typing;
            messages[aiIndex]['pending'] = '1';
            notifyListeners();
          } else if (type == 'chat.status') {
          _flushDelta(aiIndex);
            final state = ev['state'] as String? ?? '';
            if (state == 'running') {
              activityPhase = AgentActivityPhase.processing;
              messages[aiIndex]['text'] = labels.composing;
              messages[aiIndex]['pending'] = '1';
              notifyListeners();
            }
                    } else if (type == 'chat.delta') {
            // P4 (UX agent): coalescing delta — lihat [_queueDelta].
            // 'pending' tidak dihapus di sini: [_flushDelta] yang melepas
            // placeholder saat buffer di-flush, supaya teks buffer tidak
            // menempel di belakang teks placeholder ('…'/'Menyusun…').
            final d = ev['text'] as String? ?? '';
            if (d.isNotEmpty) {
              activityPhase = AgentActivityPhase.writing;
              _queueDelta(aiIndex, d);
            }
          } else if (type == 'chat.toolStart') {
            _flushDelta(aiIndex);
            final toolName = ev['name'] as String? ?? '';
            final eventCallId = ev['call_id'] as String?;
            final callId = eventCallId == null || eventCallId.isEmpty
              ? 'legacy:${_legacyToolCallId++}'
              : eventCallId;
            _activeToolCalls[callId] = toolName;
            activeTool = toolName;
            _toolCallSince[callId] = DateTime.now();
            activityPhase = AgentActivityPhase.tool;
            lastTurnTrace.add({
              'call_id': callId,
              'name': activeTool,
              'is_error': false,
              'duration_ms': 0,
              'status': 'running',
              // P3 (UX agent): target opsional bila daemon mengirimnya (fail-open
              // untuk daemon lama) — ditampilkan di chip proses.
              if (ev['path'] != null) 'path': ev['path'],
              if (ev['src'] != null) 'src': ev['src'],
              if (ev['dest'] != null) 'dest': ev['dest'],
            });
            notifyListeners();
          } else if (type == 'chat.toolProgress') {
            // P2 (UX agent): progres determinate opsional (k/N) — fail-open.
            _flushDelta(aiIndex);
            final pDone = (ev['done'] as num?)?.toInt();
            final pTotal = (ev['total'] as num?)?.toInt();
            if (pDone != null && pTotal != null && pTotal > 0) {
              activeProgressDone = pDone.clamp(0, pTotal);
              activeProgressTotal = pTotal;
              notifyListeners();
            }

          } else if (type == 'chat.tool') {
          _flushDelta(aiIndex);
            final toolName = ev['name'] as String? ?? '';
            final callId = ev['call_id'] as String?;
            var runningIndex = lastTurnTrace.lastIndexWhere(
              (tool) =>
                  tool['status'] == 'running' &&
                  callId != null &&
                  callId.isNotEmpty &&
                  tool['call_id'] == callId,
            );
            if (runningIndex < 0) {
              runningIndex = lastTurnTrace.lastIndexWhere(
                (tool) =>
                    tool['status'] == 'running' && tool['name'] == toolName,
              );
            }
            if (runningIndex < 0) {
              // Fallback terakhir: tutup entri running paling lama supaya
              // tidak bocor saat call_id/name event tidak cocok — mencegah
              // jumlah alat menumpuk dan nama tool aktif terus berubah.
              runningIndex = lastTurnTrace.indexWhere(
                (tool) => tool['status'] == 'running',
              );
            }
            final activeCallId = runningIndex < 0
                ? callId
                : lastTurnTrace[runningIndex]['call_id'] as String?;
            if (activeCallId != null) {
              _activeToolCalls.remove(activeCallId);
              _toolCallSince.remove(activeCallId);
            }
            activeTool = _activeToolCalls.isEmpty
                ? null
                : _activeToolCalls.values.last;
            activityPhase = _activeToolCalls.isEmpty
                ? AgentActivityPhase.processing
                : AgentActivityPhase.tool;
            final result = <String, dynamic>{
              if (callId != null && callId.isNotEmpty) 'call_id': callId,
              'name': toolName,
              'is_error': ev['is_error'] == true,
              'duration_ms': (ev['duration_ms'] as num?)?.toInt() ?? 0,
              'path': ev['path'] as String?,
              'src': ev['src'] as String?,
              'dest': ev['dest'] as String?,
              // docs/115: ekor output tersanitasi (fail-open — daemon lama
              // tidak mengirim field ini, UI tetap jalan).
              'output_tail': ev['output_tail'] as String?,
              'status': ev['is_error'] == true ? 'failed' : 'complete',
            };
            if (runningIndex >= 0) {
              lastTurnTrace[runningIndex] = result;
            } else {
              lastTurnTrace.add(result);
            }
            notifyListeners();
          } else if (type == 'text') {
          _flushDelta(aiIndex);
            final t = ev['text'] as String? ?? '';
            if (t.isNotEmpty) {
              activityPhase = AgentActivityPhase.writing;
              messages[aiIndex]
                ..remove('pending')
                ..remove('error')
                ..['text'] = t;
            }
            notifyListeners();
          } else if (type == 'confirm') {
          _flushDelta(aiIndex);
            final id = ev['id'] as String? ?? '';
            if (id.isNotEmpty) {
              activityPhase = AgentActivityPhase.approval;
              final approval = ev['approval'];
              final approvalMap = approval is Map
                  ? Map<String, dynamic>.from(approval)
                  : const <String, dynamic>{};
              pendingConfirm = ConfirmRequest(
                id: id,
                prompt: ev['prompt'] as String? ?? 'Izinkan tool?',
                tool: approvalMap['tool'] as String? ?? '',
                risk: approvalMap['risk'] as String? ?? '',
                args: approvalMap['args'] == null
                    ? ''
                    : approvalMap['args'].toString(),
              );
              notifyListeners();
            }
          } else if (type == 'event') {
            final event = ev['event'];
            if (event is Map) {
              final eventType = event['type'] as String? ?? '';
              final eventId = event['id'] as String? ?? '';
              if (eventType == 'approval.decided' &&
                  pendingConfirm?.id == eventId) {
                final state = event['state'] as String? ?? 'decided';
                pendingConfirm = null;
                activityPhase = AgentActivityPhase.processing;
                if (state != 'approved') {
                  messages.add({
                    'role': 'system',
                    'text': labels.approvalState(eventId, state),
                  });
                }
                notifyListeners();
              }
            }
          } else if (type == 'chat.usage') {
          _flushDelta(aiIndex);
            final tokens = (ev['tokens'] as num?)?.toInt() ?? 0;
            if (tokens > 0) {
              final prompt = (ev['prompt'] as num?)?.toInt() ?? 0;
              final completion = (ev['completion'] as num?)?.toInt() ?? 0;
              lastTurnUsage = {
                'tokens': tokens,
                if (prompt > 0) 'prompt': prompt,
                if (completion > 0) 'completion': completion,
              };
              notifyListeners();
            }
          } else if (type == 'error') {
          _flushDelta(aiIndex);
            receivedTerminalFrame = true;
            failed = true;
            activityPhase = AgentActivityPhase.failed;
            retryText = t;
            retryAttachments = List.of(attachments);
            messages[aiIndex]['text'] = labels.failed(ev['message']);
            messages[aiIndex]
              ..remove('pending')
              ..['error'] = '1';
            notifyListeners();
          } else if (type == 'done') {
          _flushDelta(aiIndex);
            receivedTerminalFrame = true;
            activityPhase = failed
                ? AgentActivityPhase.failed
                : stopRequested
                ? AgentActivityPhase.cancelled
                : AgentActivityPhase.complete;
            if (messages[aiIndex]['pending'] == '1') {
              messages[aiIndex]['text'] = stopRequested
                  ? labels.turnStopped
                  : labels.turnDone;
            }
            messages[aiIndex].remove('pending');
            if (stopRequested) messages[aiIndex]['interrupted'] = '1';
            if (!failed && !stopRequested) _stashVariant(aiIndex);
            _applyTurnFiles(aiIndex);
            _activeToolCalls.clear();
    _toolCallSince.clear();
            activeTool = null;
            if (!failed) retryText = null;
            notifyListeners();
          }
        }
        if (!receivedTerminalFrame) {
          failed = true;
          activityPhase = AgentActivityPhase.failed;
          retryText = t;
          retryAttachments = List.of(attachments);
          messages[aiIndex]['text'] = labels.failedConnection;
          messages[aiIndex]
            ..remove('pending')
            ..['error'] = '1';
          notifyListeners();
        }
      } else {
        activityPhase = AgentActivityPhase.processing;
        notifyListeners();
        final reply = await repo.sendMessage(
          t,
          sessionKey: sk,
          attachments: attachments,
        );
        messages[aiIndex]['text'] = reply.isEmpty ? '(kosong)' : reply;
        messages[aiIndex]
          ..remove('pending')
          ..remove('error');
        activityPhase = AgentActivityPhase.complete;
        notifyListeners();
      }
    } catch (e) {
      // Do not replay the same prompt over HTTP after a WebSocket failure:
      // the server may already have accepted it and started side effects.
      // The user can explicitly retry after checking the session state.
      // ChatLabels bukan AppLocalizations — mapper fallback ke locale
      // template (id), konsisten dengan fallback locOf.
      messages[aiIndex]['text'] = labels.failed(describeApiError(null, e));
      messages[aiIndex]
        ..remove('pending')
        ..['error'] = '1';
      activityPhase = AgentActivityPhase.failed;
      retryText = t;
      retryAttachments = List.of(attachments);
      notifyListeners();
    } finally {
      for (final step in lastTurnTrace) {
        if (step['status'] == 'running') {
          step['status'] = 'interrupted';
        }
      }
      if (activityPhase == AgentActivityPhase.submitting ||
          activityPhase == AgentActivityPhase.processing ||
          activityPhase == AgentActivityPhase.writing ||
          activityPhase == AgentActivityPhase.tool ||
          activityPhase == AgentActivityPhase.approval ||
          activityPhase == AgentActivityPhase.stopping) {
        activityPhase = stopRequested
            ? AgentActivityPhase.cancelled
            : failed
            ? AgentActivityPhase.failed
            : AgentActivityPhase.complete;
      }
      busy = false; busySince = null; activeProgressDone = null; activeProgressTotal = null; _deltaFlushTimer?.cancel(); _deltaFlushTimer = null; _deltaBuffer.clear();
      _activeSessionKey = null;
      _activeToolCalls.clear();
    _toolCallSince.clear();
      activeTool = null;
      _pendingVariants = null;
      // Draft hanya dibersihkan bila masih persis teks yang dikirim: teks
      // baru yang diketik pengguna saat turn berjalan (atau draft sesi lain
      // saat kirim programatik) tidak boleh hilang.
      if (!failed && drafts[sk] == t) {
        drafts[sk] = '';
        notifyDraftsChanged();
      }
      notifyListeners();
    }
  }

  /// Mengulang prompt terakhir yang gagal setelah user menekan Retry.
  /// Pesan user/error lama dibuang agar transcript tidak menggandakan turn.
  Future<void> retryLast({String? sessionKey}) async {
    final text = retryText;
    if (text == null || busy) return;
    final attachments = List<ChatAttachmentPayload>.of(retryAttachments);
    if (messages.length >= 2 &&
        messages.last['role'] == 'assistant' &&
        messages[messages.length - 2]['role'] == 'user') {
      messages.removeRange(messages.length - 2, messages.length);
    }
    retryText = null;
    retryAttachments = const [];
    notifyListeners();
    await send(text, sessionKey: sessionKey, attachments: attachments);
  }

  /// Regenerate: buang jawaban assistant terakhir beserta prompt user-nya
  /// lalu kirim ulang prompt yang sama (termasuk lampiran yang tersimpan di
  /// pesan). Tidak mengubah retryText turn lain.
  Future<void> regenerateLast({String? sessionKey}) async {
    if (busy) return;
    final ai = messages.lastIndexWhere((m) => m['role'] == 'assistant');
    if (ai < 1) return;
    final user = messages[ai - 1];
    if (user['role'] != 'user') return;
    final text = (user['text'] ?? '').trim();
    if (text.isEmpty) return;
    final answer = (messages[ai]['text'] ?? '').toString();
    final existing = <String>[];
    final raw = user['variants'];
    if (raw != null && raw.isNotEmpty) {
      try {
        for (final v in jsonDecode(raw) as List<dynamic>) {
          existing.add('$v');
        }
      } catch (_) {
        // best-effort
      }
    }
    _pendingVariants = [
      ...existing,
      if (answer.isNotEmpty && !existing.contains(answer)) answer,
    ];
    final attachments = attachmentsFromRaw(user['attachments']);
    messages.removeRange(ai - 1, messages.length);
    notifyListeners();
    await send(text, sessionKey: sessionKey, attachments: attachments);
  }

  /// Parsing lampiran tersimpan di pesan user (JSON daftar
  /// {name, mime, data_base64}); fail-soft ke daftar kosong agar pesan
  /// korup tidak pernah menggagalkan kirim ulang/edit.
  static List<ChatAttachmentPayload> attachmentsFromRaw(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final parsed = jsonDecode(raw) as List<dynamic>;
      return [
        for (final e in parsed)
          if (e is Map)
            ChatAttachmentPayload(
              name: '${e['name'] ?? ''}',
              mime: '${e['mime'] ?? ''}',
              dataBase64: '${e['data_base64'] ?? ''}',
            ),
      ];
    } catch (_) {
      // best-effort
      return const [];
    }
  }

  /// C4 + C3: sumber OTOMATIS kartu file chat — path dari frame `chat.tool`
  /// (arg `path` tool file builtin, sudah tersanitasi runtime); flag
  /// "berubah" hanya untuk tool tulis. Kartu tetap read-only; Diff memakai
  /// endpoint `/v1/artifacts/diff` yang memvalidasi path di server.
  void _applyTurnFiles(int aiIndex) {
    const mutationTools = {
      'write_file',
      'patch_file',
      'delete_file',
      'move_copy',
    };
    final changedByPath = <String, bool>{};
    for (final t in lastTurnTrace) {
      final paths = <String>{
        for (final key in ['path', 'src', 'dest'])
          if (t[key] is String && (t[key] as String).isNotEmpty)
            t[key] as String,
      };
      final changed = mutationTools.contains(t['name']) &&
          t['status'] == 'complete' &&
          t['is_error'] != true;
      for (final path in paths) {
        changedByPath.update(
          path,
          (value) => value || changed,
          ifAbsent: () => changed,
        );
      }
    }
    if (changedByPath.isNotEmpty) {
      messages[aiIndex]['files'] = jsonEncode([
        for (final entry in changedByPath.entries)
          {'path': entry.key, 'changed': entry.value},
      ]);
    }
  }

  /// Simpan jawaban selesai sebagai varian turn: daftar seluruh jawaban
  /// yang pernah dihasilkan untuk prompt user ini, dititipkan sebagai JSON
  /// di pesan user (`variants`) agar UI dapat menampilkan carousel.
  void _stashVariant(int aiIndex) {
    final previous = _pendingVariants;
    _pendingVariants = null;
    if (aiIndex < 1 || previous == null || previous.isEmpty) return;
    final user = messages[aiIndex - 1];
    if (user['role'] != 'user') return;
    final current = (messages[aiIndex]['text'] ?? '').toString();
    final variants = [
      ...previous,
      if (current.isNotEmpty && !previous.contains(current)) current,
    ];
    if (variants.length < 2) return;
    user['variants'] = jsonEncode(variants);
  }

  Future<void> respondConfirm(bool allow) async {
    final request = pendingConfirm;
    if (request == null) return;
    var settled = false;
    try {
      final decided = await repo.decideApproval(request.id, allow);
      settled = true;
      if (!decided) {
        messages.add({
          'role': 'system',
          'text': labels.approvalExpired(request.id),
        });
      }
    } catch (error) {
      // Keep the same request visible so the user can retry. A network error
      // does not prove whether the daemon received the decision.
      messages.add({
        'role': 'system',
        'text': labels.decideSendFailed('$error'),
      });
    } finally {
      if (settled && pendingConfirm?.id == request.id) pendingConfirm = null;
      notifyListeners();
    }
  }

  void clearChat() {
    messages.clear();
    lastTurnTrace.clear();
    _activeToolCalls.clear();
    _toolCallSince.clear();
    activeTool = null;
    activityPhase = AgentActivityPhase.idle;
    retryText = null;
    retryAttachments = const [];
    notifyListeners();
  }

  /// Typed GenUI action (GUI-P0-04): kirim aksi form/tombol via endpoint
  /// tervalidasi daemon. Bila daemon lama belum mendukung (501), fallback ke
  /// jalur teks lama `/ui ...`; kegagalan lain tampil sebagai pesan system
  /// tanpa mengirim ulang (menghindari side effect ganda).
  Future<void> sendUiAction(
    String actionId,
    Map<String, dynamic> values, {
    String? sessionKey,
    String? surfaceId,
  }) async {
    final sk = sessionKey ?? this.sessionKey;
    if (busy) return;
    final echo = values.isEmpty ? actionId : '$actionId ${jsonEncode(values)}';
    busy = true; busySince = DateTime.now();
    activityPhase = AgentActivityPhase.submitting;
    messages.add({
      'role': 'user',
      'text': echo,
      if (surfaceId != null) 'surface_id': surfaceId,
    });
    messages.add({'role': 'assistant', 'text': '…', 'pending': '1'});
    notifyListeners();
    final aiIndex = messages.length - 1;
    try {
      final reply = await repo.submitUiAction(
        sk,
        actionId,
        values,
        surfaceId: surfaceId,
      );
      messages[aiIndex]['text'] = reply.isEmpty ? '(kosong)' : reply;
      messages[aiIndex]
        ..remove('pending')
        ..remove('error');
      activityPhase = AgentActivityPhase.complete;
    } catch (e) {
      messages.removeRange(messages.length - 2, messages.length);
      busy = false; busySince = null; activeProgressDone = null; activeProgressTotal = null; _deltaFlushTimer?.cancel(); _deltaFlushTimer = null; _deltaBuffer.clear();
      activityPhase = AgentActivityPhase.failed;
      notifyListeners();
      if (e is ApiError && e.statusCode == 501) {
        await send('/ui $echo', sessionKey: sk);
      } else {
        messages.add({
          'role': 'system',
          'text': labels.uiActionSendFailed('$e'),
        });
        notifyListeners();
      }
      return;
    }
    busy = false; busySince = null; activeProgressDone = null; activeProgressTotal = null; _deltaFlushTimer?.cancel(); _deltaFlushTimer = null; _deltaBuffer.clear();
    activityPhase = AgentActivityPhase.complete;
    notifyListeners();
  }

  /// Memuat transcript sesi dari daemon dan mengganti isi chat. Dipakai saat
  /// pengguna memilih sesi lama di halaman Sessions, sehingga riwayat
  /// percakapan terlihat kembali, bukan sekadar chat kosong.
  ///
  /// Ditolak saat turn masih berjalan: mengganti isi chat di tengah streaming
  /// menggeser index bubble jawaban aktif dan merusak turn yang berjalan.
  Future<void> openSession(String sessionKey, {int limit = 200}) async {
    if (busy) {
      messages.add({
        'role': 'system',
        'text':
            'Tidak dapat membuka sesi lain saat turn masih berjalan. '
                'Hentikan turn atau tunggu selesai.',
      });
      notifyListeners();
      return;
    }
    try {
      final list = await repo.sessionMessages(sessionKey, limit: limit);
      messages
        ..clear()
        ..addAll([
          for (final m in list)
            {
              'role': m.role,
              'text': m.content,
              if (m.at.isNotEmpty) 'ts': m.at,
            },
        ]);
    } catch (e) {
      messages
        ..clear()
        ..add({
          'role': 'system',
          'text': labels.transcriptLoadFailed('$e'),
        });
    }
    notifyListeners();
  }
}
