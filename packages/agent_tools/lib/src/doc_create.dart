import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_core/agent_core.dart';
import 'package:archive/archive.dart' as arc;

import 'file_safety.dart';
import 'path_safety.dart';

String _xmlEscape(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll(String.fromCharCode(39), '&#39;');

/// Satu run inline: teks + atribut gaya sederhana.
class _Run {
  const _Run(this.text, {this.bold = false, this.italic = false, this.code = false});
  final String text;
  final bool bold;
  final bool italic;
  final bool code;
}

/// Tokenisasi inline markdown minimal: **bold**, *italic*, `code`.
List<_Run> _inlineRuns(String text) {
  final runs = <_Run>[];
  var bold = false;
  var italic = false;
  var code = false;
  final tokenRe = RegExp(r'(\*\*|\*|`)');
  var rest = text;
  final buf = StringBuffer();
  void flush() {
    if (buf.isNotEmpty) {
      runs.add(_Run(buf.toString(),
          bold: bold, italic: italic, code: code));
      buf.clear();
    }
  }

  while (rest.isNotEmpty) {
    final m = tokenRe.firstMatch(rest);
    if (m == null) {
      buf.write(rest);
      break;
    }
    buf.write(rest.substring(0, m.start));
    final token = m.group(0)!;
    rest = rest.substring(m.end);
    if (token == '**') {
      flush();
      bold = !bold;
    } else if (token == '*') {
      flush();
      italic = !italic;
    } else {
      flush();
      code = !code;
    }
  }
  flush();
  return runs;
}

class _Block {
  const _Block(this.kind, this.lines, {this.level = 1});
  final String kind; // heading | paragraph | bullet | numbered | code | quote | hr
  final List<String> lines;
  final int level;
}

/// Parser block markdown baris-per-baris (subset deterministik: heading,
/// paragraf, bullet, numbered, code fence, blockquote, hr).
List<_Block> _parseBlocks(String markdown) {
  final blocks = <_Block>[];
  final lines = markdown.replaceAll('\r\n', '\n').split('\n');
  var para = <String>[];
  void flushPara() {
    if (para.isNotEmpty) {
      blocks.add(_Block('paragraph', List.of(para)));
      para = [];
    }
  }

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final h = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(line);
    if (h != null) {
      flushPara();
      blocks.add(_Block('heading', [h.group(2)!], level: h.group(1)!.length));
      continue;
    }
    if (RegExp(r'^\s*---+\s*$').hasMatch(line)) {
      flushPara();
      blocks.add(const _Block('hr', <String>[]));
      continue;
    }
    if (line.trimLeft().startsWith('```')) {
      flushPara();
      final code = <String>[];
      i++;
      while (i < lines.length && !lines[i].trimLeft().startsWith('```')) {
        code.add(lines[i]);
        i++;
      }
      blocks.add(_Block('code', code));
      continue;
    }
    final bullet = RegExp(r'^\s*[-*+]\s+(.*)$').firstMatch(line);
    if (bullet != null) {
      flushPara();
      blocks.add(_Block('bullet', [bullet.group(1)!]));
      continue;
    }
    final numbered = RegExp(r'^\s*\d+[.)]\s+(.*)$').firstMatch(line);
    if (numbered != null) {
      flushPara();
      blocks.add(_Block('numbered', [numbered.group(1)!]));
      continue;
    }
    final quote = RegExp(r'^\s*>\s?(.*)$').firstMatch(line);
    if (quote != null) {
      flushPara();
      blocks.add(_Block('quote', [quote.group(1)!]));
      continue;
    }
    if (line.trim().isEmpty) {
      flushPara();
      continue;
    }
    para.add(line);
  }
  flushPara();
  return blocks;
}

String _renderHtml(List<_Block> blocks, String title) {
  final body = StringBuffer();
  var listOpen = '';
  void closeList() {
    if (listOpen.isNotEmpty) {
      body.write(listOpen == 'ul' ? '</ul>\n' : '</ol>\n');
      listOpen = '';
    }
  }

  for (final b in blocks) {
    final runs = [for (final l in b.lines) ..._inlineRuns(l)];
    String inline() => runs
        .map((r) => r.code
            ? '<code>${_xmlEscape(r.text)}</code>'
            : '${r.bold ? '<strong>' : ''}${r.italic ? '<em>' : ''}'
                '${_xmlEscape(r.text)}'
                '${r.italic ? '</em>' : ''}${r.bold ? '</strong>' : ''}')
        .join();
    switch (b.kind) {
      case 'heading':
        closeList();
        body.writeln('<h${b.level}>${inline()}</h${b.level}>');
        break;
      case 'bullet':
        if (listOpen != 'ul') {
          closeList();
          body.writeln('<ul>');
          listOpen = 'ul';
        }
        body.writeln('<li>${inline()}</li>');
        break;
      case 'numbered':
        if (listOpen != 'ol') {
          closeList();
          body.writeln('<ol>');
          listOpen = 'ol';
        }
        body.writeln('<li>${inline()}</li>');
        break;
      case 'code':
        closeList();
        body.writeln(
            '<pre><code>${_xmlEscape(b.lines.join('\n'))}</code></pre>');
        break;
      case 'quote':
        closeList();
        body.writeln('<blockquote><p>${inline()}</p></blockquote>');
        break;
      case 'hr':
        closeList();
        body.writeln('<hr>');
        break;
      default:
        closeList();
        body.writeln('<p>${inline()}</p>');
    }
  }
  closeList();
  return '''<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="utf-8">
<title>${_xmlEscape(title)}</title>
<style>body{max-width:48rem;margin:2rem auto;padding:0 1rem;font-family:sans-serif;line-height:1.6}
pre{background:#f5f5f5;padding:.75rem;overflow-x:auto}code{font-family:monospace}</style>
</head>
<body>
$body</body>
</html>
''';
}

// ==== DOCX (OOXML minimal, pola xlsx_tools: ZIP+XML tanpa dependensi baru) ====

String _docxParagraph(List<_Run> runs,
    {bool heading = false, int level = 1, bool mono = false, bool quote = false}) {
  final sizeHalfPoints = switch (level) {
    1 => 64,
    2 => 52,
    3 => 44,
    4 => 36,
    5 => 32,
    _ => 28,
  };
  final rPr = StringBuffer();
  String runXml(_Run r) {
    final props = StringBuffer();
    if (heading || r.bold) props.write('<w:b/>');
    if (r.italic || quote) props.write('<w:i/>');
    if (r.code || mono) {
      props.write('<w:rFonts w:ascii="Consolas" w:hAnsi="Consolas"/>');
    }
    if (heading) props.write('<w:sz w:val="$sizeHalfPoints"/>');
    final p = props.toString();
    return '<w:r>${p.isEmpty ? '' : '<w:rPr>$p</w:rPr>'}'
        '<w:t xml:space="preserve">${_xmlEscape(r.text)}</w:t></w:r>';
  }

  for (final r in runs) {
    rPr.write(runXml(r));
  }
  if (rPr.isEmpty) rPr.write('<w:r><w:t xml:space="preserve"></w:t></w:r>');
  return '<w:p>$rPr</w:p>';
}

Uint8List _buildDocx(List<_Block> blocks, String title) {
  final body = StringBuffer();
  body.write(_docxParagraph(
      [_Run(title, bold: true)], heading: true, level: 1));
  for (final b in blocks) {
    switch (b.kind) {
      case 'heading':
        body.write(_docxParagraph(
            [for (final l in b.lines) ..._inlineRuns(l)],
            heading: true,
            level: b.level));
        break;
      case 'bullet':
        body.write(_docxParagraph(
            [const _Run('• '), ..._inlineRuns(b.lines.first)]));
        break;
      case 'numbered':
        body.write(_docxParagraph(
            [const _Run('- '), ..._inlineRuns(b.lines.first)]));
        break;
      case 'code':
        for (final l in b.lines) {
          body.write(_docxParagraph([_Run(l)], mono: true));
        }
        break;
      case 'quote':
        body.write(_docxParagraph(
            [for (final l in b.lines) ..._inlineRuns(l)], quote: true));
        break;
      case 'hr':
        body.write(_docxParagraph([_Run('─' * 40)]));
        break;
      default:
        body.write(_docxParagraph(
            [for (final l in b.lines) ..._inlineRuns(l)]));
    }
  }
  final document = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>$body
<w:sectPr><w:pgSz w:w="11906" w:h="16838"/></w:sectPr></w:body></w:document>''';
  final contentTypes =
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
</Types>''';
  final rels =
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''';

  final encoder = arc.ZipEncoder();
  final out = arc.Archive();
  void add(String path, String content) {
    final data = utf8.encode(content);
    out.addFile(arc.ArchiveFile(path, data.length, data));
  }

  add('[Content_Types].xml', contentTypes);
  add('_rels/.rels', rels);
  add('word/document.xml', document);
  return encoder.encode(out) as Uint8List;
}

// ==== PDF minimal (pola research_pdf: Helvetica A4 single-stream, pure Dart) ====

String _pdfEscape(String s) => s
    .replaceAll('\\', r'\\')
    .replaceAll('(', r'\(')
    .replaceAll(')', r'\)');

String _pdfSanitize(String s) {
  final buf = StringBuffer();
  for (final ch in s.runes) {
    buf.write(ch <= 0xFF ? String.fromCharCode(ch) : '?');
  }
  return buf.toString();
}

/// Flatten blocks ke baris teks PDF (lebar ~92 kolom, indentasi list).
List<String> _pdfLines(List<_Block> blocks) {
  final out = <String>[];
  String wrap(String prefix, String text, [String cont = '  ']) {
    final words = text.split(' ');
    var line = prefix;
    var first = true;
    for (final w in words) {
      final candidate = first ? '$prefix$w' : '$line $w';
      if (candidate.length > 92 && !first) {
        out.add(line);
        line = '$cont$w';
      } else {
        line = candidate;
      }
      first = false;
    }
    out.add(line);
    return '';
  }

  for (final b in blocks) {
    switch (b.kind) {
      case 'heading':
        out.add('');
        out.add('= ${b.lines.join(' ').toUpperCase()}');
        break;
      case 'bullet':
        out.add(wrap('- ', b.lines.join(' ')));
        break;
      case 'numbered':
        out.add(wrap('# ', b.lines.join(' ')));
        break;
      case 'code':
        out.addAll(b.lines.map((l) => '    $l'));
        break;
      case 'quote':
        out.add(wrap('> ', b.lines.join(' ')));
        break;
      case 'hr':
        out.add('-' * 40);
        break;
      default:
        out.add(wrap('', b.lines.join(' ')));
    }
  }
  return out;
}

Uint8List _buildPdf(List<_Block> blocks, String title) {
  final lines = <String>[title, '=' * (title.length.clamp(1, 92)), ''];
  lines.addAll(_pdfLines(blocks));
  const perPage = 56;
  final pages = <List<String>>[
    for (var i = 0; i < lines.length; i += perPage)
      lines.sublist(i, i + perPage > lines.length ? lines.length : i + perPage),
  ];
  if (pages.isEmpty) pages.add(const <String>[]);

  final buf = BytesBuilder();
  buf.add(const [0x25, 0x50, 0x44, 0x46, 0x2d, 0x31, 0x2e, 0x34, 0x0a]);
  final offsets = <int>[];
  void addObject(int num, String body) {
    offsets.add(buf.length);
    buf.add(latin1.encode('$num 0 obj\n$body\nendobj\n'));
  }

  final firstContentObj = 4 + pages.length;
  addObject(1, '<< /Type /Catalog /Pages 2 0 R >>');
  addObject(
    2,
    '<< /Type /Pages /Count ${pages.length} '
    '/Kids [${[for (var i = 0; i < pages.length; i++) '${4 + i} 0 R'].join(' ')}] >>',
  );
  addObject(3, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
  for (var p = 0; p < pages.length; p++) {
    const y = 800;
    final stream = 'BT /F1 10 Tf 14 TL 50 $y Td\n'
        '${pages[p].map((l) => '(${_pdfEscape(_pdfSanitize(l))}) Tj T*').join('\n')}\n'
        'ET';
    final contentNum = firstContentObj + p;
    addObject(
      4 + p,
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
      '/Resources << /Font << /F1 3 0 R >> >> /Contents $contentNum 0 R >>',
    );
    addObject(
      contentNum,
      '<< /Length ${latin1.encode(stream).length} >>\nstream\n$stream\nendstream',
    );
  }
  final xrefStart = buf.length;
  final xref = StringBuffer('xref\n0 ${offsets.length + 1}\n')
    ..write('0000000000 65535 f \n');
  for (final off in offsets) {
    xref.write('${off.toString().padLeft(10, '0')} 00000 n \n');
  }
  buf.add(latin1.encode(xref.toString()));
  buf.add(latin1.encode(
      'trailer\n<< /Size ${offsets.length + 1} /Root 1 0 R >>\n'
      'startxref\n$xrefStart\n%%EOF\n'));
  return buf.toBytes();
}

/// doc_create — buat dokumen dari markdown di workspace (GUI-TOOLS-P2):
/// format `html` (dokumen lengkap + CSS inline), `docx` (OOXML minimal,
/// pola xlsx_tools), atau `pdf` (Helvetica A4 multi-halaman, pola
/// research_pdf). Sumber: `markdown` inline atau `source` file .md di
/// workspace. Deterministik, tanpa dependensi baru, tanpa jaringan.
/// File yang sudah ada dibackup ke `.bak`; penulisan dijail ke workspace.
class DocCreateTool implements Tool {
  const DocCreateTool({this.workspaceRoot = '.'});

  final String workspaceRoot;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'doc_create',
    description:
        'Buat dokumen dari markdown: format html | docx | pdf (default '
        'mengikuti ekstensi path). Sumber: `markdown` inline atau `source` '
        'file .md di workspace. File lama dibackup ke .bak.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'path': {
          'type': 'string',
          'description': 'Path output relatif workspace (.html/.docx/.pdf).',
        },
        'format': {
          'type': 'string',
          'enum': ['html', 'docx', 'pdf'],
          'description': 'Format output (default dari ekstensi path).',
        },
        'markdown': {
          'type': 'string',
          'description': 'Konten markdown sumber (inline).',
        },
        'source': {
          'type': 'string',
          'description': 'Path file .md sumber relatif workspace.',
        },
        'title': {
          'type': 'string',
          'description': 'Judul dokumen (default: heading pertama / nama file).',
        },
      },
      'required': ['path'],
    },
    risk: 'medium',
  );

  Future<(String, String)> _loadMarkdown(
      Map<String, dynamic> args, String rel) async {
    final inline = args['markdown'] as String?;
    final source = (args['source'] as String?)?.trim() ?? '';
    if ((inline == null || inline.isEmpty) && source.isEmpty) {
      throw ArgumentError('isi `markdown` atau `source` wajib diisi');
    }
    if (inline != null && inline.isNotEmpty && source.isNotEmpty) {
      throw ArgumentError('pilih salah satu: `markdown` atau `source`');
    }
    if (source.isNotEmpty) {
      final srcResolved = PathSafety.resolveInRoot(workspaceRoot, source);
      if (srcResolved == null) {
        throw ArgumentError('source di luar workspace');
      }
      final f = File(srcResolved);
      if (!f.existsSync()) {
        throw StateError('file sumber tidak ditemukan: $source');
      }
      return (f.readAsStringSync(), source);
    }
    return (inline!, rel);
  }

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final rel = (args['path'] as String?)?.trim() ?? '';
    try {
      if (rel.isEmpty) {
        return const ToolResult(
            callId: '', content: 'path wajib diisi', isError: true);
      }
      final (markdown, sourceName) = await _loadMarkdown(args, rel);
      final ext = (args['format'] as String?) ??
              (rel.contains('.')
                  ? rel.substring(rel.lastIndexOf('.') + 1).toLowerCase()
                  : '');
      final format = switch (ext) {
        'html' => 'html',
        'docx' => 'docx',
        'pdf' => 'pdf',
        _ => rel.toLowerCase().endsWith('.html')
            ? 'html'
            : rel.toLowerCase().endsWith('.docx')
                ? 'docx'
                : rel.toLowerCase().endsWith('.pdf')
                    ? 'pdf'
                    : throw ArgumentError(
                        'format harus html | docx | pdf '
                        '(dari argumen atau ekstensi path)'),
      };
      final blocks = _parseBlocks(markdown);
      final firstHeading = blocks
          .where((b) => b.kind == 'heading')
          .map((b) => b.lines.join(' '))
          .firstWhere((t) => t.trim().isNotEmpty, orElse: () => '');
      final title = ((args['title'] as String?)?.trim() ?? '').isNotEmpty
          ? (args['title'] as String).trim()
          : (firstHeading.isEmpty ? sourceName : firstHeading);
      final displayTitle = title.isEmpty ? 'Dokumen' : title;

      final denial = writeDenial(rel);
      if (denial != null) {
        return ToolResult(callId: '', content: denial, isError: true);
      }
      final resolved = PathSafety.resolveInRoot(workspaceRoot, rel);
      if (resolved == null) {
        return const ToolResult(
            callId: '', content: 'Path di luar workspace', isError: true);
      }
      final backupPath = PathSafety.resolveInRoot(workspaceRoot, '$rel.bak');
      if (backupPath == null) {
        return const ToolResult(
            callId: '',
            content: 'Path backup tidak aman; operasi dibatalkan.',
            isError: true);
      }
      final file = File(resolved);
      if (await file.exists()) {
        await file.copy(backupPath);
      }
      await file.parent.create(recursive: true);
      final rechecked = PathSafety.resolveInRoot(workspaceRoot, rel);
      if (rechecked == null || rechecked != file.absolute.path) {
        return const ToolResult(
            callId: '',
            content: 'Path berubah saat penulisan; operasi dibatalkan.',
            isError: true);
      }

      final bytes = switch (format) {
        'html' => utf8.encode(_renderHtml(blocks, displayTitle)),
        'docx' => _buildDocx(blocks, displayTitle),
        _ => _buildPdf(blocks, displayTitle),
      };
      await file.writeAsBytes(bytes);
      return ToolResult(
        callId: '',
        content: 'OK $format ${bytes.length} bytes -> $rel '
            '(${blocks.length} blok dari $sourceName)',
      );
    } on ArgumentError catch (e) {
      return ToolResult(
          callId: '', content: '${e.message ?? e}', isError: true);
    } on StateError catch (e) {
      return ToolResult(callId: '', content: e.message, isError: true);
    }
  }
}
