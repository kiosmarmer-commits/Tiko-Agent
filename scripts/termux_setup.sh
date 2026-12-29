#!/usr/bin/env bash
# Termux helpers (run inside Termux)
set -euo pipefail
pkg update -y
pkg install -y dart git curl
cd "$(dirname "$0")/.."
dart pub get

if [[ "${1:-}" == "--with-web" ]]; then
  if ! command -v flutter >/dev/null 2>&1; then
    echo "Flutter SDK diperlukan untuk --with-web; instal Flutter terlebih dahulu." >&2
    exit 1
  fi
  (
    cd apps/agent_flutter
    flutter pub get
    flutter build web --release
  )
  echo "Web UI siap di apps/agent_flutter/build/web."
else
  echo "CLI/daemon siap. Web UI opsional: bash scripts/termux_setup.sh --with-web (membutuhkan Flutter SDK)."
fi

echo "Jalankan: ./scripts/run_agentd.sh"
echo "Wake-lock (opsional): termux-wake-lock"
