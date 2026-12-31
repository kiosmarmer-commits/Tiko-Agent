import 'dart:convert';

String decodeHttpResponseText(
  List<int> bytes,
  Map<String, String> headers,
) =>
    decodeHttpText(
      bytes,
      contentType: headers['content-type'] ?? headers['Content-Type'],
    );

String decodeHttpText(
  List<int> bytes, {
  String? contentType,
  bool? html,
}) {
  if (bytes.isEmpty) return '';
  final isHtml = html ??
      (contentType?.toLowerCase().contains('html') ?? false);
  final declared = _charsetFromContentType(contentType);
  final meta = isHtml ? _charsetFromHtml(bytes) : null;
  final candidates = [declared, meta].whereType<String>().toList();
  final decodedUtf8 = _tryUtf8(bytes);
  if (decodedUtf8 != null) return decodedUtf8;

  for (final charset in candidates) {
    if (_isLatin1(charset)) {
      return latin1.decode(bytes, allowInvalid: true);
    }
    if (_isAscii(charset)) {
      return ascii.decode(bytes, allowInvalid: true);
    }
  }

  if (candidates.isEmpty || candidates.any(_isUtf8)) {
    return latin1.decode(bytes, allowInvalid: true);
  }
  return utf8.decode(bytes, allowMalformed: true);
}

String? _tryUtf8(List<int> bytes) {
  try {
    return utf8.decode(bytes, allowMalformed: false);
  } on FormatException {
    return null;
  }
}

bool _isUtf8(String charset) {
  final normalized = charset.toLowerCase().replaceAll('_', '-');
  return normalized == 'utf-8' || normalized == 'utf8';
}

bool _isLatin1(String charset) {
  final normalized = charset.toLowerCase().replaceAll('_', '-');
  return normalized == 'iso-8859-1' ||
      normalized == 'iso8859-1' ||
      normalized == 'latin-1' ||
      normalized == 'latin1' ||
      normalized == 'windows-1252';
}

bool _isAscii(String charset) {
  final normalized = charset.toLowerCase().replaceAll('_', '-');
  return normalized == 'ascii' || normalized == 'us-ascii';
}

String? _charsetFromContentType(String? contentType) {
  if (contentType == null) return null;
  final match = RegExp(
    'charset\\s*=\\s*["\']?([a-zA-Z0-9._-]+)',
    caseSensitive: false,
  ).firstMatch(contentType);
  return match?.group(1);
}

String? _charsetFromHtml(List<int> bytes) {
  final prefix = latin1.decode(
    bytes.take(8192).toList(),
    allowInvalid: true,
  );
  final match = RegExp(
    '<meta[^>]+charset\\s*=\\s*["\']?\\s*([a-zA-Z0-9._-]+)',
    caseSensitive: false,
  ).firstMatch(prefix);
  return match?.group(1);
}
