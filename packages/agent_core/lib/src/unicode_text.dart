final RegExp _unicodeTokenSeparator = RegExp(
  r'[^\p{L}\p{N}]+',
  unicode: true,
);

final RegExp _unicodeTokenSeparatorPreservingUnderscore = RegExp(
  r'[^\p{L}\p{N}_]+',
  unicode: true,
);

final RegExp _cjkRun = RegExp(
  '[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\uac00-\ud7af]+',
);

List<String> _expandCjkToken(String token) {
  if (!_cjkRun.hasMatch(token)) return [token];
  final out = <String>[];
  var start = 0;
  for (final match in _cjkRun.allMatches(token)) {
    if (match.start > start) {
      out.add(token.substring(start, match.start));
    }
    final run = match.group(0)!;
    if (run.length <= 2) {
      out.add(run);
    } else {
      for (var i = 0; i + 2 <= run.length; i++) {
        out.add(run.substring(i, i + 2));
      }
    }
    start = match.end;
  }
  if (start < token.length) out.add(token.substring(start));
  return out;
}

List<String> unicodeTokenList(
  String text, {
  bool cjkBigrams = false,
  int minLength = 1,
  bool preserveUnderscore = false,
}) {
  final tokens = <String>[];
  final separator = preserveUnderscore
      ? _unicodeTokenSeparatorPreservingUnderscore
      : _unicodeTokenSeparator;
  for (final token in text
      .toLowerCase()
      .split(separator)
      .where((token) => token.isNotEmpty)) {
    if (cjkBigrams) {
      tokens.addAll(_expandCjkToken(token));
    } else {
      tokens.add(token);
    }
  }
  if (minLength <= 1) return tokens;
  return tokens
      .where((token) => token.length >= minLength || _cjkRun.hasMatch(token))
      .toList();
}

Set<String> unicodeTokenSet(
  String text, {
  bool cjkBigrams = false,
  int minLength = 1,
  bool preserveUnderscore = false,
}) =>
    unicodeTokenList(
      text,
      cjkBigrams: cjkBigrams,
      minLength: minLength,
      preserveUnderscore: preserveUnderscore,
    ).toSet();
