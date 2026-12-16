/// C1 — renderer markdown minimal tanpa dependency pihak ketiga.
///
/// Mendukung subset yang paling sering muncul di balasan agent:
/// heading `#`–`######`, paragraf, bullet `- `/`* `, ordered `1. `,
/// blockquote `> `, tabel sederhana berpemisah `|`, inline `**bold**`,
/// `*italic*`, backtick `code`, link `[label](url)`, dan code fence
/// ``` ```lang … ``` ``` dengan tombol salin. BUKAN CommonMark penuh —
/// sintaks di luar subset dirender apa adanya (fail-open teks mentah).
library;

import 'dart:async';
import 'dart:convert';

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'tiko_widget_labels.dart';
import 'package:flutter/services.dart';

sealed class MarkdownBlock {
  const MarkdownBlock();
}

class MdHeading extends MarkdownBlock {
  const MdHeading(this.level, this.text);
  final int level;
  final String text;
}

class MdParagraph extends MarkdownBlock {
  const MdParagraph(this.text);
  final String text;
}

class MdList extends MarkdownBlock {
  const MdList({
    required this.ordered,
    required this.items,
    this.checked = const [],
  });
  final bool ordered;
  final List<String> items;

  /// Task list (GFM): per item `null` = bullet biasa, `false` = kotak kosong
  /// `[ ]`, `true` = kotak terisi `[x]`. Panjang boleh lebih pendek dari
  /// [items] — sisanya dianggap bullet biasa.
  final List<bool?> checked;
}

class MdImage extends MarkdownBlock {
  const MdImage({required this.url, required this.alt});
  final String url;
  final String alt;
}

class MdQuote extends MarkdownBlock {
  const MdQuote(this.text);
  final String text;
}

class MdTable extends MarkdownBlock {
  const MdTable({required this.header, required this.rows});
  final List<String> header;
  final List<List<String>> rows;
}

class MdCode extends MarkdownBlock {
  const MdCode({this.lang, required this.code});
  final String? lang;
  final String code;
}

/// UI-UX-06: blok rumus matematika `$$...$$` (display). DIRENDER SEBAGAI
/// teks monospace bergaya kotak — bukan typeset LaTeX grafis; subset
/// markdown ini sengaja bebas dependency, jadi render grafis penuh
/// ditunda. Fail-open: rumus ditampilkan apa adanya, tidak pernah hilang.
class MdMath extends MarkdownBlock {
  const MdMath(this.expr);
  final String expr;
}

final RegExp _heading = RegExp(r'^(#{1,6})\s+(.*)$');
final RegExp _bullet = RegExp(r'^\s*[-*]\s+(.*)$');
final RegExp _ordered = RegExp(r'^\s*\d+[.)]\s+(.*)$');
final RegExp _tableSep = RegExp(r'^\s*\|?[\s:|-]*-[\s:|-]*\|?\s*$');
final RegExp _fence = RegExp(r'^(```|~~~)\s*([A-Za-z0-9_+#.-]*)\s*$');
final RegExp _imageLine = RegExp(r'^!\[(.*?)\]\(([^)\s]+)\)$');
final RegExp _taskOpen = RegExp(r'^\[ \]\s+');
final RegExp _taskDone = RegExp(r'^\[[xX]\]\s+');
final RegExp _mathOneLine = RegExp(r'^\s*\$\$(.+)\$\$\s*$');
final RegExp _mathFence = RegExp(r'^\s*\$\$\s*$');

/// Syntax highlight minimal pure-Dark (tanpa dependensi) untuk code fence:
/// komentar, string, angka, dan kata kunci per keluarga bahasa. Bukan
/// parser penuh — pewarnaan regex per token; bahasa tak dikenal tetap
/// mendapat komentar/string/angka tanpa kata kunci (fail-open).
abstract final class MdSyntax {
  static const _keywordsDart = [
    'abstract',
    'as',
    'async',
    'await',
    'break',
    'case',
    'catch',
    'class',
    'const',
    'continue',
    'default',
    'do',
    'else',
    'enum',
    'extends',
    'extension',
    'external',
    'factory',
    'false',
    'final',
    'finally',
    'for',
    'get',
    'if',
    'implements',
    'import',
    'in',
    'interface',
    'is',
    'late',
    'library',
    'mixin',
    'new',
    'null',
    'on',
    'part',
    'required',
    'rethrow',
    'return',
    'sealed',
    'set',
    'show',
    'static',
    'super',
    'switch',
    'sync',
    'this',
    'throw',
    'true',
    'try',
    'typedef',
    'var',
    'void',
    'while',
    'with',
    'yield',
  ];
  static const _keywordsJs = [
    'async',
    'await',
    'break',
    'case',
    'catch',
    'class',
    'const',
    'continue',
    'default',
    'delete',
    'do',
    'else',
    'export',
    'extends',
    'false',
    'finally',
    'for',
    'function',
    'if',
    'import',
    'in',
    'instanceof',
    'let',
    'new',
    'null',
    'return',
    'super',
    'switch',
    'this',
    'throw',
    'true',
    'try',
    'typeof',
    'undefined',
    'var',
    'void',
    'while',
    'yield',
  ];
  static const _keywordsPython = [
    'and',
    'as',
    'assert',
    'async',
    'await',
    'break',
    'class',
    'continue',
    'def',
    'del',
    'elif',
    'else',
    'except',
    'False',
    'finally',
    'for',
    'from',
    'global',
    'if',
    'import',
    'in',
    'is',
    'lambda',
    'None',
    'not',
    'or',
    'pass',
    'raise',
    'return',
    'self',
    'True',
    'try',
    'while',
    'with',
    'yield',
  ];
  static const _keywordsGo = [
    'break',
    'case',
    'chan',
    'const',
    'continue',
    'default',
    'defer',
    'else',
    'fallthrough',
    'for',
    'func',
    'go',
    'goto',
    'if',
    'import',
    'interface',
    'map',
    'nil',
    'package',
    'range',
    'return',
    'select',
    'struct',
    'switch',
    'type',
    'var',
  ];
  static const _keywordsRust = [
    'as',
    'async',
    'await',
    'break',
    'const',
    'continue',
    'crate',
    'dyn',
    'else',
    'enum',
    'extern',
    'false',
    'fn',
    'for',
    'if',
    'impl',
    'in',
    'let',
    'loop',
    'match',
    'mod',
    'move',
    'mut',
    'pub',
    'ref',
    'return',
    'self',
    'static',
    'struct',
    'super',
    'trait',
    'true',
    'type',
    'unsafe',
    'use',
    'where',
    'while',
  ];
  static const _keywordsSql = [
    'AND',
    'AS',
    'ASC',
    'BY',
    'CREATE',
    'DELETE',
    'DESC',
    'DISTINCT',
    'DROP',
    'FROM',
    'GROUP',
    'HAVING',
    'IN',
    'INNER',
    'INSERT',
    'INTO',
    'JOIN',
    'LEFT',
    'LIMIT',
    'NOT',
    'NULL',
    'ON',
    'OR',
    'ORDER',
    'OUTER',
    'RIGHT',
    'SELECT',
    'SET',
    'TABLE',
    'UPDATE',
    'VALUES',
    'WHERE',
  ];

  static Set<String> _keywordsFor(String? lang) {
    final l = (lang ?? '').toLowerCase();
    if (const {
      'dart',
      'kt',
      'kotlin',
      'java',
      'c',
      'cpp',
      'cs',
      'swift',
    }.contains(l)) {
      return _keywordsDart.toSet();
    }
    if (const {
      'js',
      'jsx',
      'ts',
      'tsx',
      'javascript',
      'typescript',
    }.contains(l)) {
      return _keywordsJs.toSet();
    }
    if (const {
      'py',
      'python',
      'rb',
      'ruby',
      'sh',
      'bash',
      'yaml',
      'yml',
    }.contains(l)) {
      return _keywordsPython.toSet();
    }
    if (const {'go', 'rust'}.contains(l)) {
      return l == 'go' ? _keywordsGo.toSet() : _keywordsRust.toSet();
    }
    if (const {'sql', 'sqlite'}.contains(l)) return _keywordsSql.toSet();
    if (const {'json'}.contains(l)) return {'true', 'false', 'null'};
    return const {};
  }

  /// Master regex per baris: string | angka | kata. Komentar ditangani
  /// terpisah per keluarga (urutan evaluasi: komentar dulu supaya `//` di
  /// dalam string tetap string).
  static final _token = RegExp(
    '("(?:[^"\\\\]|\\\\.)*"?|'
    "\\'(?:[^'\\\\]|\\\\.)*\\'?"
    '|`[^`]*`|'
    r'\b\d+(?:\.\d+)?\b|'
    r'[A-Za-z_][A-Za-z0-9_]*)',
  );

  static String? _lineComment(String? lang) {
    final l = (lang ?? '').toLowerCase();
    if (const {'sql', 'sqlite'}.contains(l)) return '--';
    if (const {
      'py',
      'python',
      'rb',
      'ruby',
      'sh',
      'bash',
      'yaml',
      'yml',
    }.contains(l)) {
      return '#';
    }
    if (l.isEmpty) return null;
    return '//';
  }

  /// Pisahkan [code] menjadi TextSpan berwarna. [base] adalah gaya teks
  /// kode monospace; warna token ditentukan tema (light/dark).
  static List<TextSpan> highlight(
    String code,
    String? lang, {
    required TextStyle base,
    required Color commentColor,
    required Color stringColor,
    required Color keywordColor,
    required Color numberColor,
  }) {
    final keywords = _keywordsFor(lang);
    final commentPrefix = _lineComment(lang);
    final spans = <TextSpan>[];

    void plain(String text) {
      if (text.isNotEmpty) spans.add(TextSpan(text: text));
    }

    void tokenize(String line) {
      var pos = 0;
      for (final m in _token.allMatches(line)) {
        if (m.start < pos) continue;
        plain(line.substring(pos, m.start));
        final token = m.group(0)!;
        final style =
            token.startsWith('"') ||
                token.startsWith("'") ||
                token.startsWith('`')
            ? base.copyWith(color: stringColor)
            : int.tryParse(token) != null || double.tryParse(token) != null
            ? base.copyWith(color: numberColor)
            : keywords.contains(token)
            ? base.copyWith(color: keywordColor)
            : null;
        spans.add(TextSpan(text: token, style: style));
        pos = m.end;
      }
      plain(line.substring(pos));
    }

    final lines = const LineSplitter().convert(code);
    for (var li = 0; li < lines.length; li++) {
      if (li > 0) spans.add(const TextSpan(text: '\n'));
      final line = lines[li];
      if (commentPrefix != null) {
        final idx = line.indexOf(commentPrefix);
        if (idx == 0) {
          spans.add(
            TextSpan(
              text: line,
              style: base.copyWith(color: commentColor),
            ),
          );
          continue;
        }
        // Komentar di tengah baris hanya bila tidak di dalam string yang
        // sudah dibuka — pendekatan sederhana: hitung jumlah tanda kutip.
        if (idx > 0 &&
            "'".allMatches(line.substring(0, idx)).length % 2 == 0 &&
            '"'.allMatches(line.substring(0, idx)).length % 2 == 0) {
          tokenize(line.substring(0, idx));
          spans.add(
            TextSpan(
              text: line.substring(idx),
              style: base.copyWith(color: commentColor),
            ),
          );
          continue;
        }
      }
      tokenize(line);
    }
    return spans;
  }
}

/// Task list (GFM): `null` = bukan task, `false`/`true` = status kotak.
bool? _taskState(String item) {
  if (_taskOpen.hasMatch(item)) return false;
  if (_taskDone.hasMatch(item)) return true;
  return null;
}

String _stripTaskMarker(String item) =>
    item.replaceFirst(_taskOpen, '').replaceFirst(_taskDone, '');

/// Parse teks markdown menjadi blok-blok render. Tidak pernah throw —
/// baris yang tak dikenal masuk paragraf teks mentah.
List<MarkdownBlock> parseMarkdownBlocks(String source) {
  final blocks = <MarkdownBlock>[];
  final lines = const LineSplitter().convert(source);
  var i = 0;
  while (i < lines.length) {
    final line = lines[i];
    final fence = _fence.firstMatch(line);
    if (fence != null) {
      final lang = fence.group(2)?.trim();
      final marker = fence.group(1)!;
      final code = <String>[];
      i++;
      var closed = false;
      while (i < lines.length) {
        final candidate = lines[i];
        if (_fence.firstMatch(candidate) != null &&
            candidate.trimLeft().startsWith(marker)) {
          closed = true;
          i++;
          break;
        }
        code.add(candidate);
        i++;
      }
      blocks.add(
        MdCode(
          lang: lang != null && lang.isNotEmpty ? lang : null,
          code: code.join('\n'),
        ),
      );
      if (!closed) break;
      continue;
    }
    final mathOne = _mathOneLine.firstMatch(line);
    if (mathOne != null) {
      blocks.add(MdMath(mathOne.group(1)!.trim()));
      i++;
      continue;
    }
    if (_mathFence.hasMatch(line)) {
      final expr = <String>[];
      i++;
      var closed = false;
      while (i < lines.length) {
        if (_mathFence.hasMatch(lines[i])) {
          closed = true;
          i++;
          break;
        }
        expr.add(lines[i]);
        i++;
      }
      blocks.add(MdMath(expr.join('\n')));
      if (!closed) break;
      continue;
    }
    if (line.trim().isEmpty) {
      i++;
      continue;
    }
    final heading = _heading.firstMatch(line);
    if (heading != null) {
      blocks.add(MdHeading(heading.group(1)!.length, heading.group(2)!.trim()));
      i++;
      continue;
    }
    final bulletMatch = _bullet.firstMatch(line);
    final orderedMatch = _ordered.firstMatch(line);
    if (bulletMatch != null || orderedMatch != null) {
      final ordered = bulletMatch == null;
      final items = <String>[
        (ordered ? orderedMatch! : bulletMatch).group(1)!.trim(),
      ];
      final checked = <bool?>[_taskState(items.first)];
      i++;
      while (i < lines.length && lines[i].trim().isNotEmpty) {
        final continuation = lines[i].trim();
        final nextBullet = _bullet.firstMatch(lines[i]);
        final nextOrdered = _ordered.firstMatch(lines[i]);
        if (nextBullet != null && !ordered) {
          final raw = nextBullet.group(1)!.trim();
          items.add(raw);
          checked.add(_taskState(raw));
          i++;
          continue;
        }
        if (nextOrdered != null && ordered) {
          final raw = nextOrdered.group(1)!.trim();
          items.add(raw);
          checked.add(_taskState(raw));
          i++;
          continue;
        }
        items[items.length - 1] = '${items.last} $continuation';
        i++;
      }
      // Task state dihitung sebelum lanjutan baris digabung, jadi lepaskan
      // penanda `[ ]`/`[x]` dari teks item di sini.
      blocks.add(
        MdList(
          ordered: ordered,
          items: [for (final item in items) _stripTaskMarker(item)],
          checked: checked,
        ),
      );
      continue;
    }
    if (line.trimLeft().startsWith('>')) {
      final quote = <String>[line.trimLeft().substring(1).trim()];
      i++;
      while (i < lines.length && lines[i].trim().isNotEmpty) {
        final q = lines[i];
        quote.add(
          q.trimLeft().startsWith('>')
              ? q.trimLeft().substring(1).trim()
              : q.trim(),
        );
        i++;
      }
      blocks.add(MdQuote(quote.join(' ')));
      continue;
    }
    if (line.contains('|') &&
        i + 1 < lines.length &&
        _tableSep.hasMatch(lines[i + 1])) {
      final header = splitTableRow(line).where((c) => c.isNotEmpty).toList();
      if (header.isNotEmpty) {
        i += 2;
        final rows = <List<String>>[];
        while (i < lines.length &&
            lines[i].trim().isNotEmpty &&
            lines[i].contains('|')) {
          rows.add(splitTableRow(lines[i]).where((c) => c.isNotEmpty).toList());
          i++;
        }
        blocks.add(MdTable(header: header, rows: rows));
        continue;
      }
    }
    final imageLine = _imageLine.firstMatch(line.trim());
    if (imageLine != null) {
      blocks.add(
        MdImage(
          url: imageLine.group(2)!,
          alt: imageLine.group(1)?.trim() ?? '',
        ),
      );
      i++;
      continue;
    }
    final paragraph = <String>[line.trim()];
    i++;
    while (i < lines.length &&
        lines[i].trim().isNotEmpty &&
        _heading.firstMatch(lines[i]) == null &&
        _bullet.firstMatch(lines[i]) == null &&
        _ordered.firstMatch(lines[i]) == null &&
        _fence.firstMatch(lines[i]) == null &&
        _imageLine.firstMatch(lines[i].trim()) == null &&
        _mathOneLine.firstMatch(lines[i]) == null &&
        !_mathFence.hasMatch(lines[i]) &&
        !lines[i].trimLeft().startsWith('>')) {
      paragraph.add(lines[i].trim());
      i++;
    }
    blocks.add(MdParagraph(paragraph.join('\n')));
  }
  return blocks;
}

/// Pecah baris tabel; kosongkan sel pertama/terakhir kosong pada
/// bentuk `| a | b |` maupun `a | b`.
List<String> splitTableRow(String line) {
  var row = line.trim();
  if (row.startsWith('|')) row = row.substring(1);
  if (row.endsWith('|')) row = row.substring(0, row.length - 1);
  return [for (final c in row.split('|')) c.trim()];
}

final RegExp _inline = RegExp(
  r'(\*\*(.+?)\*\*)'
  r'|(\*(.+?)\*)'
  r'|(`(.+?)`)'
  r'|(!\[(.+?)\]\(([^)\s]+)\))'
  r'|(\[(.+?)\]\(([^)\s]+)\))'
  r'|(~~(.+?)~~)'
      // Inline math `$...$`: wajib tanpa spasi setelah `$` pembuka dan
      // sebelum `$` penutup agar harga "$5 dan $10" tidak dianggap rumus.
  r'|(\$([^\s$][^$\n]*?[^\s$]|[^\s$])\$)',
  dotAll: true,
);

/// Ubah teks dengan markup inline menjadi [TextSpan] beranak:
/// `**bold**`, `*italic*`, `` `code` ``, `[label](url)`, `![alt](url)`
/// (dirender [WidgetSpan] gambar dengan fallback teks), dan `~~strike~~`.
///
/// Bila [onOpenLink] diberikan, link `[label](url)` mendapat recognizer tap
/// yang memanggilnya; recognizer yang dibuat dilaporkan lewat [onRecognizer]
/// agar pemilik state bisa memanggil dispose (pola lifecycle flutter). Tanpa
/// [onOpenLink], link hanya diberi gaya — perilaku lama (fail-closed).
TextSpan buildInlineSpans(
  String text, {
  required TextStyle base,
  required TextStyle codeStyle,
  required TextStyle linkStyle,
  void Function(Uri url)? onOpenLink,
  void Function(TapGestureRecognizer recognizer)? onRecognizer,
}) {
  final spans = <InlineSpan>[];
  var last = 0;
  for (final m in _inline.allMatches(text)) {
    if (m.start > last) {
      spans.add(TextSpan(text: text.substring(last, m.start)));
    }
    if (m.group(1) != null) {
      spans.add(
        TextSpan(
          text: m.group(2),
          style: base.copyWith(fontWeight: FontWeight.w700),
        ),
      );
    } else if (m.group(3) != null) {
      spans.add(
        TextSpan(
          text: m.group(4),
          style: base.copyWith(fontStyle: FontStyle.italic),
        ),
      );
    } else if (m.group(5) != null) {
      spans.add(TextSpan(text: m.group(6), style: codeStyle));
    } else if (m.group(7) != null) {
      final url = m.group(9)!;
      final alt = m.group(8) ?? '';
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220, maxWidth: 420),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(
                url,
                fit: BoxFit.contain,
                errorBuilder: (context, __, ___) => Text(
                  TikoWidgetLabels.of(context).imagePlaceholder(alt),
                  style: base.copyWith(fontStyle: FontStyle.italic),
                ),
              ),
            ),
          ),
        ),
      );
    } else if (m.group(10) != null) {
      TapGestureRecognizer? recognizer;
      if (onOpenLink != null) {
        final urlText = m.group(12)!;
        final uri = Uri.tryParse(urlText);
        if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
          recognizer = TapGestureRecognizer()..onTap = () => onOpenLink(uri);
          onRecognizer?.call(recognizer);
        }
      }
      spans.add(
        TextSpan(text: m.group(11), style: linkStyle, recognizer: recognizer),
      );
    } else if (m.group(13) != null) {
      spans.add(
        TextSpan(
          text: m.group(14),
          style: base.copyWith(decoration: TextDecoration.lineThrough),
        ),
      );
    } else if (m.group(15) != null) {
      spans.add(TextSpan(text: m.group(16), style: codeStyle));
    }
    last = m.end;
  }
  if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
  return TextSpan(style: base, children: spans);
}

/// Tandai kemunculan [query] (case-insensitive) di dalam pohon [span]
/// dengan [highlightStyle] — murni, tanpa state. Span teks yang memuat
/// query dipecah menjadi beberapa span; span tanpa teks (mis. WidgetSpan
/// gambar) dan kontainer tanpa cocok diteruskan apa adanya. Query kosong
/// → pohon dikembalikan tanpa perubahan.
TextSpan applyQueryHighlight(
  TextSpan span,
  String query,
  TextStyle highlightStyle,
) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return span;

  TextSpan recurse(TextSpan s) {
    final children = s.children;
    if (s.text == null) {
      if (children == null) return s;
      return TextSpan(
        style: s.style,
        recognizer: s.recognizer,
        children: [for (final c in children) c is TextSpan ? recurse(c) : c],
      );
    }
    final text = s.text!;
    final lower = text.toLowerCase();
    if (!lower.contains(q)) return s;
    final pieces = <InlineSpan>[];
    var start = 0;
    while (true) {
      final idx = lower.indexOf(q, start);
      if (idx < 0) {
        if (start < text.length) {
          pieces.add(
            TextSpan(
              text: text.substring(start),
              style: s.style,
              recognizer: s.recognizer,
            ),
          );
        }
        break;
      }
      if (idx > start) {
        pieces.add(
          TextSpan(
            text: text.substring(start, idx),
            style: s.style,
            recognizer: s.recognizer,
          ),
        );
      }
      pieces.add(
        TextSpan(
          text: text.substring(idx, idx + q.length),
          style: (s.style ?? const TextStyle()).merge(highlightStyle),
          recognizer: s.recognizer,
        ),
      );
      start = idx + q.length;
    }
    return TextSpan(style: s.style, children: pieces);
  }

  return recurse(span);
}

/// Sumber aksi buka-link untuk semua [TikoMarkdownView] di bawahnya
/// (pola sama dengan [StatusLabelsScope]): host meng-inject cara membuka URL
/// (web: window.open, desktop: launcher platform) tanpa menambah dependency
/// pada tiko_widgets. Tanpa scope, link hanya diberi gaya — tidak tappable.
class MarkdownLinkScope extends InheritedWidget {
  const MarkdownLinkScope({
    super.key,
    required this.onOpenLink,
    required super.child,
  });

  final void Function(Uri url) onOpenLink;

  static void Function(Uri url)? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<MarkdownLinkScope>()
      ?.onOpenLink;

  @override
  bool updateShouldNotify(MarkdownLinkScope oldWidget) =>
      onOpenLink != oldWidget.onOpenLink;
}

class TikoMarkdownView extends StatefulWidget {
  const TikoMarkdownView({super.key, required this.text, this.highlightQuery});

  final String text;

  /// Bila tidak null dan tidak kosong, kemunculan query ini (case-
  /// insensitive) di heading, paragraf, quote, dan item list diberi
  /// warna highlight dari tema. Code fence dan gambar tidak diubah.
  final String? highlightQuery;

  @override
  State<TikoMarkdownView> createState() => _TikoMarkdownViewState();
}

/// UI-UX (docs/108): memo parse per-state. Saat streaming, setiap delta
/// memicu rebuild semua pesan terlihat di list — tanpa memo, teks pesan
/// yang sudah stabil di-parse ulang tiap delta. Cache `text+query →
/// blocks` membuat pesan stabil tidak di-parse ulang; pesan yang sedang
/// mengalir tetap di-parse (teks berubah). API publik tidak berubah.
class _TikoMarkdownViewState extends State<TikoMarkdownView> {
  String? _cachedText;
  String? _cachedQuery;
  List<MarkdownBlock>? _cachedBlocks;

  List<MarkdownBlock> _parseBlocks() {
    final query = widget.highlightQuery?.trim() ?? '';
    if (widget.text == _cachedText && query == _cachedQuery) {
      return _cachedBlocks!;
    }
    final blocks = parseMarkdownBlocks(widget.text);
    _cachedText = widget.text;
    _cachedQuery = query;
    _cachedBlocks = blocks;
    return blocks;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = theme.textTheme.bodyMedium ?? const TextStyle(fontSize: 14);
    final blocks = _parseBlocks();
    final query = widget.highlightQuery?.trim() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < blocks.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          _block(context, blocks[i], base, query),
        ],
      ],
    );
  }

  Widget _block(
    BuildContext context,
    MarkdownBlock block,
    TextStyle base,
    String query,
  ) {
    final theme = Theme.of(context);
    final codeStyle = base.copyWith(
      fontFamily: 'monospace',
      fontSize: base.fontSize != null ? base.fontSize! - 1 : 13,
      color: theme.colorScheme.primary,
      backgroundColor: theme.colorScheme.surfaceContainerHighest,
    );
    final linkStyle = base.copyWith(color: theme.colorScheme.primary);
    final highlightStyle = base.copyWith(
      backgroundColor: theme.colorScheme.primaryContainer,
      color: theme.colorScheme.onPrimaryContainer,
      fontWeight: FontWeight.w600,
    );
    switch (block) {
      case MdHeading(:final level, :final text):
        final size = switch (level) {
          1 => 22.0,
          2 => 19.0,
          3 => 17.0,
          _ => 16.0,
        };
        final style = base.copyWith(
          fontSize: size,
          fontWeight: FontWeight.w700,
          height: 1.25,
        );
        if (query.isEmpty) return SelectableText(text, style: style);
        return SelectableText.rich(
          applyQueryHighlight(
            TextSpan(text: text, style: style),
            query,
            highlightStyle,
          ),
        );
      case MdParagraph(:final text):
        return _LinkAwareText(
          text: text,
          base: base,
          codeStyle: codeStyle,
          linkStyle: linkStyle,
          highlightQuery: query,
          highlightStyle: highlightStyle,
        );
      case MdQuote(:final text):
        return Container(
          padding: const EdgeInsets.only(left: 10),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: theme.colorScheme.outline, width: 3),
            ),
          ),
          child: Builder(
            builder: (context) {
              final style = base.copyWith(
                fontStyle: FontStyle.italic,
                color: theme.colorScheme.onSurfaceVariant,
              );
              if (query.isEmpty) return SelectableText(text, style: style);
              return SelectableText.rich(
                applyQueryHighlight(
                  TextSpan(text: text, style: style),
                  query,
                  highlightStyle,
                ),
              );
            },
          ),
        );
      case MdList(:final ordered, :final items, :final checked):
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < items.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 22,
                      child: i < checked.length && checked[i] != null
                          ? Icon(
                              checked[i] == true
                                  ? Icons.check_box_outlined
                                  : Icons.check_box_outline_blank_outlined,
                              size: 16,
                              color: theme.colorScheme.onSurfaceVariant,
                            )
                          : Text(
                              ordered ? '${i + 1}.' : '\u2022',
                              style: base.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                    ),
                    Expanded(
                      child: _LinkAwareText(
                        text: items[i],
                        base: base,
                        codeStyle: codeStyle,
                        linkStyle: linkStyle,
                        highlightQuery: query,
                        highlightStyle: highlightStyle,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      case MdImage(:final url, :final alt):
        return ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320, maxWidth: 560),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.network(
              url,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => Text(
                alt.isEmpty ? '[gambar gagal dimuat]' : '[gambar: $alt]',
                style: base.copyWith(fontStyle: FontStyle.italic),
              ),
            ),
          ),
        );
      case MdTable(:final header, :final rows):
        final codeStyle = base.copyWith(
          fontFamily: 'monospace',
          fontSize: base.fontSize != null ? base.fontSize! - 1 : 13,
          color: theme.colorScheme.primary,
          backgroundColor: theme.colorScheme.surfaceContainerHighest,
        );
        final linkStyle = base.copyWith(color: theme.colorScheme.primary);
        final headerStyle = base.copyWith(fontWeight: FontWeight.w700);
        return Container(
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(8),
          ),
          clipBehavior: Clip.hardEdge,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final columnCount = header.isEmpty ? 1 : header.length;
              final columnWidth = math.max(
                150.0,
                constraints.maxWidth / columnCount,
              );
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: constraints.maxWidth),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _tableRow(
                        context,
                        header,
                        headerStyle,
                        codeStyle,
                        linkStyle,
                        columnWidth,
                      ),
                      for (final row in rows)
                        _tableRow(
                          context,
                          row,
                          base,
                          codeStyle,
                          linkStyle,
                          columnWidth,
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      case MdCode(:final lang, :final code):
        return _MdCodeBlock(lang: lang, code: code, codeStyle: codeStyle);
      case MdMath(:final expr):
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.5,
            ),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SelectableText(
              expr,
              style: base.copyWith(
                fontFamily: 'monospace',
                fontSize: base.fontSize != null ? base.fontSize! + 1 : 15,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        );
    }
  }

  /// Sel tabel dirender penuh (tidak ada kolom yang dibuang) dengan lebar
  /// kolom minimum 150px + scroll horizontal; markdown inline tetap dirender
  /// di dalam sel.
  Widget _tableRow(
    BuildContext context,
    List<String> cells,
    TextStyle style,
    TextStyle codeStyle,
    TextStyle linkStyle,
    double columnWidth,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final cell in cells)
            SizedBox(
              width: columnWidth - 20,
              child: _LinkAwareText(
                text: cell,
                base: style,
                codeStyle: codeStyle,
                linkStyle: linkStyle,
              ),
            ),
        ],
      ),
    );
  }
}

class _MdCodeBlock extends StatelessWidget {
  const _MdCodeBlock({
    required this.lang,
    required this.code,
    required this.codeStyle,
  });

  final String? lang;
  final String code;
  final TextStyle codeStyle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surface = theme.brightness == Brightness.dark
        ? theme.colorScheme.surfaceContainerHighest
        : const Color(0xFF1E1E2E);
    final onSurface = theme.brightness == Brightness.dark
        ? theme.colorScheme.onSurface
        : const Color(0xFFEAEAF0);
    return Container(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 6, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    lang ?? 'kode',
                    style: TextStyle(
                      fontSize: 11,
                      color: onSurface.withValues(alpha: 0.6),
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('md-code-copy'),
                  tooltip: TikoWidgetLabels.of(context).codeCopyTooltip,
                  icon: Icon(
                    Icons.copy_rounded,
                    size: 14,
                    color: onSurface.withValues(alpha: 0.7),
                  ),
                  onPressed: () => _copy(context),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SelectableText.rich(
                TextSpan(
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    height: 1.5,
                    color: onSurface,
                  ),
                  children: MdSyntax.highlight(
                    code,
                    lang,
                    base: TextStyle(color: onSurface),
                    commentColor: theme.brightness == Brightness.dark
                        ? const Color(0xFF7F848E)
                        : const Color(0xFF6A737D),
                    stringColor: theme.brightness == Brightness.dark
                        ? const Color(0xFF98C379)
                        : const Color(0xFF22863A),
                    keywordColor: theme.brightness == Brightness.dark
                        ? const Color(0xFF61AFEF)
                        : const Color(0xFF0033B3),
                    numberColor: theme.brightness == Brightness.dark
                        ? const Color(0xFFD19A66)
                        : const Color(0xFFB35000),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _copy(BuildContext context) {
    unawaited(Clipboard.setData(ClipboardData(text: code)));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(TikoWidgetLabels.of(context).codeCopied),
        duration: const Duration(seconds: 1),
      ),
    );
  }
}

/// SelectableText.rich dengan link tappable: recognizer dilacak di State dan
/// di-dispose bersama widget (syarat lifecycle TapGestureRecognizer). Aksi
/// buka berasal dari [MarkdownLinkScope]; tanpa scope, teks tetap selectable
/// dengan link bergaya (perilaku lama).
class _LinkAwareText extends StatefulWidget {
  const _LinkAwareText({
    required this.text,
    required this.base,
    required this.codeStyle,
    required this.linkStyle,
    this.highlightQuery = '',
    this.highlightStyle,
  });

  final String text;
  final TextStyle base;
  final TextStyle codeStyle;
  final TextStyle linkStyle;
  final String highlightQuery;
  final TextStyle? highlightStyle;

  @override
  State<_LinkAwareText> createState() => _LinkAwareTextState();
}

class _LinkAwareTextState extends State<_LinkAwareText> {
  final _recognizers = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onOpenLink = MarkdownLinkScope.of(context);
    var span = buildInlineSpans(
      widget.text,
      base: widget.base,
      codeStyle: widget.codeStyle,
      linkStyle: widget.linkStyle,
      onOpenLink: onOpenLink,
      onRecognizer: _recognizers.add,
    );
    if (widget.highlightQuery.isNotEmpty && widget.highlightStyle != null) {
      span = applyQueryHighlight(
        span,
        widget.highlightQuery,
        widget.highlightStyle!,
      );
    }
    return SelectableText.rich(span);
  }
}
