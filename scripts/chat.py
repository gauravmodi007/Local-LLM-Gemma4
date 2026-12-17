#!/usr/bin/env python3
"""Minimal streaming chat client for a local OpenAI-compatible server.

Usage:
  uv run --with openai scripts/chat.py                 # Ollama, gemma4:12b
  uv run --with openai scripts/chat.py -m gemma4-local # custom Modelfile build
  uv run --with openai scripts/chat.py --base-url http://localhost:8080/v1 -m <mlx-repo>
"""
import argparse

from openai import APIError, OpenAI

# Older openai releases (on httpx) let a connection drop mid-stream escape as a
# raw transport error; newer ones (on httpx2) wrap it in APIConnectionError.
# Catch the transport library's base error too, whichever one is installed.
try:
    from httpx2 import HTTPError as TransportError
except ImportError:
    try:
        from httpx import HTTPError as TransportError
    except ImportError:
        TransportError = APIError


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("-m", "--model", default="gemma4:12b")
    p.add_argument("--base-url", default="http://localhost:11434/v1")
    args = p.parse_args()

    client = OpenAI(base_url=args.base_url, api_key="local")
    history = []
    print(f"Chatting with {args.model} at {args.base_url} (Ctrl-C stops a reply, Ctrl-D quits)")
    while True:
        try:
            user = input("\n> ")
        except EOFError:
            break
        except KeyboardInterrupt:
            print()
            continue
        if not user.strip():
            continue
        history.append({"role": "user", "content": user})
        reply = []
        stream = None
        try:
            stream = client.chat.completions.create(
                model=args.model, messages=history, stream=True
            )
            for chunk in stream:
                delta = chunk.choices[0].delta.content if chunk.choices else None
                if delta:
                    print(delta, end="", flush=True)
                    reply.append(delta)
            print()
        except KeyboardInterrupt:
            # Ctrl-C stops the reply; keep what arrived so far and carry on
            print("\n[stopped]")
        except (APIError, TransportError) as e:
            print(f"\n[error: {e}]")
        finally:
            if stream is not None:
                stream.close()  # end the request so the server stops generating
        if not reply:
            history.pop()  # nothing came back: drop the unanswered message
            continue
        history.append({"role": "assistant", "content": "".join(reply)})


if __name__ == "__main__":
    main()
