import 'dart:convert';
import 'dart:io';

/// Pure-Dart port algoritma BPE tiktoken (openai/tiktoken, MIT — docs/99):
/// split per regex encoding → BPE merge berulang berdasar rank terendah.
/// Semua pemakaian token di agent_core (compactor, budget, baseline,
/// breakdown) diarahkan ke [TokenCounter] — BPE aktif bila file vocab
/// dimuat, fallback heuristik `chars ~/ 4` bila tidak (fail-open, jujur).
class TiktokenEncoding {
  TiktokenEncoding._(this._ranks, this._pattern, this._specialTokens);

  /// Rank per token. Key = latin1 dari byte token (pola tiktoken:
  /// file vocab berisi base64 token + rank per baris).
  final Map<String, int> _ranks;
  final RegExp? _pattern;
  final Map<String, int> _specialTokens;

  static final Map<String, TiktokenEncoding> _cache = {};

  /// Muat vocab format `.tiktoken` (base64 token + spasi + rank per baris).
  /// Return null bila file tidak ada/parse gagal — pemanggil memutuskan
  /// fallback (TokenCounter tetap heuristik).
  static TiktokenEncoding? loadFromFile(
    String path, {
    RegExp? pattern,
    Map<String, int> specialTokens = const {},
  }) {
    final cached = _cache[path];
    if (cached != null) return cached;
    try {
      final file = File(path);
      if (!file.existsSync()) return null;
      final ranks = <String, int>{};
      for (final line in file.readAsLinesSync()) {
        if (line.isEmpty) continue;
        final sp = line.indexOf(' ');
        if (sp <= 0) continue;
        final bytes = base64.decode(line.substring(0, sp));
        final rank = int.tryParse(line.substring(sp + 1).trim());
        if (rank == null) continue;
        ranks[String.fromCharCodes(bytes)] = rank;
      }
      if (ranks.isEmpty) return null;
      final enc = TiktokenEncoding._(ranks, pattern, specialTokens);
      _cache[path] = enc;
      return enc;
    } catch (_) {
      // best-effort — vocab korup tidak boleh menjatuhkan runtime
      return null;
    }
  }

  /// Encoding bawaan: cl100k_base (GPT-4/4o; aproksimasi wajar untuk
  /// keluarga model modern). Pola split + special tokens standar tiktoken.
  static TiktokenEncoding? cl100kBase(String path) {
    final pattern = RegExp(
      // Kontraksi dikasenkan manual — Dart RegExp tidak mendukung
      // flag scoped `(?i:...)` dari pola asli tiktoken.
      r"'[sS]|'[tT]|'[rR][eE]|'[vV][eE]|'[mM]|'[lL][lL]|'[dD]|"
      r"[^\r\n\p{L}\p{N}]?\p{L}+|\p{N}{1,3}|"
      r" ?[^\s\p{L}\p{N}]+[\r\n]*|\s*[\r\n]+|\s+(?!\S)|\s+",
      unicode: true,
    );
    return loadFromFile(
      path,
      pattern: pattern,
      specialTokens: const {
        '<|endoftext|>': 100257,
        '<|fim_prefix|>': 100258,
        '<|fim_middle|>': 100259,
        '<|fim_suffix|>': 100260,
        '<|endofprompt|>': 100276,
      },
    );
  }

  /// Encode satu string → daftar id token (khusus test/verifikasi).
  /// Special token dipotong lebih dulu (tidak lolos regex split).
  List<int> encode(String text) {
    final out = <int>[];
    for (final segment in _splitSpecial(text)) {
      if (_specialTokens.containsKey(segment)) {
        out.add(_specialTokens[segment]!);
        continue;
      }
      for (final piece in _split(segment)) {
        out.addAll(_encodeBytes(utf8.encode(piece)));
      }
    }
    return out;
  }

  /// Pecah teks pada kemunculan special token (substring utuh).
  List<String> _splitSpecial(String text) {
    if (_specialTokens.isEmpty) return [text];
    final segments = <String>[];
    var buf = StringBuffer();
    for (var i = 0; i < text.length;) {
      var matched = false;
      for (final token in _specialTokens.keys) {
        if (text.startsWith(token, i)) {
          if (buf.isNotEmpty) segments.add(buf.toString());
          buf = StringBuffer();
          segments.add(token);
          i += token.length;
          matched = true;
          break;
        }
      }
      if (!matched) {
        buf.write(text[i]);
        i++;
      }
    }
    if (buf.isNotEmpty) segments.add(buf.toString());
    return segments;
  }

  /// Jumlah token — jalur utama pemakaian (tidak materialisasi id string).
  int count(String text) => encode(text).length;

  List<String> _split(String text) {
    final pattern = _pattern;
    if (pattern == null) return [text];
    final pieces = <String>[];
    var last = 0;
    for (final m in pattern.allMatches(text)) {
      if (m.start > last) pieces.add(text.substring(last, m.start));
      pieces.add(m.group(0)!);
      last = m.end;
    }
    if (last < text.length) pieces.add(text.substring(last));
    return pieces;
  }

  /// BPE inti: berulang kali merge pasangan byte dengan rank gabungan
  /// terendah (algoritma referensi tiktoken). Semua 256 byte tunggal
  /// selalu ada di vocab BPE OpenAI — byte tanpa rank dihitung 1 token
  /// agar count tidak pernah meledak.
  List<int> _encodeBytes(List<int> bytes) {
    if (bytes.isEmpty) return const [];
    var parts = <List<int>>[for (final b in bytes) [b]];
    while (parts.length > 1) {
      var minRank = -1;
      var minIdx = -1;
      for (var i = 0; i < parts.length - 1; i++) {
        final merged = parts[i] + parts[i + 1];
        final rank = _ranks[String.fromCharCodes(merged)];
        if (rank != null && (minRank < 0 || rank < minRank)) {
          minRank = rank;
          minIdx = i;
        }
      }
      if (minIdx < 0) break;
      parts = [
        ...parts.sublist(0, minIdx),
        parts[minIdx] + parts[minIdx + 1],
        ...parts.sublist(minIdx + 2),
      ];
    }
    return [
      for (final part in parts)
        _ranks[String.fromCharCodes(part)] ?? 0,
    ];
  }
}

/// Facade penghitungan token untuk seluruh runtime. Default heuristik
/// `chars ~/ 4` (konvensi lama repo); bila [configure] dipanggil dengan
/// encoding BPE, semua titik pemakaian otomatis memakai hitungan presisi.
abstract final class TokenCounter {
  static TiktokenEncoding? _encoding;

  /// Status wiring untuk doctor/logs — jujur: false = masih heuristik.
  static bool get bpeActive => _encoding != null;

  /// Sumber encoding aktif (path vocab) untuk laporan doctor.
  static String? get source => _source;
  static String? _source;

  static void configure(TiktokenEncoding? encoding, {String? source}) {
    _encoding = encoding;
    _source = encoding == null ? null : (source ?? 'inline');
  }

  /// Hitung token teks. Bila BPE aktif → presisi; bila tidak → heuristik
  /// `chars ~/ 4` (konvensi repo, dilaporkan jujur di docs/99).
  static int count(String text) {
    final enc = _encoding;
    if (enc != null) return enc.count(text);
    return text.length ~/ 4;
  }

  /// Muat vocab dari file eksplisit (env `TIKO_TOKENIZER_FILE` atau
  /// `data/tokenizer/cl100k_base.tiktoken`). Return true bila BPE aktif.
  static Future<bool> tryLoad(String path) async {
    try {
      final enc = TiktokenEncoding.cl100kBase(path);
      if (enc == null) return false;
      configure(enc, source: path);
      return true;
    } catch (_) {
      // best-effort — tokenizer tidak boleh menjatuhkan runtime
      return false;
    }
  }
}
