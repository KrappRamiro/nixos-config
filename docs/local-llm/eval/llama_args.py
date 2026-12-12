#!/usr/bin/env python3
"""Print the llama-server command llama-swap runs for a model, one argument
per line, so tests start exactly the deployed configuration.

    llama_args.py MODEL [--port N] [-- FLAG VALUE ...]

MODEL is a model name or alias from the llama-swap config. After --, each
FLAG VALUE pair replaces that flag's value or is appended if absent; a
FLAG followed by the value "DROP" removes it, "ON" adds a flag that takes
no value. The first line is the llama-server binary.

    llama_args.py qwen4 --port 5899 -- --ctx-size 204800 --n-cpu-moe 32
"""

import json
import re
import shlex
import subprocess
import sys


def swap_config():
    unit = subprocess.run(["systemctl", "cat", "llama-swap"], capture_output=True, text=True).stdout
    m = re.search(r"/nix/store/\S+\.yaml", unit)
    if not m:
        sys.exit("llama_args: llama-swap config not found (systemctl cat llama-swap)")
    return m.group(0)


def model_cmd(name):
    cfg = json.loads(subprocess.run(["yq", "-o", "json", ".", swap_config()], capture_output=True, text=True, check=True).stdout)
    for key, m in cfg["models"].items():
        if name == key or name in (m.get("aliases") or []):
            return key, shlex.split(m["cmd"])
    sys.exit(f"llama_args: no model or alias {name!r} in the llama-swap config")


def set_flag(args, flag, value):
    for i, a in enumerate(args):
        if a == flag:
            if value == "DROP":
                nxt = args[i + 1] if i + 1 < len(args) else ""
                del args[i:i + (1 if nxt.startswith("-") and not re.fullmatch(r"-\d+", nxt) else 2)]
            elif value != "ON":
                args[i + 1] = value
            return
    if value == "ON":
        args.append(flag)
    elif value != "DROP":
        args += [flag, value]


def main():
    argv = sys.argv[1:]
    if not argv or argv[0] in ("-h", "--help"):
        sys.exit(__doc__)
    name, rest = argv[0], argv[1:]
    overrides = []
    if "--" in rest:
        i = rest.index("--")
        rest, overrides = rest[:i], rest[i + 1:]
    _, args = model_cmd(name)
    port = rest[rest.index("--port") + 1] if "--port" in rest else None
    if port:
        set_flag(args, "--port", port)
    if len(overrides) % 2:
        sys.exit("llama_args: overrides come in FLAG VALUE pairs")
    for f, v in zip(overrides[::2], overrides[1::2]):
        set_flag(args, f, v)
    print("\n".join(args))


if __name__ == "__main__":
    main()
