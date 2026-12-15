// docs/81 — pesan mDNS: bangun response A + parse query, murni tanpa
// socket. Responder socket layer best-effort (gagal → lastError, daemon
// tetap hidup) dan tidak diuji di CI.
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// package:test tidak punya matcher "containsInOrder"; cek subsekuens byte
/// secara manual (urutan penting, elemen lain di antaranya diabaikan).
bool containsByteSequence(List<int> haystack, List<int> needle) {
  if (needle.isEmpty) return true;
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    var ok = true;
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return true;
  }
  return false;
}

Uint8List buildQuery(String qname, int qtype) {
  final out = BytesBuilder();
  out.add([0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0]); // ID, flags QR=0, QD=1
  for (final label in qname.split('.')) {
    out.addByte(label.length);
    out.add(label.codeUnits);
  }
  out.addByte(0);
  out.add([qtype >> 8, qtype & 0xff, 0, 1]);
  return out.toBytes();
}

void main() {
  group('buildAddressResponse', () {
    test('header response + AA, satu pertanyaan, jawaban per alamat IPv4',
        () {
      final packet = buildAddressResponse(
        hostname: 'tiko.local',
        addresses: [
          InternetAddress('192.168.1.10'),
          InternetAddress('127.0.0.1'),
        ],
      );
      final b = ByteData.sublistView(packet);
      final flags = b.getUint16(2);
      expect(flags & 0x8000, isNot(0)); // QR=1 (response)
      expect(flags & 0x0400, isNot(0)); // AA
      expect(b.getUint16(4), 1); // QDCOUNT
      expect(b.getUint16(6), 1); // ANCOUNT — loopback difilter, sisa 1
      // RDATA 192.168.1.10 harus ada di paket.
      expect(containsByteSequence(packet, <int>[0, 4, 192, 168, 1, 10]),
          isTrue);
      // Loopback tidak di-announce.
      expect(containsByteSequence(packet, <int>[0, 4, 127, 0, 0, 1]), isFalse);
    });

    test('tanpa alamat LAN → ANCOUNT 0 (tidak announce sampah)', () {
      final packet = buildAddressResponse(
        hostname: 'tiko.local',
        addresses: [InternetAddress('127.0.0.1')],
      );
      final b = ByteData.sublistView(packet);
      expect(b.getUint16(6), 0);
    });

    test('label hostname di-encode tanpa compression', () {
      final packet = buildAddressResponse(
        hostname: 'tiko.local',
        addresses: [InternetAddress('10.0.0.5')],
      );
      // 0x04 'tiko' 0x05 'local' 0x00 di awal section pertanyaan (offset 12).
      expect(packet.sublist(12, 24), [
        4, 0x74, 0x69, 0x6b, 0x6f, //
        5, 0x6c, 0x6f, 0x63, 0x61, 0x6c, //
        0,
      ]);
    });
  });

  group('parseFirstQuestion + shouldAnswerA', () {
    test('query A untuk tiko.local → jawab', () {
      final query = buildQuery('tiko.local', 1);
      expect(shouldAnswerA(query, 'tiko.local'), isTrue);
    });

    test('case-insensitive', () {
      expect(shouldAnswerA(buildQuery('TIKO.LOCAL', 1), 'tiko.local'), isTrue);
    });

    test('QTYPE ANY (255) dijawab; AAAA (28) dan PTR (12) tidak', () {
      expect(shouldAnswerA(buildQuery('tiko.local', 255), 'tiko.local'),
          isTrue);
      expect(shouldAnswerA(buildQuery('tiko.local', 28), 'tiko.local'),
          isFalse);
      expect(shouldAnswerA(buildQuery('tiko.local', 12), 'tiko.local'),
          isFalse);
    });

    test('hostname lain → tidak dijawab', () {
      expect(shouldAnswerA(buildQuery('router.local', 1), 'tiko.local'),
          isFalse);
    });

    test('paket response (QR=1) → bukan query, diabaikan', () {
      final query = buildQuery('tiko.local', 1);
      query[2] |= 0x80; // set QR
      expect(shouldAnswerA(query, 'tiko.local'), isFalse);
    });

    test('compression pointer di QNAME → null (fail-honest)', () {
      final data = Uint8List.fromList([
        0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, //
        0xc0, 0x0c, // pointer
        0, 1, 0, 1,
      ]);
      expect(parseFirstQuestion(data), isNull);
    });

    test('paket terlalu pendek → null', () {
      expect(parseFirstQuestion(Uint8List.fromList([0, 1, 2])), isNull);
    });
  });
}
