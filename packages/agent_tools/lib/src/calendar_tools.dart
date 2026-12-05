import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

import 'path_safety.dart';

/// Transport kalender remote; injectable untuk test deterministik.
typedef CalendarHttpTransport = Future<http.Response> Function(
  String method,
  Uri url,
  Map<String, String> headers,
  String? body,
);

/// `VCALENDAR` header/footer standar.
const _icsHeader = 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Tiko Agent//'
    'Calendar//ID\r\nCALSCALE:GREGORIAN\r\n';

String _escapeIcsText(String s) => s
    .replaceAll('\\', '\\\\')
    .replaceAll(';', '\\;')
    .replaceAll(',', '\\,')
    .replaceAll('\r\n', '\\n')
    .replaceAll('\n', '\\n');

/// Format UTC `YYYYMMDDTHHMMSSZ`.
String _icsStamp(DateTime utc) => utc.toUtc().toIso8601String().replaceAll(
      RegExp(r'[-:]'),
      '',
    ).split('.').first + 'Z';

/// UID deterministik dari konten event (tanpa CSPRNG agar test stabil).
String _eventUid(Map<String, String> fields) {
  final seed = fields.entries.map((e) => '${e.key}=${e.value}').join('|');
  return 'tiko-${seed.hashCode.abs().toRadixString(16)}@tiko.local';
}

/// calendar_ics_write (R4b, docs/31): tulis event ke file .ics di workspace
/// (buat baru atau gabung ke file VCALENDAR yang sudah ada). Deterministik,
/// tanpa jaringan — pasangan read-nya `calendar_ics`.
class CalendarIcsWriteTool implements Tool {
  const CalendarIcsWriteTool();

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'calendar_ics_write',
        description:
            'Tulis VEVENT ke file .ics di workspace (buat baru atau tambah '
            'ke file iCalendar yang sudah ada). Tanpa jaringan.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'path': {
              'type': 'string',
              'description': 'Path file .ics relatif workspace.',
            },
            'events': {
              'type': 'array',
              'description': 'Daftar event: summary, start, end (ISO8601), '
                  'location/description opsional.',
              'items': {
                'type': 'object',
                'properties': {
                  'summary': {'type': 'string'},
                  'start': {'type': 'string'},
                  'end': {'type': 'string'},
                  'location': {'type': 'string'},
                  'description': {'type': 'string'},
                },
                'required': ['summary', 'start'],
              },
            },
          },
          'required': ['path', 'events'],
        },
        risk: 'medium',
        timeoutSec: 30,
        maxOutputChars: 2000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final rel = ((args['path'] as String?) ?? '').trim();
    final eventsRaw = args['events'];
    if (rel.isEmpty || eventsRaw is! List || eventsRaw.isEmpty) {
      return _err('path dan events wajib');
    }
    final resolved = PathSafety.resolveInRoot(ctx.workspacePath, rel);
    if (resolved == null) {
      return _err('path di luar workspace (fail-closed)');
    }
    if (eventsRaw.length > 500) return _err('maks 500 event per panggilan');

    final blocks = <String>[];
    for (final raw in eventsRaw) {
      if (raw is! Map) return _err('tiap event harus object');
      final event = Map<String, dynamic>.from(raw);
      final summary = '${event['summary'] ?? ''}'.trim();
      final start = '${event['start'] ?? ''}'.trim();
      if (summary.isEmpty || start.isEmpty) {
        return _err('summary dan start wajib per event');
      }
      final startDt = DateTime.tryParse(start)?.toUtc();
      if (startDt == null) return _err('start bukan ISO8601 valid: $start');
      var endDt = DateTime.tryParse('${event['end'] ?? ''}')?.toUtc();
      endDt ??= startDt.add(const Duration(hours: 1));
      if (!endDt.isAfter(startDt)) {
        return _err('end harus setelah start');
      }
      final fields = <String, String>{
        'summary': summary,
        'start': startDt.toIso8601String(),
        'end': endDt.toIso8601String(),
      };
      final buf = StringBuffer()
        ..writeln('BEGIN:VEVENT')
        ..writeln('UID:${_eventUid(fields)}')
        ..writeln('DTSTAMP:${_icsStamp(DateTime.now().toUtc())}')
        ..writeln('DTSTART:${_icsStamp(startDt)}')
        ..writeln('DTEND:${_icsStamp(endDt)}')
        ..writeln('SUMMARY:${_escapeIcsText(summary)}');
      final location = '${event['location'] ?? ''}'.trim();
      if (location.isNotEmpty) {
        buf.writeln('LOCATION:${_escapeIcsText(location)}');
      }
      final description = '${event['description'] ?? ''}'.trim();
      if (description.isNotEmpty) {
        buf.writeln('DESCRIPTION:${_escapeIcsText(description)}');
      }
      buf.write('END:VEVENT');
      blocks.add(buf.toString());
    }

    final f = File(resolved);
    var content = _icsHeader;
    if (f.existsSync()) {
      final existing = f.readAsStringSync();
      if (!existing.contains('BEGIN:VCALENDAR')) {
        return _err('file .ics lama bukan VCALENDAR valid — tulis ke file '
            'baru');
      }
      content = existing;
    } else {
      content += 'END:VCALENDAR';
    }
    final insertAt = content.lastIndexOf('END:VCALENDAR');
    if (insertAt < 0) return _err('VCALENDAR tidak tertutup');
    final merged =
        '${content.substring(0, insertAt)}${blocks.join('\r\n')}\r\n'
        '${content.substring(insertAt)}';
    try {
      f
        ..createSync(recursive: true)
        ..writeAsStringSync(merged, flush: true);
    } on FileSystemException catch (e) {
      return _err('gagal menulis file: ${e.message}');
    }
    return ToolResult(
      callId: '',
      content: 'ok: $rel (${eventsRaw.length} event; total file '
          '${RegExp('BEGIN:VEVENT').allMatches(merged).length} event)',
    );
  }

  ToolResult _err(String message) => ToolResult(
        callId: '',
        content: 'error: $message',
        isError: true,
      );
}

/// calendar_gcal (R4b, docs/31): akses Google Calendar REST v3 dua arah,
/// opt-in penuh — token OAuth via referensi `env:VAR`, tanpa token/endpoint
/// non-HTTPS -> fail-closed. Transport injectable untuk test.
class CalendarGcalTool implements Tool {
  const CalendarGcalTool({
    CalendarHttpTransport? transport,
    Map<String, String> env = const {},
  })  : _transport = transport,
        _env = env;

  final CalendarHttpTransport? _transport;

  /// Sumber env untuk `token_env` (ref env:VAR); default env proses.
  final Map<String, String> _env;

  static const _base = 'https://www.googleapis.com/calendar/v3/calendars';

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'calendar_gcal',
        description:
            'Akses Google Calendar (list/create event) via REST v3. '
            'Opt-in: token OAuth dari env:VAR. Tanpa token -> ditolak.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': ['list', 'create'],
              'description': 'list = baca event mendatang; create = buat '
                  'event baru.',
            },
            'token_env': {
              'type': 'string',
              'description': 'Nama env berisi OAuth access token (ref '
                  'env:VAR; wajib).',
            },
            'calendar_id': {
              'type': 'string',
              'description': 'ID kalender (default primary).',
            },
            'limit': {
              'type': 'integer',
              'description': 'list: maks event (default 10, maks 50).',
            },
            'query': {
              'type': 'string',
              'description': 'list: filter teks bebas.',
            },
            'summary': {
              'type': 'string',
              'description': 'create: judul event (wajib untuk create).',
            },
            'start': {
              'type': 'string',
              'description': 'create: mulai (ISO8601, wajib untuk create).',
            },
            'end': {
              'type': 'string',
              'description': 'create: selesai (ISO8601).',
            },
          },
          'required': ['action', 'token_env'],
        },
        risk: 'high',
        timeoutSec: 30,
        maxOutputChars: 20000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = (args['action'] as String? ?? '').trim();
    final tokenEnv = (args['token_env'] as String? ?? '').trim();
    if (action != 'list' && action != 'create') {
      return _err('action harus list atau create');
    }
    if (!tokenEnv.startsWith('env:') || tokenEnv.length < 5) {
      return _err('token_env wajib referensi env:VAR (fail-closed)');
    }
    final envSource = _env.isEmpty ? Platform.environment : _env;
    final token = (envSource[tokenEnv.substring(4)] ?? '').trim();
    if (token.isEmpty) {
      return _err('env ${tokenEnv.substring(4)} tidak tersedia (fail-closed)');
    }
    final calendarId =
        Uri.encodeComponent((args['calendar_id'] as String? ?? 'primary'));
    final headers = {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    };
    final transport = _transport ??
        (String method, Uri url, Map<String, String> h, String? body) async =>
            await http.Response.fromStream(await http.Client()
                .send(http.Request(method, url)
                  ..headers.addAll(h)
                  ..body = body ?? ''));

    try {
      final http.Response resp;
      if (action == 'list') {
        final limitRaw = args['limit'];
        final limit = limitRaw is int && limitRaw > 0
            ? (limitRaw > 50 ? 50 : limitRaw)
            : 10;
        final query = <String, String>{
          'maxResults': '$limit',
          'singleEvents': 'true',
          'orderBy': 'startTime',
          'timeMin': DateTime.now().toUtc().toIso8601String(),
          if ((args['query'] as String? ?? '').trim().isNotEmpty)
            'q': (args['query'] as String).trim(),
        };
        final url = Uri.parse('$_base/$calendarId/events')
            .replace(queryParameters: query);
        resp = await transport('GET', url, headers, null);
        if (resp.statusCode != 200) {
          return ToolResult(
            callId: '',
            content: 'error: Google Calendar API ${resp.statusCode}: '
                '${_snippet(resp.body)}',
            isError: true,
          );
        }
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final items = (data['items'] as List? ?? const []).cast<Map>();
        final lines = [
          for (final item in items)
            '${item['summary'] ?? '(tanpa judul)'} @ '
                '${((item['start'] as Map?)?['dateTime'] ?? (item['start'] as Map?)?['date'] ?? '?')}',
        ];
        return ToolResult(
          callId: '',
          content: lines.isEmpty
              ? '(tidak ada event mendatang)'
              : lines.join('\n'),
        );
      } else {
        final summary = (args['summary'] as String? ?? '').trim();
        final start = (args['start'] as String? ?? '').trim();
        if (summary.isEmpty || start.isEmpty) {
          return _err('create wajib summary dan start');
        }
        final startDt = DateTime.tryParse(start)?.toUtc();
        if (startDt == null) return _err('start bukan ISO8601 valid');
        var endDt = DateTime.tryParse(args['end'] as String? ?? '')?.toUtc();
        endDt ??= startDt.add(const Duration(hours: 1));
        final url = Uri.parse('$_base/$calendarId/events');
        resp = await transport(
          'POST',
          url,
          headers,
          jsonEncode({
            'summary': summary,
            'start': {'dateTime': startDt.toIso8601String()},
            'end': {'dateTime': endDt.toIso8601String()},
          }),
        );
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          return ToolResult(
            callId: '',
            content: 'error: Google Calendar API ${resp.statusCode}: '
                '${_snippet(resp.body)}',
            isError: true,
          );
        }
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        return ToolResult(
          callId: '',
          content: 'ok: event dibuat (${data['htmlLink'] ?? data['id'] ?? ''})',
        );
      }
    } catch (e) {
      return _err('calendar_gcal error: $e');
    }
  }

  String _snippet(String body) =>
      body.length > 300 ? '${body.substring(0, 300)}…' : body;

  ToolResult _err(String message) => ToolResult(
        callId: '',
        content: 'error: $message',
        isError: true,
      );
}
