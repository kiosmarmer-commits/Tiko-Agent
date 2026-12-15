// docs/82 — CA lokal + sertifikat server untuk HTTPS dashboard (opsi 2
// otomatis). Pembuatan sertifikat via binary `openssl` (subprocess, pola
// `CommandTtsProvider`) karena dart:io tidak punya API pembuatan X.509 dan
// repo tidak memakai dependensi kripto eksternal. Fail-closed: openssl
// tidak ada / command gagal → error jujur, pemanggil memutuskan (daemon
// tetap hidup dengan HTTP biasa).
//
// Struktur di `caDir`:
//   ca.crt        — sertifikat root (dipasang ke trust store perangkat)
//   ca.key        — private key root (0600, tidak pernah keluar mesin)
//   server.crt    — sertifikat leaf (diperbarui otomatis)
//   server.key    — private key leaf (dibuat ulang tiap renewal)
//   server-chain.crt — leaf + root (dipakai SecurityContext)
//   server.ext    — extension leaf (SAN, EKU serverAuth)
import 'dart:convert';
import 'dart:io';

/// docs/82 — pengelola CA lokal + sertifikat leaf, otomatis bootstrap dan
/// renewal. Semua command dibangun lewat fungsi murni (dapat diuji tanpa
/// eksekusi); eksekusi hanya terjadi di [ensure] dan [caNotAfter].
class LocalCaManager {
  LocalCaManager({
    required this.caDir,
    this.hostname = 'tiko.local',
    this.extraDnsNames = const <String>['localhost'],
    this.ipAddresses = const <String>[],
    this.opensslBinary = 'openssl',
    this.leafValidityDays = 90,
    this.renewMarginDays = 14,
    this.caValidityDays = 3650,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// Direktori penyimpanan CA + sertifikat (mis. `<dataDir>/tls`).
  final String caDir;

  /// Hostname utama di SAN (harus sama dengan [api.mdns_hostname] docs/81).
  final String hostname;

  /// Hostname tambahan di SAN (default `localhost` untuk akses mesin sendiri).
  final List<String> extraDnsNames;

  /// IP LAN di SAN (mis. hasil [lanIpAddresses]) — akses via IP tetap valid.
  final List<String> ipAddresses;

  /// Binary openssl; dapat diubah untuk test/path custom.
  final String opensslBinary;

  /// Masa berlaku leaf (hari) — pendek, renewal otomatis tanpa sentuhan.
  final int leafValidityDays;

  /// Leaf di-renew bila sisa umur di bawah margin ini (hari).
  final int renewMarginDays;

  /// Masa berlaku root CA (hari).
  final int caValidityDays;

  final DateTime Function() _now;

  File get _caCrt => File('$caDir/ca.crt');
  File get _caKey => File('$caDir/ca.key');
  File get _serverCrt => File('$caDir/server.crt');
  File get _serverKey => File('$caDir/server.key');
  File get _serverChain => File('$caDir/server-chain.crt');
  File get _serverExt => File('$caDir/server.ext');

  bool get isReady => _caCrt.existsSync() && _serverCrt.existsSync();

  /// PEM sertifikat root (bagian publik — aman disajikan via endpoint HTTP
  /// pra-trust; private key tidak pernah dibaca method ini).
  String? caCertPem() {
    try {
      return _caCrt.readAsStringSync();
    } catch (_) {
      return null; // best-effort: file hilang/korup → endpoint 501
    }
  }

  /// Konteks TLS untuk `HttpServer.bindSecure` (leaf + chain root).
  SecurityContext buildSecurityContext() {
    final ctx = SecurityContext();
    ctx.useCertificateChain(_serverChain.path);
    ctx.usePrivateKey(_serverKey.path);
    return ctx;
  }

  /// Bootstrap CA + issue/renew leaf bila perlu.
  ///
  /// Return `null` bila siap; string pesan error jujur bila gagal
  /// (openssl tidak ada, command exit non-zero, dsb.).
  Future<String?> ensure({bool forceRenew = false}) async {
    final version = await _run(const <String>['version']);
    if (version == null) {
      return 'binary openssl tidak ditemukan/gagal — fitur api.tls dimatikan '
          '(HTTPS tidak diaktifkan, HTTP tetap jalan)';
    }
    try {
      Directory(caDir).createSync(recursive: true);
    } catch (e) {
      return 'gagal membuat direktori $caDir: $e';
    }
    if (!_caCrt.existsSync() || !_caKey.existsSync()) {
      final err = await _bootstrapCa();
      if (err != null) return err;
    }
    final needsRenew = forceRenew || await _leafNeedsRenew();
    if (!needsRenew) return null;
    return _issueLeaf();
  }

  /// Kedaluwarsa leaf saat ini (untuk status endpoint / test), atau null.
  Future<DateTime?> leafNotAfter() => _certNotAfter(_serverCrt.path);

  Future<DateTime?> caNotAfter() => _certNotAfter(_caCrt.path);

  // ------------------------------------------------------------------
  // Eksekusi subprocess (fail-closed: exit != 0 → null)
  // ------------------------------------------------------------------

  Future<String?> _run(List<String> args) async {
    try {
      final result =
          await Process.run(opensslBinary, args, stdoutEncoding: utf8);
      if (result.exitCode != 0) {
        return null;
      }
      return '${result.stdout}${result.stderr}';
    } catch (_) {
      return null; // best-effort: binary tidak ada → pemanggil fail-closed
    }
  }

  Future<String?> _bootstrapCa() async {
    final gen = await _run(caKeyGenArgs(opensslBinary, _caKey.path));
    if (gen == null) {
      return 'openssl genpkey (CA) gagal — periksa $caDir dan binary openssl';
    }
    final sign = await _run(caSelfSignArgs(
      opensslBinary,
      keyPath: _caKey.path,
      outPath: _caCrt.path,
      days: caValidityDays,
    ));
    if (sign == null) {
      return 'openssl req -x509 (CA) gagal — periksa $caDir dan binary openssl';
    }
    try {
      await Process.run('chmod', <String>['600', _caKey.path]);
    } catch (_) {
      // best-effort: chmod gagal di filesystem tanpa mode (mis. FAT) —
      // key tetap di direktori privat milik user
    }
    return null;
  }

  Future<bool> _leafNeedsRenew() async {
    if (!_serverCrt.existsSync() || !_serverKey.existsSync()) return true;
    final notAfter = await _certNotAfter(_serverCrt.path);
    if (notAfter == null) return true;
    return shouldRenew(
      notAfter: notAfter,
      now: _now(),
      margin: Duration(days: renewMarginDays),
    );
  }

  Future<String?> _issueLeaf() async {
    final ext = leafExtensions(
      hostname: hostname,
      extraDns: extraDnsNames,
      ips: ipAddresses,
    );
    try {
      _serverExt.writeAsStringSync(ext);
    } catch (e) {
      return 'gagal menulis $caDir/server.ext: $e';
    }
    final csr = File('$caDir/server.csr');
    final keyGen =
        await _run(serverKeyGenArgs(opensslBinary, _serverKey.path));
    if (keyGen == null) {
      return 'openssl genpkey (server) gagal — periksa $caDir';
    }
    final csrGen = await _run(serverCsrArgs(
      opensslBinary,
      keyPath: _serverKey.path,
      csrPath: csr.path,
      hostname: hostname,
    ));
    if (csrGen == null) {
      return 'openssl req -new (CSR) gagal — periksa $caDir';
    }
    final sign = await _run(serverSignArgs(
      opensslBinary,
      csrPath: csr.path,
      caCrtPath: _caCrt.path,
      caKeyPath: _caKey.path,
      extPath: _serverExt.path,
      outPath: _serverCrt.path,
      days: leafValidityDays,
    ));
    if (sign == null) {
      return 'openssl x509 -req (signing) gagal — periksa $caDir';
    }
    try {
      _serverChain.writeAsStringSync(
        '${_serverCrt.readAsStringSync()}\n${_caCrt.readAsStringSync()}',
      );
    } catch (e) {
      return 'gagal menulis $caDir/server-chain.crt: $e';
    }
    try {
      await Process.run('chmod', <String>['600', _serverKey.path]);
    } catch (_) {
      // best-effort: lihat catatan chmod CA key
    }
    try {
      if (csr.existsSync()) csr.deleteSync();
    } catch (_) {
      // best-effort: CSR sisa boleh tertinggal
    }
    return null;
  }

  Future<DateTime?> _certNotAfter(String path) async {
    final out = await _run(
      endDateArgs(opensslBinary, path),
    );
    if (out == null) return null;
    for (final line in out.split('\n')) {
      if (line.startsWith('notAfter=')) {
        return parseNotAfter(line.substring('notAfter='.length).trim());
      }
    }
    return null;
  }
}

/// docs/82 — apakah sertifikat perlu di-renew: sudah kedaluwarsa atau sisa
/// umur di bawah [margin]. Murni, deterministik (waktu di-inject).
bool shouldRenew({
  required DateTime notAfter,
  required DateTime now,
  required Duration margin,
}) {
  return notAfter.isBefore(now.add(margin));
}

/// docs/82 — parse `notAfter` format openssl
/// (`Dec 31 23:59:59 2027 GMT`, hari satu digit berawalan spasi).
/// Return null bila format tidak dikenal (fail-closed → dianggap renew).
DateTime? parseNotAfter(String value) {
  const months = <String, int>{
    'Jan': 1,
    'Feb': 2,
    'Mar': 3,
    'Apr': 4,
    'May': 5,
    'Jun': 6,
    'Jul': 7,
    'Aug': 8,
    'Sep': 9,
    'Oct': 10,
    'Nov': 11,
    'Dec': 12,
  };
  final m = RegExp(
    r'^([A-Z][a-z]{2})\s+(\d{1,2})\s+(\d{2}):(\d{2}):(\d{2})\s+(\d{4})\s+GMT$',
  ).firstMatch(value.trim());
  if (m == null) return null;
  final month = months[m.group(1)!];
  if (month == null) return null;
  return DateTime.utc(
    int.parse(m.group(6)!),
    month,
    int.parse(m.group(2)!),
    int.parse(m.group(3)!),
    int.parse(m.group(4)!),
    int.parse(m.group(5)!),
  );
}

/// docs/82 — isi file extension leaf: SAN (hostname + extra + IP), EKU
/// serverAuth. Chrome/menurut spesifikasi modern menolak sertifikat tanpa
/// SAN — hostname utama SELALU didahulukan.
String leafExtensions({
  required String hostname,
  List<String> extraDns = const <String>['localhost'],
  List<String> ips = const <String>[],
}) {
  final san = <String>[
    'DNS:$hostname',
    for (final d in extraDns) if (d.trim().isNotEmpty) 'DNS:${d.trim()}',
    for (final ip in ips)
      if (ip.trim().isNotEmpty) 'IP:${ip.trim()}',
  ].join(',');
  return '''
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=$san
''';
}

/// Argumen command openssl — fungsi murni (dapat diuji tanpa eksekusi).

List<String> caKeyGenArgs(String opensslBinary, String keyPath) => <String>[
      'genpkey',
      '-algorithm',
      'EC',
      '-pkeyopt',
      'ec_paramgen_curve:P-256',
      '-out',
      keyPath,
    ];

List<String> caSelfSignArgs(
  String opensslBinary, {
  required String keyPath,
  required String outPath,
  required int days,
}) =>
    <String>[
      'req',
      '-x509',
      '-new',
      '-key',
      keyPath,
      '-sha256',
      '-days',
      '$days',
      '-subj',
      '/CN=Tiko Local CA/O=Tiko-Agent',
      '-addext',
      'basicConstraints=critical,CA:TRUE',
      '-addext',
      'keyUsage=critical,keyCertSign,cRLSign',
      '-out',
      outPath,
    ];

List<String> serverKeyGenArgs(String opensslBinary, String keyPath) =>
    caKeyGenArgs(opensslBinary, keyPath);

List<String> serverCsrArgs(
  String opensslBinary, {
  required String keyPath,
  required String csrPath,
  required String hostname,
}) =>
    <String>[
      'req',
      '-new',
      '-key',
      keyPath,
      '-subj',
      '/CN=$hostname',
      '-out',
      csrPath,
    ];

List<String> serverSignArgs(
  String opensslBinary, {
  required String csrPath,
  required String caCrtPath,
  required String caKeyPath,
  required String extPath,
  required String outPath,
  required int days,
}) =>
    <String>[
      'x509',
      '-req',
      '-in',
      csrPath,
      '-CA',
      caCrtPath,
      '-CAkey',
      caKeyPath,
      '-CAcreateserial',
      '-days',
      '$days',
      '-sha256',
      '-extfile',
      extPath,
      '-out',
      outPath,
    ];

List<String> endDateArgs(String opensslBinary, String certPath) => <String>[
      'x509',
      '-enddate',
      '-noout',
      '-in',
      certPath,
    ];
