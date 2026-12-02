import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  ToolSpec spec(String name, {String? description, Map<String, dynamic>? schema}) =>
      ToolSpec(
        name: name,
        description: description ?? 'Tool $name untuk pengujian baseline.',
        inputSchema: schema ?? const {'type': 'object', 'properties': {}},
      );

  test('estimateTokens menghitung name+description+inputSchema (chars/4)', () {
    final s = spec('alpha');
    final expected = jsonEncode(s.toJson()).length ~/ 4;
    expect(ToolTokenBaseline.estimateTokens(s), expected);
  });

  test('measure menghasilkan total, entri urut abjad, dan top terboros', () {
    final result = const ToolTokenBaseline().measure([
      spec('zulu', description: 'x' * 400),
      spec('alpha'),
      spec('mike'),
    ]);
    expect(result.toolCount, 3);
    expect(result.entries.map((e) => e.name).toList(), ['alpha', 'mike', 'zulu']);
    expect(result.totalTokens, result.entries.fold<int>(0, (s, e) => s + e.tokens));
    expect(result.totalChars, result.entries.fold<int>(0, (s, e) => s + e.chars));
    expect(result.top.first.name, 'zulu');
    expect(result.averageTokens, greaterThan(0));
  });

  test('topN membatasi daftar top tanpa mengubah total', () {
    final result = const ToolTokenBaseline().measure(
      [spec('a'), spec('b'), spec('c')],
      topN: 2,
    );
    expect(result.top, hasLength(2));
    expect(result.entries, hasLength(3));
  });

  test('registry kosong → hasil nol tanpa error', () {
    final result = const ToolTokenBaseline().measure(const []);
    expect(result.toolCount, 0);
    expect(result.totalTokens, 0);
    expect(result.averageTokens, 0);
  });

  test('toJson lengkap dan stabil (bisa di-snapshot/diff antar-commit)', () {
    final result = const ToolTokenBaseline().measure([spec('alpha')]);
    final json = result.toJson();
    expect(json['tool_count'], 1);
    expect((json['entries'] as List).first, containsPair('name', 'alpha'));
    final again = const ToolTokenBaseline().measure([spec('alpha')]);
    expect(again.toJson(), json);
  });
}
