import 'package:agent_core/agent_core.dart';

/// G3 (docs/39) — todo list per-sesi ala OpenCode (`todowrite`/`todoread`):
/// checklist task model-visible selama eksekusi panjang, dilaporkan ke
/// TUI/GUI lewat event `todo.updated` (host yang subscribe).
///
/// Berbeda dari `plan_task` (rencana one-shot dari planner) dan mission
/// board (orkestrasi multi-bot): todo ini adalah papan progres ringan
/// milik model untuk SATU sesi.
class TodoStore {
  final Map<String, List<TodoItem>> _bySession = {};

  /// Batas jumlah item per sesi (anti-pembengkakan konteks).
  static const maxItems = 64;

  List<TodoItem> get(String sessionKey) =>
      List.unmodifiable(_bySession[sessionKey] ?? const []);

  /// Ganti seluruh list sesi (kontrak write-replaces ala OpenCode).
  /// Melempar [ArgumentError] untuk input tidak valid.
  void set(String sessionKey, List<TodoItem> items) {
    if (items.length > maxItems) {
      throw ArgumentError(
        'todo maksimal $maxItems item (diberikan ${items.length})',
      );
    }
    _bySession[sessionKey] = List.of(items);
  }

  void clear(String sessionKey) => _bySession.remove(sessionKey);
}

class TodoItem {
  const TodoItem({
    required this.content,
    required this.status,
  });

  factory TodoItem.fromMap(Object? raw) {
    if (raw is! Map) {
      throw ArgumentError('item todo harus berupa object');
    }
    final content = raw['content']?.toString().trim() ?? '';
    final status = raw['status']?.toString().trim().toLowerCase();
    if (content.isEmpty || content.length > 500) {
      throw ArgumentError('content todo wajib 1..500 karakter');
    }
    const allowed = {'pending', 'in_progress', 'completed', 'cancelled'};
    if (status == null || !allowed.contains(status)) {
      throw ArgumentError(
        'status todo harus salah satu dari: ${allowed.join(", ")}',
      );
    }
    return TodoItem(content: content, status: status);
  }

  final String content;
  final String status;

  Map<String, String> toMap() => {'content': content, 'status': status};

  String mark(String sessionLabel) {
    const icon = {
      'pending': '○',
      'in_progress': '◐',
      'completed': '●',
      'cancelled': '×',
    };
    return '${icon[status] ?? '○'} [$status] $content';
  }
}

class TodoWriteTool implements Tool {
  TodoWriteTool(this._store, {this.onUpdated});
  final TodoStore _store;

  /// Callback opsional (host/GUI): dipanggil setelah list diganti.
  final void Function(String sessionKey, List<TodoItem> items)? onUpdated;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'todo_write',
        description:
            'Tulis/ganti checklist todo untuk sesi ini (write-replaces). '
            'Status: pending|in_progress|completed|cancelled. Pakai untuk '
            'melaporkan progres multi-langkah secara transparan.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'items': {
              'type': 'array',
              'items': {
                'type': 'object',
                'properties': {
                  'content': {'type': 'string'},
                  'status': {'type': 'string'},
                },
                'required': ['content', 'status'],
              },
            },
          },
          'required': ['items'],
        },
        risk: 'low',
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final raw = args['items'];
    if (raw is! List) {
      return const ToolResult(
        callId: '',
        content: 'items wajib berupa array',
        isError: true,
      );
    }
    final items = <TodoItem>[];
    for (final entry in raw) {
      try {
        items.add(TodoItem.fromMap(entry));
      } on ArgumentError catch (e) {
        return ToolResult(
          callId: '',
          content: 'item tidak valid: ${e.message}',
          isError: true,
        );
      }
    }
    try {
      _store.set(ctx.session.id, items);
    } on ArgumentError catch (e) {
      return ToolResult(callId: '', content: '${e.message}', isError: true);
    }
    onUpdated?.call(ctx.session.id, items);
    final inProgress = items.where((i) => i.status == 'in_progress').length;
    return ToolResult(
      callId: '',
      content:
          'todo diperbarui: ${items.length} item ($inProgress berjalan)\n'
          '${items.map((i) => i.mark(ctx.session.id)).join('\n')}',
    );
  }
}

class TodoReadTool implements Tool {
  TodoReadTool(this._store);
  final TodoStore _store;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'todo_read',
        description: 'Baca checklist todo sesi ini (jika ada).',
        inputSchema: {'type': 'object', 'properties': {}},
        risk: 'low',
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final items = _store.get(ctx.session.id);
    if (items.isEmpty) {
      return const ToolResult(
        callId: '',
        content: '(belum ada todo — tulis dengan todo_write)',
      );
    }
    return ToolResult(
      callId: '',
      content: items.map((i) => i.mark(ctx.session.id)).join('\n'),
    );
  }
}
