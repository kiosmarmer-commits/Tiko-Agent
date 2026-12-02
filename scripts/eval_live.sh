#!/usr/bin/env bash
# Eval live opt-in terhadap provider LLM asli (docs/23 §5 — kualitas empiris).
#
# Berbeda dari eval gate offline (scripts/eval_gate.sh, default CI) dan dari
# fallback live (yang hanya aktif bila offline gagal), script ini menjalankan
# eval live secara eksplisit — opt-in manual, tidak pernah jalan di CI:
#
#   TIKO_EVAL_LIVE_CONFIG=<config.yaml provider asli> bash scripts/eval_live.sh
#
# Config live harus menunjuk provider sungguhan (API key dari env, jangan
# ditulis ke file). Biaya dibatasi fixture kecil; exit 1 bila eval gagal.
set -euo pipefail

live_config="${TIKO_EVAL_LIVE_CONFIG:-}"
if [[ -z "$live_config" || ! -f "$live_config" ]]; then
  echo "Eval live butuh TIKO_EVAL_LIVE_CONFIG menunjuk file config provider asli."
  echo "Contoh:"
  echo "  TIKO_EVAL_LIVE_CONFIG=eval/config.live.yaml bash scripts/eval_live.sh"
  exit 2
fi

export TIKO_EVAL_LIVE=1
export TIKO_EVAL_LIVE_CONFIG="$live_config"

fail=0

echo "== eval live: task eval runtime (provider asli) =="
dart test packages/tiko_runtime/test/f7_eval_gate_test.dart --reporter expanded || fail=1

echo "== eval live: benchmark suite vs baseline (provider asli) =="
dart run apps/tiko/bin/tiko.dart --config "$live_config" eval suite \
  --label live-opt-in \
  --swebench eval/fixtures/swebench.jsonl \
  --apibank eval/fixtures/apibank.jsonl \
  --rag packages/agent_memory/test/fixtures/rag_benchmark.json \
  --baseline eval/baseline.json \
  --out eval/latest-live.json || fail=1

if [[ $fail -ne 0 ]]; then
  echo "EVAL LIVE: GAGAL"
else
  echo "EVAL LIVE: LOLOS (hasil di eval/latest-live.json)"
fi
exit "$fail"
