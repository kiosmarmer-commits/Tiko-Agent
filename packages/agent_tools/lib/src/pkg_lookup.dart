import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

/// pkg_lookup — cek paket di registry pub.dev | npm | PyPI (GUI-TOOLS-P3).
/// GET-only ke host registry tetap (tanpa URL user) sehingga tidak butuh
/// SSRF guard; mengembalikan versi terbaru/versi spesifik, deskripsi,
/// lisensi, dan tautan. Fail-closed: paket tidak ada -> pesan eksplisit,
/// bukan error jaringan. Klien HTTP dapat disuntik untuk test deterministik.
class PkgLookupTool implements Tool {
  PkgLookupTool({http.Client? client}) : _client = client;

  final http.Client? _client;

  /// Nama paket: pub `foo_bar`, npm `@scope/name`, pypi `foo-bar`.
  static final _nameRe = RegExp(r'^@?[A-Za-z0-9][A-Za-z0-9._/-]*$');

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'pkg_lookup',
    description:
        'Cek paket di registry pub.dev | npm | pypi: versi terbaru atau '
        'versi spesifik, deskripsi, lisensi, tautan. Untuk memverifikasi '
        'dependensi sebelum merekomendasikan/menambahkannya ke proyek.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'ecosystem': {
          'type': 'string',
          'enum': ['pub', 'npm', 'pypi'],
        },
        'package': {
          'type': 'string',
          'description': 'Nama paket (npm boleh @scope/name).',
        },
        'version': {
          'type': 'string',
          'description': 'Versi spesifik (opsional; default terbaru).',
        },
      },
      'required': ['ecosystem', 'package'],
    },
    risk: 'low',
    timeoutSec: 15,
  );

  Uri _uri(String ecosystem, String package, String? version) {
    switch (ecosystem) {
      case 'pub':
        return Uri.parse(
            'https://pub.dev/api/packages/$package${version == null ? '' : '/$version'}');
      case 'npm':
        return Uri.parse(
            'https://registry.npmjs.org/$package${version == null ? '' : '/$version'}');
      case 'pypi':
        return Uri.parse(
            'https://pypi.org/pypi/$package/${version == null ? '' : '$version/'}json');
      default:
        throw ArgumentError("ecosystem harus 'pub' | 'npm' | 'pypi'");
    }
  }

  String _describe(String ecosystem, Map<String, dynamic> data) {
    switch (ecosystem) {
      case 'pub':
        final latest =
            data['latest'] is Map<String, dynamic>
                ? data['latest'] as Map<String, dynamic>
                : data;
        final pubspec =
            latest['pubspec'] is Map<String, dynamic>
                ? latest['pubspec'] as Map<String, dynamic>
                : <String, dynamic>{};
        final lines = <String>[
          'name: ${data['name'] ?? pubspec['name'] ?? '?'}',
          'version: ${latest['version'] ?? '?'}',
          if (pubspec['description'] != null)
            'description: ${pubspec['description']}',
          if (latest['published'] != null) 'published: ${latest['published']}',
          if (pubspec['homepage'] != null) 'homepage: ${pubspec['homepage']}',
          if (pubspec['repository'] != null)
            'repository: ${pubspec['repository']}',
          if (pubspec['sdk'] is Map)
            'sdk: ${(pubspec['sdk'] as Map).entries.map((e) => '${e.key} ${e.value}').join(', ')}',
          'url: https://pub.dev/packages/${data['name'] ?? '?'}',
        ];
        return lines.join('\n');
      case 'npm':
        final distTags = data['dist-tags'];
        final version = data['version']?.toString() ??
            (distTags is Map ? '${distTags['latest'] ?? '?'}' : '?');
        final lines = <String>[
          'name: ${data['name'] ?? '?'}',
          'version: $version',
          if (data['description'] != null)
            'description: ${data['description']}',
          if (data['license'] != null) 'license: ${data['license']}',
          if (data['homepage'] != null) 'homepage: ${data['homepage']}',
          if (distTags is Map)
            'dist-tags: ${distTags.entries.map((e) => '${e.key}=${e.value}').join(', ')}',
          'url: https://www.npmjs.com/package/${data['name'] ?? '?'}',
        ];
        return lines.join('\n');
      case 'pypi':
        final info =
            data['info'] is Map<String, dynamic>
                ? data['info'] as Map<String, dynamic>
                : <String, dynamic>{};
        final urls = data['urls'] is List ? data['urls'] as List : const [];
        final lines = <String>[
          'name: ${info['name'] ?? '?'}',
          'version: ${info['version'] ?? '?'}',
          if (info['summary'] != null) 'summary: ${info['summary']}',
          if (info['license'] != null &&
              info['license'].toString().isNotEmpty)
            'license: ${info['license']}',
          if (info['home_page'] != null &&
              info['home_page'].toString().isNotEmpty)
            'homepage: ${info['home_page']}',
          if (info['project_urls'] is Map)
            'project_urls: ${(info['project_urls'] as Map).entries.map((e) => '${e.key}=${e.value}').join(', ')}',
          'files_on_index: ${urls.length}',
          'url: https://pypi.org/project/${info['name'] ?? '?'}/',
        ];
        return lines.join('\n');
      default:
        throw ArgumentError("ecosystem harus 'pub' | 'npm' | 'pypi'");
    }
  }

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final ecosystem =
        (args['ecosystem'] as String?)?.trim().toLowerCase() ?? '';
    final package = (args['package'] as String?)?.trim() ?? '';
    final version = (args['version'] as String?)?.trim() ?? '';
    if (!_nameRe.hasMatch(package)) {
      return const ToolResult(
        callId: '',
        content:
            'nama paket tidak valid (huruf/angka/./-/_ , npm boleh @scope/name)',
        isError: true,
      );
    }
    final client = _client ?? http.Client();
    try {
      final uri = _uri(ecosystem, package, version.isEmpty ? null : version);
      final resp = await client.get(uri, headers: {
        'accept': 'application/json',
        'user-agent': 'tiko-agent-pkg-lookup',
      });
      if (resp.statusCode == 404 || resp.statusCode == 403) {
        return ToolResult(
          callId: '',
          content: 'paket tidak ditemukan di $ecosystem: $package'
              '${version.isEmpty ? '' : '@$version'}',
          isError: true,
        );
      }
      if (resp.statusCode != 200) {
        return ToolResult(
          callId: '',
          content: 'registry $ecosystem mengembalikan HTTP ${resp.statusCode}',
          isError: true,
        );
      }
      final data = jsonDecode(resp.body);
      if (data is! Map<String, dynamic>) {
        return ToolResult(
          callId: '',
          content: 'respons registry $ecosystem tidak dikenali',
          isError: true,
        );
      }
      return ToolResult(callId: '', content: _describe(ecosystem, data));
    } on ArgumentError catch (e) {
      return ToolResult(
          callId: '', content: '${e.message ?? e}', isError: true);
    } on FormatException catch (e) {
      return ToolResult(
          callId: '',
          content: 'respons bukan JSON valid: ${e.message}',
          isError: true);
    } catch (e) {
      return ToolResult(
          callId: '', content: 'gagal menghubungi registry: $e', isError: true);
    } finally {
      if (_client == null) client.close();
    }
  }
}
