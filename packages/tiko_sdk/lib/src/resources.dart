import 'tiko_client.dart';

/// Fasad endpoint sistem: health, status, capabilities, doctor.
class TikoSystem {
  TikoSystem(this._c);

  final TikoClient _c;

  /// `GET /health` — ping tanpa detail (untuk readiness probe).
  Future<Map<String, dynamic>> health() => _c.get('/health');

  /// `GET /v1/status` — status ringkas agent.
  Future<Map<String, dynamic>> status() => _c.get('/v1/status');

  /// `GET /v1/capabilities` — kapabilitas yang diekspos server.
  Future<Map<String, dynamic>> capabilities() => _c.get('/v1/capabilities');

  /// `GET /v1/doctor` — hasil diagnosa konfigurasi.
  Future<Map<String, dynamic>> doctor() => _c.get('/v1/doctor');

  /// `GET /.well-known/agent-card.json` — kartu agen (A2A).
  Future<Map<String, dynamic>> agentCard() =>
      _c.get('/.well-known/agent-card.json');
}

/// Fasad manajemen sesi.
class TikoSessions {
  TikoSessions(this._c);

  final TikoClient _c;

  /// `GET /v1/sessions` — semua sesi.
  Future<List<Map<String, dynamic>>> list() async {
    final res = await _c.get('/v1/sessions');
    return _mapList(res['sessions']);
  }

  /// `GET /v1/sessions/search?q=...` — pencarian teks sesi.
  Future<List<Map<String, dynamic>>> search(String query, {int limit = 20}) async {
    final res = await _c.get(
      '/v1/sessions/search',
      query: {'q': query, 'limit': '$limit'},
    );
    return _mapList(res['hits']);
  }

  /// `GET /v1/sessions/{id}` — detail satu sesi.
  Future<Map<String, dynamic>> get(String id) => _c.get('/v1/sessions/$id');

  /// `PATCH /v1/sessions/{id}` — ubah metadata sesi.
  Future<Map<String, dynamic>> update(String id, Map<String, dynamic> patch) =>
      _c.patch('/v1/sessions/$id', patch);

  /// `DELETE /v1/sessions/{id}` — hapus satu sesi.
  Future<Map<String, dynamic>> remove(String id) =>
      _c.delete('/v1/sessions/$id');

  /// `POST /v1/sessions/delete-bulk` — hapus banyak sesi sekaligus.
  ///
  /// Operasi destruktif, jadi selalu memakai [idempotencyKey] agar aman
  /// terhadap retry jaringan.
  Future<Map<String, dynamic>> deleteBulk(
    List<String> ids, {
    String? idempotencyKey,
  }) =>
      _c.post(
        '/v1/sessions/delete-bulk',
        {'ids': ids},
        idempotencyKey: idempotencyKey ?? _generatedKey('sessions-delete-bulk'),
      );

  String _generatedKey(String scope) =>
      '$scope-${DateTime.now().microsecondsSinceEpoch}';
}

/// Fasad pengiriman pesan (jalur utama interaksi dengan agent).
class TikoMessages {
  TikoMessages(this._c);

  final TikoClient _c;

  /// `POST /v1/messages` — kirim pesan teks dan tunggu jawaban final.
  ///
  /// [idempotencyKey] disarankan diisi (mis. UUID dari pemanggil) agar
  /// retry jaringan tidak menyebabkan pesan terkirim dua kali. Tanpa key,
  /// server menjawab sinkron; dengan key, server meng-cache hasil dan
  /// menandai replay lewat field `idempotent_replay`.
  Future<Map<String, dynamic>> send(
    String text, {
    String sessionKey = 'sdk:default',
    String userKey = 'sdk',
    List<Map<String, dynamic>>? attachments,
    String? idempotencyKey,
  }) =>
      _c.post(
        '/v1/messages',
        {
          'text': text,
          'session_key': sessionKey,
          'user_key': userKey,
          if (attachments != null) 'attachments': attachments,
        },
        idempotencyKey: idempotencyKey,
      );
}

/// Fasad endpoint kompatibel OpenAI.
class TikoChat {
  TikoChat(this._c);

  final TikoClient _c;

  /// `POST /v1/chat/completions` — bentuk request/response sama dengan
  /// OpenAI Chat Completions, sehingga kode yang sudah bicara format
  /// OpenAI bisa dipindah ke Tiko tanpa rewrite.
  Future<Map<String, dynamic>> completions(Map<String, dynamic> body) =>
      _c.postRaw('/v1/chat/completions', body);
}

/// Fasad memori jangka panjang (RAG).
class TikoMemories {
  TikoMemories(this._c);

  final TikoClient _c;

  /// `GET /v1/memories` — daftar entri memori.
  Future<List<Map<String, dynamic>>> list() async {
    final res = await _c.get('/v1/memories');
    return _mapList(res['memories'] ?? res['items'] ?? const <dynamic>[]);
  }

  /// `DELETE /v1/memories/{id}` — hapus satu entri memori.
  Future<Map<String, dynamic>> remove(String id) => _c.delete('/v1/memories/$id');
}

/// Fasad skill.
class TikoSkills {
  TikoSkills(this._c);

  final TikoClient _c;

  /// `GET /v1/skills` — daftar skill.
  Future<List<Map<String, dynamic>>> list() async {
    final res = await _c.get('/v1/skills');
    return _mapList(res['skills']);
  }

  /// `GET /v1/skills/{slug}` — detail skill.
  Future<Map<String, dynamic>> get(String slug) => _c.get('/v1/skills/$slug');

  /// `GET /v1/skills/{slug}/history` — riwayat versi skill.
  Future<Map<String, dynamic>> history(String slug) =>
      _c.get('/v1/skills/$slug/history');

  /// `GET /v1/skills/{slug}/metrics` — metrik penggunaan skill.
  Future<Map<String, dynamic>> metrics(String slug) =>
      _c.get('/v1/skills/$slug/metrics');

  /// `POST /v1/skills/{slug}/feedback` — kirim umpan balik pengguna.
  Future<Map<String, dynamic>> feedback(String slug, Map<String, dynamic> body) =>
      _c.post('/v1/skills/$slug/feedback', body);

  /// `POST /v1/skills/{slug}/approve` — setujui versi skill.
  Future<Map<String, dynamic>> approve(String slug, Map<String, dynamic> body) =>
      _c.post('/v1/skills/$slug/approve', body);

  /// `POST /v1/skills/{slug}/rollback` — kembalikan ke versi sebelumnya.
  Future<Map<String, dynamic>> rollback(String slug, Map<String, dynamic> body) =>
      _c.post('/v1/skills/$slug/rollback', body);

  /// `POST /v1/skills/{slug}/evaluate` — evaluasi skill.
  Future<Map<String, dynamic>> evaluate(String slug, Map<String, dynamic> body) =>
      _c.post('/v1/skills/$slug/evaluate', body);

  /// `POST /v1/skills/{slug}/tools` — ubah daftar tool yang dipakai skill.
  Future<Map<String, dynamic>> updateTools(
    String slug,
    Map<String, dynamic> body,
  ) =>
      _c.post('/v1/skills/$slug/tools', body);
}

/// Fasad approval gate (tool berisiko).
class TikoApprovals {
  TikoApprovals(this._c);

  final TikoClient _c;

  /// `GET /v1/approvals` — daftar permintaan approval menunggu keputusan.
  Future<List<Map<String, dynamic>>> list() async {
    final res = await _c.get('/v1/approvals');
    return _mapList(res['approvals']);
  }

  /// `POST /v1/approvals/{id}` — putuskan permintaan (approve/reject).
  ///
  /// [actor] opsional untuk audit trail di sisi server.
  Future<Map<String, dynamic>> decide(
    String id, {
    required bool approve,
    String? actor,
  }) =>
      _c.post(
        '/v1/approvals/$id',
        {'approve': approve, if (actor != null) 'actor': actor},
      );
}

/// Fasad plan gate (P2).
class TikoPlans {
  TikoPlans(this._c);

  final TikoClient _c;

  /// `GET /v1/plans` — daftar rencana, opsional filter per sesi.
  Future<List<Map<String, dynamic>>> list({String? sessionId}) async {
    final res = await _c.get(
      '/v1/plans',
      query: sessionId == null ? null : {'session_id': sessionId},
    );
    return _mapList(res['plans']);
  }

  /// `POST /v1/plans/{id}` — putuskan rencana (approve/reject).
  Future<Map<String, dynamic>> decide(
    String id, {
    required bool approve,
    String? actor,
    String? reason,
  }) =>
      _c.post(
        '/v1/plans/$id',
        {
          'approve': approve,
          if (actor != null) 'actor': actor,
          if (reason != null) 'reason': reason,
        },
      );
}

/// Fasad tim multi-agent.
class TikoTeams {
  TikoTeams(this._c);

  final TikoClient _c;

  /// `GET /v1/teams` — daftar tim.
  Future<List<Map<String, dynamic>>> list() async {
    final res = await _c.get('/v1/teams');
    return _mapList(res['teams']);
  }

  /// `POST /v1/teams/run` — jalankan sebuah tim.
  Future<Map<String, dynamic>> run(Map<String, dynamic> body) =>
      _c.post('/v1/teams/run', body);

  /// `GET /v1/teams/runs` — daftar run tim.
  Future<Map<String, dynamic>> runs() => _c.get('/v1/teams/runs');

  /// `GET /v1/teams/runs/live` — run yang sedang berjalan.
  Future<Map<String, dynamic>> runsLive() => _c.get('/v1/teams/runs/live');

  /// `POST /v1/teams/runs/cancel` — batalkan run.
  Future<Map<String, dynamic>> cancel(Map<String, dynamic> body) =>
      _c.post('/v1/teams/runs/cancel', body);

  /// `GET /v1/swarm/snapshot` — snapshot papan swarm.
  Future<Map<String, dynamic>> swarmSnapshot() => _c.get('/v1/swarm/snapshot');

  /// Snapshot satu run swarm (filter klien-side); null bila tidak ada.
  /// Progres live per-node (`current_tool`/`current_phase`, docs/48) ikut
  /// tersedia di sini; event real-time `team.node_progress` mengalir lewat
  /// [TikoStream.events].
  Future<Map<String, dynamic>?> swarmRun(String runId) async {
    final snapshot = await swarmSnapshot();
    final runs = snapshot['runs'];
    if (runs is List) {
      for (final r in runs) {
        if (r is Map<String, dynamic> && r['run_id'] == runId) return r;
      }
    }
    return null;
  }
}

/// Fasad misi/autopilot.
class TikoMission {
  TikoMission(this._c);

  final TikoClient _c;

  /// `POST /v1/mission/execute` — jalankan misi.
  Future<Map<String, dynamic>> execute(Map<String, dynamic> body) =>
      _c.post('/v1/mission/execute', body);

  /// `POST /v1/mission/scan` — pindai peluang/antrian misi.
  Future<Map<String, dynamic>> scan(Map<String, dynamic> body) =>
      _c.post('/v1/mission/scan', body);

  /// `GET /v1/mission/autopilot` — status autopilot.
  Future<Map<String, dynamic>> autopilot() => _c.get('/v1/mission/autopilot');

  /// `POST /v1/mission/autopilot/pause` — jeda autopilot.
  Future<Map<String, dynamic>> pause() =>
      _c.post('/v1/mission/autopilot/pause', const {});

  /// `POST /v1/mission/autopilot/resume` — lanjutkan autopilot.
  Future<Map<String, dynamic>> resume() =>
      _c.post('/v1/mission/autopilot/resume', const {});

  /// `GET /v1/mission/retention` — pengaturan retensi misi.
  Future<Map<String, dynamic>> retention() => _c.get('/v1/mission/retention');

  /// `POST /v1/mission/retention/reset` — reset retensi misi.
  Future<Map<String, dynamic>> resetRetention() =>
      _c.post('/v1/mission/retention/reset', const {});
}

/// Fasad log operasional.
class TikoLogs {
  TikoLogs(this._c);

  final TikoClient _c;

  /// `GET /v1/logs` — daftar log.
  Future<Map<String, dynamic>> list() => _c.get('/v1/logs');

  /// `GET /v1/logs/{id}` — detail satu log.
  Future<Map<String, dynamic>> get(String id) => _c.get('/v1/logs/$id');
}

/// Fasad A2UI surfaces.
class TikoSurfaces {
  TikoSurfaces(this._c);

  final TikoClient _c;

  /// `GET /v1/surfaces` — daftar surface UI generatif.
  Future<Map<String, dynamic>> list({String? sessionKey}) => _c.get(
        '/v1/surfaces',
        query: sessionKey == null ? null : {'session_key': sessionKey},
      );

  /// `GET /v1/surfaces/catalogs` — katalog komponen surface.
  Future<Map<String, dynamic>> catalogs() => _c.get('/v1/surfaces/catalogs');

  /// `POST /v1/ui/actions` — jalankan aksi pada surface.
  Future<Map<String, dynamic>> action(Map<String, dynamic> body) =>
      _c.post('/v1/ui/actions', body);
}

/// Fasad provider model.
class TikoProviders {
  TikoProviders(this._c);

  final TikoClient _c;

  /// `GET /v1/providers` — daftar provider model.
  Future<Map<String, dynamic>> list() => _c.get('/v1/providers');

  /// `GET /v1/providers/presets` — preset provider siap pakai.
  Future<Map<String, dynamic>> presets() => _c.get('/v1/providers/presets');

  /// `POST /v1/providers/test` — uji koneksi ke sebuah provider.
  Future<Map<String, dynamic>> test(Map<String, dynamic> body) =>
      _c.post('/v1/providers/test', body);

  /// `GET /v1/providers/config` — konfigurasi provider aktif.
  Future<Map<String, dynamic>> config() => _c.get('/v1/providers/config');

  /// `POST /v1/providers/config/reload` — muat ulang konfigurasi.
  Future<Map<String, dynamic>> reloadConfig() =>
      _c.post('/v1/providers/config/reload', const {});

  /// `GET /v1/providers/<id>/models` — discovery model live untuk provider
  /// terkonfigurasi (cache 15 menit di daemon; hasil gagal tidak di-cache).
  Future<Map<String, dynamic>> models(String providerId) =>
      _c.get('/v1/providers/${Uri.encodeComponent(providerId)}/models');

  /// `POST /v1/providers/session` — pin provider (dan opsional model hasil
  /// discovery) untuk satu sesi. Body: `session_id`, `provider`, `model?`.
  Future<Map<String, dynamic>> setSession(Map<String, dynamic> body) =>
      _c.post('/v1/providers/session', body);
}

/// Fasad MCP: config server lokal + marketplace registry (read-only).
class TikoMcp {
  TikoMcp(this._c);

  final TikoClient _c;

  /// `GET /v1/mcp/config` — snapshot config server MCP.
  Future<Map<String, dynamic>> config() => _c.get('/v1/mcp/config');

  /// `POST /v1/mcp/config` — pasang/update satu server MCP (jalur audit
  /// resmi; marketplace GUI memakai endpoint ini setelah preview).
  Future<Map<String, dynamic>> upsert(Map<String, dynamic> body) =>
      _c.post('/v1/mcp/config', body);

  /// `DELETE /v1/mcp/config/<id>` — hapus server MCP.
  Future<Map<String, dynamic>> delete(String id) =>
      _c.delete('/v1/mcp/config/${Uri.encodeComponent(id)}');

  /// `GET /v1/mcp/registry/search?q=` — cari server di MCP Registry resmi
  /// (read-only). `name` mengambil detail satu server.
  Future<Map<String, dynamic>> registrySearch(
    String query, {
    int limit = 10,
    String? name,
  }) async {
    final qp = <String, String>{
      'q': query,
      'limit': '$limit',
      if (name != null) 'name': name,
    };
    return _c.get('/v1/mcp/registry/search?'
        '${Uri(queryParameters: qp).query}');
  }

  /// `POST /v1/mcp/registry/preview` — snippet config siap-tempel untuk satu
  /// server registry. Body: `name`, `allow` (non-empty), `risk?`, `enabled?`.
  /// Pemasangan tetap lewat [upsert] setelah operator review.
  Future<Map<String, dynamic>> registryPreview(Map<String, dynamic> body) =>
      _c.post('/v1/mcp/registry/preview', body);
}

/// Fasad voice (fase 55 — TTS).
class TikoVoice {
  TikoVoice(this._c);

  final TikoClient _c;

  /// `GET /v1/voice/tts/providers` — katalog provider TTS + yang aktif.
  Future<Map<String, dynamic>> ttsProviders() =>
      _c.get('/v1/voice/tts/providers');

  /// `POST /v1/voice/tts` — sintesis teks → audio base64.
  /// Body: `text`, `voice?`, `model?`. Respons: `audio_base64`, `bytes`,
  /// `format`. Voice off di daemon → `ApiException` 501.
  Future<Map<String, dynamic>> tts(
    String text, {
    String? voice,
    String? model,
  }) =>
      _c.post('/v1/voice/tts', {
        'text': text,
        if (voice != null) 'voice': voice,
        if (model != null) 'model': model,
      });
}

/// Fasad bot/connector.
class TikoBots {
  TikoBots(this._c);

  final TikoClient _c;

  /// `GET /v1/bots` — daftar bot.
  Future<List<Map<String, dynamic>>> list() async {
    final res = await _c.get('/v1/bots');
    return _mapList(res['bots']);
  }

  /// `POST /v1/bots` — daftarkan bot baru.
  Future<Map<String, dynamic>> create(Map<String, dynamic> body) =>
      _c.post('/v1/bots', body);

  /// `GET /v1/bots/bindings` — daftar binding bot↔sesi.
  Future<Map<String, dynamic>> bindings() => _c.get('/v1/bots/bindings');
}

List<Map<String, dynamic>> _mapList(Object? raw) {
  if (raw is! List) return const <Map<String, dynamic>>[];
  return [
    for (final item in raw)
      if (item is Map) Map<String, dynamic>.from(item),
  ];
}
