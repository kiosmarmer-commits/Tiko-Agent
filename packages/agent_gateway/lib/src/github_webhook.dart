// Adapter webhook GitHub (docs/05 §3d) — route `/webhooks/github`.
// Verifikasi `x-hub-signature-256: sha256=<hex>` (HMAC-SHA256 atas raw
// body dengan webhook secret, constant-time — fail-closed), lalu payload
// JSON GitHub → pesan terstruktur ringkas (channel `webhook`) ke sesi
// agent via [onMessage], dan/atau emit `github.webhook.<event>` ke event
// bus. Event `ping` dijawab 200 tanpa delivering. Never-raises.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

import 'webhook_signature.dart';
import 'webhook_body.dart';

/// Adapter webhook GitHub. [secret] wajib (≥16 karakter) — tanpa secret
/// endpoint menolak semua delivery (403). [onMessage] mengirim pesan ke
/// pipeline agent; [emit] menerbitkan event bebas-konten ke event bus.
class GitHubWebhookAdapter {
  GitHubWebhookAdapter({
    required String secret,
    this.onMessage,
    this.emit,
    this.sessionKey = 'github',
  }) : secret = secret.trim() {
    if (this.secret.length < 16) {
      throw ArgumentError('secret webhook GitHub wajib >= 16 karakter');
    }
  }

  final String secret;
  final Future<void> Function(InboundMessage message)? onMessage;
  final void Function(String type, Map<String, dynamic> data)? emit;
  final String sessionKey;

  static const maxBodyBytes = 256 * 1024;
  final _replay = ReplayGuard();

  /// Tangani delivery GitHub. Selalu menutup response.
  Future<void> handle(HttpRequest req) async {
    void respond(int status, Map<String, dynamic> body) {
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

    if (req.method != 'POST') {
      respond(405, {'ok': false, 'error': 'wajib POST'});
      return;
    }
    final signature = req.headers.value('x-hub-signature-256') ?? '';
    if (signature.isEmpty) {
      respond(401, {'ok': false, 'error': 'signature tidak ada'});
      return;
    }
    late final String raw;
    try {
      raw = await readBoundedWebhookBody(req, maxBytes: maxBodyBytes);
    } on WebhookBodyTooLargeException {
      respond(413, {'ok': false, 'error': 'body terlalu besar'});
      return;
    } on WebhookBodyTimeoutException {
      respond(408, {'ok': false, 'error': 'batas waktu membaca body terlampaui'});
      return;
    } on FormatException {
      respond(400, {'ok': false, 'error': 'body bukan UTF-8 valid'});
      return;
    }
    if (!WebhookSignature.verifyMeta(
      rawBody: raw,
      headerValue: signature,
      appSecret: secret,
    )) {
      respond(401, {'ok': false, 'error': 'signature tidak valid'});
      return;
    }
    Map<String, dynamic> payload;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        respond(400, {'ok': false, 'error': 'payload wajib objek JSON'});
        return;
      }
      payload = decoded;
    } catch (_) {
      respond(400, {'ok': false, 'error': 'payload bukan JSON valid'});
      return;
    }

    if (!_replay.claim(signature)) {
      respond(200, {'ok': true, 'duplicate': true});
      return;
    }
    final event = req.headers.value('x-github-event') ?? 'unknown';
    final action = payload['action']?.toString() ?? '';
    if (event == 'ping') {
      respond(200, {'ok': true, 'event': 'ping'});
      return;
    }

    final text = _summary(event, action, payload);
    final repo = payload['repository'] is Map<String, dynamic>
        ? (payload['repository'] as Map<String, dynamic>)['full_name']
        : null;
    emit?.call('github.webhook.$event', {
      'event': event,
      if (action.isNotEmpty) 'action': action,
      if (repo != null) 'repo': repo,
    });
    final handler = onMessage;
    if (handler == null) {
      respond(200, {'ok': true, 'event': event, 'delivered': false});
      return;
    }
    try {
      await handler(InboundMessage(
        channel: 'webhook',
        userKey: 'github',
        sessionKey: sessionKey,
        text: text,
        meta: {
          'webhook_id': 'github',
          'github_event': event,
          if (action.isNotEmpty) 'github_action': action,
        },
      ));
      respond(200, {'ok': true, 'event': event, 'delivered': true});
    } catch (e) {
      _replay.release(signature); // gagal: kiriman ulang boleh
      respond(500, {'ok': false, 'error': 'dispatch gagal: $e'});
    }
  }

  /// Ringkasan deterministik per event populer; event tak dikenal tetap
  /// diantar dengan ringkasan generik (tidak pernah dibuang diam-diam).
  String _summary(String event, String action, Map<String, dynamic> p) {
    final repo = p['repository'] is Map<String, dynamic>
        ? (p['repository'] as Map<String, dynamic>)['full_name']?.toString() ?? ''
        : '';
    final sender = p['sender'] is Map<String, dynamic>
        ? (p['sender'] as Map<String, dynamic>)['login']?.toString() ?? ''
        : '';
    switch (event) {
      case 'push':
        final commits = p['commits'] is List ? p['commits'] as List : const [];
        final head = p['head_commit'] is Map<String, dynamic>
            ? (p['head_commit'] as Map<String, dynamic>)['message']?.toString() ?? ''
            : '';
        final first = head.split('\n').first;
        return '[github] push $repo oleh $sender: ${commits.length} commit'
            '${first.isEmpty ? '' : ' — ${_clip(first, 120)}'}';
      case 'pull_request':
        final pr = p['pull_request'] is Map<String, dynamic>
            ? p['pull_request'] as Map<String, dynamic>
            : const <String, dynamic>{};
        return '[github] PR $action $repo#${pr['number'] ?? '?'} '
            '"${_clip(pr['title']?.toString() ?? '', 100)}" oleh $sender'
            '${pr['html_url'] == null ? '' : ' ${pr['html_url']}'}';
      case 'issues':
        final issue = p['issue'] is Map<String, dynamic>
            ? p['issue'] as Map<String, dynamic>
            : const <String, dynamic>{};
        return '[github] issue $action $repo#${issue['number'] ?? '?'} '
            '"${_clip(issue['title']?.toString() ?? '', 100)}" oleh $sender'
            '${issue['html_url'] == null ? '' : ' ${issue['html_url']}'}';
      case 'issue_comment':
      case 'pull_request_review_comment':
        final issue = p['issue'] is Map<String, dynamic>
            ? p['issue'] as Map<String, dynamic>
            : const <String, dynamic>{};
        final comment = p['comment'] is Map<String, dynamic>
            ? p['comment'] as Map<String, dynamic>
            : const <String, dynamic>{};
        return '[github] komentar $action $repo#${issue['number'] ?? '?'} '
            'oleh $sender: ${_clip(comment['body']?.toString() ?? '', 200)}';
      case 'star':
        return '[github] star $action $repo oleh $sender'
            '${p['stargazers_count'] == null ? '' : ' (total ${p['stargazers_count']})'}';
      case 'workflow_run':
        final run = p['workflow_run'] is Map<String, dynamic>
            ? p['workflow_run'] as Map<String, dynamic>
            : const <String, dynamic>{};
        return '[github] CI $action $repo: '
            '${run['name'] ?? '?'} → ${run['conclusion'] ?? run['status'] ?? '?'}';
      default:
        return '[github] $event${action.isEmpty ? '' : ' $action'} $repo oleh $sender';
    }
  }

  static String _clip(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max - 1)}…';
}
