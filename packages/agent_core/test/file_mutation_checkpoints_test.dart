import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory workspace;

  setUp(() async {
    workspace = await Directory.systemTemp.createTemp('tiko_mutation_cp_');
  });

  tearDown(() async {
    await workspace.delete(recursive: true);
  });

  test(
    'directory checkpoint memulihkan pohon file dan JSON roundtrip',
    () async {
      final directory = Directory('${workspace.path}/folder');
      await directory.create();
      await Directory('${directory.path}/nested').create();
      await File('${directory.path}/nested/a.txt').writeAsString('isi lama');
      final store = CheckpointStore(maxBatchFiles: 20);
      final checkpoint = store.snapshotFile(
        workspace.path,
        'folder',
        reason: 'delete_file',
      );
      expect(checkpoint, isNotNull);
      expect(checkpoint!.isDirectory, isTrue);
      final restoredJson = FileCheckpoint.fromJson(checkpoint.toJson());
      expect(restoredJson, isNotNull);

      await directory.delete(recursive: true);
      final (restored, failed) = store.restore(workspace.path, [restoredJson!]);
      expect(failed, isEmpty);
      expect(restored, ['folder']);
      expect(
        await File('${workspace.path}/folder/nested/a.txt').readAsString(),
        'isi lama',
      );
    },
  );

  test('snapshotBatch memulihkan sumber dan tujuan move_copy', () async {
    await File('${workspace.path}/src.txt').writeAsString('sumber lama');
    await File('${workspace.path}/dest.txt').writeAsString('tujuan lama');
    final store = CheckpointStore(maxBatchFiles: 20);
    final checkpoints = store.snapshotBatch(workspace.path, [
      ('move_copy', 'src.txt'),
      ('move_copy', 'dest.txt'),
    ]);
    expect(checkpoints, hasLength(2));

    await File('${workspace.path}/src.txt').delete();
    await File('${workspace.path}/dest.txt').writeAsString('berubah');
    final (restored, failed) = store.restore(workspace.path, checkpoints);
    expect(failed, isEmpty);
    expect(restored, ['src.txt', 'dest.txt']);
    expect(
      await File('${workspace.path}/src.txt').readAsString(),
      'sumber lama',
    );
    expect(
      await File('${workspace.path}/dest.txt').readAsString(),
      'tujuan lama',
    );
  });
}
