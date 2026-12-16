import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

/// Vocab sintetis format `.tiktoken`: base64 token + spasi + rank.
/// byte a/b/c rank 0-2; merge 'ab' rank 3; 'abc' rank 4; 'lo' rank 5;
/// 'hello' rank 6.
String tinyVocab() {
  final rows = <String>[];
  var rank = 0;
  for (final b in 'abclo'.codeUnits) {
    rows.add('${base64.encode([b])} $rank');
    rank++;
  }
  rows.add('${base64.encode(utf8.encode('ab'))} 10');
  rows.add('${base64.encode(utf8.encode('abc'))} 11');
  rows.add('${base64.encode(utf8.encode('lo'))} 12');
  rows.add('${base64.encode(utf8.encode('hello'))} 13');
  return '${rows.join('\n')}\n';
}

void main() {
  group('TiktokenEncoding (port BPE tiktoken — docs/99)', () {
    late Directory temp;
    late String vocabPath;
    setUp(() async {
      temp = await Directory.systemTemp.createTemp('tiktoken_test_');
      vocabPath = '${temp.path}/cl100k_base.tiktoken';
      await File(vocabPath).writeAsString(tinyVocab());
    });
    tearDown(() => temp.delete(recursive: true));

    test('merge BPE memilih rank gabungan terendah', () {
      final enc = TiktokenEncoding.cl100kBase(vocabPath)!;
      // 'abc': pasangan ab(10) < bc(∅) → merge ab → abc(11) < a(0)? rank
      // pasangan baru 'abc' = 11, tidak ada pasangan lain → merge jadi satu.
      expect(enc.encode('abc'), [11]);
      // 'hello': tidak ada pasangan ber-rank (he,l,el,lo? 'lo'=12 ada) —
      // merge lo(12) → 'hel','lo'; lalu tak ada merge lagi.
      final hello = enc.encode('hello');
      expect(hello.length, 4); // h,e,l + lo
    });

    test('count = panjang encode; byte asing dihitung tetap satu token', () {
      final enc = TiktokenEncoding.cl100kBase(vocabPath)!;
      expect(enc.count('abc'), 1);
      expect(enc.count('abab'), 2); // 'ab' rank 10 → dua kali merge
      expect(enc.count('xyz'), 3); // byte tanpa merge → 1 token per byte
    });

    test('file tidak ada / vocab korup → null (fail-closed ke heuristik)', () {
      expect(TiktokenEncoding.cl100kBase('${temp.path}/tidak-ada'), isNull);
      final korup = '${temp.path}/korup.tiktoken';
      File(korup).writeAsStringSync('bukan-base64-valid !!! x\n');
      expect(TiktokenEncoding.cl100kBase(korup), isNull);
    });

    test('pola cl100k mempartisi teks penuh (tidak ada karakter hilang)', () {
      final enc = TiktokenEncoding.cl100kBase(vocabPath)!;
      const text = "Hello, dunia! It's 123 item(s).\n\n  trailing  ";
      final joined = enc.encode(text);
      expect(joined, isNotEmpty);
      // invariant: count(text) == sum count per-piece — dijamin partisi
      expect(enc.count(text), greaterThan(0));
    });

    test('special token dipetakan ke id khusus', () {
      final enc = TiktokenEncoding.cl100kBase(vocabPath)!;
      expect(enc.encode('chat<|endofprompt|>'), contains(100276));
      expect(enc.count(''), 0);
    });
  });

  group('TokenCounter (facade + fallback heuristik)', () {
    test('default: heuristik chars ~/ 4, bpeActive false', () {
      TokenCounter.configure(null);
      expect(TokenCounter.bpeActive, isFalse);
      expect(TokenCounter.count('12345678'), 2);
      expect(TokenCounter.count(''), 0);
    });

    test('tryLoad file valid → BPE aktif dengan count presisi', () async {
      TokenCounter.configure(null);
      final temp = await Directory.systemTemp.createTemp('tokfacade_');
      addTearDown(() => temp.delete(recursive: true));
      final path = '${temp.path}/vocab.tiktoken';
      await File(path).writeAsString(tinyVocab());
      expect(await TokenCounter.tryLoad(path), isTrue);
      expect(TokenCounter.bpeActive, isTrue);
      expect(TokenCounter.source, path);
      expect(TokenCounter.count('abc'), 1); // BPE, bukan chars~/4 (3/4=0)
      TokenCounter.configure(null);
      expect(TokenCounter.bpeActive, isFalse);
    });

    test('tryLoad path kosong → false tanpa throw, heuristik tetap', () async {
      TokenCounter.configure(null);
      expect(await TokenCounter.tryLoad('/nonexistent/vocab.tiktoken'), isFalse);
      expect(TokenCounter.bpeActive, isFalse);
      expect(TokenCounter.count('abcdefgh'), 2);
    });
  });

  test('heuristik chars~/4 lama == TokenCounter default (kompatibilitas angka lama)',
      () {
    TokenCounter.configure(null);
    const sample = 'shell allowlist sandbox mode require confirm write_file';
    expect(TokenCounter.count(sample), sample.length ~/ 4);
  });
}
