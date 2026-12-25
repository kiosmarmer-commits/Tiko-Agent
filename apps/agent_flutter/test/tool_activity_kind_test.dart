import 'package:agent_flutter/ui/activity/tool_activity_kind.dart';
import 'package:agent_flutter/ui/turn_progress_strip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Tabel T-4 spesifikasi AV v1.1 (termasuk perilaku bawaan `toolIconFor`).
const _expected = <String, ToolActivityKind>{
  'write_file': ToolActivityKind.fileWrite,
  'patch_file': ToolActivityKind.fileWrite,
  'edit_file': ToolActivityKind.fileWrite,
  'delete_file': ToolActivityKind.fileRead,
  'move_copy': ToolActivityKind.generic,
  'read_file': ToolActivityKind.fileRead,
  'list_dir': ToolActivityKind.fileRead,
  'search_files': ToolActivityKind.fileRead,
  'web_search': ToolActivityKind.web,
  'web_fetch': ToolActivityKind.web,
  'fetch_url': ToolActivityKind.web,
  'bash': ToolActivityKind.shell,
  'run_command': ToolActivityKind.shell,
  'shell_exec': ToolActivityKind.shell,
  'memory_store': ToolActivityKind.memory,
  'read_memory': ToolActivityKind.fileRead,
  'mcp_github_list_issues': ToolActivityKind.mcp,
  'mcp_github_write_issue': ToolActivityKind.fileWrite,
  'mcp_browser_fetch': ToolActivityKind.mcp,
  'build_project': ToolActivityKind.generic,
  'grep': ToolActivityKind.generic,
  'truncate_log': ToolActivityKind.shell,
};

/// Ikon `toolIconFor` yang diharapkan untuk tiap jenis (kecuali approval).
const _iconFor = <ToolActivityKind, IconData>{
  ToolActivityKind.fileWrite: Icons.edit_note_rounded,
  ToolActivityKind.mcp: Icons.extension_outlined,
  ToolActivityKind.fileRead: Icons.description_outlined,
  ToolActivityKind.web: Icons.travel_explore_outlined,
  ToolActivityKind.shell: Icons.terminal_outlined,
  ToolActivityKind.memory: Icons.psychology_outlined,
  ToolActivityKind.generic: Icons.build_outlined,
};

void main() {
  group('toolActivityKindFor', () {
    _expected.forEach((name, kind) {
      test('$name -> ${kind.name}', () {
        expect(toolActivityKindFor(name), kind);
      });
    });

    test('approvalPhase mengalahkan nama tool', () {
      expect(
        toolActivityKindFor('write_file', approvalPhase: true),
        ToolActivityKind.approval,
      );
      expect(
        toolActivityKindFor(null, approvalPhase: true),
        ToolActivityKind.approval,
      );
    });

    test('null, kosong, dan huruf besar', () {
      expect(toolActivityKindFor(null), ToolActivityKind.generic);
      expect(toolActivityKindFor(''), ToolActivityKind.generic);
      expect(toolActivityKindFor('READ_FILE'), ToolActivityKind.fileRead);
    });
  });

  group('konsisten dengan toolIconFor', () {
    _expected.forEach((name, kind) {
      test(name, () {
        expect(toolIconFor(name), _iconFor[kind]);
      });
    });
  });
}
