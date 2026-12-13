#!/usr/bin/env python3
"""A8: audit blok catch kosong di seluruh kode produksi.

Kebijakan:
- Blok catch yang benar-benar kosong (`catch (_) {}`) hanya diizinkan bila
  ditandai `// best-effort` pada baris buka atau tutup blok (penyengajaan
  yang sudah direview: cleanup sementara, dispose, callback sekunder).
- Deteksi mencakup catch kosong satu baris DAN multi-baris (buka `catch
  (...) {` di akhir baris, tubuh hanya baris kosong, tutup `}`).
- Kegagalan yang menyentuh persistensi/state harus di-log (stderr), bukan
  kosong — blok semacam itu tidak lagi kosong sehingga lolos audit alami.

Pemakaian:
  python3 scripts/audit_empty_catch.py            # laporan + exit 1 bila ada pelanggaran
  python3 scripts/audit_empty_catch.py --report   # hanya laporan, selalu exit 0
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# Catch kosong satu baris: `catch (_) { }` (termasuk spasi/tab di antara).
EMPTY_CATCH = re.compile(r'catch\s*\([^)]*\)\s*\{\s*\}')
# Buka blok catch multi-baris: `catch (...) {` di akhir baris.
CATCH_OPEN = re.compile(r'catch\s*\([^)]*\)\s*\{$')

EXCLUDE_DIRS = {'.git', 'build', '.dart_tool', 'node_modules'}
EXCLUDE_PARTS = ('/test/', '/integration_test/')


def iter_sources():
    for dirpath, dirs, files in os.walk(ROOT):
        dirs[:] = [d for d in dirs if d not in EXCLUDE_DIRS]
        for name in files:
            if not name.endswith('.dart') or name.endswith('_test.dart'):
                continue
            path = os.path.join(dirpath, name)
            rel = os.path.relpath(path, ROOT).replace(os.sep, '/')
            if any(part in f'/{rel}' for part in EXCLUDE_PARTS):
                continue
            yield rel, path


def audit_lines(lines):
    """Return (violations, ok_marked) untuk satu file.

    violations = list of (line_no, text). Deteksi:
    1. catch kosong satu baris (regex existing).
    2. catch multi-baris kosong: baris buka `catch (...) {` ditutup dengan
       `}` setelah hanya baris kosong/titik-koma. Penanda `// best-effort`
       pada baris buka atau tutup melegalkan blok.
    """
    violations = []
    ok_marked = 0
    for i, line in enumerate(lines):
        if EMPTY_CATCH.search(line):
            if 'best-effort' in line:
                ok_marked += 1
            else:
                violations.append((i + 1, line.strip()))
            continue
        if not CATCH_OPEN.search(line):
            continue
        # Baris buka multi-baris: cari baris tutup `}` (stripped) pertama.
        close = None
        body_empty = True
        for j in range(i + 1, len(lines)):
            stripped = lines[j].strip()
            if stripped == '}':
                close = j
                break
            if stripped not in ('', ';'):
                body_empty = False
                break
        if close is None or not body_empty:
            continue  # blok berisi kode / tidak tertutup di file ini.
        if 'best-effort' in line or 'best-effort' in lines[close]:
            ok_marked += 1
            continue
        violations.append((i + 1, line.strip()))
    return violations, ok_marked


def main() -> int:
    report_only = '--report' in sys.argv
    violations = []
    ok_marked = 0
    for rel, path in iter_sources():
        with open(path, encoding='utf-8') as fh:
            lines = fh.read().split('\n')
        file_violations, file_ok = audit_lines(lines)
        ok_marked += file_ok
        for line_no, text in file_violations:
            violations.append(f'{rel}:{line_no}: {text}')

    print(f'catch kosong bertanda best-effort: {ok_marked}')
    if violations:
        print(f'catch kosong TANPA penanda ({len(violations)}):')
        for v in violations:
            print(f'  {v}')
        if report_only:
            return 0
        print('\nGAGAL: tandai // best-effort atau ganti dengan logging.')
        return 1
    print('AUDIT EMPTY-CATCH PASS')
    return 0


if __name__ == '__main__':
    sys.exit(main())
