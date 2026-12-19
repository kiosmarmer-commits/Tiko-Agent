import 'dart:convert';
import 'dart:io';

import 'package:agent_security/agent_security.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  late Directory temp;
  late Estop estop;
  late AuditLog audit;
  late EventBus events;
  late AiGovernanceManager manager;
  var sequence = 0;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko_ai_governance_');
    estop = Estop(temp.path);
    audit = AuditLog(directory: p.join(temp.path, 'logs'));
    events = EventBus();
    sequence = 0;
    manager = AiGovernanceManager(
      dataDir: temp.path,
      estop: estop,
      audit: audit,
      events: events,
      now: () => DateTime.utc(2026, 1, 1).add(Duration(minutes: sequence++)),
      idFactory: () => 'inc-test-${++sequence}',
    );
  });

  tearDown(() async {
    await events.close();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test(
    'initialize menciptakan draft governance tanpa klaim compliance',
    () async {
      final snapshot = await manager.initialize();

      expect(snapshot['schema_version'], 1);
      expect(snapshot['initialized'], isTrue);
      expect(snapshot['status'], 'draft');
      expect(snapshot['policy']['compliance_claim'], 'none');
      expect(snapshot['policy']['proposed_roles']['operator'], isA<List>());
      expect(
        snapshot['policy']['proposed_review_gates']['production_model_promotion'],
        'evaluation_gate',
      );
      expect((snapshot['risks'] as List).length, 6);
      expect((snapshot['risks'] as List).first['score'], 20);
      expect((snapshot['systems'] as List).length, 1);
      expect(File(manager.risksPath).existsSync(), isTrue);
      expect(File(manager.systemsPath).existsSync(), isTrue);
      expect(File(manager.incidentsPath).existsSync(), isTrue);
      expect(File(manager.evaluationsPath).existsSync(), isTrue);
    },
  );

  test('risk dan model card persist setelah reload dengan validasi', () async {
    await manager.initialize();
    await manager.upsertRisk(<String, dynamic>{
      'id': 'GOV-TEST',
      'title': 'Uji risiko',
      'likelihood': 2,
      'impact': 4,
      'owner': 'qa',
      'status': 'open',
      'controls': <String>['test_gate'],
    });
    await manager.upsertSystem(<String, dynamic>{
      'id': 'tiko-test',
      'name': 'Tiko test',
      'owner': 'qa',
      'purpose': 'Validasi inventory',
      'risk_tier': 'medium',
      'status': 'pending',
      'third_party_review': 'pending',
      'models': <Map<String, dynamic>>[
        <String, dynamic>{
          'provider': 'mock',
          'model': 'mock-v1',
          'deployment': 'local',
          'intended_use': 'unit test',
          'limitations': 'bukan provider produksi',
          'evaluation': 'deterministic test',
          'review_status': 'pending',
        },
      ],
    });

    final reloaded = AiGovernanceManager(dataDir: temp.path);
    final snapshot = await reloaded.snapshot();
    final risk = (snapshot['risks'] as List).singleWhere(
      (item) => item['id'] == 'GOV-TEST',
    );
    final system = (snapshot['systems'] as List).singleWhere(
      (item) => item['id'] == 'tiko-test',
    );

    expect(risk['score'], 8);
    expect((system['models'] as List).single['review_status'], 'pending');
    await expectLater(
      manager.upsertRisk(<String, dynamic>{
        'id': 'BAD',
        'title': 'Invalid',
        'likelihood': 0,
        'impact': 5,
        'owner': 'qa',
      }),
      throwsA(isA<AiGovernanceException>()),
    );
  });

  test(
    'incident merekam metadata ter-redaksi dan ESTOP tetap engaged setelah resolve',
    () async {
      await manager.initialize();
      final created = await manager.createIncident(
        type: 'prompt_injection',
        severity: 'high',
        summary: 'token=supersecret-value detected',
        actor: 'test-operator',
      );
      final incident = created['incident'] as Map<String, dynamic>;

      expect(incident['status'], 'open');
      expect(incident['summary'], contains('REDACTED'));
      expect(incident['summary'], isNot(contains('supersecret-value')));
      expect(created['estop_engaged'], isTrue);
      expect(estop.isEngaged(), isTrue);

      final resolved = await manager.resolveIncident(
        incident['id'] as String,
        actor: 'test-operator',
        resolution: 'Guard diperbarui dan eval lulus',
      );
      expect(resolved['incident']['status'], 'resolved');
      expect(resolved['estop_engaged'], isTrue);
      expect(estop.isEngaged(), isTrue);

      final reloaded = AiGovernanceManager(dataDir: temp.path);
      final snapshot = await reloaded.snapshot();
      expect((snapshot['incidents'] as List).single['status'], 'resolved');
      expect(snapshot['summary']['open_incidents'], 0);

      await expectLater(
        manager.resolveIncident(
          incident['id'] as String,
          actor: 'test-operator',
          resolution: 'duplikat',
        ),
        throwsStateError,
      );
    },
  );

  test('incident fail-closed tanpa ESTOP atau severity invalid', () async {
    final withoutEstop = AiGovernanceManager(dataDir: temp.path);
    await expectLater(
      withoutEstop.createIncident(
        type: 'test',
        severity: 'high',
        summary: 'test',
        actor: 'tester',
      ),
      throwsStateError,
    );
    await expectLater(
      manager.createIncident(
        type: 'test',
        severity: 'unknown',
        summary: 'test',
        actor: 'tester',
        engageEstop: false,
      ),
      throwsArgumentError,
    );
  });

  test(
    'evaluation mengisi monitoring snapshot dan menolak status invalid',
    () async {
      await manager.initialize();
      final evaluation = await manager.recordEvaluation(
        suite: 'security',
        status: 'pass',
        score: 100,
        baselineScore: 95,
        actor: 'ci',
        notes: 'token=supersecret-value deterministic',
      );

      expect(evaluation['status'], 'pass');
      expect(evaluation['notes'], contains('REDACTED'));
      expect(evaluation['notes'], isNot(contains('supersecret-value')));
      final snapshot = await manager.snapshot();
      expect(snapshot['monitoring']['latest_evaluation']['suite'], 'security');
      expect(snapshot['summary']['evaluation_count'], 1);
      expect(snapshot['monitoring']['production_monitoring'], isFalse);

      await expectLater(
        manager.recordEvaluation(
          suite: 'security',
          status: 'unknown',
          actor: 'ci',
        ),
        throwsArgumentError,
      );
    },
  );

  test('file korup ditolak fail-closed', () async {
    await Directory(manager.directory).create(recursive: true);
    await File(manager.risksPath).writeAsString('{not json');

    await expectLater(manager.load(), throwsA(isA<AiGovernanceException>()));
  });

  test('runtime wiring memakai governance dan ESTOP yang sama', () async {
    final configDir = await Directory(
      p.join(temp.path, 'runtime-config'),
    ).create(recursive: true);
    final configFile = File(p.join(configDir.path, 'agent.yaml'));
    await configFile.writeAsString('''
profile: default
workspace: ${p.join(temp.path, 'runtime-workspace')}
storage:
  data_dir: ${p.join(temp.path, 'runtime-data')}
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
agent:
  max_iterations: 2
''');
    final runtime = await TikoRuntime.create(configPath: configFile.path);
    addTearDown(runtime.close);
    addTearDown(runtime.estop.release);

    final snapshot = await runtime.governance.snapshot();
    expect(snapshot['status'], 'draft');
    final created = await runtime.governance.createIncident(
      type: 'runtime_test',
      severity: 'high',
      summary: 'runtime wiring',
      actor: 'test',
    );

    expect(created['estop_engaged'], isTrue);
    expect(runtime.estop.isEngaged(), isTrue);
    final incident = created['incident'] as Map<String, dynamic>;
    await runtime.governance.resolveIncident(
      incident['id'] as String,
      actor: 'test',
      resolution: 'runtime test resolved',
    );
    expect(runtime.estop.isEngaged(), isTrue);
  });

  test('schema invalid di file ditolak sebagai governance exception', () async {
    await Directory(manager.directory).create(recursive: true);
    await File(manager.risksPath).writeAsString(
      jsonEncode(<Map<String, dynamic>>[
        <String, dynamic>{'id': 'BAD-SCHEMA'},
      ]),
    );

    await expectLater(manager.load(), throwsA(isA<AiGovernanceException>()));
  });

  test('mutasi lintas proses tidak kehilangan incident', () async {
    final first = AiGovernanceManager(
      dataDir: temp.path,
      idFactory: () => 'inc-first',
    );
    final second = AiGovernanceManager(
      dataDir: temp.path,
      idFactory: () => 'inc-second',
    );

    await Future.wait(<Future<Map<String, dynamic>>>[
      first.createIncident(
        type: 'first',
        severity: 'low',
        summary: 'first',
        actor: 'tester',
        engageEstop: false,
      ),
      second.createIncident(
        type: 'second',
        severity: 'low',
        summary: 'second',
        actor: 'tester',
        engageEstop: false,
      ),
    ]);

    final snapshot = await AiGovernanceManager(dataDir: temp.path).snapshot();
    final ids = (snapshot['incidents'] as List)
        .map((item) => item['id'])
        .toList();
    expect(ids, containsAll(<String>['inc-first', 'inc-second']));
  });

  test('snapshot tidak mengekspos objek mutable internal', () async {
    await manager.initialize();
    final snapshot = await manager.snapshot();
    (snapshot['risks'] as List).clear();

    final next = await manager.snapshot();
    expect((next['risks'] as List).length, 6);
    expect(jsonEncode(next), isNotEmpty);
  });
}
