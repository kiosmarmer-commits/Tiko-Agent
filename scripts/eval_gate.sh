#!/usr/bin/env bash
# F7.1 (docs/15 §8) — eval gate rilis: gerbang kualitas deterministik.
#
# Tahap offline (default, tanpa LLM asli, 100% deterministik):
#   1. Gerbang guard: harness prompt-injection Indonesia (40 kasus) —
#      `dart test packages/agent_security/test/injection_eval_test.dart`.
#   2. Gerbang task: dataset emas runtime di atas provider mock —
#      `dart test packages/tiko_runtime/test/f7_eval_gate_test.dart`.
#   3. Gerbang benchmark suite vs baseline commit (docs/19 §5 + docs/21 §4):
#      `tiko eval suite --baseline eval/baseline.json` — exit 1 saat metrik
#      (swebench_score, tool_precision_rate, rag P@K/R@K) turun atau section
#      hilang. Fixture offline deterministik di `eval/fixtures/`.
#
# Fallback live (sesuai keputusan arah: "offline first"):
# bila tahap offline gagal DAN env TIKO_EVAL_LIVE_CONFIG menunjuk file config
# dengan provider LLM asli, gate meng-RESET hasil offline lalu menjalankan
# ulang kedua tahap yang bergantung provider secara live (TIKO_EVAL_LIVE=1):
# task eval (`eval_live.jsonl` di atas provider sungguhan — butuh approval,
# durasi/biaya kecil, 3 task, max_tokens dibatasi) DAN benchmark suite dengan
# `--config` live. Guard prompt-injection deterministik TIDAK diulang (tidak
# bergantung provider). Tanpa config live, hasil offline adalah hasil final
# gate.
set -uo pipefail

fail=0

run_eval() {
  local label=$1
  shift
  echo "== eval gate: $label =="
  "$@" || fail=1
}

run_eval "guard prompt-injection (40 kasus deterministik)" \
  dart test packages/agent_security/test/injection_eval_test.dart --reporter expanded

run_eval "task eval runtime (mock offline deterministik)" \
  dart test packages/tiko_runtime/test/f7_eval_gate_test.dart --reporter expanded

run_eval "benchmark suite vs baseline commit (SWE + tool-use + RAG golden)" \
  dart run apps/tiko/bin/tiko.dart --config eval/config.yaml eval suite \
    --label ci-gate \
    --swebench eval/fixtures/swebench.jsonl \
    --apibank eval/fixtures/apibank.jsonl \
    --rag packages/agent_memory/test/fixtures/rag_benchmark.json \
    --baseline eval/baseline.json \
    --out eval/latest.json

if [[ $fail -ne 0 ]]; then
  live_config="${TIKO_EVAL_LIVE_CONFIG:-}"
  if [[ -n "$live_config" && -f "$live_config" ]]; then
    echo "Offline gagal — fallback eval live provider asli (TIKO_EVAL_LIVE_CONFIG=$live_config)"
    # Reset sebelum fallback: hasil live HARUS bisa menyelamatkan gate;
    # tanpa reset, kegagalan offline dianggap final walau live lolos
    # (bug konsistensi docstring vs perilaku).
    fail=0
    run_eval "task eval runtime (provider LLM asli)" \
      env TIKO_EVAL_LIVE=1 TIKO_EVAL_LIVE_CONFIG="$live_config" \
      dart test packages/tiko_runtime/test/f7_eval_gate_test.dart --reporter expanded
    run_eval "benchmark suite vs baseline commit (provider LLM asli)" \
      dart run apps/tiko/bin/tiko.dart --config "$live_config" eval suite \
        --label ci-gate-live \
        --swebench eval/fixtures/swebench.jsonl \
        --apibank eval/fixtures/apibank.jsonl \
        --rag packages/agent_memory/test/fixtures/rag_benchmark.json \
        --baseline eval/baseline.json \
        --out eval/latest-live.json
  else
    echo "Offline gagal; fallback live tidak tersedia."
    echo "Set TIKO_EVAL_LIVE_CONFIG=<config.yaml dengan provider asli> untuk mengaktifkan fallback."
    exit "$fail"
  fi
fi

if [[ $fail -ne 0 ]]; then
  echo "EVAL GATE: GAGAL"
else
  echo "EVAL GATE: LOLOS"
fi
exit "$fail"
