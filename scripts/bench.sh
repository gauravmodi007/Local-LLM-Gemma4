#!/usr/bin/env bash
# Measure tokens/sec for each installed model. Usage: scripts/bench.sh [model ...]
set -euo pipefail
models=("$@")
[ ${#models[@]} -eq 0 ] && models=(gemma4:12b gemma4:26b)
prompt="Explain how unified memory on Apple Silicon helps local LLM inference, in about 150 words."

for m in "${models[@]}"; do
  echo "=== $m ==="
  ollama run "$m" --verbose "$prompt" 2>&1 >/dev/null | grep -E "load duration|prompt eval rate|^eval rate" || echo "failed: $m"
  ollama ps
done
