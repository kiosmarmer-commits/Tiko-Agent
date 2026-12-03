// Desain vector (roadmap mandiri 2026-12) — svg_design: generator SVG
// pure-Dart (logo, poster, chart bar/garis, diagram alur) dari spec
// terstruktur. Tanpa dependensi; output file .svg di workspace. Semua teks
// di-escape XML; warna divalidasi hex; deterministik (tanpa LLM untuk
// geometri — LLM menyusun spec, tool merender).

import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;

class SvgDesignTool implements Tool {
  const SvgDesignTool();

  static const _palettes = <String, List<String>>{
    'ocean': ['#0B3954', '#087E8B', '#BFD7EA', '#FF5A5F', '#C81D25'],
    'forest': ['#1B4332', '#2D6A4F', '#74C69D', '#B7E4C7', '#D8F3DC'],
    'sunset': ['#3D0944', '#7B2CBF', '#C04FDF', '#FF6B6B', '#FFD93D'],
    'mono': ['#111111', '#444444', '#777777', '#AAAAAA', '#DDDDDD'],
    'corporate': ['#0A2540', '#1E5F8C', '#3E92CC', '#D9EAF7', '#F5F9FC'],
  };

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'svg_design',
        description:
            'Buat file SVG vektor dari spec terstruktur: logo (inisital + '
            'lingkaran), poster (judul/subjudul/footer), chart (bar/garis '
            'dari data), diagram alur (kotak berurutan). Palet: ocean, '
            'forest, sunset, mono, corporate. File ditulis ke workspace '
            '(path relatif). Deterministik — tanpa LLM untuk geometri.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'kind': {
              'type': 'string',
              'enum': ['logo', 'poster', 'chart', 'diagram'],
            },
            'output': {
              'type': 'string',
              'description':
                  'Path file .svg tujuan (relatif workspace, ekstensi svg).',
            },
            'title': {'type': 'string'},
            'subtitle': {'type': 'string'},
            'footer': {'type': 'string'},
            'initials': {
              'type': 'string',
              'description': 'Inisial logo (1-3 karakter) — untuk kind=logo.',
            },
            'palette': {'type': 'string'},
            'width': {'type': 'integer'},
            'height': {'type': 'integer'},
            'chart_type': {
              'type': 'string',
              'enum': ['bar', 'line'],
            },
            'data': {
              'type': 'array',
              'items': {'type': 'number'},
              'description': 'Nilai seri untuk chart (maks 24 titik).',
            },
            'labels': {
              'type': 'array',
              'items': {'type': 'string'},
              'description': 'Label per titik (opsional).',
            },
            'steps': {
              'type': 'array',
              'items': {'type': 'string'},
              'description': 'Langkah diagram alur berurutan (maks 8).',
            },
          },
          'required': ['kind', 'output'],
        },
        risk: 'low',
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final kind = (args['kind'] as String?)?.trim() ?? '';
    if (!const {'logo', 'poster', 'chart', 'diagram'}.contains(kind)) {
      return const ToolResult(
        callId: '',
        content: 'kind wajib salah dari: logo | poster | chart | diagram',
        isError: true,
      );
    }
    final outputRaw = (args['output'] as String?)?.trim() ?? '';
    if (outputRaw.isEmpty) {
      return const ToolResult(
          callId: '', content: 'output wajib diisi', isError: true);
    }
    if (!outputRaw.toLowerCase().endsWith('.svg')) {
      return const ToolResult(
          callId: '', content: 'output wajib berakhiran .svg', isError: true);
    }
    final outPath = p.normalize(p.absolute(
      p.isAbsolute(outputRaw) ? outputRaw : p.join(ctx.workspacePath, outputRaw),
    ));
    final workspaceAbs = p.normalize(p.absolute(ctx.workspacePath));
    if (!outPath.startsWith('$workspaceAbs${p.separator}') && outPath != workspaceAbs) {
      return ToolResult(
        callId: '',
        content: 'output harus di dalam workspace (ditolak: $outPath)',
        isError: true,
      );
    }

    final paletteName = (args['palette'] as String?)?.trim() ?? 'ocean';
    final palette = _palettes[paletteName] ?? _palettes['ocean']!;
    final width = _clampInt(args['width'], 64, 4096, 800);
    final height = _clampInt(args['height'], 64, 4096, 600);
    final title = _clean((args['title'] as String?) ?? '', 120);
    final subtitle = _clean((args['subtitle'] as String?) ?? '', 240);
    final footer = _clean((args['footer'] as String?) ?? '', 160);

    String svg;
    switch (kind) {
      case 'logo':
        final initials = _clean((args['initials'] as String?) ?? '', 3)
            .toUpperCase();
        if (initials.isEmpty) {
          return const ToolResult(
              callId: '', content: 'kind=logo wajib mengisi initials', isError: true);
        }
        final size = width < height ? width : height;
        svg = _logo(initials, palette, size);
        break;
      case 'poster':
        if (title.isEmpty) {
          return const ToolResult(
              callId: '', content: 'kind=poster wajib mengisi title', isError: true);
        }
        svg = _poster(title, subtitle, footer, palette, width, height);
        break;
      case 'chart':
        final chartType = (args['chart_type'] as String?)?.trim() ?? 'bar';
        if (chartType != 'bar' && chartType != 'line') {
          return const ToolResult(
              callId: '',
              content: 'chart_type wajib bar | line',
              isError: true);
        }
        final rawData = args['data'];
        if (rawData is! List || rawData.isEmpty || rawData.length > 24) {
          return const ToolResult(
              callId: '',
              content: 'data wajib array angka 1..24 titik',
              isError: true);
        }
        final values = <double>[];
        for (final v in rawData) {
          final d = (v as num).toDouble();
          if (d.isNaN || d.isInfinite) {
            return const ToolResult(
                callId: '', content: 'data wajib angka berhingga', isError: true);
          }
          values.add(d);
        }
        final rawLabels = args['labels'];
        final labels = <String>[];
        if (rawLabels is List) {
          for (final l in rawLabels) {
            labels.add(_clean(l.toString(), 12));
            if (labels.length == values.length) break;
          }
        }
        svg = _chart(chartType, values, labels, title, palette, width, height);
        break;
      case 'diagram':
        final rawSteps = args['steps'];
        if (rawSteps is! List || rawSteps.isEmpty || rawSteps.length > 8) {
          return const ToolResult(
              callId: '',
              content: 'steps wajib array string 1..8 langkah',
              isError: true);
        }
        final steps = <String>[];
        for (final s in rawSteps) {
          final cleaned = _clean(s.toString(), 60);
          if (cleaned.isEmpty) {
            return const ToolResult(
                callId: '', content: 'steps tidak boleh kosong', isError: true);
          }
          steps.add(cleaned);
        }
        svg = _diagram(steps, palette, width);
        break;
      default:
        return const ToolResult(
            callId: '', content: 'kind tidak dikenal', isError: true);
    }

    try {
      File(outPath).parent.createSync(recursive: true);
      File(outPath).writeAsStringSync(svg, flush: true);
    } catch (e) {
      return ToolResult(
        callId: '',
        content: jsonEncode({'error': 'gagal menulis file: $e'}),
        isError: true,
      );
    }
    return ToolResult(
      callId: '',
      content: jsonEncode({
        'ok': true,
        'path': outPath,
        'bytes': svg.length,
        'kind': kind,
        'palette': paletteName,
      }),
    );
  }

  String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');

  String _clean(String s, int max) {
    var out = s.replaceAll(RegExp(r'[\x00-\x1f]'), ' ').trim();
    if (out.length > max) out = out.substring(0, max);
    return out;
  }

  int _clampInt(dynamic v, int min, int max, int fallback) {
    final n = v is num ? v.toInt() : fallback;
    return n < min ? min : (n > max ? max : n);
  }

  String _logo(String initials, List<String> c, int size) => '''
<svg xmlns="http://www.w3.org/2000/svg" width="$size" height="$size" viewBox="0 0 $size $size">
  <circle cx="${size / 2}" cy="${size / 2}" r="${size / 2 - 4}" fill="${c[0]}"/>
  <circle cx="${size / 2}" cy="${size / 2}" r="${size / 2 - 10}" fill="${c[1]}"/>
  <text x="${size / 2}" y="${size / 2}" text-anchor="middle" dominant-baseline="central" font-family="Helvetica, Arial, sans-serif" font-size="${size / 3}" font-weight="bold" fill="#FFFFFF">${_esc(initials)}</text>
</svg>
''';

  String _poster(
    String title,
    String subtitle,
    String footer,
    List<String> c,
    int w,
    int h,
  ) =>
      '''
<svg xmlns="http://www.w3.org/2000/svg" width="$w" height="$h" viewBox="0 0 $w $h">
  <rect width="$w" height="$h" fill="${c[4]}"/>
  <rect x="0" y="0" width="$w" height="${h / 6}" fill="${c[0]}"/>
  <rect x="${w * 0.06}" y="${h * 0.30}" width="${w * 0.12}" height="6" fill="${c[3]}"/>
  <text x="${w * 0.06}" y="${h * 0.22}" font-family="Helvetica, Arial, sans-serif" font-size="${(h / 10).clamp(18, 64)}" font-weight="bold" fill="#FFFFFF">${_esc(title)}</text>
  ${subtitle.isEmpty ? '' : '<text x="${w * 0.06}" y="${h * 0.44}" font-family="Helvetica, Arial, sans-serif" font-size="${(h / 24).clamp(12, 28)}" fill="${c[1]}">${_esc(subtitle)}</text>'}
  ${footer.isEmpty ? '' : '<text x="${w * 0.06}" y="$h - ${(h / 14)}" font-family="Helvetica, Arial, sans-serif" font-size="${(h / 30).clamp(10, 18)}" fill="${c[2]}">${_esc(footer)}</text>'}
</svg>
''';

  String _chart(
    String type,
    List<double> values,
    List<String> labels,
    String title,
    List<String> c,
    int w,
    int h,
  ) {
    final pad = 60.0;
    final plotW = w - pad * 2;
    final plotH = h - pad * 2 - 30;
    final maxV = values.reduce((a, b) => a > b ? a : b);
    final scale = maxV <= 0 ? 1.0 : maxV;
    final n = values.length;
    final step = plotW / n;
    final buffer = StringBuffer()
      ..writeln(
          '<svg xmlns="http://www.w3.org/2000/svg" width="$w" height="$h" viewBox="0 0 $w $h">')
      ..writeln('  <rect width="$w" height="$h" fill="#FFFFFF"/>')
      ..writeln(
          '  <rect x="0" y="0" width="$w" height="50" fill="${c[0]}"/>')
      ..writeln(
          '  <text x="$pad" y="32" font-family="Helvetica, Arial, sans-serif" font-size="20" font-weight="bold" fill="#FFFFFF">${_esc(title.isEmpty ? 'Chart' : title)}</text>')
      ..writeln(
          '  <line x1="$pad" y1="${pad + plotH}" x2="${w - pad}" y2="${pad + plotH}" stroke="${c[1]}" stroke-width="2"/>');
    if (type == 'bar') {
      for (var i = 0; i < n; i++) {
        final barH = plotH * (values[i] / scale);
        final x = pad + i * step + step * 0.15;
        final y = pad + plotH - barH;
        buffer.writeln(
            '  <rect x="${x.toStringAsFixed(1)}" y="${y.toStringAsFixed(1)}" width="${(step * 0.7).toStringAsFixed(1)}" height="${barH.toStringAsFixed(1)}" fill="${c[2]}"/>');
        if (i < labels.length && labels[i].isNotEmpty) {
          buffer.writeln(
              '  <text x="${(x + step * 0.35).toStringAsFixed(1)}" y="${pad + plotH + 18}" text-anchor="middle" font-family="Helvetica, Arial, sans-serif" font-size="11" fill="${c[0]}">${_esc(labels[i])}</text>');
        }
      }
    } else {
      final points = <String>[];
      for (var i = 0; i < n; i++) {
        final x = pad + i * step + step / 2;
        final y = pad + plotH - plotH * (values[i] / scale);
        points.add('${x.toStringAsFixed(1)},${y.toStringAsFixed(1)}');
        if (i < labels.length && labels[i].isNotEmpty) {
          buffer.writeln(
              '  <text x="${x.toStringAsFixed(1)}" y="${pad + plotH + 18}" text-anchor="middle" font-family="Helvetica, Arial, sans-serif" font-size="11" fill="${c[0]}">${_esc(labels[i])}</text>');
        }
      }
      buffer.writeln(
          '  <polyline points="${points.join(' ')}" fill="none" stroke="${c[3]}" stroke-width="3"/>');
    }
    buffer.writeln('</svg>');
    return buffer.toString();
  }

  String _diagram(List<String> steps, List<String> c, int w) {
    final n = steps.length;
    final boxH = 64;
    final gap = 36;
    final h = n * (boxH + gap) + gap;
    final boxW = (w * 0.6).clamp(200.0, 600.0);
    final x = (w - boxW) / 2;
    final buffer = StringBuffer()
      ..writeln(
          '<svg xmlns="http://www.w3.org/2000/svg" width="$w" height="$h" viewBox="0 0 $w $h">')
      ..writeln('  <rect width="$w" height="$h" fill="${c[4]}"/>');
    for (var i = 0; i < n; i++) {
      final y = gap + i * (boxH + gap);
      final color = c[i % 3];
      buffer
        ..writeln(
            '  <rect x="${x.toStringAsFixed(0)}" y="$y" width="${boxW.toStringAsFixed(0)}" height="$boxH" rx="10" fill="$color"/>')
        ..writeln(
            '  <text x="${(x + boxW / 2).toStringAsFixed(0)}" y="${y + boxH / 2}" text-anchor="middle" dominant-baseline="central" font-family="Helvetica, Arial, sans-serif" font-size="16" fill="#FFFFFF">${i + 1}. ${_esc(steps[i])}</text>');
      if (i < n - 1) {
        final y1 = y + boxH;
        final y2 = y1 + gap;
        final cx = w / 2;
        buffer
          ..writeln(
              '  <line x1="$cx" y1="$y1" x2="$cx" y2="${y2 - 8}" stroke="${c[0]}" stroke-width="2"/>')
          ..writeln(
              '  <polygon points="$cx,$y2 ${cx - 6},${y2 - 8} ${cx + 6},${y2 - 8}" fill="${c[0]}"/>');
      }
    }
    buffer.writeln('</svg>');
    return buffer.toString();
  }
}
