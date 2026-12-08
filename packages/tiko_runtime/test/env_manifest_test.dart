import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// F3 (docs/36) — manifest environment opsional `tiko.env.yaml`.
void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('env-manifest-');
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  test('tanpa file → manifest null, error null (bukan masalah)', () {
    final load = EnvManifest.load(temp.path);
    expect(load.manifest, isNull);
    expect(load.error, isNull);
  });

  test('manifest ter-parse dan verify: binary/env/file', () async {
    await File('${temp.path}/tiko.env.yaml').writeAsString('''
binaries:
  - sh
  - biner-tidak-ada-xyz
env:
  - TIKO_ENV_MANIFEST_TEST_MISSING
files:
  - .env
  - data-dir-manifest/
''');
    await File('${temp.path}/.env').writeAsString('X=1');
    await Directory('${temp.path}/data-dir-manifest').create();

    final load = EnvManifest.load(temp.path);
    expect(load.error, isNull);
    final manifest = load.manifest!;
    expect(manifest.binaries, ['sh', 'biner-tidak-ada-xyz']);
    expect(manifest.envVars, ['TIKO_ENV_MANIFEST_TEST_MISSING']);
    expect(manifest.files, ['.env', 'data-dir-manifest/']);
    expect(manifest.isEmpty, isFalse);

    final checks = await manifest.verify(
      environment: {'PATH': '/usr/bin:/bin'},
    );
    final byName = {for (final c in checks) '${c.kind}:${c.name}': c};
    expect(byName['binary:sh']!.ok, isTrue); // sh ada di /usr/bin atau /bin
    expect(byName['binary:biner-tidak-ada-xyz']!.ok, isFalse);
    expect(byName['env:TIKO_ENV_MANIFEST_TEST_MISSING']!.ok, isFalse);

    final fileChecks =
        await manifest.verifyFiles(workspace: temp.path);
    final fileByName = {for (final c in fileChecks) c.name: c};
    expect(fileByName['.env']!.ok, isTrue);
    expect(fileByName['data-dir-manifest/']!.ok, isTrue);
  });

  test('env terisi non-kosong → ok', () async {
    await File('${temp.path}/tiko.env.yaml')
        .writeAsString('env:\n  - TIKO_ENV_MANIFEST_TEST_SET\n');
    final manifest = EnvManifest.load(temp.path).manifest!;
    final checks = await manifest.verify(
      environment: {
        'TIKO_ENV_MANIFEST_TEST_SET': 'nilainya',
        'PATH': '/usr/bin',
      },
    );
    expect(checks.single.ok, isTrue);
  });

  test('YAML invalid → error non-null, tidak melempar', () async {
    await File('${temp.path}/tiko.env.yaml')
        .writeAsString('binaries: [tidak: valid');
    final load = EnvManifest.load(temp.path);
    expect(load.manifest, isNull);
    expect(load.error, isNotNull);
  });

  test('manifest bukan mapping → error', () async {
    await File('${temp.path}/tiko.env.yaml').writeAsString('- a\n- b\n');
    final load = EnvManifest.load(temp.path);
    expect(load.manifest, isNull);
    expect(load.error, isNotNull);
  });

  test('file path di luar workspace ditolak (fail-closed)', () async {
    await File('${temp.path}/tiko.env.yaml')
        .writeAsString('files:\n  - ../../etc/passwd\n');
    final manifest = EnvManifest.load(temp.path).manifest!;
    final checks = await manifest.verifyFiles(workspace: temp.path);
    expect(checks.single.ok, isFalse);
    expect(checks.single.detail, contains('di luar workspace'));
  });
}
