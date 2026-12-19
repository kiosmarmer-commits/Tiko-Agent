// Voice STT (docs/71): `speech_stt` — transkripsi audio → teks via API
// API STT (`POST /audio/transcriptions`, multipart/form-data) atau transcriber
// host multi-provider. Melengkapi wiring TTS fase-55 (docs/23 §5b.6) di gateway:
// inbound voice dapat memakai transcriber yang sama dengan outbound TTS.
//
// Default off: tool hanya terdaftar bila `voice.stt_provider` diisi di
// config. Kunci API hanya via referensi env (`voice.stt_api_key: env:VAR`)
// — literal kunci tidak pernah dipakai. Tanpa kredensial / file tidak ada /
// path di luar workspace → error jelas (fail-closed), bukan panggilan
// senyap. Tanpa dependensi baru: package:http + dart:io.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

import 'path_safety.dart';

/// `speech_stt` — transkripsi: file audio di workspace → teks.
class SpeechSttTool implements Tool {
  SpeechSttTool({
    required this.baseUrl,
    required this.model,
    required this.apiKey,
    this.transcriber,
    this.provider,
    http.Client? client,
  }) : _client = client;

  /// Base URL API OpenAI-compatible, mis. `https://api.openai.com/v1`.
  final String baseUrl;
  final String model;

  /// Key ter-resolve dari SecretRef `voice.stt_api_key`. Kosong →
  /// fail-closed (tool menolak, tidak pernah memanggil tanpa kredensial).
  final String apiKey;
  final Future<String?> Function(String path)? transcriber;
  final String? provider;
  final http.Client? _client;

  static const int _maxFileBytes = 25 * 1024 * 1024;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'speech_stt',
    description:
        'Transkripsi suara (speech-to-text): file audio di workspace '
        '(mp3/wav/m4a/webm/ogg, maks 25 MiB) dikirim ke provider STT '
        'yang terkonfigurasi; hasil teks. Mendukung transcriber host '
        'multi-provider atau API OpenAI-compatible.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'path': {
          'type': 'string',
          'description': 'Path file audio relatif workspace.',
        },
        'language': {
          'type': 'string',
          'description': 'Kode bahasa ISO-639-1 opsional, mis. "id".',
        },
      },
      'required': ['path'],
    },
    risk: 'medium',
    timeoutSec: 120,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    if (transcriber == null && apiKey.isEmpty) {
      return const ToolResult(
        callId: '',
        content:
            '{"error":"speech_stt belum terkonfigurasi: set voice.stt_api_key '
            '(SecretRef env:VAR) — fail-closed"}',
        isError: true,
      );
    }
    final rel = (args['path'] as String?)?.trim() ?? '';
    if (rel.isEmpty) {
      return const ToolResult(
        callId: '',
        content: '{"error":"path wajib"}',
        isError: true,
      );
    }
    final resolved = PathSafety.resolveInRoot(ctx.workspacePath, rel);
    if (resolved == null) {
      return const ToolResult(
        callId: '',
        content: '{"error":"path di luar workspace"}',
        isError: true,
      );
    }
    final file = File(resolved);
    if (!await file.exists()) {
      return ToolResult(
        callId: '',
        content: '{"error":"file tidak ditemukan: $rel"}',
        isError: true,
      );
    }
    final size = await file.length();
    if (size > _maxFileBytes) {
      return const ToolResult(
        callId: '',
        content: '{"error":"file audio melebihi 25 MiB (batas API)"}',
        isError: true,
      );
    }

    final transcribe = transcriber;
    if (transcribe != null) {
      try {
        final text = (await transcribe(resolved))?.trim() ?? '';
        if (text.isEmpty) {
          return const ToolResult(
            callId: '',
            content:
                '{"error":"stt gagal: transcriber tidak mengembalikan teks"}',
            isError: true,
          );
        }
        return ToolResult(
          callId: '',
          content: jsonEncode({
            'text': text,
            'model': model,
            'path': rel,
            if (provider != null) 'provider': provider,
          }),
        );
      } catch (_) {
        return const ToolResult(
          callId: '',
          content: '{"error":"stt gagal: transcriber gagal"}',
          isError: true,
        );
      }
    }

    final base = Uri.tryParse(baseUrl);
    if (base == null ||
        !const {'http', 'https'}.contains(base.scheme) ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment) {
      return const ToolResult(
        callId: '',
        content: '{"error":"stt gagal: base URL provider tidak valid"}',
        isError: true,
      );
    }

    final req = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/audio/transcriptions'),
    )
      ..headers['Authorization'] = 'Bearer $apiKey'
      ..fields['model'] = model
      ..files.add(
        http.MultipartFile.fromBytes(
          'file',
          Uint8List.fromList(await file.readAsBytes()),
          filename: rel.split('/').last,
        ),
      );
    final language = (args['language'] as String?)?.trim();
    if (language != null && language.isNotEmpty) {
      req.fields['language'] = language;
    }

    final http.Response res;
    try {
      final injected = _client;
      if (injected != null) {
        res = await injected.send(req).then(http.Response.fromStream);
      } else {
        final client = http.Client();
        try {
          res = await client.send(req).then(http.Response.fromStream);
        } finally {
          client.close();
        }
      }
    } catch (e) {
      return ToolResult(
        callId: '',
        content: jsonEncode({'error': 'stt gagal: $e'}),
        isError: true,
      );
    }
    if (res.statusCode != 200) {
      return ToolResult(
        callId: '',
        content:
            '{"error":"stt gagal: HTTP ${res.statusCode} — ${_snippet(res.body)}"}',
        isError: true,
      );
    }
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final text = (decoded['text'] as String?)?.trim() ?? '';
    return ToolResult(
      callId: '',
      content: jsonEncode({
        'text': text,
        'model': model,
        'path': rel,
      }),
    );
  }
}

String _snippet(String body) {
  final t = body.replaceAll('\n', ' ').trim();
  return t.length > 200 ? '${t.substring(0, 200)}…' : t;
}
