// content_calendar (docs/69): kalender posting commerce — antrean konten
// per platform dengan jadwal (ISO 8601) dan status. Disimpan JSON di
// workspace (.social_calendar/calendar.json) — pola state feed_check.
// Aksi: add | list | due | mark | remove. Integrasi scheduler: cron job
// (agent_scheduler) memanggil `due` lalu `social_post` per item, lalu
// `mark` posted/failed — docs/69 §4. Tanpa dependensi; deterministik
// (clock injectable untuk test).

import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

import 'social_common.dart';

/// Aksi kalender:
/// - add: platform, text, scheduled_at (ISO8601), title?, media?, link?
/// - list: [status filter]
/// - due: item berstatus scheduled dengan scheduled_at <= now
/// - mark: id + status (scheduled|posted|failed|cancelled) + post_id?/url?
/// - remove: id
class ContentCalendarTool implements Tool {
  ContentCalendarTool({
    this.env,
    DateTime Function()? clock,
  }) : _clock = clock;

  final Map<String, String>? env;

  /// Clock injectable (test deterministik); default UTC sekarang.
  final DateTime Function()? _clock;

  DateTime _now() => (_clock ?? () => DateTime.now().toUtc())();

  static const String _dirName = '.social_calendar';
  static const String _fileName = 'calendar.json';
  static const int _maxEntries = 500;
  static const Set<String> _statuses = {
    'scheduled',
    'posted',
    'failed',
    'cancelled',
  };

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'content_calendar',
        description:
            'Kalender posting commerce: antrean konten per platform '
            'dengan jadwal ISO8601 dan status. Aksi add|list|due|mark|'
            'remove. Dipakai bersama cron/scheduler: due → social_post → '
            'mark. State JSON di workspace .social_calendar/.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'description': 'add | list | due | mark | remove.',
            },
            'platform': {
              'type': 'string',
              'description': 'add: platform tujuan posting.',
            },
            'text': {
              'type': 'string',
              'description': 'add: teks/kCaption konten.',
            },
            'scheduled_at': {
              'type': 'string',
              'description': 'add: jadwal ISO8601 (mis. 2026-12-20T09:00:00Z).',
            },
            'title': {'type': 'string'},
            'media': {
              'type': 'array',
              'items': {'type': 'string'},
            },
            'link': {'type': 'string'},
            'status': {
              'type': 'string',
              'description': 'mark: scheduled|posted|failed|cancelled; '
                  'list: filter status.',
            },
            'id': {
              'type': 'string',
              'description': 'mark/remove: id item.',
            },
            'post_id': {
              'type': 'string',
              'description': 'mark: id post hasil social_post.',
            },
            'url': {'type': 'string'},
          },
          'required': ['action'],
        },
        risk: 'low',
        timeoutSec: 15,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = (args['action'] as String? ?? '').trim();
    try {
      switch (action) {
        case 'add':
          return _done(_add(args, ctx));
        case 'list':
          return _done(_list(args, ctx));
        case 'due':
          return _done(_due(ctx));
        case 'mark':
          return _done(_mark(args, ctx));
        case 'remove':
          return _done(_remove(args, ctx));
      }
      return ToolResult(
        callId: '',
        content: socialResultErr(
          'action harus add|list|due|mark|remove',
        ),
        isError: true,
      );
    } on SocialError catch (e) {
      return ToolResult(
        callId: '',
        content: socialResultErr(e.message),
        isError: true,
      );
    } catch (e) {
      return ToolResult(
        callId: '',
        content: socialResultErr('content_calendar error: $e'),
        isError: true,
      );
    }
  }

  ToolResult _done(Map<String, dynamic> data) => ToolResult(
        callId: '',
        content: socialResultOk('calendar', data),
      );

  File _storeFile(String workspace) {
    final dir = Directory(
      workspace.endsWith('/')
          ? '$workspace$_dirName'
          : '$workspace/$_dirName',
    );
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}/$_fileName');
  }

  List<Map<String, dynamic>> _load(File file) {
    if (!file.existsSync()) return [];
    final raw = file.readAsStringSync();
    if (raw.trim().isEmpty) return [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];
    return decoded.whereType<Map<String, dynamic>>().toList();
  }

  void _save(File file, List<Map<String, dynamic>> entries) {
    file.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(entries),
    );
  }

  Map<String, dynamic> _add(Map<String, dynamic> args, ToolContext ctx) {
    final platform = (args['platform'] as String? ?? '').trim();
    final text = (args['text'] as String? ?? '').trim();
    final scheduledAt = (args['scheduled_at'] as String? ?? '').trim();
    if (platform.isEmpty || text.isEmpty || scheduledAt.isEmpty) {
      throw SocialError('add butuh platform, text, dan scheduled_at');
    }
    final parsed = DateTime.tryParse(scheduledAt);
    if (parsed == null) {
      throw SocialError(
        'scheduled_at bukan ISO8601 yang valid: $scheduledAt',
      );
    }
    final file = _storeFile(ctx.workspacePath);
    final entries = _load(file);
    if (entries.length >= _maxEntries) {
      throw SocialError(
        'kalender penuh (maks $_maxEntries) — hapus/remove item lama',
      );
    }
    final id = 'post-${_now().millisecondsSinceEpoch.toRadixString(36)}';
    final entry = <String, dynamic>{
      'id': id,
      'platform': platform,
      'text': text,
      'scheduled_at': parsed.toUtc().toIso8601String(),
      'status': 'scheduled',
      if (args['title'] != null) 'title': '${args['title']}'.trim(),
      if (args['media'] is List)
        'media': (args['media'] as List).map((e) => '$e').toList(),
      if (args['link'] != null) 'link': '${args['link']}'.trim(),
      'created_at': _now().toIso8601String(),
    };
    entries.add(entry);
    _save(file, entries);
    return {'added': id, 'total': entries.length};
  }

  Map<String, dynamic> _list(Map<String, dynamic> args, ToolContext ctx) {
    final status = (args['status'] as String? ?? '').trim();
    final file = _storeFile(ctx.workspacePath);
    final entries = _load(file);
    final filtered = status.isEmpty
        ? entries
        : entries.where((e) => e['status'] == status).toList();
    return {'items': filtered, 'total': entries.length};
  }

  Map<String, dynamic> _due(ToolContext ctx) {
    final file = _storeFile(ctx.workspacePath);
    final entries = _load(file);
    final now = _now();
    final due = <Map<String, dynamic>>[];
    for (final e in entries) {
      if (e['status'] != 'scheduled') continue;
      final at = DateTime.tryParse('${e['scheduled_at']}');
      if (at == null) continue;
      if (at.isBefore(now) || at.isAtSameMomentAs(now)) {
        due.add(e);
      }
    }
    due.sort((a, b) =>
        '${a['scheduled_at']}'.compareTo('${b['scheduled_at']}'));
    return {'items': due.take(20).toList(), 'now': now.toIso8601String()};
  }

  Map<String, dynamic> _mark(Map<String, dynamic> args, ToolContext ctx) {
    final id = (args['id'] as String? ?? '').trim();
    final status = (args['status'] as String? ?? '').trim();
    if (id.isEmpty || !_statuses.contains(status)) {
      throw SocialError(
        'mark butuh id dan status salah satu dari '
        '${_statuses.join('|')}',
      );
    }
    final file = _storeFile(ctx.workspacePath);
    final entries = _load(file);
    for (final e in entries) {
      if (e['id'] == id) {
        e['status'] = status;
        if (args['post_id'] != null) e['post_id'] = '${args['post_id']}'.trim();
        if (args['url'] != null) e['url'] = '${args['url']}'.trim();
        e['updated_at'] = _now().toIso8601String();
        _save(file, entries);
        return {'marked': id, 'status': status};
      }
    }
    throw SocialError('id tidak ditemukan: $id');
  }

  Map<String, dynamic> _remove(Map<String, dynamic> args, ToolContext ctx) {
    final id = (args['id'] as String? ?? '').trim();
    if (id.isEmpty) throw SocialError('remove butuh id');
    final file = _storeFile(ctx.workspacePath);
    final entries = _load(file);
    final before = entries.length;
    entries.removeWhere((e) => e['id'] == id);
    if (entries.length == before) {
      throw SocialError('id tidak ditemukan: $id');
    }
    _save(file, entries);
    return {'removed': id, 'total': entries.length};
  }
}
