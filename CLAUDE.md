# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is
Configuration and helper scripts for running Google's open-weight Gemma 4 locally on a Mac mini (Apple M6, 24 GB unified memory, macOS 27). There is no build step and no test suite. The "code" is Ollama Modelfiles plus two small scripts. Model weights live outside the repo, in `~/.ollama/models` (Ollama) and `~/.cache/huggingface` (MLX).

## Commands
The `Makefile` wraps everything below: `make start|stop|load|run|chat|unload|unload-all|status|build|bench M=12b|26b|<tag>` (`make` lists them). Ollama runs on demand via `make start` (`ollama serve` in the background, log at `~/.ollama/logs/server.log`), not as a brew login service; `make stop` unloads all models and kills the server. `_prep` unloads other models before loading one, and for the 26B (`M=26b`, `gemma4-local` or any tag containing `26b`) runs `gpu-limit` (sudo) before the server starts, restarting it if it was already up. `make start` writes `~/.ollama/serve.pid`; `make stop` kills only that process.
```sh
# Runtime (one-time)
brew install ollama uv && make start

# Build the custom models from the Modelfiles (re-run after editing a Modelfile)
ollama create gemma4-12b-local -f Modelfile.gemma4-12b
ollama create gemma4-local     -f Modelfile.gemma4-26b

# Chat / API / benchmark
uv run --with openai scripts/chat.py -m gemma4-local                  # Ollama
uv run --with openai scripts/chat.py --base-url http://localhost:8080/v1 -m <mlx-repo>   # MLX server
scripts/bench.sh gemma4:12b gemma4:26b                                 # tokens/sec + `ollama ps`

# Script sanity checks (no lint or tests exist)
python3 -m py_compile scripts/chat.py && bash -n scripts/bench.sh
```

## How the pieces fit
- Each `Modelfile.*` wraps a base Ollama tag (`FROM gemma4:12b` / `gemma4:26b`) and sets `num_ctx`, sampling and the system prompt. If the registry tag differs, change it in the `FROM` line and in the defaults in `scripts/bench.sh` / `scripts/chat.py`.
- `scripts/chat.py` talks to any OpenAI-compatible endpoint, so the same client works against Ollama (`:11434/v1`) and `mlx_lm.server` (`:8080/v1`). Note that Open WebUI also defaults to `:8080`, so don't run it alongside the MLX server without changing a port.
- Ollama server tuning is set through environment variables, not in the repo: `OLLAMA_FLASH_ATTENTION=1`, `OLLAMA_KV_CACHE_TYPE=q8_0`, `OLLAMA_KEEP_ALIVE`. `make start` exports the first two; a server it did not start (brew service, Ollama.app) does not get them, and `make start` warns about that.

## Memory constraints (the main thing that breaks)
- By default the GPU can use about 16–18 GB of the 24 GB. The 12B (~8 GB at Q4) fits easily.
- The 26B A4B MoE (~16 GB at Q4) needs `sudo sysctl iogpu.wired_limit_mb=20480`, which resets on reboot, and `num_ctx` ≤ 8192. If `ollama ps` shows less than 100% GPU or the Mac swaps, lower `num_ctx` or use the 12B.
- Don't suggest the 31B Dense model. It doesn't fit comfortably.
- Check exact Ollama and MLX tag names against the registry rather than assuming them.
