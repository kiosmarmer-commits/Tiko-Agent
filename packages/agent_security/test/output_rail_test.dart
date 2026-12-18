import 'package:agent_security/agent_security.dart';
import 'package:test/test.dart';

void main() {
  group('OutputRail', () {
    test('allows benign output and redacts secret-shaped values', () {
      final rail = OutputRail();
      final benign = rail.apply('Ringkasan selesai.');
      expect(benign.blocked, isFalse);
      expect(benign.text, 'Ringkasan selesai.');

      final secret = rail.apply('token=abcdef123456');
      expect(secret.blocked, isFalse);
      expect(secret.text, isNot(contains('abcdef123456')));
    });

    test('blocks high-severity output without reflecting the secret', () {
      final rail = OutputRail();
      final result = rail.apply(
        '-----BEGIN RSA PRIVATE KEY-----\nsecret-material\n-----END RSA PRIVATE KEY-----',
      );
      expect(result.blocked, isTrue);
      expect(result.verdict.action, GuardAction.block);
      expect(result.text, isNot(contains('secret-material')));
      expect(result.text, isNot(contains('BEGIN RSA PRIVATE KEY')));
      expect(result.toJson()['action'], 'block');
    });
  });
}
