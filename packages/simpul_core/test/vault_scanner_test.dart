import 'dart:io';

import 'package:simpul_core/simpul_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory vault;

  setUp(() async {
    vault = await Directory.systemTemp.createTemp('simpul_scan_');
  });

  tearDown(() async {
    if (await vault.exists()) await vault.delete(recursive: true);
  });

  test('scan membaca semua catatan md di folder biasa', () async {
    File('${vault.path}/a.md').writeAsStringSync('# A\nisi a\n');
    Directory('${vault.path}/sub').createSync();
    File('${vault.path}/sub/b.md').writeAsStringSync('# B\nisi b\n');
    final notes = await VaultScanner.scan(vault.path);
    expect(notes.map((n) => n.path).toSet(), {'a.md', 'sub/b.md'});
  });

  test('folder tersembunyi bersarang tidak di-scan', () async {
    File('${vault.path}/a.md').writeAsStringSync('# A\n');
    Directory(
      '${vault.path}/.obsidian/plugins',
    ).createSync(recursive: true);
    File(
      '${vault.path}/.obsidian/plugins/x.md',
    ).writeAsStringSync('# plugin\n');
    Directory('${vault.path}/sub/.simpul').createSync(recursive: true);
    File('${vault.path}/sub/.simpul/cache.md').writeAsStringSync('# cache\n');
    Directory('${vault.path}/sub/.git').createSync(recursive: true);
    File('${vault.path}/sub/.git/config.md').writeAsStringSync('# git\n');
    final notes = await VaultScanner.scan(vault.path);
    expect(
      notes.map((n) => n.path),
      ['a.md'],
      reason: 'folder tersembunyi di level mana pun wajib dilewati',
    );
  });
}
