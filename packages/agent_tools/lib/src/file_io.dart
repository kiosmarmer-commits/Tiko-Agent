import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

class FileLinePage {
  const FileLinePage({
    required this.lines,
    required this.totalLines,
    required this.offset,
    this.totalKnown = true,
    this.hasMore = false,
  });

  final List<String> lines;
  final int totalLines;
  final int offset;
  final bool totalKnown;
  final bool hasMore;

  int get end => offset + lines.length;
}

class FileTextIO {
  static const int defaultMaxLineChars = 64 * 1024;

  static Stream<String> lines(
    File file, {
    int maxLineChars = defaultMaxLineChars,
  }) async* {
    if (maxLineChars < 1) {
      throw ArgumentError.value(maxLineChars, 'maxLineChars');
    }
    final buffer = StringBuffer();
    var length = 0;
    var overflow = false;
    var sawInput = false;
    var lastWasNewline = false;
    await for (final chunk in file.openRead().transform(utf8.decoder)) {
      for (final codeUnit in chunk.codeUnits) {
        if (codeUnit == 10) {
          if (overflow) {
            throw FormatException('Baris melebihi $maxLineChars karakter');
          }
          var line = buffer.toString();
          if (line.endsWith('\r')) {
            line = line.substring(0, line.length - 1);
          }
          yield line;
          buffer.clear();
          length = 0;
          overflow = false;
          sawInput = true;
          lastWasNewline = true;
          continue;
        }
        sawInput = true;
        lastWasNewline = false;
        if (overflow) continue;
        if (length >= maxLineChars) {
          overflow = true;
          buffer.clear();
          length = 0;
          continue;
        }
        buffer.writeCharCode(codeUnit);
        length++;
      }
    }
    if (overflow) {
      throw FormatException('Baris melebihi $maxLineChars karakter');
    }
    if (sawInput && !lastWasNewline) {
      var line = buffer.toString();
      if (line.endsWith('\r')) {
        line = line.substring(0, line.length - 1);
      }
      yield line;
    }
  }

  static StreamIterator<String> lineIterator(
    File file, {
    int maxLineChars = defaultMaxLineChars,
  }) => StreamIterator(lines(file, maxLineChars: maxLineChars));

  static Future<FileLinePage> readLinePage(
    File file, {
    int offset = 0,
    int limit = 500,
    int maxLineChars = defaultMaxLineChars,
    bool exactTotal = true,
  }) async {
    if (offset < 0) throw ArgumentError.value(offset, 'offset');
    if (limit < 0) throw ArgumentError.value(limit, 'limit');
    final selected = <String>[];
    var total = 0;
    var stoppedEarly = false;
    await for (final line in lines(file, maxLineChars: maxLineChars)) {
      if (!exactTotal && total >= offset && selected.length >= limit) {
        stoppedEarly = true;
        total++;
        break;
      }
      if (total >= offset && selected.length < limit) selected.add(line);
      total++;
    }
    final reachedEnd = !stoppedEarly;
    final totalKnown = exactTotal || reachedEnd;
    return FileLinePage(
      lines: selected,
      totalLines: total,
      offset: offset,
      totalKnown: totalKnown,
      hasMore: stoppedEarly || total > offset + selected.length,
    );
  }

  static Future<int> countLines(File file) async {
    var count = 0;
    await for (final _ in lines(file)) {
      count++;
    }
    return count;
  }

  static Future<List<int>> readBytesPrefix(File file, int maxBytes) async {
    if (maxBytes <= 0) return <int>[];
    final raf = await file.open();
    try {
      final builder = BytesBuilder(copy: false);
      const chunkSize = 64 * 1024;
      while (builder.length < maxBytes) {
        final remaining = maxBytes - builder.length;
        final chunk = await raf.read(
          remaining > chunkSize ? chunkSize : remaining,
        );
        if (chunk.isEmpty) break;
        builder.add(chunk);
      }
      return builder.takeBytes();
    } finally {
      await raf.close();
    }
  }

  static Future<String> readPrefix(
    File file,
    int maxBytes, {
    bool allowMalformed = false,
  }) async {
    final bytes = await readBytesPrefix(file, maxBytes);
    return utf8.decode(bytes, allowMalformed: allowMalformed);
  }

  static Future<bool> isBinary(File file, {int probeBytes = 1024}) async {
    final bytes = await readBytesPrefix(file, probeBytes);
    return bytes.contains(0);
  }

  static Future<String> hashFile(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  static Future<List<String>?> readLinesBounded(
    File file, {
    int maxBytes = 2 * 1024 * 1024,
    int maxLines = 20000,
  }) async {
    if (maxBytes < 0 || maxLines < 0) {
      throw ArgumentError('Batas file dan baris tidak boleh negatif');
    }
    if (await file.length() > maxBytes) return null;
    final result = <String>[];
    await for (final line in lines(file)) {
      if (result.length >= maxLines) return null;
      result.add(line);
    }
    return result;
  }
}
