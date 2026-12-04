import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

void main() {
  group('ChatModerator (lapis deterministik)', () {
    test('teks bersih → allow', () async {
      final mod = ChatModerator(now: () => DateTime(2026, 12, 3, 10));
      final d = await mod.inspect(chatId: 'c1', userId: 'u1', text: 'halo semua');
      expect(d.label, ModerationLabel.ok);
      expect(d.action, ModerationAction.allow);
    });

    test('banned word → toxic + escalate di chat non-auto-delete', () async {
      final mod = ChatModerator(
        config: const ChatModerationConfig(bannedWords: ['kasar']),
        now: () => DateTime(2026, 12, 3, 10),
      );
      final d = await mod.inspect(chatId: 'c1', userId: 'u1', text: 'dasar KASAR banget');
      expect(d.label, ModerationLabel.toxic);
      expect(d.action, ModerationAction.escalate);
      expect(d.reasons.first, contains('banned-word'));
    });

    test('link spam → spam; auto-delete aktif hanya di allowlist chat', () async {
      final mod = ChatModerator(
        config: const ChatModerationConfig(autoDeleteChats: ['c-del'], maxLinks: 2),
        now: () => DateTime(2026, 12, 3, 10),
      );
      final text = 'lihat http://a.com http://b.com http://c.com http://d.com';
      final escalate = await mod.inspect(chatId: 'c-plain', userId: 'u1', text: text);
      expect(escalate.label, ModerationLabel.spam);
      expect(escalate.action, ModerationAction.escalate);

      final del = await mod.inspect(chatId: 'c-del', userId: 'u1', text: text);
      expect(del.action, ModerationAction.deleteAndWarn);
    });

    test('flood: lebih dari batas pesan dalam jendela → spam', () async {
      var t = DateTime(2026, 12, 3, 10);
      final mod = ChatModerator(
        config: const ChatModerationConfig(
            floodWindow: Duration(seconds: 10), floodMaxMessages: 3),
        now: () => t,
      );
      for (var i = 0; i < 3; i++) {
        final d = await mod.inspect(chatId: 'c1', userId: 'u9', text: 'pesan $i');
        expect(d.label, ModerationLabel.ok, reason: 'pesan ke-${i + 1}');
        t = t.add(const Duration(seconds: 1));
      }
      final d = await mod.inspect(chatId: 'c1', userId: 'u9', text: 'pesan ke-4');
      expect(d.label, ModerationLabel.spam);
      expect(d.reasons.first, contains('flood'));
    });

    test('caps dan karakter berulang terdeteksi', () async {
      final mod = ChatModerator(now: () => DateTime(2026, 12, 3, 10));
      final caps = await mod.inspect(
          chatId: 'c1', userId: 'u1', text: 'HALO SEMUA ORANG DI SINI KABAR BAIK');
      expect(caps.reasons.any((r) => r.startsWith('caps')), isTrue);

      final repeated = await mod.inspect(
          chatId: 'c1', userId: 'u2', text: 'aaaaaaaaaaaaaaaaaaaa');
      expect(repeated.label, ModerationLabel.spam);
    });

    test('classifier LLM: label lebih buruk menang; gagal → fail-soft', () async {
      final mod = ChatModerator(
        classifier: (text) async => 'toxic',
        now: () => DateTime(2026, 12, 3, 10),
      );
      final d = await mod.inspect(chatId: 'c1', userId: 'u1', text: 'kata-kata halus');
      expect(d.label, ModerationLabel.toxic);
      expect(d.reasons, contains('classifier: toxic'));

      final failMod = ChatModerator(
        classifier: (text) async => throw StateError('provider mati'),
        now: () => DateTime(2026, 12, 3, 10),
      );
      final ok = await failMod.inspect(chatId: 'c1', userId: 'u1', text: 'halo');
      expect(ok.label, ModerationLabel.ok, reason: 'lapis-1 bersih tetap allow');
      expect(ok.note, contains('fail-soft'));

      final failSpam = await failMod.inspect(
          chatId: 'c1',
          userId: 'u1',
          text: 'http://a.com http://b.com http://c.com http://d.com');
      expect(failSpam.label, ModerationLabel.spam);
      expect(failSpam.note, isNull,
          reason: 'classifier dilewati bila lapis-1 sudah spam');
    });

    test('ledger mencatat non-ok dan digest menghitung per label', () async {
      final tmp = Directory.systemTemp.createTempSync('mod-ledger');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final ledger = ModerationLedger(
        path: '${tmp.path}/ledger.jsonl',
        now: () => DateTime(2026, 12, 3, 10).toUtc(),
      );
      final mod = ChatModerator(
        config: const ChatModerationConfig(bannedWords: ['kasar']),
        ledger: ledger,
        now: () => DateTime(2026, 12, 3, 10),
      );
      await mod.inspect(chatId: 'c1', userId: 'u1', text: 'kamu kasar');
      await mod.inspect(chatId: 'c1', userId: 'u2', text: 'biasa saja');
      await mod.inspect(chatId: 'c1', userId: 'u3', text: 'itu kasar juga');

      final entries = ledger.recent();
      expect(entries, hasLength(2));
      expect(entries.first['label'], 'toxic');

      final counts = ledger.digest();
      expect(counts['toxic'], 2);

      final raw = File('${tmp.path}/ledger.jsonl').readAsStringSync();
      expect(raw.split('\n').where((l) => l.trim().isNotEmpty), hasLength(2));
      final first = jsonDecode(raw.split('\n').first) as Map<String, dynamic>;
      expect(first['excerpt'], contains('kasar'));
    });

    test('ledger baris korup dilompati (fail-soft)', () async {
      final tmp = Directory.systemTemp.createTempSync('mod-ledger2');
      addTearDown(() => tmp.deleteSync(recursive: true));
      File('${tmp.path}/ledger.jsonl').writeAsStringSync(
        '{"label":"spam","ts":"2026-12-03T10:00:00Z"}\n{korup}\n',
      );
      final ledger = ModerationLedger(
        path: '${tmp.path}/ledger.jsonl',
        now: () => DateTime.utc(2026, 12, 4),
      );
      expect(ledger.recent(), hasLength(1));
      expect(ledger.digest()['spam'], 1);
    });
  });
}
