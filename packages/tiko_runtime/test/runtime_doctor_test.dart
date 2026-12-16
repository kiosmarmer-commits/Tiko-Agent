import 'dart:io';

import 'package:test/test.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  test('runtime refuses to execute with a fatal configuration by default', () async {
    final temp = await Directory.systemTemp.createTemp('tiko_config_guard_');
    addTearDown(() => temp.delete(recursive: true));
    final config = File('${temp.path}/broken.yaml');
    await config.writeAsString('providers: [not-a-map]');

    await expectLater(
      TikoRuntime.create(configPath: config.path),
      throwsA(isA<ConfigValidationException>()),
    );
  });

  test('doctor checks host even when YAML configuration is invalid', () async {
    final temp = await Directory.systemTemp.createTemp('tiko_doctor_');
    addTearDown(() => temp.delete(recursive: true));
    final config = File('${temp.path}/broken.yaml');
    await config.writeAsString('storage: [this is not valid: yaml');

    final runtime = await TikoRuntime.create(configPath: config.path, allowInvalidConfig: true);
    addTearDown(runtime.approvals.close);
    addTearDown(runtime.events.close);

    final checks = await runtime.doctor(localProbe: () async => const []);
    final names = checks.map((check) => check.name).toSet();

    expect(checks.any((check) => check.name.startsWith('config ')), isTrue);
    expect(names, containsAll([
      'resource_profile',
      'ram',
      'disk',
      'termux',
      'sqlite_native',
      'network',
      'offline_queue',
      'workspace',
      'data_dir',
      'memory',
      'sandbox',
    ]));
  });

  test('doctor melaporkan env_manifest yang belum terpenuhi (F3)', () async {
    final temp = await Directory.systemTemp.createTemp('tiko_doctor_env_');
    addTearDown(() => temp.delete(recursive: true));
    final config = File('${temp.path}/broken.yaml');
    // workspace: . → root workspace = direktori config (temp).
    await config.writeAsString('workspace: .\nstorage: [this is not valid: yaml');
    await File('${temp.path}/tiko.env.yaml').writeAsString(
      'binaries:\n  - biner-tidak-ada-doctor-xyz\n',
    );

    final runtime = await TikoRuntime.create(configPath: config.path, allowInvalidConfig: true);
    addTearDown(runtime.approvals.close);
    addTearDown(runtime.events.close);

    final checks = await runtime.doctor(localProbe: () async => const []);
    final env = checks.firstWhere((check) => check.name == 'env_manifest');
    expect(env.status, CheckStatus.warn);
    expect(env.detail, contains('biner-tidak-ada-doctor-xyz'));
  });

  test('doctor: tanpa tiko.env.yaml → env_manifest ok (opsional)', () async {
    final temp = await Directory.systemTemp.createTemp('tiko_doctor_env2_');
    addTearDown(() => temp.delete(recursive: true));
    final config = File('${temp.path}/broken.yaml');
    await config.writeAsString('workspace: .\nstorage: [this is not valid: yaml');

    final runtime = await TikoRuntime.create(configPath: config.path, allowInvalidConfig: true);
    addTearDown(runtime.approvals.close);
    addTearDown(runtime.events.close);

    final checks = await runtime.doctor(localProbe: () async => const []);
    final env = checks.firstWhere((check) => check.name == 'env_manifest');
    expect(env.status, CheckStatus.ok);

    // docs/99 — check tokenizer baru: heuristik bila vocab belum dipasang.
    final tokenizer = checks.firstWhere((check) => check.name == 'tokenizer');
    expect(tokenizer.status, CheckStatus.warn);
    expect(tokenizer.detail, contains('heuristik'));
  });

  test('doctor: tanpa provider + server lokal terdeteksi → saran tiko setup (docs/98)', () async {
    final temp = await Directory.systemTemp.createTemp('tiko_doctor_local_');
    addTearDown(() => temp.delete(recursive: true));
    final config = File('${temp.path}/broken.yaml');
    await config.writeAsString('workspace: .\nstorage: [this is not valid: yaml');

    final runtime = await TikoRuntime.create(configPath: config.path, allowInvalidConfig: true);
    addTearDown(runtime.approvals.close);
    addTearDown(runtime.events.close);

    final checks = await runtime.doctor(
      localProbe: () async => [
        (
          const OnboardingSuggestion(
            providerType: 'lmstudio',
            label: 'LM Studio',
            reason: 'endpoint http://127.0.0.1:1234/v1 merespons',
          ),
          ['qwen2.5-7b-instruct'],
        ),
      ],
    );
    final provider = checks.firstWhere((check) => check.name == 'provider');
    expect(provider.status, CheckStatus.warn);
    expect(provider.detail, contains('LM Studio (lmstudio)'));
    expect(provider.detail, contains('tiko setup'));
  });
}
