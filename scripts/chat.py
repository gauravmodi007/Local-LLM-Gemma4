#!/usr/bin/env python3
"""Minimal streaming chat client for a local OpenAI-compatible server.

Usage:
  uv run --with openai scripts/chat.py                 # Ollama, gemma4:12b
  uv run --with openai scripts/chat.py -m gemma4-local # custom Modelfile build
  uv run --with openai scripts/chat.py --base-url http://localhost:8080/v1 -m <mlx-repo>
"""
import argparse

from openai import OpenAI


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("-m", "--model", default="gemma4:12b")
    p.add_argument("--base-url", default="http://localhost:11434/v1")
    args = p.parse_args()

    client = OpenAI(base_url=args.base_url, api_key="local")
    history = []
    print(f"Chatting with {args.model} at {args.base_url} (Ctrl-D to quit)")
    while True:
        try:
            user = input("\n> ")
        except EOFError:
            break
        if not user.strip():
            continue
        history.append({"role": "user", "content": user})
        stream = client.chat.completions.create(
            model=args.model, messages=history, stream=True
        )
        reply = []
        for chunk in stream:
            delta = chunk.choices[0].delta.content if chunk.choices else None
            if delta:
                print(delta, end="", flush=True)
                reply.append(delta)
        print()
        history.append({"role": "assistant", "content": "".join(reply)})


if __name__ == "__main__":
    main()
