import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../bin/agentd.dart';

void main() {
  late Directory temp;
  late String configPath;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko_backup_restore_');
    configPath = '${temp.path}/agent.yaml';
    await File(configPath).writeAsString('''
profile: default
workspace: "."
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
''');
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  test('export + list: snapshot tercantum di daftar backup', () async {
    final exported = await exportBackup(temp.path, configPath);
    expect(exported['ok'], true);
    final backups = await listBackups(temp.path);
    expect(backups, isNotEmpty);
    expect(backups.first, startsWith('config-'));
    expect(File('${temp.path}/backups/${backups.first}').existsSync(), true);
  });

  test('restore: config kembali ke isi snapshot + revisi baru', () async {
    final exported = await exportBackup(temp.path, configPath);
    final backupName =
        (exported['backups'] as List).first as String;

    await File(configPath).writeAsString('''
profile: diganti
workspace: "."
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
''');

    final result = await restoreBackup(temp.path, configPath, backupName);
    expect(result['ok'], true);
    expect(result['restored_from'], backupName);
    expect(result['revision'], greaterThan(0));

    final restored = await File(configPath).readAsString();
    expect(RegExp(r'profile:? "?default"?').hasMatch(restored), true);
    expect(restored, isNot(contains('diganti')));
  });

  test('restore: path traversal / nama invalid -> ArgumentError', () async {
    expect(
      () => restoreBackup(temp.path, configPath, '../agent.yaml'),
      throwsArgumentError,
    );
    expect(
      () => restoreBackup(temp.path, configPath, ''),
      throwsArgumentError,
    );
  });

  test('restore: backup tidak ada -> StateError', () async {
    expect(
      () => restoreBackup(temp.path, configPath, 'config-hilang.json'),
      throwsStateError,
    );
  });

  test('restore: snapshot tanpa config_yaml -> ArgumentError', () async {
    final bad = File('${temp.path}/backups/bad.json');
    await bad.create(recursive: true);
    await bad.writeAsString(jsonEncode({'note': 'tanpa yaml'}));
    expect(
      () => restoreBackup(temp.path, configPath, 'bad.json'),
      throwsArgumentError,
    );
  });

  test('restore: snapshot yaml invalid -> ArgumentError, config utuh',
      () async {
    final bad = File('${temp.path}/backups/broken.json');
    await bad.create(recursive: true);
    await bad.writeAsString(jsonEncode({
      'config_yaml': 'providers:\n  chat: [invalid',
    }));
    final before = await File(configPath).readAsString();
    expect(
      () => restoreBackup(temp.path, configPath, 'broken.json'),
      throwsArgumentError,
    );
    expect(await File(configPath).readAsString(), before);
  });
}
