#!/usr/bin/env bash
# Rebase branch PR ke origin/main terbaru — pencegahan conflict saat
# membuat multiple PR. Conflict CHANGELOG.md diselesaikan otomatis dengan
# union kedua sisi (scripts/resolve_changelog_conflict.py); conflict file
# lain dihentikan untuk diselesaikan manual. Catatan: union otomatis paling
# aman untuk bullet yang hanya DITAMBAH; bila bullet diEDIT, tinjau hasil
# union secara manual sebelum push.
#
# Pemakaian setelah merge PR lain:
#   scripts/rebase_pr_branch.sh <branch-pr-lain>
#   git push --force-with-lease=<branch> --force-if-includes origin <branch>
set -euo pipefail

branch="${1:?usage: scripts/rebase_pr_branch.sh <branch>}"
repo_root="$(git rev-parse --show-toplevel)"
cd "$repo_root"

git fetch origin main
git checkout "$branch"

if ! git rebase origin/main; then
  unresolved="$(git diff --name-only --diff-filter=U)"
  if [[ -n "$unresolved" && -z "$(echo "$unresolved" | grep -v '^CHANGELOG.md$')" ]]; then
    python3 scripts/resolve_changelog_conflict.py CHANGELOG.md
    git add CHANGELOG.md
    GIT_EDITOR=true git rebase --continue
  else
    echo "Conflict di file selain CHANGELOG.md — selesaikan manual, lalu: git rebase --continue" >&2
    exit 1
  fi
fi

echo "Rebase selesai untuk $branch. Push dengan:"
echo "  git push --force-with-lease=$branch --force-if-includes origin $branch"
