import 'dart:convert';
import 'dart:io';

import 'package:agent_security/agent_security.dart';
import 'package:test/test.dart';
import 'package:tiko/credential_cli.dart';

void main() {
  late Directory tmp;
  late String defaultHome;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('credential_cli_test');
    defaultHome = '${tmp.path}/home';
    Directory(defaultHome).createSync(recursive: true);
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  Map<String, String> env() => {'TIKO_HOME': defaultHome};

  final outBuf = StringBuffer();
  final errBuf = StringBuffer();

  Future<int> run(
    List<String> args, {
    bool jsonOut = false,
    String? profile,
    Map<String, String> extraEnv = const {},
  }) =>
      runCredentialCommand(
        args: args,
        jsonOut: jsonOut,
        env: {...env(), ...extraEnv},
        profile: profile,
        interactive: false,
        out: outBuf.writeln,
        errOut: errBuf.writeln,
      );

  Future<String> seed() async {
    final storage = '$defaultHome/data/credentials.json';
    final mgr = CredentialManager(storagePath: storage);
    await mgr.initialize();
    await mgr.addCredential(provider: 'openai', key: 'sk-xyz-secret');
    return storage;
  }

  test('list menampilkan storage default + key dimasked', () async {
    await seed();
    final code = await run(['list']);
    expect(code, 0);
    final out = outBuf.toString();
    expect(out, contains('sk****et'));
    expect(out.contains('sk-xyz-secret'), isFalse);
  });

  test('--profile memakai home profil (fallback: profil tidak dikenal)', () async {
    final code = await run(['list'], profile: 'tak-ada');
    expect(code, 1);
  });

  test('show by provider dan id tidak dikenal -> exit 1', () async {
    await seed();
    final code = await run(['show', 'openai']);
    expect(code, 0);
    expect(outBuf.toString(), contains('sk****et'));

    final code2 = await run(['show', 'nope']);
    expect(code2, 1);
    expect(errBuf.toString(), contains('tidak dikenal'));
  });

  test('rotate menyetel ulang usia TTL (terlihat di file)', () async {
    await seed();
    final raw =
        jsonDecode(File('$defaultHome/data/credentials.json').readAsStringSync())
            as Map<String, dynamic>;
    final id = ((raw['openai'] as List).first as Map<String, dynamic>)['id']
        as String;
    final code = await run(['rotate', id]);
    expect(code, 0);
    final after =
        jsonDecode(File('$defaultHome/data/credentials.json').readAsStringSync())
            as Map<String, dynamic>;
    final entry = (after['openai'] as List).first as Map<String, dynamic>;
    final createdAt = DateTime.parse(entry['createdAt'] as String);
    expect(
      DateTime.now().toUtc().difference(createdAt).inMinutes,
      lessThan(5),
    );
  });

  test('revoke non-interaktif wajib --yes; --yes menghapus entri', () async {
    await seed();
    final codeNo = await run(['revoke', 'x']);
    expect(codeNo, 2);
    final raw =
        jsonDecode(File('$defaultHome/data/credentials.json').readAsStringSync())
            as Map<String, dynamic>;
    final id = ((raw['openai'] as List).first as Map<String, dynamic>)['id']
        as String;
    final code = await run(['revoke', id, '--yes']);
    expect(code, 0);
    final after =
        jsonDecode(File('$defaultHome/data/credentials.json').readAsStringSync())
            as Map<String, dynamic>;
    expect((after['openai'] as List).isEmpty, isTrue);
  });

  test('sub-perintah tidak dikenal -> exit 2', () async {
    final code = await run(['hocus']);
    expect(code, 2);
  });
}
