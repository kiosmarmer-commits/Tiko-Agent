import 'dart:async';
import 'dart:io';

/// Abstract interface for skill management operations (P1-03).
/// Implementations provide concrete storage and retrieval for skill definitions,
/// metrics, and approval workflows.
abstract class SkillApi {
  /// List all available skills.
  Future<Map<String, dynamic>> listSkills(HttpRequest req);

  /// Get a specific skill by slug.
  Future<Map<String, dynamic>> getSkill(HttpRequest req, String slug);

  /// Get the history of a specific skill.
  Future<Map<String, dynamic>> getSkillHistory(HttpRequest req, String slug);

  /// Get metrics for a specific skill.
  Future<Map<String, dynamic>> getSkillMetrics(HttpRequest req, String slug);

  /// Record feedback for a skill.
  Future<Map<String, dynamic>> recordFeedback(HttpRequest req, String slug);

  /// Record turn-level feedback for a session (C1): routes 👍/👎 to the
  /// skills used in the session's last turn and to the self-evolution
  /// trajectory ledger.
  Future<Map<String, dynamic>> recordSessionFeedback(
    HttpRequest req,
    String sessionId,
  );

  /// Evaluate a skill.
  Future<Map<String, dynamic>> evaluateSkill(HttpRequest req, String slug);

  /// Approve a skill.
  Future<Map<String, dynamic>> approveSkill(HttpRequest req, String slug);

  /// Rollback a skill to a previous version.
  Future<Map<String, dynamic>> rollbackSkill(HttpRequest req, String slug);

  /// R4 (docs/26 §5): edit izin tools skill — body `tools` (list string,
  /// dedup, maks 64). Persist ke frontmatter `tools:` SKILL.md bila skill
  /// punya path; in-memory only untuk skill tanpa file.
  Future<Map<String, dynamic>> updateSkillTools(HttpRequest req, String slug);
}
