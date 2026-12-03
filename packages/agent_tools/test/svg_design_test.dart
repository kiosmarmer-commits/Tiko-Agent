// Test svg_design: logo, poster, chart bar/garis, diagram, fail-closed,
// clamp dimensi. Deterministik — tanpa jaringan, file ke temp directory.

import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  final tmp = Directory.systemTemp.createTempSync('svg-design-test');
  final ctx = ToolContext(
    session: Session(id: 'test-session', channel: 'test', userKey: 'test'),
    workspacePath: tmp.path,
  );
  const tool = SvgDesignTool();

  Map<String, dynamic> asJson(ToolResult r) =>
      jsonDecode(r.content) as Map<String, dynamic>;

  String contentOf(String relPath) =>
      File('${tmp.path}/$relPath').readAsStringSync();

  tearDownAll(() {
    tmp.deleteSync(recursive: true);
  });

  test('logo — inisial + palet forest', () async {
    final r = await tool.run({
      'kind': 'logo',
      'output': 'out/logo.svg',
      'initials': 'tk',
      'palette': 'forest',
      'width': 256,
      'height': 256,
    }, ctx);
    expect(r.isError, isFalse);
    final j = asJson(r);
    expect(j['ok'], isTrue);
    expect(j['kind'], 'logo');
    expect(j['palette'], 'forest');
    expect(j['bytes'], greaterThan(0));
    final svg = contentOf('out/logo.svg');
    expect(svg, contains('>TK<'));
    expect(svg, contains('viewBox="0 0 256 256"'));
  });

  test('poster — judul/subjudul di-escape XML', () async {
    final r = await tool.run({
      'kind': 'poster',
      'output': 'out/poster.svg',
      'title': '<Bulanan> & Laporan "Uji"',
      'subtitle': 'Periode Desember',
      'footer': 'Tiko Agent',
    }, ctx);
    expect(r.isError, isFalse);
    final svg = contentOf('out/poster.svg');
    expect(svg, contains('&lt;Bulanan&gt;'));
    expect(svg, contains('&amp;'));
    expect(svg, contains('&quot;'));
    expect(svg.contains('<Bulanan>'), isFalse);
  });

  test('chart bar — 4 bar + label', () async {
    final r = await tool.run({
      'kind': 'chart',
      'output': 'out/chart-bar.svg',
      'chart_type': 'bar',
      'data': [10, 25, 15, 30],
      'labels': ['sen', 'sel', 'rab', 'kam'],
      'title': 'Penjualan',
    }, ctx);
    expect(r.isError, isFalse);
    final svg = contentOf('out/chart-bar.svg');
    expect('rect'.allMatches(svg).length, 6);
    expect(svg, contains('>sen</text>'));
    expect(svg, contains('>Penjualan</text>'));
  });

  test('chart garis — polyline', () async {
    final r = await tool.run({
      'kind': 'chart',
      'output': 'out/chart-line.svg',
      'chart_type': 'line',
      'data': [3, 8, 5, 12, 9],
    }, ctx);
    expect(r.isError, isFalse);
    final svg = contentOf('out/chart-line.svg');
    expect(svg, contains('<polyline'));
  });

  test('diagram — langkah bernomor + panah', () async {
    final r = await tool.run({
      'kind': 'diagram',
      'output': 'out/diagram.svg',
      'steps': ['Riset', 'Draft', 'Review', 'Publish'],
    }, ctx);
    expect(r.isError, isFalse);
    final svg = contentOf('out/diagram.svg');
    expect(svg, contains('1. Riset'));
    expect(svg, contains('4. Publish'));
    expect(svg, contains('<polygon'));
  });

  test('fail-closed — kind salah, output non-svg, path traversal', () async {
    final r1 = await tool.run({'kind': 'slide', 'output': 'a.svg'}, ctx);
    expect(r1.isError, isTrue);

    final r2 = await tool.run({
      'kind': 'logo',
      'output': 'out/logo.png',
      'initials': 'X',
    }, ctx);
    expect(r2.isError, isTrue);
    expect(r2.content, contains('.svg'));

    final r3 = await tool.run({
      'kind': 'logo',
      'output': '../../etc/escape.svg',
      'initials': 'X',
    }, ctx);
    expect(r3.isError, isTrue);
    expect(r3.content, contains('di dalam workspace'));

    final r4 = await tool.run({
      'kind': 'chart',
      'output': 'out/x.svg',
      'chart_type': 'bar',
      'data': <dynamic>[],
    }, ctx);
    expect(r4.isError, isTrue);

    final r5 = await tool.run({'kind': 'diagram', 'output': 'out/x.svg'}, ctx);
    expect(r5.isError, isTrue);
  });

  test('clamp dimensi — width/height 64..4096', () async {
    final r = await tool.run({
      'kind': 'poster',
      'output': 'out/clamp.svg',
      'title': 'T',
      'width': 8,
      'height': 99999,
    }, ctx);
    expect(r.isError, isFalse);
    final svg = contentOf('out/clamp.svg');
    expect(svg, contains('viewBox="0 0 64 4096"'));
  });
}
