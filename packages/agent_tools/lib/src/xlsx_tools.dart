import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:archive/archive.dart';

import 'path_safety.dart';

/// XML util minimal untuk OOXML — escape saat menulis, unescape saat baca.
String _xmlEscape(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll('\'', '&apos;');

String _xmlUnescape(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', '\'')
    .replaceAll('&amp;', '&');

/// Konversi indeks kolom 0-based ke huruf kolom A1 (0 -> A, 26 -> AA).
String _colLetter(int index) {
  var n = index;
  final buf = StringBuffer();
  while (n >= 0) {
    buf.write(String.fromCharCode(65 + (n % 26)));
    n = (n ~/ 26) - 1;
  }
  return buf.toString().split('').reversed.join();
}

/// Parse referensi sel `B7` menjadi (row 6, col 1); null bila format salah.
(int, int)? _parseCellRef(String ref) {
  final m = RegExp(r'^([A-Z]+)(\d+)$').firstMatch(ref.toUpperCase());
  if (m == null) return null;
  var col = 0;
  for (final ch in m.group(1)!.split('')) {
    col = col * 26 + (ch.codeUnitAt(0) - 64);
  }
  return (int.parse(m.group(2)!) - 1, col - 1);
}

/// xlsx_read (R4a, docs/31): baca file .xlsx (ZIP+XML, OOXML) dari workspace
/// menjadi baris data. Mendukung shared strings, inline string, angka,
/// boolean, dan formula-string. Deterministik, tanpa jaringan, tanpa
/// dependensi baru (paket `archive` sudah ada di deps agent_tools).
class XlsxReadTool implements Tool {
  const XlsxReadTool();

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'xlsx_read',
        description:
            'Baca file .xlsx dari workspace: daftar sheet atau isi sheet '
            'sebagai baris (header opsional). Tanpa jaringan.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'path': {
              'type': 'string',
              'description': 'Path file .xlsx relatif workspace.',
            },
            'sheet': {
              'type': 'string',
              'description':
                  'Nama sheet (default: sheet pertama). Kosongkan dan set '
                  '`list_sheets` untuk melihat daftar sheet.',
            },
            'list_sheets': {
              'type': 'boolean',
              'description': 'True: hanya kembalikan nama sheet.',
            },
            'header': {
              'type': 'boolean',
              'description':
                  'True (default): baris pertama dipakai sebagai kunci map.',
            },
            'limit': {
              'type': 'integer',
              'description': 'Maks baris data (default 200, maks 5000).',
            },
          },
          'required': ['path'],
        },
        risk: 'low',
        timeoutSec: 30,
        maxOutputChars: 50000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final rel = ((args['path'] as String?) ?? '').trim();
    if (rel.isEmpty) {
      return _err('path wajib');
    }
    final resolved = PathSafety.resolveInRoot(ctx.workspacePath, rel);
    if (resolved == null) {
      return _err('path di luar workspace (fail-closed)');
    }
    final f = File(resolved);
    if (!f.existsSync()) return _err('file tidak ada: $rel');
    if (f.lengthSync() > 50 << 20) {
      return _err('file terlalu besar (maks 50 MiB)');
    }

    final List<int> bytes;
    try {
      bytes = f.readAsBytesSync();
      final archive = ZipDecoder().decodeBytes(bytes);
      final shared = _readSharedStrings(archive);
      final sheets = _readSheetNames(archive);

      final listSheets = args['list_sheets'] == true;
      if (listSheets) {
        return ToolResult(
          callId: '',
          content: jsonEncode({
            'sheets': [for (final s in sheets) s.$1],
          }),
        );
      }

      final sheetArg = ((args['sheet'] as String?) ?? '').trim();
      String sheetTarget;
      if (sheetArg.isEmpty) {
        if (sheets.isEmpty) return _err('tidak ada sheet di file');
        sheetTarget = sheets.first.$2;
      } else {
        final match = sheets.where((s) => s.$1 == sheetArg).toList();
        if (match.isEmpty) {
          return _err('sheet tidak dikenal: $sheetArg '
              '(tersedia: ${sheets.map((s) => s.$1).join(', ')})');
        }
        sheetTarget = match.first.$2;
      }
      final sheetXml = _readEntry(archive, sheetTarget);
      if (sheetXml == null) return _err('sheet tidak ditemukan di arsip');

      final limitRaw = args['limit'];
      final limit = limitRaw is int && limitRaw > 0
          ? (limitRaw > 5000 ? 5000 : limitRaw)
          : 200;
      final rows = _parseSheetRows(sheetXml, shared);
      if (rows.isEmpty) {
        return const ToolResult(callId: '', content: '(sheet kosong)');
      }
      final useHeader = args['header'] != false;
      if (useHeader) {
        final header = rows.first
            .map((c) => c.isEmpty ? '' : c)
            .toList(growable: false);
        final dataRows = rows.skip(1).take(limit).toList();
        final buf = StringBuffer();
        buf.writeln(header.join(' | '));
        for (final row in dataRows) {
          buf.writeln(row.join(' | '));
        }
        return ToolResult(
          callId: '',
          content: 'kolom: ${header.join(', ')}\n'
              'baris data: ${dataRows.length}\n'
              '${buf.toString().trim()}',
        );
      }
      final shown = rows.take(limit + 1).toList();
      final buf = StringBuffer();
      for (final row in shown) {
        buf.writeln(row.join(' | '));
      }
      return ToolResult(
        callId: '',
        content: 'baris (maks $limit): ${shown.length}\n'
            '${buf.toString().trim()}',
      );
    } on ArchiveException {
      return _err('bukan arsip ZIP/xlsx yang valid');
    } catch (e) {
      return _err('xlsx_read error: $e');
    }
  }

  ToolResult _err(String message) => ToolResult(
        callId: '',
        content: 'error: $message',
        isError: true,
      );
}

/// xlsx_write (R4a, docs/31): tulis baris data ke file .xlsx baru di
/// workspace (menimpa bila ada). Nilai didukung: string (inline string),
/// num, dan bool. File dihasilkan deterministik tanpa jaringan.
class XlsxWriteTool implements Tool {
  const XlsxWriteTool();

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'xlsx_write',
        description:
            'Tulis file .xlsx ke workspace dari baris data '
            '(array of arrays: string/num/bool). Menimpa file bila ada.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'path': {
              'type': 'string',
              'description': 'Path tujuan .xlsx relatif workspace.',
            },
            'sheet': {
              'type': 'string',
              'description': 'Nama sheet (default Sheet1).',
            },
            'rows': {
              'type': 'array',
              'description':
                  'Baris data; tiap baris array nilai (string/num/bool).',
              'items': {'type': 'array'},
            },
          },
          'required': ['path', 'rows'],
        },
        risk: 'medium',
        timeoutSec: 30,
        maxOutputChars: 2000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final rel = ((args['path'] as String?) ?? '').trim();
    final rowsRaw = args['rows'];
    if (rel.isEmpty || rowsRaw is! List || rowsRaw.isEmpty) {
      return _err('path dan rows (array of arrays) wajib');
    }
    final resolved = PathSafety.resolveInRoot(ctx.workspacePath, rel);
    if (resolved == null) {
      return _err('path di luar workspace (fail-closed)');
    }
    final sheetName = ((args['sheet'] as String?) ?? 'Sheet1').trim();

    // Batasi ukuran agar output XML terkendali.
    if (rowsRaw.length > 10000) return _err('maks 10000 baris');
    for (final row in rowsRaw) {
      if (row is! List) return _err('tiap baris harus array');
      if (row.length > 256) return _err('maks 256 kolom per baris');
    }

    final cells = StringBuffer();
    for (var r = 0; r < rowsRaw.length; r++) {
      final row = rowsRaw[r] as List;
      cells.write('<row r="${r + 1}">');
      for (var c = 0; c < row.length; c++) {
        final ref = '${_colLetter(c)}${r + 1}';
        final value = row[c];
        if (value == null) continue;
        if (value is num) {
          cells.write('<c r="$ref"><v>${_numToString(value)}</v></c>');
        } else if (value is bool) {
          cells.write(
              '<c r="$ref" t="b"><v>${value ? 1 : 0}</v></c>');
        } else {
          cells.write('<c r="$ref" t="inlineStr"><is><t>'
              '${_xmlEscape(value.toString())}'
              '</t></is></c>');
        }
      }
      cells.write('</row>');
    }

    final archive = Archive()
      ..addFile(_file('[Content_Types].xml', _contentTypes))
      ..addFile(_file('_rels/.rels', _rootRels))
      ..addFile(_file('xl/workbook.xml', _workbook(sheetName)))
      ..addFile(_file('xl/_rels/workbook.xml.rels', _workbookRels))
      ..addFile(_file('xl/worksheets/sheet1.xml',
          '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/'
          '2006/main"><sheetData>$cells</sheetData></worksheet>'));

    final encoder = ZipEncoder();
    final bytes = encoder.encode(archive);
    if (bytes == null) return _err('gagal mengemas xlsx');
    try {
      File(resolved)
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes);
    } on FileSystemException catch (e) {
      return _err('gagal menulis file: ${e.message}');
    }
    return ToolResult(
      callId: '',
      content: 'ok: $rel (${rowsRaw.length} baris, sheet "$sheetName")',
    );
  }

  ToolResult _err(String message) => ToolResult(
        callId: '',
        content: 'error: $message',
        isError: true,
      );
}

ArchiveFile _file(String name, String content) {
  final bytes = utf8.encode(content);
  return ArchiveFile(name, bytes.length, bytes);
}

String _numToString(num v) {
  if (v is int) return v.toString();
  if (v.isFinite) return v.toString();
  return '0';
}

const _contentTypes = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/'
    'content-types">'
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-'
    'package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.'
    'openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
    '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/'
    'vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
    '</Types>';

const _rootRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/'
    'relationships">'
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/'
    'officeDocument/2006/relationships/officeDocument" '
    'Target="xl/workbook.xml"/>'
    '</Relationships>';

String _workbook(String sheetName) =>
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/'
    'main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/'
    'relationships"><sheets><sheet name="${_xmlEscape(sheetName)}" '
    'sheetId="1" r:id="rId1"/></sheets></workbook>';

const _workbookRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/'
    'relationships">'
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/'
    'officeDocument/2006/relationships/worksheet" '
    'Target="worksheets/sheet1.xml"/>'
    '</Relationships>';

String? _readEntry(Archive archive, String name) {
  for (final f in archive.files) {
    if (f.name == name && f.isFile) {
      return utf8.decode(f.content as List<int>, allowMalformed: true);
    }
  }
  return null;
}

/// Baca sharedStrings.xml menjadi daftar string (kosong bila tidak ada).
List<String> _readSharedStrings(Archive archive) {
  final xml = _readEntry(archive, 'xl/sharedStrings.xml');
  if (xml == null) return const [];
  final result = <String>[];
  for (final m in RegExp(r'<si>(.*?)</si>', dotAll: true)
      .allMatches(xml)) {
    final ts = RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true)
        .allMatches(m.group(1)!)
        .map((t) => _xmlUnescape(t.group(1) ?? ''))
        .join();
    result.add(ts);
  }
  return result;
}

/// Baca workbook.xml -> daftar (nama sheet, target path) via rels.
List<(String, String)> _readSheetNames(Archive archive) {
  final wb = _readEntry(archive, 'xl/workbook.xml');
  if (wb == null) return const [];
  final relsXml = _readEntry(archive, 'xl/_rels/workbook.xml.rels') ?? '';
  final rels = <String, String>{};
  for (final m in RegExp(r'<Relationship[^>]*Id="([^"]+)"[^>]*Target="([^"]+)"')
      .allMatches(relsXml)) {
    rels[m.group(1)!] = m.group(2)!;
  }
  // Urutan atribut bisa terbalik; coba pola Target-Id juga.
  for (final m in RegExp(
          r'<Relationship[^>]*Target="([^"]+)"[^>]*Id="([^"]+)"')
      .allMatches(relsXml)) {
    rels.putIfAbsent(m.group(2)!, () => m.group(1)!);
  }
  final result = <(String, String)>[];
  for (final m in RegExp(r'<sheet[^>]*name="([^"]+)"[^>]*r:id="([^"]+)"')
      .allMatches(wb)) {
    final rid = m.group(2)!;
    final target = rels[rid];
    if (target == null) continue;
    final normalized = target.startsWith('/xl/')
        ? target.substring(1)
        : (target.startsWith('xl/') ? target : 'xl/$target');
    result.add((_xmlUnescape(m.group(1)!), normalized));
  }
  return result;
}

/// Parse sheetData menjadi baris sel (semua dikonversi ke string tampilan).
List<List<String>> _parseSheetRows(
  String sheetXml,
  List<String> shared,
) {
  final rows = <List<String>>[];
  final maxCols = <int>[];
  final grid = <int, Map<int, String>>{};
  for (final rowM
      in RegExp(r'<row[^>]*r="(\d+)"[^>]*>(.*?)</row>', dotAll: true)
          .allMatches(sheetXml)) {
    final rowXml = rowM.group(2)!;
    for (final cellM
        in RegExp(r'<c([^>]*)>(.*?)</c>', dotAll: true).allMatches(rowXml)) {
      final attrs = cellM.group(1)!;
      final refM = RegExp(r'r="([A-Z]+\d+)"').firstMatch(attrs);
      if (refM == null) continue;
      final pos = _parseCellRef(refM.group(1)!);
      if (pos == null) continue;
      final (r, c) = pos;
      final typeM = RegExp(r't="(\w+)"').firstMatch(attrs);
      final type = typeM?.group(1) ?? 'n';
      final value = _cellValue(type, cellM.group(2)!, shared);
      grid.putIfAbsent(r, () => <int, String>{})[c] = value;
      if (c + 1 > (maxCols.isNotEmpty ? maxCols[0] : 0)) {
        maxCols
          ..clear()
          ..add(c + 1);
      }
    }
  }
  final sortedRows = grid.keys.toList()..sort();
  final width = maxCols.isEmpty ? 0 : maxCols[0];
  for (final r in sortedRows) {
    final row = List<String>.filled(width, '');
    for (final e in grid[r]!.entries) {
      if (e.key < width) row[e.key] = e.value;
    }
    rows.add(row);
  }
  return rows;
}

String _cellValue(String type, String inner, List<String> shared) {
  switch (type) {
    case 's':
      final v = RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(inner);
      if (v == null) return '';
      final idx = int.tryParse(v.group(1)!) ?? -1;
      if (idx < 0 || idx >= shared.length) return '';
      return shared[idx];
    case 'inlineStr':
      final ts = RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true)
          .allMatches(inner)
          .map((m) => _xmlUnescape(m.group(1) ?? ''))
          .join();
      return ts;
    case 'b':
      final v = RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(inner);
      return v?.group(1) == '1' ? 'TRUE' : 'FALSE';
    case 'str':
    case 'e':
    default:
      final v = RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(inner);
      return v == null ? '' : _xmlUnescape(v.group(1) ?? '');
  }
}
