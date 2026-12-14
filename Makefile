# Local LLM control for the Mac mini (Ollama).
#   make help             list commands
#   make load M=26b       pick a model with M= (12b, 26b, or any Ollama tag)
SHELL := /bin/bash
.DEFAULT_GOAL := help

M     ?= 12b
KEEP  ?= 30m
HOST  ?= http://localhost:11434
GPU_LIMIT_MB ?= 20480
LOG   := $(HOME)/.ollama/logs/server.log

# Short names -> custom builds from this repo's Modelfiles
ifeq ($(M),12b)
  MODEL := gemma4-12b-local
  MODELFILE := Modelfile.gemma4-12b
else ifeq ($(M),26b)
  MODEL := gemma4-local
  MODELFILE := Modelfile.gemma4-26b
else
  MODEL := $(M)
  MODELFILE :=
endif

# Server tuning for `make start` (override on the command line if needed)
export OLLAMA_FLASH_ATTENTION ?= 1
export OLLAMA_KV_CACHE_TYPE ?= q8_0

UP := curl -sf $(HOST)/api/version >/dev/null

.PHONY: help start stop build load run chat unload unload-all status list bench gpu-limit \
        _server _model _prep

help: ## Show this help
	@echo "Usage: make <command> [M=12b|26b|<ollama-tag>] [KEEP=30m]"
	@echo
	@grep -E '^[a-z][a-z-]*:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-12s %s\n", $$1, $$2}'
	@echo
	@echo "Models: 12b -> gemma4-12b-local (~8 GB), 26b -> gemma4-local (~16 GB)"

# ---- Service -----------------------------------------------------------------

start: ## Start the Ollama server (on demand, not at login)
	@if $(UP); then echo "Ollama is already running."; exit 0; fi; \
	mkdir -p $(dir $(LOG)); \
	nohup ollama serve >>$(LOG) 2>&1 </dev/null & \
	for i in $$(seq 1 30); do $(UP) && { echo "Ollama started (log: $(LOG))."; exit 0; }; sleep 0.5; done; \
	echo "Ollama did not start; see $(LOG)"; exit 1

stop: unload-all ## Unload all models and stop the Ollama server
	@if brew services list 2>/dev/null | grep -qE '^ollama +started'; then brew services stop ollama; fi
	@pkill -f 'ollama serve' 2>/dev/null || true
	@for i in $$(seq 1 20); do pgrep -f 'ollama (serve|runner)' >/dev/null || { echo "Ollama stopped. Memory released."; exit 0; }; sleep 0.5; done; \
	echo "Ollama processes still running:"; pgrep -fl 'ollama (serve|runner)'; exit 1

# ---- Models ------------------------------------------------------------------

build: _server ## Build the custom model from its Modelfile (pulls the base model if missing)
	@[ -n "$(MODELFILE)" ] || { echo "No Modelfile for M=$(M); use 'ollama pull $(MODEL)' instead."; exit 1; }
	@base=$$(awk '/^FROM/{print $$2; exit}' $(MODELFILE)); \
	ollama show "$$base" >/dev/null 2>&1 || ollama pull "$$base"
	ollama create $(MODEL) -f $(MODELFILE)

load: _prep ## Load the model into GPU memory and keep it there for KEEP (default 30m)
	@echo "Loading $(MODEL) (keep alive $(KEEP))..."
	@curl -sf $(HOST)/api/generate -d '{"model":"$(MODEL)","keep_alive":"$(KEEP)"}' >/dev/null \
	  || { echo "Load failed."; exit 1; }
	@ollama ps

run: _prep ## Chat with the model in the terminal (ollama run)
	ollama run --keepalive $(KEEP) $(MODEL)

chat: _prep ## Chat with the model using scripts/chat.py
	uv run --with openai scripts/chat.py -m $(MODEL)

unload: ## Unload one model and free its memory
	@if ! $(UP); then echo "Ollama is not running; nothing is loaded."; exit 0; fi; \
	ollama stop $(MODEL) && echo "Unloaded $(MODEL)."

unload-all: ## Unload every loaded model
	@if ! $(UP); then echo "Ollama is not running; nothing is loaded."; exit 0; fi; \
	loaded=$$(ollama ps | awk 'NR>1 && $$1 {print $$1}'); \
	if [ -z "$$loaded" ]; then echo "No models loaded."; exit 0; fi; \
	for m in $$loaded; do ollama stop "$$m" && echo "Unloaded $$m."; done

# ---- Info --------------------------------------------------------------------

status: ## Show server state, loaded models and free memory
	@if $(UP); then echo "Ollama: running ($$(curl -s $(HOST)/api/version))"; echo; ollama ps; \
	else echo "Ollama: not running"; fi
	@echo
	@echo "GPU wired limit: $$(sysctl -n iogpu.wired_limit_mb 2>/dev/null) MB (0 = macOS default)"
	@memory_pressure 2>/dev/null | tail -1

list: _server ## List installed models
	@ollama list

bench: _prep ## Measure tokens/sec with scripts/bench.sh
	scripts/bench.sh $(MODEL)

gpu-limit: ## Let the GPU use up to 20 GB (needs sudo; resets on reboot)
	@cur=$$(sysctl -n iogpu.wired_limit_mb 2>/dev/null || echo 0); \
	if [ "$$cur" -ge $(GPU_LIMIT_MB) ]; then echo "GPU wired limit already $$cur MB."; \
	else echo "Raising GPU wired limit to $(GPU_LIMIT_MB) MB (sudo)..."; sudo sysctl iogpu.wired_limit_mb=$(GPU_LIMIT_MB); fi

# ---- Internal helpers --------------------------------------------------------

_server:
	@$(UP) || $(MAKE) --no-print-directory start

_model: _server
	@ollama show $(MODEL) >/dev/null 2>&1 || { \
	  if [ -n "$(MODELFILE)" ]; then $(MAKE) --no-print-directory build M=$(M); \
	  else ollama pull $(MODEL); fi; }

# Ensure server + model, free memory held by other models, raise GPU limit for 26b
_prep: _model
	@for m in $$(ollama ps | awk 'NR>1 && $$1 {print $$1}'); do \
	  case "$$m" in $(MODEL)|$(MODEL):latest) ;; *) ollama stop "$$m" && echo "Unloaded $$m to free memory.";; esac; \
	done
	@if [ "$(M)" = "26b" ]; then $(MAKE) --no-print-directory gpu-limit; fi
