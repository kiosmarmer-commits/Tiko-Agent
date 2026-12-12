import 'models.dart';

/// GAP-1b (docs/42): stabilitas prefix prompt untuk provider prompt-cache.
///
/// Blok volatil (memori relevan, ringkasan, contoh few-shot) disisipkan
/// ContextBuilder SETELAH pesan non-system, sehingga prefix system tidak
/// pernah stabil antar turn walau isinya sama. Fungsi ini menata ulang
/// secara deterministik: run system di depan dipertahankan, system volatil
/// yang muncul setelah pesan non-system dikumpulkan dan disisipkan tepat
/// setelah run system depan (urutan relatif dipertahankan). Tanpa system
/// volatil, daftar kembali apa adanya (identik). Default OFF di loop:
/// opt-in via AgentConfig.stabilizePrefix karena mengubah susunan pesan.
List<ChatMessage> stabilizePrefix(List<ChatMessage> messages) {
  final head = <ChatMessage>[];
  var i = 0;
  while (i < messages.length && messages[i].role == 'system') {
    head.add(messages[i]);
    i++;
  }
  final volatileSystem = <ChatMessage>[];
  final tail = <ChatMessage>[];
  for (; i < messages.length; i++) {
    final m = messages[i];
    if (m.role == 'system') {
      volatileSystem.add(m);
    } else {
      tail.add(m);
    }
  }
  if (volatileSystem.isEmpty) return messages;
  return [...head, ...volatileSystem, ...tail];
}
