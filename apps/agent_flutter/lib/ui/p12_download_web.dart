import 'package:web/web.dart' as web;

/// Web: unduh bundel .p12 via anchor element dengan atribut `download`
/// (data URI tidak diblokir bila lewat anchor click, bukan navigasi
/// top-level). Return string kosong — tidak ada path di web.
Future<String> downloadP12(String filename, String base64Content) async {
  final anchor = web.HTMLAnchorElement()
    ..href = 'data:application/x-pkcs12;base64,$base64Content'
    ..download = filename;
  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();
  return '';
}
