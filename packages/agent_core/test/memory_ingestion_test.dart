import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  test('explicit preference stores the assertion without the command prefix', () {
    expect(
      explicitMemoryAssertion(
        'Tolong ingat saya lebih suka jawaban bahasa Indonesia.',
      ),
      'Saya lebih suka jawaban bahasa Indonesia.',
    );
  });

  test('explicit factual notes keep their content without the command prefix', () {
    expect(
      explicitMemoryAssertion('Tolong ingat alamat saya di Jakarta.'),
      'Alamat saya di Jakarta.',
    );
  });

  test('information save requests are distinguished from preferences', () {
    expect(
      requestsMemoryResult(
        'Tolong cari informasi tentang Jepang dan simpan hasilnya.',
      ),
      isTrue,
    );
    expect(
      explicitMemoryAssertion(
        'Tolong cari informasi tentang Jepang dan simpan hasilnya.',
      ),
      isNull,
    );
  });

  test('command and plan text is not a memory candidate', () {
    expect(isMemoryCommandLike('Tolong ingat informasi tentang Jepang'), isTrue);
    expect(
      isMemoryCommandLike('Informasi tentang Jepang akan dicari dan disimpan.'),
      isTrue,
    );
    expect(isMemoryCommandLike('User prefers concise reports'), isFalse);
    expect(memoryCandidateFromAnswer('Baik, saya simpan.'), isNull);
  });

  test('answer candidate keeps factual text and respects the memory limit', () {
    expect(
      memoryCandidateFromAnswer('Jepang adalah negara di Asia Timur.'),
      'Jepang adalah negara di Asia Timur.',
    );
    final candidate = memoryCandidateFromAnswer('x' * 400);
    expect(candidate, isNotNull);
    expect(candidate!.length, lessThanOrEqualTo(300));
    expect(candidate.endsWith('…'), isTrue);
  });
}
