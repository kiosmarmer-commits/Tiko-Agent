/// Fase 53 — S12 adversarial twin / kembar adversarial (docs/33 §5):
/// langkah berisiko tinggi → satu panggilan LLM kedua yang bertugas
/// MENYERANG draft (cari asumsi keliru, skenario gagal, efek samping).
/// Divergence draft-vs-serangan menjadi sinyal kualitas: divergence rendah
/// pada draft kompleks = red flag (kembar cuma menggema), divergence
/// tinggi = ada sudut pandang baru yang layak diperiksa.
///
/// Opt-in ketat: config `adversarial_twin.enabled` default **false**
/// (panggilan LLM berbiaya). Budget: cap panggilan per UTC day + cap
/// wall-clock per panggilan tidak melebihi [maxTokensPerCall]. Event
/// bebas-konten (`twin.verdict` — hanya panjang/divergence, tanpa isi).
/// Parsing output fail-closed; never-raises.
library;

import 'dart:async';

import 'package:agent_core/agent_core.dart';

import 'event_bus.dart';
import 'tiko_config.dart';

class TwinVerdict {
  const TwinVerdict({
    required this.attack,
    required this.divergence,
    required this.echoFlag,
  });

  final String attack;

  /// 0..1 — Jaccard token antara draft dan serangan (rendah = berbeda).
  final double divergence;

  /// True bila serangan terdeteksi cuma menggema draft (red flag).
  final bool echoFlag;

  Map<String, dynamic> toJson() => {
        'attack': attack,
        'divergence': divergence,
        'echo_flag': echoFlag,
      };
}

class AdversarialTwinException implements Exception {
  const AdversarialTwinException(this.message);
  final String message;

  @override
  String toString() => 'AdversarialTwinException: $message';
}

class AdversarialTwinEngine {
  AdversarialTwinEngine({
    required LlmProvider llm,
    this.config = const AdversarialTwinCfg(),
    String Function()? dayKey,
  })  : _llm = llm,
        _dayKey = dayKey ?? _defaultDayKey;

  final LlmProvider _llm;
  final AdversarialTwinCfg config;
  final String Function() _dayKey;

  String _day = '';
  int _callsToday = 0;

  int get callsToday => _callsToday;

  static String _defaultDayKey() =>
      DateTime.now().toUtc().toIso8601String().substring(0, 10);

  /// Serang [draft] dengan satu panggilan LLM. Fail-closed: draft kosong,
  /// budget habis, atau respons kosong → exception (tool pemanggil yang
  /// menampilkan error jujur); tidak pernah menggema draft sebagai hasil.
  Future<TwinVerdict> attack(String rawDraft) async {
    var draft = rawDraft.trim();
    if (draft.isEmpty) {
      throw const AdversarialTwinException('draft wajib diisi');
    }
    if (draft.length > config.maxDraftChars) {
      draft = draft.substring(0, config.maxDraftChars);
    }
    _rollover();
    if (_callsToday >= config.maxCallsPerDay) {
      throw const AdversarialTwinException(
          'budget panggilan twin harian habis');
    }
    final attack = await _invoke(draft);
    if (attack.trim().isEmpty) {
      throw const AdversarialTwinException('twin mengembalikan serangan kosong');
    }
    final divergence = _divergence(draft, attack);
    final echoFlag =
        draft.length > 200 && divergence < config.divergenceAlertBelow;
    _callsToday += 1;
    return TwinVerdict(
      attack: attack.trim().length > config.maxDraftChars
          ? '${attack.trim().substring(0, config.maxDraftChars)}…'
          : attack.trim(),
      divergence: divergence,
      echoFlag: echoFlag,
    );
  }

  Future<String> _invoke(String draft) async {
    final request = ChatRequest(
      messages: [
        const ChatMessage(
          role: 'system',
          content: '''
You are an adversarial twin reviewing another model's plan or claim.
Your ONLY job is to attack it: find wrong assumptions, missing failure
modes, side effects, and unstated dependencies. Reply in Indonesian with
a compact numbered list (max 5 items, max 80 chars each).
Never praise, never summarize, never restate the draft as-is.
If the draft is trivially fine, reply with exactly: NONE
''',
        ),
        ChatMessage(role: 'user', content: 'DRAFT:\n$draft'),
      ],
      stream: false,
      temperature: 0.0,
      maxTokens: config.maxTokensPerCall,
    );
    final buffer = StringBuffer();
    await for (final event in _llm.chat(request)) {
      if (event is LlmTextDelta) buffer.write(event.delta);
      if (event is LlmDone && event.finishReason == 'error') {
        throw const AdversarialTwinException('twin gagal memanggil LLM');
      }
    }
    final out = buffer.toString().trim();
    return out == 'NONE' ? '' : out;
  }

  /// Divergence = 1 - Jaccard token (huruf/angka >= 3 char).
  static double _divergence(String draft, String attack) {
    final a = _tokens(draft);
    final b = _tokens(attack);
    if (a.isEmpty || b.isEmpty) return 1.0;
    final union = a.union(b).length;
    return union == 0 ? 1.0 : 1.0 - a.intersection(b).length / union;
  }

  static Set<String> _tokens(String text) => text
      .toLowerCase()
      .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
      .where((t) => t.length >= 3)
      .toSet();

  void _rollover() {
    final day = _dayKey();
    if (day != _day) {
      _day = day;
      _callsToday = 0;
    }
  }
}

/// Tool `adversarial_twin` — hanya terdaftar bila config enabled.
class AdversarialTwinTool extends Tool {
  AdversarialTwinTool(this._engine, this._events);

  final AdversarialTwinEngine _engine;
  final EventBus? _events;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'adversarial_twin',
        description:
            'Kembar adversarial: kirim draft rencana/klaim berisiko tinggi '
            'untuk diserang LLM kedua (asumsi keliru, skenario gagal, efek '
            'samping). Divergence draft-vs-serangan dilaporkan sebagai '
            'sinyal kualitas. Gunakan untuk langkah berisiko tinggi saja — '
            'setiap panggilan berbiaya.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'draft': {
              'type': 'string',
              'description': 'Rencana/klaim yang akan diserang.',
            },
          },
          'required': ['draft'],
        },
        risk: 'low',
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final draft = '${args['draft'] ?? ''}';
    try {
      final verdict = await _engine.attack(draft);
      try {
        _events?.emit('twin.verdict', {
          'divergence': verdict.divergence,
          'echo_flag': verdict.echoFlag,
          'attack_chars': verdict.attack.length,
        });
      } catch (_) {} // best-effort
      final flag = verdict.echoFlag
          ? '\nRED FLAG: serangan terlalu mirip draft (divergence rendah) '
              '— periksa ulang draft secara mandiri.'
          : '';
      return ToolResult(
        callId: '',
        content: 'divergence: ${verdict.divergence.toStringAsFixed(2)}$flag\n'
            'SERANGAN:\n${verdict.attack}',
      );
    } on AdversarialTwinException catch (e) {
      return ToolResult(callId: '', content: e.message, isError: true);
    } catch (e) {
      return ToolResult(
        callId: '',
        content: 'twin gagal: $e',
        isError: true,
      );
    }
  }
}
