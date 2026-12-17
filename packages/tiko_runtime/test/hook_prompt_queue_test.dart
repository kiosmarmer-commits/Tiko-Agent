import 'dart:async';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

Future<void> _pump() => Future<void>.delayed(const Duration(milliseconds: 120));

void main() {
  late EventBus events;

  setUp(() {
    events = EventBus();
  });

  tearDown(() async {
    await events.close();
  });

  group('hook handler prompt (paritas Claude Code, docs/26 \u00a7P1)', () {
    test('event dengan data session \u2192 antrean per sesi + drain sekali',
        () async {
      final executor = HookExecutor(
        events: events,
        rules: [
          const HookRuleConfig(event: 'deploy.finished', prompt: 'Ringkas hasil deploy ke user'),
        ],
        workspace: '/tmp',
      )..start();

      events.emit('deploy.finished', {'session': 's-1'});
      await _pump();

      final block = executor.drainPromptBlock('s-1');
      expect(block, isNotNull);
      expect(block, contains('[HOOK PROMPT]'));
      expect(block, contains('Ringkas hasil deploy ke user'));

      // Drain kedua kosong \u2014 tidak dobel di turn berikutnya.
      expect(executor.drainPromptBlock('s-1'), isNull);
      await executor.dispose();
    });

    test('fallback session_id dan sesi terpisah tidak saling bocor', () async {
      final executor = HookExecutor(
        events: events,
        rules: [
          const HookRuleConfig(event: '*', prompt: 'cek kembali asumsi'),
        ],
        workspace: '/tmp',
      )..start();

      events.emit('model.switched', {'session_id': 's-2'});
      events.emit('model.switched', {'session': 's-3'});
      await _pump();

      expect(executor.drainPromptBlock('s-2'), contains('cek kembali asumsi'));
      expect(executor.drainPromptBlock('s-3'), contains('cek kembali asumsi'));
      expect(executor.drainPromptBlock('s-4'), isNull);
      await executor.dispose();
    });

    test('antrian per sesi dibatasi 10 \u2014 paling lama dibuang', () async {
      final executor = HookExecutor(
        events: events,
        rules: [
          // 12 aturan identik yang ikut terpicu per event \u2192 12 entri
          // per event; cap 10 memangkas dari depan.
          for (var i = 0; i < 12; i++)
            HookRuleConfig(event: 'tick.event', prompt: 'p$i'),
        ],
        workspace: '/tmp',
      )..start();

      for (var i = 0; i < 12; i++) {
        events.emit('tick.event', {'session': 's-cap'});
      }
      await _pump();

      final block = executor.drainPromptBlock('s-cap')!;
      final lines = RegExp(r'^- p\d+$', multiLine: true).allMatches(block);
      expect(lines, hasLength(10));
      await executor.dispose();
    });

    test('event tanpa session → antrean global ikut ter-drain, sekali konsumsi',
        () async {
      final executor = HookExecutor(
        events: events,
        rules: [
          const HookRuleConfig(event: '*', prompt: 'instruksi global runtime'),
        ],
        workspace: '/tmp',
      )..start();

      events.emit('model.switched', {});
      await _pump();

      // Sesi mana pun yang men-drain lebih dulu menerima blok global.
      final block = executor.drainPromptBlock('s-a');
      expect(block, isNotNull);
      expect(block, contains('[HOOK PROMPT]'));
      expect(block, contains('instruksi global runtime'));

      // Sekali konsumsi atomik: sesi lain tidak menerima ulang.
      expect(executor.drainPromptBlock('s-b'), isNull);
      expect(executor.drainPromptBlock('s-a'), isNull);
      await executor.dispose();
    });

    test('global + per-sesi digabung dalam satu blok, global di depan',
        () async {
      final executor = HookExecutor(
        events: events,
        rules: [
          const HookRuleConfig(event: '*', prompt: 'global'),
          const HookRuleConfig(event: 'tick.sesi', prompt: 'sesi'),
        ],
        workspace: '/tmp',
      )..start();

      events.emit('model.switched', {});
      events.emit('tick.sesi', {'session': 's-a'});
      await _pump();

      final block = executor.drainPromptBlock('s-a')!;
      expect(block.indexOf('global'), lessThan(block.indexOf('sesi')));
      expect(executor.drainPromptBlock('s-a'), isNull);
      await executor.dispose();
    });
  });

  group('hook handler mcp_tool', () {
    test('toolRunner terpasang: tool registry dipanggil dengan args statis',
        () async {
      final calls = <Map<String, dynamic>>[];
      final executor = HookExecutor(
        events: events,
        rules: [
          const HookRuleConfig(
            event: 'approval.denied',
            mcpTool: 'audit_log',
            args: {'channel': '#ops'},
          ),
        ],
        workspace: '/tmp',
        toolRunner: (tool, args) async {
          calls.add({'tool': tool, ...args});
          return {'ok': true};
        },
      )..start();

      // Subscribe SEBELUM emit — broadcast stream tanpa replay.
      final seen = <String>[];
      final sub = events.stream.listen((ev) {
        if (ev.type == 'hook.executed') seen.add('${ev.data['outcome']}');
      });

      events.emit('approval.denied', {'session': 's-1'});
      await _pump();
      await sub.cancel();

      expect(calls, hasLength(1));
      expect(calls.single['tool'], 'audit_log');
      expect(calls.single['channel'], '#ops');

      // Outcome hook tercatat ok di event bus.
      expect(seen, ['ok']);
      await executor.dispose();
    });

    test('mcp_tool tanpa toolRunner \u2192 error hook tercatat (fail-closed)',
        () async {
      final executor = HookExecutor(
        events: events,
        rules: [
          const HookRuleConfig(event: 'approval.denied', mcpTool: 'audit_log'),
        ],
        workspace: '/tmp',
      )..start();

      final hookOutcomes = <String>[];
      final sub = events.stream.listen((ev) {
        if (ev.type == 'hook.executed') {
          hookOutcomes.add('${ev.data['outcome']}');
        }
      });

      events.emit('approval.denied', {'session': 's-1'});
      await _pump();
      await sub.cancel();

      expect(hookOutcomes, ['error']);
      final stats = executor.snapshot()['stats'] as Map<String, dynamic>;
      final toolStats = stats['hooks[0]:tool'] as Map<String, dynamic>;
      expect(toolStats['failures'], 1);
      expect('${toolStats['last_error']}', contains('toolRunner'));
      await executor.dispose();
    });
  });
}
