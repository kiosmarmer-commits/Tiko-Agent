import 'dart:io';

import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

/// R5 config migrations (docs/26 §6): framework `schema_version` — migrasi
/// v0→v1, fail-closed untuk config lebih baru, tulis ulang atomik.
void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('config-migrations-');
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  test('migrateConfigYaml: config tanpa schema_version → v1', () {
    final result = migrateConfigYaml('profile: default\n');
    expect(result, isNotNull);
    final (text, applied) = result!;
    expect(applied, ['v1']);
    expect(text, contains('schema_version: 1'));
  });

  test('migrateConfigYaml: config sudah v1 → tanpa perubahan', () {
    final text = 'profile: default\nschema_version: 1\n';
    final result = migrateConfigYaml(text);
    final (out, applied) = result!;
    expect(applied, isEmpty);
    expect(out, text);
  });

  test('migrateConfigYaml: config lebih baru → null (fail-closed)', () {
    expect(migrateConfigYaml('schema_version: 99\n'), isNull);
  });

  test('migrateConfigYaml: schema_version rusak diganti, bukan diduplikasi',
      () {
    final result = migrateConfigYaml('profile: default\nschema_version: abc\n');
    expect(result, isNotNull);
    final (text, applied) = result!;
    expect(applied, ['v1']);
    expect('schema_version: 1'.allMatches(text).length, 1);
    expect(text.contains('schema_version: abc'), isFalse);
  });

  test('TikoConfig.load: config dengan schema_version rusak tetap termuat',
      () async {
    final path = '${temp.path}/agent-corrupt-version.yaml';
    await File(path).writeAsString(
      'profile: default\nworkspace: "."\nschema_version: abc\n',
    );
    final (cfg, issues) = TikoConfig.load(path);
    expect(cfg.profile, 'default');
    expect(issues.any((i) => i.fatal), isFalse);
    final text = await File(path).readAsString();
    expect('schema_version: 1'.allMatches(text).length, 1);
  });

  test('migrateConfigFile: file lama termigrasi atomik dan tetap valid',
      () async {
    final path = '${temp.path}/agent.yaml';
    await File(path).writeAsString('profile: default\nworkspace: "."\n');
    final applied = migrateConfigFile(path);
    expect(applied, ['v1']);
    final text = await File(path).readAsString();
    expect(text, contains('schema_version: 1'));
    expect(await File('$path.tmp').exists(), isFalse);

    final (cfg, issues) = TikoConfig.load(path);
    expect(cfg.profile, 'default');
    expect(issues.any((i) => i.fatal), isFalse);
  });

  test('TikoConfig.load: config lama termigrasi + issue migrasi tercatat',
      () async {
    final path = '${temp.path}/agent-legacy.yaml';
    await File(path).writeAsString('profile: default\nworkspace: "."\n');
    final (cfg, issues) = TikoConfig.load(path);
    expect(cfg.profile, 'default');
    expect(issues.any((i) => i.fatal), isFalse);
    expect(
      issues.any((i) => i.message.contains('migrasi skema diterapkan: v1')),
      isTrue,
    );
    expect(await File(path).readAsString(), contains('schema_version: 1'));
  });

  test('TikoConfig.load: config lebih baru dari runtime → issue fatal',
      () async {
    final path = '${temp.path}/agent-future.yaml';
    await File(path).writeAsString('profile: default\nschema_version: 99\n');
    final (_, issues) = TikoConfig.load(path);
    expect(issues.where((i) => i.fatal), isNotEmpty);
  });

  test('TikoConfig.load: config v1 berjalan normal tanpa issue migrasi',
      () async {
    final path = '${temp.path}/agent-v1.yaml';
    await File(path).writeAsString(
      'profile: default\nworkspace: "."\nschema_version: 1\n',
    );
    final (cfg, issues) = TikoConfig.load(path);
    expect(cfg.profile, 'default');
    expect(issues, isEmpty);
  });
}
