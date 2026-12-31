import 'dart:async';
import 'dart:convert';

import 'package:agent_core/agent_core.dart' as core;
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import 'data/api_error.dart';
import 'data/models.dart';

/// Payload lampiran chat (C2 Chat-UX): inline base64, divalidasi daemon
/// (maks 4 file, 2 MiB/file, mime text/* + subset application + image).
class ChatAttachmentPayload {
  ChatAttachmentPayload({
    required this.name,
    required this.mime,
    required this.dataBase64,
  });

  final String name;
  final String mime;
  final String dataBase64;

  Map<String, String> toPayload() => {
        'name': name,
        'mime': mime,
        'data_base64': dataBase64,
      };
}

/// HTTP/WS client for Tiko control plane API.
class AgentApiClient {
  AgentApiClient({required this.baseUrl, required this.token});

  String baseUrl;
  String token;
  final _http = http.Client();

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };

  Uri _u(String path) =>
      Uri.parse('${baseUrl.replaceAll(RegExp(r'/$'), '')}$path');

  Future<bool> health() async {
    try {
      final res =
          await _http.get(_u('/health')).timeout(const Duration(seconds: 4));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> status() async {
    final res = await _http.get(_u('/v1/status'), headers: _headers);
    _throwIf(res, 'status');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> capabilities() async {
    final res = await _http.get(_u('/v1/capabilities'), headers: _headers);
    _throwIf(res, 'capabilities');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> doctor() async {
    final res = await _http.get(_u('/v1/doctor'), headers: _headers);
    _throwIf(res, 'doctor');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final list = json['checks'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<List<Map<String, dynamic>>> listSessions() async {
    final res = await _http.get(_u('/v1/sessions'), headers: _headers);
    _throwIf(res, 'sessions');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final list = json['sessions'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Pencarian isi pesan lintas sesi (GET /v1/sessions/search).
  Future<List<Map<String, dynamic>>> searchSessions(
    String query, {
    int limit = 20,
  }) async {
    final q = Uri.encodeQueryComponent(query.trim());
    final res = await _http
        .get(_u('/v1/sessions/search?q=$q&limit=$limit'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'session search');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final list = json['hits'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Transcript satu sesi, oldest first. [offset] melewati sebanyak itu
  /// pesan terbaru sehingga klien dapat memuat riwayat lebih lama.
  Future<List<Map<String, dynamic>>> fetchSessionMessages(
    String sessionId, {
    int limit = 50,
    int offset = 0,
  }) async {
    final safeId = Uri.encodeComponent(sessionId);
    final res = await _http
        .get(_u('/v1/sessions/$safeId/messages?limit=$limit&offset=$offset'),
            headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'session messages');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final list = json['messages'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<bool> deleteSession(String sessionId) async {
    final safeId = Uri.encodeComponent(sessionId);
    final res = await _http
        .delete(_u('/v1/sessions/$safeId'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    if (res.statusCode >= 400) return false;
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return json['deleted'] == true;
  }

  Future<bool> renameSession(String sessionId, String title) async {
    final safeId = Uri.encodeComponent(sessionId);
    final res = await _http
        .patch(_u('/v1/sessions/$safeId'),
            headers: _headers, body: jsonEncode({'title': title}))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode >= 400) return false;
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return json['ok'] == true;
  }

  /// Hermes S6: perbarui metadata sesi (title/pinned/archived) via PATCH.
  Future<bool> updateSession(
    String sessionId, {
    String? title,
    bool? pinned,
    bool? archived,
  }) async {
    final safeId = Uri.encodeComponent(sessionId);
    final res = await _http
        .patch(_u('/v1/sessions/$safeId'),
            headers: _headers,
            body: jsonEncode({
              if (title != null) 'title': title,
              if (pinned != null) 'pinned': pinned,
              if (archived != null) 'archived': archived,
            }))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode >= 400) return false;
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return json['ok'] == true;
  }

  /// Hermes S6: hapus banyak sesi; return jumlah yang benar-benar terhapus.
  Future<int> deleteSessions(List<String> sessionIds) async {
    final res = await _http
        .post(_u('/v1/sessions/delete-bulk'),
            headers: _headers,
            body: jsonEncode(
                {'ids': [for (final id in sessionIds) id]}))
        .timeout(const Duration(seconds: 20));
    _throwIf(res, 'bulk delete sessions');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return (json['deleted'] as num?)?.toInt() ?? 0;
  }

  /// Hermes S6: duplikat/fork sesi ke sesi baru lengkap dengan pesannya.
  Future<SessionSummary?> duplicateSession(String sessionId) async {
    final safeId = Uri.encodeComponent(sessionId);
    final res = await _http
        .post(_u('/v1/sessions/$safeId/duplicate'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    if (res.statusCode >= 400) return null;
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final s = json['session'];
    if (s is! Map) return null;
    return SessionSummary.fromMap(Map<String, dynamic>.from(s));
  }

  /// Hermes S6: unduh transcript sesi (md/json/txt) sebagai teks.
  Future<String> exportSession(String sessionId, {String format = 'md'}) async {
    final safeId = Uri.encodeComponent(sessionId);
    final res = await _http
        .get(_u('/v1/sessions/$safeId/export?format=$format'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    _throwIf(res, 'export session');
    return core.decodeHttpResponseText(res.bodyBytes, res.headers);
  }

  /// GUI-P4: kompaksi manual sesi (paritas `/compact` TUI).
  Future<Map<String, dynamic>> compactSession(String sessionId) async {
    final safeId = Uri.encodeComponent(sessionId);
    final res = await _http
        .post(_u('/v1/sessions/$safeId/compact'), headers: _headers)
        .timeout(const Duration(seconds: 60));
    _throwIf(res, 'compact session');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// GUI-P4: status ESTOP runtime.
  Future<Map<String, dynamic>> fetchEstop() async {
    final res = await _http.get(_u('/v1/estop'), headers: _headers);
    _throwIf(res, 'estop');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// GUI-P4: engage (engaged=true, reason wajib) atau release ESTOP.
  Future<Map<String, dynamic>> setEstop(
    bool engaged, {
    String? reason,
  }) async {
    final res = await _http
        .post(_u('/v1/estop'),
            headers: _headers,
            body: jsonEncode({
              'engaged': engaged,
              if (reason != null && reason.trim().isNotEmpty)
                'reason': reason.trim(),
            }))
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'estop set');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// GUI-P4: laporan insight pemakaian (paritas `/insights [days]` TUI).
  Future<Map<String, dynamic>> fetchInsights({int days = 30}) async {
    final res = await _http
        .get(_u('/v1/insights?days=$days'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    _throwIf(res, 'insights');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// docs/77 — daftar lesson refleksi (`GET /v1/lessons`, paritas
  /// `/lessons` TUI). 501 (provider belum di-wiring) diangkat jadi
  /// [ApiError] agar UI menampilkannya.
  Future<List<Map<String, dynamic>>> listLessons() async {
    final res = await _http.get(_u('/v1/lessons'), headers: _headers);
    _throwIf(res, 'lessons');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final list = json['lessons'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// docs/77 — distilasi lesson refleksi menjadi draft skill
  /// (`POST /v1/lessons/distill`, opsi `min_reinforce`).
  Future<Map<String, dynamic>> distillLessons({int? minReinforce}) async {
    final res = await _http
        .post(
          _u('/v1/lessons/distill'),
          headers: _headers,
          body: jsonEncode({
            if (minReinforce != null) 'min_reinforce': minReinforce,
          }),
        )
        .timeout(const Duration(seconds: 30));
    _throwIf(res, 'lessons distill');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Riset otomatis (Fase D): daftar run.
  Future<List<Map<String, dynamic>>> fetchResearchRuns() async {
    final res = await _http.get(_u('/v1/research/runs'), headers: _headers);
    _throwIf(res, 'research runs');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final list = json['runs'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Riset otomatis: detail run + laporan (null bila tidak ditemukan).
  Future<Map<String, dynamic>?> fetchResearchRun(String runId) async {
    final safeId = Uri.encodeComponent(runId);
    final res = await _http
        .get(_u('/v1/research/runs/$safeId'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    if (res.statusCode == 404) return null;
    _throwIf(res, 'research run');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Riset otomatis: mulai run baru ({question, max_concurrency?}).
  Future<Map<String, dynamic>> startResearch(Map<String, dynamic> body) async {
    final res = await _http
        .post(_u('/v1/research/run'),
            headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 30));
    _throwIf(res, 'research start');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Tim bot (Fase C): daftar tim.
  Future<List<Map<String, dynamic>>> fetchTeams() async {
    final res = await _http.get(_u('/v1/teams'), headers: _headers);
    _throwIf(res, 'teams');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final list = json['teams'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Tim bot: buat tim baru; return doc yang dibuat (null bila gagal).
  Future<Map<String, dynamic>?> createTeam(Map<String, dynamic> body) async {
    final res = await _http
        .post(_u('/v1/teams'), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode >= 400) return null;
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Tim bot: perbarui tim; null bila tidak ditemukan.
  Future<Map<String, dynamic>?> updateTeam(
    String id,
    Map<String, dynamic> body,
  ) async {
    final safeId = Uri.encodeComponent(id);
    final res = await _http
        .put(_u('/v1/teams/$safeId'), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode >= 400) return null;
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Tim bot: hapus tim; false bila tidak ditemukan.
  Future<bool> deleteTeam(String id) async {
    final safeId = Uri.encodeComponent(id);
    final res = await _http
        .delete(_u('/v1/teams/$safeId'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (res.statusCode >= 400) return false;
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return json['deleted'] == true;
  }

  /// Tim bot: mulai eksekusi tim ({goal, team_id?, max_concurrency?}).
  Future<Map<String, dynamic>> startTeamRun(Map<String, dynamic> body) async {
    final res = await _http
        .post(_u('/v1/teams/run'), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 30));
    _throwIf(res, 'team run');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// A2UI (F14): katalog komponen UI yang diizinkan runtime.
  Future<Map<String, dynamic>> fetchSurfaceCatalogs() async {
    final res =
        await _http.get(_u('/v1/surfaces/catalogs'), headers: _headers);
    _throwIf(res, 'surface catalogs');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> listApprovals() async {
    final res = await _http.get(_u('/v1/approvals'), headers: _headers);
    _throwIf(res, 'approvals');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final list = json['approvals'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<bool> decideApproval(String id, bool approve) async {
    final safeId = Uri.encodeComponent(id);
    final res = await _http.post(
      _u('/v1/approvals/$safeId'),
      headers: _headers,
      body: jsonEncode({'approve': approve, 'actor': 'flutter'}),
    );
    if (res.statusCode >= 400) return false;
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return json['ok'] == true;
  }

  Future<List<Map<String, dynamic>>> listEvents() async {
    final res = await _http.get(_u('/v1/events'), headers: _headers);
    _throwIf(res, 'events');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final list = json['events'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Task kanban (GUI-P1-01), sumber data identik dengan web UI.
  Future<List<Map<String, dynamic>>> listTasks() async {
    final res = await _http.get(_u('/v1/tasks'), headers: _headers);
    _throwIf(res, 'tasks');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final list = json['tasks'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> addTask(String title) async {
    final res = await _http.post(
      _u('/v1/tasks'),
      headers: _headers,
      body: jsonEncode({'title': title, 'created_by': 'flutter'}),
    );
    _throwIf(res, 'add task');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return Map<String, dynamic>.from(json['task'] as Map);
  }

  Future<Map<String, dynamic>> taskAction(
    String id,
    String action, {
    String? result,
    String? claimer,
  }) async {
    if (!['claim', 'complete', 'fail'].contains(action)) {
      throw ArgumentError.value(action, 'action');
    }
    final res = await _http.post(
      _u('/v1/tasks/${Uri.encodeComponent(id)}/$action'),
      headers: _headers,
      body: jsonEncode({
        if (result != null) 'result': result,
        if (claimer != null) 'claimer': claimer,
      }),
    );
    _throwIf(res, 'task $action');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return Map<String, dynamic>.from(json['task'] as Map);
  }

  Future<bool> deleteTask(String id) async {
    final res = await _http.delete(
      _u('/v1/tasks/${Uri.encodeComponent(id)}'),
      headers: _headers,
    );
    _throwIf(res, 'delete task');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return json['ok'] == true;
  }

  /// Daftar file log (GUI-P1-02).
  Future<List<Map<String, dynamic>>> listLogs() async {
    final res = await _http.get(_u('/v1/logs'), headers: _headers);
    _throwIf(res, 'logs');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final list = json['logs'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Isi satu file log; 404 dilempar sebagai [ApiError.notFound].
  Future<Map<String, dynamic>> fetchLogContent(String name) async {
    final safeName = Uri.encodeComponent(name);
    final res = await _http
        .get(_u('/v1/logs/$safeName'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'log content');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Skills listing (GUI-P1-03). Backend mengembalikan `{'error': ...}`
  /// dengan HTTP 200 saat skill API belum terkonfigurasi maupun saat gate
  /// menolak; diangkat menjadi [ApiError] agar UI bisa menampilkannya.
  Future<List<Map<String, dynamic>>> listSkills() async {
    final res = await _http.get(_u('/v1/skills'), headers: _headers);
    _throwIf(res, 'skills');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    _throwPayloadError(json, 'skills');
    final list = json['skills'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// LEARN-01: feedback 👍/👎 tingkat turn (session) — mengarahkan ke skill
  /// yang dipakai turn terakhir sesi + ledger self-evolution.
  Future<Map<String, dynamic>> sendSessionFeedback(
    String sessionId,
    bool positive,
  ) async {
    final safeId = Uri.encodeComponent(sessionId);
    final res = await _http
        .post(_u('/v1/sessions/$safeId/feedback'),
            headers: _headers, body: jsonEncode({'positive': positive}))
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'session feedback');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    _throwPayloadError(json, 'session feedback');
    return json;
  }

  Future<Map<String, dynamic>> sendSkillFeedback(String slug, bool positive) async {
    final safeSlug = Uri.encodeComponent(slug);
    final res = await _http
        .post(_u('/v1/skills/$safeSlug/feedback'),
            headers: _headers, body: jsonEncode({'positive': positive}))
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'skill feedback');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    _throwPayloadError(json, 'skill feedback');
    return json;
  }

  Future<Map<String, dynamic>> evaluateSkill(String slug) async {
    final safeSlug = Uri.encodeComponent(slug);
    final res = await _http
        .post(_u('/v1/skills/$safeSlug/evaluate'), headers: _headers)
        .timeout(const Duration(seconds: 30));
    _throwIf(res, 'skill evaluate');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    _throwPayloadError(json, 'skill evaluate');
    return json;
  }

  Future<Map<String, dynamic>> approveSkill(String slug) async {
    final safeSlug = Uri.encodeComponent(slug);
    final res = await _http
        .post(_u('/v1/skills/$safeSlug/approve'), headers: _headers)
        .timeout(const Duration(seconds: 30));
    _throwIf(res, 'skill approve');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    _throwPayloadError(json, 'skill approve');
    return json;
  }

  Future<Map<String, dynamic>> rollbackSkill(String slug) async {
    final safeSlug = Uri.encodeComponent(slug);
    final res = await _http
        .post(_u('/v1/skills/$safeSlug/rollback'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'skill rollback');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    _throwPayloadError(json, 'skill rollback');
    return json;
  }

  /// R4: edit izin tools skill (POST `/v1/skills/{slug}/tools`).
  Future<Map<String, dynamic>> updateSkillTools(
    String slug,
    List<String> tools,
  ) async {
    final safeSlug = Uri.encodeComponent(slug);
    final res = await _http
        .post(_u('/v1/skills/$safeSlug/tools'),
            headers: _headers, body: jsonEncode({'tools': tools}))
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'skill tools');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    _throwPayloadError(json, 'skill tools');
    return json;
  }

  /// docs/76 — buat paket draft listing marketplace
  /// (POST `/v1/listing/draft`). 501 (agent.listing_draft off) diangkat
  /// jadi [ApiError] agar UI menampilkan pesan konfigurasi, bukan crash.
  Future<Map<String, dynamic>> createListingDraft(
    Map<String, dynamic> body,
  ) async {
    final res = await _http
        .post(_u('/v1/listing/draft'),
            headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'listing draft');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    _throwPayloadError(json, 'listing draft');
    return json;
  }

  Future<List<Map<String, dynamic>>> fetchSkillHistory(String slug) async {
    final safeSlug = Uri.encodeComponent(slug);
    final res = await _http
        .get(_u('/v1/skills/$safeSlug/history'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'skill history');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    _throwPayloadError(json, 'skill history');
    final list = json['history'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Skill/gate errors tiba sebagai HTTP 200 dengan kunci `error`
  /// (RuntimeSkillApi), bukan status HTTP — diangkat jadi [ApiError].
  void _throwPayloadError(Map<String, dynamic> json, String what) {
    final error = json['error'];
    if (error is String && error.isNotEmpty) {
      throw ApiError(code: ApiErrorCode.invalidRequest, message: error);
    }
  }

  /// Provider & model manager (GUI-P1-05). Error model typed, cukup
  /// `_throwIf`.
  Future<Map<String, dynamic>> fetchProviders() async {
    final res = await _http
        .get(_u('/v1/providers'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'providers');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Live model discovery (Hermes-parity) untuk satu provider terkonfigurasi.
  Future<Map<String, dynamic>> fetchProviderModels(String providerId) async {
    final res = await _http
        .get(_u('/v1/providers/${Uri.encodeComponent(providerId)}/models'),
            headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'models');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Katalog model SEMUA provider terkonfigurasi sekaligus (GUI).
  Future<Map<String, dynamic>> fetchAllProviderModels() async {
    final res = await _http
        .get(_u('/v1/providers/models'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    _throwIf(res, 'all provider models');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> pullProviderModel(
    String providerId,
    String model,
  ) async {
    final res = await _http
        .post(
          _u('/v1/providers/${Uri.encodeComponent(providerId)}/models/pull'),
          headers: _headers,
          body: jsonEncode({'model': model}),
        )
        .timeout(const Duration(minutes: 11));
    _throwIf(res, 'pull provider model');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// [providerArg] adalah id provider atau `default` (lepas override);
  /// [model] opsional (hasil discovery); false bila provider tidak dikenal
  /// (404).
  Future<bool> setSessionProvider(
    String sessionId,
    String providerArg, {
    String? model,
  }) async {
    final res = await _http
        .post(_u('/v1/providers/session'),
            headers: _headers,
            body: jsonEncode({
              'session_id': sessionId,
              'provider': providerArg,
              if (model != null && model.trim().isNotEmpty) 'model': model,
            }))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode >= 400) return false;
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return json['ok'] == true;
  }

  /// Channels setup (GUI-P1-07): status channel gateway + nama env
  /// (read-only).
  /// Provider config wizard (GUI-P0): snapshot config `providers.chat`,
  /// upsert/hapus entry, probe koneksi, dan katalog preset.
  Future<Map<String, dynamic>> fetchProviderConfig() async {
    final res = await _http
        .get(_u('/v1/providers/config'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'provider config');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> upsertProviderConfig(
    Map<String, dynamic> body,
  ) async {
    final res = await _http
        .post(_u('/v1/providers/config'),
            headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'upsert provider');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> setDefaultProvider(String id) async {
    final res = await _http
        .post(_u('/v1/providers/config/default'),
            headers: _headers, body: jsonEncode({'id': id}))
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'set default provider');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> fetchProviderRevisions() async {
    final res = await _http
        .get(_u('/v1/providers/config/revisions'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'provider revisions');
    final decoded = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return [
      for (final e in (decoded['revisions'] as List? ?? const []))
        if (e is Map) Map<String, dynamic>.from(e),
    ];
  }

  Future<Map<String, dynamic>> rollbackProviderConfig(int revision) async {
    final res = await _http
        .post(_u('/v1/providers/config/rollback'),
            headers: _headers, body: jsonEncode({'revision': revision}))
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'rollback provider config');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> deleteProviderConfig(String id) async {
    final res = await _http
        .delete(_u('/v1/providers/config/${Uri.encodeComponent(id)}'),
            headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'delete provider');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> testProviderConnection(
    Map<String, dynamic> body,
  ) async {
    final res = await _http
        .post(_u('/v1/providers/test'),
            headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 20));
    _throwIf(res, 'test provider');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> fetchProviderPresets() async {
    final res = await _http
        .get(_u('/v1/providers/presets'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'provider presets');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Hot-reload provider config (GUI-P3): rebuild provider + router tanpa
  /// restart daemon; turn baru langsung memakai config terbaru.
  Future<Map<String, dynamic>> reloadProviders() async {
    final res = await _http
        .post(_u('/v1/providers/config/reload'), headers: _headers)
        .timeout(const Duration(seconds: 30));
    _throwIf(res, 'reload providers');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// MCP config wizard (GUI-P1): snapshot config `mcp.servers`, upsert/
  /// hapus/aktifkan server, dan toggle enable/disable tool registry.
  Future<Map<String, dynamic>> fetchMcpConfig() async {
    final res = await _http
        .get(_u('/v1/mcp/config'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'mcp config');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Health server MCP (docs/115, read-only): status loader per server.
  Future<Map<String, dynamic>> fetchMcpHealth() async {
    final res = await _http
        .get(_u('/v1/mcp/health'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'mcp health');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> upsertMcpServer(Map<String, dynamic> body) async {
    final res = await _http
        .post(_u('/v1/mcp/config'), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'upsert mcp server');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> deleteMcpServer(String id) async {
    final res = await _http
        .delete(_u('/v1/mcp/config/${Uri.encodeComponent(id)}'),
            headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'delete mcp server');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> setMcpServerEnabled(String id, bool enabled) async {
    final res = await _http
        .patch(_u('/v1/mcp/config/${Uri.encodeComponent(id)}/enabled'),
            headers: _headers,
            body: jsonEncode({'enabled': enabled}))
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'toggle mcp server');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Papan swarm (Mission Control lintas proses): snapshot run orkestra
  /// aktif. Null bila belum ada snapshot (404).
  Future<Map<String, dynamic>?> fetchSwarmSnapshot() async {
    final res = await _http
        .get(_u('/v1/swarm/snapshot'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    if (res.statusCode == 404) return null;
    _throwIf(res, 'swarm snapshot');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// MCP marketplace: cari server di registry resmi (read-only).
  Future<Map<String, dynamic>> searchMcpRegistry(
    String query, {
    int limit = 10,
    String? name,
  }) async {
    final qp = <String, String>{
      'q': query,
      'limit': '$limit',
      if (name != null && name.isNotEmpty) 'name': name,
    };
    final res = await _http
        .get(_u('/v1/mcp/registry/search?'
            '${Uri(queryParameters: qp).query}'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'mcp registry search');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// MCP marketplace: preview snippet config untuk satu server registry.
  /// Pemasangan tetap lewat [upsertMcpServer] setelah review operator.
  Future<Map<String, dynamic>> previewMcpRegistry(Map<String, dynamic> body) async {
    final res = await _http
        .post(_u('/v1/mcp/registry/preview'),
            headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'mcp registry preview');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> setToolEnabled(String tool, bool enabled) async {
    final res = await _http
        .post(_u('/v1/tools/enabled'),
            headers: _headers,
            body: jsonEncode({'tool': tool, 'enabled': enabled}))
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'toggle tool');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Smart-home (F6, docs/15 §7): daftar provider terkonfigurasi.
  /// 501 berarti host tidak mengonfigurasi smart-home (fail-closed).
  Future<Map<String, dynamic>> fetchSmartHomeProviders() async {
    final res = await _http
        .get(_u('/v1/smart-home'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'smart-home');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Daftar perangkat ternormalisasi; [provider] opsional untuk filter.
  Future<Map<String, dynamic>> fetchSmartHomeDevices({String? provider}) async {
    final uri = _u('/v1/smart-home/devices').replace(
      queryParameters: {
        if (provider != null && provider.isNotEmpty) 'provider': provider,
      },
    );
    final res = await _http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'smart-home devices');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Eksekusi perintah perangkat (endpoint mutasi ber-token; approval gate
  /// tetap berjalan di runtime). [command] wajib objek non-kosong.
  Future<Map<String, dynamic>> executeSmartHome(
    String provider,
    String deviceId,
    Map<String, dynamic> command,
  ) async {
    final res = await _http
        .post(
          _u('/v1/smart-home/devices/'
              '${Uri.encodeComponent(provider)}/'
              '${Uri.encodeComponent(deviceId)}/execute'),
          headers: _headers,
          body: jsonEncode(command),
        )
        // Approval broker memiliki TTL dua menit; jangan memutus request
        // sebelum pengguna sempat menyetujui dari Approval Center.
        .timeout(const Duration(seconds: 130));
    _throwIf(res, 'smart-home execute');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> fetchSmartHomeAutomations() async {
    final res = await _http
        .get(_u('/v1/smart-home/automations'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'smart-home automations');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> createSmartHomeAutomation(
    Map<String, dynamic> body,
  ) async {
    final res = await _http
        .post(
          _u('/v1/smart-home/automations'),
          headers: _headers,
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'create smart-home automation');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>?> updateSmartHomeAutomation(
    String id,
    Map<String, dynamic> body,
  ) async {
    final res = await _http
        .patch(
          _u('/v1/smart-home/automations/${Uri.encodeComponent(id)}'),
          headers: _headers,
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 404) return null;
    _throwIf(res, 'update smart-home automation');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<bool> deleteSmartHomeAutomation(String id) async {
    final res = await _http
        .delete(
          _u('/v1/smart-home/automations/${Uri.encodeComponent(id)}'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'delete smart-home automation');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers))['deleted'] == true;
  }

  Future<bool> runSmartHomeAutomation(String id) async {
    final res = await _http
        .post(
          _u('/v1/smart-home/automations/${Uri.encodeComponent(id)}/run'),
          headers: _headers,
          body: jsonEncode(<String, dynamic>{}),
        )
        .timeout(const Duration(seconds: 130));
    _throwIf(res, 'run smart-home automation');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers))['ok'] == true;
  }

  Future<Map<String, dynamic>> fetchSmartHomeAutomationRuns() async {
    final res = await _http
        .get(_u('/v1/smart-home/automations/runs'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'smart-home automation runs');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> fetchChannels() async {
    final res = await _http
        .get(_u('/v1/channels'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'channels');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Form kredensial channel (GUI-P2): simpan env var channel ke
  /// gateway.env daemon (0600) — butuh restart daemon setelahnya.
  Future<Map<String, dynamic>> setChannelEnv(
    String channel,
    Map<String, String> values,
  ) async {
    final res = await _http
        .post(_u('/v1/channels/${Uri.encodeComponent(channel)}/env'),
            headers: _headers,
            body: jsonEncode(values))
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'set channel env');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Backup/export settings (GUI-P2): snapshot config tanpa nilai secret.
  Future<Map<String, dynamic>> exportBackup() async {
    final res = await _http
        .post(_u('/v1/backup/export'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'backup export');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Daftar backup config + data tersedia (GUI-P4 lanjutan):
  /// {backups: [nama], details: [meta + sections]}.
  Future<Map<String, dynamic>> fetchBackups() async {
    final res = await _http
        .get(_u('/v1/backup/list'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'backup list');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Restore/import backup config (GUI-P4 lanjutan): validasi fail-closed
  /// di daemon sebelum commit revisi baru. [sections] kosong/null =
  /// restore penuh; bila diisi hanya section top-level itu yang ditimpa.
  Future<Map<String, dynamic>> restoreBackup(
    String name, {
    List<String>? sections,
  }) async {
    final res = await _http
        .post(_u('/v1/backup/restore'),
            headers: _headers,
            body: jsonEncode({
              'name': name,
              if (sections != null && sections.isNotEmpty)
                'sections': sections,
            }))
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'backup restore');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Backup data pengguna (GUI-P4 lanjutan): snapshot sesi + memori + jobs.
  Future<Map<String, dynamic>> exportDataBackup() async {
    final res = await _http
        .post(_u('/v1/backup/export-data'), headers: _headers)
        .timeout(const Duration(seconds: 30));
    _throwIf(res, 'backup data export');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Isi snapshot backup untuk unduhan (GUI-P4 lanjutan): base64 payload.
  Future<Map<String, dynamic>> downloadBackup(String name) async {
    final safeName = Uri.encodeComponent(name);
    final res = await _http
        .get(_u('/v1/backup/download/$safeName'), headers: _headers)
        .timeout(const Duration(seconds: 30));
    _throwIf(res, 'backup download');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Restore data pengguna dari snapshot data-*.json.
  Future<Map<String, dynamic>> restoreDataBackup(String name) async {
    final res = await _http
        .post(_u('/v1/backup/restore-data'),
            headers: _headers,
            body: jsonEncode({'name': name}))
        .timeout(const Duration(seconds: 30));
    _throwIf(res, 'backup data restore');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Plugin & tools manager (GUI-P1-06): snapshot plugin + consent,
  /// katalog tool registry host, dan status server MCP.
  Future<Map<String, dynamic>> fetchPlugins() async {
    final res = await _http
        .get(_u('/v1/plugins'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'plugins');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// [action] adalah `grant` atau `revoke`; melempar [ApiError] bila plugin
  /// tidak dikenal / tidak menunggu consent (404) atau body invalid (400).
  Future<Map<String, dynamic>> setPluginConsent(
      String plugin, String action) async {
    final res = await _http
        .post(_u('/v1/plugins/consent'),
            headers: _headers,
            body: jsonEncode({'plugin': plugin, 'action': action}))
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'plugin consent');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Hooks manager (SETTINGS-HOOKS): snapshot aturan aktif + statistik
  /// fire dari GET /v1/hooks.
  /// Agent algorithm config (fase 56 fase B): snapshot whitelist
  /// `GET /v1/config/agent` + patch tervalidasi `PATCH /v1/config/agent`.
  Future<Map<String, dynamic>> fetchAgentConfig() async {
    final res = await _http
        .get(_u('/v1/config/agent'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'agent config');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> patchAgentConfig(
    Map<String, dynamic> updates,
  ) async {
    final res = await _http
        .patch(
          _u('/v1/config/agent'),
          headers: _headers,
          body: jsonEncode({'updates': updates}),
        )
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'patch agent config');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> fetchHooks() async {
    final res = await _http
        .get(_u('/v1/hooks'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'hooks');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> addHook(Map<String, dynamic> body) async {
    final res = await _http
        .post(_u('/v1/hooks'), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'add hook');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> updateHook(
    int index,
    Map<String, dynamic> body,
  ) async {
    final res = await _http
        .patch(_u('/v1/hooks/$index'), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'update hook');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> deleteHook(int index) async {
    final res = await _http
        .delete(_u('/v1/hooks/$index'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'delete hook');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> testHook(int index) async {
    final res = await _http
        .post(_u('/v1/hooks/test'),
            headers: _headers,
            body: jsonEncode({'index': index}))
        .timeout(const Duration(seconds: 30));
    _throwIf(res, 'test hook');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Tool hooks (GUI-PH, docs/26 §4): CRUD aturan pre/post tool di atas
  /// REST `GET/POST/PATCH/DELETE /v1/tool-hooks*`.
  Future<Map<String, dynamic>> fetchToolHooks() async {
    final res = await _http
        .get(_u('/v1/tool-hooks'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'tool hooks');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> addToolHook(Map<String, dynamic> body) async {
    final res = await _http
        .post(_u('/v1/tool-hooks'), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'add tool hook');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> updateToolHook(
    int index,
    Map<String, dynamic> body,
  ) async {
    final res = await _http
        .patch(_u('/v1/tool-hooks/$index'),
            headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'update tool hook');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> deleteToolHook(int index) async {
    final res = await _http
        .delete(_u('/v1/tool-hooks/$index'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'delete tool hook');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Status integrasi (GUI-P0): webhook inbound + webhook GitHub + feeds.
  Future<Map<String, dynamic>> fetchIntegrations() async {
    final res = await _http
        .get(_u('/v1/integrations'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'integrations');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Watchlist feed (GUI-P0): list + add + delete + check-now.
  Future<Map<String, dynamic>> fetchFeeds() async {
    final res = await _http
        .get(_u('/v1/feeds'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'feeds');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> addFeed(String url) async {
    final res = await _http
        .post(_u('/v1/feeds'),
            headers: _headers, body: jsonEncode({'url': url}))
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'add feed');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<void> deleteFeed(String id) async {
    final res = await _http
        .delete(_u('/v1/feeds/$id'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'delete feed');
  }

  Future<Map<String, dynamic>> checkFeed(String id) async {
    final res = await _http
        .post(_u('/v1/feeds/$id/check'), headers: _headers)
        .timeout(const Duration(seconds: 30));
    _throwIf(res, 'check feed');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Digest harian deterministik (F5) untuk card dashboard.
  Future<Map<String, dynamic>> fetchDigest() async {
    final res = await _http
        .get(_u('/v1/digest'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'digest');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Training pipeline AI lokal (T0–T5, docs/21): status consent + config,
  /// grant/revoke scope, build dataset, induksi workflow, unlearning.
  Future<Map<String, dynamic>> fetchTrainingStatus() async {
    final res = await _http
        .get(_u('/v1/training'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'training status');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> setTrainingConsent(
    String action,
    String scope, {
    String actor = 'gui',
  }) async {
    final res = await _http
        .post(_u('/v1/training/consent'),
            headers: _headers,
            body: jsonEncode({
              'action': action,
              'scope': scope,
              'actor': actor,
            }))
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'training consent');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> buildTrainingDataset(
    Map<String, dynamic> body,
  ) async {
    final res = await _http
        .post(_u('/v1/training/build'), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 120));
    _throwIf(res, 'training build');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> induceWorkflows(
    Map<String, dynamic> body,
  ) async {
    final res = await _http
        .post(_u('/v1/training/induce'), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 120));
    _throwIf(res, 'training induce');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> unlearnTraining(
    Map<String, dynamic> body,
  ) async {
    final res = await _http
        .post(_u('/v1/training/unlearn'), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 30));
    _throwIf(res, 'training unlearn');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Bot manager (GUI-P1-04). Backend memakai error model typed
  /// (401/400/404/409/501), jadi cukup `_throwIf`.
  Future<List<Map<String, dynamic>>> listBots() async {
    final res = await _http
        .get(_u('/v1/bots'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'bots');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final list = json['bots'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> createBot(Map<String, dynamic> body) async {
    final res = await _http
        .post(_u('/v1/bots'), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'create bot');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> updateBot(
    String id,
    Map<String, dynamic> body,
  ) async {
    final safeId = Uri.encodeComponent(id);
    final res = await _http
        .patch(_u('/v1/bots/$safeId'), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'update bot');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<bool> deleteBot(String id) async {
    final safeId = Uri.encodeComponent(id);
    final res = await _http
        .delete(_u('/v1/bots/$safeId'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    if (res.statusCode >= 400) return false;
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return json['deleted'] == true;
  }

  Future<Map<String, String>> listBotBindings() async {
    final res = await _http
        .get(_u('/v1/bots/bindings'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'bot bindings');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final raw = json['bindings'] as Map? ?? const {};
    return <String, String>{
      for (final e in raw.entries) e.key: '${e.value}',
    };
  }

  /// Security Center (GUI-P1-10): snapshot status keamanan konsolidasi
  /// (read-only, tanpa nilai rahasia).
  Future<Map<String, dynamic>> fetchSecurity() async {
    final res = await _http
        .get(_u('/v1/security'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'security');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// AI governance draft controls yang sudah disediakan daemon.
  Future<Map<String, dynamic>> fetchGovernance() async {
    final res = await _http
        .get(_u('/v1/governance'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'governance');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> initializeGovernance() async {
    final res = await _http
        .post(_u('/v1/governance/init'), headers: _headers)
        .timeout(const Duration(seconds: 30));
    _throwIf(res, 'governance init');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> createGovernanceIncident(
    Map<String, dynamic> body,
  ) async {
    final res = await _http
        .post(
          _u('/v1/governance/incidents'),
          headers: _headers,
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 30));
    _throwIf(res, 'governance incident');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> resolveGovernanceIncident(
    String id,
    Map<String, dynamic> body,
  ) async {
    final res = await _http
        .post(
          _u('/v1/governance/incidents/${Uri.encodeComponent(id)}/resolve'),
          headers: _headers,
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 30));
    _throwIf(res, 'governance incident resolve');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> recordGovernanceEvaluation(
    Map<String, dynamic> body,
  ) async {
    final res = await _http
        .post(
          _u('/v1/governance/evaluations'),
          headers: _headers,
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 30));
    _throwIf(res, 'governance evaluation');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// docs/83 — status TLS dashboard; null bila daemon belum mengaktifkan
  /// `api.tls` (501 fail-closed) atau offline — kartu GUI cukup disembunyikan.
  Future<Map<String, dynamic>?> fetchTlsStatus() async {
    try {
      final res = await _http
          .get(_u('/v1/tls/status'), headers: _headers)
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 501 || res.statusCode == 404) return null;
      _throwIf(res, 'tls status');
      return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    } on ApiError {
      return null;
    }
  }

  /// docs/83 — URL publik unduh CA (tanpa auth, pra-trust) untuk launcher.
  Uri tlsCaUrl() => _u('/v1/tls/ca');

  /// docs/83 — URL publik profil iOS .mobileconfig (hanya root CA).
  Uri tlsMobileconfigUrl() => _u('/v1/tls/mobileconfig');

  /// docs/83 — pasang root CA ke trust store OS (prompt admin/UAC oleh OS).
  Future<Map<String, dynamic>> installTrustedCa() async {
    final res = await _http
        .post(_u('/v1/tls/install-trust'), headers: _headers)
        .timeout(const Duration(seconds: 120));
    _throwIf(res, 'tls install-trust');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> fetchTtsProviders() async {
    final res = await _http
        .get(_u('/v1/voice/tts/providers'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'voice tts providers');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return [
      for (final item in json['providers'] as List? ?? const [])
        Map<String, dynamic>.from(item as Map),
    ];
  }

  /// docs/84 — sintesis TTS via daemon (`POST /v1/voice/tts`); null bila
  /// voice daemon tidak aktif (501/404) → GUI jatuh ke `flutter_tts`.
  Future<Map<String, dynamic>?> synthesizeTts(
    String text, {
    String? voice,
    String? model,
  }) async {
    try {
      final res = await _http
          .post(
            _u('/v1/voice/tts'),
            headers: _headers,
            body: jsonEncode({
              'text': text,
              if (voice != null && voice.trim().isNotEmpty) 'voice': voice,
              if (model != null && model.trim().isNotEmpty) 'model': model,
            }),
          )
          .timeout(const Duration(seconds: 30));
      if (res.statusCode == 501 || res.statusCode == 404) return null;
      _throwIf(res, 'voice tts');
      return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    } on ApiError {
      return null;
    }
  }

  Future<Map<String, dynamic>> requestDeviceChallenge(String deviceId) async {
    final res = await _http
        .post(
          _u('/v1/device/challenge'),
          headers: _headers,
          body: jsonEncode({'device_id': deviceId}),
        )
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'device challenge');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> authenticateDevice(
    String deviceId,
    String nonce,
    String signature,
  ) async {
    final res = await _http
        .post(
          _u('/v1/device/auth'),
          headers: _headers,
          body: jsonEncode({
            'device_id': deviceId,
            'nonce': nonce,
            'signature': signature,
          }),
        )
        .timeout(const Duration(seconds: 30));
    _throwIf(res, 'device auth');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// docs/83 — terbitkan sertifikat klien + PKCS#12 untuk [deviceId].
  Future<Map<String, dynamic>> issueClientCert(
    String deviceId, {
    String password = '',
  }) async {
    final res = await _http
        .post(
          _u('/v1/tls/clients'),
          headers: _headers,
          body: jsonEncode({
            'device_id': deviceId,
            if (password.isNotEmpty) 'password': password,
          }),
        )
        .timeout(const Duration(seconds: 60));
    _throwIf(res, 'tls clients');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<String> fetchClientMobileConfig(
    String deviceId, {
    String password = '',
    int days = 365,
  }) async {
    final safeDeviceId = deviceId.trim();
    if (safeDeviceId.isEmpty) {
      throw ArgumentError.value(deviceId, 'deviceId', 'must not be empty');
    }
    if (days < 1 || days > 3650) {
      throw ArgumentError.value(days, 'days', 'must be between 1 and 3650');
    }
    final res = await _http
        .post(
          _u('/v1/tls/clients/mobileconfig'),
          headers: _headers,
          body: jsonEncode({
            'device_id': safeDeviceId,
            if (password.isNotEmpty) 'password': password,
            'days': days,
          }),
        )
        .timeout(const Duration(seconds: 60));
    _throwIf(res, 'tls client mobileconfig');
    if (core.decodeHttpResponseText(res.bodyBytes, res.headers).isEmpty) {
      throw StateError('empty TLS client mobileconfig response');
    }
    return core.decodeHttpResponseText(res.bodyBytes, res.headers);
  }

  /// Audit query browser (GUI-P1-11): GET /v1/audit dengan filter via
  /// query string (tool/session/risk/verdict/taint/since/until/limit/offset).
  Future<Map<String, dynamic>> queryAudit(Map<String, String> query) async {
    final res = await _http
        .get(_u('/v1/audit').replace(queryParameters: query),
            headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'audit');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Artifacts browser (GUI-P2-04, read-only): list/read/diff workspace.
  Future<Map<String, dynamic>> listArtifacts(String dir) async {
    final path =
        '/v1/artifacts${dir.isEmpty ? '' : '?dir=${Uri.encodeQueryComponent(dir)}'}';
    final res = await _http
        .get(_u(path), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'artifacts');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> uploadAsset(
    List<int> bytes,
    String mime, {
    String? filename,
  }) async {
    final res = await _http
        .post(
          _u('/v1/assets'),
          headers: _headers,
          body: jsonEncode({
            'mime': mime,
            'data_base64': base64Encode(bytes),
            if (filename != null && filename.isNotEmpty)
              'filename': filename,
          }),
        )
        .timeout(const Duration(seconds: 120));
    _throwIf(res, 'asset upload');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> readArtifact(String path) async {
    final res = await _http
        .get(_u('/v1/artifacts/read?path=${Uri.encodeQueryComponent(path)}'),
            headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'artifacts read');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> diffArtifact(String path) async {
    final res = await _http
        .get(_u('/v1/artifacts/diff?path=${Uri.encodeQueryComponent(path)}'),
            headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'artifacts diff');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Hermes S7: publish/share artifact — snapshot read-only di
  /// `.tiko/published/` milik runtime daemon.
  Future<Map<String, dynamic>> publishArtifact(
    String path, {
    String sessionId = '',
  }) async {
    final res = await _http
        .post(
          _u('/v1/artifacts/publish'),
          headers: _headers,
          body: jsonEncode({'path': path, 'session_id': sessionId}),
        )
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'artifacts publish');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Hermes S7: unduh byte mentah file workspace (termasuk biner).
  Future<DownloadedArtifact> downloadArtifact(String path) async {
    final res = await _http
        .get(_u('/v1/artifacts/download?path=${Uri.encodeQueryComponent(path)}'),
            headers: _headers)
        .timeout(const Duration(seconds: 30));
    _throwIf(res, 'artifacts download');
    var filename = 'artifact';
    final disposition = res.headers['content-disposition'];
    final match = RegExp('filename="([^"]+)"').firstMatch(disposition ?? '');
    if (match != null) filename = Uri.decodeComponent(match.group(1)!);
    return DownloadedArtifact(filename: filename, bytes: res.bodyBytes);
  }

  /// Run-inspector (GUI-P2-04, read-only): snapshot turn aktif + riwayat.
  Future<Map<String, dynamic>> listRuns() async {
    final res = await _http
        .get(_u('/v1/runs'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'runs');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> listAgentRuns() async {
    final res = await _http
        .get(_u('/v1/agentic/runs'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'agentic runs');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> resumeAgentRun(String id) async {
    final res = await _http
        .post(
          _u('/v1/agentic/runs/${Uri.encodeComponent(id)}/resume'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 130));
    _throwIf(res, 'agentic run resume');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> replayAgentRun(String id) async {
    final res = await _http
        .post(
          _u('/v1/agentic/runs/${Uri.encodeComponent(id)}/replay'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 130));
    _throwIf(res, 'agentic run replay');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// A2UI surfaces (Fase E3): daftar snapshot surface per sesi.
  Future<List<Map<String, dynamic>>> listSurfaces({String? sessionKey}) async {
    final q = sessionKey == null || sessionKey.isEmpty
        ? ''
        : '?session_key=${Uri.encodeQueryComponent(sessionKey)}';
    final res = await _http
        .get(_u('/v1/surfaces$q'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'surfaces');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final list = json['surfaces'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Laporan run team Fase C (GUI): `GET /v1/teams/runs` terbaru dulu.
  Future<List<Map<String, dynamic>>> listTeamRuns() async {
    final res = await _http
        .get(_u('/v1/teams/runs'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'team runs');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final list = json['runs'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Mission Control (swarm mode): snapshot live run orkestra tim dari
  /// registri runtime `GET /v1/teams/runs/live` (terbaru dulu).
  Future<List<Map<String, dynamic>>> listTeamLiveRuns() async {
    final res = await _http
        .get(_u('/v1/teams/runs/live'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'team live runs');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final list = json['runs'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Papan misi (F21): kartu kanban berjudul 'Misi: ' saja.
  Future<List<Map<String, dynamic>>> listMissionCards() async {
    final all = await listTasks();
    return all.where((t) => (t['title'] ?? '').startsWith('Misi: ')).toList();
  }

  /// Papan misi (F21): snapshot status loop autopilot.
  Future<Map<String, dynamic>> fetchMissionAutopilot() async {
    final res = await _http
        .get(_u('/v1/mission/autopilot'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'mission autopilot');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Papan misi (F21): jeda/lanjutkan loop autopilot; false bila 501.
  Future<bool> missionAutopilotSetPaused(bool pause) async {
    final res = await _http
        .post(_u('/v1/mission/autopilot/${pause ? 'pause' : 'resume'}'),
            headers: _headers)
        .timeout(const Duration(seconds: 10));
    if (res.statusCode == 501) return false;
    _throwIf(res, 'mission autopilot pause/resume');
    return true;
  }

  /// Papan misi (F21): pemicu scan (usulkan kartu misi dari sinyal).
  Future<Map<String, dynamic>> triggerMissionScan() async {
    final res = await _http
        .post(_u('/v1/mission/scan'), headers: _headers)
        .timeout(const Duration(seconds: 120));
    _throwIf(res, 'mission scan');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Papan misi (F21): klaim + kerjakan satu kartu misi; false bila 501.
  Future<bool> executeMission({String? cardId}) async {
    final res = await _http
        .post(
          _u('/v1/mission/execute'),
          headers: _headers,
          body: jsonEncode(cardId == null ? <String, dynamic>{} : {
                'card_id': cardId,
              }),
        )
        .timeout(const Duration(seconds: 900));
    if (res.statusCode == 501) return false;
    _throwIf(res, 'mission execute');
    return true;
  }

  /// Papan misi (F21): kebijakan retensi sinyal + entrinya.
  Future<Map<String, dynamic>> fetchMissionRetention() async {
    final res = await _http
        .get(_u('/v1/mission/retention'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'mission retention');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Papan misi (F21): reset kebijakan retensi (satu kunci atau semua).
  Future<bool> resetMissionRetention({String? key}) async {
    final res = await _http
        .post(
          _u('/v1/mission/retention/reset'),
          headers: _headers,
          body: jsonEncode(key == null ? <String, dynamic>{} : {'key': key}),
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode == 501) return false;
    _throwIf(res, 'mission retention reset');
    return true;
  }

  /// Mission Control: pembatalan kooperatif run tim
  /// `POST /v1/teams/runs/cancel`; false bila run tak dikenal/sudah selesai.
  Future<bool> cancelTeamRun(String runId) async {
    final res = await _http
        .post(
          _u('/v1/teams/runs/cancel'),
          headers: _headers,
          body: jsonEncode({'run_id': runId}),
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode == 404) return false;
    _throwIf(res, 'cancel team run');
    return true;
  }

  /// Detail surface (dengan body komponen + data model); null bila 404.
  Future<Map<String, dynamic>?> getSurface(String surfaceId) async {
    final safeId = Uri.encodeComponent(surfaceId);
    final res = await _http
        .get(_u('/v1/surfaces/$safeId'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    if (res.statusCode == 404) return null;
    _throwIf(res, 'surface $surfaceId');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Hapus surface; false bila 404 / gagal HTTP >= 400.
  Future<bool> deleteSurface(String surfaceId) async {
    final safeId = Uri.encodeComponent(surfaceId);
    final res = await _http
        .delete(_u('/v1/surfaces/$safeId'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    if (res.statusCode >= 400) return false;
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return json['ok'] == true;
  }

  /// Automation / cron CRUD (GUI-P1-09). Backend memakai error model
  /// typed (400/404/501), jadi cukup `_throwIf`.
  Future<List<Map<String, dynamic>>> listJobs() async {
    final res = await _http
        .get(_u('/v1/jobs'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'jobs');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final list = json['jobs'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<List<Map<String, dynamic>>> listDeadLetters() async {
    final res = await _http
        .get(_u('/v1/jobs/dead-letters'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'dead letters');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final list = json['dead_letters'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<void> replayDeadLetter(String id) async {
    final res = await _http
        .post(
          _u('/v1/jobs/${Uri.encodeComponent(id)}/dead-letter/replay'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'replay dead letter');
  }

  Future<void> discardDeadLetter(String id) async {
    final res = await _http
        .post(
          _u('/v1/jobs/${Uri.encodeComponent(id)}/dead-letter/discard'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'discard dead letter');
  }

  Future<Map<String, dynamic>> createJob(Map<String, dynamic> body) async {
    final res = await _http
        .post(_u('/v1/jobs'), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'create job');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> updateJob(
    String id,
    Map<String, dynamic> body,
  ) async {
    final safeId = Uri.encodeComponent(id);
    final res = await _http
        .patch(_u('/v1/jobs/$safeId'), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 10));
    _throwIf(res, 'update job');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<bool> deleteJob(String id) async {
    final safeId = Uri.encodeComponent(id);
    final res = await _http
        .delete(_u('/v1/jobs/$safeId'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    if (res.statusCode >= 400) return false;
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return json['deleted'] == true;
  }

  /// Run now: majukan `next_run` job sehingga tick scheduler berikutnya
  /// (≤20s) mengklaimnya; false bila id asing atau job sedang busy.
  Future<Map<String, dynamic>?> runJobNow(String id) async {
    final safeId = Uri.encodeComponent(id);
    final res = await _http
        .post(_u('/v1/jobs/$safeId/run'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    if (res.statusCode >= 400) return null;
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<bool> bindBot(String botId, String sessionId) async {
    final safeId = Uri.encodeComponent(botId);
    final res = await _http
        .post(_u('/v1/bots/$safeId/bind'),
            headers: _headers, body: jsonEncode({'session_id': sessionId}))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode >= 400) return false;
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return json['ok'] == true;
  }

  Future<bool> unbindBot(String botId, String sessionId) async {
    final safeId = Uri.encodeComponent(botId);
    final res = await _http
        .post(_u('/v1/bots/$safeId/unbind'),
            headers: _headers, body: jsonEncode({'session_id': sessionId}))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode >= 400) return false;
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return json['ok'] == true;
  }

  Future<List<Map<String, dynamic>>> listMemories() async {
    final res = await _http.get(_u('/v1/memories'), headers: _headers);
    _throwIf(res, 'memories');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    final list = json['memories'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<bool> deleteMemory(String id) async {
    final safeId = Uri.encodeComponent(id);
    final res = await _http.delete(_u('/v1/memories/$safeId'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    if (res.statusCode >= 400) return false;
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return json['deleted'] == true;
  }

  Future<bool> reviewMemory(String id, {required bool approve}) async {
    final safeId = Uri.encodeComponent(id);
    final res = await _http.post(
      _u('/v1/memories/$safeId/review'),
      headers: _headers,
      body: jsonEncode({'approve': approve}),
    ).timeout(const Duration(seconds: 10));
    if (res.statusCode >= 400) return false;
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return json['ok'] == true;
  }

  Future<bool> editMemory(
    String id, {
    required String text,
    String? ownerKey,
  }) async {
    final safeId = Uri.encodeComponent(id);
    final res = await _http.patch(
      _u('/v1/memories/$safeId'),
      headers: _headers,
      body: jsonEncode({
        'text': text,
        if (ownerKey != null) 'owner_key': ownerKey,
      }),
    ).timeout(const Duration(seconds: 10));
    _throwIf(res, 'edit memory');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return json['ok'] == true;
  }

  /// Memory Explorer (GUI-P1-12): isi kurasi MEMORY.md/USER.md + budget.
  Future<Map<String, dynamic>> memoryCurated() async {
    final res = await _http
        .get(_u('/v1/memory/curated'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'memory curated');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Ganti penuh satu file kurasi ('memory'/'user'); backend menolak bila
  /// gabungan melebihi anggaran karakter (400).
  Future<Map<String, dynamic>> updateMemoryCurated(
    String file,
    String text,
  ) async {
    final res = await _http
        .patch(_u('/v1/memory/curated'),
            headers: _headers, body: jsonEncode({'file': file, 'text': text}))
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'update memory curated');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  /// Entri memori berlapis; [query] non-empty memakai retrieval, [limit]
  /// dibatasi backend 1..500.
  Future<Map<String, dynamic>> memoryLayers({String? query, int? limit}) async {
    final q = <String>[
      if (query != null && query.isNotEmpty)
        'q=${Uri.encodeQueryComponent(query)}',
      if (limit != null) 'limit=$limit',
    ];
    final path =
        '/v1/memory/layers${q.isEmpty ? '' : '?${q.join('&')}'}';
    final res = await _http
        .get(_u(path), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'memory layers');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> addLayerEntry(Map<String, dynamic> body) async {
    final res = await _http
        .post(_u('/v1/memory/layers'), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'add layer entry');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<bool> deleteLayerEntry(String id) async {
    final safeId = Uri.encodeComponent(id);
    final res = await _http
        .delete(_u('/v1/memory/layers/$safeId'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (res.statusCode >= 400) return false;
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return json['ok'] == true;
  }

  /// Sumber RAG dikelompokkan per dokumen; read-only.
  Future<Map<String, dynamic>> memoryRag() async {
    final res = await _http
        .get(_u('/v1/memory/rag'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _throwIf(res, 'memory rag');
    return jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
  }

  Future<String> sendMessage(
    String text, {
    String sessionKey = 'flutter:default',
    List<ChatAttachmentPayload> attachments = const [],
  }) async {
    final res = await _http
        .post(
          _u('/v1/messages'),
          headers: _headers,
          body: jsonEncode({
            'text': text,
            'session_key': sessionKey,
            'user_key': 'flutter',
            if (attachments.isNotEmpty)
              'attachments': [for (final a in attachments) a.toPayload()],
          }),
        )
        .timeout(const Duration(seconds: 180));
    _throwIf(res, 'messages');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return json['text'] as String? ?? '';
  }

  /// Typed GenUI action (GUI-P0-04): kirim aksi form/tombol ke endpoint
  /// tervalidasi daemon. Melempar exception bila ditolak (400) atau daemon
  /// lama tanpa dukungan (501).
  Future<String> submitUiAction(
    String sessionKey,
    String actionId,
    Map<String, dynamic> values, {
    String? surfaceId,
  }) async {
    final res = await _http
        .post(
          _u('/v1/ui/actions'),
          headers: _headers,
          body: jsonEncode({
            'session_key': sessionKey,
            'action_id': actionId,
            'values': values,
            if (surfaceId != null) 'surface_id': surfaceId,
          }),
        )
        .timeout(const Duration(seconds: 180));
    _throwIf(res, 'ui actions');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return json['text'] as String? ?? '';
  }

  Future<void> respondConfirm(String id, bool allow) async {
    final ok = await decideApproval(id, allow);
    if (!ok) throw StateError('Approval $id tidak lagi pending atau kedaluwarsa.');
  }

  /// Plan gate (P2, docs/26 §P2): daftar rencana (status awaiting_approval
  /// hingga done) — GUI kini terhubung, sebelumnya hanya HTTP manual.
  Future<List<Map<String, dynamic>>> plans({String? sessionId}) async {
    final q = sessionId == null || sessionId.isEmpty
        ? ''
        : '?session_id=${Uri.encodeQueryComponent(sessionId)}';
    final res = await _http.get(_u('/v1/plans$q'), headers: _headers);
    _throwIf(res, 'plans');
    final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
    return [
      for (final item in (json['plans'] as List<dynamic>? ?? const []))
        Map<String, dynamic>.from(item as Map),
    ];
  }

  /// Keputusan plan gate: kembalikan record ter-update, atau `null` bila
  /// rencana tidak ditemukan/kedaluwarsa (fail-closed, tanpa klaim palsu).
  Future<Map<String, dynamic>?> decidePlan(String id, bool approve) async {
    final safeId = Uri.encodeComponent(id);
    final res = await _http
        .post(
          _u('/v1/plans/$safeId'),
          headers: _headers,
          body: jsonEncode({'approve': approve}),
        )
        .timeout(const Duration(seconds: 30));
    if (res.statusCode == 404) return null;
    _throwIf(res, 'plan decision');
    return Map<String, dynamic>.from(jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map);
  }

  /// Live push event runtime (WebSocket `/v1/stream`): hanya frame
  /// `{'type': 'event', 'event': {...}}` yang di-yield; frame lain
  /// (typing/text/done/confirm/confirm_result) diabaikan agar feed admin
  /// tidak tercemar percakapan. Tidak ada pesan yang dikirim lewat socket
  /// ini, sehingga server tidak menutup koneksi setelah satu turn.
  /// Koneksi yang putus mengalirkan onDone/onError — reconnection adalah
  /// tanggung jawab pemanggil (AdminEventFeed).
  Stream<Map<String, dynamic>> streamEvents() async* {
    final base = baseUrl.replaceAll(RegExp(r'/$'), '');
    final wsBase = base.startsWith('https')
        ? base.replaceFirst('https', 'wss')
        : base.replaceFirst('http', 'ws');
    final ticket = await _requestStreamTicket(base);
    final uri = Uri.parse('$wsBase/v1/stream').replace(
      queryParameters: ticket == null ? {} : {'ticket': ticket},
    );
    final channel = WebSocketChannel.connect(uri);
    try {
      await channel.ready.timeout(const Duration(seconds: 10));
      await for (final raw in channel.stream) {
        if (raw is! String) continue;
        final Map<String, dynamic> frame;
        try {
          frame = jsonDecode(raw) as Map<String, dynamic>;
        } catch (_) {
          continue;
        }
        if (frame['type'] != 'event') continue;
        final event = frame['event'];
        if (event is Map<String, dynamic>) yield event;
      }
    } finally {
      try {
        await channel.sink
            .close()
            .timeout(const Duration(seconds: 5), onTimeout: () {});
      } catch (_) {
        // best-effort
      }
    }
  }

  Stream<Map<String, dynamic>> streamChat(
    String text, {
    String sessionKey = 'flutter:default',
    List<ChatAttachmentPayload> attachments = const [],
  }) async* {
    final base = baseUrl.replaceAll(RegExp(r'/$'), '');
    final wsBase = base.startsWith('https')
        ? base.replaceFirst('https', 'wss')
        : base.replaceFirst('http', 'ws');
    final ticket = await _requestStreamTicket(base);
    final uri = Uri.parse('$wsBase/v1/stream').replace(
      queryParameters: ticket == null ? {} : {'ticket': ticket},
    );
    final channel = WebSocketChannel.connect(uri);
    try {
      await channel.ready.timeout(const Duration(seconds: 10));
      channel.sink.add(jsonEncode({
        'text': text,
        'session_key': sessionKey,
        'user_key': 'flutter',
        if (attachments.isNotEmpty)
          'attachments': [for (final a in attachments) a.toPayload()],
      }));
      await for (final raw in channel.stream.timeout(const Duration(seconds: 180))) {
        if (raw is String) {
          // Frame teks yang bukan JSON valid (mis. halaman error proxy)
          // dilaporkan sebagai event error — sama seperti frame binary —
          // bukan melempar exception yang mematikan stream chat.
          final Map<String, dynamic> frame;
          try {
            frame = Map<String, dynamic>.from(jsonDecode(raw) as Map);
          } catch (_) {
            yield <String, dynamic>{
              'type': 'error',
              'message': 'frame tidak valid (bukan JSON)',
            };
            continue;
          }
          yield frame;
        } else {
          yield <String, dynamic>{'type': 'error', 'message': 'bad frame'};
        }
      }
    } finally {
      // Teardown tidak boleh menggantung: bila upgrade gagal atau koneksi
      // putus mendadak, sink.close() bisa menunggu close frame yang tidak
      // pernah datang. Batasi dengan timeout dan abaikan kegagalannya —
      // error asli tetap diangkat ke pemanggil.
      try {
        await channel.sink
            .close()
            .timeout(const Duration(seconds: 5), onTimeout: () {});
      } catch (_) {
        // best-effort
      }
    }
  }

  /// C4 Chat-UX: minta pembatalan turn aktif via WS `{type: cancel}` di
  /// koneksi sekali-pakai (pembatalan registri per-sesi di daemon, jadi
  /// tidak harus lewat koneksi turn yang sedang berjalan). Return true bila
  /// daemon mengonfirmasi sinyal stop terkirim — kooperatif, bukan paksa.
  Future<bool> cancelTurn(String sessionKey) async {
    final base = baseUrl.replaceAll(RegExp(r'/$'), '');
    final wsBase = base.startsWith('https')
        ? base.replaceFirst('https', 'wss')
        : base.replaceFirst('http', 'ws');
    final ticket = await _requestStreamTicket(base);
    final uri = Uri.parse('$wsBase/v1/stream').replace(
      queryParameters: ticket == null ? {} : {'ticket': ticket},
    );
    WebSocketChannel? channel;
    try {
      channel = WebSocketChannel.connect(uri);
      await channel.ready.timeout(const Duration(seconds: 5));
      channel.sink.add(jsonEncode({
        'type': 'cancel',
        'session_key': sessionKey,
      }));
      final raw = await channel.stream.first.timeout(const Duration(seconds: 5));
      if (raw is! String) return false;
      final frame = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      return frame['type'] == 'cancel_ack' && frame['ok'] == true;
    } catch (_) {
      return false;
    } finally {
      try {
        await channel?.sink
            .close()
            .timeout(const Duration(seconds: 3), onTimeout: () {});
      } catch (_) {
        // best-effort
      }
    }
  }

  void _throwIf(http.Response res, String what) {
    if (res.statusCode >= 400) {
      throw ApiError.fromResponse(res.statusCode, core.decodeHttpResponseText(res.bodyBytes, res.headers));
    }
  }

  /// Exchanges the Bearer token for a short-lived one-time stream ticket.
  /// The main token never travels in a URL query.
  Future<String?> _requestStreamTicket(String base) async {
    try {
      final res = await _http
          .post(Uri.parse('$base/v1/auth/ticket'), headers: _headers)
          .timeout(const Duration(seconds: 10));
      if (res.statusCode >= 400) return null;
      final json = jsonDecode(core.decodeHttpResponseText(res.bodyBytes, res.headers)) as Map<String, dynamic>;
      return json['ticket'] as String?;
    } catch (_) {
      return null;
    }
  }

  void close() => _http.close();
}
