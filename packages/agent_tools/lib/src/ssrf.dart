import 'dart:async';

import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// SSRF protection helpers (AGD-04 §7, AGD-07 C-08).
/// Host di [trustedHosts] (dipilih pengguna) dipakai apa adanya; host lain hanya
/// lewat koneksi yang IP-nya sudah diperiksa, termasuk setiap redirect.
class GuardedClient extends http.BaseClient {
  GuardedClient({
    this.trustedHosts = const {},
    this.followRedirects = true,
    SsrfGuard? guard,
  }) : guard = guard ?? SsrfGuard();

  final Set<String> trustedHosts;
  final bool followRedirects;
  final SsrfGuard guard;
  late final http.Client _plain = http.Client();
  late final http.Client _pinned = IOClient(
    guard.pinnedHttpClient()..findProxy = ((_) => 'DIRECT'),
  );

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (!followRedirects) request.followRedirects = false;
    final trusted = trustedHosts.contains(request.url.host);
    return (trusted ? _plain : _pinned).send(request);
  }

  @override
  void close() {
    _plain.close();
    _pinned.close();
  }
}

class SsrfGuard {
  SsrfGuard({
    this.maxRedirects = 3,
    this.maxBytes = 2 * 1024 * 1024,
    this.allowedSchemes = const ['http', 'https'],
    this.timeout = const Duration(seconds: 20),
    Future<List<InternetAddress>> Function(String host)? resolver,
  }) : _resolver = resolver;

  final int maxRedirects;
  final int maxBytes;
  final List<String> allowedSchemes;
  final Duration timeout;

  /// Resolver DNS yang dapat di-inject (dipakai test agar deterministik
  /// tanpa jaringan); null berarti [InternetAddress.lookup] biasa.
  final Future<List<InternetAddress>> Function(String host)? _resolver;

  Future<List<InternetAddress>> _lookup(String host) {
    final injected = _resolver;
    if (injected != null) return injected(host);
    return InternetAddress.lookup(host);
  }

  /// Returns null if URL is safe to fetch, otherwise an error message.
  Future<String?> checkUrl(String url) async {
    Uri uri;
    try {
      uri = Uri.parse(url);
    } catch (_) {
      return 'URL tidak valid';
    }
    if (!allowedSchemes.contains(uri.scheme.toLowerCase())) {
      return 'Skema tidak diizinkan: ${uri.scheme}';
    }
    if (uri.host.isEmpty) return 'Host kosong';

    // Block obvious local hostnames before DNS.
    final host = uri.host.toLowerCase();
    if (_blockedHostnames.contains(host)) {
      return 'Host diblokir (loopback/metadata): $host';
    }

    // Resolve DNS and check every address.
    List<InternetAddress> addrs;
    try {
      addrs = await _lookup(host).timeout(const Duration(seconds: 5));
    } catch (e) {
      return 'Gagal resolve DNS: $e';
    }
    if (addrs.isEmpty) return 'DNS tidak mengembalikan alamat';

    for (final addr in addrs) {
      if (isPrivateOrReserved(addr)) {
        return 'IP privat/reserved diblokir: ${addr.address}';
      }
    }
    return null;
  }

  /// Builds an [HttpClient] that re-resolves DNS at connect time and only
  /// connects to validated public addresses. This closes the TOCTOU gap
  /// between [checkUrl] and the actual TCP connect (DNS rebinding): a
  /// hostname that flips to a private address after validation is refused
  /// before any request bytes are sent.
  HttpClient pinnedHttpClient() {
    final client = HttpClient()..connectionTimeout = timeout;
    client.connectionFactory = (url, proxyHost, proxyPort) async {
      final Future<Socket> socketFuture;
      if (proxyHost == null) {
        socketFuture = _pinnedConnect(url.host, url.port, url);
      } else {
        // Operator-configured proxy may legitimately be local; connect
        // directly to it without pinning.
        final port = proxyPort ?? (url.scheme == 'https' ? 443 : 80);
        socketFuture = _plainConnect(proxyHost, port, url);
      }
      // Error bisa muncul sebelum HttpClient memasang pendengarnya.
      socketFuture.ignore();
      return ConnectionTask.fromSocket(socketFuture, () {
        unawaited(
          socketFuture
              .then<void>((s) => s.destroy())
              .catchError((Object _) {}),
        );
      });
    };
    return client;
  }

  /// Resolves [host] at connect time, validates every address, then
  /// connects to the first validated address (no second DNS lookup).
  Future<Socket> _pinnedConnect(String host, int port, Uri url) async {
    final addresses = await _lookup(host)
        .timeout(const Duration(seconds: 5));
    if (addresses.isEmpty) {
      throw const SocketException('DNS tidak mengembalikan alamat');
    }
    for (final addr in addresses) {
      if (isPrivateOrReserved(addr)) {
        throw SocketException(
          'IP privat/reserved diblokir: ${addr.address}',
        );
      }
    }
    final socket = await Socket.connect(
      addresses.first,
      port,
      timeout: const Duration(seconds: 10),
    );
    if (url.scheme == 'https') {
      return SecureSocket.secure(socket, host: url.host);
    }
    return socket;
  }

  Future<Socket> _plainConnect(String host, int port, Uri url) async {
    final socket = await Socket.connect(
      host,
      port,
      timeout: const Duration(seconds: 10),
    );
    if (url.scheme == 'https') {
      return SecureSocket.secure(socket, host: url.host);
    }
    return socket;
  }

  static const _blockedHostnames = {
    'localhost',
    'localhost.localdomain',
    'metadata.google.internal',
    'metadata',
    '0.0.0.0',
  };

  /// True if the address is private, loopback, link-local, or reserved.
  static bool isPrivateOrReserved(InternetAddress addr) {
    if (addr.isLoopback || addr.isLinkLocal) return true;
    final bytes = addr.rawAddress;
    if (addr.type == InternetAddressType.IPv4 && bytes.length == 4) {
      return _isPrivateIPv4(bytes);
    }
    if (addr.type == InternetAddressType.IPv6 && bytes.length == 16) {
      // :: (unspecified) dan ::1 di luar isLoopback bila flag host berbeda.
      if (bytes.every((b) => b == 0)) return true;
      // fc00::/7 unique local
      if ((bytes[0] & 0xfe) == 0xfc) return true;
      // fe80::/10 link-local sudah ditangani isLinkLocal, tapi jaga
      // secara eksplisit untuk host yang tidak mengeset flag.
      if (bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80) return true;
      // IPv4-mapped ::ffff:0:0/96 — ekstrak IPv4-nya dan cek ulang agar
      // AAAA ::ffff:127.0.0.1 / ::ffff:169.254.169.254 tidak menembus guard
      // di stack dual-stack.
      final mapped = bytes[0] == 0 &&
          bytes[1] == 0 &&
          bytes[2] == 0 &&
          bytes[3] == 0 &&
          bytes[4] == 0 &&
          bytes[5] == 0 &&
          bytes[6] == 0 &&
          bytes[7] == 0 &&
          bytes[8] == 0 &&
          bytes[9] == 0 &&
          bytes[10] == 0xff &&
          bytes[11] == 0xff;
      if (mapped) return _isPrivateIPv4(bytes.sublist(12));
      // NAT64 well-known prefix 64:ff9b::/96 — IPv4 literal di 96 bit akhir.
      // Catatan: '64:ff9b::' = bytes 00 64 ff 9b (grup pertama 0x0064).
      final nat64 = bytes[0] == 0x00 &&
          bytes[1] == 0x64 &&
          bytes[2] == 0xff &&
          bytes[3] == 0x9b &&
          bytes.sublist(4, 12).every((b) => b == 0);
      if (nat64) return _isPrivateIPv4(bytes.sublist(12));
      // Teredo 2001::/32 tidak diblokir penuh; client-addr terembedding
      // sudah jarang dipakai untuk metadata endpoint dan obfuscation XOR.
    }
    return false;
  }

  static bool _isPrivateIPv4(List<int> bytes) {
    if (bytes.length != 4) return false;
    final a = bytes[0], b = bytes[1], c = bytes[2];
    // 10.0.0.0/8
    if (a == 10) return true;
    // 172.16.0.0/12
    if (a == 172 && b >= 16 && b <= 31) return true;
    // 192.168.0.0/16
    if (a == 192 && b == 168) return true;
    // 169.254.0.0/16 link-local / cloud metadata
    if (a == 169 && b == 254) return true;
    // 127.0.0.0/8
    if (a == 127) return true;
    // 0.0.0.0/8
    if (a == 0) return true;
    // 100.64.0.0/10 CGNAT
    if (a == 100 && b >= 64 && b <= 127) return true;
    // 192.0.0.0/24 (IETF protocol assignments)
    if (a == 192 && b == 0 && c == 0) return true;
    // 198.18.0.0/15 (benchmark)
    if (a == 198 && (b == 18 || b == 19)) return true;
    // 224.0.0.0/4 multicast
    if (a >= 224 && a <= 239) return true;
    // 240.0.0.0/4 reserved + broadcast
    if (a >= 240) return true;
    return false;
  }
}
