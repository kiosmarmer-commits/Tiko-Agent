import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  test('frontmatter deps diparse jadi daftar perintah', () {
    final skill = SkillParser.parse('''
---
name: Riset Data
description: butuh dependensi python
deps: [pip install requests, pip install pandas]
---

Isi skill.
''', slug: 'riset-data');
    expect(skill, isNotNull);
    expect(skill!.deps, ['pip install requests', 'pip install pandas']);
    expect(skill.toJson()['deps'], skill.deps);
  });

  test('skill tanpa deps = list kosong (perilaku lama utuh)', () {
    final skill = SkillParser.parse('''
---
name: Sederhana
description: tanpa deps
---

Isi.
''', slug: 'sederhana');
    expect(skill, isNotNull);
    expect(skill!.deps, isEmpty);
    expect(skill.toJson().containsKey('deps'), isFalse);
  });
}
