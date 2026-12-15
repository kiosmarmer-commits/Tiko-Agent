/// mDNS responder minimal (docs/81, opsi C): announce + jawab query A untuk
/// hostname LAN (mis. `tiko.local`) sehingga perangkat lain di jaringan bisa
/// membuka dashboard via nama, bukan IP.
///
/// Prinsip:
/// - TANPA dependency baru: UDP multicast 224.0.0.251:5353 via
///   `RawDatagramSocket` (dart:io), RFC 6762 subset — hanya A record.
/// - Best-effort fail-honest: port terpakai (mis. avahi sudah jalan) atau
///   permission multicast ditolak → `start()` mengembalikan pesan error,
///   daemon tetap hidup; dashboard tetap bisa diakses via IP/hosts manual.
/// - Opt-in via config `api.mdns` + `api.mdns_hostname`.
/// - Logika pesan DNS dipisah sebagai fungsi murni agar test deterministik
///   tanpa socket sungguhan.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

const int mdnsPort = 5353;
final InternetAddress mdnsGroup = InternetAddress('224.0.0.251');

/// TTL record A (detik) — cukup pendek agar perubahan IP LAN cepat hilang.
const int mdnsRecordTtl = 120;

/// Kelas IN dengan bit cache-flush (record unique — RFC 6762 §10.2).
const int _classInFlush = 0x8001;

/// Bangun paket DNS response berisi satu pertanyaan + jawaban A untuk
/// setiap alamat. Murni (tanpa IO) agar test bisa memverifikasi byte.
Uint8List buildAddressResponse({
  required String hostname,
  required List<InternetAddress> addresses,
}) {
  final ip4 = addresses
      .where((a) => a.type == InternetAddressType.IPv4 && !a.isLoopback)
      .toList();
  final out = BytesBuilder();
  // Header: ID 0 (mDNS), flags QR=1 AA=1, QDCOUNT=1, ANCOUNT=len(ip4).
  final flags = 0x8400;
  out.add([
    0, 0,
    (flags >> 8) & 0xff, flags & 0xff,
    0, 1,
    (ip4.length >> 8) & 0xff, ip4.length & 0xff,
    0, 0,
    0, 0,
  ]);
  _addName(out, hostname);
  // Question: QTYPE A (1), QCLASS IN (1).
  out.add([0, 1, 0, 1]);
  for (final addr in ip4) {
    _addName(out, hostname);
    // TYPE=A(1), CLASS=IN+cache-flush, TTL, RDLENGTH=4, RDATA.
    out.add([0, 1, (_classInFlush >> 8) & 0xff, _classInFlush & 0xff]);
    out.add([
      (mdnsRecordTtl >> 24) & 0xff,
      (mdnsRecordTtl >> 16) & 0xff,
      (mdnsRecordTtl >> 8) & 0xff,
      mdnsRecordTtl & 0xff,
    ]);
    out.add([0, 4]);
    out.add(addr.rawAddress);
  }
  return out.toBytes();
}

/// Tulis nama DNS sebagai label panjang-byte (tanpa compression —
/// RFC 6762 §18.14 menganjurkan tanpa compression di record mDNS).
void _addName(BytesBuilder out, String hostname) {
  for (final label in hostname.split('.')) {
    if (label.isEmpty) continue;
    final bytes = label.codeUnits;
    out.addByte(bytes.length.clamp(1, 63));
    out.add(bytes);
  }
  out.addByte(0);
}

/// Parse pertanyaan pertama dari paket DNS query. Return null bila bukan
/// query, format aneh, atau memakai compression pointer pada QNAME
/// (praktis tidak terjadi untuk satu pertanyaan — fail-honest saja).
(String qname, int qtype)? parseFirstQuestion(Uint8List data) {
  if (data.length < 12) return null;
  final b = ByteData.sublistView(data);
  final flags = b.getUint16(2);
  final isQuery = (flags & 0x8000) == 0;
  final qdCount = b.getUint16(4);
  if (!isQuery || qdCount < 1) return null;
  var offset = 12;
  final labels = <String>[];
  while (offset < data.length) {
    final len = data[offset];
    if (len == 0) {
      offset += 1;
      break;
    }
    if (len & 0xc0 != 0) return null;
    if (offset + 1 + len > data.length) return null;
    labels.add(String.fromCharCodes(data.sublist(offset + 1, offset + 1 + len)));
    offset += 1 + len;
    if (labels.length > 8) return null;
  }
  if (labels.isEmpty || offset + 4 > data.length) return null;
  final qtype = b.getUint16(offset);
  return (labels.join('.'), qtype);
}

/// Apakah paket ini query A (atau ANY) untuk [hostname] yang harus
/// dijawab responder. QTYPE lain (AAAA, PTR, SRV, ...) diabaikan.
bool shouldAnswerA(Uint8List data, String hostname) {
  final question = parseFirstQuestion(data);
  if (question == null) return false;
  const answerable = {1, 255};
  return question.$1.toLowerCase() == hostname.toLowerCase() &&
      answerable.contains(question.$2);
}

/// Responder mDNS best-effort untuk satu hostname. Semua kegagalan socket
/// dilaporkan lewat [lastError] / return value — tidak pernah menjatuhkan
/// daemon.
class MdnsResponder {
  MdnsResponder({
    required this.hostname,
    required this.addressProvider,
    this.announceInterval = const Duration(seconds: 45),
  });

  /// Hostname yang di-announce (mis. `tiko.local`).
  final String hostname;

  /// Sumber alamat IP LAN (interface mesin); dipanggil ulang setiap
  /// announce + sebelum menjawab, jadi perubahan IP (DHCP) terikuti.
  final Future<List<InternetAddress>> Function() addressProvider;

  final Duration announceInterval;

  RawDatagramSocket? _socket;
  Timer? _timer;
  StreamSubscription<RawSocketEvent>? _subscription;

  /// Pesan kegagalan terakhir (null = sehat).
  String? lastError;

  /// Mulai responder. Return null bila sukses, atau pesan error jujur.
  Future<String?> start() async {
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        mdnsPort,
        reuseAddress: true,
        reusePort: true,
        ttl: 255,
      );
      socket.joinMulticast(mdnsGroup);
      _socket = socket;
      _subscription = socket.listen(_onEvent);
      await announce();
      _timer = Timer.periodic(announceInterval, (_) => announce());
      return null;
    } on Object catch (e) {
      lastError = 'mDNS gagal dimulai: $e';
      await stop();
      return lastError;
    }
  }

  /// Kirim announcement (unsolicited response) ke grup multicast.
  Future<void> announce() async {
    final socket = _socket;
    if (socket == null) return;
    try {
      final addresses = await addressProvider();
      final packet = buildAddressResponse(
        hostname: hostname,
        addresses: addresses,
      );
      socket.send(packet, mdnsGroup, mdnsPort);
    } on Object catch (e) {
      lastError = 'mDNS announce gagal: $e';
    }
  }

  void _onEvent(RawSocketEvent event) {
    final socket = _socket;
    if (socket == null || event != RawSocketEvent.read) return;
    final packet = socket.receive();
    if (packet == null) return;
    try {
      if (!shouldAnswerA(packet.data, hostname)) return;
      // Unicast response ke penanya (legitimate per RFC 6762 §18.12 saat
      // QU bit tidak diset; menerima query dari port non-5353 juga aman).
      addressProvider().then((addresses) {
        if (addresses.isEmpty) return;
        final response = buildAddressResponse(
          hostname: hostname,
          addresses: addresses,
        );
        socket.send(response, packet.address, packet.port);
      }).catchError((Object _) {});
    } on Object catch (e) {
      lastError = 'mDNS query gagal diproses: $e';
    }
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    await _subscription?.cancel();
    _subscription = null;
    _socket?.close();
    _socket = null;
  }
}

/// Daftar alamat IPv4 non-loopback dari interface mesin (helper dipakai
/// agentd; best-effort — gagal → kosong, responder pun tak perlu jalan).
Future<List<InternetAddress>> lanIpAddresses() async {
  final interfaces = await NetworkInterface.list();
  return [
    for (final itf in interfaces)
      for (final addr in itf.addresses)
        if (!addr.isLoopback && addr.type == InternetAddressType.IPv4) addr,
  ];
}
