#!/usr/bin/env bash
# Line-coverage gate untuk satu package workspace.
#
# Usage: scripts/coverage.sh <package-dir> <min-percent> [artifact-lcov-path]
#
# Menjalankan `dart test --coverage`, memformat ke LCOV via package:coverage,
# lalu menghitung persentase baris tercakup (LF/LH) pada <package-dir>/lib.
# Gagal (exit 1) bila persentase < min-percent.
set -euo pipefail

pkg="$1"
floor="$2"
lcov_out="${3:-}"

if [[ ! -d "$pkg/lib" || ! -d "$pkg/test" ]]; then
  echo "coverage: $pkg tidak punya lib/ atau test/" >&2
  exit 2
fi

name="$(basename "$pkg")"
covdir="$(mktemp -d)"
trap 'rm -rf "$covdir"' EXIT

echo "== coverage: $name (dart test --coverage) =="
dart test --coverage="$covdir" "$pkg/test"

lcov_file="$(mktemp)"
dart run coverage:format_coverage \
  --lcov \
  --in="$covdir" \
  --out="$lcov_file" \
  --packages=.dart_tool/package_config.json \
  --report-on="$pkg/lib"

stats="$(awk '
  /^LF:/ { lf += substr($0, 4) }
  /^LH:/ { lh += substr($0, 4) }
  END {
    printf "%d %d", lh, lf
  }
' "$lcov_file")"
hit="$(echo "$stats" | cut -d' ' -f1)"
total="$(echo "$stats" | cut -d' ' -f2)"

if [[ "$total" -eq 0 ]]; then
  echo "coverage: tidak ada baris terukur di $pkg/lib" >&2
  exit 2
fi

pct="$(awk -v h="$hit" -v t="$total" 'BEGIN { printf "%.1f", h * 100 / t }')"
echo "coverage $name: $hit/$total baris = ${pct}% (floor ${floor}%)"

if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  {
    echo "| package | lines | coverage | floor |"
    echo "|---|---|---|---|"
    echo "| $name | $hit/$total | ${pct}% | ${floor}% |"
  } >> "$GITHUB_STEP_SUMMARY"
fi

if [[ -n "$lcov_out" ]]; then
  mkdir -p "$(dirname "$lcov_out")"
  cp "$lcov_file" "$lcov_out"
fi

pass="$(awk -v p="$pct" -v f="$floor" 'BEGIN { print (p + 0 >= f + 0) ? "ok" : "fail" }')"
if [[ "$pass" != "ok" ]]; then
  echo "coverage: $name ${pct}% di bawah floor ${floor}%" >&2
  exit 1
fi
