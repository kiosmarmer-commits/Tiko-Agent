import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// T5 (docs/21 §2.9) — induksi workflow deterministik dari trayektori
/// sukses + draft SKILL.md kandidat. Deterministik, tanpa jaringan,
/// tanpa API key.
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

  Map<String, dynamic> successEntry({
    required String session,
    required List<String> tools,
    String input = 'kerjakan tugas harian dengan urutan tool standar',
    String output = 'Tugas selesai dijalankan penuh tanpa hambatan berarti.',
    int latencyMs = 1200,
  }) =>
      {
        'ts': '2026-11-30T01:00:00Z',
        'session': session,
        'input': input,
        'output': output,
        'tools': tools,
        'latency_ms': latencyMs,
        'success': true,
      };

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko_workflow_');
    trajDir = '${temp.path}/trajectories';
    consentPath = '${temp.path}/training_consent.json';
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  TrainingConsentLedger newLedger() =>
      TrainingConsentLedger(path: consentPath);

  WorkflowInducer newInducer(
    TrainingConsentLedger ledger, {
    bool configEnabled = true,
    int minOccurrences = 3,
    int maxCandidates = 20,
  }) =>
      WorkflowInducer(
        trajectoryDir: trajDir,
        consent: ledger,
        configEnabled: configEnabled,
        minOccurrences: minOccurrences,
        maxCandidates: maxCandidates,
      );

  test('TW-1: induksi fail-closed tanpa config enabled / tanpa consent', () async {
    final ledger = newLedger();
    await ledger.load();

    expect(
      () => newInducer(ledger, configEnabled: false).induce(),
      throwsArgumentError,
      reason: 'training_data.enabled=false ditolak',
    );
    expect(
      () => newInducer(ledger).induce(),
      throwsArgumentError,
      reason: 'consent chat belum diberikan ditolak',
    );

    await ledger.grant('chat', actor: 'tester');
    final result = await newInducer(ledger).induce();
    expect(result['entries_read'], 0, reason: 'dir trayektori belum ada');
    expect(result['candidates'], isEmpty);
  });

  test(
      'TW-2: kandidat n-gram ditemukan dari trayektori sukses berulang, '
      'terurut occurrences, dan subsumsi n-gram pendek dibuang', () async {
    final sequence = ['memory_store', 'web_search', 'code_write'];
    await writeTrajectory([
      successEntry(session: 's1', tools: [...sequence, 'file_read']),
      successEntry(session: 's2', tools: ['file_read', ...sequence]),
      successEntry(
        session: 's3',
        tools: ['memory_store', 'web_search', 'code_write'],
      ),
      // noise: sekali saja → di bawah minOccurrences
      successEntry(
        session: 's4',
        tools: ['unit_test_run', 'deploy_check'],
      ),
    ]);
    final ledger = newLedger();
    await ledger.grant('chat', actor: 'tester');
    await ledger.load();

    final result = await newInducer(ledger).induce();
    expect(result['entries_read'], 4);
    expect(result['entries_mined'], 4);

    final candidates = result['candidates'] as List<Map<String, dynamic>>;
    expect(candidates, isNotEmpty);
    final top = candidates.first;
    expect(top['sequence'], sequence, reason: 'n-gram paling sering di atas');
    expect(top['occurrences'], 3);
    expect(top['sessions'], 3);
    expect(top['source'], 'trajectory');
    expect(top['suggested_name'], startsWith('workflow-'));
    expect(top['avg_quality'], greaterThan(0));
    expect(top['id'], startsWith('wf-'));
    expect(top['id'].length, 'wf-'.length + 12);

    final ids = candidates.map((c) => c['id']).toSet();
    expect(ids.length, candidates.length, reason: 'id unik');

    final seqs = [
      for (final c in candidates) (c['sequence'] as List).cast<String>(),
    ];
    for (final s in seqs) {
      if (s.length == 3 && s.join(',') == sequence.join(',')) continue;
      final isSubsumed = seqs.any((kept) =>
          kept.length == 3 &&
          kept.join(',') == sequence.join(',') &&
          _isSubsequence(kept, s));
      expect(isSubsumed, isFalse,
          reason: 'sub-n-gram dari kandidat panjang tidak boleh muncul: $s');
    }
  });

  test(
      'TW-3: entri gagal & single-tool dikecualikan; kandidat hanya memuat '
      'metadata (tanpa input/output — data minimization)', () async {
    await writeTrajectory([
      successEntry(
        session: 'ok1',
        tools: ['memory_store', 'code_write'],
      ),
      successEntry(
        session: 'ok2',
        tools: ['memory_store', 'code_write'],
      ),
      successEntry(
        session: 'ok3',
        tools: ['memory_store', 'code_write'],
        input: 'rahasia-user sk-token-rahasia-panjang',
      ),
      {
        ...successEntry(
          session: 'bad1',
          tools: ['memory_store', 'code_write'],
        ),
        'success': false,
      },
      successEntry(session: 'single', tools: ['memory_store']),
    ]);
    final ledger = newLedger();
    await ledger.grant('chat', actor: 'tester');
    await ledger.load();

    final result = await newInducer(ledger).induce();
    expect(result['entries_read'], 5);
    expect(result['entries_mined'], 3, reason: 'gagal + single-tool dikecualikan');

    final candidates = result['candidates'] as List<Map<String, dynamic>>;
    expect(candidates, isNotEmpty);
    expect(candidates.first['occurrences'], 3);
    final raw = jsonEncode(candidates);
    expect(raw.contains('rahasia-user'), isFalse,
        reason: 'input user tidak pernah masuk kandidat');
    expect(raw.contains('sk-token'), isFalse,
        reason: 'nilai input tidak pernah masuk kandidat');
    expect(candidates.first.containsKey('input'), isFalse);
    expect(candidates.first.containsKey('output'), isFalse);
  });

  test('TW-4: emitSkillDrafts menulis SKILL.md draft yang parseable', () async {
    final ledger = newLedger();
    await ledger.grant('chat', actor: 'tester');
    await ledger.load();
    await writeTrajectory([
      for (final s in ['a', 'b', 'c'])
        successEntry(
          session: s,
          tools: ['web_search', 'memory_store'],
        ),
    ]);

    final inducer = newInducer(ledger);
    final result = await inducer.induce();
    final candidates = result['candidates'] as List<Map<String, dynamic>>;
    expect(candidates, isNotEmpty);

    final skillDir = '${temp.path}/skills';
    final written = inducer.emitSkillDrafts(skillDir, candidates);
    expect(written, candidates.length);

    final first = candidates.first;
    final name = first['suggested_name'] as String;
    final slug = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    final file = File('$skillDir/$slug/SKILL.md');
    expect(file.existsSync(), isTrue, reason: 'draft SKILL.md ditulis: ${file.path}');

    final skill = SkillParser.parse(file.readAsStringSync(), path: file.path);
    expect(skill, isNotNull, reason: 'SKILL.md harus parseable SkillParser');
    expect(skill!.status, SkillStatus.draft,
        reason: 'kandidat tidak boleh aktif otomatis');
    expect(skill.name, name);
    expect(skill.tools, (first['sequence'] as List).cast<String>(),
        reason: 'tools frontmatter = urutan terinduksi');
    expect(skill.triggers, isNotEmpty);
  });
}

bool _isSubsequence(List<String> haystack, List<String> needle) {
  if (needle.length >= haystack.length) return false;
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    var match = true;
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        match = false;
        break;
      }
    }
    if (match) return true;
  }
  return false;
}
