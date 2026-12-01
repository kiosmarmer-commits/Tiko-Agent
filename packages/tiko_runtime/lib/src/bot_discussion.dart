import 'dart:convert';

import 'package:agent_core/agent_core.dart';

import 'bot_mode.dart';

/// F15 — diskusi antar-bot multi-turn (paritas "bot teams" Grok/Claude):
/// beberapa bot berdebat/kolaborasi atas satu topik selama beberapa ronde.
/// Setiap ronde, tiap bot melihat topik + semua pernyataan sebelumnya dan
/// menghasilkan kontribusi via persona-nya sendiri (turn chat sesi
/// ter-bind — persona, model, allowlist, budget bot berlaku penuh), lalu
/// bot penyintesis merangkum titik temuan dan ketidaksepakatan.
///
/// Konvensi repo:
/// - **Bounded:** maks [BotDiscussTool.maxBots] bot dan [maxRounds] ronde,
///   teks pernyataan dipotong ke maxStatementChars.
/// - **Fail-soft per kontribusi:** gagalan satu bot dicatat jujur di
///   laporan, diskusi lanjut; isError hanya bila SEMUA kontribusi gagal.
/// - **Never-raises:** validasi input jujur, orchestrasi dibungkus try.
class BotDiscussTool implements Tool {
  BotDiscussTool({
    required BotStore store,
    required this.runner,
    this.maxBots = 5,
    this.maxRounds = 3,
    this.maxStatementChars = 2000,
  }) : _store = store;

  final BotStore _store;

  /// Menjalankan satu turn diskusi sebagai [bot] di [sessionId] (host yang
  /// menyuntikkan; closure runtime melakukan bind/unbind sesi dedikasi).
  /// Melempar = kontribusi gagal (dicatat jujur per kontribusi).
  final Future<String> Function(BotProfile bot, String prompt, String sessionId)
      runner;

  final int maxBots;
  final int maxRounds;
  final int maxStatementChars;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'bot_discuss',
        description:
            'Diskusi antar-bot multi-turn: beberapa bot berdebat/kolaborasi '
            'atas satu topik selama beberapa ronde via persona masing-masing, '
            'lalu satu bot menyintesis titik temuan dan ketidaksepakatan. '
            'Bot pause/tanpa persona ditolak fail-closed.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'topic': {
              'type': 'string',
              'description': 'Topik/pertanyaan diskusi (5..2000 karakter).',
            },
            'bot_ids': {
              'type': 'array',
              'items': {'type': 'string'},
              'description':
                  'Id bot peserta (maks 5, urutan = giliran bicara); kosong = semua bot aktif.',
            },
            'rounds': {
              'type': 'integer',
              'description': 'Jumlah ronde diskusi (1..3, default 2).',
            },
          },
          'required': ['topic'],
        },
        risk: 'medium',
        timeoutSec: 600,
        maxOutputChars: 30000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final topic = ((args['topic'] as String?) ?? '').trim();
    if (topic.length < 5 || topic.length > 2000) {
      return const ToolResult(
        callId: '',
        content: 'topic wajib 5..2000 karakter.',
        isError: true,
      );
    }
    final requested = (args['bot_ids'] as List?)
            ?.map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const <String>[];
    final participants = <BotProfile>[];
    for (final id in requested) {
      final bot = _store.get(id);
      if (bot == null) {
        return ToolResult(
          callId: '',
          content: 'bot tidak ditemukan: $id',
          isError: true,
        );
      }
      if (bot.paused) {
        return ToolResult(
          callId: '',
          content:
              'bot "$id" sedang pause — resume dulu via bot_manage action=resume.',
          isError: true,
        );
      }
      if (bot.persona.trim().isEmpty) {
        return ToolResult(
          callId: '',
          content: 'bot "$id" tanpa persona — tidak bisa berkontribusi bermakna.',
          isError: true,
        );
      }
      participants.add(bot);
    }
    if (participants.isEmpty) {
      participants.addAll(
        _store.list().where((b) => !b.paused && b.persona.trim().isNotEmpty),
      );
    }
    if (participants.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'tidak ada bot aktif dengan persona untuk didaftarkan.',
        isError: true,
      );
    }
    if (participants.length > maxBots) {
      participants.removeRange(maxBots, participants.length);
    }
    final roundsRaw = args['rounds'];
    final rounds = roundsRaw is int && roundsRaw >= 1
        ? (roundsRaw > maxRounds ? maxRounds : roundsRaw)
        : 2;

    final runId = 'discuss:${DateTime.now().toUtc().microsecondsSinceEpoch}';
    final statements = <Map<String, dynamic>>[];
    final errors = <String>[];
    for (var round = 1; round <= rounds; round++) {
      for (final bot in participants) {
        final sessionId = '$runId:${bot.id}:r$round';
        try {
          final text = await runner(
            bot,
            _discussPrompt(topic, round, rounds, statements),
            sessionId,
          );
          final trimmed = text.trim();
          if (trimmed.isEmpty) {
            errors.add('r$round/${bot.id}: kontribusi kosong');
            continue;
          }
          statements.add({
            'round': round,
            'bot': bot.id,
            'text': trimmed.length > maxStatementChars
                ? trimmed.substring(0, maxStatementChars)
                : trimmed,
          });
        } catch (e) {
          errors.add('r$round/${bot.id}: $e');
        }
      }
    }
    if (statements.isEmpty) {
      return ToolResult(
        callId: '',
        content: [
          'diskusi gagal — tidak ada kontribusi berhasil:',
          ...errors,
        ].join('\n'),
        isError: true,
      );
    }

    var consensus = '';
    try {
      consensus = await runner(
        participants.first,
        _consensusPrompt(topic, statements),
        '$runId:consensus',
      );
    } catch (e) {
      errors.add('consensus: $e');
    }

    final report = <String, dynamic>{
      'run_id': runId,
      'topic': topic,
      'rounds': rounds,
      'participants': [for (final b in participants) b.id],
      'statements': statements,
      if (consensus.trim().isNotEmpty)
        'consensus': consensus.trim().length > maxStatementChars
            ? consensus.trim().substring(0, maxStatementChars)
            : consensus.trim(),
      'ok_contributions': statements.length,
      if (errors.isNotEmpty) 'errors': errors,
    };
    return ToolResult(
      callId: '',
      content: const JsonEncoder.withIndent('  ').convert(report),
      isError: consensus.trim().isEmpty,
    );
  }

  String _transcript(List<Map<String, dynamic>> statements) {
    if (statements.isEmpty) return '(belum ada kontribusi — kamu pembicara pertama)';
    final buf = StringBuffer();
    for (final s in statements) {
      buf.writeln('[ronde ${s['round']}] ${s['bot']}: ${s['text']}');
    }
    return buf.toString().trim();
  }

  String _discussPrompt(
    String topic,
    int round,
    int rounds,
    List<Map<String, dynamic>> statements,
  ) {
    final posisi = round == 1
        ? 'Sampaikan posisi pembuka dan alasan utamamu.'
        : 'Tanggapi poin bot lain: setuju dengan alasan, atau sanggah dengan '
            'argumen dan bukti. Jangan mengulang pernyataanmu sebelumnya.';
    return 'Diskusi bot ronde $round/$rounds.\n\nTopik: $topic\n\n'
        'Transkrip sejauh ini:\n${_transcript(statements)}\n\n$posisi\n'
        'Balas ringkas (maks ${maxStatementChars ~/ 2} kata), tanpa tool, '
        'sebagai kontribusi diskusi saja.';
  }

  String _consensusPrompt(
    String topic,
    List<Map<String, dynamic>> statements,
  ) {
    return 'Diskusi bot berakhir.\n\nTopik: $topic\n\n'
        'Transkrip lengkap:\n${_transcript(statements)}\n\n'
        'Sintesis hasil diskusi: titik temuan yang disepakati, sisa '
        'ketidaksepakatan (jika ada), dan rekomendasi langkah lanjut. '
        'Balas ringkas dan netral.';
  }
}
