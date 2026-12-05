#!/usr/bin/env python3
"""H3 (docs/30 §4.3): audit paritas docs/ <-> docs/00-INDEX.md.

Kebijakan:
- Setiap dokumen bernomor `docs/NN-*.md` wajib tercantum di docs/00-INDEX.md
  (mencegah dokumen yatim; pelajaran dari docs/26 yang sempat tidak masuk
  index).
- Setiap referensi dokumen bernomor di 00-INDEX.md wajib menunjuk file yang
  benar-benar ada.

Pemakaian:
  python3 scripts/audit_docs_index.py [ROOT]   # exit 1 bila ada pelanggaran
  python3 scripts/audit_docs_index.py [ROOT] --report  # laporan saja, exit 0
"""
import os
import re
import sys

NUMBERED = re.compile(r'^\d{2}-.+\.md$')
REFERENCE = re.compile(r'\b\d{2}-[A-Za-z0-9._-]+\.md\b')
INDEX_NAME = '00-INDEX.md'


def main() -> int:
    args = [a for a in sys.argv[1:] if a != '--report']
    report_only = '--report' in sys.argv[1:]
    root = os.path.abspath(args[0] if args else
                           os.path.dirname(os.path.dirname(
                               os.path.abspath(__file__))))
    docs_dir = os.path.join(root, 'docs')
    index_path = os.path.join(docs_dir, INDEX_NAME)

    violations = []
    if not os.path.isfile(index_path):
        print(f'FAIL: {INDEX_NAME} tidak ditemukan di {docs_dir}')
        return 0 if report_only else 1

    with open(index_path, encoding='utf-8') as f:
        index_text = f.read()

    on_disk = {name for name in os.listdir(docs_dir)
               if NUMBERED.match(name) and name != INDEX_NAME}
    referenced = set(REFERENCE.findall(index_text)) - {INDEX_NAME}

    orphans = sorted(on_disk - referenced)
    if orphans:
        violations.append(
            'dokumen bernomor TIDAK tercantum di 00-INDEX.md: '
            + ', '.join(orphans))

    missing = sorted(referenced - on_disk)
    if missing:
        violations.append(
            '00-INDEX.md merujuk dokumen yang TIDAK ada: '
            + ', '.join(missing))

    if violations:
        print('FAIL: audit paritas docs index (H3)')
        for v in violations:
            print(f'  - {v}')
        print('  Perbaiki: tambah/hapus baris di docs/00-INDEX.md '
              'atau tambah/hapus file docs/NN-*.md.')
        return 0 if report_only else 1

    print(f'PASS: paritas docs index (H3) — {len(on_disk)} dokumen '
          'bernomo tercantum dan semua referensi valid.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
