import 'dart:io';

import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

/// DaemonManager.start: penolakan lebih awal saat port sudah dipakai
/// endpoint sehat milik proses lain (regresi false positive "running: true"
/// yang pernah terjadi saat daemon orphan memegang port 8787).
void main() {
  test('start menolak dengan port_in_use saat port dipakai proses lain',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      req.response.statusCode = HttpStatus.ok;
      await req.response.close();
    });

    final temp = await Directory.systemTemp.createTemp('daemon-start-test');
    addTearDown(() => temp.delete(recursive: true));
    final manager = DaemonManager(
      dataDir: '${temp.path}/data',
      apiPort: server.port,
      configPath: '${temp.path}/config/agent.yaml',
    );

    final result = await manager.start();
    expect(result['running'], isFalse);
    expect(result['action'], 'port_in_use');
    expect(
      result['detail'],
      contains('port ${server.port} sudah dipakai proses lain'),
    );
    // Start yang ditolak tidak boleh membuat lock atau spawn proses baru.
    expect(File('${temp.path}/data/tiko.lock').existsSync(), isFalse);
  });
}
