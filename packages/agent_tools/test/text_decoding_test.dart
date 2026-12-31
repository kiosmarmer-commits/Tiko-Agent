import 'dart:convert';

import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

void main() {
  test('response decoder recovers UTF-8 bytes with a Latin-1 header', () async {
    final response = await http.Response.fromStream(
      Stream<List<int>>.value(utf8.encode('<p>日本 中国 한국어 café</p>')),
      200,
      headers: {'content-type': 'text/html; charset=ISO-8859-1'},
    );

    expect(
      decodeHttpResponse(response, html: true),
      contains('日本 中国 한국어 café'),
    );
  });

  test('response decoder handles Latin-1 bytes labeled as UTF-8', () async {
    final response = await http.Response.fromStream(
      Stream<List<int>>.value(latin1.encode('café')),
      200,
      headers: {'content-type': 'text/plain; charset=UTF-8'},
    );

    expect(decodeHttpResponse(response), 'café');
  });
}
