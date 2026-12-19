import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  test(
    'fromEnvironment menghormati provider, key, base URL, dan model',
    () async {
      final dir = Directory.systemTemp.createTempSync('tiko-stt-provider');
      final audio = File('${dir.path}/a.wav');
      await audio.writeAsBytes([1, 2, 3]);
      http.BaseRequest? captured;
      final client = SttClient.fromEnvironment(
        {'GROQ_API_KEY': 'env-groq', 'OPENAI_API_KEY': 'env-openai'},
        provider: 'groq',
        apiKey: 'config-groq',
        baseUrl: 'https://groq.example/v1',
        model: 'whisper-test',
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response(jsonEncode({'text': 'transkrip'}), 200);
        }),
      );

      expect(client.hasActiveProvider, isTrue);
      expect(await client.transcribeFile(audio.path), 'transkrip');
      expect(captured, isNotNull);
      expect(
        captured!.url.toString(),
        'https://groq.example/v1/audio/transcriptions',
      );
      expect(captured!.headers['authorization'], 'Bearer config-groq');
      final request = captured! as http.Request;
      final body = utf8.decode(request.bodyBytes, allowMalformed: true);
      expect(body, contains('whisper-test'));
      await dir.delete(recursive: true);
    },
  );

  test('base URL default mengikuti provider yang dipilih', () async {
    final dir = Directory.systemTemp.createTempSync('tiko-stt-default-url');
    final audio = File('${dir.path}/a.wav');
    await audio.writeAsBytes([1, 2, 3]);
    http.BaseRequest? captured;
    final client = SttClient.fromEnvironment(
      {'GROQ_API_KEY': 'env-groq'},
      provider: 'groq',
      httpClient: MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode({'text': 'transkrip'}), 200);
      }),
    );

    expect(await client.transcribeFile(audio.path), 'transkrip');
    expect(
      captured!.url.toString(),
      'https://api.groq.com/v1/audio/transcriptions',
    );
    await dir.delete(recursive: true);
  });

  test('local_command {file} tidak menambahkan path kedua', () async {
    final dir = Directory.systemTemp.createTempSync('tiko-stt-command');
    final audio = File('${dir.path}/a.wav');
    await audio.writeAsBytes([1]);
    final script = File('${dir.path}/fake-stt.sh');
    await script.writeAsString('#!/bin/sh\nprintf "%s\\n" "\$@"\n');
    await Process.run('chmod', ['+x', script.path]);
    final client = SttClient(
      localCommand: '${script.path} --input {file}',
      providerOrder: ['local_command'],
    );

    final text = await client.transcribeFile(audio.path);
    expect(text, contains(audio.path));
    final value = text!;
    expect(RegExp(RegExp.escape(audio.path)).allMatches(value).length, 1);
    expect(value, contains('--input'));
    await dir.delete(recursive: true);
  });
}
