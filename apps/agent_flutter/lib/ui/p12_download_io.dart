import 'dart:convert';
import 'dart:io';

Future<String> _writeSecureFile(String filename, List<int> bytes) async {
  final safeName = filename.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
  final dir = await Directory.systemTemp.createTemp('tiko_p12_');
  final file = File('${dir.path}/$safeName');
  await file.writeAsBytes(bytes, flush: true);
  try {
    await Process.run('chmod', <String>['600', file.path]);
  } catch (_) {
    // best-effort: filesystem tanpa mode (mis. FAT) — direktori privat user
  }
  return file.path;
}

/// IO: simpan bundel .p12 ke file sementara (chmod 600 best-effort) dan
/// kembalikan path; user mengambil file itu untuk import manual di
/// perangkat target.
Future<String> downloadP12(String filename, String base64Content) =>
    _writeSecureFile(filename, base64Decode(base64Content));

Future<String> downloadMobileConfig(String filename, String profile) =>
    _writeSecureFile(filename, utf8.encode(profile));
