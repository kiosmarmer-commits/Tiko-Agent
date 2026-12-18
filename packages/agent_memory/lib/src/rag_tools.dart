import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;

import 'rag_pipeline.dart';

/// Exposes [RagPipeline] ingestion to the agent: chunk + index a document
/// into the hybrid (dense + BM25) store.
class RagIngestTool implements Tool {
  RagIngestTool(this._pipeline);

  final RagPipeline _pipeline;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'rag_ingest',
        description:
            'Indeks dokumen ke store RAG hibrida (chunking paragraf + dense + BM25).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'doc_id': {'type': 'string', 'description': 'Pengenal dokumen unik'},
            'text': {'type': 'string', 'description': 'Isi dokumen'},
          },
          'required': ['doc_id', 'text'],
        },
        risk: 'low',
        timeoutSec: 60,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final docId = (args['doc_id'] as String?)?.trim() ?? '';
    final text = (args['text'] as String?) ?? '';
    if (docId.isEmpty || text.trim().isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'doc_id dan text wajib diisi',
        isError: true,
      );
    }
    final chunks = await _pipeline.ingest(docId, text);
    return ToolResult(
      callId: '',
      content: 'terindeks ${chunks.length} chunk untuk dokumen $docId',
    );
  }
}

/// Hybrid retrieval (dense + BM25 + RRF + lexical rerank) over the ingested
/// corpus; returns the cited context block ready for the prompt.
class RagQueryTool implements Tool {
  RagQueryTool(this._pipeline);

  final RagPipeline _pipeline;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'rag_query',
        description:
            'Retrieval hibrida (dense + BM25 + RRF) di atas dokumen yang '
            'diindeks rag_ingest; mengembalikan konteks bersitasi.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'query': {'type': 'string'},
            'k': {
              'type': 'integer',
              'description': 'Jumlah hit maksimal (default 6)',
            },
          },
          'required': ['query'],
        },
        risk: 'low',
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final query = (args['query'] as String?)?.trim() ?? '';
    if (query.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'query wajib diisi',
        isError: true,
      );
    }
    final k = (args['k'] as num?)?.toInt() ?? 6;
    final result = await _pipeline.retrieve(query, k: k);
    if (result.hits.isEmpty) {
      return const ToolResult(callId: '', content: '(tidak ada dokumen cocok)');
    }
    return ToolResult(callId: '', content: result.context);
  }
}

/// R9 (docs/22, paper #19) — `docs_ingest`: indeks direktori/berkas
/// dokumentasi lokal (Markdown/TXT/HTML) ke pipeline RAG bersama dengan
/// meta `source: docs`, sehingga bisa diambil lewat `rag_query`. Hanya
/// berkas di bawah workspace yang diizinkan (fail-closed); HTML di-strip;
/// file/ukuran dibatasi ketat; re-ingest menghapus chunk basi dulu.
class DocsIngestTool implements Tool {
  DocsIngestTool(this._pipeline, {required this.workspacePath});

  final RagPipeline _pipeline;
  final String workspacePath;

  static const _defaultExt = ['.md', '.markdown', '.txt', '.html', '.htm'];
  static const _maxFileBytes = 512 * 1024;
  static const _maxFiles = 200;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'docs_ingest',
        description:
            'Indeks dokumentasi lokal (Markdown/TXT/HTML) ke store RAG '
            'hibrida supaya bisa dicari lewat rag_query. Path harus di '
            'bawah workspace. Tanpa API key; satu file maks 512KB, maks '
            '200 file per panggilan.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'path': {
              'type': 'string',
              'description':
                  'Direktori atau berkas dokumentasi (relatif ke workspace '
                  'atau absolut di dalam workspace).',
            },
            'reindex': {
              'type': 'boolean',
              'description':
                  'Hapus chunk lama dokumen yang sama sebelum indeks ulang '
                  '(default true).',
            },
          },
          'required': ['path'],
        },
        risk: 'low',
        timeoutSec: 120,
        parallelSafe: false,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final rawPath = (args['path'] as String?)?.trim() ?? '';
    if (rawPath.isEmpty) {
      return const ToolResult(
        callId: '',
        content: '{"error":"path wajib diisi"}',
        isError: true,
      );
    }
    final reindex = args['reindex'] != false;
    final root = p.normalize(p.absolute(workspacePath));
    final target =
        p.normalize(p.isAbsolute(rawPath) ? rawPath : p.join(root, rawPath));
    // Fail-closed: hanya di dalam workspace.
    if (target != root && !target.startsWith('$root${p.separator}')) {
      return ToolResult(
        callId: '',
        content:
            jsonEncode({'error': 'path di luar workspace ditolak: $target'}),
        isError: true,
      );
    }
    if (!File(target).existsSync() && !Directory(target).existsSync()) {
      return ToolResult(
        callId: '',
        content: jsonEncode({'error': 'path tidak ditemukan: $target'}),
        isError: true,
      );
    }
    // Fail-closed: p.normalize tidak me-resolve symlink — selesaikan agar
    // tautan di dalam workspace yang menunjuk keluar ikut ditolak.
    final String resolved;
    try {
      resolved = File(target).existsSync()
          ? File(target).resolveSymbolicLinksSync()
          : Directory(target).resolveSymbolicLinksSync();
    } catch (e) {
      return ToolResult(
        callId: '',
        content: jsonEncode({'error': 'path tidak dapat diselesaikan: $e'}),
        isError: true,
      );
    }
    if (resolved != root && !resolved.startsWith('$root${p.separator}')) {
      return ToolResult(
        callId: '',
        content:
            jsonEncode({'error': 'path di luar workspace ditolak: $resolved'}),
        isError: true,
      );
    }

    final files = <File>[];
    if (File(target).existsSync()) {
      if (_allowedExt(target)) files.add(File(target));
    } else {
      final dir = Directory(target);
      await for (final e in dir.list(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        if (!_allowedExt(e.path)) continue;
        if (files.length >= _maxFiles) break;
        files.add(e);
      }
      files.sort((a, b) => a.path.compareTo(b.path));
    }
    if (files.isEmpty) {
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'error':
              'tidak ada berkas .md/.txt/.html di $target (atau lebih dari '
              '$_maxFiles berkas dilewati)',
        }),
        isError: true,
      );
    }

    var indexed = 0;
    var chunks = 0;
    final skipped = <String>[];
    for (final f in files.take(_maxFiles)) {
      final stat = f.statSync();
      if (stat.size <= 0 || stat.size > _maxFileBytes) {
        if (skipped.length < 20) {
          skipped.add('${p.relative(f.path, from: root)} '
              '(${stat.size > _maxFileBytes ? 'terlalu besar' : 'kosong'})');
        }
        continue;
      }
      try {
        final rel = p.relative(f.path, from: root);
        final docId = 'docs:$rel';
        var text = await f.readAsString();
        if (_isHtml(f.path)) {
          text = _stripHtml(text);
        }
        if (text.trim().isEmpty) {
          skipped.add('$rel (kosong)');
          continue;
        }
        if (reindex) {
          await _pipeline.remove(docId);
        }
        final cs = await _pipeline.ingest(docId, text, meta: {
          'source': 'docs',
          'path': rel,
          'title': p.basename(f.path),
        });
        indexed++;
        chunks += cs.length;
      } catch (e) {
        if (skipped.length < 20) {
          skipped.add('${p.relative(f.path, from: root)} (gagal: $e)');
        }
      }
    }

    return ToolResult(
      callId: '',
      content: jsonEncode({
        'path': target == root ? '.' : p.relative(target, from: root),
        'files_indexed': indexed,
        'chunks_total': chunks,
        'skipped': skipped,
        'note': 'Cari dengan rag_query; konteks menyertakan sitasi path.',
      }),
    );
  }

  bool _allowedExt(String path) {
    final ext = p.extension(path).toLowerCase();
    return _defaultExt.contains(ext);
  }

  bool _isHtml(String path) {
    final ext = p.extension(path).toLowerCase();
    return ext == '.html' || ext == '.htm';
  }

  static String _stripHtml(String html) {
    var s = html
        .replaceAll(
            RegExp(r'<script[^>]*>[\s\S]*?</script>', caseSensitive: false),
            ' ')
        .replaceAll(
            RegExp(r'<style[^>]*>[\s\S]*?</style>', caseSensitive: false),
            ' ');
    s = s.replaceAll(RegExp(r'<[^>]+>'), ' ');
    s = s
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'");
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}
