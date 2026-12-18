import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// ftp_transfer: protokol FTP diuji end-to-end terhadap server FTP loopback
/// mini di dalam test ini (deterministik, tanpa jaringan). Transport di-
/// inject sehingga guard SSRF tetap diuji dengan DNS publik palsu.
void main() {
  late Directory tmp;
  late _MiniFtpServer server;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('tiko-ftp-test');
    server = await _MiniFtpServer.start();
  });

  tearDown(() async {
    await server.close();
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  ToolContext ctx() => ToolContext(
    session: Session(id: 's', channel: 'cli', userKey: 'u'),
    workspacePath: tmp.path,
  );

  SsrfGuard publicGuard() => SsrfGuard(
    allowedSchemes: const ['ftp', 'ftps'],
    resolver: (host) async => [
      InternetAddress('93.184.216.34', type: InternetAddressType.IPv4),
    ],
  );

  FtpTransferTool tool() => FtpTransferTool(
    ssrf: publicGuard(),
    connectControl: (host, port, secure) =>
        Socket.connect('127.0.0.1', server.port),
    connectData: (host, port) => Socket.connect('127.0.0.1', port),
  );

  test('download: RETR menghasilkan file di workspace', () async {
    server.files['/pub/laporan.txt'] = utf8.encode('laporan ftp');
    final res = await tool().run({
      'operation': 'download',
      'host': 'ftp.contoh.test',
      'remote_path': '/pub/laporan.txt',
      'path': 'hasil/laporan.txt',
    }, ctx());
    expect(res.isError, isFalse, reason: res.content);
    expect(
      File('${tmp.path}/hasil/laporan.txt').readAsBytesSync(),
      utf8.encode('laporan ftp'),
    );
    expect(res.content, contains('11 byte'));
  });

  test('upload: STOR mengirim byte file lokal', () async {
    File('${tmp.path}/naik.bin').writeAsBytesSync([1, 2, 3, 4, 5]);
    final res = await tool().run({
      'operation': 'upload',
      'host': 'ftp.contoh.test',
      'remote_path': '/upload/naik.bin',
      'path': 'naik.bin',
    }, ctx());
    expect(res.isError, isFalse, reason: res.content);
    expect(server.files['/upload/naik.bin'], [1, 2, 3, 4, 5]);
  });

  test('kredensial dari env dipakai pada USER/PASS', () async {
    server.files['/f'] = utf8.encode('isi');
    final res =
        await FtpTransferTool(
          ssrf: publicGuard(),
          connectControl: (host, port, secure) =>
              Socket.connect('127.0.0.1', server.port),
          connectData: (host, port) => Socket.connect('127.0.0.1', port),
          env: const {'TIKO_FTP_USER': 'budi', 'TIKO_FTP_PASS': 'rahasia'},
        ).run({
          'operation': 'download',
          'host': 'ftp.contoh.test',
          'remote_path': '/f',
          'path': 'f',
        }, ctx());
    expect(res.isError, isFalse, reason: res.content);
    expect(server.commands, contains('USER budi'));
    expect(server.commands, contains('PASS rahasia'));
  });

  test('TIKO_FTP_USER tanpa TIKO_FTP_PASS ditolak (fail-closed)', () async {
    final res =
        await FtpTransferTool(
          ssrf: publicGuard(),
          connectControl: (host, port, secure) =>
              Socket.connect('127.0.0.1', server.port),
          connectData: (host, port) => Socket.connect('127.0.0.1', port),
          env: const {'TIKO_FTP_USER': 'budi'},
        ).run({
          'operation': 'download',
          'host': 'ftp.contoh.test',
          'remote_path': '/f',
          'path': 'f',
        }, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('harus diset berdua'));
  });

  test('path di luar workspace ditolak', () async {
    final res = await tool().run({
      'operation': 'download',
      'host': 'ftp.contoh.test',
      'remote_path': '/f',
      'path': '../keluar',
    }, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('di luar workspace'));
  });

  test('file tujuan yang sudah ada tidak ditimpa', () async {
    File('${tmp.path}/f').writeAsStringSync('lama');
    final res = await tool().run({
      'operation': 'download',
      'host': 'ftp.contoh.test',
      'remote_path': '/f',
      'path': 'f',
    }, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('sudah ada'));
  });

  test('RETR yang ditolak server dilaporkan sebagai error', () async {
    final res = await tool().run({
      'operation': 'download',
      'host': 'ftp.contoh.test',
      'remote_path': '/tidak-ada',
      'path': 'tidak-ada',
    }, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('RETR ditolak'));
  });

  test('ukuran unduhan melebihi batas ditolak', () async {
    server.files['/besar'] = List.filled(64, 0);
    final res =
        await FtpTransferTool(
          maxDownloadBytes: 16,
          ssrf: publicGuard(),
          connectControl: (host, port, secure) =>
              Socket.connect('127.0.0.1', server.port),
          connectData: (host, port) => Socket.connect('127.0.0.1', port),
        ).run({
          'operation': 'download',
          'host': 'ftp.contoh.test',
          'remote_path': '/besar',
          'path': 'besar',
        }, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('melebihi batas'));
  });

  test('egress policy deny memblokir sebelum koneksi', () async {
    final res =
        await FtpTransferTool(
          ssrf: publicGuard(),
          connectControl: (host, port, secure) =>
              Socket.connect('127.0.0.1', server.port),
          connectData: (host, port) => Socket.connect('127.0.0.1', port),
        ).run(
          {
            'operation': 'download',
            'host': 'ftp.contoh.test',
            'remote_path': '/f',
            'path': 'f',
          },
          ToolContext(
            session: Session(id: 's', channel: 'cli', userKey: 'u'),
            workspacePath: tmp.path,
            egress: const EgressPolicy(defaultMode: EgressMode.deny),
          ),
        );
    expect(res.isError, isTrue);
    expect(res.content, contains('Egress'));
  });
}

/// Server FTP loopback minimal: USER/PASS/TYPE/PASV/RETR/STOR/QUIT.
class _MiniFtpServer {
  _MiniFtpServer._(this._server, this._dataServer);

  final ServerSocket _server;
  final ServerSocket _dataServer;
  final files = <String, List<int>>{};
  final commands = <String>[];
  Socket? _dataSocket;
  final bool _requireLogin = false;
  var _loggedIn = false;

  int get port => _server.port;
  int get dataPort => _dataServer.port;

  static Future<_MiniFtpServer> start() async {
    final dataServer = await ServerSocket.bind('127.0.0.1', 0);
    final server = await ServerSocket.bind('127.0.0.1', 0);
    final mini = _MiniFtpServer._(server, dataServer);
    mini._listenData();
    server.listen(mini._onControlClient);
    return mini;
  }

  Future<void> close() async {
    _dataSocket?.destroy();
    await _server.close();
    await _dataServer.close();
  }

  void _listenData() {
    _dataServer.listen((socket) {
      if (_dataSocket == null) {
        _dataSocket = socket;
      } else {
        socket.destroy();
      }
    });
  }

  void _onControlClient(Socket socket) {
    var buffer = '';
    Future<void> chain = Future<void>.value();
    socket.write('220 mini ftp\r\n');
    // onError wajib: klien boleh memutus kontrol kapan saja (mis. setelah
    // batas unduhan terlampaui) — write-error tidak boleh kabur ke zone.
    socket.listen(
      (chunk) {
        buffer += utf8.decode(chunk, allowMalformed: true);
        while (true) {
          final idx = buffer.indexOf('\r\n');
          if (idx < 0) break;
          final line = buffer.substring(0, idx);
          buffer = buffer.substring(idx + 2);
          commands.add(line);
          chain = chain
              .then((_) async {
                final keepOpen = await _handle(socket, line);
                if (!keepOpen) socket.destroy();
              })
              .catchError((Object _) {});
        }
      },
      onError: (Object _) {},
      onDone: () => socket.destroy(),
    );
  }

  /// false = koneksi kontrol ditutup.
  Future<bool> _handle(Socket socket, String line) async {
    final cmd = line.split(' ').first.toUpperCase();
    final arg = line.contains(' ') ? line.substring(line.indexOf(' ') + 1) : '';
    switch (cmd) {
      case 'USER':
        _loggedIn = !_requireLogin || arg == 'budi';
        socket.write('331 need pass\r\n');
      case 'PASS':
        _loggedIn = !_requireLogin || arg == 'rahasia';
        socket.write('230 logged in\r\n');
      case 'TYPE':
        socket.write('200 type set\r\n');
      case 'PASV':
        final portNum = dataPort;
        socket.write(
          '227 Entering Passive Mode '
          '(127,0,0,1,${portNum >> 8},${portNum & 0xFF})\r\n',
        );
      case 'RETR':
        if (!_loggedIn) {
          socket.write('530 not logged in\r\n');
          return true;
        }
        final bytes = files[arg];
        if (bytes == null) {
          socket.write('550 no such file\r\n');
          return true;
        }
        socket.write('150 opening data\r\n');
        final data = _takeData();
        // Satu subscription dengan onError: write-error dari klien yang
        // memutus lebih dulu (batas ukuran) tidak boleh kabur ke zone test.
        final done = Completer<void>();
        data.listen((_) {}, onError: (Object _) {}, onDone: done.complete);
        data.add(bytes);
        unawaited(
          data.flush().then((_) => data.close()).catchError((Object _) {}),
        );
        await done.future.timeout(const Duration(seconds: 5));
        data.destroy();
        socket.write('226 transfer complete\r\n');
      case 'STOR':
        if (!_loggedIn) {
          socket.write('530 not logged in\r\n');
          return true;
        }
        socket.write('150 ready to receive\r\n');
        final data = _takeData();
        final received = <int>[];
        final done = Completer<void>();
        data.listen(
          received.addAll,
          onError: (Object _) {},
          onDone: done.complete,
        );
        await done.future;
        files[arg] = received;
        socket.write('226 transfer complete\r\n');
      case 'QUIT':
        socket.write('221 bye\r\n');
        socket.destroy();
        return false;
      default:
        socket.write('502 not implemented\r\n');
    }
    return true;
  }

  Socket _takeData() {
    final s = _dataSocket;
    _dataSocket = null;
    if (s == null) {
      throw StateError('tidak ada koneksi data');
    }
    return s;
  }
}
