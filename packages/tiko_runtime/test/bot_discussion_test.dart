import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:tiko_runtime/src/bot_discussion.dart';
import 'package:tiko_runtime/src/bot_mode.dart';
import 'package:test/test.dart';

void main() {
  late Directory temp;
  late BotStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('bot_discussion_');
    store = BotStore(dataDir: temp.path);
    await store.load();
    await store.create(id: 'alpha', name: 'Alpha', persona: 'Optimis');
    await store.create(id: 'beta', name: 'Beta', persona: 'Kritikus');
    await store.create(id: 'gamma', name: 'Gamma', persona: '');
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  ToolContext ctx() => ToolContext(
        session: Session(id: 's-test', channel: 'cli', userKey: 'tester'),
        workspacePath: '/tmp',
      );

  test('BOTDISCUSS-1: diskusi multi-ronde + konsensus pakai persona bot', () async {
    final calls = <String>[];
    final tool = BotDiscussTool(
      store: store,
      runner: (bot, prompt, sessionId) async {
        calls.add('${bot.id}|$sessionId');
        expect(prompt, contains('Topik: Strategi caching v2?'));
        return 'kontribusi ${bot.id} atas prompt ${prompt.length} char';
      },
    );
    final res = await tool.run(
      {'topic': 'Strategi caching v2?', 'bot_ids': ['alpha', 'beta'], 'rounds': 2},
      ctx(),
    );
    expect(res.isError, isFalse);
    expect(calls, hasLength(2 * 2 + 1));
    expect(calls.last, startsWith('alpha|discuss:'));
    expect(calls.last, contains('consensus'));
    expect(res.content, contains('"participants"'));
    expect(res.content, contains('alpha'));
    expect(res.content, contains('beta'));
  });

  test('BOTDISCUSS-2: bot tanpa bot_ids = semua bot aktif ber-persona', () async {
    final tool = BotDiscussTool(
      store: store,
      runner: (bot, prompt, sessionId) async => 'ok-${bot.id}',
    );
    final res = await tool.run({'topic': 'topik uji coba'}, ctx());
    expect(res.isError, isFalse);
    final report = jsonDecode(res.content) as Map<String, dynamic>;
    expect(report['participants'], ['alpha', 'beta']);
  });

  test('BOTDISCUSS-3: fail-closed bot pause / persona kosong / tak dikenal', () async {
    await store.update('beta', (b) => b.copyWith(paused: true));
    final tool = BotDiscussTool(
      store: store,
      runner: (bot, prompt, sessionId) async => 'tidak boleh terpanggil',
    );
    final paused = await tool.run(
      {'topic': 'topik uji coba', 'bot_ids': ['beta']},
      ctx(),
    );
    expect(paused.isError, isTrue);
    expect(paused.content, contains('pause'));

    final noPersona = await tool.run(
      {'topic': 'topik uji coba', 'bot_ids': ['gamma']},
      ctx(),
    );
    expect(noPersona.isError, isTrue);
    expect(noPersona.content, contains('persona'));

    final unknown = await tool.run(
      {'topic': 'topik uji coba', 'bot_ids': ['hantu']},
      ctx(),
    );
    expect(unknown.isError, isTrue);
    expect(unknown.content, contains('hantu'));
  });

  test('BOTDISCUSS-4: semua kontribusi gagal \u2192 isError jujur dengan daftar error', () async {
    final tool = BotDiscussTool(
      store: store,
      runner: (bot, prompt, sessionId) async => throw StateError('provider down'),
    );
    final res = await tool.run(
      {'topic': 'topik uji coba', 'bot_ids': ['alpha', 'beta']},
      ctx(),
    );
    expect(res.isError, isTrue);
    expect(res.content, contains('diskusi gagal'));
    expect(res.content, contains('provider down'));
  });

  test('BOTDISCUSS-5: validasi input jujur (topic, rounds di-cap)', () async {
    final tool = BotDiscussTool(
      store: store,
      runner: (bot, prompt, sessionId) async => 'ok',
    );
    final short = await tool.run({'topic': 'ab'}, ctx());
    expect(short.isError, isTrue);

    var rounds = 0;
    final capped = BotDiscussTool(
      store: store,
      maxRounds: 3,
      runner: (bot, prompt, sessionId) async {
        if (prompt.startsWith('Diskusi bot ronde ')) {
          final n = int.parse(
            RegExp(r'ronde (\d+)/').firstMatch(prompt)!.group(1)!,
          );
          if (n > rounds) rounds = n;
        }
        return 'ok';
      },
    );
    final res = await capped.run(
      {'topic': 'topik uji coba', 'rounds': 99},
      ctx(),
    );
    expect(res.isError, isFalse);
    expect(rounds, 3);
  });

  test('BOTDISCUSS-6: kontribusi dipotong ke maxStatementChars', () async {
    final tool = BotDiscussTool(
      store: store,
      maxStatementChars: 20,
      runner: (bot, prompt, sessionId) async => 'x' * 100,
    );
    final res = await tool.run(
      {'topic': 'topik uji coba', 'bot_ids': ['alpha']},
      ctx(),
    );
    expect(res.isError, isFalse);
    expect(res.content, contains('x' * 20));
    expect(res.content, isNot(contains('x' * 21)));
  });
}
