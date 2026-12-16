#!/usr/bin/env python3
"""H3 (docs/30 §4.3): audit paritas docs/ <-> docs/00-INDEX.md.

Kebijakan:
- Setiap dokumen bernomor `docs/NN-*.md` (termasuk di subdirektori docs/)
  wajib tercantum di docs/00-INDEX.md (mencegah dokumen yatim; pelajaran
  dari docs/26 yang sempat tidak masuk index).
- Setiap referensi dokumen bernomor di 00-INDEX.md wajib menunjuk file
  yang benar-benar ada.
- Referensi hanya dihitung dari BARIS TABEL (`| ... |`): sebutan prosa di
  luar tabel (catatan naratif, "lihat docs/26" dsb.) tidak dihitung —
  mencegah dokumen yatim "terselamatkan" oleh sebutan naratif.
- Urutan entri TIDAK di-enforce: tabel index saat ini memakai campuran
  urutan (ascending awal, newest-first untuk entri terbaru) — menegakkan
  satu pola akan memicu churn tanpa manfaat. Paritas adalah invarian.

Pemakaian:
  python3 scripts/audit_docs_index.py [ROOT]   # exit 1 bila ada pelanggaran
  python3 scripts/audit_docs_index.py [ROOT] --report  # laporan saja, exit 0
"""
import os
import re
import sys

NUMBERED = re.compile(r'^\d{2,3}-.+\.md$')
REFERENCE = re.compile(r'\b\d{2,3}-[A-Za-z0-9._-]+\.md\b')
TABLE_ROW = re.compile(r'^\s*\|')
INDEX_NAME = '00-INDEX.md'
EXCLUDE_DIRS = {'.git', 'build', '__pycache__'}


def collect_numbered_docs(docs_dir):
    """Kumpulkan dokumen bernomor (relpath -> basename) dari docs/ +
    subdirektori (os.walk, direktori internal dikecualikan)."""
    on_disk = {}
    for dirpath, dirs, files in os.walk(docs_dir):
        dirs[:] = [d for d in dirs if d not in EXCLUDE_DIRS]
        for name in files:
            if not NUMBERED.match(name) or name == INDEX_NAME:
                continue
            rel = os.path.relpath(os.path.join(dirpath, name), docs_dir)
            on_disk[rel.replace(os.sep, '/')] = name
    return on_disk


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

    on_disk = collect_numbered_docs(docs_dir)

    # Referensi hanya dari baris tabel index (bukan prosa).
    referenced = set()
    for line in index_text.splitlines():
        if not TABLE_ROW.match(line):
            continue
        for m in REFERENCE.findall(line):
            if m != INDEX_NAME:
                referenced.add(m)

    top_level = {rel for rel in on_disk if '/' not in rel}
    subdir_docs = set(on_disk) - top_level

    # Orphan top-level: basename tidak muncul di baris tabel.
    orphans = sorted(top_level - referenced)
    if orphans:
        violations.append(
            'dokumen bernomor TIDAK tercantum di 00-INDEX.md: '
            + ', '.join(orphans))

    # Orphan subdirektori: relpath (mis. `sdk/01-*.md`) tidak disebut sama
    # sekali di index (link subdirektori memakai path relatif).
    unlisted_sub = sorted(rel for rel in subdir_docs if rel not in index_text)
    if unlisted_sub:
        violations.append(
            'dokumen bernomor di subdirektori TIDAK tercantum di 00-INDEX.md: '
            + ', '.join(unlisted_sub))

    missing = sorted(referenced - set(on_disk.values()))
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
