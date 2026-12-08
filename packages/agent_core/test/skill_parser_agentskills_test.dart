import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

/// G1 (docs/38) — SkillParser kompatibel penuh format standar
/// agentskills.io: frontmatter YAML dengan block list, tanda kutip,
/// deskripsi ber-`:`, dan map `metadata` (konvensi Hermes).
void main() {
  group('SkillParser frontmatter YAML standar', () {
    test('block list allowed-tools + metadata.triggers terpetakan', () {
      final md = '''
---
name: pdf-report
description: "Menyusun laporan: ringkas, tabel, dan grafik."
license: MIT
allowed-tools:
  - web_search
  - web_fetch
metadata:
  triggers:
    - laporan
    - report
---

# Instruksi

Buat laporannya.
''';
      final s = SkillParser.parse(md, slug: 'pdf-report');
      expect(s, isNotNull);
      expect(s!.name, 'pdf-report');
      expect(s.description, 'Menyusun laporan: ringkas, tabel, dan grafik.');
      expect(s.tools, ['web_search', 'web_fetch']);
      expect(s.triggers, ['laporan', 'report']);
      expect(s.body, contains('Buat laporannya.'));
    });

    test('inline list gaya lama tetap didukung via YAML', () {
      final md = '''
---
name: demo
description: skill demo
triggers: [halo, hai]
tools: [calc, datetime]
status: draft
---

isi.
''';
      final s = SkillParser.parse(md);
      expect(s, isNotNull);
      expect(s!.triggers, ['halo', 'hai']);
      expect(s.tools, ['calc', 'datetime']);
    });

    test('YAML tidak valid (deskripsi ber-: tanpa kutip) fallback parser baris',
        () {
      final md = '''
---
name: legacy
description: gaya lama: tanpa kutip
tools: [calc]
---

isi lama.
''';
      final s = SkillParser.parse(md);
      expect(s, isNotNull);
      expect(s!.name, 'legacy');
      expect(s.description, 'gaya lama: tanpa kutip');
      expect(s.tools, ['calc']);
    });

    test('AgentSkillConverter export -> parse roundtrip mempertahankan data',
        () {
      final skill = Skill(
        slug: 'roundtrip',
        name: 'roundtrip',
        description: 'Uji ekspor standar',
        body: 'Isi skill.',
        triggers: const ['uji'],
        tools: const ['calc'],
      );
      final md = const AgentSkillConverter().toSkillMarkdown(skill);
      final parsed = AgentSkillManifest.parse(md);
      expect(parsed.errors, isEmpty);
      final back =
          const AgentSkillConverter().toTikoSkill(parsed.manifest, parsed.body);
      expect(back.slug, 'roundtrip');
      expect(back.description, 'Uji ekspor standar');
      expect(back.tools, ['calc']);
      expect(back.triggers, ['uji']);
    });
  });
}
