import 'package:flutter/foundation.dart';

enum ApiBaseUrlError { invalid, insecure }

class ApiBaseUrlValidation {
  const ApiBaseUrlValidation({this.uri, this.error});

  final Uri? uri;
  final ApiBaseUrlError? error;

  bool get isValid => uri != null && error == null;
}

ApiBaseUrlValidation validateApiBase(String value, {TargetPlatform? platform}) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      !const {'http', 'https'}.contains(uri.scheme) ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return const ApiBaseUrlValidation(error: ApiBaseUrlError.invalid);
  }

  if (uri.scheme == 'http') {
    final host = uri.host.toLowerCase();
    const loopback = {'127.0.0.1', 'localhost', '::1', '[::1]'};
    final androidEmulator =
        !kIsWeb &&
        (platform ?? defaultTargetPlatform) == TargetPlatform.android &&
        host == '10.0.2.2';
    if (!loopback.contains(host) && !androidEmulator) {
      return const ApiBaseUrlValidation(error: ApiBaseUrlError.insecure);
    }
  }

  return ApiBaseUrlValidation(uri: uri);
}
