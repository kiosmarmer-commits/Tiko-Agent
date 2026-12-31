import 'dart:convert';

import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

void main() {
  test('response decoder recovers UTF-8 bytes with a Latin-1 header', () {
    final response = http.Response(
      '',
      200,
      headers: {'content-type': 'text/html; charset=ISO-8859-1'},
      bodyBytes: utf8.encode('<p>日本 中国 한국어 café</p>'),
    );

    expect(
      decodeHttpResponse(response, html: true),
      contains('日本 中国 한국어 café'),
    );
  });

  test('response decoder handles Latin-1 bytes labeled as UTF-8', () {
    final response = http.Response(
      '',
      200,
      headers: {'content-type': 'text/plain; charset=UTF-8'},
      bodyBytes: latin1.encode('café'),
    );

    expect(decodeHttpResponse(response), 'café');
  });
}
