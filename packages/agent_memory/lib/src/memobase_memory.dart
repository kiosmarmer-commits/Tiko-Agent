import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

/// Memobase memory provider adapter (plugin Hermes-parity).
///
/// Adapter HTTP ke Memobase API gaya OpenAI-compat: upsert POST
/// `{baseUrl}/v1/memories`, search POST `{baseUrl}/v1/memories/search`,
/// forget DELETE `{baseUrl}/v1/memories/{id}`. Fail-closed: HTTP >= 400
/// dilempar sebagai [StateError]; API key wajib (param atau env
/// `MEMOBASE_API_KEY`).
class MemobaseMemoryProvider implements MemoryProvider {
  MemobaseMemoryProvider({
    String? apiKey,
    this.baseUrl = 'https://api.memobase.dev',
    this.projectId = 'default',
    this.httpClient,
    this.timeout = const Duration(seconds: 30),
  }) : apiKey = apiKey ?? Platform.environment['MEMOBASE_API_KEY'] {
    if (this.apiKey == null || this.apiKey!.isEmpty) {
      throw StateError(
          'Memobase: API key wajib diisi (param apiKey atau env MEMOBASE_API_KEY)');
    }
  }

  final String? apiKey;
  final String baseUrl;
  final String projectId;
  final http.Client? httpClient;
  final Duration timeout;

  @override
  String get name => 'memobase';

  Map<String, String> _headers() => {
        'Authorization': 'Bearer $apiKey',
        'Content-Type': 'application/json',
      };

  @override
  Future<void> upsert(MemoryRecord record) async {
    final client = httpClient ?? http.Client();
    try {
      final uri = Uri.parse('$baseUrl/v1/memories');
      final res = await client
          .post(uri,
              headers: _headers(),
              body: jsonEncode({
                'project_id': projectId,
                'id': record.id,
                'text': record.text,
                'owner_key': record.ownerKey,
                'tags': record.tags,
                'created_at': record.createdAt?.toIso8601String(),
              }))
          .timeout(timeout);
      if (res.statusCode >= 400) {
        throw StateError('Memobase upsert failed: HTTP ${res.statusCode}');
      }
    } finally {
      if (httpClient == null) client.close();
    }
  }

  @override
  Future<List<MemoryRecord>> search(String query,
      {int k = 8, String? ownerKey}) async {
    final client = httpClient ?? http.Client();
    try {
      final uri = Uri.parse('$baseUrl/v1/memories/search');
      final res = await client
          .post(uri,
              headers: _headers(),
              body: jsonEncode({
                'project_id': projectId,
                'query': query,
                'limit': k,
                if (ownerKey != null) 'owner_key': ownerKey,
              }))
          .timeout(timeout);
      if (res.statusCode >= 400) {
        throw StateError('Memobase search failed: HTTP ${res.statusCode}');
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final results = json['results'] as List<dynamic>? ?? [];
      return results.map((r) {
        final map = r as Map<String, dynamic>;
        return MemoryRecord(
          id: map['id'] as String? ?? '',
          text: map['text'] as String? ?? '',
          ownerKey: map['owner_key'] as String?,
          tags: (map['tags'] as List<dynamic>?)?.map((e) => '$e').toList() ??
              const [],
          createdAt: DateTime.tryParse(map['created_at'] as String? ?? ''),
          score: (map['score'] as num?)?.toDouble() ?? 0.0,
        );
      }).toList();
    } finally {
      if (httpClient == null) client.close();
    }
  }

  @override
  Future<void> forget(String id) async {
    final client = httpClient ?? http.Client();
    try {
      final uri = Uri.parse('$baseUrl/v1/memories/$id');
      final res = await client
          .delete(uri, headers: _headers())
          .timeout(timeout);
      if (res.statusCode >= 400) {
        throw StateError('Memobase forget failed: HTTP ${res.statusCode}');
      }
    } finally {
      if (httpClient == null) client.close();
    }
  }
}
