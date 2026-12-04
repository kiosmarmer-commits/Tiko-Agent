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
hooks:
  - name: contoh
    type: command
    command: "true"
''');
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  test('export + list: snapshot tercantum di daftar backup dengan detail',
      () async {
    final exported = await exportBackup(temp.path, configPath);
    expect(exported['ok'], true);
    final list = await listBackups(temp.path);
    final backups = list['backups'] as List;
    expect(backups, isNotEmpty);
    expect('${backups.first}', startsWith('config-'));
    expect(File('${temp.path}/backups/${backups.first}').existsSync(), true);
    final details = list['details'] as List;
    final entry = details.first as Map<String, dynamic>;
    expect(entry['kind'], 'config');
    expect(entry['sections'], containsAll(['profile', 'providers', 'hooks']));
  });

  test('restore penuh: config kembali ke isi snapshot + revisi baru',
      () async {
    final exported = await exportBackup(temp.path, configPath);
    final backupName = (exported['backups'] as List).first as String;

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
    expect(result['sections'], isNull);
    expect(result['revision'], greaterThan(0));

    final restored = await File(configPath).readAsString();
    expect(RegExp(r'profile:? "?default"?').hasMatch(restored), true);
    expect(restored, isNot(contains('diganti')));
  });

  test('restore selektif: hanya section yang dipilih yang ditimpa',
      () async {
    final exported = await exportBackup(temp.path, configPath);
    final backupName = (exported['backups'] as List).first as String;

    await File(configPath).writeAsString('''
profile: diganti
workspace: lain
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
''');

    final result = await restoreBackup(
      temp.path,
      configPath,
      backupName,
      sections: ['profile'],
    );
    expect(result['ok'], true);
    expect(result['sections'], ['profile']);

    final restored = await File(configPath).readAsString();
    expect(RegExp(r'profile:? "?default"?').hasMatch(restored), true);
    expect(RegExp(r'workspace:? "?lain"?').hasMatch(restored), true,
        reason: 'section lain tidak boleh ikut ditimpa');
    expect(restored, isNot(contains('diganti')));
  });

  test('restore selektif: section tidak ada di backup -> ArgumentError',
      () async {
    final exported = await exportBackup(temp.path, configPath);
    final backupName = (exported['backups'] as List).first as String;
    expect(
      () => restoreBackup(
        temp.path,
        configPath,
        backupName,
        sections: ['tidak_ada'],
      ),
      throwsArgumentError,
    );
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

  test('data backup: export -> restore memulihkan file yang ada', () async {
    await Directory('${temp.path}/memories').create(recursive: true);
    await File('${temp.path}/sessions.json')
        .writeAsString('{"sessions": {"a": 1}}');
    await File('${temp.path}/layered_memory.json').writeAsString('{}');
    await File('${temp.path}/memories/MEMORY.md').writeAsString('# Memori\n');

    final exported = await exportDataBackup(temp.path);
    expect(exported['ok'], true);
    expect(exported['file_count'], 3);

    await File('${temp.path}/sessions.json').writeAsString('{"sessions": {}}');
    await File('${temp.path}/memories/MEMORY.md').writeAsString('kosong');

    final list = await listBackups(temp.path);
    final dataName = (list['backups'] as List)
        .map((n) => '$n')
        .firstWhere((n) => n.startsWith('data-'));

    final result = await restoreDataBackup(temp.path, dataName);
    expect(result['ok'], true);
    expect(result['restored'],
        containsAll(['sessions.json', 'memories/MEMORY.md']));
    expect(await File('${temp.path}/sessions.json').readAsString(),
        '{"sessions": {"a": 1}}');
    expect(await File('${temp.path}/memories/MEMORY.md').readAsString(),
        '# Memori\n');
  });

  test('data backup restore: key di luar whitelist di-skip', () async {
    final malicious = File('${temp.path}/backups/data-evil.json');
    await malicious.create(recursive: true);
    await malicious.writeAsString(jsonEncode({
      'files': {
        'sessions.json': 'ok',
        '../../../etc/passwd': 'nope',
      },
    }));
    final result = await restoreDataBackup(temp.path, 'data-evil.json');
    expect(result['restored'], ['sessions.json']);
    expect(result['skipped'], ['../../../etc/passwd']);
    expect(File('/etc/passwd').readAsStringSync().contains('nope'), false,
        reason: 'path traversal harus diblokir');
  });

  test('retensi: hanya keep snapshot terbaru per jenis', () async {
    final backupsDir = Directory('${temp.path}/backups');
    await backupsDir.create(recursive: true);
    for (var i = 0; i < 9; i++) {
      await File('${backupsDir.path}/config-2026-00$i.json')
          .writeAsString('{}');
      await File('${backupsDir.path}/data-2026-00$i.json')
          .writeAsString('{}');
    }
    final removed = await pruneBackups(temp.path, keep: 7);
    expect(removed, 4);
    final remaining = backupsDir.listSync().length;
    expect(remaining, 14);
  });
}
