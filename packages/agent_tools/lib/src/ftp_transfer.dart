import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_core/agent_core.dart';
import 'egress.dart';
import 'path_safety.dart';
import 'ssrf.dart';

/// ftp_transfer — unduh/unggah file ke server FTP/FTPS (eksplisit TLS).
///
/// Klien FTP minimal di atas [Socket]: satu koneksi kontrol + koneksi data
/// pasif (PASV) per transfer. Kredensial hanya dari env `TIKO_FTP_USER` +
/// `TIKO_FTP_PASS` (fail-closed: keduanya harus diset berdua); tanpa env,
/// dipakai login anonim. Bila [secure], dipakai FTPS eksplisit
/// (AUTH TLS → PBSZ 0 → PROT P) untuk kontrol dan data.
///
/// Keamanan: egress policy + SSRF guard (DNS di-resolve dan divalidasi,
/// koneksi data di-pin ke alamat host kontrol — IP dari balasan PASV tidak
/// dipercaya, menutup celah rebinding/nat-slipper). Path lokal dijail
/// workspace. Unduhan dibatasi [maxDownloadBytes].
class FtpTransferTool implements Tool {
  FtpTransferTool({
    this.maxDownloadBytes = 256 << 20,
    SsrfGuard? ssrf,
    Future<Socket> Function(String host, int port, bool secure)? connectControl,
    Future<Socket> Function(InternetAddress host, int port)? connectData,
    Map<String, String>? env,
  }) : _ssrf = ssrf ?? SsrfGuard(allowedSchemes: const ['ftp', 'ftps']),
       _connectControl = connectControl,
       _connectData = connectData,
       _env = env;

  final int maxDownloadBytes;
  final SsrfGuard _ssrf;

  /// Override transport penuh (dipakai test loopback): bila diset, DNS +
  /// validasi alamat dilewati karena injector bertanggung jawab atas target.
  final Future<Socket> Function(String host, int port, bool secure)?
  _connectControl;
  final Future<Socket> Function(InternetAddress host, int port)? _connectData;
  final Map<String, String>? _env;

  Map<String, String> get _effectiveEnv => _env ?? Platform.environment;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'ftp_transfer',
    description:
        'Transfer file ke/dari server FTP atau FTPS (TLS eksplisit). '
        'operation: download | upload. Kredensial hanya dari env '
        'TIKO_FTP_USER + TIKO_FTP_PASS (tanpa env = anonim). '
        'Path lokal relatif workspace.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'operation': {
          'type': 'string',
          'enum': ['download', 'upload'],
        },
        'host': {'type': 'string', 'description': 'Hostname server FTP.'},
        'port': {'type': 'integer', 'description': 'Port (default 21).'},
        'secure': {
          'type': 'boolean',
          'description': 'FTPS eksplisit (AUTH TLS). Default false.',
        },
        'remote_path': {'type': 'string', 'description': 'Path di server.'},
        'path': {
          'type': 'string',
          'description':
              'Path lokal relatif workspace (tujuan unduh / sumber unggah).',
        },
      },
      'required': ['operation', 'host', 'remote_path', 'path'],
    },
    risk: 'high',
    timeoutSec: 300,
    maxOutputChars: 4000,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final operation = ((args['operation'] as String?) ?? '').trim();
    if (operation != 'download' && operation != 'upload') {
      return const ToolResult(
        callId: '',
        content: 'error: operation harus download atau upload',
        isError: true,
      );
    }
    final host = ((args['host'] as String?) ?? '').trim();
    if (host.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'error: host wajib',
        isError: true,
      );
    }
    final port = (args['port'] is int && (args['port'] as int) > 0)
        ? args['port'] as int
        : 21;
    final secure = args['secure'] == true;
    final remotePath = ((args['remote_path'] as String?) ?? '').trim();
    if (remotePath.isEmpty ||
        remotePath.startsWith('/..') ||
        _hasControlChars(remotePath)) {
      return const ToolResult(
        callId: '',
        content: 'error: remote_path wajib dan tanpa karakter kontrol',
        isError: true,
      );
    }
    final rel = ((args['path'] as String?) ?? '').trim();
    if (rel.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'error: path wajib',
        isError: true,
      );
    }
    final resolved = PathSafety.resolveInRoot(ctx.workspacePath, rel);
    if (resolved == null) {
      return const ToolResult(
        callId: '',
        content: 'error: path di luar workspace',
        isError: true,
      );
    }

    // EgressPolicy hanya mengenali skema http/https (dikunci benchmark);
    // cek level-host memakai kanonikal http dengan host yang sama — skema
    // ftp/ftps tervalidasi terpisah oleh SSRF guard di bawah.
    final egressErr = egressCheck(this, ctx, 'http://$host:$port/');
    if (egressErr != null) {
      return ToolResult(callId: '', content: egressErr, isError: true);
    }
    final url = '${secure ? 'ftps' : 'ftp'}://$host:$port';
    final ssrfErr = await _ssrf.checkUrl(url);
    if (ssrfErr != null) {
      return ToolResult(
        callId: '',
        content: 'SSRF blocked: $ssrfErr',
        isError: true,
      );
    }

    final user = (_effectiveEnv['TIKO_FTP_USER'] ?? '').trim();
    final pass = _effectiveEnv['TIKO_FTP_PASS'] ?? '';
    if (user.isNotEmpty && pass.isEmpty) {
      return const ToolResult(
        callId: '',
        content:
            'error: TIKO_FTP_USER dan TIKO_FTP_PASS harus diset berdua '
            '(fail-closed)',
        isError: true,
      );
    }

    final local = File(resolved);
    if (operation == 'upload' && !local.existsSync()) {
      return ToolResult(
        callId: '',
        content: 'error: file lokal tidak ada: $rel',
        isError: true,
      );
    }
    if (operation == 'download' && local.existsSync()) {
      return ToolResult(
        callId: '',
        content:
            'error: file tujuan sudah ada: $rel (fail-closed, '
            'hapus dulu bila ingin menimpa)',
        isError: true,
      );
    }

    try {
      final client = _FtpClient(
        connectControl: _connectControl,
        connectData: _connectData,
        maxDownloadBytes: maxDownloadBytes,
      );
      try {
        await client.connect(
          host: host,
          port: port,
          secure: secure,
          user: user.isEmpty ? 'anonymous' : user,
          pass: user.isEmpty ? 'anonymous@tiko.local' : pass,
        );
        if (operation == 'download') {
          final bytes = await client.download(remotePath);
          await local.parent.create(recursive: true);
          final tmp = File('$resolved.part');
          await tmp.writeAsBytes(bytes, flush: true);
          await tmp.rename(resolved);
          return ToolResult(
            callId: '',
            content:
                'download sukses: ftp://$host:$port$remotePath → $rel '
                '(${bytes.length} byte)',
          );
        } else {
          final bytes = await local.readAsBytes();
          await client.upload(remotePath, bytes);
          return ToolResult(
            callId: '',
            content:
                'upload sukses: $rel → ftp://$host:$port$remotePath '
                '(${bytes.length} byte)',
          );
        }
      } finally {
        await client.quit().catchError((Object _) {});
      }
    } on FtpException catch (e) {
      return ToolResult(
        callId: '',
        content: 'error: server FTP menolak: ${e.message}',
        isError: true,
      );
    } on SocketException catch (e) {
      return ToolResult(
        callId: '',
        content: 'error: koneksi gagal: ${e.message}',
        isError: true,
      );
    } on TimeoutException {
      return const ToolResult(
        callId: '',
        content: 'error: transfer timeout',
        isError: true,
      );
    }
  }
}

/// Exception dari server FTP (balasan 4xx/5xx) atau protokol tidak terduga.
bool _hasControlChars(String s) => RegExp(r'[\x00-\x1f\x7f]').hasMatch(s);

class FtpException implements Exception {
  const FtpException(this.message);
  final String message;
  @override
  String toString() => 'FtpException: $message';
}

/// Klien FTP minimal: koneksi kontrol teks (atau TLS eksplisit) + koneksi
/// data pasif per transfer. Hanya mendukung mode PASV (aktif tidak pernah
/// dipakai — lebih aman dan NAT-friendly).
class _FtpClient {
  _FtpClient({
    Future<Socket> Function(String host, int port, bool secure)? connectControl,
    Future<Socket> Function(InternetAddress host, int port)? connectData,
    this.maxDownloadBytes = 256 << 20,
  }) : _connectControlOverride = connectControl,
       _connectDataOverride = connectData;

  static final _replyLine = RegExp(r'^(\d{3})([ -])(.*)$');

  final Future<Socket> Function(String host, int port, bool secure)?
  _connectControlOverride;
  final Future<Socket> Function(InternetAddress host, int port)?
  _connectDataOverride;
  final int maxDownloadBytes;
  final Duration commandTimeout = const Duration(seconds: 20);

  Socket? _control;
  InternetAddress? _validatedAddress;
  StreamIterator<List<int>>? _controlIterator;
  final _pending = BytesBuilder(copy: false);

  Future<void> connect({
    required String host,
    required int port,
    required bool secure,
    required String user,
    required String pass,
  }) async {
    final override = _connectControlOverride;
    if (override != null) {
      // Transport di-inject penuh (test loopback): validasi DNS/alamat
      // menjadi tanggung jawab injector.
      _validatedAddress = InternetAddress.loopbackIPv4;
      _control = await override(host, port, secure);
    } else {
      final addresses = await InternetAddress.lookup(
        host,
      ).timeout(const Duration(seconds: 5));
      if (addresses.isEmpty) {
        throw const FtpException('DNS tidak mengembalikan alamat');
      }
      if (SsrfGuard.isPrivateOrReserved(addresses.first)) {
        throw FtpException(
          'IP privat/reserved diblokir: ${addresses.first.address}',
        );
      }
      _validatedAddress = addresses.first;
      _control = await (secure
          ? SecureSocket.connect(
              host,
              port,
              timeout: const Duration(seconds: 15),
            )
          : Socket.connect(host, port, timeout: const Duration(seconds: 15)));
    }
    _controlIterator = StreamIterator<List<int>>(_control!.cast<List<int>>());
    final greeting = await _readReply();
    if (!greeting.code.startsWith('2')) {
      throw FtpException('greeting tidak terduga: $greeting');
    }
    if (secure) {
      final auth = await _command('AUTH TLS');
      if (!auth.code.startsWith('2')) {
        throw const FtpException('AUTH TLS ditolak server');
      }
      final socket = _control!;
      final tls = await SecureSocket.secure(
        socket,
        host: host,
      ).timeout(const Duration(seconds: 15));
      _control = tls;
      _controlIterator = StreamIterator<List<int>>(tls.cast<List<int>>());
      await _command('PBSZ 0');
      final prot = await _command('PROT P');
      if (!prot.code.startsWith('2')) {
        throw const FtpException('PROT P ditolak server');
      }
    }
    final login = await _command('USER $user');
    if (login.code.startsWith('3')) {
      final passReply = await _command('PASS $pass');
      if (!passReply.code.startsWith('2')) {
        throw FtpException('login ditolak: $passReply');
      }
    } else if (!login.code.startsWith('2')) {
      throw FtpException('login ditolak: $login');
    }
    final binary = await _command('TYPE I');
    if (!binary.code.startsWith('2')) {
      throw const FtpException('TYPE I ditolak server');
    }
  }

  Future<List<int>> download(String remotePath) async {
    final data = await _openPassive();
    try {
      final retr = await _command('RETR $remotePath');
      if (!retr.code.startsWith('1')) {
        throw FtpException('RETR ditolak: $retr');
      }
      final bytes = await _drainData(data, maxDownloadBytes);
      data.destroy();
      final done = await _readReply();
      if (!done.code.startsWith('2')) {
        throw FtpException('transfer gagal: $done');
      }
      return bytes;
    } finally {
      data.destroy();
    }
  }

  Future<void> upload(String remotePath, List<int> bytes) async {
    final data = await _openPassive();
    try {
      final stor = await _command('STOR $remotePath');
      if (!stor.code.startsWith('1')) {
        throw FtpException('STOR ditolak: $stor');
      }
      data.add(bytes);
      await data.flush();
      await data.close();
      final done = await _readReply();
      if (!done.code.startsWith('2')) {
        throw FtpException('transfer gagal: $done');
      }
    } finally {
      data.destroy();
    }
  }

  Future<void> quit() async {
    final control = _control;
    _control = null;
    if (control == null) return;
    try {
      await _command('QUIT');
    } on Object {
      // best-effort — koneksi ditutup apa pun hasilnya
    }
    control.destroy();
  }

  Future<Socket> _openPassive() async {
    final reply = await _command('PASV');
    if (!reply.code.startsWith('2')) {
      throw FtpException('PASV ditolak: $reply');
    }
    final match = RegExp(
      r'(\d+),(\d+),(\d+),(\d+),(\d+),(\d+)',
    ).firstMatch(reply.text);
    if (match == null) {
      throw FtpException('balasan PASV tidak terbaca: $reply');
    }
    final dataPort =
        (int.parse(match.group(5)!) << 8) | int.parse(match.group(6)!);
    // Koneksi data selalu ke alamat host kontrol yang tervalidasi —
    // IP dalam balasan PASV tidak dipercaya (anti nat-slipper/rebinding).
    final address = _validatedAddress!;
    final override = _connectDataOverride;
    final Socket data;
    if (override != null) {
      data = await override(address, dataPort);
    } else if (_control is SecureSocket) {
      data = await SecureSocket.connect(
        address,
        dataPort,
        timeout: const Duration(seconds: 15),
      );
    } else {
      data = await Socket.connect(
        address,
        dataPort,
        timeout: const Duration(seconds: 15),
      );
    }
    return data;
  }

  Future<Uint8List> _drainData(Socket data, int maxBytes) async {
    final out = BytesBuilder(copy: false);
    var total = 0;
    await for (final chunk in data) {
      total += chunk.length;
      if (total > maxBytes) {
        throw FtpException('unduhan melebihi batas $maxBytes byte');
      }
      out.add(chunk);
    }
    return out.toBytes();
  }

  Future<_FtpReply> _command(String command) async {
    if (command.contains('\r') || command.contains('\n')) {
      throw const FtpException('perintah FTP tidak boleh memuat CR/LF');
    }
    final control = _control;
    if (control == null) {
      throw const FtpException('koneksi kontrol tertutup');
    }
    control.write('$command\r\n');
    await control.flush();
    return _readReply();
  }

  Future<_FtpReply> _readReply() async {
    final iterator = _controlIterator;
    if (iterator == null) {
      throw const FtpException('koneksi kontrol tertutup');
    }
    while (true) {
      final line = await _nextLine(iterator);
      final match = _replyLine.firstMatch(line);
      if (match == null) {
        throw FtpException('balasan tidak terbaca: $line');
      }
      final code = match.group(1)!;
      final isLast = match.group(2) == ' ';
      if (!isLast) {
        // Multiline: kumpulkan sampai baris penutup dengan kode yang sama.
        while (true) {
          final cont = await _nextLine(iterator);
          if (cont.startsWith('$code ')) {
            return _FtpReply(code, cont);
          }
        }
      }
      return _FtpReply(code, line);
    }
  }

  Future<String> _nextLine(StreamIterator<List<int>> iterator) async {
    while (true) {
      final buffered = utf8.decode(_pending.toBytes(), allowMalformed: true);
      final idx = buffered.indexOf('\r\n');
      if (idx >= 0) {
        final line = buffered.substring(0, idx);
        final rest = buffered.substring(idx + 2);
        _pending.clear();
        _pending.add(utf8.encode(rest));
        return line;
      }
      final moved = await iterator.moveNext().timeout(commandTimeout);
      if (!moved) {
        throw const FtpException('koneksi kontrol tertutup oleh server');
      }
      _pending.add(iterator.current);
    }
  }
}

class _FtpReply {
  const _FtpReply(this.code, this.text);
  final String code;
  final String text;
  @override
  String toString() => '$code $text';
}
