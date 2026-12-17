import 'dart:ui';

import 'package:agent_flutter/data/api_error.dart';
import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/ui/api_error_present.dart';
import 'package:flutter_test/flutter_test.dart';

AppLocalizations _loc(Locale locale) => lookupAppLocalizations(locale);

/// docs/116: mapper ApiError → pesan actionable per kode. Hint + detail
/// teknis; invalidRequest/conflict/unknown meneruskan pesan server apa
/// adanya; non-ApiError dilewatkan mentah (fail-closed).
void main() {
  final id = _loc(const Locale('id'));
  final en = _loc(const Locale('en'));

  test('network: hint + detail (id & en)', () {
    final e = ApiError.network('SocketException: x');
    expect(describeApiError(id, e), contains('Tidak bisa terhubung'));
    expect(describeApiError(id, e), contains('SocketException: x'));
    expect(describeApiError(en, e), contains('Cannot reach the daemon'));
  });

  test('rateLimited & server: hint per kode', () {
    expect(
      describeApiError(id, ApiError.fromResponse(429, '{"error":"slow down"}')),
      contains('Dibatasi daemon'),
    );
    expect(
      describeApiError(id, ApiError.fromResponse(500, '{"error":"boom"}')),
      contains('Kesalahan internal daemon'),
    );
  });

  test('unauthorized & notImplemented: hint per kode', () {
    expect(
      describeApiError(en, ApiError.fromResponse(401, '{"error":"bad token"}')),
      contains('Daemon token is invalid'),
    );
    expect(
      describeApiError(id, ApiError.fromResponse(501, '{"error":"absen"}')),
      contains('Fitur belum tersedia'),
    );
  });

  test('invalidRequest: pesan server diteruskan tanpa hint', () {
    final e = ApiError.fromResponse(400, '{"error":"id duplikat"}');
    expect(describeApiError(id, e), 'id duplikat');
  });

  test('non-ApiError: dilewatkan mentah (fail-closed)', () {
    expect(describeApiError(id, StateError('boom')), 'Bad state: boom');
  });

  test('apiErrorRetryable: network/timeout/5xx/429 retryable, 4xx tidak', () {
    expect(apiErrorRetryable(ApiError.network('x')), isTrue);
    expect(apiErrorRetryable(ApiError.timeout('x')), isTrue);
    expect(apiErrorRetryable(ApiError.fromResponse(500, '{}')), isTrue);
    expect(apiErrorRetryable(ApiError.fromResponse(429, '{}')), isTrue);
    expect(apiErrorRetryable(ApiError.fromResponse(400, '{}')), isFalse);
    expect(apiErrorRetryable(ApiError.fromResponse(404, '{}')), isFalse);
    expect(apiErrorRetryable(StateError('x')), isFalse);
  });
}
