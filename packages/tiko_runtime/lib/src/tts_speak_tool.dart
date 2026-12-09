import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_gateway/agent_gateway.dart' as gateway;
import 'package:path/path.dart' as p;

/// Tool `tts_speak` — sintesis teks menjadi file audio via provider TTS
/// terkonfigurasi (`voice:` config, katalog `TtsProviderFactory`).
///
/// Fail-closed: tanpa `voice.tts_provider` (voice off), tool tidak
/// didaftarkan di registry — bukan error saat runtime. File audio ditulis
/// di dalam workspace (`voice/`), path di-sanitize (anti traversal).
class TtsSpeakTool implements Tool {
  TtsSpeakTool(this._tts);

  final gateway.TtsProvider _tts;

  static const int _maxChars = 4096;
  static const int _maxOutputBytes = 20 * 1024 * 1024;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'tts_speak',
        description:
            'Sintesis teks menjadi file audio (TTS) via provider voice yang '
            'terkonfigurasi. Mengembalikan path file .mp3 di dalam workspace '
            '(folder voice/).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'text': {
              'type': 'string',
              'description': 'Teks yang akan disuarakan (maks 4096 karakter).',
            },
            'voice': {
              'type': 'string',
              'description': 'Id suara provider (opsional; default dari config).',
            },
            'model': {
              'type': 'string',
              'description': 'Id model TTS (opsional; default dari config).',
            },
            'filename': {
              'type': 'string',
              'description':
                  'Nama file output opsional (tanpa ekstensi; sanitasi '
                  'anti-traversal).',
            },
          },
          'required': ['text'],
        },
        risk: 'low',
        timeoutSec: 90,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final text = (args['text'] as String?)?.trim() ?? '';
    if (text.isEmpty) {
      return ToolResult(
        callId: '',
        content: 'text wajib diisi',
        isError: true,
      );
    }
    if (text.length > _maxChars) {
      return ToolResult(
        callId: '',
        content: 'teks terlalu panjang (maks $_maxChars karakter sekali panggil)',
        isError: true,
      );
    }
    final voice = (args['voice'] as String?)?.trim();
    final model = (args['model'] as String?)?.trim();
    final filename = _sanitizeFilename(args['filename'] as String?);
    try {
      final audio = await _tts.synthesize(
        text,
        voice: (voice == null || voice.isEmpty) ? null : voice,
        model: (model == null || model.isEmpty) ? null : model,
      );
      if (audio.isEmpty) {
        return ToolResult(
          callId: '',
          content: 'provider TTS mengembalikan audio kosong (fail-closed)',
          isError: true,
        );
      }
      if (audio.length > _maxOutputBytes) {
        return ToolResult(
          callId: '',
          content: 'audio melebihi batas $_maxOutputBytes bytes',
          isError: true,
        );
      }
      final dir = Directory(p.join(ctx.workspacePath, 'voice'));
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final ext = _audioExtension(_tts.id);
      var path = p.join(dir.path, '$filename$ext');
      var n = 1;
      while (File(path).existsSync()) {
        path = p.join(dir.path, '${filename}_$n$ext');
        n++;
      }
      await File(path).writeAsBytes(audio);
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'path': path,
          'bytes': audio.length,
          'format': ext.substring(1),
          'provider': _tts.id,
        }),
      );
    } on ArgumentError catch (e) {
      return ToolResult(callId: '', content: '${e.message ?? e}', isError: true);
    } on StateError catch (e) {
      return ToolResult(callId: '', content: '$e', isError: true);
    } catch (e) {
      return ToolResult(
        callId: '',
        content: 'TTS gagal: $e',
        isError: true,
      );
    }
  }

  String _sanitizeFilename(String? raw) {
    final base = (raw == null || raw.trim().isEmpty)
        ? 'speak'
        : raw.trim();
    final cleaned = base
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')
        .replaceAll(RegExp(r'\.{2,}'), '.')
        .replaceAll(RegExp(r'^[.\-_]+'), '');
    final safe = (cleaned.isEmpty || cleaned == '.' || cleaned == '..')
        ? 'speak'
        : cleaned;
    return safe.length > 64 ? safe.substring(0, 64) : safe;
  }

  String _audioExtension(String providerId) => '.mp3';
}
