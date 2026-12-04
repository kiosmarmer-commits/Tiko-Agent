import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path/path.dart' as p;

import 'path_safety.dart';
import 'ssrf.dart';

/// Kategori tool yang sebelumnya di-defer (audit parity docs/23 §"tool
/// debugging"): notify push, OCR lokal, kalender ICS, upload WebDAV.
/// Semua fail-closed dan tanpa dependensi baru:
/// - `notify_push`: POST JSON ke layanan push; URL wajib dari env
///   `TIKO_NOTIFY_PUSH_URL`, token opsional `TIKO_NOTIFY_PUSH_TOKEN`;
///   SSRF guard + client injektif untuk test.
/// - `ocr_local`: OCR via binary tesseract (`TIKO_OCR_BIN`, default
///   `tesseract`); tanpa binary → error jujur, bukan hasil kosong.
/// - `calendar_ics`: baca file `.ics` di workspace (PathSafety), parse
///   VEVENT deterministik tanpa jaringan.
/// - `upload_webdav`: PUT file workspace ke URL WebDAV; kredensial basic
///   auth hanya dari env `TIKO_WEBDAV_USER`/`TIKO_WEBDAV_PASS`; SSRF guard.
///
/// Belum diimplementasikan (defer tetap, alasan jujur): `html_select`
/// (butuh parser CSS selector — konvensi tanpa dependensi baru belum
/// menemukan cara yang memadai) dan `email_label` (mutasi IMAP label
/// di luar scope read-only EmailReadTool).

class NotifyPushTool implements Tool {
  NotifyPushTool({Map<String, String>? env, SsrfGuard? ssrf, http.Client? client})
      : _env = env,
        _ssrf = ssrf ?? SsrfGuard(),
        _client = client;

  final Map<String, String>? _env;
  final SsrfGuard _ssrf;
  final http.Client? _client;

  Map<String, String> get _effectiveEnv => _env ?? Platform.environment;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'notify_push',
        description:
            'Kirim notifikasi push ke layanan eksternal (URL wajib dari env '
            'TIKO_NOTIFY_PUSH_URL; token opsional TIKO_NOTIFY_PUSH_TOKEN '
            'sebagai Bearer). IP privat diblokir (SSRF).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'title': {'type': 'string', 'description': 'Judul notifikasi.'},
            'message': {
              'type': 'string',
              'description': 'Isi notifikasi (wajib).',
            },
            'priority': {
              'type': 'string',
              'description': 'Prioritas opsional (mis. low|default|high).',
            },
          },
          'required': ['message'],
        },
        risk: 'high',
        timeoutSec: 60,
        maxOutputChars: 4000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final url = (_effectiveEnv['TIKO_NOTIFY_PUSH_URL'] ?? '').trim();
    if (url.isEmpty) {
      return const ToolResult(
        callId: '',
        content:
            'notify_push tidak tersedia: set TIKO_NOTIFY_PUSH_URL '
            '(fail-closed tanpa konfigurasi)',
        isError: true,
      );
    }
    final message = ((args['message'] as String?) ?? '').trim();
    if (message.isEmpty) {
      return const ToolResult(
          callId: '', content: 'error: message wajib', isError: true);
    }
    if (message.length > 4000) {
      return const ToolResult(
          callId: '',
          content: 'error: message maksimal 4000 karakter',
          isError: true);
    }
    final ssrfErr = await _ssrf.checkUrl(url);
    if (ssrfErr != null) {
      return ToolResult(
          callId: '', content: 'SSRF blocked: $ssrfErr', isError: true);
    }
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'User-Agent': 'tiko-agent/0.1',
    };
    final token = (_effectiveEnv['TIKO_NOTIFY_PUSH_TOKEN'] ?? '').trim();
    if (token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    final body = jsonEncode({
      'title': ((args['title'] as String?) ?? '').trim(),
      'message': message,
      if (args['priority'] is String && (args['priority'] as String).trim().isNotEmpty)
        'priority': (args['priority'] as String).trim(),
    });
    final client = _client ?? IOClient(_ssrf.pinnedHttpClient());
    try {
      final res = await client
          .post(Uri.parse(url), headers: headers, body: body)
          .timeout(const Duration(seconds: 30));
      final ok = res.statusCode >= 200 && res.statusCode < 300;
      return ToolResult(
        callId: '',
        content: ok
            ? 'notifikasi terkirim (HTTP ${res.statusCode})'
            : 'error: layanan push menolak (HTTP ${res.statusCode}: '
                '${res.body.length > 300 ? '${res.body.substring(0, 300)}…' : res.body})',
        isError: !ok,
      );
    } on TimeoutException {
      return const ToolResult(
          callId: '',
          content: 'error: layanan push tidak merespons (timeout 30s)',
          isError: true);
    } on http.ClientException catch (e) {
      return ToolResult(
          callId: '', content: 'error: koneksi gagal: ${e.message}', isError: true);
    } finally {
      if (_client == null) client.close();
    }
  }
}

class OcrLocalTool implements Tool {
  OcrLocalTool({Map<String, String>? env, this.timeoutSec = 120})
      : _env = env;

  final Map<String, String>? _env;
  final int timeoutSec;

  Map<String, String> get _effectiveEnv => _env ?? Platform.environment;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'ocr_local',
        description:
            'OCR gambar lokal via tesseract (binary dari env TIKO_OCR_BIN, '
            'default tesseract). Path dijail ke workspace. Tanpa binary '
            'terpasang → error jujur (fail-closed).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'path': {
              'type': 'string',
              'description': 'Path gambar relatif workspace (png/jpg/tiff/bmp).',
            },
            'lang': {
              'type': 'string',
              'description': 'Kode bahasa tesseract (default eng).',
            },
          },
          'required': ['path'],
        },
        risk: 'medium',
        timeoutSec: 180,
        maxOutputChars: 20000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final rel = ((args['path'] as String?) ?? '').trim();
    if (rel.isEmpty) {
      return const ToolResult(
          callId: '', content: 'error: path wajib', isError: true);
    }
    final resolved = PathSafety.resolveInRoot(ctx.workspacePath, rel);
    if (resolved == null) {
      return const ToolResult(
          callId: '', content: 'error: path di luar workspace', isError: true);
    }
    final f = File(resolved);
    if (!f.existsSync()) {
      return ToolResult(
          callId: '', content: 'error: file tidak ada: $rel', isError: true);
    }
    final ext = p.extension(resolved).toLowerCase();
    const allowed = ['.png', '.jpg', '.jpeg', '.tif', '.tiff', '.bmp', '.pbm'];
    if (!allowed.contains(ext)) {
      return ToolResult(
        callId: '',
        content: 'error: ekstensi $ext tidak didukung tesseract '
            '(gunakan ${allowed.join(", ")})',
        isError: true,
      );
    }
    final bin = (_effectiveEnv['TIKO_OCR_BIN'] ?? 'tesseract').trim();
    final lang = ((args['lang'] as String?) ?? 'eng').trim();
    if (lang.isEmpty || RegExp(r'^[a-zA-Z0-9_+-]+$').hasMatch(lang) == false) {
      return const ToolResult(
          callId: '', content: 'error: lang tidak valid', isError: true);
    }
    final ProcessResult proc;
    try {
      proc = await Process.run(bin, [resolved, 'stdout', '-l', lang],
          stdoutEncoding: utf8, stderrEncoding: utf8,
      ).timeout(Duration(seconds: timeoutSec));
    } on ProcessException catch (e) {
      return ToolResult(
        callId: '',
        content: 'ocr_local tidak tersedia: binary "$bin" gagal dijalankan '
            '(${e.message}). Pasang tesseract atau set TIKO_OCR_BIN '
            '(fail-closed, bukan hasil kosong).',
        isError: true,
      );
    } on TimeoutException {
      return ToolResult(
          callId: '',
          content: 'error: OCR timeout setelah ${timeoutSec}s',
          isError: true);
    }
    if (proc.exitCode != 0) {
      final err = proc.stderr.toString().trim();
      return ToolResult(
        callId: '',
        content: 'error: tesseract exit=${proc.exitCode}: '
            '${err.length > 500 ? '${err.substring(0, 500)}…' : err}',
        isError: true,
      );
    }
    var text = proc.stdout.toString().trim();
    if (text.isEmpty) {
      return const ToolResult(
          callId: '', content: 'ocr_local: tidak ada teks terdeteksi');
    }
    if (text.length > 12000) text = '${text.substring(0, 12000)}…';
    return ToolResult(callId: '', content: text);
  }
}

class CalendarIcsTool implements Tool {
  const CalendarIcsTool();

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'calendar_ics',
        description:
            'Baca file .ics (iCalendar) di workspace dan daftar VEVENT: '
            'SUMMARY, DTSTART/DTEND, LOCATION, DESCRIPTION. Deterministik, '
            'tanpa jaringan.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'path': {
              'type': 'string',
              'description': 'Path file .ics relatif workspace.',
            },
            'query': {
              'type': 'string',
              'description': 'Filter substring case-insensitive pada SUMMARY.',
            },
            'limit': {
              'type': 'integer',
              'description': 'Maks event ditampilkan (default 20, maks 200).',
            },
          },
          'required': ['path'],
        },
        risk: 'low',
        timeoutSec: 30,
        maxOutputChars: 20000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final rel = ((args['path'] as String?) ?? '').trim();
    if (rel.isEmpty) {
      return const ToolResult(
          callId: '', content: 'error: path wajib', isError: true);
    }
    final resolved = PathSafety.resolveInRoot(ctx.workspacePath, rel);
    if (resolved == null) {
      return const ToolResult(
          callId: '', content: 'error: path di luar workspace', isError: true);
    }
    final f = File(resolved);
    if (!f.existsSync()) {
      return ToolResult(
          callId: '', content: 'error: file tidak ada: $rel', isError: true);
    }
    if (f.lengthSync() > 8 << 20) {
      return const ToolResult(
          callId: '', content: 'error: file .ics terlalu besar (maks 8 MiB)',
          isError: true);
    }
    final events = _parseEvents(f.readAsStringSync());
    final query = ((args['query'] as String?) ?? '').trim().toLowerCase();
    final filtered = query.isEmpty
        ? events
        : events
            .where((e) => (e['SUMMARY'] ?? '').toLowerCase().contains(query))
            .toList();
    var limit = (args['limit'] as num?)?.toInt() ?? 20;
    if (limit < 1) limit = 1;
    if (limit > 200) limit = 200;
    if (filtered.isEmpty) {
      return ToolResult(
          callId: '', content: 'calendar_ics: tidak ada VEVENT di $rel');
    }
    final buf = StringBuffer(
        'calendar_ics $rel → ${filtered.take(limit).length} dari '
        '${filtered.length} event\n');
    for (final e in filtered.take(limit)) {
      buf.writeln('• ${e['SUMMARY'] ?? '(tanpa judul)'}');
      buf.writeln('  DTSTART: ${e['DTSTART'] ?? '-'}');
      if (e['DTEND'] != null) buf.writeln('  DTEND: ${e['DTEND']}');
      if (e['LOCATION'] != null) buf.writeln('  LOCATION: ${e['LOCATION']}');
      if (e['DESCRIPTION'] != null) {
        final d = e['DESCRIPTION']!;
        buf.writeln('  DESCRIPTION: ${d.length > 300 ? '${d.substring(0, 300)}…' : d}');
      }
    }
    return ToolResult(callId: '', content: buf.toString().trim());
  }

  /// Unfold baris RFC 5545 (continuation diawali spasi/tab) lalu pecah
  /// blok BEGIN:VEVENT … END:VEVENT.
  static List<Map<String, String>> _parseEvents(String raw) {
    final unfolded = <String>[];
    for (final line in const LineSplitter().convert(raw)) {
      if ((line.startsWith(' ') || line.startsWith('\t')) &&
          unfolded.isNotEmpty) {
        unfolded[unfolded.length - 1] =
            '${unfolded.last}${line.substring(1)}';
      } else {
        unfolded.add(line);
      }
    }
    final events = <Map<String, String>>[];
    Map<String, String>? current;
    for (final line in unfolded) {
      final upper = line.toUpperCase();
      if (upper.startsWith('BEGIN:VEVENT')) {
        current = <String, String>{};
      } else if (upper.startsWith('END:VEVENT')) {
        if (current != null && current.isNotEmpty) events.add(current);
        current = null;
      } else if (current != null) {
        final idx = line.indexOf(':');
        if (idx <= 0) continue;
        final rawKey = line.substring(0, idx);
        final key = rawKey.split(';').first.trim().toUpperCase();
        const wanted = {'SUMMARY', 'DTSTART', 'DTEND', 'LOCATION', 'DESCRIPTION'};
        if (wanted.contains(key) && !current.containsKey(key)) {
          current[key] = _unescapeIcs(line.substring(idx + 1).trim());
        }
      }
    }
    return events;
  }

  static String _unescapeIcs(String s) => s
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\,', ',')
      .replaceAll(r'\;', ';')
      .replaceAll('\\\\', '\\');
}

class UploadWebdavTool implements Tool {
  UploadWebdavTool({Map<String, String>? env, SsrfGuard? ssrf, http.Client? client})
      : _env = env,
        _ssrf = ssrf ?? SsrfGuard(),
        _client = client;

  final Map<String, String>? _env;
  final SsrfGuard _ssrf;
  final http.Client? _client;

  Map<String, String> get _effectiveEnv => _env ?? Platform.environment;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'upload_webdav',
        description:
            'Upload file workspace ke server WebDAV via HTTP PUT. '
            'Kredensial basic auth hanya dari env TIKO_WEBDAV_USER + '
            'TIKO_WEBDAV_PASS. IP privat diblokir (SSRF).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'url': {
              'type': 'string',
              'description': 'URL tujuan PUT (https).',
            },
            'path': {
              'type': 'string',
              'description': 'Path file relatif workspace.',
            },
            'content_type': {
              'type': 'string',
              'description': 'Content-Type opsional (default dari ekstensi).',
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
          callId: '', content: 'error: url wajib', isError: true);
    }
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      return const ToolResult(
          callId: '', content: 'error: URL invalid (http/https)', isError: true);
    }
    final rel = ((args['path'] as String?) ?? '').trim();
    if (rel.isEmpty) {
      return const ToolResult(
          callId: '', content: 'error: path wajib', isError: true);
    }
    final resolved = PathSafety.resolveInRoot(ctx.workspacePath, rel);
    if (resolved == null) {
      return const ToolResult(
          callId: '', content: 'error: path di luar workspace', isError: true);
    }
    final f = File(resolved);
    if (!f.existsSync()) {
      return ToolResult(
          callId: '', content: 'error: file tidak ada: $rel', isError: true);
    }
    final bytes = f.readAsBytesSync();
    if (bytes.length > 64 << 20) {
      return ToolResult(
        callId: '',
        content: 'error: file terlalu besar (${bytes.length} byte, maks '
            '${64 << 20})',
        isError: true,
      );
    }
    final user = (_effectiveEnv['TIKO_WEBDAV_USER'] ?? '').trim();
    final pass = _effectiveEnv['TIKO_WEBDAV_PASS'] ?? '';
    final headers = <String, String>{
      'User-Agent': 'tiko-agent/0.1',
    };
    if (user.isNotEmpty || pass.isNotEmpty) {
      if (user.isEmpty || pass.isEmpty) {
        return const ToolResult(
          callId: '',
          content:
              'error: TIKO_WEBDAV_USER dan TIKO_WEBDAV_PASS harus diset '
              'berdua (fail-closed)',
          isError: true,
        );
      }
      headers['Authorization'] =
          'Basic ${base64Encode(utf8.encode('$user:$pass'))}';
    }
    final contentType = ((args['content_type'] as String?) ?? '').trim();
    headers['Content-Type'] = contentType.isNotEmpty
        ? contentType
        : _defaultContentType(p.extension(resolved).toLowerCase());

    final ssrfErr = await _ssrf.checkUrl(url);
    if (ssrfErr != null) {
      return ToolResult(
          callId: '', content: 'SSRF blocked: $ssrfErr', isError: true);
    }
    final client = _client ?? IOClient(_ssrf.pinnedHttpClient());
    try {
      final req = http.Request('PUT', uri)..headers.addAll(headers);
      req.bodyBytes = bytes;
      final res =
          await client.send(req).timeout(const Duration(seconds: 120));
      final body = await res.stream.bytesToString();
      final ok = res.statusCode >= 200 && res.statusCode < 300;
      return ToolResult(
        callId: '',
        content: ok
            ? 'upload sukses: $rel → $url (HTTP ${res.statusCode}, '
                '${bytes.length} byte)'
            : 'error: WebDAV menolak (HTTP ${res.statusCode}: '
                '${body.length > 300 ? '${body.substring(0, 300)}…' : body})',
        isError: !ok,
      );
    } on TimeoutException {
      return const ToolResult(
          callId: '',
          content: 'error: upload timeout setelah 120s',
          isError: true);
    } on http.ClientException catch (e) {
      return ToolResult(
          callId: '', content: 'error: koneksi gagal: ${e.message}', isError: true);
    } finally {
      if (_client == null) client.close();
    }
  }

  static String _defaultContentType(String ext) {
    const map = {
      '.txt': 'text/plain',
      '.md': 'text/markdown',
      '.pdf': 'application/pdf',
      '.png': 'image/png',
      '.jpg': 'image/jpeg',
      '.jpeg': 'image/jpeg',
      '.gif': 'image/gif',
      '.csv': 'text/csv',
      '.json': 'application/json',
      '.zip': 'application/zip',
    };
    return map[ext] ?? 'application/octet-stream';
  }
}
