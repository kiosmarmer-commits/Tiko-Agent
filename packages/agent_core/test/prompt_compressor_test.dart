import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  group('PromptCompressor — LLMLingua-lite deterministik (docs/102)', () {
    test('teks panjang terkompresi ke sekitar target ratio', () {
      final long = [
        for (var i = 0; i < 20; i++)
          'Segmen nomor $i berisi informasi teknis penting tentang arsitektur '
              'sistem terdistribusi dengan konsensus Raft dan replikasi log.',
      ].join(' ');
      final compressor = PromptCompressor(targetRatio: 0.5);
      final result = compressor.compress(long);
      expect(result.applied, isTrue);
      expect(result.compressedTokens, lessThan(result.originalTokens));
      expect(
        result.compressedTokens / result.originalTokens,
        lessThanOrEqualTo(0.65),
      );
      expect(result.segmentsKept, lessThan(result.segmentsTotal));
    });

    test('segmen informatif dipertahankan lebih dulu', () {
      final filler =
          'Lorem ipsum dolor sit amet consectetur adipiscing elit sed do '
          'eiusmod tempor incididunt ut labore et dolore magna aliqua ut enim '
          'ad minim veniam quis nostrud exercitation ullamco laboris nisi ut '
          'aliquip ex ea commodo consequat duis aute irure in reprehenderit.';
      final critical = 'Kredensial API tersimpan di server produksi Jakarta.';
      final text = '$filler $critical';
      final result = PromptCompressor(targetRatio: 0.35).compress(text);
      expect(result.applied, isTrue);
      expect(result.text.contains(critical), isTrue);
    });

    test('urutan segmen asli dipertahankan pada hasil', () {
      final text = 'Pertama tentang jaringan komputer. '
          'Kedua tentang basis data relasional. '
          'Ketiga tentang keamanan aplikasi web modern. '
          'Keempat tentang optimasi kinerja query database. '
          'Kelima tentang arsitektur microservices.';
      final result = PromptCompressor(targetRatio: 0.5).compress(text);
      expect(result.applied, isTrue);
      final pos = [
        text.indexOf('Pertama'),
        text.indexOf('Kedua'),
        text.indexOf('Ketiga'),
        text.indexOf('Keempat'),
        text.indexOf('Kelima'),
      ];
      final kept = pos
          .where((p) =>
              result.text.contains(text.substring(p, p + 8)))
          .toList();
      expect(kept, orderedEquals(kept..sort()));
    });

    test('teks satu segmen → fail-open (teks asli, applied false)', () {
      final result =
          PromptCompressor(targetRatio: 0.5).compress('Satu kalimat pendek.');
      expect(result.applied, isFalse);
      expect(result.text, 'Satu kalimat pendek.');
    });

    test('teks kosong → fail-open', () {
      final result = PromptCompressor().compress('');
      expect(result.applied, isFalse);
      expect(result.text, '');
    });

    test('ratio di-clamp 0.1..0.9', () {
      expect(PromptCompressor(targetRatio: 0.01).clampedRatio, 0.1);
      expect(PromptCompressor(targetRatio: 0.95).clampedRatio, 0.9);
    });

    test('statistik JSON lengkap', () {
      final long = [
        for (var i = 0; i < 12; i++)
          'Bagian $i menjelaskan protokol keamanan transport layer dengan '
              'sertifikat digital dan rotasi kunci berkala.',
      ].join(' ');
      final result = PromptCompressor(targetRatio: 0.5).compress(long);
      final json = result.toJson();
      expect(json['applied'], isTrue);
      expect(json.containsKey('original_tokens'), isTrue);
      expect(json.containsKey('segments_kept'), isTrue);
    });
  });
}
