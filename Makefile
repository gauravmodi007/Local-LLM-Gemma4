# Local LLM control for the Mac mini (Ollama).
#   make help             list commands
#   make load M=26b       pick a model with M= (12b, 26b, or any Ollama tag)
SHELL := /bin/bash
.DEFAULT_GOAL := help

M     ?= 12b
KEEP  ?= 30m
GPU_LIMIT_MB ?= 20480
LOG   := $(HOME)/.ollama/logs/server.log
PIDFILE := $(HOME)/.ollama/serve.pid

# Server address. SERVE_HOST is what `ollama serve` binds to: your own OLLAMA_HOST
# if you set one (e.g. 0.0.0.0:11434 for LAN access), else HOST. HOST is where
# this Makefile talks to it; by default it is derived from OLLAMA_HOST, using
# loopback when OLLAMA_HOST binds every interface.
ifeq ($(origin HOST),undefined)
  ifdef OLLAMA_HOST
    HOST := $(shell printf '%s' '$(OLLAMA_HOST)' | sed -E \
      -e 's,^[a-z]+://,,' -e 's,/.*$$,,' -e 's,^([^:]*)$$,\1:11434,' \
      -e 's,^(0\.0\.0\.0|localhost|127\.0\.0\.1)?:,127.0.0.1:,' -e 's,^,http://,')
  else
    HOST := http://localhost:11434
  endif
endif
SERVE_HOST ?= $(or $(OLLAMA_HOST),$(HOST))
SERVE_HOST := $(SERVE_HOST)
# Sub-makes see the exported OLLAMA_HOST below, so pass the originals down too
export HOST SERVE_HOST
# Point every ollama CLI call (and scripts/bench.sh) at HOST
export OLLAMA_HOST := $(HOST)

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

# The 26B needs the raised GPU wired limit, whatever name it is given by
BIG := $(if $(filter 26b gemma4-local gemma4-local:latest,$(M))$(findstring 26b,$(MODEL)),1)

# Server tuning for `make start` (override on the command line if needed)
export OLLAMA_FLASH_ATTENTION ?= 1
export OLLAMA_KV_CACHE_TYPE ?= q8_0

UP := curl -sf $(HOST)/api/version >/dev/null
# True (and sets $$pid) when the PID file names a live `ollama serve`, so a
# stale file whose PID was reused by another process is never trusted
OURS := { pid=$$(cat $(PIDFILE) 2>/dev/null); [ -n "$$pid" ] && ps -p "$$pid" -o command= 2>/dev/null | grep -q 'ollama serve'; }
BREW_UP := brew services list 2>/dev/null | grep -qE '^ollama +started'

.PHONY: help start stop build load run chat unload unload-all status list bench gpu-limit \
        _gpu _server _model _prep

help: ## Show this help
	@echo "Usage: make <command> [M=12b|26b|<ollama-tag>] [KEEP=30m]"
	@echo
	@grep -E '^[a-z][a-z-]*:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-12s %s\n", $$1, $$2}'
	@echo
	@echo "Models: 12b -> gemma4-12b-local (~8 GB), 26b -> gemma4-local (~16 GB)"

# ---- Service -----------------------------------------------------------------

start: ## Start the Ollama server (on demand, not at login)
	@if $(UP); then echo "Ollama is already running."; \
	  if ! $(OURS); then \
	    echo "Warning: this server was not started by 'make start' (brew service or Ollama.app?)."; \
	    echo "  OLLAMA_FLASH_ATTENTION / OLLAMA_KV_CACHE_TYPE from this Makefile are not applied to it."; \
	    echo "  Run 'make stop' (or quit it there), then 'make start'."; fi; \
	  exit 0; fi; \
	mkdir -p $(dir $(LOG)); \
	OLLAMA_HOST='$(SERVE_HOST)' nohup ollama serve >>$(LOG) 2>&1 </dev/null & pid=$$!; echo $$pid >$(PIDFILE); \
	for i in $$(seq 1 30); do $(UP) && { echo "Ollama started (log: $(LOG))."; exit 0; }; sleep 0.5; done; \
	kill "$$pid" 2>/dev/null; rm -f $(PIDFILE); \
	echo "Ollama did not start; see $(LOG)"; exit 1

stop: unload-all ## Unload all models and stop the Ollama server
	@if $(BREW_UP); then brew services stop ollama; fi
	@if $(OURS); then kids=$$(pgrep -P "$$pid" | tr '\n' ' '); kill "$$pid"; else pid=; kids=; rm -f $(PIDFILE); fi; \
	alive() { [ -n "$$pid" ] && kill -0 "$$pid" 2>/dev/null; }; \
	kids_alive() { for k in $$kids; do kill -0 "$$k" 2>/dev/null && return 0; done; return 1; }; \
	for i in $$(seq 1 60); do alive || kids_alive || break; sleep 0.5; done; \
	if alive || kids_alive; then echo "Ollama did not exit after 30 s; forcing it."; \
	  kill -9 $$pid $$kids 2>/dev/null; sleep 1; fi; \
	if alive || kids_alive; then echo "Could not stop Ollama (PIDs $$pid $$kids); PID file kept."; exit 1; fi; \
	rm -f $(PIDFILE); \
	for i in $$(seq 1 10); do $(UP) || { echo "Ollama stopped. Memory released."; exit 0; }; sleep 0.5; done; \
	echo "An Ollama server is still answering at $(HOST) that 'make start' did not launch"; \
	echo "(Ollama.app, or one started before 'make start' kept a PID file). Quit it there,"; \
	echo "or stop it by hand: pkill -f 'ollama serve'"; exit 1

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
	uv run --with openai scripts/chat.py --base-url $(HOST)/v1 -m $(MODEL)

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

# For the 26B, raise the GPU limit before the server starts; if a server is
# already running, restart it so it picks up the new limit.
_gpu:
ifneq ($(BIG),)
	@cur=$$(sysctl -n iogpu.wired_limit_mb 2>/dev/null || echo 0); \
	if [ "$$cur" -lt $(GPU_LIMIT_MB) ]; then \
	  $(MAKE) --no-print-directory gpu-limit || exit 1; \
	  if $(UP); then \
	    if $(OURS) || $(BREW_UP); then echo "Restarting Ollama so it sees the new GPU limit..."; \
	      $(MAKE) --no-print-directory stop && $(MAKE) --no-print-directory start || exit 1; \
	    else echo "Warning: Ollama was not started by 'make start', so it is not restarted here."; \
	      echo "  Restart it yourself if it does not pick up the new GPU limit."; fi; \
	  fi; \
	fi
endif

_server: _gpu
	@$(UP) || $(MAKE) --no-print-directory start

_model: _server
	@ollama show $(MODEL) >/dev/null 2>&1 || { \
	  if [ -n "$(MODELFILE)" ]; then $(MAKE) --no-print-directory build M=$(M); \
	  else ollama pull $(MODEL); fi; }

# Ensure GPU limit (26b) + server + model, free memory held by other models
_prep: _model
	@for m in $$(ollama ps | awk 'NR>1 && $$1 {print $$1}'); do \
	  case "$$m" in $(MODEL)|$(MODEL):latest) ;; *) ollama stop "$$m" && echo "Unloaded $$m to free memory.";; esac; \
	done
