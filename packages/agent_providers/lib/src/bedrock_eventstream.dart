import 'dart:convert';
import 'dart:typed_data';

/// Decoder AWS eventstream (biner) untuk Bedrock `converse-stream`.
///
/// Format frame (AWS Event Stream Encoding):
/// prelude (total_len:u32 + headers_len:u32 + prelude_crc:u32) + headers +
/// payload + message_crc:u32. Semua big-endian. CRC32 (IEEE 802.3, sama
/// seperti yang dipakai AWS) dihitung dari awal frame sampai sebelum CRC.
///
/// Hasil decode: map berisi `event-type` / `message-type` / `exception-type`
/// (dari header, bila ada) dan `payload` (JSON ter-decode, `{}` bila kosong),
/// atau `error` bila frame korup (CRC mismatch / format tidak valid).
Stream<Map<String, dynamic>> decodeBedrockEventStream(
  Stream<List<int>> input,
) async* {
  var pending = <int>[];
  await for (final chunk in input) {
    pending.addAll(chunk);
    while (true) {
      if (pending.length < 12) break;
      final prelude = Uint8List.fromList(pending.sublist(0, 12));
      final preludeData = ByteData.sublistView(prelude);
      final totalLen = preludeData.getUint32(0);
      final headersLen = preludeData.getUint32(4);
      final preludeCrc = preludeData.getUint32(8);
      if (totalLen < 16 || pending.length < totalLen) break;
      final frame = Uint8List.fromList(pending.sublist(0, totalLen));
      pending = pending.sublist(totalLen);

      // Spesifikasi AWS eventstream: prelude CRC dihitung atas 8 byte
      // pertama prelude (total_len + headers_len), tidak termasuk field
      // prelude_crc itu sendiri.
      if (crc32(frame.sublist(0, 8)) != preludeCrc) {
        yield {'error': 'eventstream: prelude crc mismatch'};
        continue;
      }
      final messageCrc =
          ByteData.sublistView(frame).getUint32(totalLen - 4);
      if (crc32(frame.sublist(0, totalLen - 4)) != messageCrc) {
        yield {'error': 'eventstream: message crc mismatch'};
        continue;
      }

      final headersEnd = 12 + headersLen;
      if (headersEnd > totalLen - 4) {
        yield {'error': 'eventstream: header melebihi frame'};
        continue;
      }
      final headers = _parseHeaders(frame.sublist(12, headersEnd));
      final payloadBytes = frame.sublist(headersEnd, totalLen - 4);
      Map<String, dynamic> payload;
      if (payloadBytes.isEmpty) {
        payload = const <String, dynamic>{};
      } else {
        try {
          final decoded = jsonDecode(utf8.decode(payloadBytes));
          payload =
              decoded is Map<String, dynamic> ? decoded : {'value': decoded};
        } catch (_) {
          payload = {'raw': utf8.decode(payloadBytes, allowMalformed: true)};
        }
      }
      yield {
        ...headers,
        'payload': payload,
      };
    }
  }
}

/// Encoder satu frame eventstream AWS (kebalikan decoder di atas) untuk
/// `invoke-with-response-stream` (uji) dan `invoke-with-bidirectional-stream`
/// (klien kirim event). Header didukung: bool (tipe 0/1), int (tipe 4,
/// Int32 BE), dan selain itu dikirim sebagai string (tipe 7, len u16 BE).
/// Payload di-encode JSON UTF-8; bila [payload] null frame tanpa payload.
/// Struktur frame identik dengan yang diverifikasi decoder: prelude CRC atas
/// 8 byte pertama, message CRC atas seluruh frame minus 4 byte terakhir.
List<int> encodeBedrockEventStreamFrame({
  Map<String, Object?> headers = const {},
  Object? payload,
}) {
  final headerBytes = <int>[];
  for (final e in headers.entries) {
    final name = utf8.encode(e.key);
    headerBytes.add(name.length);
    headerBytes.addAll(name);
    final value = e.value;
    switch (value) {
      case true:
        headerBytes.add(0);
      case false:
        headerBytes.add(1);
      case final int v:
        headerBytes.add(4);
        final bd = ByteData(4)..setInt32(0, v);
        headerBytes.addAll(bd.buffer.asUint8List());
      default:
        final raw = utf8.encode(value.toString());
        headerBytes.add(7);
        headerBytes.add((raw.length >> 8) & 0xFF);
        headerBytes.add(raw.length & 0xFF);
        headerBytes.addAll(raw);
    }
  }
  final payloadBytes = payload == null
      ? const <int>[]
      : utf8.encode(payload is String ? payload : jsonEncode(payload));
  final totalLen = 12 + headerBytes.length + payloadBytes.length + 4;
  final prelude = ByteData(12)
    ..setUint32(0, totalLen)
    ..setUint32(4, headerBytes.length);
  prelude.setUint32(8, crc32(prelude.buffer.asUint8List().sublist(0, 8)));
  final frame = <int>[
    ...prelude.buffer.asUint8List(),
    ...headerBytes,
    ...payloadBytes,
  ];
  final crc = ByteData(4)..setUint32(0, crc32(frame));
  frame.addAll(crc.buffer.asUint8List());
  return frame;
}

/// Header eventstream: name_len:u8 + name + value_type:u8 + value.
/// Tipe yang dipakai Bedrock: 0 true, 1 false, 2 byte, 3 short, 4 int,
/// 5 long, 6 bytearray (len:u16), 7 string (len:u16), 8 timestamp (i64).
Map<String, dynamic> _parseHeaders(Uint8List bytes) {
  final out = <String, dynamic>{};
  final bd = ByteData.sublistView(bytes);
  var off = 0;
  String readString(int len) {
    final s = utf8.decode(bytes.sublist(off, off + len), allowMalformed: true);
    off += len;
    return s;
  }

  while (off + 1 < bytes.length) {
    final nameLen = bytes[off];
    off += 1;
    if (off + nameLen + 1 > bytes.length) break;
    final name = readString(nameLen);
    final valueType = bytes[off];
    off += 1;
    switch (valueType) {
      case 0:
        out[name] = true;
      case 1:
        out[name] = false;
      case 2:
        if (off + 1 > bytes.length) return out;
        out[name] = bytes[off];
        off += 1;
      case 3:
        if (off + 2 > bytes.length) return out;
        out[name] = bd.getInt16(off);
        off += 2;
      case 4:
        if (off + 4 > bytes.length) return out;
        out[name] = bd.getInt32(off);
        off += 4;
      case 5:
      case 8:
        if (off + 8 > bytes.length) return out;
        out[name] = bd.getInt64(off);
        off += 8;
      case 6:
      case 7:
        if (off + 2 > bytes.length) return out;
        final len = bd.getUint16(off);
        off += 2;
        if (off + len > bytes.length) return out;
        final raw = bytes.sublist(off, off + len);
        off += len;
        out[name] =
            valueType == 7 ? utf8.decode(raw, allowMalformed: true) : raw;
      default:
        return out;
    }
  }
  return out;
}

final Uint32List _crc32Table = _buildCrc32Table();

Uint32List _buildCrc32Table() {
  final table = Uint32List(256);
  for (var i = 0; i < 256; i++) {
    var c = i;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) == 1 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1);
    }
    table[i] = c;
  }
  return table;
}

/// CRC-32 IEEE (yang sama dipakai AWS eventstream).
int crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final b in bytes) {
    crc = _crc32Table[(crc ^ b) & 0xFF] ^ (crc >> 8);
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}
