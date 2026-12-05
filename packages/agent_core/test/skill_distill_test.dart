import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

SkillPackage _source({
  String body = '''
## Langkah
1. Baca file konfigurasi target.
- Validasi struktur sebelum menulis.
- Buat backup lama: cp config.yaml config.yaml.bak
- Tulis konfigurasi baru secara atomik (tmp + rename).

Contoh panjang yang bisa dibuang:
```
kode contoh pertama
```

Narasi panjang sekadar penjelasan yang sebaiknya dipangkas saat distilasi
karena tidak termasuk langkah imperatif maupun heading.

```
kode contoh kedua (harus dibuang)
```
''',
  int uses = 12,
  int successes = 10,
}) {
  return SkillPackage.fromSkill(
    Skill(
      slug: 'atomic-config-write',
      name: 'Atomic Config Write',
      description: 'Menulis file konfigurasi secara atomik dan aman.',
      body: body,
      triggers: const ['config', 'atomic write'],
      tools: const ['read_file', 'write_file'],
      uses: uses,
      successes: successes,
      version: 3,
    ),
    instanceId: 'instance-a',
  );
}

void main() {
  group('SkillDistiller (fase 50 — transfer antar-agent)', () {
    test('DISTILL-1: heuristik — heading + langkah imperatif dipertahankan',
        () async {
      final result = await SkillDistiller().distill(source: _source());
      expect(result.ok, isTrue);
      final skill = result.skill!;
      expect(skill.slug, 'distilled-atomic-config-write');
      expect(skill.status, SkillStatus.draft);
      expect(skill.body, contains('Baca file konfigurasi target.'));
      expect(skill.body, contains('Tulis konfigurasi baru secara atomik'));
      expect(skill.body, contains('Didistilasi dari skill `atomic-config-write`'));
      expect(skill.description, contains('distilasi'));
    });

    test('DISTILL-2: heuristik membuang blok kode kedua dan narasi panjang',
        () async {
      final result = await SkillDistiller().distill(source: _source());
      final body = result.skill!.body;
      expect(body, isNot(contains('kode contoh kedua')));
      expect(body, isNot(contains('Narasi panjang sekadar penjelasan')));
    });

    test('DISTILL-3: LLM turn valid dipakai; hasil tetap draft', () async {
      final result = await SkillDistiller().distill(
        source: _source(),
        llmTurn: (_) async =>
            '1. Baca konfigurasi.\n2. Tulis ulang secara atomik.\n'
            '3. Verifikasi hasil dengan parser.',
      );
      expect(result.ok, isTrue);
      final body = result.skill!.body;
      expect(body, contains('Tulis ulang secara atomik'));
      expect(body, isNot(contains('Baca file konfigurasi target.')));
      expect(result.skill!.status, SkillStatus.draft);
    });

    test('DISTILL-4: LLM gagal → fallback heuristik (never-raises)', () async {
      final heuristic = await SkillDistiller().distill(source: _source());
      final fallback = await SkillDistiller().distill(
        source: _source(),
        llmTurn: (_) async => throw Exception('llm down'),
      );
      expect(fallback.ok, isTrue);
      expect(fallback.skill!.body, heuristic.skill!.body);
    });

    test('DISTILL-5: body sumber kosong → gagal dengan alasan', () async {
      final result = await SkillDistiller().distill(
        source: SkillPackage.fromSkill(Skill(
          slug: 'empty-one',
          name: 'Empty',
          description: 'Kosong',
          body: '   ',
        )),
      );
      expect(result.ok, isFalse);
      expect(result.error, contains('kosong'));
    });

    test('DISTILL-6: slug hasil selalu ber-prefix distilled- dan valid',
        () async {
      final result = await SkillDistiller().distill(source: _source());
      final slug = result.skill!.slug;
      expect(slug, startsWith('distilled-'));
      expect(RegExp(r'^[a-z0-9][a-z0-9-]{0,63}$').hasMatch(slug), isTrue);
    });
  });
}
