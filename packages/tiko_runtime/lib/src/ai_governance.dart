import 'dart:convert';
import 'dart:io';

import 'package:agent_security/agent_security.dart';
import 'package:path/path.dart' as p;

import 'cross_process_lock.dart';
import 'estop.dart';
import 'event_bus.dart';

class AiGovernanceException extends FormatException {
  AiGovernanceException(super.message);
}

class AiGovernanceManager {
  AiGovernanceManager({
    required this.dataDir,
    this.estop,
    this.audit,
    this.events,
    this.onEvaluation,
    DateTime Function()? now,
    this.idFactory,
  }) : now = now ?? (() => DateTime.now().toUtc());

  static const int schemaVersion = 1;
  static const int maxRisks = 200;
  static const int maxSystems = 100;
  static const int maxIncidents = 500;
  static const int maxEvaluations = 200;
  static const Set<String> severities = {'low', 'medium', 'high', 'critical'};
  static const Set<String> riskStatuses = {
    'open',
    'mitigated',
    'accepted',
    'closed',
  };
  static const Set<String> reviewStatuses = {
    'draft',
    'pending',
    'approved',
    'rejected',
  };
  static const Set<String> deploymentModes = {
    'local',
    'cloud',
    'hybrid',
    'unknown',
  };

  static int _idSequence = 0;

  final String dataDir;
  final Estop? estop;
  final AuditLog? audit;
  final EventBus? events;
  final DateTime Function() now;
  final String Function()? idFactory;
  final Future<void> Function(Map<String, dynamic> evaluation)? onEvaluation;

  late List<Map<String, dynamic>> _risks;
  late List<Map<String, dynamic>> _systems;
  late List<Map<String, dynamic>> _incidents;
  late List<Map<String, dynamic>> _evaluations;
  bool _loaded = false;
  bool _initialized = false;

  String get directory => p.join(dataDir, 'governance');
  String get risksPath => p.join(directory, 'risk_register.json');
  String get systemsPath => p.join(directory, 'system_inventory.json');
  String get incidentsPath => p.join(directory, 'incidents.json');
  String get evaluationsPath => p.join(directory, 'evaluations.json');

  static Map<String, dynamic> defaultPolicy() => <String, dynamic>{
    'name': 'Tiko-Agent AI Governance Policy',
    'version': '1.0.0',
    'status': 'draft',
    'compliance_claim': 'none',
    'human_oversight': 'approval_gate_and_operator_review',
    'risk_acceptance': 'operator_required',
    'proposed_roles': <String, dynamic>{
      'operator': <String>[
        'risk_acceptance',
        'governance_initialization',
        'third_party_review',
      ],
      'security': <String>[
        'guardrail_review',
        'incident_triage',
      ],
      'evaluation': <String>[
        'regression_gate',
        'evaluation_record',
      ],
      'operations': <String>[
        'incident_response',
        'explicit_estop_recovery',
      ],
    },
    'proposed_review_gates': <String, dynamic>{
      'autopilot_or_godmode': 'operator_approval',
      'cloud_or_external_provider': 'third_party_review',
      'training_data': 'consent_per_scope',
      'production_model_promotion': 'evaluation_gate',
    },
    'framework_alignment': <String, dynamic>{
      'nist_ai_rmf': <String>['GOVERN', 'MAP', 'MEASURE', 'MANAGE'],
      'iso_iec_42001': 'management_system_alignment_only',
      'eu_ai_act': 'risk_based_review_required_before_high_risk_use',
    },
    'retention': <String, dynamic>{
      'status': 'operator_review_required',
      'audit_log_days': 30,
      'incident_records_days': 365,
      'evaluation_records_days': 365,
      'automated_deletion': false,
    },
  };

  static List<Map<String, dynamic>> defaultRisks() => <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'GOV-001',
      'title': 'Prompt injection dan untrusted content',
      'description':
          'Konten eksternal dapat memengaruhi instruksi atau tool agent.',
      'likelihood': 4,
      'impact': 5,
      'owner': 'security',
      'status': 'open',
      'controls': <String>[
        'PermissionGate',
        'PromptGuard',
        'session_taint',
        'ApprovalBroker',
      ],
      'treatment':
          'Pertahankan approval dan eval adversarial; review operator untuk use case berisiko tinggi.',
    },
    <String, dynamic>{
      'id': 'GOV-002',
      'title': 'Autonomi berlebihan',
      'description':
          'Autopilot atau godmode dapat memperluas aksi tanpa konfirmasi.',
      'likelihood': 3,
      'impact': 5,
      'owner': 'operator',
      'status': 'open',
      'controls': <String>[
        'AutonomyProfile',
        'ApprovalBroker',
        'Estop',
        'risk_critical_confirmation',
      ],
      'treatment':
          'Batasi profil autopilot dan review setiap perubahan autonomy config.',
    },
    <String, dynamic>{
      'id': 'GOV-003',
      'title': 'Kebocoran data dan secret',
      'description':
          'Data sensitif dapat keluar melalui output, memori, atau dataset training.',
      'likelihood': 3,
      'impact': 5,
      'owner': 'privacy',
      'status': 'open',
      'controls': <String>[
        'SecretRedactor',
        'OutputRail',
        'TrainingConsentLedger',
        'SecretRef',
      ],
      'treatment':
          'Wajibkan consent per scope dan review retensi sebelum training atau sharing.',
    },
    <String, dynamic>{
      'id': 'GOV-004',
      'title': 'Risiko provider dan pihak ketiga',
      'description':
          'Provider cloud, MCP, dan tool eksternal memiliki data flow dan ketergantungan vendor.',
      'likelihood': 3,
      'impact': 4,
      'owner': 'operator',
      'status': 'open',
      'controls': <String>[
        'ProviderConfigManager',
        'EgressPolicy',
        'SecretRef',
        'McpToolGuard',
      ],
      'treatment':
          'Review vendor, model, data flow, dan lisensi sebelum aktivasi produksi.',
    },
    <String, dynamic>{
      'id': 'GOV-005',
      'title': 'Insiden dan pemulihan tidak tercatat',
      'description':
          'Tanpa incident ledger dan runbook, respon serta recovery sulit diaudit.',
      'likelihood': 3,
      'impact': 4,
      'owner': 'operations',
      'status': 'open',
      'controls': <String>['AuditLog', 'AiGovernanceManager', 'Estop'],
      'treatment':
          'Catat insiden, aktor, mitigasi, dan waktu resolusi; release ESTOP secara eksplisit.',
    },
    <String, dynamic>{
      'id': 'GOV-006',
      'title': 'Drift model dan regresi evaluasi',
      'description':
          'Perubahan model, provider, atau dataset dapat menurunkan kualitas dan keamanan.',
      'likelihood': 3,
      'impact': 4,
      'owner': 'evaluation',
      'status': 'open',
      'controls': <String>[
        'BenchmarkSuite',
        'baseline_regression_gate',
        'bounded_autonomy_eval',
      ],
      'treatment':
          'Jalankan eval sebelum promosi model dan simpan metadata hasil evaluasi.',
    },
  ];

  static List<Map<String, dynamic>> defaultSystems() => <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'tiko-agent',
      'name': 'Tiko-Agent',
      'version': '0.3.0',
      'owner': 'operator',
      'purpose':
          'Local-first autonomous AI agent dengan CLI, daemon, tools, memory, dan gateway.',
      'data_classification': 'internal',
      'risk_tier': 'high',
      'status': 'draft',
      'third_party_review': 'pending',
      'models': <Map<String, dynamic>>[],
    },
  ];

  Future<void> load() async {
    if (_loaded) return;
    _risks =
        await _readList(risksPath, _normalizeRisk) ??
        <Map<String, dynamic>>[
          for (final item in defaultRisks()) _normalizeRisk(item),
        ];
    _systems =
        await _readList(systemsPath, _normalizeSystem) ??
        <Map<String, dynamic>>[
          for (final item in defaultSystems()) _normalizeSystem(item),
        ];
    _incidents =
        await _readList(incidentsPath, _normalizeIncident) ??
        <Map<String, dynamic>>[];
    _evaluations =
        await _readList(evaluationsPath, _normalizeEvaluation) ??
        <Map<String, dynamic>>[];
    _loaded = true;
    _initialized = await _allFilesExist();
  }

  Future<Map<String, dynamic>> initialize() => _withLock(() async {
    await _reload();
    await _writeIfMissing(risksPath, _risks);
    await _writeIfMissing(systemsPath, _systems);
    await _writeIfMissing(incidentsPath, _incidents);
    await _writeIfMissing(evaluationsPath, _evaluations);
    _initialized = true;
    return snapshot();
  });

  Future<Map<String, dynamic>> snapshot() async {
    await load();
    final openIncidents = _incidents
        .where((item) => item['status'] == 'open')
        .length;
    final highRisks = _risks
        .where(
          (item) =>
              item['status'] == 'open' &&
              (item['likelihood'] as int) * (item['impact'] as int) >= 15,
        )
        .length;
    final failedEvaluations = _evaluations
        .where((item) => item['status'] == 'fail')
        .length;
    final latestEvaluation = _evaluations.isEmpty
        ? null
        : _copy(_evaluations.last);
    return <String, dynamic>{
      'schema_version': schemaVersion,
      'initialized': _initialized,
      'status': 'draft',
      'policy': _copy(defaultPolicy()),
      'risks': _copyList(_risks),
      'systems': _copyList(_systems),
      'incidents': _copyList(_incidents),
      'evaluations': _copyList(_evaluations),
      'summary': <String, dynamic>{
        'risk_count': _risks.length,
        'high_open_risks': highRisks,
        'system_count': _systems.length,
        'open_incidents': openIncidents,
        'evaluation_count': _evaluations.length,
        'failed_evaluations': failedEvaluations,
      },
      'monitoring': <String, dynamic>{
        'status': 'partial',
        'production_monitoring': false,
        'signals': <String>[
          'audit_log',
          'approval_ledger',
          'estop',
          'benchmark_suite',
        ],
        'latest_evaluation': latestEvaluation,
        'attention_required': openIncidents > 0 || failedEvaluations > 0,
        'estop_engaged': estop?.isEngaged() ?? false,
      },
    };
  }

  Future<Map<String, dynamic>> upsertRisk(Map<String, dynamic> raw) =>
      _withLock(() async {
        await _reload();
        final risk = _normalizeRisk(raw);
        if (_risks.length >= maxRisks &&
            !_risks.any((item) => item['id'] == risk['id'])) {
          throw AiGovernanceException('risk register melebihi $maxRisks entri');
        }
        final index = _risks.indexWhere((item) => item['id'] == risk['id']);
        if (index < 0) {
          _risks.add(risk);
        } else {
          _risks[index] = risk;
        }
        await _writeList(risksPath, _risks);
        return _copy(risk);
      });

  Future<Map<String, dynamic>> upsertSystem(Map<String, dynamic> raw) =>
      _withLock(() async {
        await _reload();
        final system = _normalizeSystem(raw);
        if (_systems.length >= maxSystems &&
            !_systems.any((item) => item['id'] == system['id'])) {
          throw AiGovernanceException(
            'system inventory melebihi $maxSystems entri',
          );
        }
        final index = _systems.indexWhere((item) => item['id'] == system['id']);
        if (index < 0) {
          _systems.add(system);
        } else {
          _systems[index] = system;
        }
        await _writeList(systemsPath, _systems);
        return _copy(system);
      });

  Future<Map<String, dynamic>> createIncident({
    required String type,
    required String severity,
    required String summary,
    required String actor,
    bool engageEstop = true,
  }) => _withLock(() async {
    await _reload();
    final cleanType = _requiredText(type, 'type', 80);
    if (!RegExp(r'^[a-z0-9][a-z0-9_.-]*$').hasMatch(cleanType)) {
      throw ArgumentError(
        'type harus lowercase letter, digit, dot, dash, atau underscore',
      );
    }
    final cleanSeverity = _requiredText(severity, 'severity', 16);
    if (!severities.contains(cleanSeverity)) {
      throw ArgumentError('severity harus low, medium, high, atau critical');
    }
    final cleanActor = _requiredText(actor, 'actor', 128);
    final id = idFactory?.call() ?? _newId('inc');
    if (_incidents.any((item) => item['id'] == id)) {
      throw StateError('incident id sudah ada: $id');
    }
    if (engageEstop) {
      final safety = estop;
      if (safety == null) {
        throw StateError('ESTOP tidak tersedia untuk incident baru');
      }
      safety.engage('AI incident $id: $cleanType');
    }
    final incident = <String, dynamic>{
      'id': id,
      'type': cleanType,
      'severity': cleanSeverity,
      'summary': _redactText(summary, 'summary', 1000),
      'actor': _redactText(cleanActor, 'actor', 128),
      'status': 'open',
      'created_at': now().toUtc().toIso8601String(),
      'resolved_at': null,
      'resolution': null,
    };
    _incidents.add(incident);
    if (_incidents.length > maxIncidents) {
      _incidents.removeRange(0, _incidents.length - maxIncidents);
    }
    await _writeList(incidentsPath, _incidents);
    await _recordAudit(
      tool: 'governance.incident',
      risk: cleanSeverity,
      verdict: 'opened',
      args: <String, dynamic>{
        'incident_id': id,
        'type': cleanType,
        'actor': incident['actor'],
      },
      result: 'ESTOP ${engageEstop ? 'engaged' : 'not_requested'}',
    );
    events?.emit('governance.incident.opened', <String, dynamic>{
      'incident_id': id,
      'severity': cleanSeverity,
      'type': cleanType,
    });
    return <String, dynamic>{
      'incident': _copy(incident),
      'estop_engaged': estop?.isEngaged() ?? false,
    };
  });

  Future<Map<String, dynamic>> resolveIncident(
    String id, {
    required String actor,
    required String resolution,
  }) => _withLock(() async {
    await _reload();
    final index = _incidents.indexWhere((item) => item['id'] == id);
    if (index < 0) {
      throw StateError('incident tidak ditemukan: $id');
    }
    final current = _incidents[index];
    if (current['status'] != 'open') {
      throw StateError('incident sudah diselesaikan: $id');
    }
    final cleanActor = _redactText(actor, 'actor', 128);
    final cleanResolution = _redactText(resolution, 'resolution', 2000);
    final updated = <String, dynamic>{
      ...current,
      'status': 'resolved',
      'resolved_at': now().toUtc().toIso8601String(),
      'resolution_actor': cleanActor,
      'resolution': cleanResolution,
    };
    _incidents[index] = updated;
    await _writeList(incidentsPath, _incidents);
    await _recordAudit(
      tool: 'governance.incident',
      risk: current['severity'] as String,
      verdict: 'resolved',
      args: <String, dynamic>{'incident_id': id, 'actor': cleanActor},
      result: cleanResolution,
    );
    events?.emit('governance.incident.resolved', <String, dynamic>{
      'incident_id': id,
      'actor': cleanActor,
    });
    return <String, dynamic>{
      'incident': _copy(updated),
      'estop_engaged': estop?.isEngaged() ?? false,
      'note':
          'ESTOP tidak dilepas otomatis; gunakan /resume atau estop release secara eksplisit.',
    };
  });

  Future<Map<String, dynamic>> recordEvaluation({
    required String suite,
    required String status,
    required String actor,
    num? score,
    num? baselineScore,
    String? notes,
  }) => _withLock(() async {
    await _reload();
    final cleanSuite = _redactText(suite, 'suite', 120);
    final cleanStatus = _requiredText(status, 'status', 16);
    if (cleanStatus != 'pass' && cleanStatus != 'fail') {
      throw ArgumentError('status evaluasi harus pass atau fail');
    }
    final cleanActor = _redactText(actor, 'actor', 128);
    if (score != null && (score.isNaN || score.isInfinite)) {
      throw ArgumentError('score harus finite');
    }
    if (baselineScore != null &&
        (baselineScore.isNaN || baselineScore.isInfinite)) {
      throw ArgumentError('baseline_score harus finite');
    }
    final evaluation = <String, dynamic>{
      'id': _newId('eval'),
      'suite': cleanSuite,
      'status': cleanStatus,
      'score': score,
      'baseline_score': baselineScore,
      'notes': notes == null ? null : _redactText(notes, 'notes', 2000),
      'actor': cleanActor,
      'created_at': now().toUtc().toIso8601String(),
    };
    _evaluations.add(evaluation);
    if (_evaluations.length > maxEvaluations) {
      _evaluations.removeRange(0, _evaluations.length - maxEvaluations);
    }
    await _writeList(evaluationsPath, _evaluations);
    if (onEvaluation != null) {
      try {
        await onEvaluation!(_copy(evaluation));
      } catch (_) {} // best-effort
    }
    await _recordAudit(
      tool: 'governance.evaluation',
      risk: 'low',
      verdict: cleanStatus,
      args: <String, dynamic>{
        'evaluation_id': evaluation['id'],
        'suite': cleanSuite,
        'actor': cleanActor,
      },
      result: score == null ? null : 'score=$score',
    );
    events?.emit('governance.evaluation.recorded', <String, dynamic>{
      'evaluation_id': evaluation['id'],
      'suite': cleanSuite,
      'status': cleanStatus,
    });
    return _copy(evaluation);
  });

  Future<T> _withLock<T>(Future<T> Function() action) async {
    final lock = CrossProcessLock(p.join(directory, 'governance.lock'));
    final ticket = await lock.acquire();
    try {
      return await action();
    } finally {
      await ticket.release();
    }
  }

  Future<void> _reload() async {
    _loaded = false;
    await load();
  }

  Future<void> _recordAudit({
    required String tool,
    required String risk,
    required String verdict,
    required Map<String, dynamic> args,
    String? result,
  }) async {
    final logger = audit;
    if (logger == null) return;
    await logger.log(
      sessionId: 'governance',
      tool: tool,
      args: args,
      risk: risk,
      verdict: verdict,
      resultSummary: result,
    );
  }

  String _newId(String prefix) {
    _idSequence += 1;
    return '${prefix}_${now().toUtc().microsecondsSinceEpoch}_$_idSequence';
  }

  String _redactText(String value, String field, int maxLength) {
    final clean = _requiredText(value, field, maxLength * 4);
    final redacted = SecretRedactor().redact(clean);
    if (redacted.isEmpty) {
      throw ArgumentError('$field tidak boleh kosong setelah redaksi');
    }
    return redacted.length > maxLength
        ? redacted.substring(0, maxLength)
        : redacted;
  }

  static String _requiredText(String value, String field, int maxLength) {
    final clean = value.trim();
    if (clean.isEmpty) {
      throw ArgumentError('$field wajib diisi');
    }
    if (clean.length > maxLength) {
      throw ArgumentError('$field maksimal $maxLength karakter');
    }
    return clean;
  }

  static Map<String, dynamic> _normalizeRisk(Map<String, dynamic> raw) {
    final id = _requiredText(raw['id']?.toString() ?? '', 'id', 80);
    final likelihood = raw['likelihood'];
    final impact = raw['impact'];
    if (likelihood is! int || likelihood < 1 || likelihood > 5) {
      throw AiGovernanceException('risk $id: likelihood harus integer 1..5');
    }
    if (impact is! int || impact < 1 || impact > 5) {
      throw AiGovernanceException('risk $id: impact harus integer 1..5');
    }
    final status = raw['status']?.toString() ?? 'open';
    if (!riskStatuses.contains(status)) {
      throw AiGovernanceException('risk $id: status tidak dikenal: $status');
    }
    return <String, dynamic>{
      'id': id,
      'title': _requiredText(raw['title']?.toString() ?? '', 'title', 200),
      'description': raw['description']?.toString() ?? '',
      'likelihood': likelihood,
      'impact': impact,
      'score': likelihood * impact,
      'owner': _requiredText(raw['owner']?.toString() ?? '', 'owner', 128),
      'status': status,
      'controls': _stringList(raw['controls'], 'controls'),
      'treatment': raw['treatment']?.toString() ?? '',
    };
  }

  static Map<String, dynamic> _normalizeSystem(Map<String, dynamic> raw) {
    final id = _requiredText(raw['id']?.toString() ?? '', 'id', 80);
    final riskTier = _requiredText(
      raw['risk_tier']?.toString() ?? 'high',
      'risk_tier',
      16,
    );
    if (!severities.contains(riskTier)) {
      throw AiGovernanceException('system $id: risk_tier tidak dikenal');
    }
    final status = raw['status']?.toString() ?? 'draft';
    if (!reviewStatuses.contains(status)) {
      throw AiGovernanceException('system $id: status tidak dikenal: $status');
    }
    final thirdParty = raw['third_party_review']?.toString() ?? 'pending';
    if (!reviewStatuses.contains(thirdParty)) {
      throw AiGovernanceException(
        'system $id: third_party_review tidak dikenal',
      );
    }
    final rawModels = raw['models'];
    if (rawModels != null && rawModels is! List) {
      throw AiGovernanceException('system $id: models harus list');
    }
    final models = <Map<String, dynamic>>[
      for (final item in rawModels as List? ?? const [])
        _normalizeModel(id, item),
    ];
    return <String, dynamic>{
      'id': id,
      'name': _requiredText(raw['name']?.toString() ?? '', 'name', 200),
      'version': raw['version']?.toString() ?? 'unknown',
      'owner': _requiredText(raw['owner']?.toString() ?? '', 'owner', 128),
      'purpose': _requiredText(
        raw['purpose']?.toString() ?? '',
        'purpose',
        1000,
      ),
      'data_classification':
          raw['data_classification']?.toString() ?? 'internal',
      'risk_tier': riskTier,
      'status': status,
      'third_party_review': thirdParty,
      'models': models,
    };
  }

  static Map<String, dynamic> _normalizeModel(String systemId, Object? raw) {
    if (raw is! Map) {
      throw AiGovernanceException('system $systemId: model harus object');
    }
    final model = Map<String, dynamic>.from(raw);
    final provider = _requiredText(
      model['provider']?.toString() ?? '',
      'provider',
      120,
    );
    final name = _requiredText(model['model']?.toString() ?? '', 'model', 200);
    final deployment = model['deployment']?.toString() ?? 'unknown';
    if (!deploymentModes.contains(deployment)) {
      throw AiGovernanceException(
        'system $systemId: deployment model tidak dikenal',
      );
    }
    final reviewStatus = model['review_status']?.toString() ?? 'pending';
    if (!reviewStatuses.contains(reviewStatus)) {
      throw AiGovernanceException(
        'system $systemId: model review_status tidak dikenal',
      );
    }
    return <String, dynamic>{
      'provider': provider,
      'model': name,
      'deployment': deployment,
      'intended_use': model['intended_use']?.toString() ?? '',
      'limitations': model['limitations']?.toString() ?? '',
      'evaluation': model['evaluation']?.toString() ?? '',
      'review_status': reviewStatus,
    };
  }

  static Map<String, dynamic> _normalizeIncident(Map<String, dynamic> raw) {
    final id = _requiredText(raw['id']?.toString() ?? '', 'id', 120);
    final status = raw['status']?.toString() ?? 'open';
    if (status != 'open' && status != 'resolved') {
      throw AiGovernanceException('incident $id: status tidak dikenal');
    }
    final severity = _requiredText(
      raw['severity']?.toString() ?? '',
      'severity',
      16,
    );
    if (!severities.contains(severity)) {
      throw AiGovernanceException('incident $id: severity tidak dikenal');
    }
    _timestamp(raw['created_at'], 'created_at', required: true);
    if (raw['resolved_at'] != null) {
      _timestamp(raw['resolved_at'], 'resolved_at', required: false);
    }
    return <String, dynamic>{
      'id': id,
      'type': _requiredText(raw['type']?.toString() ?? '', 'type', 80),
      'severity': severity,
      'summary': raw['summary']?.toString() ?? '',
      'actor': raw['actor']?.toString() ?? '',
      'status': status,
      'created_at': raw['created_at'].toString(),
      'resolved_at': raw['resolved_at']?.toString(),
      'resolution_actor': raw['resolution_actor']?.toString(),
      'resolution': raw['resolution']?.toString(),
    };
  }

  static Map<String, dynamic> _normalizeEvaluation(Map<String, dynamic> raw) {
    final id = _requiredText(raw['id']?.toString() ?? '', 'id', 120);
    final status = raw['status']?.toString() ?? '';
    if (status != 'pass' && status != 'fail') {
      throw AiGovernanceException(
        'evaluation $id: status harus pass atau fail',
      );
    }
    _timestamp(raw['created_at'], 'created_at', required: true);
    final score = raw['score'];
    final baseline = raw['baseline_score'];
    if (score != null && score is! num) {
      throw AiGovernanceException('evaluation $id: score harus number');
    }
    if (baseline != null && baseline is! num) {
      throw AiGovernanceException(
        'evaluation $id: baseline_score harus number',
      );
    }
    return <String, dynamic>{
      'id': id,
      'suite': _requiredText(raw['suite']?.toString() ?? '', 'suite', 120),
      'status': status,
      'score': score,
      'baseline_score': baseline,
      'notes': raw['notes']?.toString(),
      'actor': raw['actor']?.toString() ?? '',
      'created_at': raw['created_at'].toString(),
    };
  }

  static void _timestamp(
    Object? value,
    String field, {
    required bool required,
  }) {
    if (value == null) {
      if (required) {
        throw AiGovernanceException('$field wajib diisi');
      }
      return;
    }
    if (DateTime.tryParse(value.toString()) == null) {
      throw AiGovernanceException('$field bukan timestamp ISO valid');
    }
  }

  static List<String> _stringList(Object? value, String field) {
    if (value == null) return <String>[];
    if (value is! List) {
      throw AiGovernanceException('$field harus list string');
    }
    return <String>[
      for (final item in value)
        if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
  }

  Future<List<Map<String, dynamic>>?> _readList(
    String path,
    Map<String, dynamic> Function(Map<String, dynamic>) normalize,
  ) async {
    final file = File(path);
    if (!await file.exists()) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(await file.readAsString());
    } on FormatException catch (error) {
      throw AiGovernanceException('JSON korup di $path: ${error.message}');
    }
    if (decoded is! List) {
      throw AiGovernanceException('Isi $path harus JSON list');
    }
    final result = <Map<String, dynamic>>[];
    for (final item in decoded) {
      if (item is! Map) {
        throw AiGovernanceException('Entri di $path harus JSON object');
      }
      try {
        result.add(normalize(Map<String, dynamic>.from(item)));
      } on ArgumentError catch (error) {
        throw AiGovernanceException(
          'Entri invalid di $path: ${error.message ?? error}',
        );
      }
    }
    return result;
  }

  Future<void> _writeIfMissing(
    String path,
    List<Map<String, dynamic>> value,
  ) async {
    if (await File(path).exists()) return;
    await _writeList(path, value);
  }

  Future<void> _writeList(String path, List<Map<String, dynamic>> value) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final temporary = File(
      '${file.path}.${now().toUtc().microsecondsSinceEpoch}.$_idSequence.tmp',
    );
    _idSequence += 1;
    await temporary.writeAsString(
      '${const JsonEncoder.withIndent('  ').convert(value)}\n',
      flush: true,
    );
    await temporary.rename(file.path);
  }

  Future<bool> _allFilesExist() async =>
      await File(risksPath).exists() &&
      await File(systemsPath).exists() &&
      await File(incidentsPath).exists() &&
      await File(evaluationsPath).exists();

  static Map<String, dynamic> _copy(Map<String, dynamic> value) =>
      jsonDecode(jsonEncode(value)) as Map<String, dynamic>;

  static List<Map<String, dynamic>> _copyList(
    List<Map<String, dynamic>> value,
  ) => <Map<String, dynamic>>[for (final item in value) _copy(item)];
}
