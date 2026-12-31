import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  test('unicode tokenizer preserves Latin and expands CJK runs', () {
    expect(unicodeTokenList('Jakarta café'), ['jakarta', 'café']);
    expect(unicodeTokenList('今天天气很好', cjkBigrams: true), [
      '今天',
      '天天',
      '天气',
      '气很',
      '很好',
    ]);
    expect(unicodeTokenSet('日本', cjkBigrams: true), {'日本'});
    expect(unicodeTokenSet('한국어', cjkBigrams: true), {'한국', '국어'});
  });

  test('minimum length does not discard CJK retrieval tokens', () {
    expect(unicodeTokenList('a 日本', cjkBigrams: true, minLength: 2), [
      '日本',
    ]);
  });
}
