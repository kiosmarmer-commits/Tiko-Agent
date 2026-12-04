import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'rfc8785.dart';

const String a2aCardJwsHeader = '{"alg":"HS256","typ":"JOSE"}';

/// Verifikasi dua daftar byte secara constant-time (anti timing attack).
bool constantTimeBytesEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

String _b64url(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

List<int> _b64urlDecode(String s) =>
    base64Url.decode(s + '=' * ((4 - s.length % 4) % 4));

/// Signing input JWS untuk kartu ber-signature (`signatures` A2A v1.0):
/// `<protected-b64url>.<payload-b64url>` dengan payload = kartu tanpa kolom
/// `signatures`.
String agentCardSigningInput(Map<String, dynamic> card, String protectedB64) {
  final unsigned = Map<String, dynamic>.of(card)..remove('signatures');
  // RFC 8785 (JCS): signature harus direproduksi lintas serializer.
  return '$protectedB64.${_b64url(utf8.encode(rfc8785Canonicalize(unsigned)))}';
}

/// JWS compact HS256 untuk Agent Card A2A — payload = kartu utuh.
/// Kunci bersifat rahasia (env `TIKO_A2A_CARD_KEY`, tidak pernah di-log).
String signAgentCardJws(Map<String, dynamic> card, String key) {
  final protected = _b64url(utf8.encode(a2aCardJwsHeader));
  final payload = _b64url(utf8.encode(rfc8785Canonicalize(card)));
  final signingInput = '$protected.$payload';
  final mac = hmacSha256(utf8.encode(signingInput), key);
  return '$signingInput.${_b64url(mac)}';
}

/// Verifikasi JWS compact HS256 kartu; return payload (kartu) bila valid,
/// null bila format/signature tidak valid (fail-closed).
Map<String, dynamic>? verifyAgentCardJws(String jws, String key) {
  final parts = jws.split('.');
  if (parts.length != 3) return null;
  final header = _decodeJsonMap(_b64urlDecode(parts[0]));
  if (header == null || header['alg'] != 'HS256') return null;
  final expected = hmacSha256(utf8.encode('${parts[0]}.${parts[1]}'), key);
  final provided = _safeB64UrlDecode(parts[2]);
  if (provided == null) return null;
  if (!constantTimeBytesEquals(expected, provided)) return null;
  return _decodeJsonMap(_b64urlDecode(parts[1]));
}

/// Verifikasi kolom `signatures` di dalam Agent Card (format A2A v1.0:
/// tiap entri `{protected, signature}`). Bila kartu tidak punya signatures,
/// return false (pemanggil yang memutuskan kebijakannya).
bool verifyAgentCardSignatures(Map<String, dynamic> card, String key) {
  final signatures = card['signatures'];
  if (signatures is! List || signatures.isEmpty) return false;
  for (final s in signatures) {
    if (s is! Map) return false;
    final protected = s['protected'];
    final signature = s['signature'];
    if (protected is! String || signature is! String) return false;
    final expected =
        hmacSha256(utf8.encode(agentCardSigningInput(card, protected)), key);
    final provided = _safeB64UrlDecode(signature);
    if (provided == null || !constantTimeBytesEquals(expected, provided)) {
      return false;
    }
    final header = _decodeJsonMap(_b64urlDecode(protected));
    if (header == null || header['alg'] != 'HS256') return false;
  }
  return true;
}

/// Signature HS256 terhadap [message] dengan kunci [key].
List<int> hmacSha256(List<int> message, String key) =>
    Hmac(sha256, utf8.encode(key)).convert(message).bytes;

Map<String, dynamic>? _decodeJsonMap(List<int> bytes) {
  try {
    final value = jsonDecode(utf8.decode(bytes));
    if (value is Map<String, dynamic>) return value;
  } catch (_) {} // best-effort: payload korup dianggap tidak valid
  return null;
}

List<int>? _safeB64UrlDecode(String s) {
  try {
    return _b64urlDecode(s);
  } catch (_) {} // best-effort: base64 tidak valid dianggap signature salah
  return null;
}
