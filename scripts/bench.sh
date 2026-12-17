#!/usr/bin/env bash
# Measure tokens/sec for each installed model. Usage: scripts/bench.sh [model ...]
set -euo pipefail
models=("$@")
[ ${#models[@]} -eq 0 ] && models=(gemma4:12b gemma4:26b)
prompt="Explain how unified memory on Apple Silicon helps local LLM inference, in about 150 words."

need_mb=20480
for m in "${models[@]}"; do
  echo "=== $m ==="
  case "$m" in
    *26b*|gemma4-local|gemma4-local:*)
      cur=$(sysctl -n iogpu.wired_limit_mb 2>/dev/null || echo 0)
      if [ "$cur" -lt "$need_mb" ]; then
        echo "Warning: GPU wired limit is ${cur} MB (0 = macOS default); $m will likely spill to CPU."
        echo "  Run 'make gpu-limit' (then restart Ollama) first, or use 'make bench M=26b'."
      fi ;;
  esac
  ollama run "$m" --verbose "$prompt" 2>&1 >/dev/null | grep -E "load duration|prompt eval rate|^eval rate" || echo "failed: $m"
  ollama ps
done
