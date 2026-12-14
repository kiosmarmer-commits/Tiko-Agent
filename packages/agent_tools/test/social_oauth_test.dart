// Test social_oauth preset (docs/69): mapping preset platform →
// OAuthConnectionConfig, validasi fail-closed (platform tanpa preset,
// client_id literal, client_secret literal), nama koneksi social-<platform>.

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  test('preset platform populer tersedia dengan endpoint resmi', () {
    expect(socialOAuthPresets.containsKey('x'), isTrue);
    expect(socialOAuthPresets['x']!.tokenUrl,
        startsWith('https://api.twitter.com/'));
    expect(socialOAuthPresets['linkedin']!.scopes, contains('w_member_social'));
    expect(socialOAuthPresets['youtube']!.tokenUrl,
        'https://oauth2.googleapis.com/token');
    expect(socialOAuthPresets['instagram']!.scopes,
        contains('instagram_content_publish'));
  });

  test('platform tanpa preset → ArgumentError', () {
    expect(
      () => socialOAuthConnectionFromYaml('facebook_marketplace', const {
        'client_id': 'env:A',
      }),
      throwsArgumentError,
    );
  });

  test('expand preset → koneksi bernama social-<platform>', () {
    final cfg = socialOAuthConnectionFromYaml('x', const {
      'client_id': 'env:TIKO_X_CLIENT',
    });
    expect(cfg.name, 'social-x');
    expect(cfg.clientIdRef, 'env:TIKO_X_CLIENT');
    expect(cfg.clientSecretRef, isNull);
    expect(cfg.scopes, contains('tweet.write'));
    expect(cfg.authorizeUrl, isNotEmpty);
  });

  test('client_id literal (tanpa env:) ditolak', () {
    expect(
      () => socialOAuthConnectionFromYaml('x', const {
        'client_id': 'rahasia-literal',
      }),
      throwsArgumentError,
    );
  });

  test('client_secret literal ditolak; env-ref diterima', () {
    expect(
      () => socialOAuthConnectionFromYaml('linkedin', const {
        'client_id': 'env:A',
        'client_secret': 'literal',
      }),
      throwsArgumentError,
    );
    final ok = socialOAuthConnectionFromYaml('linkedin', const {
      'client_id': 'env:A',
      'client_secret': 'env:B',
    });
    expect(ok.clientSecretRef, 'env:B');
  });

  test('scopes tambahan operator digabung tanpa duplikat', () {
    final cfg = socialOAuthConnectionFromYaml('x', const {
      'client_id': 'env:A',
      'scopes': ['tweet.write', 'offline.access'],
    });
    expect(cfg.scopes.where((s) => s == 'tweet.write').length, 1);
    expect(cfg.scopes, contains('offline.access'));
  });
}
