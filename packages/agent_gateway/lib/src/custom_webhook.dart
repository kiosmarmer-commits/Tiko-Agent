// Webhook inbound universal (docs/05 §3c) — route `/webhooks/custom/{id}`.
// Endpoint generik untuk layanan eksternal non-platform (GitHub, GitLab,
// Stripe, monitoring, IoT): payload JSON arbitrer → tiga mode routing
// (session = injeksi pesan ke sesi agent, job = trigger job terjadwal,
// event = emit ke event bus). Auth fail-closed: HMAC-SHA256
// `x-tiko-signature: sha256=<hex>` ATAU secret mentah di header
// `x-webhook-secret` — perbandingan constant-time. Konfigurasi tersimpan
// di `$dataDir/webhooks_in.json` (secret per endpoint, sama pola dengan
// api.token — file di dalam dataDir, bukan env).

import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

import 'webhook_signature.dart';
import 'webhook_body.dart';

/// Konfigurasi satu endpoint webhook custom.
class CustomWebhookConfig {
  const CustomWebhookConfig({
    required this.id,
    required this.secret,
    this.mode = 'session',
    this.target = '',
  });

  /// Slug path segment: `[A-Za-z0-9_-]{1,64}`.
  final String id;

  /// Secret verifikasi (HMAC key atau header `x-webhook-secret`).
  final String secret;

  /// 'session' | 'job' | 'event'.
  final String mode;

  /// session = sessionKey tujuan (kosong → `webhook:<id>`);
  /// job = id job; event = suffix tipe event (kosong → id).
  final String target;

  bool get valid =>
      RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(id) && secret.length >= 16;

  Map<String, dynamic> toJson() => {
        'id': id,
        'secret': secret,
        'mode': mode,
        if (target.isNotEmpty) 'target': target,
      };

  static CustomWebhookConfig fromJson(Map<String, dynamic> json) =>
      CustomWebhookConfig(
        id: json['id']?.toString() ?? '',
        secret: json['secret']?.toString() ?? '',
        mode: json['mode']?.toString() ?? 'session',
        target: json['target']?.toString() ?? '',
      );
}

/// Registry endpoint webhook custom. Callback diinjeksi host (agentd):
/// [onMessage] meneruskan pesan ke pipeline agent, [jobTrigger] menjalankan
/// job (run-now), [emit] menerbitkan event ke event bus. Never-raises.
class CustomWebhookRegistry {
  CustomWebhookRegistry({
    required this.path,
    this.onMessage,
    this.jobTrigger,
    this.emit,
  });

  /// Path file konfigurasi: `$dataDir/webhooks_in.json`.
  final String path;

  final Future<void> Function(InboundMessage message)? onMessage;
  final Future<bool> Function(String jobId)? jobTrigger;
  final void Function(String type, Map<String, dynamic> data)? emit;

  static const maxBodyBytes = 256 * 1024;
  final _replay = ReplayGuard();
  static const maxTextChars = 16000;

  /// Muat konfigurasi (fail-soft): file hilang/korup → kosong; entri tidak
  /// valid (id/secret/mode) dilewati dengan catatan via [onIssue].
  List<CustomWebhookConfig> load({void Function(String issue)? onIssue}) {
    final file = File(path);
    if (!file.existsSync()) return const [];
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      final raw = decoded is Map<String, dynamic>
          ? decoded['webhooks']
          : (decoded is List ? decoded : null);
      if (raw is! List) return const [];
      final out = <CustomWebhookConfig>[];
      for (final e in raw) {
        if (e is! Map<String, dynamic>) continue;
        final cfg = CustomWebhookConfig.fromJson(e);
        if (!cfg.valid) {
          onIssue?.call(
            'webhooks_in: entri dilewati (id/secret tidak valid: '
            '"${cfg.id.isEmpty ? '<kosong>' : cfg.id}")',
          );
          continue;
        }
        if (cfg.mode != 'session' && cfg.mode != 'job' && cfg.mode != 'event') {
          onIssue?.call(
              'webhooks_in: entri "${cfg.id}" dilewati (mode tidak dikenal)');
          continue;
        }
        out.add(cfg);
      }
      return out;
    } catch (e) {
      onIssue?.call('webhooks_in: konfigurasi korup ($e)');
      return const [];
    }
  }

  /// Tangani `POST /webhooks/custom/{id}`. Selalu menutup response.
  Future<void> handle(HttpRequest req, String id) async {
    final cfg = load().where((c) => c.id == id).firstOrNull;
    if (cfg == null) {
      _json(req, 404, {'ok': false, 'error': 'webhook tidak dikenal'});
      return;
    }
    if (req.method != 'POST') {
      _json(req, 405, {'ok': false, 'error': 'wajib POST'});
      return;
    }
    late final String raw;
    try {
      raw = await readBoundedWebhookBody(req, maxBytes: maxBodyBytes);
    } on WebhookBodyTooLargeException {
      _json(req, 413, {'ok': false, 'error': 'body terlalu besar'});
      return;
    } on WebhookBodyTimeoutException {
      _json(req, 408, {'ok': false, 'error': 'batas waktu membaca body terlampaui'});
      return;
    } on FormatException {
      _json(req, 400, {'ok': false, 'error': 'body bukan UTF-8 valid'});
      return;
    }

    // Auth fail-closed: HMAC-SHA256 atas raw body ATAU secret mentah
    // (constant-time; secret mentah dibandingkan langsung).
    final sig = req.headers.value('x-tiko-signature') ?? '';
    final plain = req.headers.value('x-webhook-secret') ?? '';
    final hmacOk = sig.isNotEmpty &&
        WebhookSignature.verifyMeta(
          rawBody: raw,
          headerValue: sig,
          appSecret: cfg.secret,
        );
    final plainOk = plain.isNotEmpty && _constantTimeEquals(plain, cfg.secret);
    if (!hmacOk && !plainOk) {
      _json(req, 401, {'ok': false, 'error': 'verifikasi gagal'});
      return;
    }

    Map<String, dynamic> payload;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        _json(req, 400, {'ok': false, 'error': 'payload wajib objek JSON'});
        return;
      }
      payload = decoded;
    } catch (_) {
      _json(req, 400, {'ok': false, 'error': 'payload bukan JSON valid'});
      return;
    }

    final replayKey = hmacOk ? '$id:$sig' : null;
    if (replayKey != null && !_replay.claim(replayKey)) {
      _json(req, 200, {'ok': true, 'duplicate': true});
      return;
    }
    try {
      switch (cfg.mode) {
        case 'session':
          final delivered = await _dispatchSession(cfg, payload);
          _json(req, delivered ? 200 : 503, {
            'ok': delivered,
            'mode': 'session',
            if (!delivered) 'error': 'handler pesan tidak tersedia',
          });
          return;
        case 'job':
          final trigger = jobTrigger;
          if (trigger == null || cfg.target.isEmpty) {
            _json(req, 503, {
              'ok': false,
              'error': 'trigger job tidak tersedia atau target kosong',
            });
            return;
          }
          final ok = await trigger(cfg.target);
          _json(req, ok ? 200 : 404, {
            'ok': ok,
            'mode': 'job',
            if (!ok) 'error': 'job tidak ditemukan',
          });
          return;
        case 'event':
        default:
          final type =
              'webhook.custom.${cfg.target.isEmpty ? cfg.id : cfg.target}';
          emit?.call(type, {'webhook_id': cfg.id, 'payload': payload});
          _json(req, 200, {'ok': true, 'mode': 'event', 'event': type});
          return;
      }
    } catch (e) {
      _json(req, 500, {'ok': false, 'error': 'dispatch gagal: $e'});
    } finally {
      if (replayKey != null && req.response.statusCode != 200) {
        _replay.release(replayKey);
      }
    }
  }

  Future<bool> _dispatchSession(
    CustomWebhookConfig cfg,
    Map<String, dynamic> payload,
  ) async {
    final handler = onMessage;
    if (handler == null) return false;
    var text = (payload['text'] ?? payload['message'])?.toString() ?? '';
    if (text.trim().isEmpty) text = jsonEncode(payload);
    if (text.length > maxTextChars) text = text.substring(0, maxTextChars);
    final sessionKey = cfg.target.isEmpty ? 'webhook:${cfg.id}' : cfg.target;
    final user = payload['user']?.toString() ?? '';
    await handler(InboundMessage(
      channel: 'webhook',
      userKey: user.isNotEmpty ? user : 'webhook:${cfg.id}',
      sessionKey: sessionKey,
      text: text,
      meta: {'webhook_id': cfg.id},
    ));
    return true;
  }

  static bool _constantTimeEquals(String expected, String actual) {
    final left = utf8.encode(expected);
    final right = utf8.encode(actual);
    var diff = left.length ^ right.length;
    final longest = left.length >= right.length ? left : right;
    final shortest = left.length >= right.length ? right : left;
    for (var i = 0; i < longest.length; i++) {
      final other = i < shortest.length ? shortest[i] : 0;
      diff |= longest[i] ^ other;
    }
    return diff == 0;
  }

  void _json(HttpRequest req, int status, Map<String, dynamic> body) {
    try {
      req.response.statusCode = status;
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(body));
    } catch (_) {
      // best-effort: klien mungkin sudah terputus
    } finally {
      req.response.close();
    }
  }
}
