import 'dart:io';

import 'config_store.dart';

/// Fase 56 (Fase A settings UI) — API konfigurasi algoritma agent untuk
/// endpoint `GET /v1/config/agent` (snapshot) dan `PATCH /v1/config/agent`
/// (patch tervalidasi).
///
/// Fail-closed:
/// - Hanya dotted path di [whitelist] yang diekspos/dapat ditulis; section
///   yang memuat secret (mis. `providers`, `gateway`) tidak pernah masuk.
/// - Nilai `*_api_key` divalidasi sebagai referensi env (`env:VAR`); literal
///   secret disamarkan `[redacted]` di snapshot dan ditolak di patch.
/// - Patch divalidasi tipe + rentang sebelum ditulis, lalu di-commit sebagai
///   SATU revisi atomik via [ConfigStore.replacePaths] yang tervalidasi penuh
///   oleh `TikoConfig.load`.
/// - Perubahan berlaku setelah restart daemon (`applied: pending_restart`);
///   runtime tidak dimutasi mid-turn agar turn aktif tidak berubah perilaku.
class AgentConfigApi {
  AgentConfigApi({required this.configPath, required this.revisionsDir});

  final String configPath;
  final String revisionsDir;

  /// Cap jumlah update per patch (mencegah abuse body raksasa).
  static const int maxUpdatesPerPatch = 64;

  /// Whitelist dotted path → spesifikasi tipe. Grammar spesifikasi:
  /// `bool` | `int:<min>:<max>` | `num:<min>:<max>` (max kosong = tanpa batas
  /// atas) | `string` | `enum:a|b` | `list` | `envref` (string kosong atau
  /// `env:NAMA`). Rentang dicerminkan dari parser `TikoConfig` agar nilai
  /// yang ditolak API memang tidak akan diabaikan parser secara diam-diam.
  static const Map<String, String> whitelist = {
    // `adversarial_twin:` — twin verifikator (fase 55).
    'adversarial_twin.enabled': 'bool',
    'adversarial_twin.max_calls_per_day': 'int:1:200',
    'adversarial_twin.max_tokens_per_call': 'int:64:',
    'adversarial_twin.max_draft_chars': 'int:200:',
    'adversarial_twin.divergence_alert_below': 'num:0:1',
    'adversarial_twin.auto_on_high_risk': 'bool',
    // `deep_solve:` — deep solve ToT/LATS.
    'deep_solve.enabled': 'bool',
    'deep_solve.branching': 'int:1:4',
    'deep_solve.depth': 'int:1:3',
    'deep_solve.max_llm_calls': 'int:1:64',
    'deep_solve.max_tokens_per_call': 'int:1:',
    'deep_solve.max_wall_clock_sec': 'int:5:',
    // `task_classifier:` — klasifikasi tugas + keyword tambahan.
    'task_classifier.enabled': 'bool',
    'task_classifier.fast_max_chars': 'int:0:',
    'task_classifier.coding_keywords': 'list',
    'task_classifier.research_keywords': 'list',
    'task_classifier.knowledge_keywords': 'list',
    'task_classifier.plan_keywords': 'list',
    'task_classifier.deep_keywords': 'list',
    'task_classifier.tool_keywords': 'list',
    // `graph_rag:` — GraphRAG-lite (fase 34).
    'graph_rag.enabled': 'bool',
    'graph_rag.vault_dir': 'string',
    'graph_rag.max_hops': 'int:1:4',
    'graph_rag.max_notes': 'int:1:',
    // `group_chat:` — deliberasi multi-agent (fase 35).
    'group_chat.enabled': 'bool',
    'group_chat.max_rounds': 'int:1:24',
    'group_chat.max_chars_per_message': 'int:200:',
    'group_chat.max_transcript_messages': 'int:2:',
    'group_chat.speaker_selection': 'enum:auto|round_robin',
    'group_chat.max_agents': 'int:2:12',
    // `routine:` — rutinitas (fase 38).
    'routine.enabled': 'bool',
    'routine.max_steps': 'int:1:256',
    'routine.max_args_chars': 'int:64:',
    // `prompt_evolution:` — evolusi prompt (fase 36).
    'prompt_evolution.enabled': 'bool',
    'prompt_evolution.repeats': 'int:1:5',
    'prompt_evolution.max_tasks': 'int:1:100',
    'prompt_evolution.min_improvement': 'num:0:0.5',
    'prompt_evolution.max_guideline_chars': 'int:100:8000',
    'prompt_evolution.max_ledger_entries': 'int:5:500',
    // `critic:` — kritikus output.
    'critic.enabled': 'bool',
    'critic.mode': 'enum:deterministic|llm',
    // `swe:` — mode software engineering (fase 49).
    'swe.enabled': 'bool',
    'swe.max_iterations': 'int:1:8',
    // `voice:` — voice wiring (fase 55). Kunci API hanya referensi env.
    'voice.tts_provider': 'string',
    'voice.tts_base_url': 'string',
    'voice.tts_api_key': 'envref',
    'voice.default_voice': 'string',
    'voice.default_model': 'string',
    'voice.command_template': 'list',
    // `agent.*` — flag algoritma (fase 51–55 dan pendahulunya).
    'agent.deliberation': 'bool',
    'agent.domain_calibration': 'bool',
    'agent.domain_calibration_gate': 'bool',
    'agent.voi_gate': 'bool',
    'agent.voi_gate_enforce': 'bool',
    'agent.edit_loop_verify': 'bool',
    'agent.ide_integration': 'bool',
    'agent.computer_use': 'bool',
    'agent.memory_amem': 'bool',
    'voice.stt_provider': 'string',
    'voice.stt_base_url': 'string',
    'voice.stt_api_key': 'envref',
    'voice.stt_model': 'string',
    // `meta:` — katalog produk resmi Meta + Marketplace Approval
    // (docs/73 jalur A). Kunci API hanya referensi env.
    'meta.catalog_token': 'envref',
    'meta.catalog_base_url': 'string',
    'meta.catalog_version': 'string',
    'meta.catalog_id': 'string',
    'meta.merchant_settings_id': 'string',
    // docs/73 jalur B — draft listing semi-otomasi 9 marketplace.
    'agent.listing_draft': 'bool',
    'agent.auto_title': 'bool',
    'agent.title_model_upgrade': 'bool',
    'agent.interoception': 'bool',
    'agent.subgoal_contract': 'bool',
    'agent.self_model': 'bool',
    'agent.provenance_trust': 'bool',
    'agent.counterfactual_hints': 'bool',
    'agent.handoff_note': 'bool',
    'agent.value_density': 'bool',
    'agent.contradiction_reconcile': 'bool',
    'agent.error_recall': 'bool',
    'agent.rag_hyde': 'bool',
    'agent.nl_to_sql': 'bool',
    'agent.plan_execute': 'bool',
    'agent.preflight_compaction': 'bool',
    'agent.image_eviction': 'bool',
    'agent.interrupt_redirect': 'bool',
    'agent.context_compaction': 'bool',
    'agent.delta_compaction': 'bool',
    'agent.allow_host_exec': 'bool',
    'agent.container_persistent': 'bool',
    'agent.retry_strategy': 'bool',
    'agent.retry_strategy_attempts': 'int:0:3',
    'agent.turn_liveness_timeout_sec': 'int:1:',
    'agent.retry_wait_cap_sec': 'int:1:',
    'agent.fast_auto_seconds': 'int:0:',
    'agent.max_iterations': 'int:1:',
    'agent.max_tokens_per_task': 'int:1:',
    'agent.max_tool_calls': 'int:1:',
    'agent.max_wall_clock_sec': 'int:1:',
    'agent.compactor_threshold_ratio': 'num:0:1',
    'agent.compactor_keep_last_n': 'int:1:',
    'agent.compactor_max_soft_tokens': 'int:1:',
    'agent.tool_subset_k': 'int:1:',
    'agent.tool_subset_threshold': 'num:0:1',
    // Token-efficiency host wiring (docs/64): GAP-1/1b/3/4 (docs/42).
    'agent.stabilize_prefix': 'bool',
    'agent.tool_result_cache': 'bool',
    'agent.tool_result_cache_allowlist': 'list',
    'agent.adaptive_effort': 'bool',
    'agent.cache_accounting': 'bool',
    // Router cascade host (docs/66): GAP-2 (docs/42).
    'cascade.enabled': 'bool',
    'cascade.cheap': 'string',
    'cascade.verifier': 'string',
    'cascade.expensive': 'string',
    // Routing lanjutan (docs/67): weighted loadbalance + retry status codes.
    'routing.weighted_loadbalance': 'bool',
    'agent.retry_status_codes': 'list',
    // Semantic cache + guardrail jalur cascade (docs/68, default off).
    'cascade.answer_cache': 'bool',
    'cascade.guardrails': 'bool',
    // Social-commerce (docs/69): section `social:` SENGAJA TIDAK ada di
    // whitelist ini — operator-only (pola `autonomy:`): LLM tidak boleh
    // menyalakan posting/gerbang marketplace sendiri via REST/tool config.
    // Kredensial hanya env-ref / credential store di file config operator.
    'agent.credential_max_age_days': 'int:1:',
    'agent.delta_compaction_max_bullets': 'int:1:',
    'agent.daily_credit_limit_usd': 'num:0:',
    'agent.service_tier': 'string',
    'agent.reasoning_effort': 'string',
    'agent.db_search_paths': 'list',
  };

  /// Snapshot whitelist dari file config (sumber kebenaran pasca-restart).
  /// Melempar [StateError] bila file config tidak ada (runtime embedded).
  Future<Map<String, dynamic>> snapshot() async {
    final file = File(configPath);
    if (!file.existsSync()) {
      throw StateError('config tidak ditemukan: $configPath');
    }
    final root = ConfigStore.parseTopLevel(await file.readAsString());
    if (root == null) {
      throw StateError('config bukan mapping YAML valid: $configPath');
    }
    final sections = <String, dynamic>{};
    final agent = <String, dynamic>{};
    for (final entry in whitelist.entries) {
      final dot = entry.key.indexOf('.');
      final top = entry.key.substring(0, dot);
      final leaf = entry.key.substring(dot + 1);
      if (top == 'agent') {
        final section = root['agent'];
        if (section is Map && section.containsKey(leaf)) {
          agent[leaf] = _safe(section[leaf], entry.value);
        }
        continue;
      }
      final section = root[top];
      if (section is Map && section.containsKey(leaf)) {
        (sections[top] ??= <String, dynamic>{})[leaf] =
            _safe(section[leaf], entry.value);
      }
    }
    final store = ConfigStore(
      configPath: configPath,
      revisionsDir: revisionsDir,
    );
    return {
      'config_path': configPath,
      'revision': await store.currentRevision(),
      'restart_required': true,
      'sections': sections,
      'agent': agent,
    };
  }

  /// Patch tervalidasi: semua update divalidasi dulu (all-or-nothing),
  /// lalu ditulis sebagai satu commit atomik. Melempar [ArgumentError]
  /// bila ada path/tipe/rentang tidak valid (→ HTTP 400) dan [StateError]
  /// bila validasi commit penuh gagal (→ HTTP 409).
  Future<Map<String, dynamic>> patch(Map<String, dynamic> body) async {
    final updatesRaw = body['updates'];
    if (updatesRaw is! Map || updatesRaw.isEmpty) {
      throw ArgumentError(
        "body wajib memuat map non-kosong 'updates' berupa path → nilai",
      );
    }
    if (updatesRaw.length > maxUpdatesPerPatch) {
      throw ArgumentError(
        'terlalu banyak update (maks $maxUpdatesPerPatch per patch)',
      );
    }
    final updates = <String, dynamic>{};
    for (final entry in updatesRaw.entries) {
      final path = '${entry.key}';
      final spec = whitelist[path];
      if (spec == null) {
        throw ArgumentError(
          "path '$path' tidak ada di whitelist config agent",
        );
      }
      final reason = _validateValue(entry.value, spec);
      if (reason != null) {
        throw ArgumentError("nilai '$path' tidak valid: $reason");
      }
      updates[path] = entry.value;
    }
    final store = ConfigStore(
      configPath: configPath,
      revisionsDir: revisionsDir,
    );
    final (:revision, :issues) = await store.replacePaths(
      updates,
      actor: 'api',
      note: 'patch /v1/config/agent (${updates.length} key)',
    );
    final fatal = issues.where((i) => i.fatal).toList();
    if (fatal.isNotEmpty) {
      throw StateError(fatal.map((i) => '${i.path}: ${i.message}').join('; '));
    }
    return {
      'ok': true,
      'revision': revision,
      'applied': 'pending_restart',
      'updated': updates.keys.toList()..sort(),
    };
  }

  /// Samarkan nilai secret pada snapshot: referensi env dilewati, literal
  /// disamarkan (defense-in-depth — parser memang hanya memakai `env:`).
  dynamic _safe(dynamic value, String spec) {
    if (spec == 'envref' && value is String && !value.startsWith('env:')) {
      if (value.isEmpty) return value;
      return '[redacted]';
    }
    return value;
  }

  /// Validasi nilai terhadap spesifikasi; kembalikan null bila valid atau
  /// pesan kesalahan bila tidak.
  String? _validateValue(dynamic value, String spec) {
    if (spec == 'bool') {
      return value is bool ? null : 'wajib boolean';
    }
    if (spec.startsWith('int:') || spec.startsWith('num:')) {
      if (spec.startsWith('int:') && value is! int) {
        return 'wajib integer';
      }
      if (value is! num || !value.isFinite) return 'wajib angka';
      final parts = spec.split(':');
      final min = num.tryParse(parts[1]);
      final max = parts.length > 2 ? num.tryParse(parts[2]) : null;
      if (min != null && value < min) return 'harus >= $min';
      if (max != null && value > max) return 'harus <= $max';
      return null;
    }
    if (spec == 'string') {
      if (value is! String) return 'wajib string';
      if (value.length > 512) return 'terlalu panjang (maks 512 karakter)';
      return null;
    }
    if (spec.startsWith('enum:')) {
      final allowed = spec.substring(5).split('|');
      if (value is! String || !allowed.contains(value)) {
        return "wajib salah satu dari ${allowed.join('|')}";
      }
      return null;
    }
    if (spec == 'list') {
      if (value is! List) return 'wajib daftar string';
      if (value.length > 32) return 'terlalu banyak elemen (maks 32)';
      for (final item in value) {
        if (item is! String) return 'semua elemen wajib string';
        if (item.length > 256) {
          return 'elemen terlalu panjang (maks 256 karakter)';
        }
      }
      return null;
    }
    if (spec == 'envref') {
      if (value is! String) return 'wajib string referensi env';
      if (value.isNotEmpty && !value.startsWith('env:')) {
        return 'hanya menerima referensi env:NAMA_VAR, bukan literal secret';
      }
      return null;
    }
    return 'spesifikasi tipe tidak dikenal';
  }
}