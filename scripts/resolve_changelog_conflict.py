#!/usr/bin/env python3
"""Resolve conflict marker di CHANGELOG.md dengan union kedua sisi.

Entri `Unreleased` bersifat append-only (bullet baru ditambahkan di bagian
yang sama), sehingga conflict antar-PR hampir selalu bisa diselesaikan dengan
mempertahankan kedua sisi. Dipakai oleh scripts/rebase_pr_branch.sh saat
mensinkronkan multiple PR.
"""
import sys

path = sys.argv[1] if len(sys.argv) > 1 else 'CHANGELOG.md'
s = open(path).read()
out = []
i = 0
while True:
    start = s.find('<<<<<<<', i)
    if start == -1:
        out.append(s[i:])
        break
    out.append(s[i:start])
    mid = s.index('=======\n', start)
    end = s.index('>>>>>>>', mid)
    end_line = s.index('\n', end) + 1
    head = s[s.index('\n', start) + 1:mid]
    theirs = s[mid + len('=======\n'):end]
    out.append(head + theirs)
    i = end_line
open(path, 'w').write(''.join(out))
print(f'{path}: conflict resolved (union both sides)')
