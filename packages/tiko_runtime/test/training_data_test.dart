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

  // Fase T1 (docs/21 §5) — feedback DPO harvest + sumber memory/files.

test('TR-7: pasangan DPO dari feedback 👍/👎 ledger self-evolution', () async {
  const task = 'perbaiki bug laporan penjualan kuartal tiga';
  await writeTrajectory([
    {
      'ts': '2026-11-30T01:00:00Z',
      'session': 's1',
      'input': '$task dengan tabel regional',
      'output': 'Laporan berhasil diperbaiki: total kuartal tiga akurat.',
      'tools': ['calc'],
      'latency_ms': 700,
      'success': true,
    },
    {
      'ts': '2026-11-30T02:00:00Z',
      'session': 's2',
      'input': '$task dengan tabel regional',
      'output': 'Maaf, perbaikan laporan gagal dilakukan.',
      'tools': [],
      'latency_ms': 41000,
      'success': false,
    },
  ]);
  final ledgerFile = File('${temp.path}/ledger.jsonl');
  await ledgerFile.writeAsString([
    jsonEncode({
      'id': 'tr1',
      'at': '2026-11-30T01:00:00Z',
      'session': 's1',
      'success': true,
      'task': task,
      'tools': ['calc'],
      'errors': 0,
      'feedback': true,
      'det': 0.95,
    }),
    jsonEncode({
      'id': 'tr2',
      'at': '2026-11-30T02:00:00Z',
      'session': 's2',
      'success': false,
      'task': task,
      'tools': [],
      'errors': 1,
      'feedback': false,
      'det': 0.1,
    }),
    jsonEncode({
      'id': 'tr3',
      'at': '2026-11-30T03:00:00Z',
      'session': 's3',
      'success': true,
      'task': 'pertanyaan tanpa pasangan di trayektori',
      'tools': [],
      'errors': 0,
      'feedback': true,
      'det': 0.9,
    }),
    '',
  ].join('\n'));

  final ledger = newLedger();
  await ledger.load();
  await ledger.grant('chat');

  final outPath = '${temp.path}/dpo-fb.jsonl';
  final result = await TrainingDatasetBuilder(
    trajectoryDir: trajDir,
    outPath: outPath,
    consent: ledger,
    configEnabled: true,
    format: 'dpo',
    minQuality: 55,
    evolutionLedgerPath: ledgerFile.path,
  ).build();

  expect(result.counts['feedback_pairs'], 1,
      reason: 'hanya input berpasangan 👍+👎 yang dipanen');
  final rows = const LineSplitter()
      .convert(File(outPath).readAsStringSync())
      .where((l) => l.trim().isNotEmpty)
      .map((l) => jsonDecode(l) as Map<String, dynamic>)
      .toList();
  final fb = rows.singleWhere((r) => r['source'] == 'feedback');
  expect(fb['chosen'], contains('berhasil'));
  expect(fb['rejected'], contains('gagal'));
  expect(fb['id'], startsWith('dpo-f-'));
});

test('TR-8: format text — fakta memori butuh consent memory, direduksi, difilter', () async {
  final factsFile = File('${temp.path}/facts.json');
  await factsFile.writeAsString(jsonEncode([
    {
      'id': 'f1',
      'text': 'Server produksi memakai token api sk-live-abcdefghijklmnop',
      'kind': 'fact',
      'importance': 0.8,
      'confidence': 0.9,
      'state': 'active',
    },
    {
      'id': 'f2',
      'text': 'Catatan lama tidak penting',
      'kind': 'fact',
      'importance': 0.2,
      'state': 'active',
    },
    {
      'id': 'f3',
      'text': 'Fakta yang sudah diarsip',
      'importance': 0.9,
      'state': 'archived',
    },
    {
      'id': 'f4',
      'text': 'Preferensi user: ringkasan singkat lebih disukai.',
      'kind': 'preference',
      'importance': 0.7,
      'confidence': 0.8,
    },
  ]));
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

  final noConsent = newLedger();
  await noConsent.load();
  await noConsent.grant('chat');
  expect(
    () => TrainingDatasetBuilder(
      trajectoryDir: trajDir,
      outPath: '${temp.path}/x.jsonl',
      consent: noConsent,
      configEnabled: true,
      format: 'text',
      includeMemory: true,
      memoryFactsPath: factsFile.path,
    ).build(),
    throwsArgumentError,
    reason: 'consent memory belum diberikan',
  );

  final ledger = newLedger();
  await ledger.load();
  await ledger.grant('chat');
  await ledger.grant('memory');

  final outPath = '${temp.path}/text.jsonl';
  final result = await TrainingDatasetBuilder(
    trajectoryDir: trajDir,
    outPath: outPath,
    consent: ledger,
    configEnabled: true,
    format: 'text',
    includeMemory: true,
    memoryFactsPath: factsFile.path,
  ).build();

  expect(result.counts['memory_facts'], 2,
      reason: 'f2 (importance rendah) dan f3 (archived) tersaring');
  final rows = const LineSplitter()
      .convert(File(outPath).readAsStringSync())
      .where((l) => l.trim().isNotEmpty)
      .map((l) => jsonDecode(l) as Map<String, dynamic>)
      .toList();
  final memoryRows = rows.where((r) => r['source'] == 'memory').toList();
  expect(memoryRows, hasLength(2));
  final allText = memoryRows.map((r) => r['text']).join(' ');
  expect(allText.contains('sk-live-abcdefghijklmnop'), isFalse,
      reason: 'secret di fakta memori ikut direduksi');
});

test('TR-9: file user butuh consent files dan di-chunk', () async {
  final docFile = File('${temp.path}/doc.txt');
  await docFile.writeAsString(
    'Pedoman laporan bulanan perusahaan diterapkan pada seluruh divisi. ' * 20,
  );

  final noConsent = newLedger();
  await noConsent.load();
  await noConsent.grant('chat');
  expect(
    () => TrainingDatasetBuilder(
      trajectoryDir: trajDir,
      outPath: '${temp.path}/y.jsonl',
      consent: noConsent,
      configEnabled: true,
      format: 'text',
      filePaths: [docFile.path],
    ).build(),
    throwsArgumentError,
    reason: 'consent files belum diberikan',
  );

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
  await ledger.grant('files');

  final outPath = '${temp.path}/text2.jsonl';
  final result = await TrainingDatasetBuilder(
    trajectoryDir: trajDir,
    outPath: outPath,
    consent: ledger,
    configEnabled: true,
    format: 'text',
    filePaths: [docFile.path],
  ).build();

  expect(result.counts['file_chunks'], greaterThanOrEqualTo(2));
  final rows = const LineSplitter()
      .convert(File(outPath).readAsStringSync())
      .where((l) => l.trim().isNotEmpty)
      .map((l) => jsonDecode(l) as Map<String, dynamic>)
      .toList();
  final fileRows = rows.where((r) => r['source'] == 'files').toList();
  expect(fileRows.first['path'], 'doc.txt');
});

  test('TR-10: flag --sensitive tercatat di manifest (T4)', () async {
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

    final outPath = '${temp.path}/ds-sensitive.jsonl';
    final builder = TrainingDatasetBuilder(
      trajectoryDir: trajDir,
      outPath: outPath,
      consent: ledger,
      configEnabled: true,
      sensitive: true,
    );
    await builder.build();
    final manifest = jsonDecode(
      File('$outPath.manifest.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect((manifest['config'] as Map)['sensitive'], isTrue);
  });

  test('TR-11: judge LLM khusus panen — off default, skor tercatat, fail-open', () async {
    await writeTrajectory([
      {
        'ts': '2026-11-30T01:00:00Z',
        'session': 's1',
        'input': 'ringkas laporan penjualan',
        'output': 'Ringkasan laporan penjualan lengkap dan benar.',
        'tools': ['memory_store'],
        'latency_ms': 900,
        'success': true,
      },
      {
        'ts': '2026-11-30T02:00:00Z',
        'session': 's1',
        'input': 'ringkas laporan penjualan',
        'output': '',
        'tools': [],
        'latency_ms': 50,
        'success': false,
      },
      {
        'ts': '2026-11-30T03:00:00Z',
        'session': 's2',
        'input': 'ringkas laporan stok gudang',
        'output': 'Ringkasan stok gudang selesai dibuat.',
        'tools': ['memory_store'],
        'latency_ms': 800,
        'success': true,
      },
      {
        'ts': '2026-11-30T04:00:00Z',
        'session': 's2',
        'input': 'ringkas laporan stok gudang',
        'output': 'salah semua',
        'tools': [],
        'latency_ms': 60,
        'success': false,
      },
    ]);

    // Off default: tidak ada field judge di manifest & pasangan.
    final ledgerOff = newLedger();
    await ledgerOff.grant('chat', actor: 'tester');
    final offOut = '${temp.path}/dataset.jsonl';
    await newBuilder(ledgerOff, format: 'dpo').build();
    final offManifest = jsonDecode(
      File('$offOut.manifest.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect((offManifest['config'] as Map)['judge_enabled'], isFalse);
    final offRows = File('${temp.path}/dataset.jsonl')
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .toList();
    expect(offRows, isNotEmpty);
    expect(offRows.first.contains('judge_score'), isFalse);

    // Judge on: skor 0-100 tercatat; error judge → fail-open (tanpa skor).
    var calls = 0;
    final ledger = newLedger();
    await ledger.grant('chat', actor: 'tester');
    final builder = TrainingDatasetBuilder(
      trajectoryDir: trajDir,
      outPath: '${temp.path}/dataset_judged.jsonl',
      consent: ledger,
      configEnabled: true,
      format: 'dpo',
      judgePair: ({required prompt, required chosen, required rejected}) async {
        calls++;
        if (prompt.contains('stok')) throw Exception('judge down');
        return 87;
      },
    );
    final result = await builder.build();
    final counts = result.counts;
    expect(counts['judged_pairs'], 1,
        reason: 'pasangan kedua judge error → fail-open, tidak dihitung');
    expect(calls, 2, reason: 'judge dipanggil untuk tiap pasangan (maks 200)');
    final rows = File('${temp.path}/dataset_judged.jsonl')
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .map((l) => jsonDecode(l) as Map<String, dynamic>)
        .toList();
    final withScore = rows.where((r) => r['judge_score'] != null).toList();
    expect(withScore, hasLength(1));
    expect(withScore.first['judge_score'], 87);
    expect(rows.any((r) => r['judge_score'] == null), isTrue,
        reason: 'pasangan yang judge-nya gagal tetap ditulis tanpa skor');
    final manifest = jsonDecode(
      File('${temp.path}/dataset_judged.jsonl.manifest.json')
          .readAsStringSync(),
    ) as Map<String, dynamic>;
    expect((manifest['config'] as Map)['judge_enabled'], isTrue);
    expect(manifest['counts']['judged_pairs'], 1);
  });

  test('TR-12: judge dibatasi maks 200 pasangan (biaya LLM bounded)', () async {
    final lines = <Object>[];
    for (var i = 0; i < 210; i++) {
      final mm = (i ~/ 60).toString().padLeft(2, '0');
      final ss = (i % 60).toString().padLeft(2, '0');
      lines
        ..add({
          'ts': '2026-11-30T01:$mm:${ss}Z',
          'session': 's$i',
          'input': 'tugas nomor $i yang butuh jawaban panjang',
          'output': 'Jawaban benar nomor $i, lengkap dan terverifikasi.',
          'tools': ['memory_store'],
          'latency_ms': 900,
          'success': true,
        })
        ..add({
          'ts': '2026-11-30T02:$mm:${ss}Z',
          'session': 's$i',
          'input': 'tugas nomor $i yang butuh jawaban panjang',
          'output': 'x',
          'tools': [],
          'latency_ms': 40,
          'success': false,
        });
    }
    await writeTrajectory(lines);
    final ledger = newLedger();
    await ledger.grant('chat', actor: 'tester');
    var calls = 0;
    await TrainingDatasetBuilder(
      trajectoryDir: trajDir,
      outPath: '${temp.path}/dataset_cap.jsonl',
      consent: ledger,
      configEnabled: true,
      format: 'dpo',
      judgePair: ({required prompt, required chosen, required rejected}) async {
        calls++;
        return 50;
      },
    ).build();
    expect(calls, TrainingDatasetBuilder.maxJudgePairs);
  });

  test('TR-13: validator — dataset valid messages + manifest konsisten', () async {
    final outPath = '${temp.path}/dataset.jsonl';
    final ledger = newLedger();
    await ledger.grant('chat', actor: 'tester');
    await writeTrajectory([
      {
        'ts': '2026-11-30T01:00:00Z',
        'session': 's1',
        'input': 'buat ringkasan laporan penjualan bulan ini',
        'output': 'Ringkasan laporan penjualan sudah dibuat lengkap.',
        'tools': ['memory_store'],
        'latency_ms': 900,
        'success': true,
      },
    ]);
    await newBuilder(ledger).build();

    final report = await TrainingDatasetValidator(datasetPath: outPath)
        .validate();
    expect(report['ok'], isTrue, reason: 'errors=${report['errors']}');
    expect(report['format'], 'messages');
    expect(report['lines'], greaterThan(0));
    expect((report['manifest'] as Map)['sha256_match'], isTrue);
  });

  test('TR-14: validator menolak baris korup, field kosong, manifest usang', () async {
    final builtPath = '${temp.path}/dataset.jsonl';
    final outPath = '${temp.path}/broken.jsonl';
    final ledger = newLedger();
    await ledger.grant('chat', actor: 'tester');
    await writeTrajectory([
      {
        'ts': '2026-11-30T01:00:00Z',
        'session': 's1',
        'input': 'buat ringkasan laporan penjualan bulan ini',
        'output': 'Ringkasan laporan penjualan sudah dibuat lengkap.',
        'tools': ['memory_store'],
        'latency_ms': 900,
        'success': true,
      },
    ]);
    await newBuilder(ledger).build();

    final file = File(outPath);
    final good = File(builtPath).readAsStringSync();
    await file.writeAsString(good);
    await File('$builtPath.manifest.json')
        .copy('$outPath.manifest.json');
    // korup: JSON rusak + pesan kosong + dpo chosen==rejected
    await file.writeAsString(
      '$good{bukan-json}\n'
      '{"messages":[{"role":"user","content":""}]}\n'
      '{"prompt":"p","chosen":"sama","rejected":"sama"}\n',
    );

    final report = await TrainingDatasetValidator(
      datasetPath: outPath,
      format: 'messages',
    ).validate();
    expect(report['ok'], isFalse);
    expect(report['invalid_lines'], 3,
        reason: 'JSON korup + pesan kosong + baris dpo tanpa field messages '
            '(format dipaksa messages)');
    final manifestChecks = report['manifest'] as Map;
    expect(manifestChecks['sha256_match'], isFalse,
        reason: 'dataset diubah setelah build');
    expect((report['errors'] as List).join(' '), contains('sha256'));
  });

}
