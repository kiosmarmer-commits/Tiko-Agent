import 'package:agent_flutter/connection/api_base_validator.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('validateApiBase', () {
    test('loopback HTTP diterima', () {
      final result = validateApiBase('http://127.0.0.1:8787');
      expect(result.isValid, isTrue);
      expect(result.error, isNull);
    });

    test('HTTPS remote diterima', () {
      final result = validateApiBase('https://agent.example.com:8443');
      expect(result.isValid, isTrue);
    });

    test('HTTP remote ditolak', () {
      final result = validateApiBase('http://192.168.1.20:8787');
      expect(result.isValid, isFalse);
      expect(result.error, ApiBaseUrlError.insecure);
    });

    test('Android emulator alias diterima hanya pada Android', () {
      final android = validateApiBase(
        'http://10.0.2.2:8787',
        platform: TargetPlatform.android,
      );
      final linux = validateApiBase(
        'http://10.0.2.2:8787',
        platform: TargetPlatform.linux,
      );
      expect(android.isValid, isTrue);
      expect(linux.error, ApiBaseUrlError.insecure);
    });

    test('URL malformed, query, dan userinfo ditolak', () {
      for (final value in [
        '',
        'not a url',
        'http://user:pass@localhost:8787',
        'http://localhost:8787/?x=1',
        'http://localhost:8787/#fragment',
      ]) {
        expect(
          validateApiBase(value).error,
          ApiBaseUrlError.invalid,
          reason: value,
        );
      }
    });
  });
}
