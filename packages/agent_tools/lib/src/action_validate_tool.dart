import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

import 'path_safety.dart';

/// Validasi pasca-aksi (post-facto) ala GoEx: setelah agen menulis/mengubah
/// file, model memverifikasi HASILnya terhadap ekspektasi. Bila gagal, model
/// diarahkan ke undo/rollback yang tersedia.
///
/// Melengkapi: effect_preview (pra-eksekusi), invariant_check (invarian yang
/// dideklarasikan sebelumnya), undo/rollback_checkpoint (pemulihan).
class ActionValidateTool implements Tool {
  const ActionValidateTool();

  static const _maxFileBytes = 2 * 1024 * 1024;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'action_validate',
    description: 'Validasi hasil aksi yang BARU dilakukan (post-facto): '
        'cek file yang diharapkan ada, berisi / tidak berisi teks tertentu. '
        'Panggil setelah write_file/patch_file/shell yang mengubah file; '
        'bila gagal, batalkan lewat undo atau rollback_checkpoint.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'description': {
          'type': 'string',
          'description': 'Deskripsi aksi yang divalidasi (opsional).',
        },
        'expectations': {
          'type': 'array',
          'description': 'Daftar ekspektasi file.',
          'items': {
            'type': 'object',
            'properties': {
              'path': {
                'type': 'string',
                'description': 'Path relatif workspace.',
              },
              'exists': {
                'type': 'boolean',
                'description': 'Harus ada (default true).',
              },
              'contains': {
                'type': 'string',
                'description': 'Teks yang harus ada di file.',
              },
              'not_contains': {
                'type': 'string',
                'description': 'Teks yang tidak boleh ada di file.',
              },
              'min_bytes': {
                'type': 'integer',
                'description': 'Ukuran minimum file (byte).',
              },
            },
            'required': ['path'],
          },
        },
      },
      'required': ['expectations'],
    },
    risk: 'low',
    parallelSafe: true,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final rawExpectations = args['expectations'];
    if (rawExpectations is! List || rawExpectations.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'expectations wajib berupa array tidak kosong',
        isError: true,
      );
    }
    if (rawExpectations.length > 32) {
      return const ToolResult(
        callId: '',
        content: 'maksimal 32 ekspektasi per validasi',
        isError: true,
      );
    }

    final results = <Map<String, dynamic>>[];
    for (final raw in rawExpectations) {
      if (raw is! Map) {
        results.add({'ok': false, 'detail': 'ekspektasi bukan object'});
        continue;
      }
      final expectation = Map<String, dynamic>.from(raw);
      results.add(_checkOne(expectation, ctx.workspacePath));
    }

    final passed = results.every((r) => r['ok'] == true);
    final output = {
      'pass': passed,
      'total': results.length,
      'failed': results.where((r) => r['ok'] != true).length,
      'results': results,
      if (!passed)
        'undo_hint': 'Aksi tidak sesuai ekspektasi: pertimbangkan undo '
            '(ledger) atau rollback_checkpoint untuk membatalkan, lalu ulangi.',
    };
    return ToolResult(callId: '', content: jsonEncode(output));
  }

  Map<String, dynamic> _checkOne(
    Map<String, dynamic> expectation,
    String workspacePath,
  ) {
    final rawPath = (expectation['path'] as String?)?.trim() ?? '';
    if (rawPath.isEmpty) {
      return {'ok': false, 'detail': 'path kosong'};
    }
    final resolved = PathSafety.resolveInRoot(workspacePath, rawPath);
    if (resolved == null) {
      return {
        'ok': false,
        'path': rawPath,
        'detail': 'path di luar workspace',
      };
    }
    final file = File(resolved);
    final mustExist = expectation['exists'] as bool? ?? true;
    final exists = file.existsSync();

    if (!exists) {
      if (!mustExist) {
        return {'ok': true, 'path': rawPath, 'detail': 'absen sesuai harapan'};
      }
      return {'ok': false, 'path': rawPath, 'detail': 'file tidak ada'};
    }
    if (!mustExist) {
      return {'ok': false, 'path': rawPath, 'detail': 'file diharapkan absen'};
    }

    final stat = file.statSync();
    final minBytes = (expectation['min_bytes'] as num?)?.toInt();
    if (minBytes != null && stat.size < minBytes) {
      return {
        'ok': false,
        'path': rawPath,
        'detail': 'ukuran ${stat.size}B < min_bytes $minBytes',
      };
    }

    String content;
    try {
      final size = file.lengthSync();
      if (size > _maxFileBytes) {
        return {
          'ok': false,
          'path': rawPath,
          'detail': 'file >2MB, pemeriksaan contains dilewati',
        };
      }
      content = file.readAsStringSync();
    } on FileSystemException catch (e) {
      return {'ok': false, 'path': rawPath, 'detail': 'gagal baca: $e'};
    }

    final contains = expectation['contains'] as String?;
    if (contains != null && contains.isNotEmpty && !content.contains(contains)) {
      return {
        'ok': false,
        'path': rawPath,
        'detail': "tidak mengandung '${_truncate(contains)}'",
      };
    }
    final notContains = expectation['not_contains'] as String?;
    if (notContains != null &&
        notContains.isNotEmpty &&
        content.contains(notContains)) {
      return {
        'ok': false,
        'path': rawPath,
        'detail': "masih mengandung '${_truncate(notContains)}'",
      };
    }
    return {'ok': true, 'path': rawPath, 'detail': 'sesuai'};
  }

  String _truncate(String s) =>
      s.length > 60 ? '${s.substring(0, 57)}...' : s;
}
