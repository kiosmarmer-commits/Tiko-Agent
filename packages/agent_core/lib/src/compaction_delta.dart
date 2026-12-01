/// F23 — Kompaksi delta gaya ACE (Agentic Context Engineering, arXiv
/// 2510.04618): ringkasan sesi diperlakukan sebagai *playbook* bullet yang
/// hanya bertambah — bullet lama TIDAK PERNAH ditulis ulang oleh LLM, hanya
/// pesan baru sejak kompaksi terakhir yang didistilasi menjadi delta bullet.
/// Merge bullet dilakukan deterministik (tanpa LLM): dedupe hash teks,
/// evict FIFO saat melewati cap, coverage hash pesan dipertahankan.
///
/// Motivasi (ACE §1): rewrite penuh menyebabkan *context collapse* (detail
/// tergerus setiap generasi) dan *brevity bias* (heuristik domain dibuang
/// demi ringkasan singkat). Delta kecil yang digabung deterministik
/// menghindari keduanya.
///
/// Kontrak fail-closed:
/// - Tanpa LLM, LLM gagal, atau output LLM tidak valid → fallback
///   deterministik heuristik (bullet dari pesan unseen), tidak pernah melempar.
/// - Ringkasan lama non-playbook (warisan kompaksi penuh) di-*seed* menjadi
///   satu bullet utuh — pengetahuan lama tidak pernah dibuang.
/// - Format persist versi (`[tiko-delta-playbook/1]`) — versi tak dikenal
///   diperlakukan sebagai ringkasan lama (seed), tidak pernah korup.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'interfaces.dart';
import 'models.dart';

/// Satu bullet playbook: teks ringkas + hash konten (sha256, 8 hex pertama)
/// untuk dedupe.
class DeltaBullet {
  const DeltaBullet({required this.text, required this.hash});

  final String text;
  final String hash;
}

/// Statistik satu kali merge delta.
class DeltaCompactionStats {
  const DeltaCompactionStats({
    required this.unseenMessages,
    required this.newBullets,
    required this.keptBullets,
    required this.duplicatesDropped,
    required this.evictedBullets,
    required this.usedLlm,
    required this.changed,
  });

  /// Pesan unseen (hash-nya belum tercakup playbook) yang jadi kandidat.
  final int unseenMessages;

  /// Bullet baru yang ditambahkan merge ini.
  final int newBullets;

  /// Bullet lama yang dipertahankan verbatim.
  final int keptBullets;

  /// Bullet baru yang dibuang karena duplikat (hash teks sama).
  final int duplicatesDropped;

  /// Bullet lama yang di-evict FIFO karena melewati cap.
  final int evictedBullets;

  /// True bila distilasi bullet baru memakai LLM; false berarti fallback
  /// heuristik deterministik.
  final bool usedLlm;

  /// False berarti tidak ada perubahan playbook (tidak perlu persist).
  final bool changed;

  Map<String, dynamic> toJson() => {
        'unseen_messages': unseenMessages,
        'new_bullets': newBullets,
        'kept_bullets': keptBullets,
        'duplicates_dropped': duplicatesDropped,
        'evicted_bullets': evictedBullets,
        'used_llm': usedLlm,
        'changed': changed,
      };
}

/// Playbook bullet delta — parse/render format persist versi.
///
/// Format (`[tiko-delta-playbook/1]`):
/// ```
/// [tiko-delta-playbook/1]
/// - bullet pertama
/// - bullet kedua
/// [#covered a1b2c3d4 e5f6a7b8]
/// ```
/// Baris `[#covered ...]` memuat hash pesan yang sudah tercakup (FIFO, cap).
class DeltaPlaybook {
  DeltaPlaybook({List<DeltaBullet>? bullets, Set<String>? covered})
      : bullets = bullets ?? [],
        covered = covered ?? {};

  final List<DeltaBullet> bullets;
  final Set<String> covered;

  static const header = '[tiko-delta-playbook/1]';

  static final _hashRe = RegExp(r'^[0-9a-f]{8}$');

  /// Parse ringkasan persist. String kosong → playbook kosong. String
  /// non-playbook (ringkasan warisan) → seed satu bullet utuh. Format versi
  /// tak dikenal → diperlakukan sebagai ringkasan warisan (seed).
  static DeltaPlaybook parse(String? summary) {
    final pb = DeltaPlaybook();
    final text = summary?.trim() ?? '';
    if (text.isEmpty) return pb;
    if (!text.startsWith(header)) {
      pb.bullets.add(DeltaBullet(text: text, hash: contentHash(text)));
      return pb;
    }
    for (final line in text.split('\n').skip(1)) {
      final l = line.trim();
      if (l.isEmpty) continue;
      if (l.startsWith('[#covered')) {
        for (final tok in l
            .substring('[#covered'.length)
            .replaceAll(']', ' ')
            .split(RegExp(r'\s+'))) {
          final t = tok.trim();
          if (_hashRe.hasMatch(t)) pb.covered.add(t);
        }
        continue;
      }
      if (l.startsWith('- ')) {
        final b = l.substring(2).trim();
        if (b.isNotEmpty) {
          pb.bullets.add(DeltaBullet(text: b, hash: contentHash(b)));
        }
      }
    }
    return pb;
  }

  /// Render ke string persist. Bullet teks multi-baris diratakan (newline
  /// → spasi) agar format satu-baris-per-bullet terjaga.
  String render() {
    final sb = StringBuffer(header);
    for (final b in bullets) {
      sb.write('\n- ${b.text.replaceAll('\n', ' ').trim()}');
    }
    if (covered.isNotEmpty) {
      sb.write('\n[#covered ${covered.join(' ')}]');
    }
    return sb.toString();
  }
}

/// Hash konten deterministik: sha256 → 8 hex pertama (huruf kecil).
String contentHash(String s) =>
    sha256.convert(utf8.encode(s)).toString().substring(0, 8);

/// Kompaksi delta: distil pesan unseen → bullet baru (LLM bila ada, fallback
/// heuristik), merge deterministik ke playbook. Bullet lama dipertahankan
/// verbatim — tidak ada rewrite.
class DeltaCompactor {
  DeltaCompactor({
    this.maxBullets = 96,
    this.maxCovered = 512,
    this.llm,
  });

  /// Cap bullet (evict FIFO bullet tertua saat terlampaui). Clamp 8..512.
  final int maxBullets;

  /// Cap coverage hash pesan (FIFO) agar marker persist tetap ringkas.
  final int maxCovered;

  /// LLM auxiliar untuk distilasi; null atau gagal → fallback heuristik.
  /// Tipe dinamis (kontrak `chat(ChatRequest)` LlmProvider) supaya file ini
  /// bebas dependensi tambahan; kesalahan tipe tertangkap try-catch →
  /// fallback heuristik.
  final dynamic llm;

  /// Jalankan merge delta. Return ringkasan playbook baru + statistik.
  /// Tidak pernah melempar — kegagalan LLM jatuh ke fallback heuristik.
  Future<({String summary, DeltaCompactionStats stats})> merge({
    required String? existingSummary,
    required List<ChatMessage> messages,
  }) async {
    final pb = DeltaPlaybook.parse(existingSummary);
    final keptBefore = pb.bullets.length;
    final unseen = <ChatMessage>[];
    for (final m in messages) {
      final c = m.content.trim();
      if (c.isEmpty) continue;
      final h = contentHash(c);
      if (pb.covered.contains(h)) continue;
      pb.covered.add(h);
      unseen.add(m);
    }
    final coveredBefore = pb.covered.length;

    final distilled = await _distillWithLlm(unseen);
    final bullets =
        distilled.isNotEmpty ? distilled : _heuristicBullets(unseen);

    var duplicates = 0;
    var added = 0;
    final seenText = {for (final b in pb.bullets) b.hash};
    for (final text in bullets) {
      final t = text.replaceAll('\n', ' ').trim();
      if (t.isEmpty) continue;
      final h = contentHash(t);
      if (seenText.contains(h)) {
        duplicates++;
        continue;
      }
      seenText.add(h);
      pb.bullets.add(DeltaBullet(text: t, hash: h));
      added++;
    }

    var evicted = 0;
    final cap = maxBullets.clamp(8, 512);
    while (pb.bullets.length > cap) {
      pb.bullets.removeAt(0);
      evicted++;
    }
    if (pb.covered.length > maxCovered) {
      final ordered = pb.covered.toList();
      pb.covered
        ..clear()
        ..addAll(ordered.sublist(ordered.length - maxCovered));
    }

    final changed =
        added > 0 || evicted > 0 || pb.covered.length != coveredBefore;
    final stats = DeltaCompactionStats(
      unseenMessages: unseen.length,
      newBullets: added,
      keptBullets: keptBefore,
      duplicatesDropped: duplicates,
      evictedBullets: evicted,
      usedLlm: distilled.isNotEmpty,
      changed: changed,
    );
    return (summary: pb.render(), stats: stats);
  }

  /// Distilasi via LLM: prompt minta maksimal 8 bullet ringkas (≤240 char),
  /// satu baris `- ` per bullet. Hanya baris `- ` valid yang dipakai.
  Future<List<String>> _distillWithLlm(List<ChatMessage> unseen) async {
    if (unseen.isEmpty || llm == null) return const <String>[];
    final transcript = StringBuffer();
    for (final m in unseen.take(40)) {
      final c = m.content.replaceAll('\n', ' ').trim();
      if (c.isEmpty) continue;
      transcript.writeln('${m.role}: ${c.substring(0, c.length.clamp(0, 400))}');
    }
    if (transcript.isEmpty) return const <String>[];
    try {
      final req = ChatRequest(
        messages: [
          const ChatMessage(
            role: 'system',
            content:
                'Kamu meringkas segmen percakapan agen menjadi bullet '
                'playbook. Aturan: maksimal 8 bullet; setiap bullet satu '
                'baris diawali "- " dan maksimal 240 karakter; pertahankan '
                'fakta spesifik (nama, angka, keputusan, langkah) — JANGAN '
                'menggeneralisasi; tanpa teks lain selain bullet.',
          ),
          ChatMessage(role: 'user', content: transcript.toString()),
        ],
        stream: false,
        temperature: 0.2,
        maxTokens: 512,
      );
      final buf = StringBuffer();
      await for (final e in llm.chat(req)) {
        if (e is LlmTextDelta) buf.write(e.delta);
      }
      final out = buf.toString().trim();
      if (out.isEmpty) return const <String>[];
      return out
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.startsWith('- ') && l.length > 2)
          .map((l) => l.substring(2).trim())
          .where((l) => l.isNotEmpty)
          .map((l) => l.length > 240 ? l.substring(0, 240) : l)
          .take(8)
          .toList();
    } catch (_) {
      return const <String>[];
    }
  }

  /// Fallback deterministik tanpa LLM: bullet dari pesan unseen terbaru
  /// (maks 8), format `role: kutipan-160-char` — fakta mentah dipertahankan.
  List<String> _heuristicBullets(List<ChatMessage> unseen) {
    final bullets = <String>[];
    for (final m in unseen.reversed.take(8)) {
      final c = m.content.replaceAll('\n', ' ').trim();
      if (c.isEmpty) continue;
      final quote = c.substring(0, c.length.clamp(0, 160));
      bullets.add('${m.role}: $quote');
    }
    return bullets.reversed.toList();
  }
}
