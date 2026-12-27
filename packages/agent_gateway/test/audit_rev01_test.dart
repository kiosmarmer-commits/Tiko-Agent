import 'dart:convert';

import 'package:agent_gateway/src/http_api.dart';
import 'package:test/test.dart';

void main() {
  Future<String> read(int size) => utf8.decoder
      .bind(
        boundedRequestBody(
          Stream.value(List<int>.filled(size, 65)),
          maxBytes: 10,
        ),
      )
      .join();

  test('body request dibatasi', () async {
    expect((await read(10)).length, 10);
    await expectLater(read(11), throwsA(isA<ApiRequestException>()));
  });
}
