/// Unduh bundel .p12 sertifikat klien (docs/83) — conditional import:
/// web memakai anchor `package:web` (data URI + atribut download), IO
/// menyimpan ke file sementara dan mengembalikan path-nya.
library;

export 'p12_download_io.dart'
    if (dart.library.js_interop) 'p12_download_web.dart';
