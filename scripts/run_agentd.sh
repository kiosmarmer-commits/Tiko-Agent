#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export AGENT_UI="${AGENT_UI:-1}"
if [[ "$AGENT_UI" == "1" && -z "${WEB_ROOT:-}" && ! -f apps/agent_flutter/build/web/index.html ]]; then
  echo "Peringatan: Web UI belum di-build; API tetap berjalan tetapi / akan 404. Build dengan 'cd apps/agent_flutter && flutter build web --release' atau setel WEB_ROOT." >&2
fi
dart pub get
exec dart run apps/agentd/bin/agentd.dart --api "$@"
