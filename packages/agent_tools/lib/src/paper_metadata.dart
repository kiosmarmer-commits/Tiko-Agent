import 'dart:convert';

import 'package:agent_core/agent_core.dart';

/// `paper_metadata` — ekstraksi metadata paper (audit gap R10b, docs/23 §5):
/// DOI, arXiv ID, tahun, indikasi venue, dan blok BibTeX dari teks paper
/// (abstrak, header PDF hasil OCR, atau catatan riset). Deterministik
/// (regex), tanpa jaringan, tanpa dependensi baru.
///
/// Batasan jujur: ekstraksi heuristik — nama venue dikandidatkan dari daftar
/// umum, judul hanya dicantumkan bila ditemukan pola eksplisit
/// (`Title:`/baris pertama tanpa tanda baca ekstrem), bukan NLP penuh.
class PaperMetadataTool implements Tool {
  const PaperMetadataTool();

  static final RegExp _doi = RegExp(
    r'10\.\d{4,9}/[^\s"''<>]+',
    caseSensitive: false,
  );
  static final RegExp _arxiv = RegExp(
    r'arxiv[:\s]*([0-9]{4}\.[0-9]{4,5})(v[0-9]+)?',
    caseSensitive: false,
  );
  static final RegExp _year = RegExp(r'\b(19|20)\d{2}\b');

  /// Venue umum — dicari sebagai substring kata-kata pada teks.
  static const List<String> _venueHints = [
    'NeurIPS', 'ICML', 'ICLR', 'ACL', 'EMNLP', 'NAACL', 'CVPR', 'ICCV',
    'ECCV', 'KDD', 'SIGIR', 'WWW', 'AAAI', 'IJCAI', 'Nature', 'Science',
    'arXiv', 'USENIX', 'IEEE', 'ACM',
  ];

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'paper_metadata',
    description: 'Ekstrak metadata paper dari teks: DOI, arXiv ID, tahun, '
        'kandidat venue, dan blok BibTeX bila ada. Deterministik (regex), '
        'read-only. Batasan: heuristik, bukan parser akademik penuh.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'text': {
          'type': 'string',
          'description': 'Teks paper (header, abstrak, atau catatan).',
        },
      },
      'required': ['text'],
    },
    risk: 'low',
  );

  /// API murni untuk dipakai library/test lain.
  static Map<String, dynamic> extract(String text) {
    final result = <String, dynamic>{};
    final doiMatch = _doi.firstMatch(text);
    if (doiMatch != null) {
      final doi = doiMatch.group(0)!.replaceAll(RegExp(r'[.,;]+$'), '');
      result['doi'] = doi;
      result['doi_url'] = 'https://doi.org/$doi';
    }
    final arxivMatch = _arxiv.firstMatch(text);
    if (arxivMatch != null) {
      result['arxiv_id'] = arxivMatch.group(1)!;
      result['arxiv_url'] = 'https://arxiv.org/abs/${arxivMatch.group(1)!}';
    }
    final years = _year
        .allMatches(text)
        .map((m) => int.parse(m.group(0)!))
        .where((y) => y >= 1990 && y <= 2100)
        .toList();
    if (years.isNotEmpty) {
      result['year'] = years.reduce((a, b) => a > b ? a : b);
    }
    final foundVenues = _venueHints
        .where((venue) => text.toLowerCase().contains(venue.toLowerCase()))
        .toList();
    if (foundVenues.isNotEmpty) {
      result['venue_candidates'] = foundVenues;
    }
    final bibtex = _extractBibtex(text);
    if (bibtex != null) {
      result['bibtex'] = bibtex;
    }
    final title = _extractTitle(text);
    if (title != null) {
      result['title_candidate'] = title;
    }
    return result;
  }

  static String? _extractBibtex(String text) {
    final start = text.indexOf('@');
    if (start < 0) return null;
    final open = text.indexOf('{', start);
    if (open < 0) return null;
    var depth = 0;
    for (var i = open; i < text.length; i++) {
      if (text[i] == '{') depth++;
      if (text[i] == '}') {
        depth--;
        if (depth == 0) return text.substring(start, i + 1);
      }
    }
    return null;
  }

  static String? _extractTitle(String text) {
    for (final line in text.split('\n').take(20)) {
      final trimmed = line.trim();
      final match = RegExp(
        r'^(?:title|judul)\s*[:\-]\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(trimmed);
      if (match != null && match.group(1)!.trim().isNotEmpty) {
        return match.group(1)!.trim();
      }
    }
    return null;
  }

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final text = (args['text'] as String?) ?? '';
    if (text.trim().isEmpty) {
      return const ToolResult(callId: '', content: 'text wajib diisi', isError: true);
    }
    if (text.length > 200000) {
      return const ToolResult(
        callId: '',
        content: 'text terlalu panjang (maks 200000 karakter)',
        isError: true,
      );
    }
    final metadata = extract(text);
    if (metadata.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'Tidak ada metadata paper yang terdeteksi (DOI/arXiv/tahun/venue/BibTeX).',
      );
    }
    return ToolResult(
      callId: '',
      content: const JsonEncoder.withIndent('  ').convert(metadata),
    );
  }
}
