import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:agent_core/agent_core.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'webhook_endpoint.dart';
import 'skill_api.dart';

typedef MessageHandler = Future<String> Function(InboundMessage message);

/// C4 Chat-UX: handler dengan jalur progress — frame `Map` dikirim langsung
/// ke klien WS pemesan saat turn berjalan (`chat.status`, `chat.tool`, dll).
typedef MessageHandlerWithProgress =
    Future<String> Function(
      InboundMessage message,
      void Function(Map<String, dynamic> frame) progress,
    );

/// Exception yang dilempar callback API untuk memetakan kegagalan domain
/// (convlict/not found/dsb.) ke respons HTTP typed via [_error] alih-alih
/// 500 generik. (GUI-P1-04)
class ApiRequestException implements Exception {
  ApiRequestException(this.status, this.code, this.message);

  final int status;
  final String code;
  final String message;

  @override
  String toString() => 'ApiRequestException($status, $code): $message';
}

/// HTTP + WebSocket API + static web UI for beginners.
/// Batasi ukuran body request; melewati batas dibalas 413.
Stream<List<int>> boundedRequestBody(
  Stream<List<int>> source, {
  int maxBytes = 16 * 1024 * 1024,
}) {
  var total = 0;
  return source.map((chunk) {
    total += chunk.length;
    if (total > maxBytes) {
      throw ApiRequestException(
        413,
        'invalid_request',
        'body melebihi $maxBytes byte',
      );
    }
    return chunk;
  });
}

class HttpApiServer {
  HttpApiServer({
    required this.onMessage,
    required this.authToken,
    this.apiKeys = const {},
    this.apiClientIds = const {},
    this.host = '127.0.0.1',
    this.port = 8787,
    this.allowedHosts = const <String>[],
    this.uiCookieLan = false,
    this.securityContext,
    this.tlsPort = 0,
    this.requireMtls = false,
    this.caCertProvider,
    this.tlsTrustInstaller,
    this.tlsStatusProvider,
    this.clientCertsLister,
    this.clientCertIssuer,
    this.mobileConfigProvider,
    this.clientMobileConfigProvider,
    this.deviceChallengeIssuer,
    this.deviceAuthVerifier,
    this.ownAddressesProvider = _defaultOwnAddresses,
    this.statusProvider,
    this.listMemories,
    this.deleteMemory,
    this.reviewMemory,
    this.editMemory,
    this.webRoot,
    this.listSessions,
    this.sessionSearch,
    this.sessionMessages,
    this.uiActionHandler,
    this.surfacesProvider,
    this.surfaceGetter,
    this.surfaceCreator,
    this.surfaceDeleter,
    this.deleteSession,
    this.renameSession,
    this.updateSession,
    this.deleteSessions,
    this.duplicateSession,
    this.exportSession,
    this.doctorProvider,
    this.capabilitiesProvider,
    this.eventsProvider,
    this.listApprovals,
    this.decideApproval,
    this.listPlans,
    this.decidePlan,
    this.eventStream,
    this.onShutdown,
    this.webhookEndpoint,
    this.skillApi,
    this.tasksProvider,
    this.taskMutator,
    this.missionExecutor,
    this.missionScanner,
    this.missionAutopilotSnapshot,
    this.missionAutopilotPause,
    this.missionAutopilotResume,
    this.missionRetentionProvider,
    this.missionRetentionReset,
    this.logsProvider,
    this.logContentProvider,
    this.listBots,
    this.getBot,
    this.createBot,
    this.updateBot,
    this.deleteBot,
    this.listBotBindings,
    this.bindBot,
    this.unbindBot,
    this.swarmSnapshotProvider,
    this.teamsProvider,
    this.getTeam,
    this.createTeam,
    this.updateTeam,
    this.deleteTeam,
    this.teamRunsProvider,
    this.teamRunStarter,
    this.teamLiveProvider,
    this.cancelTeamRun,
    this.providersProvider,
    this.providerModels,
    this.allProviderModelsProvider,
    this.providerModelPullHandler,
    this.sessionProviderSetter,
    this.voiceTtsProvider,
    this.voiceTtsProvidersProvider,
    this.providerConfigProvider,
    this.providerConfigWriter,
    this.providerConfigDeleter,
    this.providerDefaultWriter,
    this.providerRevisionsProvider,
    this.providerRollbackHandler,
    this.providerTestHandler,
    this.providerPresetsProvider,
    this.providerReloadHandler,
    this.mcpConfigProvider,
    this.mcpHealthProvider,
    this.mcpConfigWriter,
    this.mcpConfigDeleter,
    this.mcpRegistrySearchHandler,
    this.mcpRegistryPreviewHandler,
    this.mcpEnabledSetter,
    this.toolEnabledSetter,
    this.agentConfigProvider,
    this.agentConfigWriter,
    this.pluginProvider,
    this.pluginConsentSetter,
    this.hooksSnapshotProvider,
    this.hookAddProvider,
    this.hookUpdateProvider,
    this.hookDeleteProvider,
    this.hookTestProvider,
    this.integrationsProvider,
    this.feedsProvider,
    this.feedAddHandler,
    this.feedDeleteHandler,
    this.feedCheckHandler,
    this.digestProvider,
    this.governanceProvider,
    this.governanceInitialize,
    this.governanceIncidentStarter,
    this.governanceIncidentResolver,
    this.governanceEvaluationStarter,
    this.trainingStatusProvider,
    this.trainingConsentSetter,
    this.trainingBuildStarter,
    this.trainingInduceStarter,
    this.trainingUnlearnHandler,
    this.channelsProvider,
    this.channelEnvSetter,
    this.backupExportHandler,
    this.backupListProvider,
    this.backupRestoreHandler,
    this.backupDataExportHandler,
    this.backupDataRestoreHandler,
    this.backupContentProvider,
    this.a2aAgentName,
    this.toolHooksSnapshotProvider,
    this.toolHookAddProvider,
    this.toolHookUpdateProvider,
    this.toolHookDeleteProvider,
    this.estopProvider,
    this.estopSetter,
    this.insightsProvider,
    this.listingDraftProvider,
    this.lessonsProvider,
    this.lessonDistillProvider,
    this.assetUploadProvider,
    this.assetGetProvider,
    this.sessionCompactor,
    this.jobsProvider,
    this.createJob,
    this.updateJob,
    this.deleteJob,
    this.runJobNow,
    this.pauseJob,
    this.deadLettersProvider,
    this.replayDeadLetter,
    this.discardDeadLetter,
    this.researchRunsProvider,
    this.researchRunGetter,
    this.researchStarter,
    this.securityProvider,
    this.auditQueryProvider,
    this.artifactsListProvider,
    this.artifactsReadProvider,
    this.artifactsDiffProvider,
    this.artifactsPublishProvider,
    this.artifactsDownloadProvider,
    this.runsProvider,
    this.agentRunsProvider,
    this.agentRunGetter,
    this.agentRunResume,
    this.agentRunReplay,
    this.memoryCuratedProvider,
    this.memoryCuratedSetProvider,
    this.memoryLayersProvider,
    this.memoryLayerAddProvider,
    this.memoryLayerDeleteProvider,
    this.memoryRagProvider,
    this.onMessageWithProgress,
    this.onCancelTurn,
    this.smartHomeProviders,
    this.smartHomeDevices,
    this.smartHomeDevice,
    this.smartHomeExecute,
    this.smartHomeAutomations,
    this.createSmartHomeAutomation,
    this.updateSmartHomeAutomation,
    this.deleteSmartHomeAutomation,
    this.runSmartHomeAutomation,
    this.smartHomeAutomationRuns,
  });

  final MessageHandler onMessage;

  /// F6 (docs/15 §7) — smart-home user-facing REST (read-only + execute).
  /// Null = smart-home tidak dikonfigurasi host (gateway balas 501).
  final Future<List<String>> Function()? smartHomeProviders;
  final Future<List<Map<String, dynamic>>> Function(String? provider)?
  smartHomeDevices;
  final Future<Map<String, dynamic>?> Function(
    String provider,
    String deviceId,
  )?
  smartHomeDevice;
  final Future<Map<String, dynamic>> Function(
    String provider,
    String deviceId,
    Map<String, dynamic> command,
  )?
  smartHomeExecute;
  final Future<List<Map<String, dynamic>>> Function()? smartHomeAutomations;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>)?
  createSmartHomeAutomation;
  final Future<Map<String, dynamic>?> Function(
    String id,
    Map<String, dynamic> body,
  )?
  updateSmartHomeAutomation;
  final Future<bool> Function(String id)? deleteSmartHomeAutomation;
  final Future<bool> Function(String id)? runSmartHomeAutomation;
  final Future<List<Map<String, dynamic>>> Function()? smartHomeAutomationRuns;

  /// C4 Chat-UX: bila diset, WS `/v1/stream` memakainya (menggantikan
  /// [onMessage]) dan meneruskan frame progress ke klien yang meminta.
  final MessageHandlerWithProgress? onMessageWithProgress;

  /// C4 Chat-UX: permintaan stop dari WS (`{type: cancel, session_key}`);
  /// kembalikan true bila sinyal pembatalan terkirim (kooperatif).
  final Future<bool> Function(String sessionKey)? onCancelTurn;
  final String authToken;

  /// API key scoped dengan role (RBAC): key → role. Role valid:
  /// `viewer` (hanya GET/HEAD), `operator` (semua method kecuali DELETE dan
  /// path destruktif), `admin` (akses penuh). Bearer token utama
  /// ([authToken]) dan cookie UI selalu setara admin. Diisi dari env
  /// `TIKO_API_KEYS` (format `key:role;key2:role2`) via [parseApiKeysSpec].
  final Map<String, String> apiKeys;

  /// Identitas klien per API key (key → client id), untuk A2A per-client
  /// auth (docs/27): task A2A dan sesi obrolan di-isolasi per klien.
  /// Diisi dari env `TIKO_API_KEYS` (segmen ketiga `key:role:client`)
  /// via [parseApiClientIds]. Key tanpa segmen ketiga mendapat id
  /// deterministik `key-<12 hex sha256(key)>` saat resolve — isolasi tetap
  /// terjadi tanpa konfigurasi tambahan.
  final Map<String, String> apiClientIds;

  /// docs/81 — hostname tambahan yang diizinkan pada Host/Origin (dari
  /// `api.allowed_hosts` / env `API_ALLOWED_HOSTS`). Default kosong =
  /// perilaku lama (loopback + bind host saja, fail-closed).
  final List<String> allowedHosts;

  /// docs/81 — gerbang eksplisit terbitkan cookie UI otomatis saat bind
  /// non-loopback (default false; perangkat LAN memakai bearer token).
  final bool uiCookieLan;

  /// docs/82 — konteks TLS opsional: bila di-set dan [tlsPort] > 0,
  /// `start()` juga membuka listener HTTPS tambahan di [tlsPort]
  /// (`HttpServer.bindSecure`) yang melayani handler yang sama. HTTP di
  /// [port] tetap hidup (akses pra-trust sertifikat, fail-closed tanpa ini).
  final SecurityContext? securityContext;

  /// docs/82 — port listener HTTPS (0 = mati walau [securityContext] ada).
  final int tlsPort;

  /// docs/127 — enforcement mTLS fail-closed: listener HTTPS di-bind dengan
  /// `requestClientCertificate: true`, setiap request tanpa sertifikat
  /// klien ditolak 401, dan listener HTTP plain dimatikan supaya
  /// enforcement tidak bisa di-bypass lewat port HTTP. Memerlukan
  /// [securityContext] yang mempercayai CA penerbit sertifikat klien dan
  /// [tlsPort] > 0; `start()` melempar [StateError] fail-closed bila tidak.
  final bool requireMtls;

  /// docs/82 — penyedia PEM sertifikat root CA lokal untuk
  /// `GET /v1/tls/ca` (tanpa auth: dipakai justru SEBELUM CA dipercaya
  /// perangkat). Null → 501 fail-closed.
  final Future<String?> Function()? caCertProvider;

  /// docs/82 — handler pemasangan CA ke trust store OS (hanya remote
  /// loopback + auth; prompt admin/UAC ditampilkan oleh OS).
  final Future<Map<String, dynamic>> Function()? tlsTrustInstaller;

  /// docs/83 — status agregat TLS (`GET /v1/tls/status`); null → 501.
  final Future<Map<String, dynamic>> Function()? tlsStatusProvider;

  /// docs/83 — daftar sertifikat klien (`GET /v1/tls/clients`); null → 501
  /// (`api.client_certs` off).
  final Future<List<Map<String, dynamic>>> Function()? clientCertsLister;

  /// docs/83 — penerbitan sertifikat klien (`POST /v1/tls/clients`,
  /// body `{device_id, password?}`); null → 501.
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  clientCertIssuer;

  /// docs/83 — profil iOS .mobileconfig (`GET /v1/tls/mobileconfig`,
  /// publik — hanya root CA, pra-trust); null → 501.
  final Future<String?> Function()? mobileConfigProvider;

  /// docs/84 — profil iOS .mobileconfig gabungan (root CA + identitas
  /// klien PKCS#12 berisi key privat) untuk `POST /v1/tls/clients/mobileconfig`
  /// (auth WAJIB — payload membawa key privat). Null → 501.
  final Future<String> Function(Map<String, dynamic> body)?
  clientMobileConfigProvider;

  /// docs/84 — penerbitan nonce challenge device auth PoP
  /// (`POST /v1/device/challenge`); null → 501.
  final Map<String, dynamic> Function(String deviceId)? deviceChallengeIssuer;

  /// docs/84 — verifikasi signature proof PoP (`POST /v1/device/auth`);
  /// null → 501.
  final Future<bool> Function(String deviceId, String nonce, String signature)?
  deviceAuthVerifier;

  /// docs/81 — daftar alamat IP IPv4 non-loopback milik mesin (di-cache 60s).
  /// Bila bind non-loopback, Host header berupa IP LAN sendiri diizinkan.
  /// Dapat disuntik untuk test deterministik.
  final Future<List<String>> Function() ownAddressesProvider;

  static Future<List<String>> _defaultOwnAddresses() async {
    try {
      return [
        for (final itf in await NetworkInterface.list())
          for (final addr in itf.addresses)
            if (!addr.isLoopback && addr.type == InternetAddressType.IPv4)
              addr.address,
      ];
    } catch (_) {
      return const <String>[];
    }
  }

  final String host;
  final int port;
  final Map<String, Object?> Function()? statusProvider;
  final Future<List<Map<String, dynamic>>> Function()? listMemories;
  final Future<bool> Function(String id)? deleteMemory;
  final Future<bool> Function(String id, {required bool approve})? reviewMemory;
  final Future<bool> Function(
    String id, {
    required String text,
    String? ownerKey,
  })?
      editMemory;
  final String? webRoot;
  final Future<List<Map<String, dynamic>>> Function()? listSessions;

  /// Pencarian isi pesan lintas sesi (query teks bebas). Handler dipasang
  /// host; tanpa handler endpoint mengembalikan 501.
  final Future<List<Map<String, dynamic>>> Function(
    String query, {
    required int limit,
  })?
  sessionSearch;

  /// Transcript of one session, oldest first. [offset] skips that many most
  /// recent messages so clients can page backwards (load-earlier).
  final Future<List<Map<String, dynamic>>> Function(
    String sessionId, {
    required int limit,
    required int offset,
  })?
  sessionMessages;
  final Future<bool> Function(String sessionId)? deleteSession;
  final Future<bool> Function(String sessionId, String title)? renameSession;

  /// Hermes S6: CRUD metadata sesi (title/pinned/archived), bulk delete,
  /// duplicate/fork, dan export transcript. Semua opsional agar host lama
  /// tetap kompatibel (fallback rename/delete tunggal).
  final Future<bool> Function(
    String sessionId, {
    String? title,
    bool? pinned,
    bool? archived,
  })?
  updateSession;
  final Future<int> Function(List<String> sessionIds)? deleteSessions;
  final Future<Map<String, dynamic>?> Function(String sessionId)?
  duplicateSession;
  final Future<Map<String, dynamic>?> Function(String sessionId, String format)?
  exportSession;

  /// Typed GenUI action (GUI-P0-04): memvalidasi action id terhadap registry
  /// per sesi (ownership + expiry + single-use + nilai form), lalu meneruskan
  /// aksi ke agent loop. Melempar GenUiActionRejected bila tidak valid.
  /// Fase E: [surfaceId] diisi klien bila aksi berasal dari surface A2UI;
  /// host memvalidasi ownership + anti-replay aksi surface tersebut.
  final Future<Map<String, dynamic>> Function(
    String sessionKey,
    String actionId,
    Map<String, dynamic> values, {
    String? surfaceId,
  })?
  uiActionHandler;

  /// A2UI surfaces (Fase E). Callback null membuat endpoint terkait
  /// merespons 501 not_implemented (fail-closed, pola `/v1/teams`).
  final Future<List<Map<String, dynamic>>> Function(String? sessionKey)?
  surfacesProvider;
  final Future<Map<String, dynamic>?> Function(String surfaceId)? surfaceGetter;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  surfaceCreator;
  final Future<bool> Function(String surfaceId)? surfaceDeleter;
  final Future<List<Map<String, dynamic>>> Function()? doctorProvider;
  final Map<String, Object?> Function()? capabilitiesProvider;
  final List<Map<String, dynamic>> Function()? eventsProvider;
  final Future<List<Map<String, dynamic>>> Function()? listApprovals;
  final Future<bool> Function(String id, bool approve, {String? actor})?
  decideApproval;

  /// P2 plan gate (docs/26 §P2): daftar rencana + keputusan approve/reject
  /// oleh user. Callback di-wire daemon ke [PlanGateStore] runtime.
  final Future<List<Map<String, dynamic>>> Function(String? sessionId)?
  listPlans;
  final Future<Map<String, dynamic>?> Function(
    String id,
    bool approve, {
    String? actor,
    String? reason,
  })?
  decidePlan;
  final Stream<Map<String, dynamic>>? eventStream;
  final Future<void> Function()? onShutdown;

  /// Inbound platform webhooks (WhatsApp/Slack) mounted on this server.
  final WebhookEndpoint? webhookEndpoint;

  static final Random _rng = Random.secure();

  /// Format action id GenUI (sama dengan parser D1: [A-Za-z0-9_.-], 1-64).
  static final RegExp _safeActionId = RegExp(r'^[A-Za-z0-9_.\-]{1,64}$');

  /// Aktor approval dari client (GUI-P0-06): dibatasi 64 karakter tanpa
  /// karakter kontrol; null bila tidak tersedia agar wiring daemon memakai
  /// default 'api'.
  static String? _sanitizeActor(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '').trim();
    if (cleaned.isEmpty) return null;
    return cleaned.length > 64 ? cleaned.substring(0, 64) : cleaned;
  }

  /// Validasi payload bot (GUI-P1-04): id cocok pola BotProfile.isValidId
  /// di tiko_runtime, name wajib string non-kosong, field di-whitelist.
  static final RegExp _botIdPattern = RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$');

  /// C2 Chat-UX: batas lampiran inline ({name, mime, data_base64}).
  /// Deviasi dari docs/11 (yang menghendaki endpoint upload + id): gateway
  /// stateless, jadi lampiran dikirim inline base64 per pesan dengan cap
  /// ketat — tanpa file yang tersimpan di gateway.
  static const _attachmentMaxCount = 4;
  static const _attachmentMaxBytes = 2 * 1024 * 1024;
  static final RegExp _attachmentNamePattern = RegExp(
    r'^[A-Za-z0-9._() -]{1,128}$',
  );
  static const _attachmentExtraMimes = {
    'application/json',
    'application/x-ndjson',
    'application/yaml',
    'application/x-yaml',
    'application/toml',
    'application/xml',
    'application/javascript',
    'application/x-sh',
  };
  static const _attachmentImageMimes = {
    'image/png',
    'image/jpeg',
    'image/gif',
    'image/webp',
  };

  static bool _attachmentMimeAllowed(String mime) {
    if (mime.startsWith('image/')) {
      return _attachmentImageMimes.contains(mime);
    }
    if (mime.startsWith('text/')) return true;
    return _attachmentExtraMimes.contains(mime);
  }

  /// Validasi `attachments` fail-closed: maksimum [_attachmentMaxCount] file,
  /// nama aman 1-128 karakter, mime allowlist (text/*, application subset,
  /// image png/jpeg/gif/webp), isi base64 valid, size maksimum 2 MiB.
  /// Melempar [ApiRequestException] 400 dengan pesan bahasa Indonesia.
  static List<Attachment> _parseAttachments(Object? raw) {
    if (raw == null) return const [];
    if (raw is! List) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'attachments harus berupa array {name, mime, data_base64}.',
      );
    }
    if (raw.length > _attachmentMaxCount) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'maksimum $_attachmentMaxCount lampiran per pesan '
            '(diterima ${raw.length}).',
      );
    }
    final out = <Attachment>[];
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      if (item is! Map) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'lampiran #${i + 1} harus berupa object {name, mime, data_base64}.',
        );
      }
      final name = (item['name'] as String? ?? '').trim();
      if (!_attachmentNamePattern.hasMatch(name)) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'lampiran #${i + 1}: nama wajib 1-128 karakter alfanumerik '
              '(boleh . _ ( ) - spasi).',
        );
      }
      final mime = (item['mime'] as String? ?? '').trim().toLowerCase();
      if (!_attachmentMimeAllowed(mime)) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'lampiran "$name": mime "$mime" tidak didukung. '
              'Yang didukung: text/*, application/json|yaml|toml|xml|javascript|x-ndjson|x-sh, '
              'image/png|jpeg|gif|webp.',
        );
      }
      final data = item['data_base64'];
      if (data is! String || data.trim().isEmpty) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'lampiran "$name": data_base64 wajib string base64 non-kosong.',
        );
      }
      var normalized = data.replaceAll(RegExp(r'\s'), '');
      final mod = normalized.length % 4;
      if (mod == 1) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'lampiran "$name": panjang base64 tidak valid.',
        );
      }
      if (mod == 2) normalized = '$normalized==';
      if (mod == 3) normalized = '$normalized=';
      Uint8List bytes;
      try {
        bytes = Uint8List.fromList(base64.decode(normalized));
      } on FormatException {
        throw ApiRequestException(
          400,
          'invalid_request',
          'lampiran "$name": data_base64 tidak dapat didekode.',
        );
      }
      if (bytes.length > _attachmentMaxBytes) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'lampiran "$name" terlalu besar: ${bytes.length} byte; '
              'maksimum $_attachmentMaxBytes byte (2 MiB).',
        );
      }
      out.add(
        Attachment(
          type: mime.startsWith('image/') ? 'image' : 'document',
          urlOrBytes: bytes,
          mime: mime,
          name: name,
        ),
      );
    }
    return out;
  }

  /// Error respons dalam bentuk OpenAI-compatible (`error.{message,type}`)
  /// agar klien OpenAI/LibreChat dapat menampilkannya apa adanya.
  void _openaiError(HttpRequest req, int status, String type, String message) {
    req.response.statusCode = status;
    _json(req, {
      'error': {'message': message, 'type': type, 'code': type},
    });
  }

  /// Id chatcmpl deterministik-acak 24 hex (mustahil tabrakan untuk
  /// konten sebar; cukup untuk idikasi klien).
  static String _openaiId() {
    final vals = List<int>.generate(12, (_) => _rng.nextInt(256));
    return vals.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Konversi `content` OpenAI (string atau array parts) menjadi teks;
  /// null bila format tidak didukung (fail-closed).
  static String? _openaiContentText(Object? content) {
    if (content is String) return content;
    if (content is List) {
      final parts = <String>[];
      for (final piece in content) {
        if (piece is! Map) return null;
        final type = piece['type'];
        final text = piece['text'];
        if (type != 'text' || text is! String) return null;
        parts.add(text);
      }
      return parts.join('\n');
    }
    return null;
  }

  /// Map `messages` OpenAI menjadi satu prompt turn runtime:
  /// system block pertama, transcript percakapan sebelumnya sebagai
  /// konteks, user message terakhir paling akhir (dominan).
  /// Null bila tidak ada user message teks / role tak didukung (fail-closed).
  static String? _openaiPrompt(List messages) {
    final system = <String>[];
    final transcript = <String>[];
    String? lastUser;
    for (final m in messages) {
      if (m is! Map) return null;
      final role = m['role'];
      final content = _openaiContentText(m['content']);
      if (role is! String || content == null) return null;
      final text = content.trim();
      if (role == 'system') {
        system.add(text);
      } else if (role == 'user') {
        transcript.add('User: $text');
        lastUser = text;
      } else if (role == 'assistant') {
        transcript.add('Assistant: $text');
      } else {
        return null;
      }
    }
    if (lastUser == null) return null;
    final buf = StringBuffer();
    if (system.isNotEmpty) {
      buf.writeln('[system]');
      buf.writeln(system.join('\n'));
      buf.writeln('[/system]');
    }
    final rest = transcript.length > 1
        ? transcript.sublist(0, transcript.length - 1)
        : <String>[];
    if (rest.isNotEmpty) {
      buf.writeln('[transcript percakapan sebelumnya — hanya konteks]');
      buf.write(rest.join('\n\n'));
      buf.writeln('\n[/transcript]');
    }
    buf.write(lastUser);
    return buf.toString();
  }

  static const _botCreateKeys = {
    'id',
    'name',
    'persona',
    'model',
    'greeting',
    'tool_allowlist',
    'paused',
  };
  static const _botUpdateKeys = {
    'name',
    'persona',
    'model',
    'greeting',
    'tool_allowlist',
    'paused',
    'daily_credit_limit_usd',
  };

  /// Validasi payload `POST /v1/plugins/consent` (GUI-P1-06): plugin
  /// nama non-kosong maks 64, action wajib `grant`/`revoke`.
  Map<String, dynamic> _validatePluginConsentPayload(dynamic decoded) {
    if (decoded is! Map<String, dynamic>) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'body wajib berupa mapping {plugin, action}',
      );
    }
    final plugin = decoded['plugin'];
    if (plugin is! String ||
        plugin.trim().isEmpty ||
        plugin.trim().length > 64) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'plugin wajib nama non-kosong maksimal 64 karakter',
      );
    }
    final action = decoded['action'];
    if (action is! String || (action != 'grant' && action != 'revoke')) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'action wajib grant atau revoke',
      );
    }
    return {'plugin': plugin.trim().toLowerCase(), 'action': action};
  }

  /// Path item hook `/v1/hooks/<n>` (SETTINGS-HOOKS) — hanya indeks numerik
  /// agar `/v1/hooks/test` tidak tertelan.
  static final _hookIndexRe = RegExp(r'^/v1/hooks/\d+$');

  /// Path item tool hook `/v1/tool-hooks/<n>` (GUI-PH) — hanya indeks
  /// numerik.
  static final _toolHookIndexRe = RegExp(r'^/v1/tool-hooks/\d+$');

  /// Path item feed `/v1/feeds/<id>` dan `/v1/feeds/<id>/check` (GUI-P0
  /// Integrations) — id slug md5 hex dari FeedWatchlistRegistry.
  static final _feedItemRe = RegExp(r'^/v1/feeds/[A-Za-z0-9_-]{1,64}$');
  static final _feedCheckRe = RegExp(r'^/v1/feeds/[A-Za-z0-9_-]{1,64}/check$');

  /// Path item MCP config `/v1/mcp/config/<id>` dan `.../enabled` (GUI-P1)
  /// — id memakai kosakata id server MCP di config.
  static final _mcpItemRe = RegExp(
    r'^/v1/mcp/config/([a-z][a-z0-9_-]{0,31})(/enabled)?$',
  );

  /// Path env channel `/v1/channels/<channel>/env` (GUI-P2) — nama channel
  /// memakai kosakata channel gateway (huruf kecil + digit + underscore).
  static final _channelEnvRe = RegExp(r'^/v1/channels/([a-z0-9_]{1,32})/env$');

  /// Path aset publik `/v1/assets/<id>` (docs/80) — id sha256 hex 64,
  /// tidak bisa ditebak tanpa kontennya; menolak traversal path.
  static final _assetItemRe = RegExp(r'^/v1/assets/([a-f0-9]{64})$');

  String _parseFeedId(String path) {
    final parts = path.split('/');
    final id = parts.length > 3 ? parts[3] : '';
    if (id.isEmpty || id.length > 64) {
      throw ApiRequestException(400, 'invalid_request', 'id feed invalid');
    }
    return id;
  }

  /// Validasi payload POST /v1/feeds: {url} http(s) dengan host.
  String _validateFeedUrlPayload(Object? decoded) {
    if (decoded is! Map<String, dynamic>) {
      throw ApiRequestException(400, 'invalid_request', 'body wajib {url}');
    }
    final url = decoded['url']?.toString().trim() ?? '';
    final uri = Uri.tryParse(url);
    if (url.isEmpty ||
        uri == null ||
        !uri.hasScheme ||
        uri.host.isEmpty ||
        !const {'http', 'https'}.contains(uri.scheme.toLowerCase())) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'url wajib http(s) dengan host',
      );
    }
    return url;
  }

  int _parseHookIndex(String path) {
    final raw = path.split('/').last;
    final index = int.tryParse(raw);
    if (index == null) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'index hook wajib integer',
      );
    }
    return index;
  }

  int _parseToolHookIndex(String path) {
    final raw = path.split('/').last;
    final index = int.tryParse(raw);
    if (index == null) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'index tool hook wajib integer',
      );
    }
    return index;
  }

  /// Validasi payload POST/PATCH /v1/tool-hooks (GUI-PH): satu mapping
  /// aturan `{phase, tool, script, timeout_sec?, env?}`. Validasi semantik
  /// penuh di runtime `ToolHookRuleConfig.validateJson`.
  Map<String, dynamic> _validateToolHookPayload(Object? decoded) {
    if (decoded is! Map<String, dynamic>) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'body wajib berupa mapping aturan tool hook '
            '{phase, tool, script, timeout_sec?, env?}',
      );
    }
    return decoded;
  }

  /// Validasi payload POST/PATCH /v1/hooks (SETTINGS-HOOKS): satu mapping
  /// aturan `{event, webhook?/script?, timeout_sec?, env?}`. Validasi
  /// semantik penuh (range timeout, path script) di runtime `HookRuleConfig
  /// .validateJson` — tingkat server hanya menjamin bentuk mapping.
  Map<String, dynamic> _validateHookRulePayload(Object? decoded) {
    if (decoded is! Map<String, dynamic>) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'body wajib berupa mapping aturan hook '
            '{event, webhook/script, timeout_sec?, env?}',
      );
    }
    return decoded;
  }

  /// Validasi path query /v1/artifacts: non-kosong (kecuali dir), maksimal
  /// 256 karakter, tanpa rawan kontrol/NUL. Validasi keamanan penuh
  /// (symlink/escaping) di runtime via PathSafety — fail-closed.
  String _parseArtifactsPath(
    String? raw, {
    bool allowEmpty = false,
    required String field,
  }) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty && !allowEmpty) {
      throw ApiRequestException(
        400,
        'invalid_request',
        "parameter $field wajib",
      );
    }
    if (value.length > 256) {
      throw ApiRequestException(
        400,
        'invalid_request',
        "$field maksimal 256 karakter",
      );
    }
    if (value.contains('\u0000') ||
        value.contains('\r') ||
        value.contains('\n')) {
      throw ApiRequestException(
        400,
        'invalid_request',
        "$field mengandung karakter invalid",
      );
    }
    return value;
  }

  /// Validasi payload PATCH /v1/memory/curated (GUI-P1-12): pilih file
  /// kurasi ('memory'/'user') + teks pengganti (string, sane cap).
  Map<String, dynamic> _validateMemoryCuratedPatch(Object? raw) {
    if (raw is! Map<String, dynamic>) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'body JSON object wajib',
      );
    }
    final file = raw['file'];
    if (file is! String || (file != 'memory' && file != 'user')) {
      throw ApiRequestException(
        400,
        'invalid_request',
        "file wajib 'memory' atau 'user'",
      );
    }
    final text = raw['text'];
    if (text is! String) {
      throw ApiRequestException(400, 'invalid_request', 'text string wajib');
    }
    if (text.length > 200000) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'text maksimal 200000 karakter',
      );
    }
    return {'file': file, 'text': text};
  }

  /// Normalisasi query string GET /v1/memory/layers (GUI-P1-12):
  /// q (opsional, substr retrieval) + limit 1..500.
  Map<String, dynamic> _parseMemoryLayersQuery(Map<String, String> q) {
    var limit = 200;
    final rawLimit = q['limit']?.trim() ?? '';
    if (rawLimit.isNotEmpty) {
      final parsed = int.tryParse(rawLimit);
      if (parsed == null) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'limit harus bilangan',
        );
      }
      if (parsed < 1 || parsed > 500) {
        throw ApiRequestException(400, 'invalid_request', 'limit wajib 1..500');
      }
      limit = parsed;
    }
    final query = q['q']?.trim() ?? '';
    return {
      'q': query.isEmpty ? null : (query.length > 256 ? null : query),
      'limit': limit,
    };
  }

  /// Validasi payload POST /v1/memory/layers (GUI-P1-12): layer enum,
  /// text wajib, importance 0..1, tags maks 12.
  Map<String, dynamic> _validateMemoryLayerPayload(Object? raw) {
    if (raw is! Map<String, dynamic>) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'body JSON object wajib',
      );
    }
    final layer = raw['layer'];
    if (layer is! String ||
        !['episodic', 'semantic', 'procedural'].contains(layer)) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'layer wajib episodic/semantic/procedural',
      );
    }
    final text = raw['text'];
    if (text is! String || text.trim().isEmpty) {
      throw ApiRequestException(400, 'invalid_request', 'text wajib diisi');
    }
    if (text.length > 20000) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'text maksimal 20000 karakter',
      );
    }
    final importanceRaw = raw['importance'];
    if (importanceRaw is! num && importanceRaw != null) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'importance harus angka',
      );
    }
    final importance = (importanceRaw as num?)?.toDouble();
    if (importance != null && (importance < 0 || importance > 1)) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'importance wajib 0..1',
      );
    }
    final tagsRaw = raw['tags'];
    if (tagsRaw is! List && tagsRaw != null) {
      throw ApiRequestException(400, 'invalid_request', 'tags harus array');
    }
    final tags = <String>[
      for (final tag in (tagsRaw as List? ?? const []))
        if (tag is String && tag.trim().isNotEmpty)
          (tag.trim().length > 64 ? tag.trim().substring(0, 64) : tag.trim()),
    ];
    if (tags.length > 12) {
      throw ApiRequestException(400, 'invalid_request', 'tags maksimal 12');
    }
    return {
      'layer': layer,
      'text': text,
      'importance': importance ?? 0.5,
      'tags': tags,
      if (raw['owner_key'] is String) 'owner_key': raw['owner_key'],
      if (raw['source_session'] is String)
        'source_session': raw['source_session'],
    };
  }

  /// Normalisasi + validasi query string /v1/audit menjadi filter typed.
  /// Nilai invalid (limit bukan angka, since/until bukan ISO, taint bukan
  /// boolean) → 400 invalid_request.
  Map<String, dynamic> _parseAuditQuery(Map<String, String> q) {
    final filters = <String, dynamic>{};
    String? text(String key, {int maxLen = 128}) {
      final value = q[key]?.trim();
      if (value == null || value.isEmpty) return null;
      if (value.length > maxLen) {
        throw ApiRequestException(
          400,
          'invalid_request',
          "$key maksimal $maxLen karakter",
        );
      }
      return value;
    }

    final tool = text('tool');
    if (tool != null) filters['tool'] = tool;
    final session = text('session');
    if (session != null) filters['session'] = session;
    final risk = text('risk', maxLen: 32);
    if (risk != null) filters['risk'] = risk;
    final verdict = text('verdict', maxLen: 32);
    if (verdict != null) filters['verdict'] = verdict;
    final taintRaw = text('taint', maxLen: 8);
    if (taintRaw != null) {
      final lower = taintRaw.toLowerCase();
      if (lower != 'true' && lower != 'false') {
        throw ApiRequestException(
          400,
          'invalid_request',
          "taint hanya 'true' atau 'false'",
        );
      }
      filters['taint'] = lower == 'true';
    }
    for (final key in const ['since', 'until']) {
      final raw = text(key, maxLen: 64);
      if (raw == null) continue;
      final parsed = DateTime.tryParse(raw);
      if (parsed == null) {
        throw ApiRequestException(
          400,
          'invalid_request',
          "$key bukan timestamp ISO valid",
        );
      }
      filters[key] = parsed.toUtc();
    }
    final limitRaw = q['limit']?.trim();
    if (limitRaw != null && limitRaw.isNotEmpty) {
      final parsed = int.tryParse(limitRaw);
      if (parsed == null || parsed < 1 || parsed > 200) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'limit harus angka 1..200',
        );
      }
      filters['limit'] = parsed;
    }
    final offsetRaw = q['offset']?.trim();
    if (offsetRaw != null && offsetRaw.isNotEmpty) {
      final parsed = int.tryParse(offsetRaw);
      if (parsed == null || parsed < 0) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'offset harus angka >= 0',
        );
      }
      filters['offset'] = parsed;
    }
    return filters;
  }

  void _validateJobPayload(
    Map<String, dynamic> body, {
    required bool forCreate,
  }) {
    const allowed = {
      'cron',
      'prompt',
      'channel',
      'user_key',
      'enabled',
      'missed_policy',
      'timezone',
      'paused',
      'skill',
      'context_from',
      'watch',
      'bot',
      'team',
    };
    for (final key in body.keys) {
      if (!allowed.contains(key)) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'field tidak dikenal: $key',
        );
      }
    }
    if (forCreate) {
      final cron = body['cron'];
      if (cron is! String || cron.trim().isEmpty) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'cron wajib diisi (ekspresi 5 field, mis. "*/5 * * * *")',
        );
      }
      final prompt = body['prompt'];
      if (prompt is! String || prompt.trim().isEmpty) {
        throw ApiRequestException(400, 'invalid_request', 'prompt wajib diisi');
      }
    }
    final cron = body['cron'];
    if (cron != null &&
        (cron is! String || cron.trim().isEmpty || cron.trim().length > 256)) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'cron wajib string non-kosong maks 256',
      );
    }
    final prompt = body['prompt'];
    if (prompt != null &&
        (prompt is! String || prompt.trim().isEmpty || prompt.length > 10000)) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'prompt wajib string 1..10000 karakter',
      );
    }
    final channel = body['channel'];
    if (channel != null &&
        (channel is! String ||
            channel.trim().isEmpty ||
            channel.trim().length > 64)) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'channel wajib string non-kosong maks 64',
      );
    }
    final userKey = body['user_key'];
    if (userKey != null &&
        (userKey is! String ||
            userKey.trim().isEmpty ||
            userKey.trim().length > 256)) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'user_key wajib string non-kosong maks 256',
      );
    }
    final enabled = body['enabled'];
    if (enabled != null && enabled is! bool) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'enabled wajib boolean',
      );
    }
    final paused = body['paused'];
    if (paused != null && paused is! bool) {
      throw ApiRequestException(400, 'invalid_request', 'paused wajib boolean');
    }
    final skill = body['skill'];
    if (skill != null &&
        (skill is! String ||
            skill.trim().isEmpty ||
            skill.trim().length > 64 ||
            skill.trim().contains(' '))) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'skill wajib slug non-kosong maks 64 tanpa spasi (telisan `all` untuk menghapus lampiran)',
      );
    }
    final policy = body['missed_policy'];
    if (policy != null) {
      if (policy is! String) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'missed_policy wajib string',
        );
      }
      const known = {'skip', 'runonce', 'catchup'};
      if (!known.contains(policy.replaceAll('_', '').toLowerCase())) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'missed_policy wajib skip | run_once | catch_up',
        );
      }
    }
    final timezone = body['timezone'];
    if (timezone != null &&
        (timezone is! String ||
            timezone.trim().isEmpty ||
            timezone.trim().length > 64)) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'timezone wajib nama zona IANA maks 64',
      );
    }
    final contextFrom = body['context_from'];
    if (contextFrom != null && contextFrom is! List) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'context_from wajib array id job (maks 5)',
      );
    }
    if (contextFrom is List) {
      final valid = contextFrom.every(
        (e) => e is String && e.trim().isNotEmpty && e.trim().length <= 64,
      );
      if (!valid || contextFrom.length > 5) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'context_from wajib maks 5 id string 1..64 karakter',
        );
      }
    }
    final watch = body['watch'];
    if (watch != null) {
      if (watch is! Map) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'watch wajib objek {kind: url, url: ...}',
        );
      }
      final url = watch['url'];
      if (watch['kind'] != 'url' ||
          url is! String ||
          !(url.startsWith('http://') || url.startsWith('https://'))) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'watch wajib {kind: "url", url: scheme http(s)}',
        );
      }
    }
    final bot = body['bot'];
    if (bot != null &&
        (bot is! String || !_botIdPattern.hasMatch(bot.trim()))) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'bot wajib id bot [a-z0-9][a-z0-9_-]{0,63} atau null (hapus binding)',
      );
    }
    final team = body['team'];
    if (team != null &&
        (team is! String || !_teamIdPattern.hasMatch(team.trim()))) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'team wajib id team [a-z0-9][a-z0-9_-]{0,63} atau null (hapus binding)',
      );
    }
  }

  void _validateBotPayload(
    Map<String, dynamic> body, {
    required bool forCreate,
  }) {
    final allowed = forCreate ? _botCreateKeys : _botUpdateKeys;
    for (final key in body.keys) {
      if (!allowed.contains(key)) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'field tidak dikenal: $key',
        );
      }
    }
    if (forCreate) {
      final id = body['id'];
      if (id is! String || !_botIdPattern.hasMatch(id)) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'id bot wajib [a-z0-9][a-z0-9_-]{0,63}',
        );
      }
    }
    final name = body['name'];
    if (forCreate && (name is! String || name.trim().isEmpty)) {
      throw ApiRequestException(400, 'invalid_request', 'name wajib diisi');
    }
    if (name != null &&
        (name is! String || name.trim().isEmpty || name.trim().length > 128)) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'name wajib string non-kosong maks 128',
      );
    }
    for (final key in const ['persona', 'greeting']) {
      final value = body[key];
      if (value != null && value is! String) {
        throw ApiRequestException(
          400,
          'invalid_request',
          '$key wajib berupa string',
        );
      }
    }
    final model = body['model'];
    if (model != null && model is! String) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'model wajib string atau null',
      );
    }
    final allowlist = body['tool_allowlist'];
    if (allowlist != null &&
        (allowlist is! List || allowlist.any((e) => e is! String))) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'tool_allowlist wajib berupa daftar string',
      );
    }
    final paused = body['paused'];
    if (paused != null && paused is! bool) {
      throw ApiRequestException(400, 'invalid_request', 'paused wajib boolean');
    }
    final creditLimit = body['daily_credit_limit_usd'];
    if (creditLimit != null &&
        (creditLimit is! num ||
            creditLimit < 0 ||
            creditLimit.isInfinite ||
            creditLimit.isNaN)) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'daily_credit_limit_usd wajib angka >= 0 (0 = tanpa limit)',
      );
    }
  }

  static final RegExp _teamIdPattern = RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$');
  static const Set<String> _teamUpdateKeys = {'name', 'description', 'members'};

  void _validateTeamPayload(
    Map<String, dynamic> body, {
    required bool forCreate,
  }) {
    final allowed = forCreate
        ? {'id', 'name', 'description', 'members'}
        : _teamUpdateKeys;
    for (final key in body.keys) {
      if (!allowed.contains(key)) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'field tidak dikenal: $key',
        );
      }
    }
    if (forCreate) {
      final id = body['id'];
      if (id is! String || !_teamIdPattern.hasMatch(id)) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'id team wajib [a-z0-9][a-z0-9_-]{0,63}',
        );
      }
    }
    if (forCreate &&
        (body['name'] is! String || (body['name'] as String).trim().isEmpty)) {
      throw ApiRequestException(400, 'invalid_request', 'name wajib diisi');
    }
    if (forCreate || body.containsKey('members')) {
      final members = body['members'];
      if (members is! List ||
          members.isEmpty ||
          members.length > 12 ||
          members.any((e) => e is! Map)) {
        throw ApiRequestException(
          400,
          'invalid_request',
          'members wajib berupa daftar 1..12 objek anggota '
              '({id, prompt, role?, tools?, tier?, max_turns?})',
        );
      }
    }
  }

  /// Skill management callbacks (P1-03).
  final SkillApi? skillApi;

  /// Agent manager callbacks (P2-05): kanban tasks, log files, log content.
  final Future<List<Map<String, dynamic>>> Function()? tasksProvider;
  final Future<Map<String, dynamic>?> Function(
    String action,
    String? taskId,
    Map<String, dynamic> body,
  )?
  taskMutator;

  /// F17 — eksekusi misi otonom: klaim satu kartu misi backlog dan
  /// kerjakan end-to-end. Null → endpoint 501 not_implemented.
  final Future<Map<String, dynamic>> Function(String? cardId)? missionExecutor;

  /// F21 — pemicu mission scan (usulkan kartu misi dari sinyal).
  /// Null → endpoint 501 not_implemented.
  final Future<Map<String, dynamic>> Function()? missionScanner;

  /// F19 — snapshot status mission autopilot. Null → endpoint 501.
  final Future<Map<String, dynamic>> Function()? missionAutopilotSnapshot;

  /// F19 — jeda loop mission autopilot; `false` = engine tak terpasang.
  final Future<bool> Function()? missionAutopilotPause;

  /// F19 — lanjutkan loop mission autopilot; `false` = engine tak terpasang.
  final Future<bool> Function()? missionAutopilotResume;

  /// F20 — snapshot kebijakan retensi sinyal misi (observability).
  final Future<Map<String, dynamic>> Function()? missionRetentionProvider;

  /// F20 — reset kebijakan retensi (key opsional); returns jumlah dihapus.
  final Future<int> Function(String? key)? missionRetentionReset;
  final Future<List<Map<String, dynamic>>> Function()? logsProvider;
  final Future<Map<String, dynamic>?> Function(String name)? logContentProvider;

  /// Bot manager callbacks (GUI-P1-04). Callback yang null membuat endpoint
  /// terkait merespons 501 not_implemented.
  final Future<List<Map<String, dynamic>>> Function()? listBots;
  final Future<Map<String, dynamic>?> Function(String id)? getBot;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  createBot;
  final Future<Map<String, dynamic>?> Function(
    String id,
    Map<String, dynamic> body,
  )?
  updateBot;
  final Future<bool> Function(String id)? deleteBot;
  final Future<Map<String, String>> Function()? listBotBindings;
  final Future<bool> Function(String botId, String sessionId)? bindBot;
  final Future<bool> Function(String botId, String sessionId)? unbindBot;

  /// F15 — snapshot status run swarm (`data/swarm/snapshot.json`). Null
  /// membuat endpoint merespons 501; callback null-return = snapshot belum
  /// ada (404).
  final Future<Map<String, dynamic>?> Function()? swarmSnapshotProvider;

  /// Fase C — orkestra bot team. Callback yang null membuat endpoint
  /// terkait merespons 501 not_implemented. `teamRunStarter` berjalan
  /// sinkron (orkestra bisa berjalan lama; progress via `/v1/stream`).
  final Future<List<Map<String, dynamic>>> Function()? teamsProvider;
  final Future<Map<String, dynamic>?> Function(String id)? getTeam;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  createTeam;
  final Future<Map<String, dynamic>?> Function(
    String id,
    Map<String, dynamic> body,
  )?
  updateTeam;
  final Future<bool> Function(String id)? deleteTeam;
  final Future<List<Map<String, dynamic>>> Function()? teamRunsProvider;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  teamRunStarter;

  /// Mission Control (swarm mode): snapshot live run orkestra tim. Null →
  /// endpoint terkait merespons 501 not_implemented (pola callback-null).
  final Future<List<Map<String, dynamic>>> Function()? teamLiveProvider;

  /// Pembatalan run tim; return true bila run aktif ditemukan dan
  /// permintaan pembatalan diteruskan.
  final Future<bool> Function(String runId)? cancelTeamRun;

  /// Provider & model manager callbacks (GUI-P1-05). Callback yang null
  /// membuat endpoint terkait merespons 501 not_implemented.
  final Future<Map<String, dynamic>> Function()? providersProvider;

  /// Live model discovery per provider (Hermes-parity); null → 501.
  final Future<Map<String, dynamic>> Function(String providerId)?
  providerModels;

  /// Discovery model untuk SEMUA provider sekaligus (GUI); null → 501.
  final Future<Map<String, dynamic>> Function()? allProviderModelsProvider;

  /// Pull model di provider Ollama lokal; null → 501.
  final Future<Map<String, dynamic>> Function(
    String providerId,
    String model,
  )? providerModelPullHandler;

  /// [model] null/'' berarti pakai model default provider.
  final Future<bool> Function(
    String sessionId,
    String providerArg,
    String? model,
  )?
  sessionProviderSetter;

  /// Voice callbacks (fase 55 — katalog TTS + sintesis). Null → endpoint
  /// terkait merespons 501 not_implemented (voice off = permukaan nol).
  final Future<List<int>> Function(String text, String? voice, String? model)?
  voiceTtsProvider;

  final Future<List<Map<String, dynamic>>> Function()?
  voiceTtsProvidersProvider;

  /// MCP Registry marketplace callbacks (GUI): pencarian read-only + preview
  /// snippet. Instalasi tetap lewat [mcpConfigWriter] (`POST /v1/mcp/config`)
  /// — anti rug-pull: GUI mengotomatiskan copy-paste, bukan menulis config
  /// di luar jalur yang diaudit. Null → 501.
  final Future<Map<String, dynamic>> Function(
    String query,
    int limit,
    String? name,
  )?
  mcpRegistrySearchHandler;

  final Future<Map<String, dynamic>> Function(
    String name,
    List<String> allow,
    String risk,
    bool enabled,
  )?
  mcpRegistryPreviewHandler;

  /// Provider config manager callbacks (GUI-P0 wizard): snapshot config
  /// `providers.chat`, upsert/hapus entry (atomic + revisi), probe koneksi,
  /// dan katalog preset. Callback null membuat endpoint terkait merespons
  /// 501 not_implemented.
  final Future<Map<String, dynamic>> Function()? providerConfigProvider;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  providerConfigWriter;
  final Future<Map<String, dynamic>> Function(String id)? providerConfigDeleter;
  final Future<Map<String, dynamic>> Function(String id)?
  providerDefaultWriter;
  final Future<List<Map<String, dynamic>>> Function()?
  providerRevisionsProvider;
  final Future<Map<String, dynamic>> Function(int revision)?
  providerRollbackHandler;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  providerTestHandler;
  final Future<Map<String, dynamic>> Function()? providerPresetsProvider;

  /// Hot-reload provider config (GUI-P3): rebuild provider + router dari
  /// `config/agent.yaml` terbaru tanpa restart daemon. Callback null membuat
  /// endpoint terkait merespons 501 not_implemented.
  final Future<Map<String, dynamic>> Function()? providerReloadHandler;

  /// MCP config manager callbacks (GUI-P1): CRUD `mcp.servers` + toggle
  /// enabled per server + toggle tool registry. Callback yang null membuat
  /// endpoint terkait merespons 501 not_implemented.
  final Future<Map<String, dynamic>> Function()? mcpConfigProvider;

  /// Health server MCP (docs/115, read-only): status loader per server
  /// (ready/disabled/failed/invalid/empty + detail + jumlah tool). Callback
  /// null membuat `GET /v1/mcp/health` merespons 501 not_implemented.
  final Future<Map<String, dynamic>> Function()? mcpHealthProvider;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  mcpConfigWriter;
  final Future<Map<String, dynamic>> Function(String id)? mcpConfigDeleter;
  final Future<Map<String, dynamic>> Function(String id, bool enabled)?
  mcpEnabledSetter;
  final Future<Map<String, dynamic>> Function(String tool, bool enabled)?
  toolEnabledSetter;

  /// Agent algorithm config API (fase 56): snapshot whitelist bebas-secret
  /// `GET /v1/config/agent` + patch tervalidasi `PATCH /v1/config/agent`
  /// (satu commit atomik, berlaku setelah restart). Callback null membuat
  /// endpoint terkait merespons 501 not_implemented.
  final Future<Map<String, dynamic>> Function()? agentConfigProvider;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  agentConfigWriter;

  /// Plugin & tools manager callbacks (GUI-P1-06). Callback yang null
  /// membuat endpoint terkait merespons 501 not_implemented.
  final Future<Map<String, dynamic>> Function()? pluginProvider;

  /// [action] adalah `grant` atau `revoke`; hasil memuat `ok` dan `message`.
  final Future<Map<String, dynamic>> Function(String plugin, String action)?
  pluginConsentSetter;

  /// Hooks manager callbacks (SETTINGS-HOOKS): snapshot aturan + statistik,
  /// CRUD aturan (berlaku live + persist config `hooks:`), dan uji fire.
  /// Callback null membuat endpoint `/v1/hooks*` merespons 501.
  final Future<Map<String, dynamic>> Function()? hooksSnapshotProvider;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  hookAddProvider;
  final Future<Map<String, dynamic>> Function(
    int index,
    Map<String, dynamic> body,
  )?
  hookUpdateProvider;
  final Future<Map<String, dynamic>> Function(int index)? hookDeleteProvider;
  final Future<Map<String, dynamic>> Function(int index)? hookTestProvider;

  /// Status integrasi (GUI-P0 Integrations): webhook inbound terkonfigurasi
  /// (secret masked), webhook GitHub (aktif bila secret env ada), dan
  /// ringkasan watchlist feed. Callback null membuat GET /v1/integrations
  /// merespons 501 (pola callback-null).
  final Future<Map<String, dynamic>> Function()? integrationsProvider;

  /// Watchlist feed (GUI-P0 Integrations): list, add {url}, delete by id,
  /// dan check-now (fetch + parse + dedupe via FeedCheckTool). Callback
  /// null membuat endpoint terkait merespons 501.
  final Future<Map<String, dynamic>> Function()? feedsProvider;
  final Future<Map<String, dynamic>> Function(String url)? feedAddHandler;
  final Future<bool> Function(String id)? feedDeleteHandler;
  final Future<Map<String, dynamic>> Function(String id)? feedCheckHandler;

  /// Digest harian deterministik (F5, termasuk moderasi 24 jam) untuk card
  /// dashboard GUI. Callback null membuat GET /v1/digest merespons 501.
  final Future<Map<String, dynamic>> Function()? digestProvider;

  final Future<Map<String, dynamic>> Function()? governanceProvider;
  final Future<Map<String, dynamic>> Function()? governanceInitialize;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  governanceIncidentStarter;
  final Future<Map<String, dynamic>> Function(
    String id,
    Map<String, dynamic> body,
  )?
  governanceIncidentResolver;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  governanceEvaluationStarter;

  /// Pipeline training AI lokal (T0–T5, docs/21): status consent + config,
  /// grant/revoke scope, build dataset, induksi workflow kandidat, dan
  /// unlearning. Callback null membuat endpoint `/v1/training*` merespons
  /// 501 not_implemented (fail-closed). Build/induce/unlearn adalah operasi
  /// berat dan sensitif — validasi + consent tetap di runtime; endpoint
  /// hanya pintu antarmuka.
  final Future<Map<String, dynamic>> Function()? trainingStatusProvider;
  final Future<Map<String, dynamic>> Function(
    String action,
    String scope,
    String actor,
  )?
  trainingConsentSetter;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  trainingBuildStarter;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  trainingInduceStarter;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  trainingUnlearnHandler;

  /// Channels setup (GUI-P1-07): status channel gateway aktif + nama env
  /// yang mengonfigurasinya (read-only; env + restart untuk mengubah).
  final Future<Map<String, dynamic>> Function()? channelsProvider;

  /// Form kredensial channel (GUI-P2): simpan nilai env var channel ke
  /// gateway.env (0600, atomik) + restart daemon. Callback null membuat
  /// endpoint terkait merespons 501 not_implemented.
  final Future<Map<String, dynamic>> Function(
    String channel,
    Map<String, String> values,
  )?
  channelEnvSetter;

  /// Backup/export settings (GUI-P2): tulis snapshot config (YAML + meta
  /// revisi + nama env channel, tanpa nilai secret) ke `data/backups/`.
  /// Callback null membuat endpoint terkait merespons 501 not_implemented.
  final Future<Map<String, dynamic>> Function()? backupExportHandler;

  /// Daftar backup tersedia (config + data, GUI-P4 lanjutan) untuk alur
  /// restore dari GUI: {backups: [nama], details: [meta + sections]}.
  /// Callback null membuat endpoint terkait merespons 501 not_implemented.
  final Future<Map<String, dynamic>> Function()? backupListProvider;

  /// Restore/import backup config (GUI-P4 lanjutan): validasi YAML dari
  /// snapshot lalu commit atomik via ConfigStore (revisi baru). [sections]
  /// kosong/null = restore penuh; bila diisi hanya key top-level itu yang
  /// ditimpa. Callback null membuat endpoint terkait merespons 501.
  final Future<Map<String, dynamic>> Function(
    String name,
    List<String>? sections,
  )?
  backupRestoreHandler;

  /// Backup data pengguna (GUI-P4 lanjutan): snapshot file sesi + memori
  /// + jobs ke data/backups/. Callback null merespons 501.
  final Future<Map<String, dynamic>> Function()? backupDataExportHandler;

  /// Restore data pengguna dari snapshot data-*.json. Callback null
  /// merespons 501 not_implemented.
  final Future<Map<String, dynamic>> Function(String name)?
  backupDataRestoreHandler;

  /// Unduh isi file snapshot backup (GUI-P4 lanjutan): base64 payload untuk
  /// di-save ke perangkat user. Callback null merespons 501.
  final Future<Map<String, dynamic>?> Function(String name)?
  backupContentProvider;

  /// A2A (docs/26): nama agent pada Agent Card (default `Tiko-Agent`).
  final String? a2aAgentName;

  /// Tool hooks CRUD (GUI-PH): snapshot + tambah/ganti/hapus aturan di
  /// config `tool_hooks:`. Callback null membuat endpoint terkait
  /// merespons 501 not_implemented.
  final Future<Map<String, dynamic>> Function()? toolHooksSnapshotProvider;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  toolHookAddProvider;
  final Future<Map<String, dynamic>> Function(
    int index,
    Map<String, dynamic> body,
  )?
  toolHookUpdateProvider;
  final Future<Map<String, dynamic>> Function(int index)?
  toolHookDeleteProvider;

  /// ESTOP runtime (GUI-P4): status dan engage/release safety switch.
  /// Callback null membuat endpoint terkait merespons 501 not_implemented.
  final Future<Map<String, dynamic>> Function()? estopProvider;
  final Future<Map<String, dynamic>> Function(bool engaged, String? reason)?
  estopSetter;

  /// Laporan insight pemakaian (GUI-P4): ringkasan ledger biaya
  /// (overview + per model + per channel + aktivitas harian), paritas
  /// `/insights [days]` TUI. Callback null membuat endpoint terkait
  /// merespons 501 not_implemented.
  final Future<Map<String, dynamic>> Function(int days)? insightsProvider;

  /// docs/76 — `POST /v1/listing/draft`: buat paket draft listing
  /// marketplace via tool `listing_draft` (docs/73 jalur B). Callback null
  /// membuat endpoint merespons 501 not_implemented (fail-closed: operator
  /// wajib mengaktifkan `agent.listing_draft: true`).
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  listingDraftProvider;

  /// docs/77 — `GET /v1/lessons`: daftar lesson refleksi (paritas
  /// `/lessons` TUI). Callback null membuat endpoint merespons 501
  /// not_implemented (fail-closed).
  final Future<List<Map<String, dynamic>>> Function()? lessonsProvider;

  /// docs/77 — `POST /v1/lessons/distill`: distilasi lesson refleksi
  /// menjadi draft skill (opsi `min_reinforce`). Callback null membuat
  /// endpoint merespons 501 not_implemented (fail-closed).
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  lessonDistillProvider;

  /// docs/80 — `POST /v1/assets`: simpan aset publik (base64 JSON) dan
  /// kembalikan URL publik deterministik. Callback null membuat endpoint
  /// merespons 501 not_implemented (fail-closed: `agent.assets` off).
  final Future<Map<String, dynamic>> Function(
    List<int> bytes,
    String mime,
    String? filename,
  )?
  assetUploadProvider;

  /// docs/80 — `GET /v1/assets/<id>` (publik, tanpa auth): baca aset by id.
  /// Callback null membuat endpoint merespons 501 not_implemented; hasil
  /// null → 404 not_found.
  final Future<Map<String, dynamic>?> Function(String id)? assetGetProvider;

  /// Kompaksi manual sesi (GUI-P4): paritas `/compact` TUI lewat
  /// `POST /v1/sessions/<id>/compact`. Callback null membuat endpoint
  /// terkait merespons 501 not_implemented.
  final Future<Map<String, dynamic>> Function(String sessionId)?
  sessionCompactor;

  /// Riset otomatis (Fase D). Callback yang null membuat endpoint
  /// `/v1/research/*` merespons 501 not_implemented.
  final Future<List<Map<String, dynamic>>> Function()? researchRunsProvider;
  final Future<Map<String, dynamic>?> Function(String runId)? researchRunGetter;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  researchStarter;

  /// Automation / cron CRUD callbacks (GUI-P1-09). Callback yang null
  /// membuat endpoint terkait merespons 501 not_implemented.
  final Future<List<Map<String, dynamic>>> Function()? jobsProvider;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  createJob;
  final Future<Map<String, dynamic>?> Function(
    String id,
    Map<String, dynamic> body,
  )?
  updateJob;
  final Future<bool> Function(String id)? deleteJob;
  final Future<Map<String, dynamic>?> Function(String id)? runJobNow;
  final Future<Map<String, dynamic>?> Function(String id, bool paused)?
  pauseJob;

  /// docs/128 — dead-letter queue scheduler. Callback null membuat endpoint
  /// terkait merespons 501 not_implemented. [replayDeadLetter] /
  /// [discardDeadLetter] boleh melempar [ApiRequestException] untuk
  /// menerjemahkan StateError store (404 tidak ada / 409 delivery pending).
  final Future<List<Map<String, dynamic>>> Function()? deadLettersProvider;
  final Future<void> Function(String id)? replayDeadLetter;
  final Future<void> Function(String id)? discardDeadLetter;

  /// Security Center callback (GUI-P1-10). Callback null membuat endpoint
  /// terkait merespons 501 not_implemented.
  final Future<Map<String, dynamic>> Function()? securityProvider;

  /// Audit query browser callback (GUI-P1-11). Menerima filter ternormalisasi
  /// (tool/session/risk/verdict string, taint bool, since/until DateTime,
  /// limit/offset int) — callback null membuat GET /v1/audit merespons 501.
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> filters)?
  auditQueryProvider;

  /// Artifacts browser callbacks (GUI-P2-04, read-only). Masing-masing
  /// null membuat endpoint terkait merespons 501 not_implemented.
  final Future<Map<String, dynamic>> Function(String dir)?
  artifactsListProvider;
  final Future<Map<String, dynamic>> Function(String path)?
  artifactsReadProvider;
  final Future<Map<String, dynamic>> Function(String path)?
  artifactsDiffProvider;

  /// Hermes S7: publish/share artifact (snapshot read-only ke
  /// `.tiko/published/`) dan download byte mentah. Callback null membuat
  /// endpoint terkait merespons 501 not_implemented.
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  artifactsPublishProvider;
  final Future<Map<String, dynamic>> Function(String path)?
  artifactsDownloadProvider;

  /// Run-inspector callback (GUI-P2-04, read-only): snapshot {active, recent,
  /// truncated} — callback null membuat GET /v1/runs merespons 501.
  final Future<Map<String, dynamic>> Function()? runsProvider;

  final Future<Map<String, dynamic>> Function()? agentRunsProvider;
  final Future<Map<String, dynamic>?> Function(String id)? agentRunGetter;
  final Future<Map<String, dynamic>> Function(String id)? agentRunResume;
  final Future<Map<String, dynamic>> Function(String id)? agentRunReplay;

  /// Memory Explorer callbacks (GUI-P1-12): kurasi MEMORY.md/USER.md
  /// (read + replace dengan anggaran), entri berlapis (list/add/delete),
  /// dan sumber RAG per dokumen — callback null membuat endpoint terkait
  /// merespons 501 not_implemented.
  final Future<Map<String, dynamic>> Function()? memoryCuratedProvider;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  memoryCuratedSetProvider;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> filters)?
  memoryLayersProvider;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)?
  memoryLayerAddProvider;
  final Future<bool> Function(String id)? memoryLayerDeleteProvider;
  final Future<Map<String, dynamic>> Function()? memoryRagProvider;

  HttpServer? _server;
  HttpServer? _tlsServer;
  StreamSubscription<Map<String, dynamic>>? _eventSubscription;
  int get boundPort => _server?.port ?? port;

  /// docs/82 — port HTTPS efektif (0 = listener TLS tidak aktif).
  int get boundTlsPort => _tlsServer?.port ?? 0;
  final _wsClients = <WebSocket>{};

  /// WebSocket event schema version (P2-6). Increment when event structure changes.
  static const _wsSchemaVersion = '1.0';
  int _wsEventCounter = 0;

  /// Bounded idempotency cache for POST /v1/messages.
  static const _idempotencyLimit = 256;
  final _idempotencyCache = <String, Future<Map<String, dynamic>>>{};

  Future<void> start() async {
    // docs/127 — mTLS fail-closed: tanpa listener HTTPS yang meminta
    // sertifikat klien, mode tidak boleh hidup (HTTP plain dimatikan
    // agar tidak menjadi bypass).
    if (requireMtls && (securityContext == null || tlsPort <= 0)) {
      throw StateError(
        'requireMtls memerlukan securityContext dan tlsPort > 0',
      );
    }
    if (!requireMtls) {
      _server = await HttpServer.bind(host, port);
      _server!.listen((req) => _handle(req));
    }
    // docs/82 — listener HTTPS tambahan (handler sama, event stream sama).
    if (securityContext != null && tlsPort > 0) {
      _tlsServer = await HttpServer.bindSecure(
        host,
        tlsPort,
        securityContext!,
        requestClientCertificate: requireMtls,
      );
      _tlsServer!.listen((req) => _handle(req, secure: true));
    }
    _eventSubscription = eventStream?.listen((event) {
      // Flutter chat uses the same persisted approval ID as the admin page.
      if (event['type'] == 'approval.pending') {
        final tool = event['tool'] ?? 'tool';
        broadcast({
          'type': 'confirm',
          'id': event['id'],
          'prompt': 'Izinkan $tool? ${event['args'] ?? ''}',
          'approval': event,
        });
      }
      broadcast({'type': 'event', 'event': event});
    });
  }

  Future<void> stop() async {
    await _eventSubscription?.cancel();
    for (final ws in _wsClients.toList()) {
      await ws.close();
    }
    await _tlsServer?.close(force: true);
    await _server?.close(force: true);
  }

  bool _auth(HttpRequest req) {
    final h = req.headers.value('authorization') ?? '';
    if (h.startsWith('Bearer ') &&
        _constantTimeEquals(h.substring(7), authToken)) {
      return true;
    }
    // docs/84 — faktor ketiga: sesi device hasil proof-of-possession
    // (POST /v1/device/auth). Token sesi berumur pendek, in-memory.
    if (h.startsWith('Bearer $_deviceSessionPrefix')) {
      return _deviceSessionValid(h.substring(7 + _deviceSessionPrefix.length));
    }
    return _uiCookieAuthorized(req);
  }

  // docs/84 — sesi device proof-of-possession. Perangkat dengan key privat
  // klien (docs/83) membuktikan kepemilikan via challenge-signature, lalu
  // menerima token sesi berumur pendek. In-memory; mati setelah restart.
  static const _deviceSessionPrefix = 'tiko_devsession_';
  static const _deviceSessionTtl = Duration(minutes: 10);
  static const _maxDeviceSessions = 256;
  final _deviceSessions = <String, DateTime>{};

  String _issueDeviceSession() {
    final now = DateTime.now();
    _deviceSessions.removeWhere((_, exp) => now.isAfter(exp));
    while (_deviceSessions.length >= _maxDeviceSessions) {
      _deviceSessions.remove(_deviceSessions.keys.first);
    }
    final token = base64UrlEncode(
      List<int>.generate(32, (_) => _rng.nextInt(256)),
    );
    _deviceSessions[token] = now.add(_deviceSessionTtl);
    return token;
  }

  bool _deviceSessionValid(String token) {
    final exp = _deviceSessions[token];
    if (exp == null) return false;
    if (DateTime.now().isAfter(exp)) {
      _deviceSessions.remove(token);
      return false;
    }
    return true;
  }

  /// Role API key dari header Authorization (RBAC). Null bila Bearer bukan
  /// API key terdaftar. Perbandingan constant-time per kandidat.
  String? _apiKeyRole(HttpRequest req) {
    final h = req.headers.value('authorization') ?? '';
    if (!h.startsWith('Bearer ')) return null;
    final presented = h.substring(7);
    for (final entry in apiKeys.entries) {
      if (_constantTimeEquals(presented, entry.key)) {
        return entry.value;
      }
    }
    return null;
  }

  /// Kebijakan RBAC per (method, path):
  /// - `viewer`: hanya GET/HEAD.
  /// - `operator`: semua method kecuali DELETE dan path destruktif
  ///   (`/v1/config`, `/v1/backup`, `/v1/auth` — termasuk turunannya).
  /// - `admin`: akses penuh.
  bool _roleAllowed(String role, String method, String path) {
    switch (role) {
      case 'admin':
        return true;
      case 'viewer':
        return method == 'GET' || method == 'HEAD';
      case 'operator':
        if (method == 'DELETE') return false;
        const destructivePrefixes = [
          '/v1/config',
          '/v1/backup',
          '/v1/auth',
          '/v1/governance/init',
        ];
        for (final prefix in destructivePrefixes) {
          if (path == prefix || path.startsWith('$prefix/')) return false;
        }
        return true;
      default:
        return false;
    }
  }

  /// Same-origin web UI session (Jalur A fase 2): browser menerima cookie
  /// HttpOnly + SameSite=Strict saat memuat index UI; API menerima cookie
  /// ini sebagai pengganti Bearer sehingga pengguna tidak perlu memasukkan
  /// token di lokal. Permintaan cross-site ditolak dua lapis: browser tidak
  /// mengirim cookie SameSite=Strict, dan header `Origin` yang ada wajib
  /// cocok dengan host yang diizinkan. Host allowlist + bind loopback tetap
  /// jadi lapis pertama.
  bool _uiCookieAuthorized(HttpRequest req) {
    final cookies = req.headers.value(HttpHeaders.cookieHeader);
    if (cookies == null) return false;
    for (final part in cookies.split(';')) {
      final trimmed = part.trim();
      if (!trimmed.startsWith('$_uiCookieName=')) continue;
      final value = trimmed.substring(_uiCookieName.length + 1);
      if (_constantTimeEquals(value, _uiSecret)) {
        final origin = req.headers.value('origin');
        if (origin != null && !_originAllowed(origin)) return false;
        return true;
      }
    }
    return false;
  }

  bool _originAllowed(String origin) {
    final uri = Uri.tryParse(origin);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return false;
    }
    final host = uri.host.toLowerCase();
    if (host.isEmpty) return false;
    const loopback = {'127.0.0.1', 'localhost', '::1'};
    if (loopback.contains(host) || host == this.host.toLowerCase()) {
      return true;
    }
    if (_allowedHostSet.contains(host)) return true;
    // docs/81 — Origin IP LAN sendiri (perangkat lain buka via IP langsung)
    // hanya diterima saat bind non-loopback; sinkron dengan _hostAllowed.
    if (!_isLoopbackBind) {
      return _ownAddressesCache.contains(host);
    }
    return false;
  }

  /// Hostname tambahan yang sudah dinormalisasi (lowercase); dihitung
  /// sekali di konstruktor karena [allowedHosts] immutable.
  late final Set<String> _allowedHostSet = {
    for (final raw in allowedHosts)
      if (_hostnameOf(raw).isNotEmpty) _hostnameOf(raw),
  };

  /// Constant-time token comparison (B-08).
  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < b.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  /// Short-lived one-time tickets for WebSocket auth (B-08): browsers cannot
  /// set headers on WebSocket, so the UI exchanges its Bearer token for a
  /// 30-second single-use ticket via POST /v1/auth/ticket.
  static const _ticketTtl = Duration(seconds: 30);
  final _tickets = <String, DateTime>{};

  /// Same-origin UI session cookie (Jalur A fase 2) — lihat
  /// [_uiCookieAuthorized]. 32 byte acak per proses; mati setelah restart
  /// daemon karena nilai lama tidak lagi cocok.
  static const _uiCookieName = 'tiko_web_session';
  static const _uiCookieMaxAge =
      86400; // Duration(hours: 24) — const-eval tidak boleh akses properti
  late final String _uiSecret = base64UrlEncode(
    List<int>.generate(32, (_) => _rng.nextInt(256)),
  );

  String _issueTicket() {
    final ticket = base64UrlEncode(
      List<int>.generate(32, (_) => _rng.nextInt(256)),
    );
    _tickets[ticket] = DateTime.now().add(_ticketTtl);
    while (_tickets.length > 256) {
      _tickets.remove(_tickets.keys.first);
    }
    return ticket;
  }

  bool _consumeTicket(String ticket) {
    final exp = _tickets.remove(ticket);
    if (exp == null) return false;
    return DateTime.now().isBefore(exp);
  }

  void _pruneTickets() {
    final now = DateTime.now();
    _tickets.removeWhere((_, exp) => now.isAfter(exp));
  }

  /// Reject requests whose Host header does not match the local bind
  /// (B-08: DNS-rebinding surface). docs/81: hostname tambahan boleh lewat
  /// [allowedHosts]; saat bind non-loopback, alamat IP interface sendiri
  /// juga diizinkan (perangkat LAN memakai IP langsung).
  bool _hostAllowed(HttpRequest req) {
    final hostname = _hostnameOf(req.headers.value('host'));
    if (hostname.isEmpty) return false;
    const loopback = {'127.0.0.1', 'localhost', '::1', '[::1]'};
    if (loopback.contains(hostname)) return true;
    if (hostname == host.toLowerCase()) return true;
    if (_allowedHostSet.contains(hostname)) return true;
    if (!_isLoopbackBind) return _ownAddressesCache.contains(hostname);
    return false;
  }

  /// Hostname dari header Host/Origin: lowercase, port dipangkas
  /// (IPv6 literal dijaga bentuknya).
  static String _hostnameOf(String? raw) {
    final host = (raw ?? '').toLowerCase().trim();
    if (host.isEmpty) return '';
    final hostname = host.contains(':') && !host.startsWith('[')
        ? host.substring(0, host.lastIndexOf(':'))
        : host;
    // IPv6 literal di Host header tanpa bracket (mis. `::1:8787` dipecah
    // di atas); bentuk berbracket dari Origin disejajarkan di sini.
    if (hostname.startsWith('[') && hostname.endsWith(']')) {
      return hostname.substring(1, hostname.length - 1);
    }
    return hostname;
  }

  bool get _isLoopbackBind =>
      const {'127.0.0.1', 'localhost', '::1'}.contains(host.toLowerCase());

  /// Cache alamat IP interface sendiri (TTL 60s) — bila bind non-loopback,
  /// Host header berupa IP LAN milik mesin ini diizinkan. Best-effort:
  /// gagal enumerasi interface → kosong (fail-closed). Cek sinkron memakai
  /// cache; refresh dipanggil di awal setiap request.
  List<String> _ownAddressesCache = const [];
  DateTime? _ownAddressesAt;

  Future<void> _refreshOwnAddresses() async {
    final at = _ownAddressesAt;
    if (at != null &&
        DateTime.now().difference(at) < const Duration(seconds: 60)) {
      return;
    }
    try {
      _ownAddressesCache = await ownAddressesProvider();
    } catch (_) {
      _ownAddressesCache = const [];
    }
    _ownAddressesAt = DateTime.now();
  }

  /// (docs/81) Apakah cookie UI boleh diterbitkan untuk request ini:
  /// bind loopback selalu boleh (perilaku lama); bind non-loopback butuh
  /// gerbang eksplisit [uiCookieLan] dan listener HTTPS. Perangkat LAN tanpa
  /// kedua syarat itu tetap bisa memakai bearer token tapi tidak mendapat
  /// sesi cookie otomatis.
  bool _uiCookieIssuanceAllowed(HttpRequest req, {bool secure = false}) {
    if (_isLoopbackBind) return true;
    if (!uiCookieLan || !secure) return false;
    return _hostAllowed(req);
  }

  /// Executes [run] once per [key]; duplicate requests replay the stored
  /// response instead of re-running side effects. Failed runs are evicted
  /// so a retry gets a fresh chance.
  Future<Map<String, dynamic>> _runIdempotent(
    String key,
    Future<Map<String, dynamic>> Function() run,
  ) {
    final inFlight = _idempotencyCache[key];
    if (inFlight != null) return inFlight;
    final started = run();
    _idempotencyCache[key] = started;
    while (_idempotencyCache.length > _idempotencyLimit) {
      _idempotencyCache.remove(_idempotencyCache.keys.first);
    }
    unawaited(
      started.catchError((Object _) {
        _idempotencyCache.remove(key);
        return <String, dynamic>{};
      }),
    );
    return started;
  }

  Future<void> _handle(HttpRequest req, {bool secure = false}) async {
    // docs/127 — mTLS fail-closed: tanpa sertifikat klien, request ditolak
    // sebelum host check/auth handler apa pun.
    if (requireMtls && req.certificate == null) {
      _error(req, 401, 'mtls_required', 'client certificate required');
      return;
    }
    // docs/81 — refresh cache alamat interface (TTL 60s, hampir gratis)
    // sebelum cek Host agar akses via IP LAN selalu terlihat.
    await _refreshOwnAddresses();
    if (!_hostAllowed(req)) {
      req.response.statusCode = 421;
      await req.response.close();
      return;
    }
    req.response.headers.set(
      'Access-Control-Allow-Headers',
      'Authorization, Content-Type, Idempotency-Key',
    );
    if (req.method == 'OPTIONS') {
      req.response.statusCode = 204;
      await req.response.close();
      return;
    }

    final path = req.uri.path;

    if (path == '/v1/auth/ticket' && req.method == 'POST') {
      // Ticket WS untuk klien yang tidak bisa memasang header (browser).
      // RBAC (TIKO_API_KEYS) diiterima: kepemilikan ticket setara izin
      // mengirim pesan, jadi role dievaluasi terhadap POST /v1/messages —
      // operator/admin boleh, viewer tetap ditolak (fail-closed).
      final ticketRole = _apiKeyRole(req);
      if (!_auth(req) &&
          !(ticketRole != null &&
              _roleAllowed(ticketRole, 'POST', '/v1/messages'))) {
        _error(req, 401, 'unauthorized', 'unauthorized');
        return;
      }
      _pruneTickets();
      _json(req, {
        'ticket': _issueTicket(),
        'ttl_seconds': _ticketTtl.inSeconds,
      });
      return;
    }

    // Static UI (no auth for assets — local bind only)
    if (req.method == 'GET' && _isStatic(path)) {
      await _serveStatic(req, path, secure: secure);
      return;
    }

    // docs/80 — GET /v1/assets/<id> PUBLIK (tanpa auth): id = sha256 hex
    // dari konten, tidak bisa ditebak; fitur opt-in `agent.assets`, hanya
    // menyajikan byte yang pernah di-upload (read-only, mime allowlist).
    // Ini satu-satunya jalur API tanpa auth selain static/health/webhook,
    // karena API sosial (Pinterest/Instagram/YouTube/TikTok) men-fetch URL
    // media tanpa kredensial operator.
    final assetMatch = _assetItemRe.firstMatch(path);
    if (req.method == 'GET' && assetMatch != null) {
      if (assetGetProvider == null) {
        _error(req, 501, 'not_implemented', 'asset host not configured');
        return;
      }
      final asset = await assetGetProvider!(assetMatch.group(1)!);
      if (asset == null) {
        _error(req, 404, 'not_found', 'aset tidak ditemukan');
        return;
      }
      final bytes = asset['bytes'];
      final mime = asset['mime'];
      if (bytes is! List<int> || mime is! String) {
        _error(req, 502, 'upstream_error', 'aset tidak valid');
        return;
      }
      req.response.headers.contentType = ContentType.parse(mime);
      req.response.headers.set(
        'Cache-Control',
        'public, max-age=31536000, immutable',
      );
      req.response.headers.set('X-Content-Type-Options', 'nosniff');
      req.response.add(bytes);
      await req.response.close();
      return;
    }

    // docs/82 — GET /v1/tls/ca PUBLIK (tanpa auth): dipakai justru SEBELUM
    // perangkat mempercayai CA lokal; hanya menyajikan PEM sertifikat root
    // (bagian publik), private key tidak pernah tervalidasi jalur ini.
    if (path == '/v1/tls/ca' && req.method == 'GET') {
      final provider = caCertProvider;
      if (provider == null) {
        _error(req, 501, 'not_implemented', 'tls not configured (api.tls)');
        return;
      }
      final pem = await provider();
      if (pem == null || pem.isEmpty) {
        _error(req, 501, 'not_implemented', 'tls not configured (api.tls)');
        return;
      }
      req.response.headers.contentType = ContentType.parse(
        'application/x-pem-file',
      );
      req.response.headers.set('X-Content-Type-Options', 'nosniff');
      req.response.write(pem);
      await req.response.close();
      return;
    }

    // docs/83 — GET /v1/tls/mobileconfig PUBLIK (tanpa auth): profil iOS
    // yang membungkus root CA saja (bagian publik, setara /v1/tls/ca);
    // instalasi tetap butuh konfirmasi user di perangkat.
    if (path == '/v1/tls/mobileconfig' && req.method == 'GET') {
      final provider = mobileConfigProvider;
      if (provider == null) {
        _error(req, 501, 'not_implemented', 'tls not configured (api.tls)');
        return;
      }
      final profile = await provider();
      if (profile == null || profile.isEmpty) {
        _error(req, 501, 'not_implemented', 'tls not configured (api.tls)');
        return;
      }
      req.response.headers.contentType = ContentType.parse(
        'application/x-apple-aspen-config',
      );
      req.response.headers.set('X-Content-Type-Options', 'nosniff');
      req.response.write(profile);
      await req.response.close();
      return;
    }

    // docs/83 — GET /v1/tls/status: metadata TLS agregat (auth wajib,
    // tanpa path key/secret).
    if (path == '/v1/tls/status' && req.method == 'GET') {
      if (!_auth(req)) {
        _error(req, 401, 'unauthorized', 'unauthorized');
        return;
      }
      if (tlsStatusProvider == null) {
        _error(req, 501, 'not_implemented', 'tls not configured (api.tls)');
        return;
      }
      _json(req, await tlsStatusProvider!());
      return;
    }

    // docs/83 — GET /v1/tls/clients: daftar sertifikat klien (auth wajib;
    // 501 bila api.client_certs off).
    if (path == '/v1/tls/clients' && req.method == 'GET') {
      if (!_auth(req)) {
        _error(req, 401, 'unauthorized', 'unauthorized');
        return;
      }
      if (clientCertsLister == null) {
        _error(
          req,
          501,
          'not_implemented',
          'client certs not configured (api.client_certs)',
        );
        return;
      }
      _json(req, {'clients': await clientCertsLister!()});
      return;
    }

    // docs/83 — POST /v1/tls/clients: terbitkan sertifikat klien + PKCS#12
    // (auth wajib; 400 device_id kosong; 501 bila api.client_certs off;
    // StateError dari issuer → 502 upstream).
    if (path == '/v1/tls/clients' && req.method == 'POST') {
      if (!_auth(req)) {
        _error(req, 401, 'unauthorized', 'unauthorized');
        return;
      }
      if (clientCertIssuer == null) {
        _error(
          req,
          501,
          'not_implemented',
          'client certs not configured (api.client_certs)',
        );
        return;
      }
      Map<String, dynamic> body;
      try {
        final raw = jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join());
        if (raw is! Map<String, dynamic>) {
          _error(req, 400, 'invalid_request', 'body harus JSON object');
          return;
        }
        body = raw;
      } catch (_) {
        _error(req, 400, 'invalid_request', 'body JSON tidak valid');
        return;
      }
      final deviceId = body['device_id'];
      if (deviceId is! String || deviceId.trim().isEmpty) {
        _error(req, 400, 'invalid_request', 'device_id wajib string');
        return;
      }
      try {
        _json(req, await clientCertIssuer!(body));
      } on StateError catch (e) {
        _error(req, 502, 'upstream_error', '$e');
      }
      return;
    }

    // docs/84 — POST /v1/tls/clients/mobileconfig: profil iOS gabungan
    // (root CA + identitas klien PKCS#12 berisi KEY PRIVAT). Auth WAJIB
    // dan SELALU (justru karena payload sensitif); 400 device_id kosong;
    // 501 bila api.client_certs off; StateError dari provider → 502.
    if (path == '/v1/tls/clients/mobileconfig' && req.method == 'POST') {
      if (!_auth(req)) {
        _error(req, 401, 'unauthorized', 'unauthorized');
        return;
      }
      if (clientMobileConfigProvider == null) {
        _error(
          req,
          501,
          'not_implemented',
          'client certs not configured (api.client_certs)',
        );
        return;
      }
      Map<String, dynamic> body;
      try {
        final raw = jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join());
        if (raw is! Map<String, dynamic>) {
          _error(req, 400, 'invalid_request', 'body harus JSON object');
          return;
        }
        body = raw;
      } catch (_) {
        _error(req, 400, 'invalid_request', 'body JSON tidak valid');
        return;
      }
      final deviceId = body['device_id'];
      if (deviceId is! String || deviceId.trim().isEmpty) {
        _error(req, 400, 'invalid_request', 'device_id wajib string');
        return;
      }
      String profile;
      try {
        profile = await clientMobileConfigProvider!(body);
      } on StateError catch (e) {
        _error(req, 502, 'upstream_error', '$e');
        return;
      }
      req.response.headers.contentType = ContentType.parse(
        'application/x-apple-aspen-config',
      );
      req.response.headers.set('X-Content-Type-Options', 'nosniff');
      req.response.write(profile);
      await req.response.close();
      return;
    }

    // docs/84 — POST /v1/device/challenge: nonce sekali-pakai untuk device
    // auth PoP. Sengaja tanpa auth (setara ServerHello di TLS): yang
    // dijaga adalah key privat perangkat, bukan nonce. 501 bila
    // api.client_certs off; 400 device_id tidak valid.
    if (path == '/v1/device/challenge' && req.method == 'POST') {
      if (deviceChallengeIssuer == null) {
        _error(
          req,
          501,
          'not_implemented',
          'client certs not configured (api.client_certs)',
        );
        return;
      }
      Map<String, dynamic> body;
      try {
        final raw = jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join());
        if (raw is! Map<String, dynamic>) {
          _error(req, 400, 'invalid_request', 'body harus JSON object');
          return;
        }
        body = raw;
      } catch (_) {
        _error(req, 400, 'invalid_request', 'body JSON tidak valid');
        return;
      }
      final deviceId = body['device_id'];
      if (deviceId is! String || deviceId.trim().isEmpty) {
        _error(req, 400, 'invalid_request', 'device_id wajib string');
        return;
      }
      try {
        _json(req, deviceChallengeIssuer!(deviceId.trim()));
      } on ArgumentError catch (e) {
        _error(req, 400, 'invalid_request', '$e');
      }
      return;
    }

    // docs/84 — POST /v1/device/auth: verifikasi proof-of-possession
    // (signature nonce dengan key privat klien) → token sesi berumur
    // pendek (`tiko_devsession_*`) dipakai sebagai Bearer. Tanpa auth
    // klasik by design — PoP adalah autentikasinya; signature salah → 401.
    if (path == '/v1/device/auth' && req.method == 'POST') {
      if (deviceAuthVerifier == null) {
        _error(
          req,
          501,
          'not_implemented',
          'client certs not configured (api.client_certs)',
        );
        return;
      }
      Map<String, dynamic> body;
      try {
        final raw = jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join());
        if (raw is! Map<String, dynamic>) {
          _error(req, 400, 'invalid_request', 'body harus JSON object');
          return;
        }
        body = raw;
      } catch (_) {
        _error(req, 400, 'invalid_request', 'body JSON tidak valid');
        return;
      }
      final deviceId = body['device_id']?.toString() ?? '';
      final nonce = body['nonce']?.toString() ?? '';
      final signature = body['signature']?.toString() ?? '';
      if (deviceId.isEmpty || nonce.isEmpty || signature.isEmpty) {
        _error(
          req,
          400,
          'invalid_request',
          'device_id, nonce, dan signature wajib',
        );
        return;
      }
      bool verified;
      try {
        verified = await deviceAuthVerifier!(deviceId, nonce, signature);
      } on ArgumentError catch (e) {
        _error(req, 400, 'invalid_request', '$e');
        return;
      }
      if (!verified) {
        _error(
          req,
          401,
          'invalid_proof',
          'verifikasi proof-of-possession gagal',
        );
        return;
      }
      final expires = DateTime.now().add(_deviceSessionTtl);
      _json(req, {
        'ok': true,
        'token_type': 'device_session',
        'token': '$_deviceSessionPrefix${_issueDeviceSession()}',
        'device_id': deviceId,
        'expires_at': expires.toIso8601String(),
      });
      return;
    }

    // docs/82 — POST /v1/tls/install-trust: pasang CA lokal ke trust store
    // OS (prompt admin/UAC ditampilkan oleh OS). Fail-closed berlapis:
    // auth wajib (bearer/cookie UI) DAN remote loopback saja — perangkat
    // LAN lain memasang CA manual (lihat docs/82 §5).
    if (path == '/v1/tls/install-trust' && req.method == 'POST') {
      if (!_auth(req)) {
        _error(req, 401, 'unauthorized', 'unauthorized');
        return;
      }
      final remote = req.connectionInfo?.remoteAddress;
      if (remote == null || !remote.isLoopback) {
        _error(req, 403, 'forbidden', 'install-trust hanya dari mesin sendiri');
        return;
      }
      if (tlsTrustInstaller == null) {
        _error(req, 501, 'not_implemented', 'tls not configured (api.tls)');
        return;
      }
      final result = await tlsTrustInstaller!();
      _json(req, result);
      return;
    }

    // Inbound platform webhooks authenticate with HMAC signatures, not
    // with the local bearer token, so they are routed before _auth.
    if (path == '/webhooks/whatsapp' ||
        path == '/webhooks/slack' ||
        path == '/webhooks/teams') {
      final endpoint = webhookEndpoint;
      if (endpoint == null) {
        _error(req, 403, 'forbidden', 'webhook endpoint not configured');
      } else {
        await endpoint.handle(req, path);
      }
      return;
    }

    if (path == '/v1/stream' && WebSocketTransformer.isUpgradeRequest(req)) {
      final ticket = req.uri.queryParameters['ticket'];
      // RBAC (TIKO_API_KEYS) diiterima: koneksi WS setara POST /v1/messages
      // + POST /v1/approvals/<id>, jadi role dievaluasi dengan policy yang
      // sama — viewer (GET/HEAD saja) tetap ditolak (fail-closed).
      final wsRole = _apiKeyRole(req);
      final authorized =
          (ticket != null && _consumeTicket(ticket)) ||
          _auth(req) ||
          (wsRole != null && _roleAllowed(wsRole, 'POST', '/v1/messages'));
      if (!authorized) {
        req.response.statusCode = 401;
        await req.response.close();
        return;
      }
      final ws = await WebSocketTransformer.upgrade(req);
      _wsClients.add(ws);
      ws.listen(
        (data) async {
          try {
            final json = jsonDecode(data as String) as Map<String, dynamic>;
            // C4 Chat-UX: permintaan stop kooperatif. Frame cancel diproses
            // lewat callback meskipun ada turn lain pada koneksi yang sama
            // yang sedang berjalan (callback listen tidak saling blokir).
            if (json['type'] == 'cancel') {
              if (onCancelTurn == null) {
                _sendWsEvent(ws, {'type': 'cancel_ack', 'ok': false});
                return;
              }
              final ok = await onCancelTurn!(
                json['session_key'] as String? ?? 'ws:default',
              );
              _sendWsEvent(ws, {'type': 'cancel_ack', 'ok': ok});
              return;
            }
            if (json['type'] == 'confirm_response') {
              final id = json['id'] as String? ?? '';
              final allow = json['allow'] == true;
              final actor = _sanitizeActor(json['actor'] as String?);
              final ok =
                  id.isNotEmpty &&
                  await (decideApproval?.call(id, allow, actor: actor) ??
                      Future.value(false));
              _sendWsEvent(ws, {'type': 'confirm_result', 'id': id, 'ok': ok});
              return;
            }
            final text = json['text'] as String? ?? '';
            final sessionKey = json['session_key'] as String? ?? 'ws:default';
            final userKey = json['user_key'] as String? ?? 'ws';
            if (text.isEmpty) return;
            final attachments = _parseAttachments(json['attachments']);
            _sendWsEvent(ws, {'type': 'typing'});
            final inbound = InboundMessage(
              channel: 'http',
              userKey: userKey,
              sessionKey: sessionKey,
              text: text,
              attachments: attachments,
            );
            final withProgress = onMessageWithProgress;
            final answer = withProgress == null
                ? await onMessage(inbound)
                : await withProgress(
                    inbound,
                    (frame) => _sendWsEvent(ws, frame),
                  );
            _sendWsEvent(ws, {'type': 'text', 'text': answer});
            _sendWsEvent(ws, {'type': 'done'});
            await ws.close();
          } on ApiRequestException catch (e) {
            _sendWsEvent(ws, {'type': 'error', 'message': e.message});
            await ws.close(WebSocketStatus.policyViolation, e.message);
          } catch (e) {
            _sendWsEvent(ws, {'type': 'error', 'message': e.toString()});
            await ws.close(
              WebSocketStatus.internalServerError,
              'request failed',
            );
          }
        },
        onDone: () => _wsClients.remove(ws),
        onError: (_) => _wsClients.remove(ws),
      );
      return;
    }

    final apiKeyRole = _apiKeyRole(req);
    if (!_auth(req) && path != '/health') {
      if (apiKeyRole == null) {
        req.response.statusCode = 401;
        req.response.write(
          jsonEncode({
            'ok': false,
            'code': 'unauthorized',
            'error': 'unauthorized',
            'retryable': false,
          }),
        );
        await req.response.close();
        return;
      }
      if (!_roleAllowed(apiKeyRole, req.method, path)) {
        req.response.statusCode = 403;
        req.response.write(
          jsonEncode({
            'ok': false,
            'code': 'forbidden',
            'error':
                'role "$apiKeyRole" tidak diizinkan untuk '
                '${req.method} $path',
            'retryable': false,
          }),
        );
        await req.response.close();
        return;
      }
    }

    try {
      if (path == '/health') {
        _json(req, {'ok': true});
      } else if (path == '/.well-known/agent-card.json' &&
          req.method == 'GET') {
        _json(req, _a2aAgentCard(req));
      } else if (path == '/v1/a2a' && req.method == 'POST') {
        await _handleA2a(req);
      } else if (path == '/v1/status') {
        final base = statusProvider?.call() ?? {'ok': true};
        // Info Web UI agar CLI/monitor bisa membedakan "API sehat" dari
        // "UI tersedia" tanpa menebak dari response 404.
        final uiHost = host == '0.0.0.0' || host == '::' ? '127.0.0.1' : host;
        _json(req, {
          ...base,
          'web_ui': {
            'available': webRoot != null,
            if (webRoot != null) 'url': 'http://$uiHost:$port/',
          },
        });
      } else if (path == '/v1/sessions' && req.method == 'GET') {
        final sessions =
            await (listSessions?.call() ??
                Future.value(<Map<String, dynamic>>[]));
        _json(req, {'sessions': sessions});
      } else if (path == '/v1/sessions/search' && req.method == 'GET') {
        final q = (req.uri.queryParameters['q'] ?? '').trim();
        if (q.isEmpty) {
          _error(req, 400, 'invalid_request', 'query parameter q wajib');
          return;
        }
        if (sessionSearch == null) {
          _error(req, 501, 'not_implemented', 'session search unsupported');
          return;
        }
        final limit =
            int.tryParse(req.uri.queryParameters['limit'] ?? '') ?? 20;
        final hits = await sessionSearch!(q, limit: limit.clamp(1, 50).toInt());
        _json(req, {'query': q, 'hits': hits});
      } else if (path == '/v1/sessions/delete-bulk' && req.method == 'POST') {
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        final ids = [
          for (final id in (body['ids'] as List? ?? const []))
            if (id is String && id.trim().isNotEmpty) id.trim(),
        ];
        if (ids.isEmpty) {
          _error(req, 400, 'invalid_request', 'ids wajib array non-kosong');
          return;
        }
        final removed = await deleteSessions?.call(ids) ?? 0;
        _json(req, {'deleted': removed, 'requested': ids.length});
      } else if (path.startsWith('/v1/sessions/') &&
          path.endsWith('/duplicate') &&
          req.method == 'POST') {
        final id = Uri.decodeComponent(
          path.substring(
            '/v1/sessions/'.length,
            path.length - '/duplicate'.length,
          ),
        );
        if (id.isEmpty || id.contains('/') || id.contains('..')) {
          _error(req, 400, 'invalid_request', 'invalid session id');
          return;
        }
        final created = await duplicateSession?.call(id);
        if (created == null) {
          _error(
            req,
            404,
            'not_found',
            'session not found or duplicate unsupported',
          );
        } else {
          _json(req, {'session': created});
        }
      } else if (path.startsWith('/v1/sessions/') &&
          path.endsWith('/compact') &&
          req.method == 'POST') {
        // Kompaksi manual sesi (GUI-P4): paritas `/compact` TUI.
        final id = Uri.decodeComponent(
          path.substring(
            '/v1/sessions/'.length,
            path.length - '/compact'.length,
          ),
        );
        if (id.isEmpty || id.contains('/') || id.contains('..')) {
          _error(req, 400, 'invalid_request', 'invalid session id');
          return;
        }
        if (sessionCompactor == null) {
          _error(
            req,
            501,
            'not_implemented',
            'session compactor not configured',
          );
          return;
        }
        try {
          _json(req, await sessionCompactor!(id));
        } on StateError catch (e) {
          _error(req, 404, 'not_found', '$e');
        }
      } else if (path.startsWith('/v1/sessions/') &&
          path.endsWith('/export') &&
          req.method == 'GET') {
        final id = Uri.decodeComponent(
          path.substring(
            '/v1/sessions/'.length,
            path.length - '/export'.length,
          ),
        );
        if (id.isEmpty || id.contains('/') || id.contains('..')) {
          _error(req, 400, 'invalid_request', 'invalid session id');
          return;
        }
        final format = req.uri.queryParameters['format'] ?? 'md';
        if (!const {'md', 'json', 'txt'}.contains(format)) {
          _error(
            req,
            400,
            'invalid_request',
            'format harus salah satu dari: md, json, txt',
          );
          return;
        }
        final exported = await exportSession?.call(id, format);
        if (exported == null) {
          _error(
            req,
            404,
            'not_found',
            'session not found or export unsupported',
          );
          return;
        }
        final mime = switch (format) {
          'json' => 'application/json; charset=utf-8',
          'txt' => 'text/plain; charset=utf-8',
          _ => 'text/markdown; charset=utf-8',
        };
        req.response.headers.set(HttpHeaders.contentTypeHeader, mime);
        req.response.headers.set(
          'content-disposition',
          'attachment; filename="session-${Uri.encodeComponent(id)}.$format"',
        );
        req.response.write(exported['content'] ?? '');
        await req.response.close();
      } else if (path.startsWith('/v1/sessions/') &&
          path.endsWith('/messages') &&
          req.method == 'GET') {
        final id = Uri.decodeComponent(
          path.substring(
            '/v1/sessions/'.length,
            path.length - '/messages'.length,
          ),
        );
        if (id.isEmpty ||
            id.contains('/') ||
            id.contains('\\') ||
            id.contains('..')) {
          _error(req, 400, 'invalid_request', 'invalid session id');
          return;
        }
        final api = sessionMessages;
        if (api == null) {
          _error(req, 501, 'not_implemented', 'session history not configured');
          return;
        }
        final q = req.uri.queryParameters;
        final limit = ((int.tryParse(q['limit'] ?? '') ?? 50).clamp(
          1,
          200,
        )).toInt();
        final offset = ((int.tryParse(q['offset'] ?? '') ?? 0).clamp(
          0,
          200,
        )).toInt();
        final messages = await api(id, limit: limit, offset: offset);
        _json(req, {
          'session_id': id,
          'messages': messages,
          'limit': limit,
          'offset': offset,
        });
      } else if (path.startsWith('/v1/sessions/') && req.method == 'DELETE') {
        final id = Uri.decodeComponent(path.substring('/v1/sessions/'.length));
        if (id.isEmpty ||
            id.contains('/') ||
            id.contains('\\') ||
            id.contains('..')) {
          _error(req, 400, 'invalid_request', 'invalid session id');
        } else {
          final ok = await (deleteSession?.call(id) ?? Future.value(false));
          _json(req, {'deleted': ok});
        }
      } else if (path.startsWith('/v1/sessions/') && req.method == 'PATCH') {
        final id = Uri.decodeComponent(path.substring('/v1/sessions/'.length));
        if (id.isEmpty ||
            id.contains('/') ||
            id.contains('\\') ||
            id.contains('..')) {
          _error(req, 400, 'invalid_request', 'invalid session id');
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        final title = body['title'] as String?;
        final pinned = body['pinned'] is bool ? body['pinned'] as bool : null;
        final archived = body['archived'] is bool
            ? body['archived'] as bool
            : null;
        final update = updateSession;
        if (update != null) {
          final ok = await update(
            id,
            title: title,
            pinned: pinned,
            archived: archived,
          );
          if (!ok) {
            _error(
              req,
              404,
              'not_found',
              'session not found or update unsupported',
            );
          } else {
            _json(req, {
              'ok': true,
              'id': id,
              'title': title,
              'pinned': pinned,
              'archived': archived,
            });
          }
          return;
        }
        // Fallback host lama: hanya rename.
        final ok =
            await (renameSession?.call(id, title ?? '') ?? Future.value(false));
        if (!ok) {
          _error(
            req,
            404,
            'not_found',
            'session not found or rename unsupported',
          );
        } else {
          _json(req, {'ok': true, 'id': id, 'title': title});
        }
      } else if (path == '/v1/doctor' && req.method == 'GET') {
        final d =
            await (doctorProvider?.call() ??
                Future.value(<Map<String, dynamic>>[]));
        _json(req, {'checks': d});
      } else if (path == '/v1/capabilities' && req.method == 'GET') {
        _json(req, capabilitiesProvider?.call() ?? {'ok': true});
      } else if (path == '/v1/events' && req.method == 'GET') {
        _json(req, {'events': eventsProvider?.call() ?? []});
      } else if (path == '/v1/tasks' && req.method == 'GET') {
        final tasks =
            await (tasksProvider?.call() ??
                Future.value(<Map<String, dynamic>>[]));
        _json(req, {'tasks': tasks});
      } else if (path == '/v1/tasks' && req.method == 'POST') {
        final mutator = taskMutator;
        if (mutator == null) {
          _error(req, 501, 'not_implemented', 'task mutator not configured');
          return;
        }
        Map<String, dynamic> body;
        try {
          final decoded = jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join());
          if (decoded is! Map<String, dynamic>) {
            throw const FormatException('body harus JSON object');
          }
          body = decoded;
        } on FormatException catch (e) {
          _error(req, 400, 'invalid_request', '$e');
          return;
        } catch (e) {
          _error(req, 400, 'invalid_request', 'body JSON tidak valid: $e');
          return;
        }
        if (body['title'] is! String ||
            (body['title'] as String).trim().isEmpty) {
          _error(req, 400, 'invalid_request', 'title wajib diisi');
          return;
        }
        if (body.containsKey('created_by') && body['created_by'] is! String) {
          _error(req, 400, 'invalid_request', 'created_by harus string');
          return;
        }
        final result = await mutator('add', null, body);
        if (result == null) {
          _error(req, 409, 'conflict', 'task could not be created');
          return;
        }
        req.response.statusCode = 201;
        _json(req, {'ok': true, 'task': result});
      } else if (path.startsWith('/v1/tasks/') &&
          (req.method == 'POST' || req.method == 'DELETE')) {
        final mutator = taskMutator;
        if (mutator == null) {
          _error(req, 501, 'not_implemented', 'task mutator not configured');
          return;
        }
        final segments = path.substring('/v1/tasks/'.length).split('/');
        final action = req.method == 'DELETE'
            ? (segments.length == 1 ? 'delete' : null)
            : (segments.length == 2 &&
                      ['claim', 'complete', 'fail'].contains(segments[1])
                  ? segments[1]
                  : null);
        if (action == null || segments[0].isEmpty) {
          _error(req, 400, 'invalid_request', 'invalid task path');
          return;
        }
        final id = Uri.decodeComponent(segments[0]);
        if (!RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(id)) {
          _error(req, 400, 'invalid_request', 'invalid task id');
          return;
        }
        Map<String, dynamic> body = <String, dynamic>{};
        if (req.method == 'POST') {
          try {
            final raw = await utf8.decoder.bind(boundedRequestBody(req)).join();
            if (raw.trim().isNotEmpty) {
              final decoded = jsonDecode(raw);
              if (decoded is! Map<String, dynamic>) {
                throw const FormatException('body harus JSON object');
              }
              body = decoded;
            }
          } on FormatException catch (e) {
            _error(req, 400, 'invalid_request', '$e');
            return;
          } catch (e) {
            _error(req, 400, 'invalid_request', 'body JSON tidak valid: $e');
            return;
          }
          for (final key in ['result', 'claimer']) {
            if (body.containsKey(key) && body[key] is! String) {
              _error(req, 400, 'invalid_request', '$key harus string');
              return;
            }
          }
        }
        final result = await mutator(action, id, body);
        if (result == null ||
            (action == 'delete' && result['deleted'] != true)) {
          _error(
            req,
            action == 'delete' ? 404 : 409,
            action == 'delete' ? 'not_found' : 'conflict',
            action == 'delete'
                ? 'task not found'
                : 'task transition is not allowed',
          );
          return;
        }
        _json(
          req,
          action == 'delete' ? {'ok': true} : {'ok': true, 'task': result},
        );
      } else if (path == '/v1/mission/execute' && req.method == 'POST') {
        if (missionExecutor == null) {
          _error(
            req,
            501,
            'not_implemented',
            'mission executor not configured',
          );
          return;
        }
        Map<String, dynamic> body = const {};
        final raw = await utf8.decoder.bind(boundedRequestBody(req)).join();
        if (raw.trim().isNotEmpty) {
          try {
            body = jsonDecode(raw) as Map<String, dynamic>;
          } catch (_) {
            _error(req, 400, 'invalid_request', 'body wajib JSON objek');
            return;
          }
        }
        final cardId = body['card_id'];
        if (cardId != null && cardId is! String) {
          _error(
            req,
            400,
            'invalid_request',
            'card_id wajib string atau absen',
          );
          return;
        }
        final report = await missionExecutor!(cardId as String?);
        _json(req, report);
      } else if (path == '/v1/mission/scan' && req.method == 'POST') {
        if (missionScanner == null) {
          _error(req, 501, 'not_implemented', 'mission scanner not configured');
          return;
        }
        _json(req, await missionScanner!());
      } else if (path == '/v1/mission/autopilot' && req.method == 'GET') {
        if (missionAutopilotSnapshot == null) {
          _error(
            req,
            501,
            'not_implemented',
            'mission autopilot not configured',
          );
          return;
        }
        _json(req, await missionAutopilotSnapshot!());
      } else if (path == '/v1/mission/autopilot/pause' &&
          req.method == 'POST') {
        final paused =
            await (missionAutopilotPause?.call() ?? Future<bool>.value(false));
        if (!paused) {
          _error(
            req,
            501,
            'not_implemented',
            'mission autopilot not configured',
          );
          return;
        }
        _json(req, {'ok': true, 'paused': true});
      } else if (path == '/v1/mission/autopilot/resume' &&
          req.method == 'POST') {
        final resumed =
            await (missionAutopilotResume?.call() ?? Future<bool>.value(false));
        if (!resumed) {
          _error(
            req,
            501,
            'not_implemented',
            'mission autopilot not configured',
          );
          return;
        }
        _json(req, {'ok': true, 'paused': false});
      } else if (path == '/v1/mission/retention' && req.method == 'GET') {
        final snap =
            await (missionRetentionProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'mission retention not configured',
                )));
        _json(req, snap);
      } else if (path == '/v1/mission/retention/reset' &&
          req.method == 'POST') {
        if (missionRetentionReset == null) {
          _error(
            req,
            501,
            'not_implemented',
            'mission retention not configured',
          );
          return;
        }
        Map<String, dynamic> body = const {};
        final raw = await utf8.decoder.bind(boundedRequestBody(req)).join();
        if (raw.trim().isNotEmpty) {
          try {
            body = jsonDecode(raw) as Map<String, dynamic>;
          } catch (_) {
            _error(req, 400, 'invalid_request', 'body wajib JSON objek');
            return;
          }
        }
        final key = body['key'];
        if (key != null && key is! String) {
          _error(req, 400, 'invalid_request', 'key wajib string atau absen');
          return;
        }
        final removed = await missionRetentionReset!((key as String?)?.trim());
        _json(req, {'ok': true, 'removed': removed});
      } else if (path == '/v1/logs' && req.method == 'GET') {
        final logs =
            await (logsProvider?.call() ??
                Future.value(<Map<String, dynamic>>[]));
        _json(req, {'logs': logs});
      } else if (path.startsWith('/v1/logs/') && req.method == 'GET') {
        final name = Uri.decodeComponent(path.substring('/v1/logs/'.length));
        if (name.isEmpty ||
            name.contains('/') ||
            name.contains('\\') ||
            name.contains('..')) {
          _error(req, 400, 'invalid_request', 'invalid log name');
        } else {
          final content =
              await (logContentProvider?.call(name) ??
                  Future<Map<String, dynamic>?>.value(null));
          if (content == null) {
            _error(req, 404, 'not_found', 'log not found');
          } else {
            _json(req, content);
          }
        }
      } else if (path == '/v1/approvals' && req.method == 'GET') {
        final list =
            await (listApprovals?.call() ??
                Future.value(<Map<String, dynamic>>[]));
        _json(req, {'approvals': list});
      } else if (path == '/v1/plans' && req.method == 'GET') {
        // P2 plan gate: daftar rencana (opsional filter ?session_id=).
        final sessionId = req.uri.queryParameters['session_id'];
        final list =
            await (listPlans?.call(sessionId) ??
                Future.value(<Map<String, dynamic>>[]));
        _json(req, {'plans': list});
      } else if (path.startsWith('/v1/plans/') && req.method == 'POST') {
        // P2 plan gate: satu-satunya jalur approve/reject oleh user.
        final parts = path.substring('/v1/plans/'.length).split('/');
        final id = parts.first;
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        final allow = body['approve'] == true || path.endsWith('/approve');
        final actor =
            _sanitizeActor(body['actor'] as String?) ??
            _sanitizeActor(req.headers.value('x-tiko-actor'));
        final updated =
            await (decidePlan?.call(
                  id,
                  allow,
                  actor: actor,
                  reason: body['reason'] as String?,
                ) ??
                Future<Map<String, dynamic>?>.value(null));
        if (updated == null) {
          _error(req, 404, 'not_found', 'plan not found');
        } else {
          _json(req, updated);
        }
      } else if (path.startsWith('/v1/approvals/') && req.method == 'POST') {
        final id = path.substring('/v1/approvals/'.length).split('/').first;
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        final allow = body['approve'] == true || path.endsWith('/approve');
        final actor =
            _sanitizeActor(body['actor'] as String?) ??
            _sanitizeActor(req.headers.value('x-tiko-actor'));
        final ok =
            await (decideApproval?.call(id, allow, actor: actor) ??
                Future.value(false));
        _json(req, {'ok': ok, 'id': id, 'approve': allow});
      } else if (path == '/v1/messages' && req.method == 'POST') {
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        final text = body['text'] as String? ?? '';
        final sessionKey = body['session_key'] as String? ?? 'http:default';
        final userKey = body['user_key'] as String? ?? 'http';
        final idempotencyKey = req.headers.value('idempotency-key') ?? '';
        List<Attachment> attachments;
        try {
          attachments = _parseAttachments(body['attachments']);
        } on ApiRequestException catch (e) {
          _error(req, e.status, e.code, e.message);
          return;
        }
        final wantStream =
            body['stream'] == true ||
            (req.headers.value(HttpHeaders.acceptHeader) ?? '').contains(
              'text/event-stream',
            );
        if (wantStream &&
            idempotencyKey.trim().isEmpty &&
            onMessageWithProgress != null) {
          await _streamMessagesSse(
            req,
            InboundMessage(
              channel: 'http',
              userKey: userKey,
              sessionKey: sessionKey,
              text: text,
              attachments: attachments,
            ),
          );
          return;
        }
        if (idempotencyKey.trim().isEmpty) {
          final answer = await onMessage(
            InboundMessage(
              channel: 'http',
              userKey: userKey,
              sessionKey: sessionKey,
              text: text,
              attachments: attachments,
            ),
          );
          _json(req, {'text': answer});
        } else {
          final replayed = _idempotencyCache.containsKey(idempotencyKey);
          final result = await _runIdempotent(idempotencyKey, () async {
            final answer = await onMessage(
              InboundMessage(
                channel: 'http',
                userKey: userKey,
                sessionKey: sessionKey,
                text: text,
                attachments: attachments,
              ),
            );
            return {'text': answer};
          });
          if (replayed) {
            req.response.headers.set('Idempotency-Replayed', 'true');
          }
          final payload = Map<String, dynamic>.from(result);
          if (replayed) {
            payload['idempotent_replay'] = true;
          }
          _json(req, payload);
        }
      } else if (path == '/v1/chat/completions' && req.method == 'POST') {
        // OpenAI-compat endpoint (Hermes-parity P4): expose agent sebagai
        // /v1/chat/completions agar Open WebUI/LibreChat/dll. dapat memakai
        // Tiko. Auth + Host allowlist + bind loopback sama dengan /v1 lain.
        Map<String, dynamic> body;
        try {
          final decoded = jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join());
          if (decoded is! Map<String, dynamic>) {
            throw const FormatException('body harus JSON object');
          }
          body = decoded;
        } on FormatException catch (e) {
          _openaiError(req, 400, 'invalid_request_error', '$e');
          return;
        } catch (e) {
          _openaiError(
            req,
            400,
            'invalid_request_error',
            'body JSON tidak valid: $e',
          );
          return;
        }
        final messages = body['messages'];
        if (messages is! List || messages.isEmpty) {
          _openaiError(
            req,
            400,
            'invalid_request_error',
            'messages wajib array non-kosong',
          );
          return;
        }
        if (messages.length > 100) {
          _openaiError(
            req,
            400,
            'invalid_request_error',
            'maksimum 100 per pesan',
          );
          return;
        }
        final prompt = _openaiPrompt(messages);
        if (prompt == null) {
          _openaiError(
            req,
            400,
            'invalid_request_error',
            'format messages tidak valid: butuh minimal satu pesan user bercontent teks; role tool/function tidak didukung',
          );
          return;
        }
        if (prompt.length > 400000) {
          _openaiError(
            req,
            400,
            'invalid_request_error',
            'prompt terlalu besar: maksimum 400.000 karakter setelah komposisi',
          );
          return;
        }
        final model = (body['model'] as String?)?.trim();
        final sessionKey =
            (body['session_key'] as String?)?.trim().isNotEmpty ?? false
            ? (body['session_key'] as String).trim()
            : 'openai:default';
        final userKey =
            (body['user_key'] as String?)?.trim().isNotEmpty ?? false
            ? (body['user_key'] as String).trim()
            : 'openai';
        final stream = body['stream'] == true;
        final id = 'chatcmpl-${_openaiId()}';
        final created = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        final usedModel = (model == null || model.isEmpty)
            ? 'tiko-agent'
            : model;
        final progressHandler = onMessageWithProgress;
        int reportedTokens = 0;
        int reportedPrompt = 0;
        int reportedCompletion = 0;
        void noteUsage(Map<String, dynamic> frame) {
          if (frame case {'type': 'chat.usage'}) {
            final t = frame['tokens'];
            if (t is int && t > 0) reportedTokens = t;
            final p = frame['prompt'];
            if (p is int && p > 0) reportedPrompt = p;
            final comp = frame['completion'];
            if (comp is int && comp > 0) reportedCompletion = comp;
          }
        }

        Map<String, dynamic> usageMap(String promptStr, String answer) {
          final promptTokens = (promptStr.length / 4).ceil();
          final completionTokens = (answer.length / 4).ceil();
          return {
            'prompt_tokens': promptTokens,
            'completion_tokens': completionTokens,
            'total_tokens': promptTokens + completionTokens,
            if (reportedTokens > 0) 'total_tokens_reported': reportedTokens,
            if (reportedPrompt > 0) 'prompt_tokens_reported': reportedPrompt,
            if (reportedCompletion > 0)
              'completion_tokens_reported': reportedCompletion,
          };
        }

        Future<String> runTurn({
          void Function(Map<String, dynamic> frame)? onFrame,
        }) async {
          final message = InboundMessage(
            channel: 'http',
            userKey: userKey,
            sessionKey: sessionKey,
            text: prompt,
            meta: {
              'source': 'openai_compat',
              if (model != null && model.isNotEmpty) 'requested_model': model,
            },
          );
          if (progressHandler == null) {
            return onMessage(message);
          }
          return progressHandler(message, (frame) {
            noteUsage(frame);
            onFrame?.call(frame);
          });
        }

        if (stream) {
          // S19-B: streaming token-level when handler progress tersedia —
          // setiap frame chat.delta direlay sebagai chat.completion.chunk;
          // tanpa handler progress, satu potong (perilaku lama).
          final res = req.response;
          res.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          res.headers.set('Cache-Control', 'no-cache');
          res.headers.set('Connection', 'keep-alive');
          Future<void> writeChain = Future.value();
          void chunk(Map<String, dynamic> payload) {
            writeChain = writeChain
                .then((_) {
                  res.write('data: ${jsonEncode(payload)}\n\n');
                  return res.flush();
                })
                .catchError((_) {});
          }

          void deltaChunk(Map<String, dynamic> delta) {
            chunk({
              'id': id,
              'object': 'chat.completion.chunk',
              'created': created,
              'model': usedModel,
              'choices': [
                {'index': 0, 'delta': delta, 'finish_reason': null},
              ],
            });
          }

          var sentRole = false;
          String answer;
          try {
            answer = await runTurn(
              onFrame: (frame) {
                if (frame case {
                  'type': 'chat.delta',
                  'text': final String text,
                }) {
                  deltaChunk(
                    sentRole
                        ? {'content': text}
                        : {'role': 'assistant', 'content': text},
                  );
                  sentRole = true;
                }
              },
            );
          } on ApiRequestException catch (e) {
            chunk({
              'error': {
                'message': e.message,
                'type': 'invalid_request_error',
                'code': e.code,
              },
            });
            await writeChain;
            await res.close().catchError((_) {});
            return;
          } catch (e) {
            chunk({
              'error': {'message': '$e', 'type': 'server_error'},
            });
            await writeChain;
            await res.close().catchError((_) {});
            return;
          }
          if (!sentRole) deltaChunk({'role': 'assistant', 'content': answer});
          final finishChunk = <String, dynamic>{
            'id': id,
            'object': 'chat.completion.chunk',
            'created': created,
            'model': usedModel,
            'choices': [
              {'index': 0, 'delta': {}, 'finish_reason': 'stop'},
            ],
            if (reportedTokens > 0) 'usage': usageMap(prompt, answer),
          };
          chunk(finishChunk);
          writeChain = writeChain
              .then((_) {
                res.write('data: [DONE]\n\n');
                return res.flush();
              })
              .catchError((_) {});
          await writeChain;
          await res.close();
        } else {
          final String answer;
          try {
            answer = await runTurn();
          } on ApiRequestException catch (e) {
            _openaiError(req, e.status, 'invalid_request_error', e.message);
            return;
          } catch (e) {
            _openaiError(req, 500, 'server_error', '$e');
            return;
          }
          _json(req, {
            'id': id,
            'object': 'chat.completion',
            'created': created,
            'model': usedModel,
            'choices': [
              {
                'index': 0,
                'message': {'role': 'assistant', 'content': answer},
                'finish_reason': 'stop',
              },
            ],
            'usage': usageMap(prompt, answer),
          });
        }
      } else if (path == '/v1/shutdown' && req.method == 'POST') {
        if (onShutdown == null) {
          _error(req, 409, 'conflict', 'shutdown is unavailable');
        } else {
          // Flush the acknowledgement before signaling agentd to close its
          // HttpServer; otherwise the response can be cut off during teardown.
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({'ok': true}));
          await req.response.close();
          await onShutdown!.call();
        }
      } else if (path == '/v1/ui/actions' && req.method == 'POST') {
        final handler = uiActionHandler;
        if (handler == null) {
          _error(req, 501, 'not_implemented', 'ui actions not configured');
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        final sessionKey = body['session_key'] as String? ?? '';
        final actionId = body['action_id'] as String? ?? '';
        final rawValues = body['values'];
        final values = rawValues is Map
            ? rawValues.map((k, v) => MapEntry(k.toString(), v))
            : <String, dynamic>{};
        final surfaceIdRaw = body['surface_id'];
        final surfaceId = surfaceIdRaw is String ? surfaceIdRaw : null;
        if (sessionKey.isEmpty ||
            sessionKey.length > 128 ||
            !_safeActionId.hasMatch(actionId) ||
            (surfaceId != null && !_safeActionId.hasMatch(surfaceId))) {
          _error(req, 400, 'invalid_request', 'invalid ui action request');
          return;
        }
        try {
          final result = await handler(
            sessionKey,
            actionId,
            values,
            surfaceId: surfaceId,
          );
          _json(req, result);
        } on GenUiActionRejected catch (e) {
          _error(req, 400, 'invalid_request', e.message);
        }
      } else if (path == '/v1/surfaces' && req.method == 'GET') {
        final provider = surfacesProvider;
        if (provider == null) {
          _error(req, 501, 'not_implemented', 'a2ui surfaces not configured');
          return;
        }
        final sessionParam = req.uri.queryParameters['session_key'];
        _json(req, {'surfaces': await provider(sessionParam)});
      } else if (path == '/v1/surfaces' && req.method == 'POST') {
        final creator = surfaceCreator;
        if (creator == null) {
          _error(req, 501, 'not_implemented', 'a2ui surfaces not configured');
          return;
        }
        Map<String, dynamic> body;
        try {
          final decoded = jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join());
          if (decoded is! Map<String, dynamic>) {
            throw const FormatException('body harus JSON object');
          }
          body = decoded;
        } on FormatException catch (e) {
          _error(req, 400, 'invalid_request', '$e');
          return;
        } catch (e) {
          _error(req, 400, 'invalid_request', 'body JSON tidak valid: $e');
          return;
        }
        final Map<String, dynamic> doc;
        try {
          doc = await creator(body);
        } on FormatException catch (e) {
          _error(req, 400, 'invalid_request', e.message);
          return;
        }
        req.response.statusCode = doc['exists'] == true ? 200 : 201;
        _json(req, doc);
      } else if (path == '/v1/surfaces/catalogs' && req.method == 'GET') {
        _json(req, {
          'version': a2uiVersion,
          'catalogs': [
            for (final id in a2uiAllowedCatalogIds)
              {
                'catalogId': id,
                'components': a2uiAllowedComponents.toList()..sort(),
              },
          ],
        });
      } else if (path.startsWith('/v1/surfaces/') &&
          req.method == 'GET' &&
          !path.contains('/catalogs')) {
        final id = Uri.decodeComponent(path.substring('/v1/surfaces/'.length));
        final getter = surfaceGetter;
        if (getter == null) {
          _error(req, 501, 'not_implemented', 'a2ui surfaces not configured');
          return;
        }
        if (!_safeActionId.hasMatch(id)) {
          _error(req, 400, 'invalid_request', 'invalid surface id');
          return;
        }
        final doc = await getter(id);
        if (doc == null) {
          _error(req, 404, 'not_found', 'surface "$id" tidak ditemukan');
          return;
        }
        _json(req, doc);
      } else if (path.startsWith('/v1/surfaces/') && req.method == 'DELETE') {
        final id = Uri.decodeComponent(path.substring('/v1/surfaces/'.length));
        final deleter = surfaceDeleter;
        if (deleter == null) {
          _error(req, 501, 'not_implemented', 'a2ui surfaces not configured');
          return;
        }
        if (!_safeActionId.hasMatch(id)) {
          _error(req, 400, 'invalid_request', 'invalid surface id');
          return;
        }
        final ok = await deleter(id);
        if (!ok) {
          _error(req, 404, 'not_found', 'surface "$id" tidak ditemukan');
          return;
        }
        _json(req, {'ok': true, 'id': id});
      } else if (path == '/v1/memories' && req.method == 'GET') {
        final mems =
            await (listMemories?.call() ??
                Future.value(<Map<String, dynamic>>[]));
        _json(req, {'memories': mems});
      } else if (path.startsWith('/v1/memories/') &&
          path.endsWith('/review') &&
          req.method == 'POST') {
        if (reviewMemory == null) {
          _error(req, 501, 'not_implemented', 'memory review not configured');
          return;
        }
        final id = path.substring(
          '/v1/memories/'.length,
          path.length - '/review'.length,
        );
        if (id.isEmpty || id.contains('/')) {
          _error(req, 400, 'invalid_request', 'invalid memory id');
          return;
        }
        Object? decoded;
        try {
          decoded = jsonDecode(
            await utf8.decoder.bind(boundedRequestBody(req)).join(),
          );
        } on FormatException catch (e) {
          _error(req, 400, 'invalid_request', '$e');
          return;
        }
        if (decoded is! Map || decoded['approve'] is! bool) {
          _error(req, 400, 'invalid_request', 'body wajib {approve: boolean}');
          return;
        }
        final approve = decoded['approve'] as bool;
        final bool ok;
        try {
          ok = await reviewMemory!(id, approve: approve);
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '$e');
          return;
        } on StateError catch (e) {
          _error(req, 409, 'conflict', '$e');
          return;
        }
        if (!ok) {
          _error(req, 404, 'not_found', 'memory not found');
          return;
        }
        _json(req, {'ok': true, 'id': id, 'approved': approve});
      } else if (path.startsWith('/v1/memories/') && req.method == 'PATCH') {
        final editor = editMemory;
        if (editor == null) {
          _error(req, 501, 'not_implemented', 'memory edit not configured');
          return;
        }
        final id = path.substring('/v1/memories/'.length);
        if (id.isEmpty || id.contains('/')) {
          _error(req, 400, 'invalid_request', 'invalid memory id');
          return;
        }
        Object? decoded;
        try {
          decoded = jsonDecode(
            await utf8.decoder.bind(boundedRequestBody(req)).join(),
          );
        } on FormatException catch (e) {
          _error(req, 400, 'invalid_request', '$e');
          return;
        }
        if (decoded is! Map || decoded['text'] is! String) {
          _error(req, 400, 'invalid_request', 'body wajib {text: string}');
          return;
        }
        final rawOwner = decoded['owner_key'];
        if (rawOwner != null && rawOwner is! String) {
          _error(req, 400, 'invalid_request', 'owner_key harus string');
          return;
        }
        final bool ok;
        try {
          ok = await editor(
            id,
            text: decoded['text'] as String,
            ownerKey: rawOwner as String?,
          );
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '$e');
          return;
        } on StateError catch (e) {
          _error(req, 409, 'conflict', '$e');
          return;
        }
        if (!ok) {
          _error(req, 404, 'not_found', 'memory not found');
          return;
        }
        _json(req, {'ok': true, 'id': id});
      } else if (path.startsWith('/v1/memories/') && req.method == 'DELETE') {
        final id = path.substring('/v1/memories/'.length);
        final ok = await (deleteMemory?.call(id) ?? Future.value(false));
        _json(req, {'deleted': ok});
        // Skill management endpoints (P1-03)
      } else if (path == '/v1/skills' && req.method == 'GET') {
        final api = skillApi;
        if (api == null) {
          _json(req, {'error': 'skill API not configured'});
        } else {
          final result = await api.listSkills(req);
          _json(req, result);
        }
      } else if (path.startsWith('/v1/skills/') && req.method == 'GET') {
        final api = skillApi;
        if (api == null) {
          _json(req, {'error': 'skill API not configured'});
        } else {
          final slug = path.substring('/v1/skills/'.length).split('/').first;
          if (path == '/v1/skills/$slug') {
            final result = await api.getSkill(req, slug);
            _json(req, result);
          } else if (path == '/v1/skills/$slug/history') {
            final result = await api.getSkillHistory(req, slug);
            _json(req, result);
          } else if (path == '/v1/skills/$slug/metrics') {
            final result = await api.getSkillMetrics(req, slug);
            _json(req, result);
          } else {
            req.response.statusCode = 404;
            _json(req, {'error': 'not found'});
          }
        }
      } else if (path.startsWith('/v1/skills/') && req.method == 'POST') {
        final api = skillApi;
        if (api == null) {
          _json(req, {'error': 'skill API not configured'});
        } else {
          final slug = path.substring('/v1/skills/'.length).split('/').first;
          final rest = path.substring('/v1/skills/$slug'.length);
          if (rest == '/feedback') {
            final result = await api.recordFeedback(req, slug);
            _json(req, result);
          } else if (rest == '/evaluate') {
            final result = await api.evaluateSkill(req, slug);
            _json(req, result);
          } else if (rest == '/approve') {
            final result = await api.approveSkill(req, slug);
            _json(req, result);
          } else if (rest == '/rollback') {
            final result = await api.rollbackSkill(req, slug);
            _json(req, result);
          } else if (rest == '/tools') {
            final result = await api.updateSkillTools(req, slug);
            _json(req, result);
          } else {
            req.response.statusCode = 404;
            _json(req, {'error': 'not found'});
          }
        }
      } else if (path.startsWith('/v1/sessions/') &&
          req.method == 'POST' &&
          path.endsWith('/feedback')) {
        final api = skillApi;
        if (api == null) {
          _json(req, {'error': 'skill API not configured'});
        } else {
          final sessionId = path
              .substring(
                '/v1/sessions/'.length,
                path.length - '/feedback'.length,
              )
              .trim();
          if (sessionId.isEmpty || sessionId.contains('/')) {
            req.response.statusCode = 400;
            _json(req, {'error': 'invalid session id'});
          } else {
            final result = await api.recordSessionFeedback(req, sessionId);
            _json(req, result);
          }
        }
        // Bot manager endpoints (GUI-P1-04)
      } else if (path == '/v1/bots' && req.method == 'GET') {
        final bots =
            await (listBots?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'bot manager not configured',
                )));
        _json(req, {'bots': bots});
      } else if (path == '/v1/bots' && req.method == 'POST') {
        if (createBot == null) {
          _error(req, 501, 'not_implemented', 'bot manager not configured');
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        _validateBotPayload(body, forCreate: true);
        final profile = await createBot!(body);
        req.response.statusCode = 201;
        _json(req, profile);
      } else if (path == '/v1/bots/bindings' && req.method == 'GET') {
        final bindings =
            await (listBotBindings?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'bot manager not configured',
                )));
        _json(req, {'bindings': bindings});
      } else if (path.startsWith('/v1/bots/') &&
          req.method == 'GET' &&
          !path.endsWith('/bind') &&
          !path.endsWith('/unbind')) {
        final id = path.substring('/v1/bots/'.length);
        if (id.isEmpty || id.contains('/')) {
          _error(req, 400, 'invalid_request', 'invalid bot id');
          return;
        }
        final profile =
            await (getBot?.call(id) ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'bot manager not configured',
                )));
        if (profile == null) {
          _error(req, 404, 'not_found', 'bot not found');
        } else {
          _json(req, profile);
        }
      } else if (path.startsWith('/v1/bots/') && req.method == 'PATCH') {
        if (updateBot == null) {
          _error(req, 501, 'not_implemented', 'bot manager not configured');
          return;
        }
        final id = path.substring('/v1/bots/'.length);
        if (id.isEmpty || id.contains('/')) {
          _error(req, 400, 'invalid_request', 'invalid bot id');
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        _validateBotPayload(body, forCreate: false);
        final updated = await updateBot!(id, body);
        if (updated == null) {
          _error(req, 404, 'not_found', 'bot not found');
        } else {
          _json(req, updated);
        }
      } else if (path.startsWith('/v1/bots/') && req.method == 'DELETE') {
        if (deleteBot == null) {
          _error(req, 501, 'not_implemented', 'bot manager not configured');
          return;
        }
        final id = path.substring('/v1/bots/'.length);
        if (id.isEmpty || id.contains('/')) {
          _error(req, 400, 'invalid_request', 'invalid bot id');
          return;
        }
        final ok = await deleteBot!(id);
        if (!ok) {
          _error(req, 404, 'not_found', 'bot not found');
        } else {
          _json(req, {'deleted': true});
        }
      } else if (path.startsWith('/v1/bots/') &&
          req.method == 'POST' &&
          (path.endsWith('/bind') || path.endsWith('/unbind'))) {
        final bind = path.endsWith('/bind');
        final id = path.substring(
          '/v1/bots/'.length,
          path.length - (bind ? '/bind'.length : '/unbind'.length),
        );
        if (id.isEmpty || id.contains('/')) {
          _error(req, 400, 'invalid_request', 'invalid bot id');
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        final sessionId = body['session_id'];
        if (sessionId is! String || sessionId.trim().isEmpty) {
          _error(req, 400, 'invalid_request', 'session_id wajib diisi');
          return;
        }
        final ok = bind
            ? await (bindBot?.call(id, sessionId.trim()) ??
                  (throw ApiRequestException(
                    501,
                    'not_implemented',
                    'bot manager not configured',
                  )))
            : await (unbindBot?.call(id, sessionId.trim()) ??
                  (throw ApiRequestException(
                    501,
                    'not_implemented',
                    'bot manager not configured',
                  )));
        if (!ok) {
          _error(req, 404, 'not_found', 'bot or binding not found');
        } else {
          _json(req, {'ok': true, 'bound': bind});
        }
        // F15 — snapshot status run swarm (Mission Control lintas proses).
      } else if (path == '/v1/swarm/snapshot' && req.method == 'GET') {
        if (swarmSnapshotProvider == null) {
          _error(req, 501, 'not_implemented', 'swarm snapshot not configured');
          return;
        }
        final snapshot = await swarmSnapshotProvider!();
        if (snapshot == null) {
          _error(req, 404, 'not_found', 'no swarm snapshot yet');
        } else {
          _json(req, snapshot);
        }
        // Fase C — bot team endpoints
      } else if (path == '/v1/teams' && req.method == 'GET') {
        final teams =
            await (teamsProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'bot team manager not configured',
                )));
        _json(req, {'teams': teams});
      } else if (path == '/v1/teams' && req.method == 'POST') {
        if (createTeam == null) {
          _error(
            req,
            501,
            'not_implemented',
            'bot team manager not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        _validateTeamPayload(body, forCreate: true);
        final doc = await createTeam!(body);
        req.response.statusCode = 201;
        _json(req, doc);
      } else if (path == '/v1/teams/runs' && req.method == 'GET') {
        final runs =
            await (teamRunsProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'bot team manager not configured',
                )));
        _json(req, {'runs': runs});
      } else if (path == '/v1/teams/runs/live' && req.method == 'GET') {
        final runs =
            await (teamLiveProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'mission control not configured',
                )));
        _json(req, {'runs': runs});
      } else if (path == '/v1/teams/runs/cancel' && req.method == 'POST') {
        if (cancelTeamRun == null) {
          _error(req, 501, 'not_implemented', 'mission control not configured');
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        final runId = (body['run_id'] as String?)?.trim() ?? '';
        if (runId.isEmpty) {
          _error(req, 400, 'invalid_request', 'run_id wajib diisi');
          return;
        }
        final ok = await cancelTeamRun!(runId);
        if (!ok) {
          _error(
            req,
            404,
            'not_found',
            'run tidak ditemukan atau sudah selesai',
          );
          return;
        }
        _json(req, {'ok': true, 'run_id': runId, 'cancel_requested': true});
      } else if (path == '/v1/teams/run' && req.method == 'POST') {
        if (teamRunStarter == null) {
          _error(
            req,
            501,
            'not_implemented',
            'bot team manager not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        final goal = (body['goal'] as String?)?.trim() ?? '';
        if (goal.isEmpty) {
          _error(req, 400, 'invalid_request', 'goal wajib diisi');
          return;
        }
        final concurrencyRaw = body['max_concurrency'];
        if (concurrencyRaw != null &&
            (concurrencyRaw is! int ||
                concurrencyRaw < 1 ||
                concurrencyRaw > 8)) {
          _error(req, 400, 'invalid_request', 'max_concurrency harus 1..8');
          return;
        }
        _json(req, await teamRunStarter!(body));
      } else if (path.startsWith('/v1/teams/') && req.method == 'GET') {
        final id = path.substring('/v1/teams/'.length);
        if (id.isEmpty || id.contains('/')) {
          _error(req, 400, 'invalid_request', 'invalid team id');
          return;
        }
        final doc =
            await (getTeam?.call(id) ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'bot team manager not configured',
                )));
        if (doc == null) {
          _error(req, 404, 'not_found', 'team not found');
        } else {
          _json(req, doc);
        }
      } else if (path.startsWith('/v1/teams/') &&
          (req.method == 'PUT' || req.method == 'PATCH')) {
        if (updateTeam == null) {
          _error(
            req,
            501,
            'not_implemented',
            'bot team manager not configured',
          );
          return;
        }
        final id = path.substring('/v1/teams/'.length);
        if (id.isEmpty || id.contains('/')) {
          _error(req, 400, 'invalid_request', 'invalid team id');
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        _validateTeamPayload(body, forCreate: false);
        final updated = await updateTeam!(id, body);
        if (updated == null) {
          _error(req, 404, 'not_found', 'team not found');
        } else {
          _json(req, updated);
        }
      } else if (path.startsWith('/v1/teams/') && req.method == 'DELETE') {
        if (deleteTeam == null) {
          _error(
            req,
            501,
            'not_implemented',
            'bot team manager not configured',
          );
          return;
        }
        final id = path.substring('/v1/teams/'.length);
        if (id.isEmpty || id.contains('/')) {
          _error(req, 400, 'invalid_request', 'invalid team id');
          return;
        }
        final ok = await deleteTeam!(id);
        if (!ok) {
          _error(req, 404, 'not_found', 'team not found');
        } else {
          _json(req, {'ok': true, 'id': id, 'deleted': true});
        }
        // Provider & model manager endpoints (GUI-P1-05)
      } else if (path == '/v1/providers' && req.method == 'GET') {
        final snapshot =
            await (providersProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'provider manager not configured',
                )));
        _json(req, snapshot);
      } else if (path == '/v1/providers/models' && req.method == 'GET') {
        // Katalog model SEMUA provider (GUI): user tidak mengisi manual.
        // Harus dipasang SEBELUM route suffix `/models` per-provider.
        if (allProviderModelsProvider == null) {
          _error(
            req,
            501,
            'not_implemented',
            'provider manager not configured',
          );
          return;
        }
        _json(req, await allProviderModelsProvider!());
      } else if (req.method == 'POST' &&
          path.startsWith('/v1/providers/') &&
          path.endsWith('/models/pull')) {
        // Download model di provider Ollama lokal (guard di handler runtime).
        final providerId = path.substring(
          '/v1/providers/'.length,
          path.length - '/models/pull'.length,
        );
        if (providerId.isEmpty || providerId.contains('/')) {
          _error(req, 404, 'not_found', 'endpoint tidak ditemukan');
          return;
        }
        if (providerModelPullHandler == null) {
          _error(
            req,
            501,
            'not_implemented',
            'provider manager not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>? ??
            const {};
        final model = body['model'];
        if (model is! String || model.trim().isEmpty) {
          _error(req, 400, 'invalid_request', 'model wajib diisi');
          return;
        }
        try {
          _json(req, await providerModelPullHandler!(providerId, model));
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '${e.message ?? e}');
        } on StateError catch (e) {
          _error(req, 409, 'conflict', '$e');
        }
      } else if (req.method == 'GET' &&
          path.startsWith('/v1/providers/') &&
          path.endsWith('/models')) {
        final providerId = path.substring(
          '/v1/providers/'.length,
          path.length - '/models'.length,
        );
        if (providerId.isEmpty || providerId.contains('/')) {
          _error(req, 404, 'not_found', 'endpoint tidak ditemukan');
          return;
        }
        if (providerModels == null) {
          _error(
            req,
            501,
            'not_implemented',
            'provider manager not configured',
          );
          return;
        }
        try {
          _json(req, await providerModels!(providerId));
        } on StateError catch (e) {
          _error(req, 404, 'not_found', e.message);
        }
      } else if (path == '/v1/providers/session' && req.method == 'POST') {
        if (sessionProviderSetter == null) {
          _error(
            req,
            501,
            'not_implemented',
            'provider manager not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        final sessionId = body['session_id'];
        final provider = body['provider'];
        final model = body['model'];
        if (model != null && model is! String) {
          _error(req, 400, 'invalid_request', 'model harus berupa string');
          return;
        }
        if (sessionId is! String || sessionId.trim().isEmpty) {
          _error(req, 400, 'invalid_request', 'session_id wajib diisi');
          return;
        }
        if (provider is! String || provider.trim().isEmpty) {
          _error(
            req,
            400,
            'invalid_request',
            'provider wajib diisi (id atau "default")',
          );
          return;
        }
        final modelArg = (model as String?)?.trim();
        final ok = await sessionProviderSetter!(
          sessionId.trim(),
          provider.trim(),
          (modelArg == null || modelArg.isEmpty) ? null : modelArg,
        );
        if (!ok) {
          _error(req, 404, 'not_found', 'provider not found');
        } else {
          _json(req, {
            'ok': true,
            'session_id': sessionId.trim(),
            'provider': provider.trim(),
            if (model is String && model.trim().isNotEmpty)
              'model': model.trim(),
          });
        }
        // Voice (fase 55 — docs/23 §5b.6): katalog provider TTS + sintesis.
        // Callback null (voice off) → 501 not_implemented (fail-closed).
      } else if (path == '/v1/voice/tts/providers' && req.method == 'GET') {
        if (voiceTtsProvidersProvider == null) {
          _error(req, 501, 'not_implemented', 'voice tidak dikonfigurasi');
          return;
        }
        _json(req, {'providers': await voiceTtsProvidersProvider!()});
      } else if (path == '/v1/voice/tts' && req.method == 'POST') {
        if (voiceTtsProvider == null) {
          _error(req, 501, 'not_implemented', 'voice tidak dikonfigurasi');
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        final text = body['text'];
        final voice = body['voice'];
        final model = body['model'];
        if (text is! String || text.trim().isEmpty) {
          _error(req, 400, 'invalid_request', 'text wajib diisi');
          return;
        }
        if (text.length > 4096) {
          _error(req, 400, 'invalid_request', 'text maks 4096 karakter');
          return;
        }
        if (voice != null && voice is! String) {
          _error(req, 400, 'invalid_request', 'voice harus berupa string');
          return;
        }
        if (model != null && model is! String) {
          _error(req, 400, 'invalid_request', 'model harus berupa string');
          return;
        }
        try {
          final audio = await voiceTtsProvider!(
            text,
            voice is String && voice.trim().isNotEmpty ? voice.trim() : null,
            model is String && model.trim().isNotEmpty ? model.trim() : null,
          );
          _json(req, {
            'ok': true,
            'audio_base64': base64Encode(audio),
            'bytes': audio.length,
            'format': 'mp3',
          });
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '${e.message ?? e}');
        } catch (e) {
          _error(req, 502, 'upstream_error', 'TTS gagal: $e');
        }
        // Provider config wizard endpoints (GUI-P0): CRUD `providers.chat`
        // + probe koneksi + katalog preset. Callback null → 501.
      } else if (path == '/v1/providers/config' && req.method == 'GET') {
        final snapshot =
            await (providerConfigProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'provider config manager not configured',
                )));
        _json(req, snapshot);
      } else if (path == '/v1/providers/config' && req.method == 'POST') {
        if (providerConfigWriter == null) {
          _error(
            req,
            501,
            'not_implemented',
            'provider config manager not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        final id = body['id'];
        if (id is! String || id.trim().isEmpty) {
          _error(req, 400, 'invalid_request', 'id wajib diisi');
          return;
        }
        try {
          _json(
            req,
            await providerConfigWriter!(Map<String, dynamic>.from(body)),
          );
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '${e.message ?? e}');
        } on StateError catch (e) {
          _error(req, 409, 'conflict', '$e');
        }
      } else if (path == '/v1/providers/config/default' &&
          req.method == 'POST') {
        // Jadikan provider sebagai default_chat (GUI-P3). Callback null → 501.
        if (providerDefaultWriter == null) {
          _error(
            req,
            501,
            'not_implemented',
            'provider config manager not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        final id = body['id'];
        if (id is! String || id.trim().isEmpty) {
          _error(req, 400, 'invalid_request', 'id wajib diisi');
          return;
        }
        try {
          _json(req, await providerDefaultWriter!(id));
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '${e.message ?? e}');
        } on StateError catch (e) {
          _error(req, 409, 'conflict', '$e');
        }
      } else if (path == '/v1/providers/config/revisions' &&
          req.method == 'GET') {
        // Riwayat revisi config untuk UI rollback (GUI-P3). Callback null → 501.
        if (providerRevisionsProvider == null) {
          _error(
            req,
            501,
            'not_implemented',
            'provider config manager not configured',
          );
          return;
        }
        _json(req, {'revisions': await providerRevisionsProvider!()});
      } else if (path == '/v1/providers/config/rollback' &&
          req.method == 'POST') {
        // Rollback config ke revisi tertentu; commit baru actor 'rollback'.
        if (providerRollbackHandler == null) {
          _error(
            req,
            501,
            'not_implemented',
            'provider config manager not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        final rev = body['revision'];
        if (rev is! num || rev <= 0) {
          _error(req, 400, 'invalid_request', 'revision harus bilangan positif');
          return;
        }
        try {
          _json(req, await providerRollbackHandler!(rev.toInt()));
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '${e.message ?? e}');
        } on StateError catch (e) {
          _error(req, 409, 'conflict', '$e');
        }
      } else if (req.method == 'DELETE' &&
          path.startsWith('/v1/providers/config/')) {
        final id = path.substring('/v1/providers/config/'.length);
        if (id.isEmpty || id.contains('/')) {
          _error(req, 400, 'invalid_request', 'invalid provider id');
          return;
        }
        if (providerConfigDeleter == null) {
          _error(
            req,
            501,
            'not_implemented',
            'provider config manager not configured',
          );
          return;
        }
        try {
          _json(req, await providerConfigDeleter!(id));
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '${e.message ?? e}');
        } on StateError catch (e) {
          _error(req, 404, 'not_found', '$e');
        }
      } else if (path == '/v1/providers/test' && req.method == 'POST') {
        if (providerTestHandler == null) {
          _error(
            req,
            501,
            'not_implemented',
            'provider config manager not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        try {
          _json(
            req,
            await providerTestHandler!(Map<String, dynamic>.from(body)),
          );
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '${e.message ?? e}');
        }
      } else if (path == '/v1/providers/presets' && req.method == 'GET') {
        final snapshot =
            await (providerPresetsProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'provider config manager not configured',
                )));
        _json(req, snapshot);
      } else if (path == '/v1/providers/config/reload' &&
          req.method == 'POST') {
        // Hot-reload provider config (GUI-P3): apply tanpa restart. Kegagalan
        // (config tidak valid / tidak ada provider) → 400, state lama utuh.
        if (providerReloadHandler == null) {
          _error(
            req,
            501,
            'not_implemented',
            'provider config manager not configured',
          );
          return;
        }
        try {
          _json(req, await providerReloadHandler!());
        } on StateError catch (e) {
          _error(req, 400, 'invalid_request', '$e');
        }
        // MCP config wizard endpoints (GUI-P1): CRUD `mcp.servers` +
        // toggle enabled per server + toggle tool registry. Callback null → 501.
      } else if (path == '/v1/mcp/config' && req.method == 'GET') {
        final snapshot =
            await (mcpConfigProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'mcp config manager not configured',
                )));
        _json(req, snapshot);
      } else if (path == '/v1/mcp/health' && req.method == 'GET') {
        final result =
            await (mcpHealthProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'mcp health not configured',
                )));
        _json(req, result);
      } else if (path == '/v1/mcp/registry/search' && req.method == 'GET') {
        if (mcpRegistrySearchHandler == null) {
          _error(
            req,
            501,
            'not_implemented',
            'mcp registry marketplace not configured',
          );
          return;
        }
        final q = req.uri.queryParameters['q']?.trim() ?? '';
        final name = req.uri.queryParameters['name']?.trim();
        if (q.isEmpty && (name == null || name.isEmpty)) {
          _error(req, 400, 'invalid_request', 'q atau name wajib diisi');
          return;
        }
        final limit =
            int.tryParse(req.uri.queryParameters['limit'] ?? '') ?? 10;
        _json(
          req,
          await mcpRegistrySearchHandler!(
            q,
            limit.clamp(1, 25),
            (name == null || name.isEmpty) ? null : name,
          ),
        );
      } else if (path == '/v1/mcp/registry/preview' && req.method == 'POST') {
        if (mcpRegistryPreviewHandler == null) {
          _error(
            req,
            501,
            'not_implemented',
            'mcp registry marketplace not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        final name = body['name'];
        final allow = body['allow'];
        if (name is! String || name.trim().isEmpty) {
          _error(req, 400, 'invalid_request', 'name wajib diisi');
          return;
        }
        if (allow is! List || allow.isEmpty) {
          _error(
            req,
            400,
            'invalid_request',
            'allow wajib non-empty (allowlist nama tool)',
          );
          return;
        }
        _json(
          req,
          await mcpRegistryPreviewHandler!(
            name.trim(),
            [for (final a in allow) a.toString()],
            (body['risk'] as String?)?.trim().isEmpty ?? true
                ? 'medium'
                : (body['risk'] as String).trim(),
            body['enabled'] != false,
          ),
        );
      } else if (path == '/v1/mcp/config' && req.method == 'POST') {
        if (mcpConfigWriter == null) {
          _error(
            req,
            501,
            'not_implemented',
            'mcp config manager not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        final id = body['id'];
        if (id is! String || id.trim().isEmpty) {
          _error(req, 400, 'invalid_request', 'id wajib diisi');
          return;
        }
        try {
          _json(req, await mcpConfigWriter!(Map<String, dynamic>.from(body)));
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '${e.message ?? e}');
        } on StateError catch (e) {
          _error(req, 409, 'conflict', '$e');
        }
        // Agent algorithm config (fase 56): snapshot whitelist bebas-secret
        // + patch tervalidasi. Callback null → 501. RBAC: viewer boleh GET;
        // PATCH /v1/config/* hanya admin (prefix destruktif di _roleAllowed).
      } else if (path == '/v1/config/agent' && req.method == 'GET') {
        final snapshot =
            await (agentConfigProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'agent config api not configured',
                )));
        _json(req, snapshot);
      } else if (path == '/v1/config/agent' && req.method == 'PATCH') {
        if (agentConfigWriter == null) {
          _error(
            req,
            501,
            'not_implemented',
            'agent config api not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        final updates = body['updates'];
        if (updates is! Map || updates.isEmpty) {
          _error(
            req,
            400,
            'invalid_request',
            "body wajib memuat map non-kosong 'updates' berupa path → nilai",
          );
          return;
        }
        try {
          _json(
            req,
            await agentConfigWriter!({
              'updates': Map<String, dynamic>.from(updates),
            }),
          );
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '${e.message ?? e}');
        } on StateError catch (e) {
          _error(req, 409, 'conflict', '$e');
        }
      } else if (req.method == 'DELETE' && path.startsWith('/v1/mcp/config/')) {
        final id = path.substring('/v1/mcp/config/'.length);
        if (id.isEmpty || id.contains('/')) {
          _error(req, 400, 'invalid_request', 'invalid mcp server id');
          return;
        }
        if (mcpConfigDeleter == null) {
          _error(
            req,
            501,
            'not_implemented',
            'mcp config manager not configured',
          );
          return;
        }
        try {
          _json(req, await mcpConfigDeleter!(id));
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '${e.message ?? e}');
        } on StateError catch (e) {
          _error(req, 404, 'not_found', '$e');
        }
      } else if (_mcpItemRe.hasMatch(path) &&
          path.endsWith('/enabled') &&
          req.method == 'PATCH') {
        final id = _mcpItemRe.firstMatch(path)!.group(1)!;
        if (mcpEnabledSetter == null) {
          _error(
            req,
            501,
            'not_implemented',
            'mcp config manager not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        final enabled = body['enabled'];
        if (enabled is! bool) {
          _error(req, 400, 'invalid_request', 'enabled wajib boolean');
          return;
        }
        try {
          _json(req, await mcpEnabledSetter!(id, enabled));
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '${e.message ?? e}');
        } on StateError catch (e) {
          _error(req, 404, 'not_found', '$e');
        }
      } else if (path == '/v1/tools/enabled' && req.method == 'POST') {
        if (toolEnabledSetter == null) {
          _error(req, 501, 'not_implemented', 'tool toggle not configured');
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        final tool = body['tool'];
        final enabled = body['enabled'];
        if (tool is! String || tool.trim().isEmpty) {
          _error(req, 400, 'invalid_request', 'tool wajib diisi');
          return;
        }
        if (enabled is! bool) {
          _error(req, 400, 'invalid_request', 'enabled wajib boolean');
          return;
        }
        try {
          _json(req, await toolEnabledSetter!(tool.trim(), enabled));
        } on StateError catch (e) {
          _error(req, 404, 'not_found', '$e');
        }
        // Plugin & tools manager endpoints (GUI-P1-06)
      } else if (path == '/v1/plugins' && req.method == 'GET') {
        final snapshot =
            await (pluginProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'plugin manager not configured',
                )));
        _json(req, snapshot);
      } else if (path == '/v1/plugins/consent' && req.method == 'POST') {
        if (pluginConsentSetter == null) {
          _error(req, 501, 'not_implemented', 'plugin manager not configured');
          return;
        }
        final body = _validatePluginConsentPayload(
          jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()),
        );
        final result = await pluginConsentSetter!(
          body['plugin'] as String,
          body['action'] as String,
        );
        if (result['ok'] != true) {
          _error(
            req,
            404,
            'not_found',
            '${result['message'] ?? 'plugin not found'}',
          );
        } else {
          _json(req, {'ok': true, 'message': '${result['message'] ?? ''}'});
        }
      } else if (path == '/v1/hooks' && req.method == 'GET') {
        final snapshot =
            await (hooksSnapshotProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'hooks manager not configured',
                )));
        _json(req, snapshot);
      } else if (path == '/v1/hooks' && req.method == 'POST') {
        if (hookAddProvider == null) {
          _error(req, 501, 'not_implemented', 'hooks manager not configured');
          return;
        }
        final rule = _validateHookRulePayload(
          jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()),
        );
        final result = await hookAddProvider!(rule);
        _json(req, {'ok': true, ...result});
      } else if (path == '/v1/hooks/test' && req.method == 'POST') {
        if (hookTestProvider == null) {
          _error(req, 501, 'not_implemented', 'hooks manager not configured');
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        final rawIndex = body['index'];
        if (rawIndex is! int) {
          _error(req, 400, 'invalid_request', 'index wajib integer');
          return;
        }
        final result = await hookTestProvider!(rawIndex);
        _json(req, {'ok': true, ...result});
      } else if (_hookIndexRe.hasMatch(path) && req.method == 'PATCH') {
        if (hookUpdateProvider == null) {
          _error(req, 501, 'not_implemented', 'hooks manager not configured');
          return;
        }
        final index = _parseHookIndex(path);
        final rule = _validateHookRulePayload(
          jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()),
        );
        final result = await hookUpdateProvider!(index, rule);
        _json(req, {'ok': true, ...result});
      } else if (_hookIndexRe.hasMatch(path) && req.method == 'DELETE') {
        if (hookDeleteProvider == null) {
          _error(req, 501, 'not_implemented', 'hooks manager not configured');
          return;
        }
        final index = _parseHookIndex(path);
        final result = await hookDeleteProvider!(index);
        _json(req, {'ok': true, ...result});
      } else if (path == '/v1/tool-hooks' && req.method == 'GET') {
        final snapshot =
            await (toolHooksSnapshotProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'tool hooks manager not configured',
                )));
        _json(req, snapshot);
      } else if (path == '/v1/tool-hooks' && req.method == 'POST') {
        if (toolHookAddProvider == null) {
          _error(
            req,
            501,
            'not_implemented',
            'tool hooks manager not configured',
          );
          return;
        }
        final rule = _validateToolHookPayload(
          jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()),
        );
        final result = await toolHookAddProvider!(rule);
        _json(req, {'ok': true, ...result});
      } else if (_toolHookIndexRe.hasMatch(path) && req.method == 'PATCH') {
        if (toolHookUpdateProvider == null) {
          _error(
            req,
            501,
            'not_implemented',
            'tool hooks manager not configured',
          );
          return;
        }
        final index = _parseToolHookIndex(path);
        final rule = _validateToolHookPayload(
          jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()),
        );
        final result = await toolHookUpdateProvider!(index, rule);
        _json(req, {'ok': true, ...result});
      } else if (_toolHookIndexRe.hasMatch(path) && req.method == 'DELETE') {
        if (toolHookDeleteProvider == null) {
          _error(
            req,
            501,
            'not_implemented',
            'tool hooks manager not configured',
          );
          return;
        }
        final index = _parseToolHookIndex(path);
        final result = await toolHookDeleteProvider!(index);
        _json(req, {'ok': true, ...result});
      } else if (path == '/v1/integrations' && req.method == 'GET') {
        final snapshot =
            await (integrationsProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'integrations status not configured',
                )));
        _json(req, snapshot);
      } else if (path == '/v1/feeds' && req.method == 'GET') {
        final snapshot =
            await (feedsProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'feeds watchlist not configured',
                )));
        _json(req, snapshot);
      } else if (path == '/v1/feeds' && req.method == 'POST') {
        if (feedAddHandler == null) {
          _error(req, 501, 'not_implemented', 'feeds watchlist not configured');
          return;
        }
        final url = _validateFeedUrlPayload(
          jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()),
        );
        final result = await feedAddHandler!(url);
        _json(req, {'ok': true, ...result});
      } else if (_feedCheckRe.hasMatch(path) && req.method == 'POST') {
        if (feedCheckHandler == null) {
          _error(req, 501, 'not_implemented', 'feeds watchlist not configured');
          return;
        }
        final id = _parseFeedId(path);
        final result = await feedCheckHandler!(id);
        _json(req, {'ok': true, ...result});
      } else if (_feedItemRe.hasMatch(path) && req.method == 'DELETE') {
        if (feedDeleteHandler == null) {
          _error(req, 501, 'not_implemented', 'feeds watchlist not configured');
          return;
        }
        final id = _parseFeedId(path);
        final removed = await feedDeleteHandler!(id);
        if (!removed) {
          _error(req, 404, 'not_found', 'feed tidak ditemukan');
        } else {
          _json(req, {'ok': true});
        }
      } else if (path == '/v1/digest' && req.method == 'GET') {
        final snapshot =
            await (digestProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'digest not configured',
                )));
        _json(req, snapshot);
      } else if (path == '/v1/channels' && req.method == 'GET') {
        final snapshot =
            await (channelsProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'channels status not configured',
                )));
        _json(req, snapshot);
      } else if (_channelEnvRe.hasMatch(path) && req.method == 'POST') {
        // Form kredensial channel (GUI-P2): simpan nilai env var channel ke
        // gateway.env (0600) di agentd. Nilai tidak pernah di-echo balik.
        final channel = _channelEnvRe.firstMatch(path)!.group(1)!;
        if (channelEnvSetter == null) {
          _error(
            req,
            501,
            'not_implemented',
            'channel env setter not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        if (body.isEmpty) {
          _error(req, 400, 'invalid_request', 'body env wajib diisi');
          return;
        }
        final values = <String, String>{};
        for (final e in body.entries) {
          if (e.value is! String || (e.value as String).trim().isEmpty) {
            _error(
              req,
              400,
              'invalid_request',
              'nilai env "${e.key}" wajib string non-kosong',
            );
            return;
          }
          values[e.key.toString()] = e.value as String;
        }
        try {
          _json(req, await channelEnvSetter!(channel, values));
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '${e.message ?? e}');
        } on StateError catch (e) {
          _error(req, 404, 'not_found', '$e');
        }
      } else if (path == '/v1/backup/export' && req.method == 'POST') {
        // Backup/export settings (GUI-P2): snapshot config tanpa secret.
        if (backupExportHandler == null) {
          _error(req, 501, 'not_implemented', 'backup export not configured');
          return;
        }
        try {
          _json(req, await backupExportHandler!());
        } on StateError catch (e) {
          _error(req, 404, 'not_found', '$e');
        }
      } else if (path == '/v1/backup/list' && req.method == 'GET') {
        // Daftar backup config tersedia (GUI-P4 lanjutan) untuk alur restore.
        if (backupListProvider == null) {
          _error(req, 501, 'not_implemented', 'backup list not configured');
          return;
        }
        _json(req, await backupListProvider!());
      } else if (path == '/v1/backup/restore' && req.method == 'POST') {
        // Restore/import backup config (GUI-P4 lanjutan): validasi YAML
        // fail-closed sebelum commit atomik + revisi baru.
        if (backupRestoreHandler == null) {
          _error(req, 501, 'not_implemented', 'backup restore not configured');
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        final name = body['name'];
        if (name is! String || name.trim().isEmpty) {
          _error(
            req,
            400,
            'invalid_request',
            'field "name" wajib string non-kosong',
          );
          return;
        }
        final sectionsRaw = body['sections'];
        List<String>? sections;
        if (sectionsRaw is List) {
          sections = [for (final s in sectionsRaw) '$s'];
        }
        try {
          _json(req, await backupRestoreHandler!(name.trim(), sections));
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '${e.message ?? e}');
        } on StateError catch (e) {
          _error(req, 404, 'not_found', '$e');
        }
      } else if (path == '/v1/backup/export-data' && req.method == 'POST') {
        // Backup data pengguna (GUI-P4 lanjutan): sesi + memori + jobs.
        if (backupDataExportHandler == null) {
          _error(
            req,
            501,
            'not_implemented',
            'backup data export not configured',
          );
          return;
        }
        try {
          _json(req, await backupDataExportHandler!());
        } on StateError catch (e) {
          _error(req, 404, 'not_found', '$e');
        }
      } else if (path == '/v1/backup/restore-data' && req.method == 'POST') {
        // Restore data pengguna dari snapshot data-*.json (whitelist file).
        if (backupDataRestoreHandler == null) {
          _error(
            req,
            501,
            'not_implemented',
            'backup data restore not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        final name = body['name'];
        if (name is! String || name.trim().isEmpty) {
          _error(
            req,
            400,
            'invalid_request',
            'field "name" wajib string non-kosong',
          );
          return;
        }
        try {
          _json(req, await backupDataRestoreHandler!(name.trim()));
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '${e.message ?? e}');
        } on StateError catch (e) {
          _error(req, 404, 'not_found', '$e');
        }
      } else if (path.startsWith('/v1/backup/download/') &&
          req.method == 'GET') {
        // Unduh snapshot backup (GUI-P4 lanjutan): base64 untuk di-save
        // client-side (web anchor / file IO).
        if (backupContentProvider == null) {
          _error(req, 501, 'not_implemented', 'backup download not configured');
          return;
        }
        final name = Uri.decodeComponent(
          path.substring('/v1/backup/download/'.length),
        );
        if (name.isEmpty ||
            name.contains('/') ||
            name.contains('\\') ||
            name.contains('..')) {
          _error(req, 400, 'invalid_request', 'invalid backup name');
          return;
        }
        final content =
            await (backupContentProvider?.call(name) ??
                Future<Map<String, dynamic>?>.value(null));
        if (content == null) {
          _error(req, 404, 'not_found', 'backup not found');
        } else {
          _json(req, content);
        }
      } else if (path == '/v1/estop' && req.method == 'GET') {
        // ESTOP runtime (GUI-P4): status engage/release + payload terakhir.
        final snapshot =
            await (estopProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'estop not configured',
                )));
        _json(req, snapshot);
      } else if (path == '/v1/estop' && req.method == 'POST') {
        // ESTOP runtime (GUI-P4): engage (engaged=true, reason opsional)
        // atau release (engaged=false). In-flight tidak pernah dibunuh.
        if (estopSetter == null) {
          _error(req, 501, 'not_implemented', 'estop setter not configured');
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        final engaged = body['engaged'];
        if (engaged is! bool) {
          _error(req, 400, 'invalid_request', '"engaged" wajib boolean');
          return;
        }
        final reason = body['reason'] is String
            ? (body['reason'] as String).trim()
            : null;
        if (engaged && (reason == null || reason.isEmpty)) {
          _error(
            req,
            400,
            'invalid_request',
            '"reason" wajib diisi saat engage',
          );
          return;
        }
        try {
          _json(req, await estopSetter!(engaged, reason));
        } on StateError catch (e) {
          _error(req, 400, 'invalid_request', '$e');
        }
      } else if (path == '/v1/insights' && req.method == 'GET') {
        // Insight pemakaian (GUI-P4): days dari query (default 30, clamp
        // 1-365), paritas `/insights [days]` TUI.
        final snapshot =
            await (insightsProvider?.call(
                  ((int.tryParse(req.uri.queryParameters['days'] ?? '') ?? 30)
                          .clamp(1, 365))
                      .toInt(),
                ) ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'insights not configured',
                )));
        _json(req, snapshot);
      } else if (path == '/v1/listing/draft' && req.method == 'POST') {
        // docs/76 — buat paket draft listing marketplace (docs/73 jalur B).
        // Fail-closed: provider null → 501; ArgumentError/StateError dari
        // tool → 400 invalid_request; tidak pernah menyentuh jaringan.
        if (listingDraftProvider == null) {
          _error(
            req,
            501,
            'not_implemented',
            'listing draft not configured (aktifkan agent.listing_draft)',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        try {
          _json(
            req,
            await listingDraftProvider!(Map<String, dynamic>.from(body)),
          );
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '${e.message ?? e}');
        } on StateError catch (e) {
          _error(req, 400, 'invalid_request', '$e');
        }
      } else if (path == '/v1/lessons' && req.method == 'GET') {
        // docs/77 — daftar lesson refleksi; fail-closed 501 bila provider
        // belum di-wiring (paritas `/lessons` TUI).
        final lessons =
            await (lessonsProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'lessons not configured',
                )));
        _json(req, {'lessons': lessons});
      } else if (path == '/v1/lessons/distill' && req.method == 'POST') {
        // docs/77 — distilasi lesson refleksi menjadi draft skill.
        // Fail-closed: provider null → 501; `min_reinforce` non-int → 400.
        if (lessonDistillProvider == null) {
          _error(req, 501, 'not_implemented', 'lesson distill not configured');
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        final minReinforce = body['min_reinforce'];
        if (minReinforce != null && minReinforce is! int) {
          _error(req, 400, 'invalid_request', '"min_reinforce" harus integer');
          return;
        }
        try {
          _json(
            req,
            await lessonDistillProvider!(Map<String, dynamic>.from(body)),
          );
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '${e.message ?? e}');
        } on StateError catch (e) {
          _error(req, 400, 'invalid_request', '$e');
        }
        // docs/80 — upload aset publik (base64 JSON → URL deterministik
        // `GET /v1/assets/<sha256>`). Fail-closed: provider null → 501;
        // mime/ukuran/base64 invalid → 400; tidak pernah fetch jaringan.
      } else if (path == '/v1/assets' && req.method == 'POST') {
        if (assetUploadProvider == null) {
          _error(
            req,
            501,
            'not_implemented',
            'asset host not configured (aktifkan agent.assets)',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        final mime = body['mime'];
        final dataB64 = body['data_base64'];
        final filename = body['filename'];
        if (mime is! String || mime.trim().isEmpty) {
          _error(req, 400, 'invalid_request', '"mime" wajib diisi');
          return;
        }
        if (dataB64 is! String || dataB64.isEmpty) {
          _error(req, 400, 'invalid_request', '"data_base64" wajib diisi');
          return;
        }
        // Batas kasar gateway (64 MiB base64 ≈ 48 MiB biner) sebelum decode;
        // batas presisi per aset ditegakkan runtime (`agent.assets_max_bytes`).
        if (dataB64.length > 64 * 1024 * 1024) {
          _error(req, 400, 'invalid_request', 'aset terlalu besar');
          return;
        }
        if (filename != null && filename is! String) {
          _error(req, 400, 'invalid_request', '"filename" harus string');
          return;
        }
        final Uint8List bytes;
        try {
          bytes = base64Decode(dataB64);
        } on FormatException {
          _error(
            req,
            400,
            'invalid_request',
            '"data_base64" bukan base64 valid',
          );
          return;
        }
        try {
          _json(
            req,
            await assetUploadProvider!(
              bytes,
              mime.trim(),
              filename is String && filename.trim().isNotEmpty
                  ? filename.trim()
                  : null,
            ),
          );
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '${e.message ?? e}');
        } on StateError catch (e) {
          _error(req, 400, 'invalid_request', '$e');
        }
        // Training pipeline endpoints (T0–T5, docs/21). Callback null → 501
        // fail-closed; consent + gate tetap divalidasi di runtime.
      } else if (path == '/v1/training' && req.method == 'GET') {
        final snapshot =
            await (trainingStatusProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'training pipeline not configured',
                )));
        _json(req, snapshot);
      } else if (path == '/v1/training/consent' && req.method == 'POST') {
        if (trainingConsentSetter == null) {
          _error(
            req,
            501,
            'not_implemented',
            'training pipeline not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        final action = body['action']?.toString() ?? '';
        final scope = body['scope']?.toString() ?? '';
        final actor = body['actor']?.toString() ?? 'gui';
        if (action != 'grant' && action != 'revoke') {
          _error(
            req,
            400,
            'invalid_request',
            'action wajib "grant" atau "revoke"',
          );
          return;
        }
        if (scope.trim().isEmpty) {
          _error(req, 400, 'invalid_request', 'scope wajib diisi');
          return;
        }
        try {
          final result = await trainingConsentSetter!(action, scope, actor);
          _json(req, {'ok': true, ...result});
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', e.message ?? 'scope tidak valid');
        }
      } else if (path == '/v1/training/build' && req.method == 'POST') {
        if (trainingBuildStarter == null) {
          _error(
            req,
            501,
            'not_implemented',
            'training pipeline not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        try {
          final result = await trainingBuildStarter!(
            body.cast<String, dynamic>(),
          );
          _json(req, {'ok': true, ...result});
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', e.message ?? 'build ditolak');
        }
      } else if (path == '/v1/training/induce' && req.method == 'POST') {
        if (trainingInduceStarter == null) {
          _error(
            req,
            501,
            'not_implemented',
            'training pipeline not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        try {
          final result = await trainingInduceStarter!(
            body.cast<String, dynamic>(),
          );
          _json(req, {'ok': true, ...result});
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', e.message ?? 'induksi ditolak');
        }
      } else if (path == '/v1/training/unlearn' && req.method == 'POST') {
        if (trainingUnlearnHandler == null) {
          _error(
            req,
            501,
            'not_implemented',
            'training pipeline not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()) as Map? ?? const {};
        try {
          final result = await trainingUnlearnHandler!(
            body.cast<String, dynamic>(),
          );
          _json(req, {'ok': true, ...result});
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', e.message ?? 'unlearn ditolak');
        }
      } else if (path == '/v1/governance' ||
          path.startsWith('/v1/governance/')) {
        Future<Map<String, dynamic>> readBody() async {
          final raw = jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join());
          if (raw is! Map) {
            throw ArgumentError('body JSON object wajib');
          }
          return Map<String, dynamic>.from(raw);
        }

        try {
          if (path == '/v1/governance' && req.method == 'GET') {
            final provider = governanceProvider;
            if (provider == null) {
              _error(
                req,
                501,
                'not_implemented',
                'governance snapshot not configured',
              );
              return;
            }
            _json(req, await provider());
            return;
          }
          if (path == '/v1/governance/init' && req.method == 'POST') {
            final initializer = governanceInitialize;
            if (initializer == null) {
              _error(
                req,
                501,
                'not_implemented',
                'governance initialization not configured',
              );
              return;
            }
            _json(req, await initializer());
            return;
          }
          if (path == '/v1/governance/incidents' && req.method == 'POST') {
            final starter = governanceIncidentStarter;
            if (starter == null) {
              _error(
                req,
                501,
                'not_implemented',
                'governance incidents not configured',
              );
              return;
            }
            final result = await starter(await readBody());
            _json(req, <String, dynamic>{'ok': true, ...result});
            return;
          }
          const incidentPrefix = '/v1/governance/incidents/';
          const resolveSuffix = '/resolve';
          if (path.startsWith(incidentPrefix) &&
              path.endsWith(resolveSuffix) &&
              req.method == 'POST') {
            final id = path.substring(
              incidentPrefix.length,
              path.length - resolveSuffix.length,
            );
            if (id.isEmpty || id.contains('/')) {
              _error(req, 400, 'invalid_request', 'incident id tidak valid');
              return;
            }
            final resolver = governanceIncidentResolver;
            if (resolver == null) {
              _error(
                req,
                501,
                'not_implemented',
                'governance incidents not configured',
              );
              return;
            }
            final result = await resolver(id, await readBody());
            _json(req, <String, dynamic>{'ok': true, ...result});
            return;
          }
          if (path == '/v1/governance/evaluations' &&
              req.method == 'POST') {
            final starter = governanceEvaluationStarter;
            if (starter == null) {
              _error(
                req,
                501,
                'not_implemented',
                'governance evaluations not configured',
              );
              return;
            }
            final result = await starter(await readBody());
            _json(req, <String, dynamic>{'ok': true, ...result});
            return;
          }
          _error(req, 404, 'not_found', 'governance route not found');
        } on ApiRequestException {
          rethrow;
        } on ArgumentError catch (error) {
          _error(
            req,
            400,
            'invalid_request',
            error.message ?? error.toString(),
          );
        } on StateError catch (error) {
          _error(req, 409, 'conflict', error.toString());
        } on FormatException catch (error) {
          _error(req, 400, 'invalid_request', error.message);
        }
        return;
      } else if (path == '/v1/security' && req.method == 'GET') {
        final snapshot =
            await (securityProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'security center not configured',
                )));
        _json(req, snapshot);
        // Audit query browser endpoint (GUI-P1-11, read-only; filter via
        // query string tool/session/risk/verdict/taint/since/until/limit/offset)
      } else if (path == '/v1/audit' && req.method == 'GET') {
        final result =
            await (auditQueryProvider?.call(
                  _parseAuditQuery(req.uri.queryParameters),
                ) ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'audit query not configured',
                )));
        _json(req, result);
        // Artifacts browser endpoints (GUI-P2-04, read-only; path/divalidasi
        // PathSafety di runtime — fail-closed untuk path di luar workspace)
      } else if (path == '/v1/artifacts' && req.method == 'GET') {
        final dir = _parseArtifactsPath(
          req.uri.queryParameters['dir'],
          allowEmpty: true,
          field: 'dir',
        );
        final result =
            await (artifactsListProvider?.call(dir) ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'artifacts not configured',
                )));
        _json(req, result);
      } else if (path == '/v1/artifacts/read' && req.method == 'GET') {
        final filePath = _parseArtifactsPath(
          req.uri.queryParameters['path'],
          field: 'path',
        );
        final result =
            await (artifactsReadProvider?.call(filePath) ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'artifacts not configured',
                )));
        _json(req, result);
      } else if (path == '/v1/artifacts/diff' && req.method == 'GET') {
        final filePath = _parseArtifactsPath(
          req.uri.queryParameters['path'],
          field: 'path',
        );
        final result =
            await (artifactsDiffProvider?.call(filePath) ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'artifacts not configured',
                )));
        _json(req, result);
      } else if (path == '/v1/artifacts/publish' && req.method == 'POST') {
        if (artifactsPublishProvider == null) {
          _error(
            req,
            501,
            'not_implemented',
            'artifacts publish not configured',
          );
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        final filePath = _parseArtifactsPath(
          '${body['path'] ?? ''}',
          field: 'path',
        );
        final result = await artifactsPublishProvider!.call({
          'path': filePath,
          'session_id': '${body['session_id'] ?? ''}',
        });
        _json(req, result);
      } else if (path == '/v1/artifacts/download' && req.method == 'GET') {
        if (artifactsDownloadProvider == null) {
          _error(
            req,
            501,
            'not_implemented',
            'artifacts download not configured',
          );
          return;
        }
        final filePath = _parseArtifactsPath(
          req.uri.queryParameters['path'],
          field: 'path',
        );
        final downloaded =
            await (artifactsDownloadProvider?.call(filePath) ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'artifacts not configured',
                )));
        final bytes = downloaded['bytes'];
        final filename = '${downloaded['filename'] ?? 'artifact'}';
        req.response.headers.set(
          HttpHeaders.contentTypeHeader,
          'application/octet-stream',
        );
        req.response.headers.set(
          'content-disposition',
          'attachment; filename="${Uri.encodeComponent(filename)}"',
        );
        req.response.headers.set(
          'x-artifact-bytes',
          '${downloaded['bytes_size'] ?? (bytes is List ? bytes.length : 0)}',
        );
        if (bytes is List) req.response.add(List<int>.from(bytes));
        await req.response.close();
      } else if (path == '/v1/agentic/runs' && req.method == 'GET') {
        if (agentRunsProvider == null) {
          _error(req, 501, 'not_implemented', 'agent runs not configured');
          return;
        }
        _json(req, await agentRunsProvider!());
      } else if (path.startsWith('/v1/agentic/runs/')) {
        final rest = path.substring('/v1/agentic/runs/'.length);
        final parts = rest.split('/');
        if (parts.length == 1 && parts[0].isNotEmpty && req.method == 'GET') {
          if (agentRunGetter == null) {
            _error(req, 501, 'not_implemented', 'agent run getter not configured');
            return;
          }
          final run = await agentRunGetter!(Uri.decodeComponent(parts[0]));
          if (run == null) {
            _error(req, 404, 'not_found', 'agent run not found');
          } else {
            _json(req, run);
          }
        } else if (parts.length == 2 &&
            parts[0].isNotEmpty &&
            (parts[1] == 'resume' || parts[1] == 'replay') &&
            req.method == 'POST') {
          final callback = parts[1] == 'resume' ? agentRunResume : agentRunReplay;
          if (callback == null) {
            _error(req, 501, 'not_implemented', 'agent run action not configured');
            return;
          }
          try {
            _json(req, await callback(Uri.decodeComponent(parts[0])));
          } on StateError catch (error) {
            final message = '$error';
            _error(
              req,
              message.contains('tidak ditemukan') ? 404 : 409,
              message.contains('tidak ditemukan') ? 'not_found' : 'conflict',
              message,
            );
          }
        } else {
          _error(req, 404, 'not_found', 'not found');
        }
        // Run-inspector endpoint (GUI-P2-04, read-only): live + recent turns.
      } else if (path == '/v1/runs' && req.method == 'GET') {
        final result =
            await (runsProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'run inspector not configured',
                )));
        _json(req, result);
        // Memory Explorer endpoints (GUI-P1-12): kurasi, lapisan, RAG.
      } else if (path == '/v1/memory/curated' && req.method == 'GET') {
        final result =
            await (memoryCuratedProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'memory explorer not configured',
                )));
        _json(req, result);
      } else if (path == '/v1/memory/curated' && req.method == 'PATCH') {
        final body = _validateMemoryCuratedPatch(
          jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()),
        );
        final result =
            await (memoryCuratedSetProvider?.call(body) ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'memory explorer not configured',
                )));
        _json(req, result);
      } else if (path == '/v1/memory/layers' && req.method == 'GET') {
        final result =
            await (memoryLayersProvider?.call(
                  _parseMemoryLayersQuery(req.uri.queryParameters),
                ) ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'memory explorer not configured',
                )));
        _json(req, result);
      } else if (path == '/v1/memory/layers' && req.method == 'POST') {
        final body = _validateMemoryLayerPayload(
          jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join()),
        );
        final result =
            await (memoryLayerAddProvider?.call(body) ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'memory explorer not configured',
                )));
        req.response.statusCode = 201;
        _json(req, result);
      } else if (path.startsWith('/v1/memory/layers/') &&
          req.method == 'DELETE') {
        final id = Uri.decodeComponent(
          path.substring('/v1/memory/layers/'.length),
        );
        if (id.isEmpty) {
          _error(req, 400, 'invalid_request', 'id wajib diisi');
          return;
        }
        final ok =
            await (memoryLayerDeleteProvider?.call(id) ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'memory explorer not configured',
                )));
        if (!ok) {
          _error(req, 404, 'not_found', 'entri berlapis tidak ditemukan: $id');
          return;
        }
        _json(req, {'ok': true, 'id': id});
      } else if (path == '/v1/memory/rag' && req.method == 'GET') {
        final result =
            await (memoryRagProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'memory explorer not configured',
                )));
        _json(req, result);
        // Automation / cron CRUD endpoints (GUI-P1-09)
      } else if (path == '/v1/research/runs' && req.method == 'GET') {
        final runs =
            await (researchRunsProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'research runner not configured',
                )));
        _json(req, {'runs': runs});
      } else if (path.startsWith('/v1/research/runs/') && req.method == 'GET') {
        final id = path.substring('/v1/research/runs/'.length);
        if (id.isEmpty || id.contains('/')) {
          _error(req, 400, 'invalid_request', 'invalid run id');
          return;
        }
        final entry =
            await (researchRunGetter?.call(id) ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'research runner not configured',
                )));
        if (entry == null) {
          _error(req, 404, 'not_found', 'run not found');
        } else {
          _json(req, entry);
        }
      } else if (path == '/v1/research/run' && req.method == 'POST') {
        if (researchStarter == null) {
          _error(req, 501, 'not_implemented', 'research runner not configured');
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        final question = (body['question'] as String?)?.trim() ?? '';
        if (question.isEmpty) {
          _error(req, 400, 'invalid_request', 'question wajib diisi');
          return;
        }
        final concurrencyRaw = body['max_concurrency'];
        if (concurrencyRaw != null &&
            (concurrencyRaw is! int ||
                concurrencyRaw < 1 ||
                concurrencyRaw > 4)) {
          _error(req, 400, 'invalid_request', 'max_concurrency harus 1..4');
          return;
        }
        _json(req, await researchStarter!(body));
      } else if (path == '/v1/jobs/dead-letters' && req.method == 'GET') {
        // docs/128 — DLQ scheduler: output yang gagal dikirim permanen.
        if (deadLettersProvider == null) {
          _error(req, 501, 'not_implemented', 'scheduler not configured');
          return;
        }
        _json(req, {'dead_letters': await deadLettersProvider!()});
      } else if (path.startsWith('/v1/jobs/') &&
          req.method == 'POST' &&
          path.endsWith('/dead-letter/replay')) {
        // docs/128 — replay dead letter dengan runId/idempotency key sama.
        if (replayDeadLetter == null) {
          _error(req, 501, 'not_implemented', 'scheduler not configured');
          return;
        }
        final id = path.substring(
          '/v1/jobs/'.length,
          path.length - '/dead-letter/replay'.length,
        );
        if (id.isEmpty || id.contains('/')) {
          _error(req, 400, 'invalid_request', 'invalid job id');
          return;
        }
        await replayDeadLetter!(id);
        _json(req, {'replayed': true});
      } else if (path.startsWith('/v1/jobs/') &&
          req.method == 'POST' &&
          path.endsWith('/dead-letter/discard')) {
        // docs/128 — discard dead letter (operator membuang output).
        if (discardDeadLetter == null) {
          _error(req, 501, 'not_implemented', 'scheduler not configured');
          return;
        }
        final id = path.substring(
          '/v1/jobs/'.length,
          path.length - '/dead-letter/discard'.length,
        );
        if (id.isEmpty || id.contains('/')) {
          _error(req, 400, 'invalid_request', 'invalid job id');
          return;
        }
        await discardDeadLetter!(id);
        _json(req, {'discarded': true});
      } else if (path == '/v1/jobs' && req.method == 'GET') {
        final jobs =
            await (jobsProvider?.call() ??
                (throw ApiRequestException(
                  501,
                  'not_implemented',
                  'scheduler not configured',
                )));
        _json(req, {'jobs': jobs});
      } else if (path == '/v1/jobs' && req.method == 'POST') {
        if (createJob == null) {
          _error(req, 501, 'not_implemented', 'scheduler not configured');
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        _validateJobPayload(body, forCreate: true);
        final job = await createJob!(body);
        req.response.statusCode = 201;
        _json(req, job);
      } else if (path.startsWith('/v1/jobs/') && req.method == 'PATCH') {
        if (updateJob == null) {
          _error(req, 501, 'not_implemented', 'scheduler not configured');
          return;
        }
        final id = path.substring('/v1/jobs/'.length);
        if (id.isEmpty || id.contains('/')) {
          _error(req, 400, 'invalid_request', 'invalid job id');
          return;
        }
        final body =
            jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join())
                as Map<String, dynamic>;
        _validateJobPayload(body, forCreate: false);
        final updated = await updateJob!(id, body);
        if (updated == null) {
          _error(req, 404, 'not_found', 'job not found');
        } else {
          _json(req, updated);
        }
      } else if (path.startsWith('/v1/jobs/') && req.method == 'DELETE') {
        if (deleteJob == null) {
          _error(req, 501, 'not_implemented', 'scheduler not configured');
          return;
        }
        final id = path.substring('/v1/jobs/'.length);
        if (id.isEmpty || id.contains('/')) {
          _error(req, 400, 'invalid_request', 'invalid job id');
          return;
        }
        final ok = await deleteJob!(id);
        if (!ok) {
          _error(req, 404, 'not_found', 'job not found');
        } else {
          _json(req, {'deleted': true});
        }
      } else if (path.startsWith('/v1/jobs/') &&
          req.method == 'POST' &&
          (path.endsWith('/pause') || path.endsWith('/resume'))) {
        if (pauseJob == null) {
          _error(req, 501, 'not_implemented', 'scheduler not configured');
          return;
        }
        final id = path.substring(
          '/v1/jobs/'.length,
          path.length - (path.endsWith('/pause') ? '/pause' : '/resume').length,
        );
        if (id.isEmpty || id.contains('/')) {
          _error(req, 400, 'invalid_request', 'invalid job id');
          return;
        }
        final job = await pauseJob!(id, path.endsWith('/pause'));
        if (job == null) {
          _error(req, 404, 'not_found', 'job not found');
        } else {
          _json(req, job);
        }
      } else if (path.startsWith('/v1/jobs/') &&
          req.method == 'POST' &&
          path.endsWith('/run')) {
        if (runJobNow == null) {
          _error(req, 501, 'not_implemented', 'scheduler not configured');
          return;
        }
        final id = path.substring(
          '/v1/jobs/'.length,
          path.length - '/run'.length,
        );
        if (id.isEmpty || id.contains('/')) {
          _error(req, 400, 'invalid_request', 'invalid job id');
          return;
        }
        final job = await runJobNow!(id);
        if (job == null) {
          _error(req, 404, 'not_found', 'job not found or busy');
        } else {
          _json(req, job);
        }
      } else if (path == '/v1/smart-home/automations/runs' &&
          req.method == 'GET') {
        if (smartHomeAutomationRuns == null) {
          _error(req, 501, 'not_implemented', 'smart-home automations not configured');
          return;
        }
        _json(req, {'runs': await smartHomeAutomationRuns!()});
      } else if (path == '/v1/smart-home/automations' && req.method == 'GET') {
        if (smartHomeAutomations == null) {
          _error(req, 501, 'not_implemented', 'smart-home automations not configured');
          return;
        }
        _json(req, {'automations': await smartHomeAutomations!()});
      } else if (path == '/v1/smart-home/automations' && req.method == 'POST') {
        if (createSmartHomeAutomation == null) {
          _error(req, 501, 'not_implemented', 'smart-home automations not configured');
          return;
        }
        Object? body;
        try {
          body = jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join());
        } on FormatException catch (e) {
          _error(req, 400, 'invalid_request', '$e');
          return;
        }
        if (body is! Map || body.isEmpty) {
          _error(req, 400, 'invalid_request', 'automation body must be a non-empty object');
          return;
        }
        try {
          final created = await createSmartHomeAutomation!(
            Map<String, dynamic>.from(body),
          );
          req.response.statusCode = 201;
          _json(req, created);
        } on FormatException catch (e) {
          _error(req, 400, 'invalid_request', '$e');
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '$e');
        } on StateError catch (e) {
          _error(req, 409, 'conflict', '$e');
        }
      } else if (path.startsWith('/v1/smart-home/automations/')) {
        final rest = path.substring('/v1/smart-home/automations/'.length);
        final parts = rest.split('/');
        if (parts.length == 1 && parts[0].isNotEmpty && req.method == 'PATCH') {
          if (updateSmartHomeAutomation == null) {
            _error(req, 501, 'not_implemented', 'smart-home automations not configured');
            return;
          }
          Object? body;
          try {
            body = jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join());
          } on FormatException catch (e) {
            _error(req, 400, 'invalid_request', '$e');
            return;
          }
          if (body is! Map || body.isEmpty) {
            _error(req, 400, 'invalid_request', 'automation body must be a non-empty object');
            return;
          }
          try {
            final updated = await updateSmartHomeAutomation!(
              Uri.decodeComponent(parts[0]),
              Map<String, dynamic>.from(body),
            );
            if (updated == null) {
              _error(req, 404, 'not_found', 'automation not found');
            } else {
              _json(req, updated);
            }
          } on FormatException catch (e) {
            _error(req, 400, 'invalid_request', '$e');
          } on ArgumentError catch (e) {
            _error(req, 400, 'invalid_request', '$e');
          } on StateError catch (e) {
            _error(req, 409, 'conflict', '$e');
          }
        } else if (parts.length == 1 &&
            parts[0].isNotEmpty &&
            req.method == 'DELETE') {
          if (deleteSmartHomeAutomation == null) {
            _error(req, 501, 'not_implemented', 'smart-home automations not configured');
            return;
          }
          final deleted = await deleteSmartHomeAutomation!(
            Uri.decodeComponent(parts[0]),
          );
          if (!deleted) {
            _error(req, 404, 'not_found', 'automation not found');
          } else {
            _json(req, {'deleted': true});
          }
        } else if (parts.length == 2 &&
            parts[0].isNotEmpty &&
            parts[1] == 'run' &&
            req.method == 'POST') {
          if (runSmartHomeAutomation == null) {
            _error(req, 501, 'not_implemented', 'smart-home automations not configured');
            return;
          }
          try {
            final ran = await runSmartHomeAutomation!(
              Uri.decodeComponent(parts[0]),
            );
            if (!ran) {
              _error(req, 404, 'not_found', 'automation not found');
            } else {
              _json(req, {'ok': true});
            }
          } on StateError catch (e) {
            _error(req, 409, 'conflict', '$e');
          }
        } else {
          _error(req, 404, 'not_found', 'not found');
        }
      } else if (path == '/v1/smart-home' && req.method == 'GET') {
        if (smartHomeProviders == null) {
          _error(req, 501, 'not_implemented', 'smart-home not configured');
          return;
        }
        _json(req, {'providers': await smartHomeProviders!()});
      } else if (path == '/v1/smart-home/devices' && req.method == 'GET') {
        if (smartHomeDevices == null) {
          _error(req, 501, 'not_implemented', 'smart-home not configured');
          return;
        }
        var provider = req.uri.queryParameters['provider']?.trim();
        if (provider != null && provider.isEmpty) provider = null;
        try {
          _json(req, {'devices': await smartHomeDevices!(provider)});
        } on ApiRequestException {
          rethrow;
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '$e');
        } catch (e) {
          _error(req, 502, 'upstream_error', '$e', retryable: true);
        }
      } else if (path.startsWith('/v1/smart-home/devices/') &&
          req.method == 'GET') {
        if (smartHomeDevice == null) {
          _error(req, 501, 'not_implemented', 'smart-home not configured');
          return;
        }
        final parts = path
            .substring('/v1/smart-home/devices/'.length)
            .split('/');
        if (parts.length != 2 || parts[0].isEmpty || parts[1].isEmpty) {
          _error(
            req,
            400,
            'invalid_request',
            'format: /v1/smart-home/devices/{provider}/{device_id}',
          );
          return;
        }
        final provider = Uri.decodeComponent(parts[0]);
        final deviceId = Uri.decodeComponent(parts[1]);
        try {
          final device = await smartHomeDevice!(provider, deviceId);
          if (device == null) {
            _error(req, 404, 'not_found', 'provider tidak dikenal: $provider');
          } else {
            _json(req, device);
          }
        } on ApiRequestException {
          rethrow;
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '$e');
        } catch (e) {
          _error(req, 502, 'upstream_error', '$e', retryable: true);
        }
      } else if (path.startsWith('/v1/smart-home/devices/') &&
          req.method == 'POST' &&
          path.endsWith('/execute')) {
        if (smartHomeExecute == null) {
          _error(req, 501, 'not_implemented', 'smart-home not configured');
          return;
        }
        final middle = path.substring(
          '/v1/smart-home/devices/'.length,
          path.length - '/execute'.length,
        );
        final parts = middle.split('/');
        if (parts.length != 2 || parts[0].isEmpty || parts[1].isEmpty) {
          _error(
            req,
            400,
            'invalid_request',
            'format: /v1/smart-home/devices/{provider}/{device_id}/execute',
          );
          return;
        }
        final provider = Uri.decodeComponent(parts[0]);
        final deviceId = Uri.decodeComponent(parts[1]);
        Object? body;
        try {
          body = jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join());
        } on FormatException catch (e) {
          _error(req, 400, 'invalid_request', '$e');
          return;
        }
        if (body is! Map || body.isEmpty) {
          _error(req, 400, 'invalid_request', 'command wajib objek non-kosong');
          return;
        }
        final command = <String, dynamic>{
          for (final e in body.entries) e.key.toString(): e.value,
        };
        try {
          _json(req, await smartHomeExecute!(provider, deviceId, command));
        } on ApiRequestException {
          rethrow;
        } on ArgumentError catch (e) {
          _error(req, 400, 'invalid_request', '$e');
        } catch (e) {
          _error(req, 502, 'upstream_error', '$e', retryable: true);
        }
      } else {
        _error(req, 404, 'not_found', 'not found');
      }
    } on ApiRequestException catch (e) {
      _error(req, e.status, e.code, e.message);
    } catch (e) {
      _error(req, 500, 'server', e.toString(), retryable: true);
    }
  }

  /// Format satu baris log error API. Mode teks default; mode JSON
  /// (`TIKO_LOG_FORMAT=json`) menghasilkan JSON Lines untuk parsing/monitoring.
  /// Tanpa body/secret — hanya metadata request.
  static String apiErrorLogLine(
    String method,
    String path,
    int status,
    String code, {
    bool json = false,
  }) {
    if (json) {
      return jsonEncode({
        'ts': DateTime.now().toUtc().toIso8601String(),
        'event': 'api_error',
        'method': method,
        'path': path,
        'status': status,
        'code': code,
      });
    }
    return '[api:error] $method $path -> $status $code';
  }

  /// Error model typed (GUI-P0-03): setiap error membawa `code` standar
  /// (unauthorized/forbidden/not_found/invalid_request/not_implemented/
  /// conflict/rate_limited/server) dan `retryable`. Kunci `error` dengan pesan
  /// yang sama dipertahankan agar klien lama tetap kompatibel.
  void _error(
    HttpRequest req,
    int status,
    String code,
    String message, {
    bool retryable = false,
  }) {
    // Pesan error dibatasi (debug live 2026-12-17): pengecualian runtime
    // bisa membawa isi transkrip/ payload besar — jangan dipantulkan utuh
    // ke klien (kebocoran data + memperbesar risiko encode).
    final safeMessage = message.length > 500
        ? '${message.substring(0, 500)}…'
        : message;
    // Catat error API ke stderr (tercaptur di daemon.log) tanpa body/secret,
    // supaya troubleshooting tidak perlu replay request manual.
    stderr.writeln(
      apiErrorLogLine(
        req.method,
        req.uri.path,
        status,
        code,
        json: Platform.environment['TIKO_LOG_FORMAT'] == 'json',
      ),
    );
    req.response.statusCode = status;
    _json(req, {
      'ok': false,
      'code': code,
      'error': safeMessage,
      'retryable': retryable,
    });
  }

  /// Static assets serve from [webRoot] as a directory tree hosting the
  /// compiled Flutter Web client (main.dart.js, assets/, canvaskit/,
  /// flutter.js) as the only web UI (Jalur A fase 3: dashboard vanilla
  /// apps/agentd/web dihapus). API namespaces, health, and webhooks stay
  /// excluded; assets remain unauthenticated but protected by the loopback
  /// bind and the Host allowlist above.
  bool _isStatic(String path) {
    return path != '/health' &&
        !path.startsWith('/v1/') &&
        !path.startsWith('/webhooks/') &&
        !path.startsWith('/.well-known/');
  }

  static String _staticContentType(String rel) {
    final ext = rel.contains('.') ? rel.split('.').last.toLowerCase() : '';
    switch (ext) {
      case 'html':
        return 'text/html; charset=utf-8';
      case 'js':
      case 'mjs':
        return 'application/javascript; charset=utf-8';
      case 'css':
        return 'text/css; charset=utf-8';
      case 'json':
        return 'application/json; charset=utf-8';
      case 'png':
        return 'image/png';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'gif':
        return 'image/gif';
      case 'svg':
        return 'image/svg+xml';
      case 'ico':
        return 'image/x-icon';
      case 'webp':
        return 'image/webp';
      case 'woff':
        return 'font/woff';
      case 'woff2':
        return 'font/woff2';
      case 'ttf':
        return 'font/ttf';
      case 'wasm':
        return 'application/wasm';
      case 'txt':
        return 'text/plain; charset=utf-8';
      case 'map':
        return 'application/json; charset=utf-8';
      default:
        return 'application/octet-stream';
    }
  }

  Future<void> _serveStatic(
    HttpRequest req,
    String path, {
    bool secure = false,
  }) async {
    final root = webRoot;
    if (root == null) {
      req.response.statusCode = 404;
      await req.response.close();
      return;
    }
    final rel = path == '/' ? 'index.html' : path.substring(1);
    final List<String> segments;
    try {
      segments = rel.split('/').map(Uri.decodeComponent).toList();
    } on FormatException {
      req.response.statusCode = 400;
      await req.response.close();
      return;
    }
    // `req.uri.path` sudah percent-decoded sekali oleh Uri, lalu
    // decodeComponent lagi di atas — double-encoding (`%252e%252e`) bisa
    // menyelundupkan '../' ke dalam SATU segment sehingga cek kesamaan
    // `..` saja tidak cukup. Tolak juga segment berisi pemisah path, lalu
    // verifikasi hasil join tetap di dalam root (fail-closed).
    if (segments.any(
      (s) =>
          s.isEmpty ||
          s == '.' ||
          s == '..' ||
          s.contains('/') ||
          s.contains('\\'),
    )) {
      req.response.statusCode = 400;
      await req.response.close();
      return;
    }
    final resolvedRoot = p.normalize(p.absolute(root));
    final resolved = p.normalize(p.joinAll([resolvedRoot, ...segments]));
    if (!p.isWithin(resolvedRoot, resolved)) {
      req.response.statusCode = 400;
      await req.response.close();
      return;
    }
    final file = File(resolved);
    if (!await file.exists()) {
      req.response.statusCode = 404;
      await req.response.close();
      return;
    }
    req.response.headers.contentType = ContentType.parse(
      _staticContentType(rel),
    );
    req.response.headers.set('X-Content-Type-Options', 'nosniff');
    req.response.headers.set('Cache-Control', 'no-cache');
    if (rel == 'index.html' &&
        _uiCookieIssuanceAllowed(req, secure: secure)) {
      final secureAttribute = secure ? '; Secure' : '';
      req.response.headers.set(
        HttpHeaders.setCookieHeader,
        '$_uiCookieName=$_uiSecret; HttpOnly; SameSite=Strict; '
        'Path=/; Max-Age=$_uiCookieMaxAge$secureAttribute',
      );
    }
    await req.response.addStream(file.openRead());
    await req.response.close();
  }

  int _a2aCounter = 0;

  // A2A (docs/26): store task in-memory (FIFO cap) untuk tasks/get.
  // docs/27: conformance v1.0 — tasks/list, tasks/cancel, tasks/resubscribe,
  // record `working` in-flight dengan timestamp, header `A2A-Version`.
  static const int _a2aMaxTasks = 128;
  final Map<String, Map<String, dynamic>> _a2aTasks =
      <String, Map<String, dynamic>>{};

  /// Pemilik task (client id) — dipisah dari record task publik agar
  /// atribut internal tidak bocor ke respons A2A. Isolasi per klien
  /// (docs/27): klien tidak bisa melihat/membatalkan task klien lain.
  final Map<String, String> _a2aTaskOwners = <String, String>{};
  final Map<String, Completer<void>> _a2aActiveCancels = {};
  final Map<String, StreamController<Map<String, dynamic>>> _a2aInflightEvents =
      {};
  static const String _a2aCanceledSentinel = 'a2a-cancel';
  static const Set<String> _a2aTerminalStates = {
    'completed',
    'failed',
    'canceled',
    'rejected',
  };

  String _a2aIsoNow() => DateTime.now().toUtc().toIso8601String();

  Map<String, dynamic> _a2aAgentCard(HttpRequest req) {
    final host = req.headers.value('host') ?? '127.0.0.1';
    return {
      'name': (a2aAgentName == null || a2aAgentName!.trim().isEmpty)
          ? 'Tiko-Agent'
          : a2aAgentName!.trim(),
      'description':
          'Tiko-Agent — AI agent lokal-first multi-channel '
          '(tools, MCP, memori, skills) via A2A.',
      'protocolVersion': '1.0',
      'version': '1.0.0',
      'url': 'http://$host/v1/a2a',
      'preferredTransport': 'JSONRPC',
      'supportedInterfaces': [
        {'protocolBinding': 'JSONRPC', 'url': 'http://$host/v1/a2a'},
      ],
      'capabilities': {'streaming': true, 'pushNotifications': false},
      'defaultInputModes': ['text/plain'],
      'defaultOutputModes': ['text/plain'],
      'skills': [
        {
          'id': 'chat',
          'name': 'Chat',
          'description': 'Obrolan agent umum dengan tools, memori, dan skills.',
          'tags': ['chat', 'agent'],
        },
      ],
      'securitySchemes': {
        'bearer': {'type': 'http', 'scheme': 'bearer'},
      },
      'security': [
        {'bearer': <String>[]},
      ],
    };
  }

  String _a2aNewId(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-'
      '${_a2aCounter = (_a2aCounter + 1) & 0xffff}';

  /// Identitas klien A2A dari Bearer (docs/27 per-client auth):
  /// - API key dengan segmen client di `TIKO_API_KEYS` → id eksplisit.
  /// - Bearer token utama ([authToken]) / cookie UI → `default`.
  /// - API key tanpa segmen client → `key-<12 hex sha256(key)>`
  ///   (deterministik, tidak mengekspos key).
  String _a2aClientId(HttpRequest req) {
    final h = req.headers.value('authorization') ?? '';
    if (h.startsWith('Bearer ')) {
      final presented = h.substring(7);
      final mapped = apiClientIds[presented];
      if (mapped != null && mapped.isNotEmpty) return mapped;
      if (_constantTimeEquals(presented, authToken)) return 'default';
      for (final key in apiKeys.keys) {
        if (_constantTimeEquals(presented, key)) {
          final digest = sha256.convert(utf8.encode(presented)).toString();
          return 'key-${digest.substring(0, 12)}';
        }
      }
    }
    return 'default';
  }

  /// Nama sesi obrolan A2A: klien non-default diberi namespace sendiri
  /// agar obrolan, memori, dan skills tidak tercampur antar klien.
  static String _a2aSessionKey(String clientId, String context) =>
      clientId == 'default' ? 'a2a:$context' : 'a2a:$clientId:$context';

  void _a2aRpcError(HttpRequest req, Object? id, int code, String message) {
    _json(req, {
      'jsonrpc': '2.0',
      'id': id,
      'error': {'code': code, 'message': message},
    });
  }

  Future<void> _handleA2a(HttpRequest req) async {
    // docs/27: header `A2A-Version` — kosong/tidak ada → permissive (asumsi
    // klien 0.3 per spec); ada dan major ≠ 1 → -32600.
    final a2aVersion = req.headers.value('a2a-version')?.trim() ?? '';
    if (a2aVersion.isNotEmpty) {
      final versionMatch = RegExp(
        r'^(\d+)(?:\.(\d+))?$',
      ).firstMatch(a2aVersion);
      if (versionMatch == null || versionMatch.group(1) != '1') {
        _a2aRpcError(
          req,
          null,
          -32600,
          'A2A-Version tidak didukung: $a2aVersion (server: 1.0)',
        );
        return;
      }
    }
    Object? decoded;
    try {
      decoded = jsonDecode(await utf8.decoder.bind(boundedRequestBody(req)).join());
    } on FormatException {
      _a2aRpcError(req, null, -32700, 'Parse error');
      return;
    }
    if (decoded is! Map<String, dynamic>) {
      _a2aRpcError(req, null, -32600, 'Invalid Request');
      return;
    }
    final id = decoded['id'];
    final method = decoded['method'];
    final params = decoded['params'];
    final clientId = _a2aClientId(req);
    if (method == 'message/send') {
      await _a2aMessageSend(req, id, params, clientId);
      return;
    }
    if (method == 'tasks/get') {
      final p = params;
      final taskId = p is Map<String, dynamic> ? p['id'] : null;
      final task = taskId is String ? _a2aTasks[taskId] : null;
      // Isolasi per klien: task klien lain dilaporkan tak dikenal —
      // tidak membocorkan keberadaannya (-32001, bukan -32003).
      if (task == null ||
          taskId is String && _a2aTaskOwners[taskId] != clientId) {
        _a2aRpcError(req, id, -32001, 'Task not found: $taskId');
        return;
      }
      _json(req, {'jsonrpc': '2.0', 'id': id, 'result': task});
      return;
    }
    if (method == 'tasks/list') {
      await _a2aTasksList(req, id, params, clientId);
      return;
    }
    if (method == 'tasks/cancel') {
      await _a2aTasksCancel(req, id, params, clientId);
      return;
    }
    if (method == 'tasks/resubscribe') {
      await _a2aTasksResubscribe(req, id, params, clientId);
      return;
    }
    if (method == 'message/stream') {
      await _a2aMessageStream(req, id, params, clientId);
      return;
    }
    _a2aRpcError(req, id, -32601, 'Method not found: $method');
  }

  /// Validasi params `message/send` / `message/stream`.
  /// Return `(text, context)` bila valid, atau `null` setelah mengirim error -32602.
  (String, String)? _a2aValidateMessage(
    HttpRequest req,
    Object? id,
    Object? params,
  ) {
    if (params is! Map<String, dynamic>) {
      _a2aRpcError(req, id, -32602, 'params harus object');
      return null;
    }
    final message = params['message'];
    if (message is! Map<String, dynamic>) {
      _a2aRpcError(req, id, -32602, 'params.message wajib object');
      return null;
    }
    final parts = message['parts'];
    if (parts is! List || parts.isEmpty) {
      _a2aRpcError(req, id, -32602, 'message.parts wajib array non-kosong');
      return null;
    }
    final textBuf = StringBuffer();
    for (final part in parts) {
      if (part is Map<String, dynamic> &&
          (part['kind'] == 'text' || part['type'] == 'text') &&
          part['text'] is String) {
        textBuf.write(part['text'] as String);
      }
    }
    final text = textBuf.toString().trim();
    if (text.isEmpty) {
      _a2aRpcError(req, id, -32602, 'butuh minimal satu text part non-kosong');
      return null;
    }
    if (text.length > 400000) {
      _a2aRpcError(req, id, -32602, 'teks terlalu besar (maks 400.000 char)');
      return null;
    }
    final contextId =
        (message['contextId'] ?? params['contextId'])?.toString() ?? '';
    final context = contextId.trim().isEmpty ? 'default' : contextId.trim();
    return (text, context);
  }

  Future<void> _a2aMessageSend(
    HttpRequest req,
    Object? id,
    Object? params,
    String clientId,
  ) async {
    final validated = _a2aValidateMessage(req, id, params);
    if (validated == null) return;
    final (text, context) = validated;
    final taskId = _a2aNewId('a2a-task');
    // docs/27: record `working` sejak awal agar tasks/get/list/cancel
    // melihat task in-flight.
    _a2aRemember({
      'id': taskId,
      'contextId': context,
      'status': {'state': 'working', 'timestamp': _a2aIsoNow()},
    }, owner: clientId);
    final cancel = Completer<void>();
    _a2aActiveCancels[taskId] = cancel;

    Object? failure;
    final work =
        onMessage(
          InboundMessage(
            channel: 'a2a',
            userKey: clientId == 'default' ? 'a2a' : 'a2a:$clientId',
            sessionKey: _a2aSessionKey(clientId, context),
            text: text,
          ),
        ).then<String>((a) => a).catchError((Object e) {
          failure = e;
          return '';
        });
    final winner = await Future.any<String>([
      work,
      cancel.future.then<String>((_) => _a2aCanceledSentinel),
    ]);
    _a2aActiveCancels.remove(taskId);

    if (identical(winner, _a2aCanceledSentinel)) {
      // best-effort: handler yang kalah race dibuang hasilnya (jujur:
      // pembatalan kooperatif, bukan isolate kill)
      unawaited(work.then<void>((_) {}, onError: (Object _) {}));
      final task = <String, dynamic>{
        'id': taskId,
        'contextId': context,
        'status': {'state': 'canceled', 'timestamp': _a2aIsoNow()},
      };
      _a2aRemember(task, owner: clientId);
      _json(req, {'jsonrpc': '2.0', 'id': id, 'result': task});
      return;
    }
    if (failure != null) {
      final task = <String, dynamic>{
        'id': taskId,
        'contextId': context,
        'status': {
          'state': 'failed',
          'timestamp': _a2aIsoNow(),
          'message': '$failure',
        },
      };
      _a2aRemember(task, owner: clientId);
      _json(req, {'jsonrpc': '2.0', 'id': id, 'result': task});
      return;
    }
    final task = <String, dynamic>{
      'id': taskId,
      'contextId': context,
      'status': {'state': 'completed', 'timestamp': _a2aIsoNow()},
      'artifacts': [
        {
          'parts': [
            {'kind': 'text', 'text': winner},
          ],
        },
      ],
    };
    _a2aRemember(task, owner: clientId);
    _json(req, {'jsonrpc': '2.0', 'id': id, 'result': task});
  }

  /// A2A `message/stream` — SSE per docs/26 §2 (R2) + docs/27 (cancel +
  /// resubscribe + timestamp).
  /// Urutan event: task submitted → status working (final:false) →
  /// artifact-update → status completed/failed (final:true).
  Future<void> _a2aMessageStream(
    HttpRequest req,
    Object? id,
    Object? params,
    String clientId,
  ) async {
    final validated = _a2aValidateMessage(req, id, params);
    if (validated == null) return;
    final (text, context) = validated;
    final taskId = _a2aNewId('a2a-task');
    final cancel = Completer<void>();
    _a2aActiveCancels[taskId] = cancel;
    final events = StreamController<Map<String, dynamic>>();
    _a2aInflightEvents[taskId] = events;

    req.response.headers.contentType = ContentType(
      'text',
      'event-stream',
      charset: 'utf-8',
    );
    req.response.headers.set('cache-control', 'no-cache');

    void sse(Map<String, dynamic> task) {
      if (!events.isClosed) events.add(task);
      req.response.write(
        'data: ${jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': task})}\n\n',
      );
    }

    Future<void> finish() async {
      await req.response.close();
      await events.close();
      _a2aInflightEvents.remove(taskId);
    }

    final submitted = <String, dynamic>{
      'id': taskId,
      'contextId': context,
      'status': {'state': 'submitted', 'timestamp': _a2aIsoNow()},
    };
    _a2aRemember(submitted, owner: clientId);
    sse(submitted);

    final working = <String, dynamic>{
      'id': taskId,
      'contextId': context,
      'status': {'state': 'working', 'final': false, 'timestamp': _a2aIsoNow()},
    };
    _a2aRemember(working, owner: clientId);
    sse(working);

    Object? failure;
    final work =
        onMessage(
          InboundMessage(
            channel: 'a2a',
            userKey: clientId == 'default' ? 'a2a' : 'a2a:$clientId',
            sessionKey: _a2aSessionKey(clientId, context),
            text: text,
          ),
        ).then<String>((a) => a).catchError((Object e) {
          failure = e;
          return '';
        });
    final winner = await Future.any<String>([
      work,
      cancel.future.then<String>((_) => _a2aCanceledSentinel),
    ]);
    _a2aActiveCancels.remove(taskId);

    if (identical(winner, _a2aCanceledSentinel)) {
      // best-effort: handler yang kalah race dibuang hasilnya
      unawaited(work.then<void>((_) {}, onError: (Object _) {}));
      final task = <String, dynamic>{
        'id': taskId,
        'contextId': context,
        'status': {
          'state': 'canceled',
          'final': true,
          'timestamp': _a2aIsoNow(),
        },
      };
      _a2aRemember(task, owner: clientId);
      sse(task);
      await finish();
      return;
    }
    if (failure != null) {
      final task = <String, dynamic>{
        'id': taskId,
        'contextId': context,
        'status': {
          'state': 'failed',
          'final': true,
          'timestamp': _a2aIsoNow(),
          'message': '$failure',
        },
      };
      _a2aRemember(task, owner: clientId);
      sse(task);
      await finish();
      return;
    }
    final task = <String, dynamic>{
      'id': taskId,
      'contextId': context,
      'status': {
        'state': 'completed',
        'final': true,
        'timestamp': _a2aIsoNow(),
      },
      'artifacts': [
        {
          'parts': [
            {'kind': 'text', 'text': winner},
          ],
        },
      ],
    };
    _a2aRemember(task, owner: clientId);
    sse(task);
    await finish();
  }

  /// `tasks/list` (A2A v1.0 §3.1.4, docs/27) — daftar task tersimpan,
  /// terurut `status.timestamp` terbaru dulu (tie-break id desc), filter
  /// `contextId`/`status`, paginasi cursor `pageToken` + `pageSize` (1–100,
  /// default 50); artifacts dihilangkan kecuali `includeArtifacts: true`.
  Future<void> _a2aTasksList(
    HttpRequest req,
    Object? id,
    Object? params,
    String clientId,
  ) async {
    final p = params is Map<String, dynamic>
        ? params
        : const <String, dynamic>{};
    final contextId = p['contextId']?.toString();
    final status = p['status']?.toString();
    final includeArtifacts = p['includeArtifacts'] == true;

    var pageSize = 50;
    if (p['pageSize'] is int) pageSize = (p['pageSize'] as int).clamp(1, 100);

    var offset = 0;
    final token = p['pageToken']?.toString() ?? '';
    if (token.isNotEmpty) {
      final parsed = int.tryParse(token);
      if (parsed == null || parsed < 0) {
        _a2aRpcError(req, id, -32602, 'pageToken tidak valid: $token');
        return;
      }
      offset = parsed;
    }

    String timestampOf(Map<String, dynamic> task) =>
        ((task['status'] as Map?)?['timestamp'])?.toString() ?? '';
    final all =
        _a2aTasks.values
            .where((t) => _a2aTaskOwners[t['id']?.toString()] == clientId)
            .where(
              (t) =>
                  contextId == null || t['contextId']?.toString() == contextId,
            )
            .where(
              (t) =>
                  status == null ||
                  ((t['status'] as Map?)?['state']?.toString() == status),
            )
            .toList()
          ..sort((a, b) {
            final byTime = timestampOf(b).compareTo(timestampOf(a));
            if (byTime != 0) return byTime;
            return (b['id']?.toString() ?? '').compareTo(
              a['id']?.toString() ?? '',
            );
          });

    if (offset > all.length) offset = all.length;
    final end = (offset + pageSize).clamp(offset, all.length);
    final page = all.sublist(offset, end).map((t) {
      final copy = Map<String, dynamic>.from(t);
      if (!includeArtifacts) copy.remove('artifacts');
      return copy;
    }).toList();

    _json(req, {
      'jsonrpc': '2.0',
      'id': id,
      'result': {
        'tasks': page,
        'nextPageToken': end < all.length ? end.toString() : '',
        'pageSize': pageSize,
        'totalSize': all.length,
      },
    });
  }

  /// `tasks/cancel` (A2A v1.0 §3.1.5, docs/27) — batalkan task in-flight;
  /// task terminal → -32002 TaskNotCancelable; tak dikenal → -32001
  /// TaskNotFound. State final `canceled` ditulis jalur eksekusi.
  Future<void> _a2aTasksCancel(
    HttpRequest req,
    Object? id,
    Object? params,
    String clientId,
  ) async {
    if (params is! Map<String, dynamic>) {
      _a2aRpcError(req, id, -32602, 'params harus object');
      return;
    }
    final taskId =
        params['id']?.toString() ?? params['taskId']?.toString() ?? '';
    if (taskId.isEmpty) {
      _a2aRpcError(req, id, -32602, 'params.id wajib string non-kosong');
      return;
    }
    // Isolasi per klien: task klien lain dilaporkan tak dikenal.
    if (_a2aTaskOwners[taskId] != clientId) {
      _a2aRpcError(req, id, -32001, 'Task not found: $taskId');
      return;
    }
    final cancel = _a2aActiveCancels.remove(taskId);
    if (cancel != null && !cancel.isCompleted) {
      cancel.complete();
      final task = _a2aTasks[taskId];
      _json(req, {
        'jsonrpc': '2.0',
        'id': id,
        'result': {
          'id': taskId,
          if (task != null) 'contextId': task['contextId'],
          'status': {'state': 'canceled', 'timestamp': _a2aIsoNow()},
        },
      });
      return;
    }
    final task = _a2aTasks[taskId];
    if (task == null) {
      _a2aRpcError(req, id, -32001, 'Task not found: $taskId');
      return;
    }
    final state = (task['status'] as Map?)?['state']?.toString() ?? '';
    _a2aRpcError(req, id, -32002, 'Task sudah terminal: $state');
  }

  /// `tasks/resubscribe` (A2A v1.0 §3.1.6, docs/27) — sambung ulang ke
  /// aliran SSE task `message/stream` yang masih berjalan: event pertama
  /// objek Task (state terkini), lalu event sampai terminal.
  /// Task non-streaming/terminal → -32004 UnsupportedOperation.
  Future<void> _a2aTasksResubscribe(
    HttpRequest req,
    Object? id,
    Object? params,
    String clientId,
  ) async {
    final acceptsSse = (req.headers.value('accept') ?? '').contains(
      'text/event-stream',
    );
    if (!acceptsSse) {
      _a2aRpcError(
        req,
        id,
        -32602,
        'tasks/resubscribe wajib header Accept: text/event-stream',
      );
      return;
    }
    if (params is! Map<String, dynamic>) {
      _a2aRpcError(req, id, -32602, 'params harus object');
      return;
    }
    final taskId =
        params['id']?.toString() ?? params['taskId']?.toString() ?? '';
    // Isolasi per klien: task klien lain dilaporkan tak dikenal.
    if (!_a2aTasks.containsKey(taskId) || _a2aTaskOwners[taskId] != clientId) {
      _a2aRpcError(req, id, -32001, 'Task not found: $taskId');
      return;
    }
    final controller = _a2aInflightEvents[taskId];
    if (controller == null || controller.isClosed || controller.hasListener) {
      final state =
          ((_a2aTasks[taskId]?['status']) as Map?)?['state']?.toString() ??
          'tidak dikenal';
      _a2aRpcError(
        req,
        id,
        -32004,
        'Task tidak sedang berjalan (state: $state); gunakan tasks/get',
      );
      return;
    }
    req.response.headers.contentType = ContentType(
      'text',
      'event-stream',
      charset: 'utf-8',
    );
    req.response.headers.set('cache-control', 'no-cache');
    void sse(Map<String, dynamic> task) {
      req.response.write(
        'data: ${jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': task})}\n\n',
      );
    }

    try {
      final task = _a2aTasks[taskId];
      if (task != null) sse(task);
      await for (final ev in controller.stream) {
        sse(ev);
        final evState = (ev['status'] as Map?)?['state']?.toString() ?? '';
        if ((ev['status'] as Map?)?['final'] == true ||
            _a2aTerminalStates.contains(evState)) {
          break;
        }
      }
      await req.response.close();
    } catch (_) {
      try {
        await req.response.close();
      } catch (_) {} // best-effort: klien bisa saja sudah putus
    }
  }

  void _a2aRemember(Map<String, dynamic> task, {String owner = 'default'}) {
    final taskId = task['id'] as String;
    _a2aTasks[taskId] = task;
    _a2aTaskOwners[taskId] = owner;
    while (_a2aTasks.length > _a2aMaxTasks) {
      final evicted = _a2aTasks.keys.first;
      _a2aTasks.remove(evicted);
      _a2aTaskOwners.remove(evicted);
    }
  }

  void _json(HttpRequest req, Object data) {
    try {
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(data));
      req.response.close();
    } catch (_) {
      // Fail-open (debug live 2026-12-17): encoding response yang ter-cache
      // latin-1 (mis. content-type text/* tanpa charset sebelumnya) membuat
      // write non-ASCII melempar — tanpa ini satu request mematikan daemon.
      // Fallback ASCII-murni agar aman di encoding apa pun.
      try {
        req.response.write(
          '{"ok":false,"code":"server",'
          '"error":"internal response encode error","retryable":true}',
        );
        req.response.close();
      } catch (_) {
        // best-effort — response sekunder sudah tidak bisa diselamatkan.
      }
    }
  }

  void broadcast(Map<String, dynamic> event) {
    final eventWithMetadata = <String, dynamic>{
      'event_id': ++_wsEventCounter,
      'schema_version': _wsSchemaVersion,
      ...event,
    };
    final payload = jsonEncode(eventWithMetadata);
    for (final ws in _wsClients.toList()) {
      try {
        ws.add(payload);
      } catch (_) {
        // best-effort: klien yang baru tertutup tidak boleh mematikan
        // broadcast ke klien lain maupun memicu unhandled async error.
        _wsClients.remove(ws);
      }
    }
  }

  /// Send a WebSocket event to a single connection with metadata (P2-6).
  void _sendWsEvent(WebSocket ws, Map<String, dynamic> event) {
    final eventWithMetadata = <String, dynamic>{
      'event_id': ++_wsEventCounter,
      'schema_version': _wsSchemaVersion,
      ...event,
    };
    try {
      ws.add(jsonEncode(eventWithMetadata));
    } catch (_) {
      // best-effort: sink tertutup — klien akan dibersihkan onDone/onError.
      _wsClients.remove(ws);
    }
  }

  /// Hermes-P5: progress live untuk POST `/v1/messages` via Server-Sent
  /// Events. Frame `chat.status`/`chat.toolStart`/`chat.tool`/`chat.delta`
  /// sama dengan jalur WS `/v1/stream`, lalu frame `text` (jawaban final)
  /// dan `done`. Klien tanpa stream tetap memakai jalur JSON sinkron.
  /// Jalur ini tidak memakai idempotency-key (respons streaming tidak dapat
  /// direplay dari cache). Pembatalan turn tetap via WS `{type: cancel}`.
  Future<void> _streamMessagesSse(HttpRequest req, InboundMessage m) async {
    final res = req.response;
    res.headers.set(
      HttpHeaders.contentTypeHeader,
      'text/event-stream; charset=utf-8',
    );
    res.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
    res.headers.set('X-Accel-Buffering', 'no');
    // dart:io: saat flush() masih berjalan sink "bound to a stream" — tulis
    // berikutnya yang dipanggil sinkron (typedef progress `void Function`)
    // akan melempar Bad state. Semua write+flush diantrekan dalam rantai
    // future yang berjalan berurutan; close() menunggu rantai selesai.
    Future<void> writeChain = Future.value();
    void sendFrame(Map<String, dynamic> frame) {
      writeChain = writeChain
          .then((_) {
            res.write('data: ${jsonEncode(frame)}\n\n');
            return res.flush();
          })
          .catchError((_) {});
    }

    Future<void> drainFrames() async {
      await writeChain;
    }

    sendFrame({
      'type': 'chat.status',
      'state': 'running',
      'session': m.sessionKey,
    });
    String answer;
    try {
      answer = await onMessageWithProgress!(m, sendFrame);
    } on ApiRequestException catch (e) {
      sendFrame({'type': 'error', 'message': e.message, 'code': e.code});
      await drainFrames();
      await res.close().catchError((_) {});
      return;
    } catch (e) {
      sendFrame({'type': 'error', 'message': e.toString()});
      await drainFrames();
      await res.close().catchError((_) {});
      return;
    }
    sendFrame({'type': 'text', 'text': answer});
    sendFrame({'type': 'done', 'session': m.sessionKey});
    await drainFrames();
    await res.close().catchError((_) {});
  }
}

/// Set role RBAC yang valid untuk API key.
const Set<String> validApiRoles = {'viewer', 'operator', 'admin'};

/// Parse spec `TIKO_API_KEYS` menjadi map key → role.
///
/// Format: `key:role[;key2:role2...]` (spasi di trim). Role tidak dikenal →
/// key diabaikan (fail-closed); key kosong/role kosong juga diabaikan.
Map<String, String> parseApiKeysSpec(String spec) {
  final out = <String, String>{};
  for (final raw in spec.split(';')) {
    final entry = raw.trim();
    if (entry.isEmpty) continue;
    final parts = entry.split(':');
    if (parts.length < 2) continue;
    final key = parts[0].trim();
    // Format `key:role` atau `key:role:client` (segmen ketiga = id klien
    // A2A, dipakai [parseApiClientIds]) — keduanya diterima di sini.
    final role = parts[1].trim().toLowerCase();
    if (key.isEmpty || !validApiRoles.contains(role)) continue;
    out[key] = role;
  }
  return out;
}

/// Parse segmen identitas klien opsional dari spesifikasi API key
/// (`key:role:client;key2:role2`). Return key → client id; key tanpa
/// segmen ketiga tidak masuk hasil (id-nya diturunkan saat resolve).
Map<String, String> parseApiClientIds(String spec) {
  final out = <String, String>{};
  for (final raw in spec.split(';')) {
    final entry = raw.trim();
    if (entry.isEmpty) continue;
    final parts = entry.split(':');
    if (parts.length < 3) continue;
    final key = parts[0].trim();
    final role = parts[1].trim().toLowerCase();
    final clientId = parts.sublist(2).join(':').trim();
    if (key.isEmpty || !validApiRoles.contains(role) || clientId.isEmpty) {
      continue;
    }
    out[key] = clientId;
  }
  return out;
}
