import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  group('EgressPolicy', () {
    test('kosong = tidak ada pembatasan', () {
      const policy = EgressPolicy();
      expect(policy.isEmpty, isTrue);
      expect(policy.check('http_request', 'https://manapun.dev/x'), isNull);
    });

    test('URL invalid dan skema non-HTTP ditolak', () {
      const policy = EgressPolicy();
      expect(policy.check('t', 'bukan-url'), isNotNull);
      expect(policy.check('t', 'ftp://host/file'), isNotNull);
      expect(policy.check('t', 'file:///etc/passwd'), isNotNull);
      expect(policy.check('t', 'https://'), isNotNull);
    });

    test('global deny memblokir semua tool (apex + subdomain)', () {
      const policy = EgressPolicy(globalDenyHosts: ['.internal', 'evil.com']);
      expect(policy.check('a', 'https://x.internal/f'), isNotNull);
      expect(policy.check('a', 'https://internal/f'), isNotNull);
      expect(policy.check('a', 'https://evil.com'), isNotNull);
      expect(policy.check('a', 'https://sub.evil.com'), isNotNull);
      expect(policy.check('a', 'https://notinternal.com'), isNull);
      expect(policy.check('a', 'https://safe.com'), isNull);
    });

    test('rule allowlist tool: hanya host terdaftar + wildcard subdomain', () {
      const policy = EgressPolicy(rules: {
        'webhook_post': EgressToolRule(
          allowHosts: ['hooks.example.com', '*.cdn.example.com'],
        ),
      });
      expect(
        policy.check('webhook_post', 'https://hooks.example.com/x'),
        isNull,
      );
      expect(
        policy.check('webhook_post', 'https://a.cdn.example.com/x'),
        isNull,
      );
      // Wildcard *. tidak mencakup apex.
      expect(
        policy.check('webhook_post', 'https://cdn.example.com/x'),
        isNotNull,
      );
      expect(
        policy.check('webhook_post', 'https://other.example.com'),
        isNotNull,
      );
      // Tool lain tidak terpengaruh.
      expect(policy.check('http_request', 'https://other.example.com'), isNull);
    });

    test('blockAll memblokir tool penuh; port diabaikan; case-insensitive', () {
      const policy = EgressPolicy(rules: {
        'shell': EgressToolRule(blockAll: true),
      });
      expect(policy.check('shell', 'https://api.ok.com'), isNotNull);
      expect(policy.check('shell', 'http://LOCALHOST:8080'), isNotNull);

      const cased = EgressPolicy(rules: {
        't': EgressToolRule(allowHosts: ['Api.Example.COM']),
      });
      expect(cased.check('t', 'https://api.example.com:8443/x'), isNull);
      expect(cased.check('t', 'https://API.EXAMPLE.COM'), isNull);
    });

    test('rule wildcard `*` berlaku untuk tool tanpa rule', () {
      const policy = EgressPolicy(rules: {
        '*': EgressToolRule(blockAll: true),
      });
      expect(policy.check('apa_saja', 'https://host.com'), isNotNull);
      // Rule spesifik menang atas wildcard.
      const mixed = EgressPolicy(rules: {
        '*': EgressToolRule(blockAll: true),
        'khusus': EgressToolRule(allowHosts: ['ok.com']),
      });
      expect(mixed.check('khusus', 'https://ok.com'), isNull);
      expect(mixed.check('lain', 'https://ok.com'), isNotNull);
    });

    test('default deny memblokir tool tanpa rule', () {
      const policy = EgressPolicy(defaultMode: EgressMode.deny, rules: {
        'http_request': EgressToolRule(allowHosts: ['api.example.com']),
      });
      expect(policy.check('http_request', 'https://api.example.com'), isNull);
      expect(policy.check('feed_check', 'https://api.example.com'), isNotNull);
      expect(policy.check('feed_check', 'https://host.lain.com'), isNotNull);
    });
  });
}
