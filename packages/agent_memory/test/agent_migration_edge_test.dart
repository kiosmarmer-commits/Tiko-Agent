import 'dart:convert';

import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

void main() {
  group('detectFormat file besar', () {
    test('JSON list besar tanpa mapping → generic, tidak crash', () {
      final big = jsonEncode([
        for (var i = 0; i < 200; i++)
          {'role': 'user', 'content': 'pesan $i ${'isi ' * 30}'},
      ]);
      expect(big.length, greaterThan(4096));
      expect(AgentMigration.detectFormat('x.json', big), 'generic');
    });

    test('JSON list besar dengan mapping → chatgpt', () {
      final big = jsonEncode([
        {
          'mapping': {
            for (var i = 0; i < 100; i++) 'n$i': {'id': 'n$i', 'pad': 'x' * 80},
          },
        },
      ]);
      expect(big.length, greaterThan(4096));
      expect(AgentMigration.detectFormat('x.json', big), 'chatgpt');
    });
  });

  group('parseChatGptExport timestamp', () {
    test('timestamp create_time diteruskan ke exchange', () {
      final content = jsonEncode([
        {
          'mapping': {
            'n1': {
              'message': {
                'author': {'role': 'user'},
                'content': {
                  'parts': ['halo'],
                },
                'create_time': 1700000000.0,
              },
            },
            'n2': {
              'message': {
                'author': {'role': 'assistant'},
                'content': {
                  'parts': ['hai juga'],
                },
                'create_time': 1700000060.0,
              },
            },
          },
        },
      ]);
      final exchanges = AgentMigration.parseChatGptExport(content);
      expect(exchanges, hasLength(1));
      expect(
        exchanges.first.timestamp,
        isNotNull,
        reason:
            'create_time tersedia di export — membuangnya membuat '
            'fakta migrasi kehilangan createdAt bi-temporal',
      );
      expect(
        exchanges.first.timestamp!.millisecondsSinceEpoch ~/ 1000,
        1700000060,
      );
    });
  });
}
