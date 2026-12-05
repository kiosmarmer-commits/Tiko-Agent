import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

const _validDefJson = '''
```json
{"name":"made_word_count","description":"Menghitung kata dari input teks",
 "command":["cat"],
 "tests":[
   {"input":{"text":"satu dua tiga"},"expect_contains":"3"}
 ]}
```
''';

ForgedToolDef parseDef(String raw) {
  final fence = RegExp(r'```(?:json)?\s*(.*?)```', dotAll: true);
  final m = fence.firstMatch(raw)!;
  final decoded = jsonDecode(m.group(1)!) as Map<String, dynamic>;
  return ForgedToolDef(
    name: decoded['name'] as String,
    description: decoded['description'] as String,
    command: (decoded['command'] as List).cast<String>(),
    tests: [
      for (final t in (decoded['tests'] as List))
        ForgeTest(
          input: Map<String, dynamic>.from((t as Map)['input'] as Map),
          expectContains: t['expect_contains'] as String?,
        ),
    ],
  );
}

void main() {
  late Directory base;

  setUp(() {
    base = Directory.systemTemp.createTempSync('tiko_ftc_');
  });

  tearDown(() {
    base.deleteSync(recursive: true);
  });

  ForgedToolDef validDef() => parseDef(_validDefJson);

  test('CACHE-1: save → manifest ber-checksum; readManifest valid', () {
    final cache = ForgedToolCache(dir: '${base.path}/cache');
    final report = cache.saveInstalled([validDef()]);
    expect(report.ok, isTrue);
    expect(report.saved, 1);
    final manifest = cache.readManifest();
    expect(manifest, isNotNull);
    expect(manifest!['checksum'], isNotEmpty);
  });

  test('CACHE-2: loadInto meng-install def yang lolos contract tests',
      () async {
    final cache = ForgedToolCache(dir: '${base.path}/cache');
    cache.saveInstalled([validDef()]);
    final installed = <String>[];
    final report = await cache.loadInto(
      hasTool: (_) => false,
      runTests: (_) async => null,
      install: (def) {
        installed.add(def.name);
        return true;
      },
    );
    expect(report.ok, isTrue);
    expect(report.installed, ['made_word_count']);
    expect(installed, ['made_word_count']);
  });

  test('CACHE-3: fail-closed — test gagal → skip, TIDAK di-install',
      () async {
    final cache = ForgedToolCache(dir: '${base.path}/cache');
    cache.saveInstalled([validDef()]);
    final report = await cache.loadInto(
      hasTool: (_) => false,
      runTests: (def) async => 'contract test gagal: exit non-zero',
      install: (_) => true,
    );
    expect(report.ok, isTrue);
    expect(report.installed, isEmpty);
    expect(report.skippedFailed['made_word_count'], isNotNull);
  });

  test('CACHE-4: def sudah terdaftar → skippedExisting', () async {
    final cache = ForgedToolCache(dir: '${base.path}/cache');
    cache.saveInstalled([validDef()]);
    final report = await cache.loadInto(
      hasTool: (name) => name == 'made_word_count',
      runTests: (_) async => null,
      install: (_) => false,
    );
    expect(report.installed, isEmpty);
    expect(report.skippedExisting, ['made_word_count']);
  });

  test('CACHE-5: manifest korup/checksum salah → ditolak (fail-closed)',
      () async {
    final cache = ForgedToolCache(dir: '${base.path}/cache');
    cache.saveInstalled([validDef()]);
    final f = File('${base.path}/cache/manifest.json');
    final manifest = Map<String, dynamic>.from(
      jsonDecode(f.readAsStringSync()) as Map<String, dynamic>,
    );
    (manifest['tools'] as List).first['description'] = 'TAMPERED';
    f.writeAsStringSync(jsonEncode(manifest));
    final report = await cache.loadInto(
      hasTool: (_) => false,
      runTests: (_) async => null,
      install: (_) => true,
    );
    expect(report.ok, isFalse);
    expect(report.checksumError, isNotNull);
    expect(report.installed, isEmpty);
  });

  test('CACHE-7: manifest belum ada -> missing, bukan checksumError', () async {
    final cache = ForgedToolCache(dir: '${base.path}/cache-kosong');
    var installCalls = 0;
    final report = await cache.loadInto(
      hasTool: (_) => false,
      runTests: (_) async => null,
      install: (_) {
        installCalls++;
        return true;
      },
    );
    expect(report.ok, isFalse);
    expect(report.missing, isTrue);
    expect(report.checksumError, isNull);
    expect(report.installed, isEmpty);
    expect(installCalls, 0);
  });

  test('CACHE-6: nama tanpa pola made_ ditolak saat save', () {
    final cache = ForgedToolCache(dir: '${base.path}/cache');
    final report = cache.saveInstalled([
      const ForgedToolDef(
        name: 'not_made',
        description: 'bukan tool maker',
        command: ['cat'],
        tests: [ForgeTest(input: {})],
      ),
    ]);
    expect(report.ok, isTrue);
    expect(report.saved, 0);
    expect(cache.readManifest(), isNull);
  });
}
