import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_core/agent_core.dart';
import 'package:archive/archive.dart' as archive;
import 'package:crypto/crypto.dart' as crypto;
import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path/path.dart' as p;

import 'path_safety.dart';
import 'process_run_timeout.dart';
import 'ssrf.dart';

/// Kategori tool "extended" (parity docs/29): sebelumnya di-defer, kini
/// implementasi penuh tanpa dependensi baru di luar yang sudah ada:
/// - `html_select`: query CSS selector penuh via package `html`
///   (querySelectorAll — engine CSS selector asli, bukan regex).
/// - `doc_extract`: ekstraksi teks PDF (stream FlateDecode + operator
///   Tj/TJ), DOCX (word/document.xml), dan XLSX (sharedStrings + sheets)
///   via package `archive`; file terenkripsi/CID → error jujur.
/// - `upload_s3`: PUT S3 dengan AWS Signature V4 penuh (canonical request +
///   HMAC-SHA256 chain), kredensial hanya dari env `TIKO_S3_*`; kompatibel
///   endpoint kustom (MinIO) via `TIKO_S3_ENDPOINT`.
/// - `mlx_convert`: konversi model MLX → GGUF via binary `mlx_lm.convert`
///   (env `TIKO_MLX_BIN`); tanpa binary → error jujur (fail-closed).
class HtmlSelectTool implements Tool {
  const HtmlSelectTool();

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'html_select',
        description:
            'Ekstrak elemen dari HTML via CSS selector (engine CSS penuh '
            'package html). Sumber dari argumen html, atau path file di '
            'workspace. attr opsional (mis. href/src); tanpa attr → teks '
            'elemen.', 
        inputSchema: {
          'type': 'object',
          'properties': {
            'html': {'type': 'string', 'description': 'HTML mentah (opsional bila path diisi).'},
            'path': {
              'type': 'string',
              'description': 'Path file .html/.htm di workspace (dijail).',
            },
            'selector': {
              'type': 'string',
              'description': 'CSS selector (mis. "a.link", "#main p", "img").',
            },
            'attr': {
              'type': 'string',
              'description': 'Atribut yang diekstrak (mis. href, src, title).',
            },
            'limit': {
              'type': 'integer',
              'description': 'Maksimum hasil (default 50, maks 500).',
            },
          },
          'required': ['selector'],
        },
        risk: 'low',
        timeoutSec: 30,
        maxOutputChars: 20000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final selector = ((args['selector'] as String?) ?? '').trim();
    if (selector.isEmpty) {
      return const ToolResult(
          callId: '', content: 'error: selector wajib', isError: true);
    }
    final rawHtml = ((args['html'] as String?) ?? '').trim();
    final relPath = ((args['path'] as String?) ?? '').trim();
    String source;
    if (rawHtml.isNotEmpty) {
      source = rawHtml;
    } else if (relPath.isNotEmpty) {
      final resolved = PathSafety.resolveInRoot(ctx.workspacePath, relPath);
      if (resolved == null) {
        return const ToolResult(
            callId: '', content: 'error: path di luar workspace', isError: true);
      }
      final f = File(resolved);
      if (!f.existsSync()) {
        return ToolResult(
            callId: '', content: 'error: file tidak ada: $relPath', isError: true);
      }
      if (f.lengthSync() > 8 << 20) {
        return const ToolResult(
            callId: '', content: 'error: file >8MB', isError: true);
      }
      source = f.readAsStringSync();
    } else {
      return const ToolResult(
          callId: '', content: 'error: isi html atau path wajib', isError: true);
    }

    final limitRaw = (args['limit'] as num?)?.toInt();
    final limit = (limitRaw ?? 50).clamp(1, 500);

    final html_dom.Document doc;
    try {
      doc = html_parser.parse(source);
    } catch (e) {
      return ToolResult(
          callId: '', content: 'error: HTML gagal di-parse: $e', isError: true);
    }
    final List<html_dom.Element> elements;
    try {
      elements = doc.querySelectorAll(selector);
    } catch (e) {
      return ToolResult(
          callId: '', content: 'error: selector tidak valid: $e', isError: true);
    }
    if (elements.isEmpty) {
      return ToolResult(
          callId: '', content: 'html_select: tidak ada elemen untuk "$selector"');
    }
    final attr = ((args['attr'] as String?) ?? '').trim();
    final lines = <String>[];
    for (var i = 0; i < elements.length && i < limit; i++) {
      final el = elements[i];
      final value =
          attr.isEmpty ? el.text.trim() : (el.attributes[attr] ?? '').trim();
      final flattened = value.replaceAll('\n', ' ');
      lines.add('${i + 1}. ${flattened.length > 2000 ? '${flattened.substring(0, 2000)}…' : flattened}');
    }
    var out = lines.join('\n');
    if (elements.length > limit) {
      out += '\n… ${elements.length - limit} elemen lain dilewati (limit $limit)';
    }
    return ToolResult(callId: '', content: out);
  }
}

class DocExtractTool implements Tool {
  const DocExtractTool();

  static const _maxInputBytes = 32 << 20;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'doc_extract',
        description:
            'Ekstrak teks dari dokumen di workspace: PDF (stream '
            'FlateDecode + operator Tj/TJ), DOCX (word/document.xml), '
            'XLSX (sharedStrings + sheets), PPTX (ppt/slides/*.xml per '
            'slide), dan HTML (→ Markdown). File terenkripsi atau teks '
            'berbasis CID font → error jujur, bukan hasil kosong.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'path': {'type': 'string', 'description': 'Path file di workspace (dijail).'},
            'maxChars': {
              'type': 'integer',
              'description': 'Maksimum karakter output (default 20000).',
            },
          },
          'required': ['path'],
        },
        risk: 'low',
        timeoutSec: 60,
        maxOutputChars: 24000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final rel = ((args['path'] as String?) ?? '').trim();
    if (rel.isEmpty) {
      return const ToolResult(
          callId: '', content: 'error: path wajib', isError: true);
    }
    final resolved = PathSafety.resolveInRoot(ctx.workspacePath, rel);
    if (resolved == null) {
      return const ToolResult(
          callId: '', content: 'error: path di luar workspace', isError: true);
    }
    final f = File(resolved);
    if (!f.existsSync()) {
      return ToolResult(
          callId: '', content: 'error: file tidak ada: $rel', isError: true);
    }
    if (f.lengthSync() > _maxInputBytes) {
      return const ToolResult(
          callId: '', content: 'error: file >32MB', isError: true);
    }
    final ext = p.extension(resolved).toLowerCase();
    final maxChars = ((args['maxChars'] as num?)?.toInt() ?? 20000)
        .clamp(200, 100000);

    String text;
    try {
      switch (ext) {
        case '.pdf':
          text = extractPdfText(f.readAsBytesSync());
          break;
        case '.docx':
          text = extractDocxText(f.readAsBytesSync());
          break;
        case '.xlsx':
          text = extractXlsxText(f.readAsBytesSync());
          break;
        case '.pptx':
          text = extractPptxText(f.readAsBytesSync());
          break;
        case '.html':
        case '.htm':
          text = extractHtmlText(
              utf8.decode(f.readAsBytesSync(), allowMalformed: true));
          break;
        default:
          return ToolResult(
            callId: '',
            content:
                'error: ekstensi $ext tidak didukung (gunakan .pdf, .docx, '
                '.xlsx, .pptx, .html)',
            isError: true,
          );
      }
    } on DocExtractException catch (e) {
      return ToolResult(callId: '', content: 'error: ${e.message}', isError: true);
    } catch (e) {
      return ToolResult(
          callId: '', content: 'error: ekstraksi gagal: $e', isError: true);
    }
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return const ToolResult(
          callId: '',
          content:
              'doc_extract: tidak ada teks terdeteksi (dokumen mungkin '
              'scan/gambar, atau font CID tanpa ToUnicode — ekstraksi '
              'honest-error bukan kasus ini karena hasil kosong jujur)');
    }
    final out = trimmed.length > maxChars
        ? '${trimmed.substring(0, maxChars)}…'
        : trimmed;
    return ToolResult(callId: '', content: out);
  }
}

/// Error ekstraksi dokumen dengan pesan jujur.
class DocExtractException implements Exception {
  const DocExtractException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Ekstrak teks PDF minimal: pilih stream, inflate FlateDecode, kumpulkan
/// string literal operator Tj/TJ. PDF terenkripsi → [DocExtractException].
String extractPdfText(Uint8List bytes) {
  final raw = latin1.decode(bytes, allowInvalid: true);
  if (RegExp(r'/Encrypt\b').hasMatch(raw)) {
    throw const DocExtractException(
        'PDF terenkripsi (/Encrypt) — tidak diekstrak (fail-closed)');
  }
  final texts = <String>[];
  var idx = 0;
  while (true) {
    final streamStart = raw.indexOf('stream', idx);
    if (streamStart < 0) break;
    var dataStart = streamStart + 'stream'.length;
    if (raw.startsWith('\r\n', dataStart)) {
      dataStart += 2;
    } else if (raw.startsWith('\n', dataStart)) {
      dataStart += 1;
    }
    final streamEnd = raw.indexOf('endstream', dataStart);
    if (streamEnd < 0) break;
    idx = streamEnd + 'endstream'.length;
    final streamBytes = Uint8List.sublistView(bytes, dataStart, streamEnd);
    String content;
    try {
      final inflated = ZLibCodec().decoder.convert(streamBytes);
      content = latin1.decode(inflated, allowInvalid: true);
    } catch (_) {
      // Stream tanpa kompresi: pakai apa adanya bila tampak content stream.
      content = latin1.decode(streamBytes, allowInvalid: true);
    }
    if (!content.contains('Tj') && !content.contains('TJ')) continue;
    final part = _pdfTextFromContent(content);
    if (part.trim().isNotEmpty) texts.add(part);
  }
  if (texts.isEmpty) {
    throw const DocExtractException(
        'tidak ada content stream teks (kemungkinan scan/gambar, atau font '
        'CID tanpa pemetaan ToUnicode)');
  }
  return texts.join('\n');
}

/// Kumpulkan string literal dari operator `(...) Tj` dan `[...] TJ`.
String _pdfTextFromContent(String content) {
  final buf = StringBuffer();
  final tjRegex = RegExp(r'\((?:[^()\\]|\\.)*\)\s*Tj');
  final tjArrayRegex = RegExp(r'\[((?:[^\]\\]|\((?:[^()\\]|\\.)*\))*)\]\s*TJ');
  for (final m in tjRegex.allMatches(content)) {
    buf.write(_decodePdfString(m[0]!.substring(1, m[0]!.lastIndexOf(')'))));
    buf.write(' ');
  }
  for (final m in tjArrayRegex.allMatches(content)) {
    for (final lit
        in RegExp(r'\((?:[^()\\]|\\.)*\)').allMatches(m[1] ?? '')) {
      buf.write(
          _decodePdfString(lit[0]!.substring(1, lit[0]!.lastIndexOf(')'))));
    }
    buf.write(' ');
  }
  return buf.toString();
}

/// Decode string literal PDF: escape `\(`, `\)`, `\\`, octal `\ddd`.
String _decodePdfString(String s) {
  final out = StringBuffer();
  var i = 0;
  while (i < s.length) {
    final c = s[i];
    if (c == r'\' && i + 1 < s.length) {
      final n = s[i + 1];
      if (n == 'n') {
        out.write('\n');
        i += 2;
        continue;
      }
      if (n == 'r') {
        out.write('\r');
        i += 2;
        continue;
      }
      if (n == 't') {
        out.write('\t');
        i += 2;
        continue;
      }
      if (RegExp(r'[0-7]').hasMatch(n)) {
        var oct = '';
        var j = i + 1;
        while (j < s.length && oct.length < 3 && RegExp(r'[0-7]').hasMatch(s[j])) {
          oct += s[j];
          j++;
        }
        out.write(String.fromCharCode(int.parse(oct, radix: 8)));
        i = j;
        continue;
      }
      out.write(n);
      i += 2;
      continue;
    }
    out.write(c);
    i++;
  }
  return out.toString();
}

String _xmlUnescape(String s) => s
    .replaceAllMapped(
        RegExp(r'&#x([0-9a-fA-F]+);'),
        (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)))
    .replaceAllMapped(RegExp(r'&#(\d+);'),
        (m) => String.fromCharCode(int.parse(m[1]!)))
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

/// DOCX: gabungkan semua `<w:t>` per paragraf `<w:p>` dari
/// `word/document.xml`.
String extractDocxText(Uint8List bytes) {
  final entries = _zipEntries(bytes, 'docx');
  final docEntry = _findZipEntry(entries, 'word/document.xml');
  if (docEntry == null) {
    throw const DocExtractException(
        'DOCX tidak valid: word/document.xml tidak ditemukan');
  }
  final xml = utf8.decode(docEntry, allowMalformed: true);
  final paragraphs = <String>[];
  for (final chunk in xml.split('</w:p>')) {
    final parts = <String>[];
    for (final m in RegExp(r'<w:t[^>]*>(.*?)</w:t>', dotAll: true)
        .allMatches(chunk)) {
      parts.add(_xmlUnescape(m[1] ?? ''));
    }
    final line = parts.join();
    if (line.trim().isNotEmpty) paragraphs.add(line);
  }
  if (paragraphs.isEmpty) {
    throw const DocExtractException('DOCX: tidak ada paragraf teks');
  }
  return paragraphs.join('\n');
}

/// XLSX: sharedStrings + sel per sheet (xl/worksheets/sheet*.xml).
String extractXlsxText(Uint8List bytes) {
  final entries = _zipEntries(bytes, 'xlsx');
  final sharedEntry = _findZipEntry(entries, 'xl/sharedStrings.xml');
  final shared = <String>[];
  if (sharedEntry != null) {
    final xml = utf8.decode(sharedEntry, allowMalformed: true);
    for (final m in RegExp(r'<si>(.*?)</si>', dotAll: true).allMatches(xml)) {
      final parts = <String>[];
      for (final t in RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true)
          .allMatches(m[1] ?? '')) {
        parts.add(_xmlUnescape(t[1] ?? ''));
      }
      shared.add(parts.join());
    }
  }
  final sheetNames = entries.keys
      .where((k) => k.startsWith('xl/worksheets/sheet') && k.endsWith('.xml'))
      .toList()
    ..sort();
  if (sheetNames.isEmpty) {
    throw const DocExtractException('XLSX: tidak ada sheet');
  }
  final out = StringBuffer();
  for (final name in sheetNames) {
    out.writeln('# $name');
    final xml = utf8.decode(entries[name]!, allowMalformed: true);
    for (final row in RegExp(r'<row[^>]*>(.*?)</row>', dotAll: true)
        .allMatches(xml)) {
      final cells = <String>[];
      for (final c in RegExp(r'<c ([^>]*)>(.*?)</c>|<c ([^>]*)/>', dotAll: true)
          .allMatches(row[1] ?? '')) {
        final attrs = (c[1] ?? c[3] ?? '').toString();
        final body = (c[2] ?? '').toString();
        final refMatch = RegExp(r'r="([A-Z]+\d+)"').firstMatch(attrs);
        final ref = refMatch?.group(1) ?? '';
        final typeMatch = RegExp(r't="(\w+)"').firstMatch(attrs);
        final type = typeMatch?.group(1) ?? '';
        String value;
        if (type == 's') {
          final v = RegExp(r'<v>(.*?)</v>', dotAll: true)
              .firstMatch(body)
              ?.group(1);
          final idx = int.tryParse(v ?? '');
          value = idx != null && idx < shared.length ? shared[idx] : (v ?? '');
        } else if (type == 'inlineStr') {
          value = _xmlUnescape(
              RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true)
                  .firstMatch(body)
                  ?.group(1) ??
              '');
        } else {
          value = _xmlUnescape(RegExp(r'<v>(.*?)</v>', dotAll: true)
                  .firstMatch(body)
                  ?.group(1) ??
              '');
        }
        cells.add('$ref: $value');
      }
      if (cells.isNotEmpty) out.writeln(cells.join(' | '));
    }
  }
  final text = out.toString().trim();
  if (text.isEmpty) {
    throw const DocExtractException('XLSX: tidak ada nilai sel');
  }
  return text;
}

/// PPTX (docs/102, parity markitdown): teks `<a:t>` per slide
/// (ppt/slides/slideN.xml), diurutkan numerik per nomor slide.
String extractPptxText(Uint8List bytes) {
  final entries = _zipEntries(bytes, 'pptx');
  final slideNames = entries.keys
      .where((k) =>
          k.startsWith('ppt/slides/slide') &&
          k.endsWith('.xml'))
      .toList();
  if (slideNames.isEmpty) {
    throw const DocExtractException('PPTX: tidak ada slide');
  }
  int slideNumber(String name) {
    final m = RegExp(r'slide(\d+)\.xml$').firstMatch(name);
    return m == null ? 0 : int.tryParse(m.group(1)!) ?? 0;
  }

  slideNames.sort((a, b) => slideNumber(a).compareTo(slideNumber(b)));
  final out = StringBuffer();
  for (final name in slideNames) {
    final xml = utf8.decode(entries[name]!, allowMalformed: true);
    final runs = <String>[];
    for (final m in RegExp(r'<a:t[^>]*>(.*?)</a:t>', dotAll: true)
        .allMatches(xml)) {
      final t = _xmlUnescape(m[1] ?? '');
      if (t.trim().isNotEmpty) runs.add(t);
    }
    if (runs.isEmpty) continue;
    out.writeln('## Slide ${slideNumber(name)}');
    out.writeln(runs.join('\n'));
  }
  final text = out.toString().trim();
  if (text.isEmpty) {
    throw const DocExtractException('PPTX: tidak ada teks slide');
  }
  return text;
}

/// HTML → Markdown (docs/102, parity markitdown): heading, paragraf,
/// list, blockquote, code block, line break. `<script>`/`<style>` dilewati.
/// Deterministik, tanpa dependensi baru (package `html` sudah dipakai
/// `HtmlSelectTool`).
String extractHtmlText(String html) {
  final doc = html_parser.parse(html);
  doc.querySelectorAll('script, style, noscript, template').forEach((e) {
    e.remove();
  });
  final body = doc.body ?? doc.documentElement;
  if (body == null) {
    throw const DocExtractException('HTML: tidak ada elemen body');
  }
  final out = StringBuffer();
  // Karakter terakhir dilacak inkremental — out.toString() per text node
  // membuat ekstraksi dokumen besar menjadi O(n^2).
  var lastChar = '';
  void write(Object s) {
    final str = '$s';
    if (str.isNotEmpty) lastChar = str[str.length - 1];
    out.write(str);
  }

  void writeln() {
    lastChar = '\n';
    out.writeln();
  }

  void walk(html_dom.Node node, {int listDepth = 0}) {
    if (node is html_dom.Text) {
      final t = node.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (t.isEmpty) return;
      // Spasi hanya antara karakter alfanumerik — tanda baca menempel ke
      // kata sebelumnya ("pertama." bukan "pertama .").
      final isAlnum = RegExp(r'[A-Za-z0-9]');
      if (lastChar.isNotEmpty &&
          lastChar != '\n' &&
          (isAlnum.hasMatch(lastChar) || lastChar == '#' || lastChar == '>') &&
          isAlnum.hasMatch(t[0])) {
        write(' ');
      }
      write(t);
      return;
    }
    if (node is! html_dom.Element) return;
    final tag = node.localName?.toLowerCase() ?? '';
    switch (tag) {
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        if (out.isNotEmpty && lastChar != '\n') writeln();
        write('#' * int.parse(tag.substring(1)));
        for (final c in node.nodes) {
          walk(c, listDepth: listDepth);
        }
        writeln();
      case 'p':
      case 'div':
      case 'section':
      case 'article':
        for (final c in node.nodes) {
          walk(c, listDepth: listDepth);
        }
        if (out.isNotEmpty && lastChar != '\n') writeln();
      case 'br':
        writeln();
      case 'blockquote':
        if (out.isNotEmpty && lastChar != '\n') writeln();
        write('> ');
        for (final c in node.nodes) {
          walk(c, listDepth: listDepth);
        }
        writeln();
      case 'pre':
        if (out.isNotEmpty && lastChar != '\n') writeln();
        writeln();
        write('```');
        writeln();
        write(node.text.trim());
        writeln();
        write('```');
        writeln();
      case 'code':
        write('`${node.text.trim()}`');
      case 'ul':
      case 'ol':
        for (final li in node.children) {
          if ((li.localName ?? '').toLowerCase() != 'li') continue;
          write('${'  ' * listDepth}- ');
          walk(li, listDepth: listDepth + 1);
          if (lastChar != '\n') writeln();
        }
      case 'li':
        for (final c in node.nodes) {
          walk(c, listDepth: listDepth);
        }
      case 'td':
      case 'th':
        for (final c in node.nodes) {
          walk(c, listDepth: listDepth);
        }
        write(' | ');
      case 'tr':
        for (final c in node.nodes) {
          walk(c, listDepth: listDepth);
        }
        if (lastChar != '\n') writeln();
      case 'img':
      case 'hr':
        break;
      default:
        for (final c in node.nodes) {
          walk(c, listDepth: listDepth);
        }
    }
  }

  for (final c in body.nodes) {
    walk(c);
  }
  final text = out
      .toString()
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .split('\n')
      .map((l) => l.trimRight())
      .join('\n')
      .trim();
  if (text.isEmpty) {
    throw const DocExtractException('HTML: tidak ada konten teks');
  }
  return text;
}

Map<String, Uint8List> _zipEntries(Uint8List bytes, String kind) {
  final archive.Archive ar;
  try {
    ar = archive.ZipDecoder().decodeBytes(bytes);
  } catch (e) {
    throw DocExtractException('$kind bukan arsip OOXML valid: $e');
  }
  final out = <String, Uint8List>{};
  for (final file in ar.files) {
    if (file.isFile) {
      out[file.name] = Uint8List.fromList(file.content as List<int>);
    }
  }
  return out;
}

Uint8List? _findZipEntry(Map<String, Uint8List> entries, String name) {
  final direct = entries[name];
  if (direct != null) return direct;
  for (final e in entries.entries) {
    if (e.key.toLowerCase() == name.toLowerCase()) return e.value;
  }
  return null;
}

class UploadS3Tool implements Tool {
  UploadS3Tool({
    Map<String, String>? env,
    SsrfGuard? ssrf,
    http.Client? client,
    DateTime? now,
  })  : _env = env,
        _ssrf = ssrf ?? SsrfGuard(),
        _client = client,
        _now = now;

  final Map<String, String>? _env;
  final SsrfGuard _ssrf;
  final http.Client? _client;

  /// Waktu tanda tangan deterministik (test/injeksi); null = sekarang.
  /// `x-amz-date` bergranularitas menit — tanpa injeksi, perbandingan
  /// signature antara dua build header bisa meleset saat melewati batas
  /// menit (sumber flakiness test).
  final DateTime? _now;

  Map<String, String> get _effectiveEnv => _env ?? Platform.environment;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'upload_s3',
        description:
            'Upload file/data ke S3 (PUT, AWS Signature V4). Kredensial '
            'hanya dari env: TIKO_S3_BUCKET, TIKO_S3_ACCESS_KEY_ID, '
            'TIKO_S3_SECRET_ACCESS_KEY wajib; TIKO_S3_REGION (default '
            'us-east-1), TIKO_S3_ENDPOINT (default AWS, path-style — '
            'kompatibel MinIO). Sumber: path file workspace atau data.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'key': {'type': 'string', 'description': 'Object key tujuan (mis. backup/data.json).'},
            'path': {
              'type': 'string',
              'description': 'Path file di workspace (dijail) untuk di-upload.',
            },
            'data': {'type': 'string', 'description': 'Konten teks literal (bila tanpa path).'},
            'content_type': {
              'type': 'string',
              'description': 'Content-Type (default application/octet-stream).',
            },
          },
          'required': ['key'],
        },
        risk: 'high',
        timeoutSec: 120,
        maxOutputChars: 4000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final bucket = (_effectiveEnv['TIKO_S3_BUCKET'] ?? '').trim();
    final accessKey = (_effectiveEnv['TIKO_S3_ACCESS_KEY_ID'] ?? '').trim();
    final secretKey = _effectiveEnv['TIKO_S3_SECRET_ACCESS_KEY'] ?? '';
    if (bucket.isEmpty || accessKey.isEmpty || secretKey.isEmpty) {
      return const ToolResult(
        callId: '',
        content:
            'upload_s3 tidak tersedia: set TIKO_S3_BUCKET + '
            'TIKO_S3_ACCESS_KEY_ID + TIKO_S3_SECRET_ACCESS_KEY '
            '(fail-closed tanpa kredensial)',
        isError: true,
      );
    }
    final region = (_effectiveEnv['TIKO_S3_REGION'] ?? '').trim().isEmpty
        ? 'us-east-1'
        : (_effectiveEnv['TIKO_S3_REGION'] ?? '').trim();
    var endpoint = (_effectiveEnv['TIKO_S3_ENDPOINT'] ?? '').trim();
    if (endpoint.isEmpty) {
      endpoint = 'https://s3.$region.amazonaws.com';
    }
    if (!endpoint.startsWith('https://') && !endpoint.startsWith('http://')) {
      return const ToolResult(
          callId: '',
          content: 'error: TIKO_S3_ENDPOINT harus http(s) URL',
          isError: true);
    }
    final ssrfErr = await _ssrf.checkUrl(endpoint);
    if (ssrfErr != null) {
      return ToolResult(
          callId: '', content: 'SSRF blocked: $ssrfErr', isError: true);
    }

    final keyRaw = ((args['key'] as String?) ?? '').trim();
    if (keyRaw.isEmpty) {
      return const ToolResult(
          callId: '', content: 'error: key wajib', isError: true);
    }
    final key = keyRaw.split('/').map((s) => s.trim()).where((s) => s.isNotEmpty).join('/');
    if (key.isEmpty || key.split('/').any((s) => s == '.' || s == '..')) {
      return const ToolResult(
          callId: '', content: 'error: key tidak valid', isError: true);
    }

    final relPath = ((args['path'] as String?) ?? '').trim();
    final dataStr = args['data'];
    Uint8List payload;
    if (relPath.isNotEmpty) {
      final resolved = PathSafety.resolveInRoot(ctx.workspacePath, relPath);
      if (resolved == null) {
        return const ToolResult(
            callId: '', content: 'error: path di luar workspace', isError: true);
      }
      final f = File(resolved);
      if (!f.existsSync()) {
        return ToolResult(
            callId: '', content: 'error: file tidak ada: $relPath', isError: true);
      }
      if (f.lengthSync() > 64 << 20) {
        return const ToolResult(
            callId: '', content: 'error: file >64MB', isError: true);
      }
      payload = f.readAsBytesSync();
    } else if (dataStr is String) {
      payload = utf8.encode(dataStr);
    } else {
      return const ToolResult(
          callId: '', content: 'error: path atau data wajib', isError: true);
    }

    final contentType =
        ((args['content_type'] as String?) ?? 'application/octet-stream')
            .trim();
    final uri = Uri.parse(
        '${endpoint.endsWith('/') ? endpoint.substring(0, endpoint.length - 1) : endpoint}/$bucket/${_encodeS3Path(key)}');
    final host = uri.host + (uri.hasPort ? ':${uri.port}' : '');
    final headers = buildSigV4Headers(
      method: 'PUT',
      uriPath: uri.path.isEmpty ? '/' : uri.path,
      host: host,
      payload: payload,
      contentType: contentType,
      accessKey: accessKey,
      secretKey: secretKey,
      region: region,
      service: 's3',
      now: _now,
      s3: true,
    );

    final client = _client ?? IOClient(_ssrf.pinnedHttpClient());
    try {
      final req = http.Request('PUT', uri);
      req.bodyBytes = payload;
      req.headers.addAll(headers);
      final res = await client.send(req).timeout(const Duration(seconds: 120));
      final body = await res.stream.bytesToString();
      final ok = res.statusCode >= 200 && res.statusCode < 300;
      return ToolResult(
        callId: '',
        content: ok
            ? 'upload_s3: s3://$bucket/$key terkirim (HTTP ${res.statusCode})'
            : 'error: S3 menolak (HTTP ${res.statusCode}: '
                '${body.length > 300 ? '${body.substring(0, 300)}…' : body})',
        isError: !ok,
      );
    } on TimeoutException {
      return const ToolResult(
          callId: '', content: 'error: S3 timeout setelah 120s', isError: true);
    } on http.ClientException catch (e) {
      return ToolResult(
          callId: '', content: 'error: koneksi gagal: ${e.message}', isError: true);
    } finally {
      if (_client == null) client.close();
    }
  }

  /// Encode tiap segmen key ala AWS (URI-encode kecuali '/').
  static String _encodeS3Path(String key) => key
      .split('/')
      .map(Uri.encodeQueryComponent)
      .map((s) => s.replaceAll('+', '%20'))
      .join('/');
}

/// Bangun header Signature V4 (AWS SigV4) untuk satu request.
///
/// [s3] = true (default untuk upload_s3): header `x-amz-content-sha256`
/// disertakan dan ditandatangani (wajib S3).
/// [s3] = false: gaya SigV4 generik (test-suite resmi AWS) — tanpa
/// `x-amz-content-sha256`. `x-amz-date` selalu ditandatangani.
///
/// Diuji terhadap vektor resmi AWS SigV4 test-suite (get-vanilla) di test.
Map<String, String> buildSigV4Headers({
  required String method,
  required String uriPath,
  required String host,
  required List<int> payload,
  String contentType = '',
  required String accessKey,
  required String secretKey,
  required String region,
  required String service,
  DateTime? now,
  bool s3 = true,
}) {
  final ts = now ?? DateTime.now().toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  final amzDate =
      '${ts.year.toString().padLeft(4, '0')}${two(ts.month)}${two(ts.day)}T${two(ts.hour)}${two(ts.minute)}${two(ts.second)}Z';
  final dateStamp =
      '${ts.year.toString().padLeft(4, '0')}${two(ts.month)}${two(ts.day)}';
  final payloadHash =
      crypto.sha256.convert(payload).toString();

  final headerEntries = <String, String>{
    if (contentType.isNotEmpty) 'content-type': contentType,
    'host': host,
    if (s3) 'x-amz-content-sha256': payloadHash,
    'x-amz-date': amzDate,
  };
  final sortedKeys = headerEntries.keys.toList()..sort();
  final canonicalHeaders =
      sortedKeys.map((k) => '$k:${headerEntries[k]}\n').join();
  final signedHeaders = sortedKeys.join(';');
  final canonicalRequest = [
    method,
    uriPath,
    '',
    canonicalHeaders,
    signedHeaders,
    payloadHash,
  ].join('\n');
  final scope = '$dateStamp/$region/$service/aws4_request';
  final stringToSign = [
    'AWS4-HMAC-SHA256',
    amzDate,
    scope,
    crypto.sha256.convert(utf8.encode(canonicalRequest)).toString(),
  ].join('\n');

  final kDate =
      _hmac(utf8.encode('AWS4$secretKey'), utf8.encode(dateStamp));
  final kRegion = _hmac(kDate, utf8.encode(region));
  final kService = _hmac(kRegion, utf8.encode(service));
  final kSigning = _hmac(kService, utf8.encode('aws4_request'));
  final signature =
      _hmac(kSigning, utf8.encode(stringToSign)).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  return {
    'x-amz-date': amzDate,
    'x-amz-content-sha256': payloadHash,
    if (contentType.isNotEmpty) 'Content-Type': contentType,
    'Authorization':
        'AWS4-HMAC-SHA256 Credential=$accessKey/$scope, '
        'SignedHeaders=$signedHeaders, Signature=$signature',
  };
}

List<int> _hmac(List<int> key, List<int> message) =>
    crypto.Hmac(crypto.sha256, key).convert(message).bytes;

/// Konversi model MLX → GGUF via binary `mlx_lm.convert` (macOS/MLX).
class MlxConvertTool implements Tool {
  MlxConvertTool({Map<String, String>? env, this.timeoutSec = 3600})
      : _env = env;

  final Map<String, String>? _env;
  final int timeoutSec;

  Map<String, String> get _effectiveEnv => _env ?? Platform.environment;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'mlx_convert',
        description:
            'Konversi model MLX ke GGUF via mlx_lm.convert (binary dari env '
            'TIKO_MLX_BIN, default mlx_lm.convert). Path model lokal dijail '
            'ke workspace. Tanpa binary terpasang → error jujur '
            '(fail-closed).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'model': {
              'type': 'string',
              'description':
                  'Path model MLX di workspace (dijail) atau HF repo id.',
            },
            'output': {
              'type': 'string',
              'description':
                  'Path output GGUF (default <nama-model>.gguf di workspace).',
            },
          },
          'required': ['model'],
        },
        risk: 'high',
        timeoutSec: 3600,
        maxOutputChars: 4000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final modelRaw = ((args['model'] as String?) ?? '').trim();
    if (modelRaw.isEmpty) {
      return const ToolResult(
          callId: '', content: 'error: model wajib', isError: true);
    }
    final bin = (_effectiveEnv['TIKO_MLX_BIN'] ?? 'mlx_lm.convert').trim();
    String modelArg;
    String outputArg;
    final outputRaw = ((args['output'] as String?) ?? '').trim();
    if (outputRaw.isNotEmpty) {
      final resolvedOut = PathSafety.resolveInRoot(ctx.workspacePath, outputRaw);
      if (resolvedOut == null) {
        return const ToolResult(
            callId: '', content: 'error: output di luar workspace', isError: true);
      }
      outputArg = resolvedOut;
    } else {
      final base = modelRaw.split('/').last.replaceAll(RegExp(r'\.gguf$'), '');
      outputArg = p.join(ctx.workspacePath, '$base.gguf');
    }
    final explicitPath = p.isAbsolute(modelRaw) ||
        modelRaw.startsWith('./') ||
        modelRaw.startsWith('../') ||
        modelRaw.contains('\\') ||
        RegExp(r'\.(mlx|gguf|safetensors|bin|pt|pth|onnx)$',
                caseSensitive: false)
            .hasMatch(modelRaw);
    final candidate = explicitPath || modelRaw.contains('/')
        ? PathSafety.resolveInRoot(ctx.workspacePath, modelRaw)
        : null;
    final existingWorkspacePath = candidate != null &&
        (File(candidate).existsSync() || Directory(candidate).existsSync());
    if (explicitPath || existingWorkspacePath) {
      final resolved = PathSafety.resolveInRoot(ctx.workspacePath, modelRaw);
      if (resolved == null) {
        return const ToolResult(
            callId: '',
            content: 'error: path model di luar workspace',
            isError: true);
      }
      modelArg = resolved;
    } else {
      modelArg = modelRaw.startsWith('hf:') ? modelRaw.substring(3) : modelRaw;
      if (modelArg.isEmpty) {
        return const ToolResult(
            callId: '', content: 'error: model wajib', isError: true);
      }
    }

    final ProcessResult proc;
    try {
      // Timeout membunuh proses (runProcessWithTimeout) — .timeout() pada
      // Process.run membiarkan konversi berjalan sebagai orphan berjam-jam.
      final (runResult, timedOut) = await runProcessWithTimeout(
        bin,
        [
          '--mlx-path',
          modelArg,
          '--gguf-path',
          outputArg,
        ],
        timeout: Duration(seconds: timeoutSec),
      );
      if (timedOut) {
        return ToolResult(
            callId: '',
            content: 'error: konversi timeout setelah ${timeoutSec}s',
            isError: true);
      }
      proc = runResult;
    } on ProcessException catch (e) {
      return ToolResult(
        callId: '',
        content:
            'mlx_convert tidak tersedia: binary "$bin" gagal dijalankan '
            '(${e.message}). Pasang mlx-lm atau set TIKO_MLX_BIN '
            '(fail-closed).',
        isError: true,
      );
    } on TimeoutException {
      return ToolResult(
          callId: '',
          content: 'error: konversi timeout setelah ${timeoutSec}s',
          isError: true);
    }
    if (proc.exitCode != 0) {
      final err = proc.stderr.toString().trim();
      return ToolResult(
        callId: '',
        content: 'error: mlx_lm.convert exit=${proc.exitCode}: '
            '${err.length > 500 ? '${err.substring(0, 500)}…' : err}',
        isError: true,
      );
    }
    final out = proc.stdout.toString().trim();
    return ToolResult(
      callId: '',
      content:
          'mlx_convert: selesai → $outputArg${out.isEmpty ? '' : '\n$out'}',
    );
  }
}
