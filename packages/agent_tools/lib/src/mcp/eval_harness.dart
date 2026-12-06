import 'dart:convert';
import 'dart:io';

import 'stdio_client.dart' show McpToolServer;

/// Harness evaluasi MCP-level (M2, docs/35 §5): kasus terprogram ala
/// MCP-Universe/MCPMark (arXiv 2508.14704; ICLR 2026) versi deterministik —
/// setiap kasus memanggil tool MCP nyata di server terdaftar dan diverifikasi
/// secara programatik (path JSON → ekspektasi), bukan LLM-as-judge.
///
/// Prinsip:
/// - **Deterministik**: tanpa stokastisitas; urutan kasus dieksekusi berurut.
/// - **Fail-closed**: tool tidak ditemukan, error transport, atau ekspektasi
///   gagal = kasus gagal; harness tidak pernah melempar exception ke pemanggil.
/// - **Runner-agnostic**: bekerja dengan kontrak [McpToolServer] (stdio dan
///   Streamable HTTP), sehingga server nyata dari config `mcp.servers` maupun
///   server loopback test memakai jalur yang sama.
class McpEvalHarness {
  McpEvalHarness({required this.server});

  final McpToolServer server;

  /// Jalankan semua kasus; kembalikan ringkasan. Never-raises.
  Future<McpEvalSummary> evaluate(List<McpEvalCase> cases) async {
    final results = <McpEvalCaseResult>[];
    var passed = 0;
    var failed = 0;
    try {
      await server.start();
    } catch (_) {
      // best-effort — kegagalan start dibiarkan terdeteksi per-kasus.
    }
    for (final c in cases) {
      try {
        final detailed = await server.callToolDetailed(c.tool, c.args);
        final failure = c.verify(detailed.text);
        if (failure == null) {
          passed++;
          results.add(McpEvalCaseResult(caseId: c.id, ok: true));
        } else {
          failed++;
          results.add(McpEvalCaseResult(caseId: c.id, ok: false, detail: failure));
        }
      } catch (e) {
        failed++;
        results.add(McpEvalCaseResult(
          caseId: c.id,
          ok: false,
          detail: 'exception: ${e.runtimeType}',
        ));
      }
    }
    try {
      await server.close();
    } catch (_) {
      // best-effort — kegagalan close tidak mengubah hasil eval.
    }
    return McpEvalSummary(
      total: cases.length,
      passed: passed,
      failed: failed,
      cases: results,
    );
  }

  /// Muat korpus dari file JSON: `[{id, tool, args, expect: {path: value}}]`.
  /// Field ekspektasi khusus:
  /// - `<path>` → nilai persis (setelah jsonDecode output)
  /// - `<path>~` → contains (string atau elemen list)
  /// - `output~` → contains pada teks mentah (tanpa jsonDecode)
  static List<McpEvalCase> loadCorpus(String path) {
    final raw = File(path).readAsStringSync();
    return parseCorpus(raw);
  }

  static List<McpEvalCase> parseCorpus(String raw) {
    final list = jsonDecode(raw) as List<dynamic>;
    return [
      for (final item in list)
        McpEvalCase(
          id: (item as Map<String, dynamic>)['id'] as String? ?? 'case',
          tool: item['tool'] as String? ?? '',
          args: Map<String, dynamic>.from(item['args'] as Map? ?? const {}),
          expect: Map<String, dynamic>.from(
              item['expect'] as Map? ?? const {}),
        ),
    ];
  }
}

/// Satu kasus eval: panggil [tool] dengan [args], verifikasi [expect].
class McpEvalCase {
  const McpEvalCase({
    required this.id,
    required this.tool,
    this.args = const {},
    this.expect = const {},
  });

  final String id;
  final String tool;
  final Map<String, dynamic> args;

  /// Kunci = path dot (mis. `structured.items.0.name`), dengan dukungan:
  /// - akhiran `~` → contains
  /// - kunci `output~` → contains pada teks mentah
  /// - kunci `output` → kesamaan penuh teks mentah
  final Map<String, dynamic> expect;

  /// Null bila lulus; pesan kegagalan bila tidak.
  String? verify(String outputText) {
    for (final entry in expect.entries) {
      final key = entry.key;
      final want = entry.value;
      final isContains = key.endsWith('~');
      final path = isContains ? key.substring(0, key.length - 1) : key;
      if (path == 'output') {
        final ok = isContains
            ? outputText.contains(want.toString())
            : outputText.trim() == want.toString();
        if (!ok) return '$key: teks output tidak cocok';
        continue;
      }
      dynamic decoded;
      try {
        decoded = jsonDecode(outputText);
      } catch (_) {
        return '$key: output bukan JSON valid';
      }
      dynamic value = decoded;
      if (path.isNotEmpty) {
        for (final seg in path.split('.')) {
          if (value is Map && value.containsKey(seg)) {
            value = value[seg];
          } else if (value is List) {
            final idx = int.tryParse(seg);
            if (idx == null || idx >= value.length) {
              return '$key: path tidak ditemukan';
            }
            value = value[idx];
          } else {
            return '$key: path tidak ditemukan';
          }
        }
      }
      final ok = isContains ? _contains(value, want) : _equals(value, want);
      if (!ok) return '$key: got=$value want=$want';
    }
    return null;
  }

  static bool _equals(dynamic got, dynamic want) {
    if (got is num && want is num) return got == want;
    return got.toString() == want.toString();
  }

  static bool _contains(dynamic got, dynamic want) {
    if (got is String) return got.contains(want.toString());
    if (got is List) {
      return got.any((e) => e.toString() == want.toString());
    }
    return false;
  }
}

/// Hasil satu kasus.
class McpEvalCaseResult {
  const McpEvalCaseResult({
    required this.caseId,
    required this.ok,
    this.detail,
  });

  final String caseId;
  final bool ok;
  final String? detail;

  Map<String, dynamic> toJson() => {
        'id': caseId,
        'ok': ok,
        if (detail != null) 'detail': detail,
      };
}

/// Ringkasan eksekusi korpus.
class McpEvalSummary {
  const McpEvalSummary({
    required this.total,
    required this.passed,
    required this.failed,
    required this.cases,
  });

  final int total;
  final int passed;
  final int failed;
  final List<McpEvalCaseResult> cases;

  bool get allPassed => failed == 0;

  Map<String, dynamic> toJson() => {
        'total': total,
        'passed': passed,
        'failed': failed,
        'cases': [for (final c in cases) c.toJson()],
      };
}
