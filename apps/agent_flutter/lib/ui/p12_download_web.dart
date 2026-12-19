import 'dart:convert';

import 'package:web/web.dart' as web;

Future<String> _downloadBase64(
  String filename,
  String content,
  String mime,
) async {
  final anchor = web.HTMLAnchorElement()
    ..href = 'data:$mime;base64,$content'
    ..download = filename;
  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();
  return '';
}

/// Web: unduh bundel .p12 via anchor element dengan atribut `download`
/// (data URI tidak diblokir bila lewat anchor click, bukan navigasi
/// top-level). Return string kosong — tidak ada path di web.
Future<String> downloadP12(String filename, String base64Content) =>
    _downloadBase64(filename, base64Content, 'application/x-pkcs12');

Future<String> downloadMobileConfig(String filename, String profile) =>
    _downloadBase64(
      filename,
      base64Encode(utf8.encode(profile)),
      'application/x-apple-aspen-config',
    );
