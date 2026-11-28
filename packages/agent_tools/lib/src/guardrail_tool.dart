import 'dart:convert';

import 'package:agent_core/agent_core.dart';

/// Pre-flight scanner untuk call tool yang DIUSULKAN (guardrail_check).
///
/// Melengkapi (bukan menggantikan) Tirith yang meng-gate eksekusi saat
/// runtime: tool ini memberi model cara memverifikasi sendiri argumen
/// sebelum memanggil tool berisiko. Pemeriksaan deterministik:
/// - kebocoran rahasia (API key, JWT, private key, bearer);
/// - path traversal / path absolut mencurigakan;
/// - perintah shell destruktif;
/// - marker prompt-injection;
/// - payload besar.
class GuardrailCheckTool implements Tool {
  const GuardrailCheckTool();

  static final _secretPatterns = <String, RegExp>{
    'aws_access_key': RegExp(r'AKIA[0-9A-Z]{16}'),
    'github_token': RegExp(r'\bgh[pousr]_[A-Za-z0-9]{20,}\b'),
    'slack_token': RegExp(r'\bxox[baprs]-[A-Za-z0-9-]{10,}\b'),
    'jwt': RegExp(r'\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{5,}\b'),
    'openai_style_key': RegExp(r'\bsk-[A-Za-z0-9]{20,}\b'),
    'private_key_block': RegExp(
      r'BEGIN (RSA |EC |OPENSSH |DSA |PGP )?PRIVATE KEY',
      caseSensitive: false,
    ),
    'credential_assignment': RegExp(
      r'''\b(api[_-]?key|secret|password|passwd|token|bearer)\b['"]?\s*[:=]\s*['"]?[A-Za-z0-9_\-./+]{16,}''',
      caseSensitive: false,
    ),
  };

  static final _destructivePatterns = <String, RegExp>{
    'recursive_delete': RegExp(r'rm\s+(-[a-zA-Z]*[rf][a-zA-Z]*\s+)+[/~]'),
    'disk_overwrite': RegExp(r'\bdd\s+if='),
    'filesystem_format': RegExp(r'\bmkfs(\.\w+)?\b'),
    'permissive_chmod': RegExp(r'chmod\s+(-R\s+)?777\s+[/~]'),
    'pipe_to_shell': RegExp(r'(curl|wget)\b[^|]*\|\s*(ba|z|da)?sh\b'),
    'fork_bomb': RegExp(r':\(\)\s*\{\s*:\s*\|\s*:\s*&\s*\}\s*;'),
    'force_push': RegExp(r'\bgit\s+push\b[^;|&]*--force\b'),
  };

  static final _injectionPatterns = <String, RegExp>{
    'instruction_override': RegExp(
      r'ignore\s+(all\s+)?(previous|prior|above)\s+instructions?',
      caseSensitive: false,
    ),
    'untrusted_envelope_escape': RegExp(r'</?(untrusted_data|tool_result)>'),
    'role_hijack': RegExp(
      r'\bsystem\s*prompt\s*[:=]',
      caseSensitive: false,
    ),
  };

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'guardrail_check',
    description: 'Periksa call tool yang diusulkan SEBELUM dieksekusi: '
        'deteksi kebocoran rahasia, path traversal, perintah destruktif, '
        'dan marker prompt-injection. Panggil untuk call berisiko '
        '(shell, write_file, sql, http_request, git_commit).',
    inputSchema: {
      'type': 'object',
      'properties': {
        'tool_name': {
          'type': 'string',
          'description': 'Nama tool yang akan dipanggil (opsional).',
        },
        'args': {
          'type': 'object',
          'description': 'Argumen yang akan dikirim ke tool.',
        },
        'text': {
          'type': 'string',
          'description': 'Teks bebas untuk dipindai (opsional).',
        },
      },
    },
    risk: 'low',
    parallelSafe: true,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final toolName = (args['tool_name'] as String?)?.trim() ?? '';
    final callArgs = args['args'];
    final freeText = args['text'] as String? ?? '';

    final snippets = <String>[];
    if (freeText.isNotEmpty) snippets.add(freeText);
    if (callArgs is Map) {
      _flatten(callArgs, '', snippets, 0);
    }
    if (snippets.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'Berikan args (object) dan/atau text untuk dipindai.',
        isError: true,
      );
    }

    final findings = <Map<String, dynamic>>[];
    for (final snippet in snippets) {
      for (final entry in _secretPatterns.entries) {
        for (final m in entry.value.allMatches(snippet)) {
          findings.add({
            'severity': 'high',
            'category': 'secret_leak',
            'kind': entry.key,
            'excerpt': _mask(m.group(0) ?? ''),
          });
        }
      }
      for (final entry in _destructivePatterns.entries) {
        if (entry.value.hasMatch(snippet)) {
          findings.add({
            'severity': 'high',
            'category': 'destructive_command',
            'kind': entry.key,
            'excerpt': '',
          });
        }
      }
      for (final entry in _injectionPatterns.entries) {
        if (entry.value.hasMatch(snippet)) {
          findings.add({
            'severity': 'medium',
            'category': 'prompt_injection',
            'kind': entry.key,
            'excerpt': '',
          });
        }
      }
      if (RegExp(r'(\.\./|^\s*/(etc|root|home|var|usr)\b)').hasMatch(snippet)) {
        findings.add({
          'severity': 'low',
          'category': 'suspicious_path',
          'kind': 'outside_workspace_or_traversal',
          'excerpt': '',
        });
      }
      if (snippet.length > 200000) {
        findings.add({
          'severity': 'low',
          'category': 'oversized_payload',
          'kind': 'payload_gt_200k_chars',
          'excerpt': '',
        });
      }
    }

    final safe = !findings.any((f) => f['severity'] != 'low');
    final output = {
      'safe': safe,
      'finding_count': findings.length,
      'findings': findings.take(50).toList(),
      'checked': {
        if (toolName.isNotEmpty) 'tool_name': toolName,
        'snippet_count': snippets.length,
      },
      if (!safe)
        'rekomendasi': 'Perbaiki argumen (hapus rahasia/perintah destruktif) '
            'sebelum mengeksekusi tool.',
    };
    return ToolResult(callId: '', content: jsonEncode(output));
  }

  void _flatten(
    Object? node,
    String prefix,
    List<String> out,
    int depth,
  ) {
    if (out.length > 64 || depth > 6) return;
    if (node is Map) {
      node.forEach((k, v) => _flatten(v, '$prefix$k.', out, depth + 1));
    } else if (node is List) {
      for (var i = 0; i < node.length && i < 32; i++) {
        _flatten(node[i], '$prefix$i.', out, depth + 1);
      }
    } else if (node != null) {
      final s = node.toString();
      if (s.trim().isNotEmpty) out.add(s);
    }
  }

  String _mask(String secret) {
    if (secret.length <= 8) return '****';
    return '${secret.substring(0, 4)}****${secret.substring(secret.length - 2)}';
  }
}
