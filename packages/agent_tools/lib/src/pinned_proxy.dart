import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'ssrf.dart';

/// Proxy loopback untuk Chromium. DNS di-resolve sekali, diperiksa, lalu
/// koneksi dibuat ke IP itu juga, sehingga DNS rebinding tidak berlaku.
class PinnedProxy {
  PinnedProxy({
    Future<List<InternetAddress>> Function(String host)? resolver,
    this.isBlocked = SsrfGuard.isPrivateOrReserved,
  }) : _resolve = resolver ?? ((String host) => InternetAddress.lookup(host));

  final Future<List<InternetAddress>> Function(String host) _resolve;
  final bool Function(InternetAddress address) isBlocked;
  final _sockets = <Socket>{};
  ServerSocket? _server;

  Future<int> start() async {
    final running = _server;
    if (running != null) return running.port;
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen(_handle);
    return server.port;
  }

  Future<void> close() async {
    await _server?.close();
    _server = null;
    for (final socket in _sockets.toList()) {
      socket.destroy();
    }
    _sockets.clear();
  }

  void _track(Socket socket) {
    _sockets.add(socket);
    unawaited(
      socket.done
          .then<void>((_) {})
          .catchError((Object _) {})
          .whenComplete(() => _sockets.remove(socket)),
    );
  }

  void _handle(Socket client) {
    _track(client);
    final buffer = <int>[];
    Socket? upstream;
    late final StreamSubscription<List<int>> sub;
    sub = client.listen(
      (data) async {
        final open = upstream;
        if (open != null) {
          open.add(data);
          return;
        }
        buffer.addAll(data);
        final end = latin1.decode(buffer).indexOf('\r\n\r\n');
        if (end < 0) {
          if (buffer.length > 64 * 1024) client.destroy();
          return;
        }
        sub.pause();
        try {
          upstream = await _connect(client, buffer, end);
          if (upstream != null) sub.resume();
        } catch (_) {
          await _reject(client, '502 Bad Gateway');
        }
      },
      onDone: () => upstream?.destroy(),
      onError: (Object _) {
        upstream?.destroy();
        client.destroy();
      },
      cancelOnError: true,
    );
  }

  Future<void> _reject(Socket client, String status) async {
    client.write(
      'HTTP/1.1 $status\r\nContent-Length: 0\r\nConnection: close\r\n\r\n',
    );
    await client.flush();
    client.destroy();
  }

  Future<Socket?> _connect(Socket client, List<int> buffer, int end) async {
    final lines = latin1.decode(buffer.sublist(0, end)).split('\r\n');
    final request = lines.first.split(' ');
    final tunnel = request.first == 'CONNECT';
    final uri = Uri.parse(tunnel ? 'https://${request[1]}' : request[1]);
    if (uri.host.isEmpty || (!tunnel && uri.scheme != 'http')) {
      await _reject(client, '400 Bad Request');
      return null;
    }
    final addresses = await _resolve(uri.host).timeout(const Duration(seconds: 5));
    if (addresses.isEmpty || addresses.any(isBlocked)) {
      await _reject(client, '403 Forbidden');
      return null;
    }
    final upstream = await Socket.connect(
      addresses.first,
      uri.port,
      timeout: const Duration(seconds: 10),
    );
    _track(upstream);
    if (tunnel) {
      client.write('HTTP/1.1 200 Connection Established\r\n\r\n');
    } else {
      final upgrade =
          lines.any((l) => l.toLowerCase().startsWith('upgrade:'));
      final headers = lines.skip(1).where((line) {
        final name = line.split(':').first.toLowerCase();
        if (name == 'proxy-connection' || name == 'proxy-authorization') {
          return false;
        }
        return upgrade || name != 'connection';
      });
      final path = uri.path.isEmpty ? '/' : uri.path;
      final query = uri.hasQuery ? '?${uri.query}' : '';
      final head = <String>[
        '${request.first} $path$query HTTP/1.1',
        ...headers,
        if (!upgrade) 'Connection: close',
      ].join('\r\n');
      upstream.add(latin1.encode('$head\r\n\r\n'));
    }
    upstream.add(buffer.sublist(end + 4));
    upstream.listen(
      client.add,
      onDone: () => unawaited(client.close().catchError((Object _) {})),
      onError: (Object _) => client.destroy(),
    );
    return upstream;
  }
}
