import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  test('decodes UTF-8 Japanese and Chinese bytes', () {
    expect(
      decodeHttpText(utf8.encode('日本と中国と한국어')),
      '日本と中国と한국어',
    );
  });

  test('recovers UTF-8 bytes mislabeled as Latin-1', () {
    expect(
      decodeHttpText(
        utf8.encode('<meta charset="utf-8"><p>日本 café</p>'),
        contentType: 'text/html; charset=ISO-8859-1',
        html: true,
      ),
      contains('日本 café'),
    );
  });

  test('decodes Latin-1 bytes mislabeled as UTF-8', () {
    expect(
      decodeHttpText(
        latin1.encode('café'),
        contentType: 'text/html; charset=UTF-8',
        html: true,
      ),
      'café',
    );
  });

  test('uses HTML meta charset when HTTP header is absent', () {
    expect(
      decodeHttpText(
        utf8.encode('<meta charset="UTF-8"><p>中国</p>'),
        html: true,
      ),
      contains('中国'),
    );
  });
}
