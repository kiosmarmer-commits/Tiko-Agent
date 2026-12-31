import 'package:agent_core/agent_core.dart';
import 'package:agent_security/agent_security.dart';

enum AgentGuardrailStage { input, output, tool, permission }

class AgentGuardrailDecision {
  const AgentGuardrailDecision({
    required this.stage,
    required this.action,
    required this.severity,
    this.runId,
    this.sessionId,
    this.tool,
    this.ruleIds = const [],
    this.reason,
  });

  final AgentGuardrailStage stage;
  final String action;
  final String severity;
  final String? runId;
  final String? sessionId;
  final String? tool;
  final List<String> ruleIds;
  final String? reason;

  Map<String, dynamic> toJson() => {
    'stage': stage.name,
    'action': action,
    'severity': severity,
    if (runId != null) 'run_id': runId,
    if (sessionId != null) 'session_id': sessionId,
    if (tool != null) 'tool': tool,
    'rule_ids': ruleIds,
    if (reason != null) 'reason': reason,
  };
}

class AgentGuardrailInspection {
  const AgentGuardrailInspection({
    required this.text,
    required this.verdict,
    required this.blocked,
  });

  final String text;
  final GuardVerdict verdict;
  final bool blocked;
}

class AgentGuardrailPipeline {
  AgentGuardrailPipeline({
    PromptGuard? guard,
    SecretRedactor? redactor,
    this.onDecision,
  }) : _guard = guard ?? const PromptGuard(),
       _redactor = redactor ?? SecretRedactor(),
       _outputRail = OutputRail(guard: guard, redactor: redactor);

  final PromptGuard _guard;
  final SecretRedactor _redactor;
  final OutputRail _outputRail;
  final void Function(AgentGuardrailDecision decision)? onDecision;

  AgentGuardrailInspection input(
    String text, {
    Provenance provenance = Provenance.user,
    String? runId,
    String? sessionId,
  }) {
    final verdict = _guard.inspectInput(text, provenance: provenance);
    _record(
      stage: AgentGuardrailStage.input,
      action: verdict.blocked
          ? 'block'
          : verdict.sanitizedText == null
          ? verdict.action.name
          : 'sanitize',
      severity: verdict.severity.name,
      runId: runId,
      sessionId: sessionId,
      findings: verdict.findings,
    );
    return AgentGuardrailInspection(
      text: verdict.sanitizedText ?? text,
      verdict: verdict,
      blocked: verdict.blocked,
    );
  }

  OutputRailResult output(String text, {String? runId, String? sessionId}) {
    final result = _outputRail.apply(text);
    _record(
      stage: AgentGuardrailStage.output,
      action: result.blocked
          ? 'block'
          : result.text != text
          ? 'sanitize'
          : result.verdict.action.name,
      severity: result.verdict.severity.name,
      runId: runId,
      sessionId: sessionId,
      findings: result.verdict.findings,
    );
    return result;
  }

  ToolResult toolResult(
    ToolCall call,
    ToolResult result, {
    String? runId,
    String? sessionId,
  }) {
    final injection = _guard.inspectInput(
      result.content,
      provenance: Provenance.mcp,
    );
    final contentBeforeOutput = injection.sanitizedText ?? result.content;
    final outbound = _outputRail.apply(contentBeforeOutput);
    final blocked = injection.blocked || outbound.blocked;
    final findings = [...injection.findings, ...outbound.verdict.findings];
    final sanitized =
        injection.sanitizedText != null ||
        outbound.verdict.sanitizedText != null ||
        outbound.text != contentBeforeOutput;
    _record(
      stage: AgentGuardrailStage.tool,
      action: blocked
          ? 'block'
          : sanitized
          ? 'sanitize'
          : 'allow',
      severity: _highestSeverity([
        injection.severity,
        outbound.verdict.severity,
      ]),
      runId: runId,
      sessionId: sessionId,
      tool: call.name,
      findings: findings,
    );
    if (blocked) {
      return ToolResult(
        callId: result.callId,
        content:
            'Tool output blocked by guardrail: '
            '${findings.map((finding) => finding.ruleId).join(', ')}',
        isError: true,
        durationMs: result.durationMs,
      );
    }
    return ToolResult(
      callId: result.callId,
      content: outbound.text,
      isError: result.isError,
      durationMs: result.durationMs,
      discoveredTools: result.discoveredTools,
    );
  }

  void permission(
    ToolCall call,
    PermissionResult result, {
    String? runId,
    String? sessionId,
  }) {
    _record(
      stage: AgentGuardrailStage.permission,
      action: result.verdict.name,
      severity: 'info',
      runId: runId,
      sessionId: sessionId,
      tool: call.name,
      reason: result.reason,
    );
  }

  void _record({
    required AgentGuardrailStage stage,
    required String action,
    required String severity,
    String? runId,
    String? sessionId,
    String? tool,
    List<GuardFinding> findings = const [],
    String? reason,
  }) {
    final decision = AgentGuardrailDecision(
      stage: stage,
      action: action,
      severity: severity,
      runId: runId,
      sessionId: sessionId,
      tool: tool,
      ruleIds: [for (final finding in findings) finding.ruleId],
      reason: reason == null ? null : _safeReason(reason),
    );
    try {
      onDecision?.call(decision);
    } catch (_) {} // best-effort
  }

  String _safeReason(String reason) {
    final redacted = _redactor.redact(reason).replaceAll('\n', ' ');
    return redacted.length <= 240 ? redacted : '${redacted.substring(0, 240)}…';
  }

  static String _highestSeverity(List<GuardSeverity> values) {
    final sorted = List<GuardSeverity>.of(values)
      ..sort((a, b) => a.index.compareTo(b.index));
    return sorted.isEmpty ? 'none' : sorted.last.name;
  }
}

class AgentGuardrailToolExecutor implements ToolExecutor {
  const AgentGuardrailToolExecutor({
    required this.inner,
    required this.pipeline,
    this.runId,
    this.sessionId,
  });

  final ToolExecutor inner;
  final AgentGuardrailPipeline pipeline;
  final String? runId;
  final String? sessionId;

  @override
  Future<ToolResult> run(ToolCall call, ToolContext ctx) async {
    final result = await inner.run(call, ctx);
    return pipeline.toolResult(
      call,
      result,
      runId: runId,
      sessionId: sessionId,
    );
  }
}

class AgentGuardrailPermissionGate implements PermissionGate {
  const AgentGuardrailPermissionGate({
    required this.inner,
    required this.pipeline,
    this.runId,
    this.sessionId,
  });

  final PermissionGate inner;
  final AgentGuardrailPipeline pipeline;
  final String? runId;
  final String? sessionId;

  @override
  Future<PermissionResult> check(ToolCall call, Session session) async {
    final result = await inner.check(call, session);
    pipeline.permission(call, result, runId: runId, sessionId: sessionId);
    return result;
  }
}
