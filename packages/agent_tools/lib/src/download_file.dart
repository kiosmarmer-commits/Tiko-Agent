import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'egress.dart';
import 'path_safety.dart';
import 'ssrf.dart';

/// download_file — unduh file dari URL http/https ke workspace (AGD-03/04).
///
/// Berbeda dengan [HttpRequestTool] yang mengembalikan body sebagai teks
/// terpotong ke konteks model, tool ini menulis byte respons ke disk sehingga
/// file biner (arsip, dokumen, model) bisa dipakai tool lain. Keamanan sama
/// dengan http_request: egress policy, SSRF guard dengan DNS pinning,
/// redirect divalidasi per hop, dan path lokal dijail workspace
/// (PathSafety). Penulisan atomik: data ditulis ke `*.part` lalu di-rename.
class DownloadFileTool implements Tool {
  DownloadFileTool({
    this.domainAllowlist = const [],
    this.defaultMaxBytes = 64 << 20,
    SsrfGuard? ssrf,
    http.Client? client,
  }) : _ssrf = ssrf ?? SsrfGuard(),
       _client = client;

  final List<String> domainAllowlist;
  final int defaultMaxBytes;
  final SsrfGuard _ssrf;
  final http.Client? _client;

  static const _hardMaxBytes = 1 << 30;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'download_file',
    description:
        'Unduh file dari URL http/https dan simpan ke path di workspace. '
        'File biner didukung; redirect divalidasi per hop (SSRF); '
        'domain wajib di allowlist bila allowlist diset.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'url': {'type': 'string', 'description': 'URL http/https sumber.'},
        'path': {
          'type': 'string',
          'description': 'Path tujuan relatif workspace.',
        },
        'headers': {
          'type': 'object',
          'description': 'Header request opsional.',
        },
        'max_bytes': {
          'type': 'integer',
          'description':
              'Batas ukuran opsional (default 64 MiB, maksimum 1 GiB).',
        },
      },
      'required': ['url', 'path'],
    },
    risk: 'high',
    timeoutSec: 300,
    maxOutputChars: 4000,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final url = ((args['url'] as String?) ?? '').trim();
    if (url.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'error: url wajib',
        isError: true,
      );
    }
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return const ToolResult(
        callId: '',
        content: 'error: URL invalid (http/https)',
        isError: true,
      );
    }
    final rel = ((args['path'] as String?) ?? '').trim();
    if (rel.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'error: path wajib',
        isError: true,
      );
    }
    final resolved = PathSafety.resolveInRoot(ctx.workspacePath, rel);
    if (resolved == null) {
      return const ToolResult(
        callId: '',
        content: 'error: path di luar workspace',
        isError: true,
      );
    }
    final maxBytes = _resolveMaxBytes(args['max_bytes']);
    if (maxBytes == null) {
      return const ToolResult(
        callId: '',
        content: 'error: max_bytes tidak valid (1..1073741824)',
        isError: true,
      );
    }
    final egressErr = egressCheck(this, ctx, url);
    if (egressErr != null) {
      return ToolResult(callId: '', content: egressErr, isError: true);
    }
    final ssrfErr = await _ssrf.checkUrl(url);
    if (ssrfErr != null) {
      return ToolResult(
        callId: '',
        content: 'SSRF blocked: $ssrfErr',
        isError: true,
      );
    }
    if (domainAllowlist.isNotEmpty) {
      final host = uri.host.toLowerCase();
      final ok = domainAllowlist.any((d) {
        final dd = d.toLowerCase();
        return host == dd || host.endsWith('.$dd');
      });
      if (!ok) {
        return ToolResult(
          callId: '',
          content: 'Domain tidak di allowlist: $host',
          isError: true,
        );
      }
    }

    final headers = <String, String>{'User-Agent': 'tiko-agent/0.1'};
    final rawHeaders = args['headers'];
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) {
        headers['$k'] = '$v';
      });
    }

    final target = File(resolved);
    final part = File('$resolved.${Random.secure().nextInt(1 << 32)}.part');
    try {
      await target.parent.create(recursive: true);
    } on FileSystemException catch (e) {
      return ToolResult(
        callId: '',
        content: 'error: folder tujuan tidak bisa dibuat: ${e.message}',
        isError: true,
      );
    }

    final client = _client ?? IOClient(_ssrf.pinnedHttpClient());
    http.StreamedResponse? streamed;
    try {
      // Redirect ditangani manual agar tiap hop divalidasi ulang
      // (SSRF + allowlist), pola sama dengan http_request.
      var current = uri;
      String? blocked;
      for (var hop = 0; hop <= _ssrf.maxRedirects; hop++) {
        final blockHop = await _ssrf.checkUrl(current.toString());
        if (blockHop != null) {
          blocked = 'SSRF blocked${hop > 0 ? ' on redirect' : ''}: $blockHop';
          break;
        }
        if (domainAllowlist.isNotEmpty) {
          final host = current.host.toLowerCase();
          final ok = domainAllowlist.any((d) {
            final dd = d.toLowerCase();
            return host == dd || host.endsWith('.$dd');
          });
          if (!ok) {
            blocked =
                'Domain tidak di allowlist${hop > 0 ? ' (redirect)' : ''}: '
                '$host';
            break;
          }
        }
        final req = http.Request('GET', current)
          ..followRedirects = false
          ..maxRedirects = 0
          ..headers.addAll(headers);
        streamed = await client.send(req).timeout(const Duration(seconds: 60));
        if (streamed.statusCode >= 300 && streamed.statusCode < 400) {
          final loc = streamed.headers['location'];
          final body = await streamed.stream.bytesToString();
          if (loc == null || loc.isEmpty) {
            return ToolResult(
              callId: '',
              content:
                  'error: redirect tanpa Location (HTTP '
                  '${streamed.statusCode})${body.isEmpty ? '' : ': ${_clip(body)}'}',
              isError: true,
            );
          }
          final next = current.resolve(loc);
          if (next.scheme != 'http' && next.scheme != 'https') {
            return ToolResult(
              callId: '',
              content:
                  'error: Redirect ke skema tidak diizinkan: ${next.scheme}',
              isError: true,
            );
          }
          current = next;
          continue;
        }
        break;
      }
      if (blocked != null) {
        return ToolResult(callId: '', content: blocked, isError: true);
      }
      final response = streamed;
      if (response == null) {
        return const ToolResult(
          callId: '',
          content: 'error: terlalu banyak redirect',
          isError: true,
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final body = await response.stream.bytesToString();
        return ToolResult(
          callId: '',
          content:
              'error: HTTP ${response.statusCode}${body.isEmpty ? '' : ': ${_clip(body)}'}',
          isError: true,
        );
      }
      final declared = int.tryParse(response.headers['content-length'] ?? '');
      if (declared != null && declared > maxBytes) {
        response.stream.drain<void>().ignore();
        return ToolResult(
          callId: '',
          content: 'error: ukuran file $declared byte melebihi batas $maxBytes',
          isError: true,
        );
      }

      var written = 0;
      part.createSync(exclusive: true);
      final sink = part.openWrite();
      try {
        await for (final chunk in response.stream) {
          written += chunk.length;
          if (written > maxBytes) {
            await sink.close();
            part.delete().ignore();
            return ToolResult(
              callId: '',
              content:
                  'error: unduhan melebihi batas $maxBytes byte, '
                  'dibatalkan',
              isError: true,
            );
          }
          sink.add(chunk);
        }
        await sink.flush();
        await sink.close();
      } catch (e) {
        sink.close().ignore();
        part.delete().ignore();
        return ToolResult(
          callId: '',
          content: 'error: unduhan gagal: $e',
          isError: true,
        );
      }
      final finalPath = target.existsSync() ? null : resolved;
      if (finalPath == null) {
        part.delete().ignore();
        return ToolResult(
          callId: '',
          content:
              'error: file tujuan sudah ada: $rel (fail-closed, '
              'hapus dulu bila ingin menimpa)',
          isError: true,
        );
      }
      await part.rename(resolved);
      return ToolResult(
        callId: '',
        content: 'download sukses: $url → $rel ($written byte)',
      );
    } on TimeoutException {
      part.delete().ignore();
      return const ToolResult(
        callId: '',
        content: 'error: download timeout setelah 60s',
        isError: true,
      );
    } on http.ClientException catch (e) {
      part.delete().ignore();
      return ToolResult(
        callId: '',
        content: 'error: koneksi gagal: ${e.message}',
        isError: true,
      );
    } finally {
      if (_client == null) client.close();
    }
  }

  int? _resolveMaxBytes(Object? raw) {
    if (raw == null) return defaultMaxBytes;
    final n = raw is int ? raw : int.tryParse('$raw');
    if (n == null || n < 1 || n > _hardMaxBytes) return null;
    return n;
  }

  static String _clip(String s) =>
      s.length > 300 ? '${s.substring(0, 300)}…' : s;
}
