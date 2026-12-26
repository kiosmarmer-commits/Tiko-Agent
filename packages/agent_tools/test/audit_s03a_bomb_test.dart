import 'dart:convert';

import 'package:agent_tools/src/archive_tool.dart';
import 'package:archive/archive.dart';
import 'package:test/test.dart';

// Tiap vektor berisi 200000 byte nol yang dikompresi.
const vectors = {
  '.bz2': 'QlpoOTFBWSZTWd4aBzoAAYhEAMAAAAQACCAAMMwFKaYIWxCF4u5IpwoSG8NA50A=',
  '.xz': '/Td6WFoAAATm1rRGAgAhARAAAACocI6G4w0/AGFdAABv/f//o7f/Rz5IFXI5YVG4kijmo4YH+e7kHoLTL8U6PAFLsX7JiopNL6MN2X+m44wjEVPgWRjFdYrid/i2lH8MasDedElk4ulcU7IE2PdEDKtfDW1G6eXDdoi3fz/n8wAAAAAADY68/QHGh3cAAX3AmgwAAL3aG0axxGf7AgAAAAAEWVo=',
  '.lzma': 'XQAAEABADQMAAAAAAAAAb/3//6O3/0c+SBVyOWFRuJIo5qOGB/nu5B6C0y/FOjwBS7F+yYqKTS+jDdl/puOMIxFT4FkYxXWK4nf4tpR/DGrA3nRJZOLpXFOyBNj3RAyrXw1tRunlw3aIt38/7ibP///6PwAA',
  '.gz': 'H4sIAAAAAAACA+3BMQEAAADCoPVPbQZ/oAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACA1wB7WOBcQA0DAA==',
};

void main() {
  for (final entry in vectors.entries) {
    test('${entry.key}: utuh di bawah batas, ditolak di atas batas', () {
      final bytes = base64.decode(entry.value);
      expect(decodeBounded(entry.key, bytes, 200000).length, 200000);
      expect(
        () => decodeBounded(entry.key, bytes, 1024),
        throwsA(isA<FormatException>()),
      );
    });
  }

  test('.lzma dengan kamus raksasa ditolak', () {
    final bytes = base64.decode(vectors['.lzma']!)..setRange(1, 5, [0, 0, 0, 255]);
    expect(
      () => decodeBounded('.lzma', bytes, 1024),
      throwsA(isA<FormatException>()),
    );
  });

  test('zip dengan ukuran palsu tidak menghasilkan lebih dari yang tertulis', () {
    final data = List<int>.filled(100000, 0);
    final zip = List<int>.of(
      ZipEncoder().encode(Archive()..addFile(ArchiveFile('a', data.length, data))),
    );
    for (var i = 0; i + 30 < zip.length; i++) {
      if (zip[i] != 0x50 || zip[i + 1] != 0x4B) continue;
      final at = zip[i + 2] == 3 && zip[i + 3] == 4
          ? i + 22
          : zip[i + 2] == 1 && zip[i + 3] == 2
              ? i + 24
              : -1;
      if (at >= 0) zip.setRange(at, at + 4, [10, 0, 0, 0]);
    }
    var length = 0;
    try {
      length = ZipDecoder().decodeBytes(zip).files.first.content.length;
    } on Object catch (_) {
      // Menolak seluruhnya juga aman.
    }
    expect(length, lessThanOrEqualTo(10));
  });

  test('symlink zip berukuran besar ditolak sebelum didekompresi', () {
    final record = List<int>.filled(46, 0)
      ..setRange(0, 4, [0x50, 0x4B, 1, 2])
      ..[5] = 3
      ..setRange(24, 28, [0, 0, 0, 1])
      ..setRange(38, 42, [0, 0, 0xFF, 0xA1]);
    expect(() => checkZipSymlinks(record), throwsA(isA<FormatException>()));
    record.setRange(24, 28, [20, 0, 0, 0]);
    checkZipSymlinks(record);
  });
}
