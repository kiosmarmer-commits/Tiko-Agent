import 'dart:async';
import 'dart:convert';

import 'package:agent_core/agent_core.dart';

import 'registry.dart';

/// Harness evaluasi tool stateful (ala BFCL/tau2-bench): menjalankan
/// serangkaian test case terhadap tool yang TERDAFTAR secara berurutan,
/// dengan substitusi variabel antar-case (`{{nama_var}}` dan
/// `{{steps.N.field.subfield}}` dari hasil case sebelumnya).
///
/// Dipakai untuk menguji tool buatan tool_forge/tool_maker sebelum
/// dipakai produksi, serta untuk regresi tool bawaan.
class ToolEvalTool implements Tool {
  ToolEvalTool({required this.registry});

  final ToolRegistry registry;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'tool_eval',
    description: 'Uji tool secara stateful: jalankan daftar test case '
        'berurutan terhadap tool terdaftar ber-risk low; hasil case '
        'sebelumnya bisa dipakai case berikutnya via {{nama_var}} (dari '
        'save.var) atau {{steps.N.field}} (dari output JSON case ke-N). '
        'Laporkan pass/fail. Tool ber-risk medium ke atas TIDAK bisa '
        'dievaluasi lewat sini — gunakan verifikasi manual.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'cases': {
          'type': 'array',
          'description': 'Daftar test case berurutan.',
          'items': {
            'type': 'object',
            'properties': {
              'name': {'type': 'string'},
              'tool': {'type': 'string', 'description': 'Nama tool terdaftar.'},
              'args': {
                'type': 'object',
                'description': 'Argumen; string boleh memuat {{var}}.',
              },
              'expect_contains': {
                'type': 'string',
                'description': 'Substring yang harus ada di output.',
              },
              'expect_error': {
                'type': 'boolean',
                'description': 'True bila output diharapkan error.',
              },
              'save': {
                'type': 'object',
                'description':
                    'Simpan hasil: {var: nama, path: "a.b.c" ke JSON output}.',
                'properties': {
                  'var': {'type': 'string'},
                  'path': {'type': 'string'},
                },
                'required': ['var', 'path'],
              },
            },
            'required': ['tool'],
          },
        },
      },
      'required': ['cases'],
    },
    risk: 'medium',
    timeoutSec: 120,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final rawCases = args['cases'];
    if (rawCases is! List || rawCases.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'cases wajib berupa array tidak kosong',
        isError: true,
      );
    }
    if (rawCases.length > 50) {
      return const ToolResult(
        callId: '',
        content: 'maksimal 50 case per evaluasi',
        isError: true,
      );
    }
    final vars = <String, Object?>{};
    final stepOutputs = <Map<String, dynamic>>[];
    final results = <Map<String, dynamic>>[];
    var passed = 0;

    for (var i = 0; i < rawCases.length; i++) {
      final raw = rawCases[i];
      if (raw is! Map) {
        results.add({'step': i, 'ok': false, 'error': 'case bukan object'});
        continue;
      }
      final case_ = Map<String, dynamic>.from(raw);
      final toolName = (case_['tool'] as String?)?.trim() ?? '';
      final label = (case_['name'] as String?)?.trim() ?? 'step_$i';

      final tool = registry.get(toolName);
      if (tool == null) {
        results.add({
          'step': i,
          'name': label,
          'tool': toolName,
          'ok': false,
          'error': 'tool tidak terdaftar: $toolName',
        });
        continue;
      }
      // Fail-closed: hanya tool ber-risk low yang boleh dieksekusi di
      // sini — eksekusi nested tidak melewati PermissionGate/Tirith,
      // jadi tool dengan efek samping tidak boleh dicapai dari meta-tool.
      if (tool.spec.risk != 'low') {
        results.add({
          'step': i,
          'name': label,
          'tool': toolName,
          'ok': false,
          'error': 'tool ber-risk ${tool.spec.risk} tidak dapat dievaluasi '
              'lewat tool_eval (hanya risk low)',
        });
        continue;
      }

      final rawArgs = case_['args'];
      final Map<String, dynamic> resolvedArgs;
      if (rawArgs == null) {
        resolvedArgs = <String, dynamic>{};
      } else if (rawArgs is Map) {
        resolvedArgs = Map<String, dynamic>.from(rawArgs);
      } else {
        results.add({
          'step': i,
          'name': label,
          'tool': toolName,
          'ok': false,
          'error': 'args harus object',
        });
        continue;
      }
      final substituted = _substitute(resolvedArgs, vars, stepOutputs);

      final validationError = registry.validateArgs(toolName, substituted);
      if (validationError != null) {
        results.add({
          'step': i,
          'name': label,
          'tool': toolName,
          'ok': false,
          'error': 'Invalid arguments: $validationError',
        });
        continue;
      }

      ToolResult out;
      try {
        out = await tool
            .run(substituted, ctx)
            .timeout(Duration(seconds: tool.spec.timeoutSec));
      } on TimeoutException {
        out = ToolResult(
          callId: '',
          content: 'timeout setelah ${tool.spec.timeoutSec}s',
          isError: true,
        );
      } catch (e) {
        out = ToolResult(callId: '', content: '$e', isError: true);
      }

      Map<String, dynamic> parsedJson;
      try {
        parsedJson = jsonDecode(out.content) as Map<String, dynamic>;
      } catch (_) {
        parsedJson = const {};
      }
      stepOutputs.add(parsedJson);

      final expectError = case_['expect_error'] as bool? ?? false;
      final expectContains = case_['expect_contains'] as String?;
      var ok = out.isError == expectError;
      String? errorDetail;
      if (ok && expectContains != null && expectContains.isNotEmpty) {
        if (!out.content.contains(expectContains)) {
          ok = false;
          errorDetail = "output tidak mengandung '${_truncate(expectContains)}'";
        }
      }

      final save = case_['save'];
      if (save is Map) {
        final varName = (save['var'] as String?)?.trim() ?? '';
        final path = (save['path'] as String?)?.trim() ?? '';
        if (varName.isNotEmpty && path.isNotEmpty) {
          vars[varName] = _extract(parsedJson, path);
        }
      }

      if (ok) passed++;
      results.add({
        'step': i,
        'name': label,
        'tool': toolName,
        'ok': ok,
        if (errorDetail != null) 'error': errorDetail,
        if (!ok && errorDetail == null && out.isError)
          'error': _truncate(out.content, limit: 300),
        'excerpt': _truncate(out.content, limit: 200),
      });
    }

    final output = {
      'total': rawCases.length,
      'passed': passed,
      'failed': rawCases.length - passed,
      'all_passed': passed == rawCases.length,
      'results': results,
    };
    return ToolResult(callId: '', content: jsonEncode(output));
  }

  Map<String, dynamic> _substitute(
    Map<String, dynamic> args,
    Map<String, Object?> vars,
    List<Map<String, dynamic>> stepOutputs,
  ) {
    Object? walk(Object? node) {
      if (node is String) {
        final full = _template(node, vars, stepOutputs);
        if (!identical(full, node)) return full;
        return node;
      }
      if (node is Map) {
        return node.map((k, v) => MapEntry('$k', walk(v)));
      }
      if (node is List) {
        return [for (final v in node) walk(v)];
      }
      return node;
    }

    return args.map((k, v) => MapEntry(k, walk(v)));
  }

  /// Ganti setiap kemunculan {{...}}; bila seluruh string adalah satu
  /// templat, kembalikan nilai aslinya (bisa non-string). Mengembalikan
  /// objek [node] yang sama bila tidak ada templat.
  Object? _template(
    String s,
    Map<String, Object?> vars,
    List<Map<String, dynamic>> stepOutputs,
  ) {
    final single = RegExp(r'^\{\{([^{}]+)\}\}$').firstMatch(s.trim());
    if (single != null) {
      return _resolve(single.group(1)!.trim(), vars, stepOutputs) ?? s;
    }
    return s.replaceAllMapped(RegExp(r'\{\{([^{}]+)\}\}'), (m) {
      final v = _resolve(m.group(1)!.trim(), vars, stepOutputs);
      return v == null ? m.group(0)! : '$v';
    });
  }

  Object? _resolve(
    String expr,
    Map<String, Object?> vars,
    List<Map<String, dynamic>> stepOutputs,
  ) {
    if (expr.startsWith('steps.')) {
      final parts = expr.split('.');
      if (parts.length < 2) return null;
      final idx = int.tryParse(parts[1]);
      if (idx == null || idx < 0 || idx >= stepOutputs.length) return null;
      return _extract(stepOutputs[idx], parts.sublist(2).join('.'));
    }
    if (vars.containsKey(expr)) return vars[expr];
    return _extract(vars, expr);
  }

  Object? _extract(Map<String, dynamic> json, String dotPath) {
    Object? cur = json;
    for (final part in dotPath.split('.')) {
      if (part.isEmpty) continue;
      if (cur is Map && cur.containsKey(part)) {
        cur = cur[part];
      } else if (cur is List) {
        final idx = int.tryParse(part);
        if (idx == null || idx < 0 || idx >= cur.length) return null;
        cur = cur[idx];
      } else {
        return null;
      }
    }
    return cur;
  }

  String _truncate(String s, {int limit = 120}) {
    final oneLine = s.replaceAll('\n', ' ');
    if (oneLine.length <= limit) return oneLine;
    return '${oneLine.substring(0, limit - 3)}...';
  }
}
