import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// G4 (docs/39) — discovery agentd di jaringan lokal ala OpenCode
/// (mDNS-like, tapi zero-dependency): probe UDP broadcast
/// `TIKO-DISCOVER` → responder menjawab JSON non-sensitif
/// {service, name, version, api_port, host}.
///
/// Keamanan:
/// - **Opt-in**: hanya jalan bila `api.discovery: true` (default false).
/// - Payload hanya nama/versi/port API publik — tanpa token/rahasia.
/// - Responder hanya menjawab probe yang TEPAT bernilai magic string.
class DiscoveryResponder {
  DiscoveryResponder({
    required this.port,
    this.instanceName = 'tiko-agent',
    this.version = '',
    this.apiPort = 8787,
  });

  final int port;
  final String instanceName;
  final String version;
  final int apiPort;

  RawDatagramSocket? _socket;
  StreamSubscription<RawSocketEvent>? _sub;

  static const String magic = 'TIKO-DISCOVER-v1';

  bool get running => _socket != null;

  Future<void> start() async {
    if (_socket != null) return;
    RawDatagramSocket socket;
    try {
      socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
        reusePort: true,
      );
    } on SocketException {
      // reusePort tidak didukung semua platform (mis. Windows) —
      // fallback tanpa reusePort.
      socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
      );
    }
    socket.broadcastEnabled = true;
    _socket = socket;
    _sub = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = socket.receive();
      if (datagram == null) return;
      final message = utf8.decode(datagram.data, allowMalformed: true);
      if (message.trim() != magic) return; // fail-closed: hanya probe resmi
      final reply = jsonEncode({
        'service': 'tiko-agent',
        'name': instanceName,
        'version': version,
        'api_port': apiPort,
      });
      socket.send(
        utf8.encode(reply),
        datagram.address,
        datagram.port,
      );
    });
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    _socket?.close();
    _socket = null;
  }
}

class DiscoveredInstance {
  const DiscoveredInstance({
    required this.host,
    required this.name,
    required this.version,
    required this.apiPort,
  });

  final String host;
  final String name;
  final String version;
  final int apiPort;

  @override
  String toString() => '$host:$apiPort\t$name\t${version.isEmpty ? "-" : version}';
}

/// Klien probe: broadcast ke `<broadcast>:<port>` + loopback, kumpulkan
/// jawaban unik selama [timeout].
class DiscoveryClient {
  DiscoveryClient({this.port = 47819, this.timeout = const Duration(seconds: 2)});

  final int port;
  final Duration timeout;

  Future<List<DiscoveredInstance>> find() async {
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      0,
      reuseAddress: true,
    );
    socket.broadcastEnabled = true;
    final found = <String, DiscoveredInstance>{};
    try {
      final probe = utf8.encode(DiscoveryResponder.magic);
      final targets = <InternetAddress>[
        InternetAddress.loopbackIPv4,
        InternetAddress('255.255.255.255'),
      ];
      for (final t in targets) {
        socket.send(probe, t, port);
      }
      final deadline = DateTime.now().add(timeout);
      while (DateTime.now().isBefore(deadline)) {
        final datagram = socket.receive();
        if (datagram != null) {
          try {
            final decoded =
                jsonDecode(utf8.decode(datagram.data, allowMalformed: true));
            if (decoded is Map && decoded['service'] == 'tiko-agent') {
              final host = datagram.address.address;
              final instance = DiscoveredInstance(
                host: host,
                name: decoded['name']?.toString() ?? 'tiko-agent',
                version: decoded['version']?.toString() ?? '',
                apiPort:
                    decoded['api_port'] is int ? decoded['api_port'] as int : 0,
              );
              found['$host:${instance.apiPort}'] = instance;
            }
          } catch (_) {
            // best-effort — datagram asing diabaikan.
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    } finally {
      socket.close();
    }
    // Probe dikirim ke loopback + broadcast: satu responder fisik menjawab
    // dua kali (127.0.0.1 dan alamat LAN). Buang duplikat loopback bila
    // instance yang sama (nama+port) juga terlihat via alamat non-loopback.
    final all = found.values.toList();
    return all
        .where((e) => !_isLoopback(e.host) ||
            !all.any((o) =>
                o.name == e.name &&
                o.apiPort == e.apiPort &&
                !_isLoopback(o.host)))
        .toList();
  }

  static bool _isLoopback(String host) => host.startsWith('127.');
}
