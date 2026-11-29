import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// Pipeline dataset training AI lokal (docs/20 §6): consent ledger,
/// dataset builder (redaksi + skor kualitas + dedupe), pasangan DPO,
/// dan unlearning. Deterministik, tanpa jaringan, tanpa API key.
void main() {
  late Directory temp;
  late String trajDir;
  late String consentPath;

  Future<void> writeTrajectory(List<Object> lines) async {
    final file = File('$trajDir/traj-2026-11-30.jsonl');
    await file.parent.create(recursive: true);
    await file.writeAsString(
      [for (final l in lines) l is String ? l : jsonEncode(l), ''].join('\n'),
    );
  }

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko_training_');
    trajDir = '${temp.path}/trajectories';
    consentPath = '${temp.path}/training_consent.json';
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  TrainingConsentLedger newLedger() =>
      TrainingConsentLedger(path: consentPath);

  TrainingDatasetBuilder newBuilder(
    TrainingConsentLedger ledger, {
    String format = 'messages',
    int? minQuality,
    bool includeFailures = false,
    String? out,
  }) {
    return TrainingDatasetBuilder(
      trajectoryDir: trajDir,
      outPath: out ?? '${temp.path}/dataset.jsonl',
      consent: ledger,
      configEnabled: true,
      format: format,
      minQuality: minQuality ?? 55,
      includeFailures: includeFailures,
    );
  }

  test('TR-1: consent default fail-closed, persist, audit log terekam', () async {
    final ledger = newLedger();
    await ledger.load();
    expect(ledger.isAllowed('chat'), isFalse, reason: 'default off');
    expect(ledger.isAllowed('memory'), isFalse);
    expect(
      () => ledger.isAllowed('email'),
      throwsArgumentError,
      reason: 'scope tidak dikenal ditolak (fail-closed)',
    );

    await ledger.grant('chat', actor: 'tester');
    await ledger.revoke('files', actor: 'tester');

    final reloaded = newLedger();
    await reloaded.load();
    expect(reloaded.isAllowed('chat'), isTrue, reason: 'grant persisten');
    expect(reloaded.isAllowed('files'), isFalse, reason: 'revoke persisten');
    final actions = reloaded.audit.map((a) => a['action']).toList();
    expect(actions, containsAll(['grant', 'revoke']));
    expect(reloaded.audit.last['actor'], 'tester');
  });

  test('TR-2: builder menolak tanpa config enabled / tanpa consent', () async {
    await writeTrajectory([
      {
        'ts': '2026-11-30T01:00:00Z',
        'session': 's1',
        'input': 'buat ringkasan laporan penjualan bulan ini',
        'output': 'Ringkasan laporan penjualan sudah dibuat lengkap.',
        'tools': [],
        'latency_ms': 900,
        'success': true,
      },
    ]);
    final ledger = newLedger();
    await ledger.load();

    expect(
      () => newBuilder(ledger).build(),
      throwsArgumentError,
      reason: 'configEnabled=false ditolak',
    );

    final noConsent = TrainingDatasetBuilder(
      trajectoryDir: trajDir,
      outPath: '${temp.path}/ds.jsonl',
      consent: ledger,
      configEnabled: true,
    );
    expect(
      () => noConsent.build(),
      throwsArgumentError,
      reason: 'consent chat belum diberikan ditolak',
    );
  });

  test('TR-3: build format messages — redaksi, kualitas, dedupe, manifest', () async {
    await writeTrajectory([
      {
        'ts': '2026-11-30T01:00:00Z',
        'session': 's1',
        'input': 'simpan token api sk-test-1234567890abcdef di catatan',
        'output': 'Token disimpan aman. Ringkasan pekerjaan selesai dilakukan.',
        'tools': ['memory_store'],
        'latency_ms': 800,
        'success': true,
      },
      {
        'ts': '2026-11-30T02:00:00Z',
        'session': 's1',
        'input': 'simpan token api sk-test-1234567890abcdef di catatan',
        'output': 'Token disimpan aman. Ringkasan pekerjaan selesai dilakukan.',
        'tools': ['memory_store'],
        'latency_ms': 800,
        'success': true,
      },
      {
        'ts': '2026-11-30T03:00:00Z',
        'session': 's2',
        'input': 'q',
        'output': '',
        'tools': [],
        'latency_ms': null,
        'success': true,
      },
      {
        'ts': '2026-11-30T04:00:00Z',
        'session': 's3',
        'input': 'tugas yang gagal dijalankan sampai selesai',
        'output': 'Maaf, tugas gagal dijalankan.',
        'tools': [],
        'latency_ms': 40000,
        'success': false,
      },
      'this is not json',
    ]);
    final ledger = newLedger();
    await ledger.load();
    await ledger.grant('chat');

    final outPath = '${temp.path}/ds.jsonl';
    final result = await newBuilder(ledger, minQuality: 55, out: outPath)
        .build();

    expect(result.counts['read'], 4, reason: 'baris korup dilewati');
    expect(result.counts['afterFailureFilter'], 3,
        reason: 'trayektori gagal dibuang secara default');
    expect(result.counts['written'], 1,
        reason: 'dedupe + filter kualitas (s2 tanpa output: skor 40 < 55)');
    expect(result.sha256.length, 64);

    final rows = const LineSplitter()
        .convert(File(outPath).readAsStringSync())
        .where((l) => l.trim().isNotEmpty)
        .map((l) => jsonDecode(l) as Map<String, dynamic>)
        .toList();
    expect(rows, hasLength(1));
    final messages = rows.single['messages'] as List<dynamic>;
    final userText = (messages.first as Map<String, dynamic>)['content']
        .toString();
    expect(userText.contains('sk-test-1234567890abcdef'), isFalse,
        reason: 'secret direduksi sebelum masuk dataset');
    expect((rows.single['quality'] as int), greaterThanOrEqualTo(55));

    final manifest = jsonDecode(
      File('$outPath.manifest.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(manifest['sha256'], result.sha256);
    expect(manifest['previous_sha256'], '');
    expect((manifest['consent_scopes'] as Map)['chat'], true);
  });

  test('TR-4: format dpo menghasilkan pasangan chosen/rejected dari input sama',
      () async {
    await writeTrajectory([
      {
        'ts': '2026-11-30T01:00:00Z',
        'session': 's1',
        'input': 'hitung total penjualan kuartal tiga dari tabel',
        'output': 'Total penjualan kuartal tiga adalah 125 juta rupiah.',
        'tools': ['calc'],
        'latency_ms': 500,
        'success': true,
      },
      {
        'ts': '2026-11-30T02:00:00Z',
        'session': 's2',
        'input': 'hitung total penjualan kuartal tiga dari tabel',
        'output': 'Maaf, saya tidak bisa menghitung total penjualannya.',
        'tools': [],
        'latency_ms': 45000,
        'success': false,
      },
      {
        'ts': '2026-11-30T03:00:00Z',
        'session': 's3',
        'input': 'pertanyaan lain tanpa pasangan sukses maupun gagal',
        'output': 'Jawaban tunggal tanpa pasangan preferensi yang valid.',
        'tools': [],
        'latency_ms': 300,
        'success': true,
      },
    ]);
    final ledger = newLedger();
    await ledger.load();
    await ledger.grant('chat');

    final outPath = '${temp.path}/dpo.jsonl';
    final result = await newBuilder(ledger, format: 'dpo', out: outPath)
        .build();

    expect(result.counts['written'], 1,
        reason: 'hanya input berpasangan sukses+gagal yang jadi pasangan');
    final row = jsonDecode(
      File(outPath).readAsStringSync().trim(),
    ) as Map<String, dynamic>;
    expect(row['chosen'], contains('125 juta'));
    expect(row['rejected'], contains('tidak bisa'));
  });

  test('TR-5: unlearn scope chat menghapus dataset + mencatat jejak; rebuild kedua mencatat previous_sha256', () async {
    await writeTrajectory([
      {
        'ts': '2026-11-30T01:00:00Z',
        'session': 's1',
        'input': 'buat ringkasan laporan penjualan bulan ini',
        'output': 'Ringkasan laporan penjualan sudah dibuat lengkap.',
        'tools': [],
        'latency_ms': 900,
        'success': true,
      },
    ]);
    final ledger = newLedger();
    await ledger.load();
    await ledger.grant('chat');

    final outPath = '${temp.path}/ds.jsonl';
    final first = await newBuilder(ledger, out: outPath).build();
    expect(File(outPath).existsSync(), isTrue);

    final unlearn = await TrainingUnlearning.unlearn(
      ledger: ledger,
      datasetPath: outPath,
      scope: 'chat',
      actor: 'tester',
    );
    expect(unlearn['action'], 'dataset_deleted');
    expect(File(outPath).existsSync(), isFalse,
        reason: 'dataset turunan chat dihapus saat consent ditarik');
    expect(File('$outPath.manifest.json').existsSync(), isFalse);
    expect(ledger.isAllowed('chat'), isFalse);

    final log = File('${temp.path}/training_unlearn.log');
    final record =
        jsonDecode(log.readAsStringSync().trim()) as Map<String, dynamic>;
    expect(record['previous_sha256'], first.sha256,
        reason: 'hash dataset sebelumnya tercatat untuk audit');
    expect(record['scope'], 'chat');

    // Revoke scope non-chat pada dataset tanpa sumber itu = no-op aman.
    await ledger.grant('chat');
    final unlearn2 = await TrainingUnlearning.unlearn(
      ledger: ledger,
      datasetPath: outPath,
      scope: 'memory',
      actor: 'tester',
    );
    expect(unlearn2['action'], 'consent_revoked');
    expect(ledger.isAllowed('memory'), isFalse);
  });

  test('TR-6: config training_data fail-open + validasi nilai', () async {
    final (cfg, issues) = TikoConfig.parse('providers: {}');
    expect(issues, isEmpty);
    expect(cfg.trainingData.enabled, isFalse, reason: 'default off');
    expect(cfg.trainingData.minQuality, 55);
    expect(cfg.trainingData.format, 'messages');

    final (cfg2, _) = TikoConfig.parse('''
training_data:
  enabled: true
  min_quality: 70
  include_failures: true
  format: sharegpt
''');
    expect(cfg2.trainingData.enabled, isTrue);
    expect(cfg2.trainingData.minQuality, 70);
    expect(cfg2.trainingData.includeFailures, isTrue);
    expect(cfg2.trainingData.format, 'sharegpt');

    final (cfg3, _) = TikoConfig.parse('''
training_data:
  enabled: true
  min_quality: 999
  format: xml
''');
    expect(cfg3.trainingData.minQuality, 55, reason: 'fail-open ke default');
    expect(cfg3.trainingData.format, 'messages', reason: 'fail-open ke default');
  });
}
