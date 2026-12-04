import 'dart:convert';

/// Canonical JSON sesuai RFC 8785 (JSON Canonicalization Scheme / JCS).
///
/// Dipakai untuk signing input JWS Agent Card A2A agar signature dapat
/// direproduksi lintas serializer: kunci objek diurutkan leksikografis
/// (UTF-16 code unit), tanpa whitespace, escape string minimal, dan angka
/// memakai format ES6 `Number::toString`.
String rfc8785Canonicalize(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((k) => k.toString()).toList()
      ..sort((a, b) => _compareUtf16(a, b));
    return '{'
        '${keys.map((k) => '${rfc8785Canonicalize(k)}:'
            '${rfc8785Canonicalize(value[k])}').join(',')}'
        '}';
  }
  if (value is List) {
    return '[${value.map(rfc8785Canonicalize).join(',')}]';
  }
  if (value is num) return _canonicalNumber(value);
  if (value is String) return _canonicalString(value);
  if (value is bool) return value ? 'true' : 'false';
  if (value == null) return 'null';
  throw ArgumentError.value(
    value,
    'value',
    'tipe tidak didukung canonicalization RFC 8785',
  );
}

/// Urutan UTF-16 code unit (RFC 8785 §3.2.3) — bukan default String.compareTo
/// yang juga berbasis code unit, tetapi dibuat eksplisit agar jelas.
int _compareUtf16(String a, String b) {
  final minLen = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < minLen; i++) {
    final diff = a.codeUnitAt(i) - b.codeUnitAt(i);
    if (diff != 0) return diff;
  }
  return a.length - b.length;
}

String _canonicalNumber(num n) {
  if (n is int) {
    // Di luar rentang aman IEEE 754 double → format sebagai double.
    if (n >= -9007199254740991 && n <= 9007199254740991) {
      return n.toString();
    }
    return _canonicalDouble(n.toDouble());
  }
  return _canonicalDouble(n.toDouble());
}

String _canonicalDouble(double d) {
  if (d.isNaN || d.isInfinite) {
    throw ArgumentError('NaN/Infinity tidak didukung RFC 8785');
  }
  // Integral dalam rentang eksponensial desimal ES6 → tanpa bagian pecahan
  // ("1.0" menjadi "1"; 1e20 menjadi "100000000000000000000").
  if (d == d.truncateToDouble() && d.abs() < 1e21) {
    return d.toInt().toString();
  }
  // Dart `double.toString()` sudah shortest round-trip; samakan tanda
  // eksponen dengan ES6 (selalu ada '+'/'-').
  var s = d.toString();
  final e = s.indexOf('e');
  if (e > 0) {
    final mantissa = s.substring(0, e);
    var exponent = s.substring(e + 1);
    if (!exponent.startsWith('-') && !exponent.startsWith('+')) {
      exponent = '+$exponent';
    }
    s = '${mantissa}e$exponent';
  }
  return s;
}

const String _escapeTwoChar = '"\\';
const Map<int, String> _shortEscapes = {
  0x08: r'\b',
  0x0C: r'\f',
  0x0A: r'\n',
  0x0D: r'\r',
  0x09: r'\t',
};

String _canonicalString(String s) {
  final out = StringBuffer('"');
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (c < 0x20) {
      final short = _shortEscapes[c];
      if (short != null) {
        out.write(short);
      } else {
        out.write(r'\u');
        out.write(c.toRadixString(16).padLeft(4, '0'));
      }
    } else if (_escapeTwoChar.contains(String.fromCharCode(c))) {
      out.write('\\');
      out.write(String.fromCharCode(c));
    } else {
      out.writeCharCode(c);
    }
  }
  return '$out"';
}

/// Decode JWS protected header (helper umum, dipakai verifikasi kartu).
Map<String, dynamic>? decodeJwsProtectedHeader(String protectedB64) {
  try {
    final decoded = base64Url.decode(
      protectedB64 + '=' * ((4 - protectedB64.length % 4) % 4),
    );
    final json = jsonDecode(utf8.decode(decoded));
    return json is Map<String, dynamic> ? json : null;
  } catch (_) {
    return null;
  }
}
