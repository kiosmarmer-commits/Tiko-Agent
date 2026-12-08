#!/usr/bin/env bash
# Unduh TTF stack tipografi Tiko (laporan UI/UX Grok, Des 2026) ke
# apps/agent_flutter/assets/fonts/ lalu buka komentar blok `fonts:` di
# pubspec.yaml. Tidak dijalankan CI — hanya setup lokal, sengaja tidak
# otomatis supaya build tetap reproducible tanpa akses jaringan.
set -euo pipefail

BASE="https://raw.githubusercontent.com/google/fonts/main/ofl"
DEST="$(cd "$(dirname "$0")/.." && pwd)/apps/agent_flutter/assets/fonts"
mkdir -p "$DEST"

download() {
  local url="$1" out="$2"
  if [[ -s "$out" ]]; then
    echo "skip (sudah ada): $out"
    return
  fi
  echo "unduh: $url"
  curl -fL --retry 3 -o "$out" "$url"
}

download "$BASE/newsreader/Newsreader%5Bopsz%2Cwght%5D.ttf" "$DEST/Newsreader-Variable.ttf"
download "$BASE/outfit/Outfit%5Bwght%5D.ttf" "$DEST/Outfit-Variable.ttf"
download "$BASE/ibmplexmono/IBMPlexMono-Regular.ttf" "$DEST/IBMPlexMono-Regular.ttf"
download "$BASE/ibmplexmono/IBMPlexMono-Medium.ttf" "$DEST/IBMPlexMono-Medium.ttf"
download "$BASE/ibmplexmono/IBMPlexMono-SemiBold.ttf" "$DEST/IBMPlexMono-SemiBold.ttf"

echo
echo "Selesai. Buka komentar blok 'fonts:' di apps/agent_flutter/pubspec.yaml,"
echo "lalu: flutter pub get && flutter analyze && flutter test"
