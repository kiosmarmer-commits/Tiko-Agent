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
import 'dart:math';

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
  ///
  /// docs/127 — [trustClientCerts] true menambahkan root CA ke trust store
  /// konteks sehingga sertifikat klien yang diterbitkan [issueClientCert]
  /// terverifikasi saat listener di-bind dengan
  /// `requestClientCertificate: true` (enforcement mTLS di lapisan
  /// `HttpApiServer.requireMtls`; `HttpServer.bindSecure` hanya bisa
  /// *meminta* sertifikat, penolakan tanpa sertifikat dilakukan handler).
  SecurityContext buildSecurityContext({bool trustClientCerts = false}) {
    final ctx = SecurityContext();
    ctx.useCertificateChain(_serverChain.path);
    ctx.usePrivateKey(_serverKey.path);
    if (trustClientCerts) {
      ctx.setTrustedCertificates(_caCrt.path);
    }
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

  // ----------------------------------------------------------------
  // docs/83 — sertifikat klien (issuance per perangkat) + profil iOS
  // ----------------------------------------------------------------

  Directory get _clientsDir => Directory('$caDir/clients');

  String _clientBase(String deviceId) =>
      '$_clientsDirPath/${clientCertSlug(deviceId)}';

  String get _clientsDirPath => '$caDir/clients';

  /// PEM → base64 DER (payload profil iOS). Null bila CA belum siap.
  String? caCertDerBase64() {
    final pem = caCertPem();
    if (pem == null) return null;
    return pemToDerBase64(pem);
  }

  /// Profil .mobileconfig iOS membungkus root CA (publik, pra-trust).
  String? iosMobileconfig({String profileName = 'Tiko Local CA'}) {
    final pem = caCertPem();
    if (pem == null) return null;
    return buildIosMobileconfig(caPem: pem, profileName: profileName);
  }

  /// docs/84 — profil .mobileconfig iOS yang membungkus root CA **plus**
  /// identitas klien (PKCS#12 berisi key privat + sertifikat, payload
  /// `com.apple.security.pkcs12`). Identitas = key privat: profil ini
  /// HANYA boleh disajikan lewat endpoint ter-autentikasi, jangan publik.
  /// Gagal (CA belum siap / issuance gagal) → [StateError] (fail-closed,
  /// gateway menerjemahkan jadi 502). [p12Password] kosong diperbolehkan.
  Future<String> clientMobileconfig({
    required String deviceId,
    int days = 365,
    String p12Password = '',
    String profileName = 'Tiko Local CA',
  }) async {
    final error = await issueClientCert(
      deviceId: deviceId,
      days: days,
      p12Password: p12Password,
    );
    if (error != null) throw StateError(error);
    final slug = clientCertSlug(deviceId);
    final p12 = File('$_clientsDirPath/$slug.p12');
    final pem = caCertPem();
    if (pem == null) throw StateError('CA belum siap — jalankan ensure()');
    if (!p12.existsSync()) {
      throw StateError('PKCS#12 klien tidak ditemukan: $slug.p12');
    }
    return buildIosMobileconfig(
      caPem: pem,
      profileName: profileName,
      clientP12Base64: base64Encode(p12.readAsBytesSync()),
      clientP12Password: p12Password,
    );
  }

  /// docs/83 — terbitkan (atau perbarui) sertifikat klien untuk
  /// [deviceId]: EC P-256, EKU clientAuth, + bundel PKCS#12 (PFX) untuk
  /// import Windows/macOS/iOS. Return null bila sukses, pesan error bila
  /// gagal (fail-closed; openssl wajib — [ensure] harus sudah sukses).
  Future<String?> issueClientCert({
    required String deviceId,
    int days = 365,
    String p12Password = '',
  }) async {
    final slug = clientCertSlug(deviceId);
    if (slug.isEmpty) return 'device_id tidak valid';
    if (!_caCrt.existsSync() || !_caKey.existsSync()) {
      return 'CA belum siap — jalankan ensure() lebih dulu';
    }
    try {
      _clientsDir.createSync(recursive: true);
    } catch (e) {
      return 'gagal membuat ${_clientsDirPath}: $e';
    }
    final base = _clientBase(deviceId);
    final key = File('$base.key');
    final csr = File('$base.csr');
    final crt = File('$base.crt');
    final ext = File('$base.ext');
    final p12 = File('$base.p12');
    try {
      ext.writeAsStringSync(clientCertExtensions());
    } catch (e) {
      return 'gagal menulis $base.ext: $e';
    }
    final keyGen = await _run(serverKeyGenArgs(opensslBinary, key.path));
    if (keyGen == null) return 'openssl genpkey (klien) gagal — periksa $caDir';
    final csrGen = await _run(serverCsrArgs(
      opensslBinary,
      keyPath: key.path,
      csrPath: csr.path,
      hostname: slug,
    ));
    if (csrGen == null) return 'openssl req -new (klien) gagal — periksa $caDir';
    final sign = await _run(serverSignArgs(
      opensslBinary,
      csrPath: csr.path,
      caCrtPath: _caCrt.path,
      caKeyPath: _caKey.path,
      extPath: ext.path,
      outPath: crt.path,
      days: days,
    ));
    if (sign == null) {
      return 'openssl x509 -req (klien) gagal — periksa $caDir';
    }
    final bundle = await _run(pkcs12ExportArgs(
      opensslBinary,
      keyPath: key.path,
      certPath: crt.path,
      caCrtPath: _caCrt.path,
      outPath: p12.path,
      password: p12Password,
      friendlyName: deviceId,
    ));
    if (bundle == null) return 'openssl pkcs12 (klien) gagal — periksa $caDir';
    try {
      await Process.run('chmod', <String>['600', key.path]);
    } catch (_) {
      // best-effort: filesystem tanpa mode (mis. FAT) — direktori privat
    }
    try {
      if (csr.existsSync()) csr.deleteSync();
    } catch (_) {
      // best-effort: CSR sisa boleh tertinggal
    }
    return null;
  }

  // ------------------------------------------------------------------
  // docs/84 — device auth proof-of-possession (PoP)
  //
  // docs/127 — enforcement mTLS di listener dilakukan lewat
  // `HttpServer.bindSecure(requestClientCertificate: true)` +
  // `HttpRequest.certificate` (tersedia di Dart 3.13+); verifikasi
  // proof-of-possession di lapisan API tetap dipakai sebagai faktor
  // autentikasi aplikasi (bukan pengganti mTLS): perangkat
  // meminta nonce sekali-pakai, menandatanganinya dengan key privat
  // klien (diterbitkan via [issueClientCert]), dan gateway memverifikasi
  // signature terhadap pubkey di clients/<slug>.crt. Nonce TTL pendek,
  // sekali-pakai, in-memory.
  // ------------------------------------------------------------------

  static const Duration challengeTtl = Duration(seconds: 300);
  static const int _maxChallenges = 256;

  final _challenges = <String, DateTime>{};
  final _pubkeyCache = <String, String>{};
  final Random _random = Random.secure();

  /// Terbitkan nonce sekali-pakai untuk [deviceId]. Challenge publik
  /// (bukan rahasia); yang dijaga adalah key privat perangkat.
  Map<String, dynamic> issueChallenge({required String deviceId}) {
    final slug = clientCertSlug(deviceId);
    if (slug.isEmpty) {
      throw ArgumentError('device_id tidak valid');
    }
    final now = _now();
    _challenges.removeWhere((_, exp) => now.isAfter(exp));
    while (_challenges.length >= _maxChallenges) {
      _challenges.remove(_challenges.keys.first);
    }
    final nonce = base64UrlEncode(
      List<int>.generate(32, (_) => _random.nextInt(256)),
    );
    _challenges[nonce] = now.add(challengeTtl);
    return {
      'device_id': slug,
      'nonce': nonce,
      'expires_at': _challenges[nonce]!.toIso8601String(),
    };
  }

  /// Verifikasi proof: [nonce] masih valid + signature base64 (bytes
  /// nonce UTF-8) cocok dengan pubkey sertifikat klien [deviceId].
  /// Nonce dikonsumsi sekali-pakai — replay ditolak.
  Future<bool> verifyProof({
    required String deviceId,
    required String nonce,
    required String signatureBase64,
  }) async {
    final slug = clientCertSlug(deviceId);
    if (slug.isEmpty || nonce.isEmpty || signatureBase64.isEmpty) return false;
    final exp = _challenges.remove(nonce);
    if (exp == null || _now().isAfter(exp)) return false;
    final crt = File('$_clientsDirPath/$slug.crt');
    if (!crt.existsSync()) return false;
    final pubkey = await _clientPubkey(slug, crt);
    if (pubkey == null) return false;
    late final List<int> signature;
    try {
      signature = base64Decode(signatureBase64);
    } on FormatException {
      return false;
    }
    final tmp = Directory.systemTemp.createTempSync('tiko-pop-');
    try {
      final nonceFile = File('${tmp.path}/nonce.bin');
      final sigFile = File('${tmp.path}/sig.bin');
      final keyFile = File('${tmp.path}/pubkey.pem');
      nonceFile.writeAsBytesSync(utf8.encode(nonce));
      sigFile.writeAsBytesSync(signature);
      keyFile.writeAsStringSync(pubkey);
      final result = await Process.run(
        opensslBinary,
        <String>[
          'dgst',
          '-sha256',
          '-verify',
          keyFile.path,
          '-signature',
          sigFile.path,
          nonceFile.path,
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      return result.exitCode == 0;
    } catch (_) {
      return false;
    } finally {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {
        // best-effort: file tmp sekali-pakai tidak sensitif (nonce publik)
      }
    }
  }

  /// Ekstrak pubkey PEM dari sertifikat klien (cache per slug — file .crt
  /// hanya berubah saat re-issuance dengan slug sama; TTL cache tidak
  /// dibutuhkan karena re-issuance membuat file baru dengan pubkey baru,
  /// dan cache ini hidup selama proses daemon).
  Future<String?> _clientPubkey(String slug, File crt) async {
    final cached = _pubkeyCache[slug];
    if (cached != null) return cached;
    final out = await Process.run(
      opensslBinary,
      <String>['x509', '-pubkey', '-noout', '-in', crt.path],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (out.exitCode != 0) return null;
    final pem = '${out.stdout}';
    if (!pem.contains('BEGIN PUBLIC KEY')) return null;
    _pubkeyCache[slug] = pem;
    return pem;
  }

  /// docs/83 — daftar sertifikat klien yang telah diterbitkan (metadata
  /// publik: slug, kedaluwarsa; TANPA key/p12).
  Future<List<Map<String, dynamic>>> listClientCerts() async {
    if (!_clientsDir.existsSync()) return const <Map<String, dynamic>>[];
    final out = <Map<String, dynamic>>[];
    final entries = _clientsDir.listSync()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final entry in entries) {
      if (entry is! File || !entry.path.endsWith('.crt')) continue;
      final slug = entry.uri.pathSegments.last.replaceAll('.crt', '');
      final notAfter = await _certNotAfter(entry.path);
      out.add({
        'device_id': slug,
        'not_after': notAfter?.toIso8601String(),
        'expired': notAfter == null || notAfter.isBefore(_now()),
      });
    }
    return out;
  }

  /// docs/83 — status agregat TLS untuk endpoint /v1/tls/status (metadata
  /// publik, tanpa path key).
  Future<Map<String, dynamic>> status({
    required bool tlsEnabled,
    required int tlsPort,
    required bool clientCertsEnabled,
    String? hostname,
  }) async {
    final ca = await caNotAfter();
    final leaf = await leafNotAfter();
    final now = _now();
    return {
      'enabled': tlsEnabled,
      'hostname': hostname,
      'tls_port': tlsPort,
      'client_certs': clientCertsEnabled,
      'ca_not_after': ca?.toIso8601String(),
      'leaf_not_after': leaf?.toIso8601String(),
      'ca_days_left':
          ca == null ? null : ca.difference(now).inDays,
      'leaf_days_left':
          leaf == null ? null : leaf.difference(now).inDays,
      'renew_margin_days': renewMarginDays,
    };
  }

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

// ---------------------------------------------------------------------
// docs/83 — sertifikat klien (mTLS issuance) + profil iOS + PKCS#12
// ---------------------------------------------------------------------

/// docs/83 — slug deterministik untuk nama file klien dari device_id.
String clientCertSlug(String deviceId) {
  var slug = deviceId
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9._-]'), '-')
      .replaceAll(RegExp(r'-{2,}'), '-')
      .replaceAll(RegExp(r'\.{2,}'), '.');
  return slug.replaceAll(RegExp(r'^[-.]+|[-.]+$'), '');
}

/// docs/83 — konversi PEM → base64 DER (payload profil iOS / mobileconfig).
/// Murni: buang baris header/footer dan newline; `base64.normalize`
/// menambah padding bila input DER bukan kelipatan 4.
String pemToDerBase64(String pem) {
  final body = pem
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty && !l.startsWith('-----'))
      .join();
  return base64Encode(base64Decode(base64.normalize(body)));
}

/// docs/83 — escape teks untuk XML plist profil iOS.
String plistEscape(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

/// docs/83 — ekstensi sertifikat KLIEN: EKU clientAuth (bukan serverAuth).
String clientCertExtensions() {
  return '''
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyEncipherment
extendedKeyUsage=clientAuth
''';
}

/// Argumen command openssl untuk PKCS#12 (PFX) — bundel key + cert + CA.
List<String> pkcs12ExportArgs(
  String opensslBinary, {
  required String keyPath,
  required String certPath,
  required String caCrtPath,
  required String outPath,
  required String password,
  required String friendlyName,
}) =>
    <String>[
      'pkcs12',
      '-export',
      '-inkey',
      keyPath,
      '-in',
      certPath,
      '-certfile',
      caCrtPath,
      '-name',
      friendlyName,
      '-passout',
      'pass:$password',
      '-out',
      outPath,
    ];

/// docs/83 — profil konfigurasi iOS (.mobileconfig) yang membungkus
/// sertifikat root CA (payload `com.apple.security.root`). Instalasi tetap
/// butuh konfirmasi user di perangkat (by design iOS); deterministik —
/// UUID payload konstanta, tanpa random. docs/84: bila [clientP12Base64]
/// diisi, satu payload tambahan `com.apple.security.pkcs12` (identitas
/// klien) ikut dibungkus — profil gabungan hanya untuk jalur ter-autentikasi.
String buildIosMobileconfig({
  required String caPem,
  String profileName = 'Tiko Local CA',
  String profileDescription =
      'Akar kepercayaan HTTPS dashboard Tiko (docs/82-83)',
  String clientP12Base64 = '',
  String clientP12Password = '',
}) {
  final der = pemToDerBase64(caPem);
  final name = plistEscape(profileName);
  final desc = plistEscape(profileDescription);
  final identityPayload = clientP12Base64.isEmpty
      ? ''
      : '''
    <dict>
      <key>PayloadType</key>
      <string>com.apple.security.pkcs12</string>
      <key>PayloadIdentifier</key>
      <string>id.tiko.client-identity</string>
      <key>PayloadUUID</key>
      <string>5449-4B4F-4944-454E-41</string>
      <key>PayloadVersion</key>
      <integer>1</integer>
      <key>PayloadDisplayName</key>
      <string>$name</string>
      <key>PayloadDescription</key>
      <string>Identitas klien mTLS dashboard Tiko (docs/84)</string>
      <key>PayloadContent</key>
      <data>$clientP12Base64</data>
      <key>Password</key>
      <string>${plistEscape(clientP12Password)}</string>
    </dict>
''';
  return '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>PayloadContent</key>
  <array>
    <dict>
      <key>PayloadType</key>
      <string>com.apple.security.root</string>
      <key>PayloadIdentifier</key>
      <string>id.tiko.local-ca</string>
      <key>PayloadUUID</key>
      <string>5449-4B4F-544C-4F43-41</string>
      <key>PayloadVersion</key>
      <integer>1</integer>
      <key>PayloadDisplayName</key>
      <string>$name</string>
      <key>PayloadDescription</key>
      <string>$desc</string>
      <key>PayloadContent</key>
      <data>$der</data>
    </dict>
$identityPayload  </array>
  <key>PayloadDisplayName</key>
  <string>$name</string>
  <key>PayloadIdentifier</key>
  <string>id.tiko.local-ca.profile</string>
  <key>PayloadType</key>
  <string>Configuration</string>
  <key>PayloadUUID</key>
  <string>5449-4B4F-544C-4F43-41</string>
  <key>PayloadVersion</key>
  <integer>1</integer>
</dict>
</plist>
''';
}
