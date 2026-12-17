# Gemma 4 local setup (Mac mini, Apple M6, 24 GB)

## Models
| Model | Ollama tag (verify on ollama.com/library/gemma4) | ~Size (Q4) | Notes |
|---|---|---|---|
| Gemma 4 12B | `gemma4:12b` | 7–8 GB | Safe default, multimodal, 16k+ context |
| Gemma 4 26B A4B (MoE) | `gemma4:26b` | 15–16 GB | Best quality that fits; needs raised GPU limit, 8k context |
| 31B Dense | — | 18–19 GB | Too tight on 24 GB, so skipped |

## Setup
```sh
# 1. Runtime
brew install ollama uv
make start                            # serves http://localhost:11434 on demand (not the brew service)

# 2. Tuning: `make start` already sets flash attention and the q8_0 KV cache.
#    To run `ollama serve` by hand instead, add these to ~/.zshrc:
export OLLAMA_FLASH_ATTENTION=1
export OLLAMA_KV_CACHE_TYPE=q8_0
export OLLAMA_KEEP_ALIVE=30m

# 3. Models
ollama pull gemma4:12b
ollama pull gemma4:26b
ollama create gemma4-12b-local -f Modelfile.gemma4-12b
ollama create gemma4-local     -f Modelfile.gemma4-26b

# 4. For the 26B: let the GPU use up to 20 GB (resets on reboot)
sudo sysctl iogpu.wired_limit_mb=20480
```

## Make commands
Pick a model with `M=12b` (default, `gemma4-12b-local`), `M=26b` (`gemma4-local`) or any Ollama tag.
Ollama runs only on demand: `make start` launches it, `make stop` shuts it down and frees all memory.
```sh
make                  # list all commands
make start            # start the Ollama server
make load M=12b       # load into GPU memory (KEEP=30m by default); unloads other models first
make run  M=12b       # chat in the terminal (ollama run)
make chat M=26b       # chat via scripts/chat.py; 26b raises the GPU limit with sudo first
make unload M=12b     # unload one model
make unload-all       # unload every model
make status           # server state, loaded models, GPU %, free memory
make stop             # unload everything and stop the server
make build M=12b      # rebuild a custom model after editing its Modelfile
```
`load`, `run`, `chat` and `bench` start the server and build or pull the model if needed.

## Use (raw commands)
```sh
ollama run gemma4-12b-local
uv run --with openai scripts/chat.py -m gemma4-local
scripts/bench.sh gemma4:12b gemma4:26b
curl localhost:11434/v1/chat/completions -H 'Content-Type: application/json' \
  -d '{"model":"gemma4:12b","messages":[{"role":"user","content":"hi"}]}'
```

## Optional
- **MLX** (often faster on Apple Silicon): `uv venv && uv pip install mlx-lm`, then
  `mlx_lm.chat --model mlx-community/<gemma-4 repo>-4bit`. `mlx_lm.server --port 8080` serves an OpenAI-compatible API.
- **Web UI**: `uvx --python 3.11 open-webui serve` (http://localhost:8080). It connects to Ollama.

## Health checks
- `ollama ps` should show `100% GPU`.
- Activity Monitor → Memory Pressure should stay green or yellow. If it swaps, lower `num_ctx` or use the 12B.
