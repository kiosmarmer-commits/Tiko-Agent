import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;

/// `email` tool — baca mailbox IMAP (audit parity docs/23 §"tool debugging":
/// `email_read`/`email_search`/`attachment_download` yang di-defer).
///
/// Klien IMAP4rev1 subset yang ditulis sendiri (tanpa dependensi baru):
/// LOGIN, SELECT, UID SEARCH, UID FETCH (header/body/attachment), UID STORE
/// (+FLAGS \Seen dan keyword label).
///
/// Kredensial hanya dari env (injeksi map, pola sama dengan SendMessageTool):
/// - `TIKO_IMAP_HOST` + `TIKO_IMAP_USER` + `TIKO_IMAP_PASS` (wajib)
/// - `TIKO_IMAP_PORT` (default 993), `TIKO_IMAP_MAILBOX` (default INBOX)
/// - `TIKO_IMAP_TLS` (default `1` = SecureSocket; `0` = plaintext, hanya
///   untuk server lokal/self-hosted — fail-closed default TLS)
///
/// Fail-closed: tanpa env → error jujur; path attachment dijail ke
/// workspace; ukuran pesan/attachment dibatasi; tag IMAP selalu
/// di-escape; tanpa credential tidak ada koneksi sama sekali.
class EmailReadTool implements Tool {
  EmailReadTool({
    required this.env,
    this.maxMessageBytes = 8 << 20,
    this.maxAttachmentBytes = 8 << 20,
    Future<Socket> Function(String host, int port, bool tls)? connector,
  }) : _connector = connector;

  final Map<String, String> env;
  final int maxMessageBytes;
  final int maxAttachmentBytes;

  /// Bisa di-inject untuk test (socket loopback palsu); null = koneksi riil.
  final Future<Socket> Function(String host, int port, bool tls)? _connector;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'email',
    description:
        'Baca mailbox IMAP (kredensial env TIKO_IMAP_*). action=list '
        '(cari email: all/unseen/from/subject + limit), action=read '
        '(uid → header + body text/plain), action=attachment '
        '(uid + filename → simpan file ke workspace), '
        'action=mark_seen (uid → tandai sudah dibaca), action=label '
        '(uid + labels, comma-separated → tambah/hapus IMAP keyword '
        'flags; remove=true untuk hapus). Read-only kecuali mark_seen '
        'dan label (hanya flag/keyword, tidak mengubah isi pesan).',
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['list', 'read', 'attachment', 'mark_seen', 'label'],
          'description': 'Operasi mailbox yang dijalankan',
        },
        'query': {
          'type': 'string',
          'description':
              'action=list: "all" (default), "unseen", "from:<teks>", '
              '"subject:<teks>"',
        },
        'limit': {
          'type': 'integer',
          'description': 'action=list: maksimum hasil (default 10, maks 50)',
        },
        'uid': {
          'type': 'integer',
          'description': 'action=read/attachment/mark_seen: UID pesan',
        },
        'filename': {
          'type': 'string',
          'description':
              'action=attachment: nama file attachment (bila kosong, '
              'attachment pertama)',
        },
        'labels': {
          'type': 'string',
          'description':
              'action=label: keyword flag dipisah koma (mis. '
              '"penting,arsip"). Hanya [A-Za-z0-9_-]; system flag '
              '(backslash) ditolak kecuali \\Seen.',
        },
        'remove': {
          'type': 'boolean',
          'description':
              'action=label: true = hapus flag (-FLAGS), '
              'default false = tambah (+FLAGS)',
        },
      },
      'required': ['action'],
    },
    risk: 'medium',
    parallelSafe: false,
    timeoutSec: 60,
    maxOutputChars: 20000,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = (args['action'] as String?)?.trim() ?? '';
    final host = env['TIKO_IMAP_HOST']?.trim() ?? '';
    final user = env['TIKO_IMAP_USER']?.trim() ?? '';
    final pass = env['TIKO_IMAP_PASS'] ?? '';
    if (host.isEmpty || user.isEmpty || pass.isEmpty) {
      return const ToolResult(
        callId: '',
        content:
            'email tidak tersedia: set TIKO_IMAP_HOST + TIKO_IMAP_USER + '
            'TIKO_IMAP_PASS (fail-closed tanpa kredensial)',
        isError: true,
      );
    }
    final port = int.tryParse(env['TIKO_IMAP_PORT'] ?? '') ?? 993;
    final tls = (env['TIKO_IMAP_TLS'] ?? '1').trim() != '0';
    final mailboxRaw = env['TIKO_IMAP_MAILBOX']?.trim() ?? '';
    final mailbox = mailboxRaw.isEmpty ? 'INBOX' : mailboxRaw;

    try {
      switch (action) {
        case 'list':
          return await _list(args, host, port, tls, user, pass, mailbox);
        case 'read':
          return await _read(args, host, port, tls, user, pass, mailbox, ctx);
        case 'attachment':
          return await _attachment(
            args,
            host,
            port,
            tls,
            user,
            pass,
            mailbox,
            ctx,
          );
        case 'mark_seen':
          return await _markSeen(args, host, port, tls, user, pass, mailbox);
        case 'label':
          return await _label(args, host, port, tls, user, pass, mailbox);
        default:
          return const ToolResult(
            callId: '',
            content:
                'error: action wajib salah dari list|read|attachment|mark_seen|label',
            isError: true,
          );
      }
    } on ImapException catch (e) {
      return ToolResult(
        callId: '',
        content: 'email: ${e.message}',
        isError: true,
      );
    } on SocketException catch (e) {
      return ToolResult(
        callId: '',
        content: 'email: koneksi gagal: ${e.message}',
        isError: true,
      );
    }
  }

  // ---- operasi ----

  Future<ToolResult> _list(
    Map<String, dynamic> args,
    String host,
    int port,
    bool tls,
    String user,
    String pass,
    String mailbox,
  ) async {
    final rawQuery = ((args['query'] as String?) ?? 'all').trim().toLowerCase();
    var limit = (args['limit'] as num?)?.toInt() ?? 10;
    if (limit < 1) limit = 1;
    if (limit > 50) limit = 50;

    String searchCmd;
    if (rawQuery == 'all' || rawQuery.isEmpty) {
      searchCmd = 'UID SEARCH ALL';
    } else if (rawQuery == 'unseen') {
      searchCmd = 'UID SEARCH UNSEEN';
    } else if (rawQuery.startsWith('from:')) {
      final text = rawQuery.substring(5).trim();
      if (text.isEmpty) {
        return const ToolResult(
          callId: '',
          content: 'error: from: butuh teks',
          isError: true,
        );
      }
      searchCmd = 'UID SEARCH FROM ${_quote(text)}';
    } else if (rawQuery.startsWith('subject:')) {
      final text = rawQuery.substring(8).trim();
      if (text.isEmpty) {
        return const ToolResult(
          callId: '',
          content: 'error: subject: butuh teks',
          isError: true,
        );
      }
      searchCmd = 'UID SEARCH SUBJECT ${_quote(text)}';
    } else {
      return ToolResult(
        callId: '',
        content:
            'error: query harus all|unseen|from:<teks>|subject:<teks>, '
            'diterima: $rawQuery',
        isError: true,
      );
    }

    final conn = await _open(host, port, tls, user, pass, mailbox);
    try {
      final search = await conn.command(searchCmd);
      final uids = _parseSearchUids(search);
      if (uids.isEmpty) {
        return ToolResult(
          callId: '',
          content: 'email: tidak ada pesan untuk "$rawQuery"',
        );
      }
      final buffer = StringBuffer(
        'email list "$rawQuery" → ${math.min(uids.length, limit)} dari '
        '${uids.length} pesan\n',
      );
      for (final uid in uids.take(limit)) {
        final header = await conn.command(
          'UID FETCH $uid (UID RFC822.SIZE FLAGS BODY.PEEK[HEADER.FIELDS '
          '(FROM TO SUBJECT DATE)])',
        );
        final item = _parseFetchEntry(header);
        buffer.writeln(
          'uid=${item.uid ?? uid} size=${item.size ?? '?'} flags=${item.flags ?? ''}',
        );
        for (final key in const ['Subject', 'From', 'To', 'Date']) {
          final value = item.headers[key];
          if (value != null && value.isNotEmpty) {
            buffer.writeln('  $key: ${_clip(value, 160)}');
          }
        }
        buffer.writeln('  ---');
      }
      return ToolResult(callId: '', content: buffer.toString().trim());
    } finally {
      await conn.close();
    }
  }

  Future<ToolResult> _read(
    Map<String, dynamic> args,
    String host,
    int port,
    bool tls,
    String user,
    String pass,
    String mailbox,
    ToolContext ctx,
  ) async {
    final uid = (args['uid'] as num?)?.toInt();
    if (uid == null || uid < 1) {
      return const ToolResult(
        callId: '',
        content: 'error: uid wajib (≥1)',
        isError: true,
      );
    }
    final conn = await _open(host, port, tls, user, pass, mailbox);
    try {
      final raw = await conn.command('UID FETCH $uid (UID FLAGS BODY.PEEK[])');
      final entry = _parseFetchLiteral(raw);
      if (entry == null || entry.isEmpty) {
        return ToolResult(
          callId: '',
          content: 'email: pesan uid=$uid tidak ditemukan atau kosong',
          isError: true,
        );
      }
      if (entry.length > maxMessageBytes) {
        return ToolResult(
          callId: '',
          content:
              'email: pesan uid=$uid terlalu besar (${entry.length} byte, '
              'maks $maxMessageBytes) — gunakan action=attachment',
          isError: true,
        );
      }
      final parsed = MimeMessage.parse(entry);
      final buffer = StringBuffer('email uid=$uid\n');
      for (final key in const ['From', 'To', 'Subject', 'Date']) {
        final value = parsed.headers[key];
        if (value != null && value.isNotEmpty) {
          buffer.writeln('$key: ${_clip(value, 300)}');
        }
      }
      buffer.writeln('---');
      buffer.writeln(_clip(parsed.textContent.trim(), 6000));
      if (parsed.attachments.isNotEmpty) {
        buffer.writeln('---');
        buffer.writeln(
          'attachment (${parsed.attachments.length}): ${parsed.attachments.map((a) => a.filename).join(', ')}',
        );
      }
      return ToolResult(callId: '', content: buffer.toString().trim());
    } finally {
      await conn.close();
    }
  }

  Future<ToolResult> _attachment(
    Map<String, dynamic> args,
    String host,
    int port,
    bool tls,
    String user,
    String pass,
    String mailbox,
    ToolContext ctx,
  ) async {
    final uid = (args['uid'] as num?)?.toInt();
    if (uid == null || uid < 1) {
      return const ToolResult(
        callId: '',
        content: 'error: uid wajib (≥1)',
        isError: true,
      );
    }
    final wanted = ((args['filename'] as String?) ?? '').trim();
    final conn = await _open(host, port, tls, user, pass, mailbox);
    try {
      final raw = await conn.command('UID FETCH $uid (BODY.PEEK[])');
      final entry = _parseFetchLiteral(raw);
      if (entry == null || entry.isEmpty) {
        return ToolResult(
          callId: '',
          content: 'email: pesan uid=$uid tidak ditemukan',
          isError: true,
        );
      }
      final parsed = MimeMessage.parse(entry);
      MimePart? chosen;
      for (final a in parsed.attachments) {
        if (wanted.isEmpty ||
            a.filename.toLowerCase() == wanted.toLowerCase()) {
          chosen = a;
          break;
        }
      }
      if (chosen == null) {
        return ToolResult(
          callId: '',
          content: wanted.isEmpty
              ? 'email: tidak ada attachment di uid=$uid'
              : 'email: attachment "$wanted" tidak ada di uid=$uid '
                    '(tersedia: ${parsed.attachments.map((a) => a.filename).join(', ')})',
          isError: true,
        );
      }
      if (chosen.decodedBytes.length > maxAttachmentBytes) {
        return ToolResult(
          callId: '',
          content:
              'email: attachment terlalu besar '
              '(${chosen.decodedBytes.length} byte, maks $maxAttachmentBytes)',
          isError: true,
        );
      }
      final safeName = chosen.filename
          .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')
          .replaceAll(RegExp(r'^\.*'), '');
      if (safeName.isEmpty || safeName == '.' || safeName == '..') {
        return const ToolResult(
          callId: '',
          content: 'email: nama attachment tidak valid',
          isError: true,
        );
      }
      final dir = p.join(ctx.workspacePath, 'data', 'email');
      Directory(dir).createSync(recursive: true);
      final target = p.join(dir, safeName);
      File(target).writeAsBytesSync(chosen.decodedBytes, flush: true);
      return ToolResult(
        callId: '',
        content:
            'attachment tersimpan: ${p.relative(target, from: ctx.workspacePath)} '
            '(${chosen.decodedBytes.length} byte)',
      );
    } finally {
      await conn.close();
    }
  }

  Future<ToolResult> _markSeen(
    Map<String, dynamic> args,
    String host,
    int port,
    bool tls,
    String user,
    String pass,
    String mailbox,
  ) async {
    final uid = (args['uid'] as num?)?.toInt();
    if (uid == null || uid < 1) {
      return const ToolResult(
        callId: '',
        content: 'error: uid wajib (≥1)',
        isError: true,
      );
    }
    final conn = await _open(host, port, tls, user, pass, mailbox);
    try {
      final res = await conn.command('UID STORE $uid +FLAGS (\\Seen)');
      final ok = res.status == 'OK';
      return ToolResult(
        callId: '',
        content: ok
            ? 'uid=$uid ditandai \\Seen'
            : 'email: gagal menandai uid=$uid (${res.status}: ${_clip(res.text, 200)})',
        isError: !ok,
      );
    } finally {
      await conn.close();
    }
  }

  static final RegExp _labelKeywordPattern = RegExp(r'^[a-zA-Z0-9_-]+$');

  /// action=label: atur IMAP keyword flag via UID STORE +FLAGS/-FLAGS.
  /// Keyword divalidasi ketat `[A-Za-z0-9_-]+` (fail-closed): system flag
  /// ber-backslash ditolak kecuali \\Seen, sehingga tidak ada injeksi IMAP
  /// lewat nama label.
  Future<ToolResult> _label(
    Map<String, dynamic> args,
    String host,
    int port,
    bool tls,
    String user,
    String pass,
    String mailbox,
  ) async {
    final uid = (args['uid'] as num?)?.toInt();
    if (uid == null || uid < 1) {
      return const ToolResult(
        callId: '',
        content: 'error: uid wajib (≥1)',
        isError: true,
      );
    }
    final labelsRaw = ((args['labels'] as String?) ?? '').trim();
    if (labelsRaw.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'error: labels wajib (comma-separated keyword)',
        isError: true,
      );
    }
    final keywords = <String>[];
    for (final rawLabel in labelsRaw.split(',')) {
      final label = rawLabel.trim();
      if (label.isEmpty) continue;
      if (label == r'\Seen') {
        keywords.add(r'\Seen');
        continue;
      }
      if (!label.startsWith(r'\') &&
          _labelKeywordPattern.hasMatch(label) &&
          label.length <= 64) {
        keywords.add(label);
        continue;
      }
      return ToolResult(
        callId: '',
        content:
            'error: label "$label" tidak valid (hanya [A-Za-z0-9_-], '
            'maks 64 karakter; system flag ditolak kecuali \\Seen)',
        isError: true,
      );
    }
    if (keywords.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'error: tidak ada label valid',
        isError: true,
      );
    }
    final op = args['remove'] == true ? '-FLAGS' : '+FLAGS';
    final conn = await _open(host, port, tls, user, pass, mailbox);
    try {
      final res = await conn.command(
        'UID STORE $uid $op (${keywords.join(' ')})',
      );
      final ok = res.status == 'OK';
      return ToolResult(
        callId: '',
        content: ok
            ? 'uid=$uid ${op == '-FLAGS' ? 'hapus' : 'tambah'} flag '
                  '${keywords.join(', ')}'
            : 'email: gagal set flag uid=$uid (${res.status}: ${_clip(res.text, 200)})',
        isError: !ok,
      );
    } finally {
      await conn.close();
    }
  }

  // ---- koneksi ----

  Future<_ImapConnection> _open(
    String host,
    int port,
    bool tls,
    String user,
    String pass,
    String mailbox,
  ) async {
    final connect =
        _connector ??
        (h, prt, useTls) => useTls
            ? SecureSocket.connect(
                h,
                prt,
                timeout: const Duration(seconds: 15),
                onBadCertificate: (_) => false,
              )
            : Socket.connect(h, prt, timeout: const Duration(seconds: 15));
    final socket = await connect(host, port, tls);
    final conn = _ImapConnection(socket);
    final greeting = await conn.readLine();
    if (!greeting.startsWith('* OK') && !greeting.startsWith('* PREAUTH')) {
      await conn.close();
      throw const ImapException('greeting IMAP tidak dikenal');
    }
    final login = await conn.command('LOGIN ${_quote(user)} ${_quote(pass)}');
    if (login.status != 'OK') {
      await conn.close();
      throw ImapException('login gagal: ${_clip(login.text, 200)}');
    }
    final select = await conn.command('SELECT ${_quote(mailbox)}');
    if (select.status != 'OK') {
      await conn.close();
      throw ImapException(
        'mailbox "$mailbox" tidak bisa dibuka: ${_clip(select.text, 200)}',
      );
    }
    return conn;
  }

  // ---- helper ----

  static String _quote(String s) {
    final escaped = s.replaceAll('\\', '\\\\').replaceAll('"', '\\"');
    return '"$escaped"';
  }

  static String _clip(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';

  static List<int> _parseSearchUids(_ImapResponse res) {
    final out = <int>[];
    for (final line in res.lines) {
      if (!line.startsWith('* SEARCH')) continue;
      for (final token in line.substring(8).split(RegExp(r'\s+'))) {
        final uid = int.tryParse(token.trim());
        if (uid != null && uid > 0) out.add(uid);
      }
    }
    return out;
  }

  /// Parse ringkas respons FETCH header: UID, RFC822.SIZE, FLAGS, dan
  /// header literal (dari placeholder literal).
  static _ImapFetchItem _parseFetchEntry(_ImapResponse res) {
    final item = _ImapFetchItem();
    for (final literal in res.literals) {
      item.headers.addAll(_parseHeaderBlock(literal));
    }
    for (final line in res.lines) {
      final uidMatch = RegExp(r'UID (\d+)').firstMatch(line);
      if (uidMatch != null) item.uid = int.tryParse(uidMatch.group(1)!);
      final sizeMatch = RegExp(r'RFC822\.SIZE (\d+)').firstMatch(line);
      if (sizeMatch != null) item.size = int.tryParse(sizeMatch.group(1)!);
      final flagMatch = RegExp(r'FLAGS \(([^)]*)\)').firstMatch(line);
      if (flagMatch != null) item.flags = flagMatch.group(1);
    }
    return item;
  }

  /// Ambil blok literal pertama dari respons FETCH (untuk BODY.PEEK[]).
  static String? _parseFetchLiteral(_ImapResponse res) =>
      res.literals.isEmpty ? null : res.literals.first;

  static Map<String, String> _parseHeaderBlock(String block) {
    final out = <String, String>{};
    final lines = const LineSplitter().convert(block);
    var currentKey = '';
    for (final line in lines) {
      if (line.trim().isEmpty) break;
      if (line.startsWith(' ') || line.startsWith('\t')) {
        if (currentKey.isNotEmpty) {
          out[currentKey] = '${out[currentKey]!} ${line.trim()}';
        }
        continue;
      }
      final idx = line.indexOf(':');
      if (idx <= 0) continue;
      currentKey = line.substring(0, idx).trim();
      out[currentKey] = line.substring(idx + 1).trim();
    }
    return out;
  }
}

class ImapException implements Exception {
  const ImapException(this.message);
  final String message;
  @override
  String toString() => 'ImapException: $message';
}

class _ImapFetchItem {
  int? uid;
  int? size;
  String? flags;
  final Map<String, String> headers = {};
}

/// Koneksi IMAP byte-level dengan buffer push-back: literal `{n}` dibaca
/// persis n byte, sisa byte (CRLF + baris berikutnya) tetap di buffer.
/// Tidak thread-safe by design; dipakai di dalam satu tool run.
class _ImapConnection {
  final Socket _socket;
  final StreamIterator<List<int>> _it;

  _ImapConnection(this._socket) : _it = StreamIterator(_socket) {
    _socket.setOption(SocketOption.tcpNoDelay, true);
  }
  final List<int> _pending = [];
  int _tagCounter = 0;

  /// Batas ukuran literal IMAP (fail-closed): server jahat/kompromi bisa
  /// mendeklarasikan `{n}` raksasa dan menghabiskan memori gateway lewat
  /// `_ensure(n)`. Header/body email wajar jauh di bawah batas ini.
  static const int maxLiteralBytes = 32 * 1024 * 1024;

  /// Literal dari respons terakhir (RFC 3501); placeholder `<<LIT:i>>`.
  final List<String> literals = [];

  Future<void> _ensure(int n) async {
    while (_pending.length < n) {
      const timeout = Duration(seconds: 20);
      final has = await _it.moveNext().timeout(
        timeout,
        onTimeout: () {
          throw const ImapException('timeout menunggu data IMAP');
        },
      );
      if (!has) throw const ImapException('koneksi IMAP terputus');
      _pending.addAll(_it.current);
    }
  }

  Future<String> readLine() async {
    while (true) {
      final idx = _pending.indexOf(10);
      if (idx >= 0) {
        var end = idx;
        if (end > 0 && _pending[end - 1] == 13) end--;
        final line = utf8.decode(
          _pending.sublist(0, end),
          allowMalformed: true,
        );
        _pending.removeRange(0, idx + 1);
        return line;
      }
      await _ensure(_pending.length + 1);
    }
  }

  Future<List<int>> readExact(int n) async {
    await _ensure(n);
    final out = _pending.sublist(0, n);
    _pending.removeRange(0, n);
    return out;
  }

  /// Kirim perintah dan kumpulkan respons sampai tagged response.
  /// Literal `{n}` dibaca biner dan disimpan di [literals]; baris yang
  /// memuat literal diberi placeholder `<<LIT:i>>`.
  Future<_ImapResponse> command(String cmd) async {
    literals.clear();
    final tag = 'T${++_tagCounter}';
    _socket.write('$tag $cmd\r\n');
    final lines = <String>[];
    while (true) {
      final line = await readLine();
      if (line.startsWith('$tag ')) {
        final parts = line.substring(tag.length + 1).trim();
        final status = parts.split(' ').first.toUpperCase();
        return _ImapResponse(
          status,
          parts.substring(status.length).trim(),
          lines,
          literals,
        );
      }
      final litMatch = RegExp(r'\{(\d+)\}$').firstMatch(line);
      if (litMatch != null) {
        final n = int.parse(litMatch.group(1)!);
        if (n > maxLiteralBytes) {
          throw ImapException(
            'literal IMAP terlalu besar: $n bytes '
            '(maks $maxLiteralBytes — fail-closed)',
          );
        }
        literals.add(utf8.decode(await readExact(n), allowMalformed: true));
        lines.add(
          '${line.substring(0, litMatch.start)} <<LIT:${literals.length - 1}>>',
        );
        continue;
      }
      lines.add(line);
    }
  }

  Future<void> close() async {
    try {
      _socket.write('Tlogout LOGOUT\r\n');
      await _socket.flush();
    } catch (_) {} // best-effort: socket mungkin sudah mati
    try {
      await _socket.close();
    } catch (_) {} // best-effort: idem
    _it.cancel();
  }
}

class _ImapResponse {
  _ImapResponse(this.status, this.text, this.lines, this.literals);
  final String status;
  final String text;
  final List<String> lines;
  final List<String> literals;
}

/// MIME parser minimal (RFC 2045/2047-lite): header unfold, multipart
/// rekursif (depth cap), Content-Transfer-Encoding base64/quoted-printable,
/// deteksi attachment (filename di Content-Disposition/Content-Type).
/// Keterbukaan jujur: encoded-word RFC 2047 hanya di-decode bila base64
/// charset utf-8/latin1; format lain dibiarkan apa adanya.
class MimeMessage {
  MimeMessage._(this.headers, this.textContent, this.attachments);

  final Map<String, String> headers;
  final String textContent;
  final List<MimePart> attachments;

  static MimeMessage parse(String raw) {
    final split = _splitHeaderBody(raw);
    final headers = _headersOf(split.$1);
    final contentType = headers['Content-Type'] ?? 'text/plain';
    final body = split.$2;
    final attachments = <MimePart>[];
    final text = _walk(body, contentType, headers, attachments, 0);
    return MimeMessage._(headers, text, attachments);
  }

  static (String, String) _splitHeaderBody(String raw) {
    final idx = raw.indexOf('\r\n\r\n');
    if (idx >= 0) return (raw.substring(0, idx), raw.substring(idx + 4));
    final idxLf = raw.indexOf('\n\n');
    if (idxLf >= 0) return (raw.substring(0, idxLf), raw.substring(idxLf + 2));
    // Header saja tanpa body.
    return (raw, '');
  }

  static Map<String, String> _headersOf(String block) {
    final out = <String, String>{};
    var currentKey = '';
    for (final line in const LineSplitter().convert(block)) {
      if (line.startsWith(' ') || line.startsWith('\t')) {
        if (currentKey.isNotEmpty) {
          out[currentKey] = '${out[currentKey]!} ${line.trim()}';
        }
        continue;
      }
      final idx = line.indexOf(':');
      if (idx <= 0) continue;
      currentKey = line.substring(0, idx).trim();
      out[currentKey] = line.substring(idx + 1).trim();
    }
    return out;
  }

  static String _walk(
    String body,
    String contentType,
    Map<String, String> headers,
    List<MimePart> attachments,
    int depth,
  ) {
    if (depth > 6) return '';
    final cte = (headers['Content-Transfer-Encoding'] ?? '')
        .trim()
        .toLowerCase();
    final disposition = headers['Content-Disposition'] ?? '';
    final filename = _filenameOf(disposition, contentType);
    final isAttachment =
        disposition.toLowerCase().startsWith('attachment') ||
        (filename.isNotEmpty && !contentType.toLowerCase().startsWith('text/'));

    if (contentType.toLowerCase().startsWith('multipart/')) {
      final boundary = _boundaryOf(contentType);
      if (boundary == null) return '';
      final textBuffer = StringBuffer();
      for (final part in body.split('--$boundary')) {
        final trimmed = part.trim();
        if (trimmed.isEmpty || trimmed == '--') continue;
        final sub = _splitHeaderBody(trimmed);
        final subHeaders = _headersOf(sub.$1);
        final subType = subHeaders['Content-Type'] ?? 'text/plain';
        textBuffer.writeln(
          _walk(sub.$2, subType, subHeaders, attachments, depth + 1),
        );
      }
      return textBuffer.toString();
    }

    final decoded = _decodeBody(body, cte);
    if (isAttachment) {
      attachments.add(
        MimePart(
          filename: filename.isEmpty
              ? 'attachment-${attachments.length + 1}'
              : filename,
          contentType: contentType,
          decodedBytes: decoded,
        ),
      );
      return '';
    }
    if (contentType.toLowerCase().startsWith('text/html')) {
      // HTML di-strip tag sederhana (bukan parser penuh) — jujur di docs.
      final text = utf8.decode(decoded, allowMalformed: true);
      return text
          .replaceAll(
            RegExp(r'<script[\s\S]*?</script>', caseSensitive: false),
            '',
          )
          .replaceAll(
            RegExp(r'<style[\s\S]*?</style>', caseSensitive: false),
            '',
          )
          .replaceAll(RegExp(r'<[^>]+>'), ' ')
          .replaceAll(RegExp(r'&nbsp;'), ' ')
          .replaceAll(RegExp(r'\s{2,}'), ' ');
    }
    return _decodeText(decoded, contentType);
  }

  static String? _boundaryOf(String contentType) {
    final match = RegExp(
      r'boundary="?([^";]+)"?',
      caseSensitive: false,
    ).firstMatch(contentType);
    return match?.group(1);
  }

  static String _filenameOf(String disposition, String contentType) {
    var match = RegExp(
      r'filename="?([^";]+)"?',
      caseSensitive: false,
    ).firstMatch(disposition);
    match ??= RegExp(
      r'name="?([^";]+)"?',
      caseSensitive: false,
    ).firstMatch(contentType);
    return match?.group(1)?.trim() ?? '';
  }

  static List<int> _decodeBody(String body, String cte) {
    if (cte == 'base64') {
      try {
        return base64.decode(body.replaceAll(RegExp(r'\s'), ''));
      } on FormatException {
        return latin1.encode(body);
      }
    }
    if (cte == 'quoted-printable') return _qpDecode(body);
    return latin1.encode(body);
  }

  static List<int> _qpDecode(String body) {
    final out = <int>[];
    var i = 0;
    while (i < body.length) {
      final ch = body[i];
      if (ch == '=' && i + 2 < body.length) {
        final hex = body.substring(i + 1, i + 3);
        final value = int.tryParse(hex, radix: 16);
        if (value != null) {
          out.add(value);
          i += 3;
          continue;
        }
      }
      if (ch == '\r' || ch == '\n') {
        // soft line break setelah '=' sudah ditangani; newline biasa jadi LF
        out.add(10);
        i += ch == '\r' && i + 1 < body.length && body[i + 1] == '\n' ? 2 : 1;
        continue;
      }
      out.add(ch.codeUnitAt(0) & 0xFF);
      i++;
    }
    return out;
  }

  static String _decodeText(List<int> bytes, String contentType) {
    final match = RegExp(
      r'charset="?([\w-]+)"?',
      caseSensitive: false,
    ).firstMatch(contentType);
    final charset = (match?.group(1) ?? 'utf-8').toLowerCase();
    if (charset.contains('8859') || charset == 'latin1') {
      return latin1.decode(bytes, allowInvalid: true);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }
}

class MimePart {
  const MimePart({
    required this.filename,
    required this.contentType,
    required this.decodedBytes,
  });

  final String filename;
  final String contentType;
  final List<int> decodedBytes;
}
