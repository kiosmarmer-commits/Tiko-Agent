import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

/// Hermes Cloud connector tool (plugin Hermes-parity): deployment SaaS.
///
/// Connector REST generik ke instance Hermes Cloud milik host:
/// - `status`: GET  `{baseUrl}/v1/deployments/{deploymentId}`
/// - `deploy`: POST `{baseUrl}/v1/deployments` body `{ref, image?}`
/// - `logs`:   GET  `{baseUrl}/v1/deployments/{deploymentId}/logs`
///
/// KONFIGURASI WAJIB (fail-closed, TANPA default): base URL dari env
/// `TIKO_HERMES_CLOUD_URL` (atau param [baseUrl]) dan token dari env
/// `HERMES_CLOUD_TOKEN` (atau param [token]). Bila salah satu kosong,
/// semua action dikembalikan sebagai error — tool ini tidak pernah
/// menebak-nebak endpoint produksi.
class HermesCloudTool implements Tool {
  HermesCloudTool({
    String? baseUrl,
    String? token,
    this.httpClient,
    this.timeout = const Duration(seconds: 60),
  })  : baseUrl = baseUrl ?? Platform.environment['TIKO_HERMES_CLOUD_URL'],
        token = token ?? Platform.environment['HERMES_CLOUD_TOKEN'];

  final String? baseUrl;
  final String? token;
  final http.Client? httpClient;
  final Duration timeout;

  String get name => 'hermes_cloud';

  String get description =>
      'Hermes Cloud SaaS connector: check deployment status, trigger a '
      'deploy, and fetch logs. Requires TIKO_HERMES_CLOUD_URL and '
      'HERMES_CLOUD_TOKEN (no defaults; fail-closed).';

  @override
  ToolSpec get spec => ToolSpec(
        name: name,
        description: description,
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': ['status', 'deploy', 'logs'],
            },
            'deployment_id': {'type': 'string'},
            'ref': {
              'type': 'string',
              'description': 'Git ref yang dideploy (untuk action deploy)',
            },
            'image': {
              'type': 'string',
              'description': 'Container image opsional (untuk action deploy)',
            },
          },
          'required': ['action'],
        },
        risk: 'high',
        timeoutSec: 90,
      );

  ToolResult _err(String message) => ToolResult(
        callId: '',
        content: jsonEncode({'error': message}),
        isError: true,
      );

  bool get _configured =>
      (baseUrl ?? '').trim().isNotEmpty && (token ?? '').trim().isNotEmpty;

  Map<String, String> _headers() => {
        'Authorization': 'Bearer ${token!}',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    if (!_configured) {
      return _err(
          'Hermes Cloud belum dikonfigurasi. Set TIKO_HERMES_CLOUD_URL dan '
          'HERMES_CLOUD_TOKEN (fail-closed, tanpa default).');
    }
    final action = args['action'] as String?;
    final client = httpClient ?? http.Client();
    try {
      switch (action) {
        case 'status':
          final id = args['deployment_id'] as String?;
          if (id == null || id.isEmpty) {
            return _err('deployment_id is required untuk action status');
          }
          final res = await client
              .get(
                Uri.parse('$baseUrl/v1/deployments/$id'),
                headers: _headers(),
              )
              .timeout(timeout);
          return _handle(res, 'status');
        case 'deploy':
          final ref = args['ref'] as String?;
          if (ref == null || ref.isEmpty) {
            return _err('ref is required untuk action deploy');
          }
          final res = await client
              .post(
                Uri.parse('$baseUrl/v1/deployments'),
                headers: _headers(),
                body: jsonEncode({
                  'ref': ref,
                  if (args['image'] is String &&
                      (args['image'] as String).isNotEmpty)
                    'image': args['image'],
                }),
              )
              .timeout(timeout);
          return _handle(res, 'deploy');
        case 'logs':
          final id = args['deployment_id'] as String?;
          if (id == null || id.isEmpty) {
            return _err('deployment_id is required untuk action logs');
          }
          final res = await client
              .get(
                Uri.parse('$baseUrl/v1/deployments/$id/logs'),
                headers: _headers(),
              )
              .timeout(timeout);
          return _handle(res, 'logs');
        default:
          return _err('Unknown action: $action');
      }
    } catch (e) {
      return _err('Hermes Cloud error: $e');
    } finally {
      if (httpClient == null) client.close();
    }
  }

  static dynamic _tryDecode(String body) {
    try {
      return jsonDecode(body);
    } catch (_) {
      return {'raw': body};
    }
  }

  ToolResult _handle(http.Response res, String action) {
    if (res.statusCode == 401 || res.statusCode == 403) {
      return _err(
          'Hermes Cloud auth ditolak (HTTP ${res.statusCode}) - periksa token');
    }
    if (res.statusCode >= 400) {
      return _err('Hermes Cloud $action failed: HTTP ${res.statusCode}');
    }
    final dynamic json = res.body.isEmpty
        ? <String, dynamic>{}
        : _tryDecode(res.body);
    return ToolResult(
      callId: '',
      content: jsonEncode({'action': action, 'response': json}),
      isError: false,
    );
  }
}
