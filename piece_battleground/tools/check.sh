#!/bin/bash
# Type check of every script against the Roblox API: tools/check.sh [files]      TOOLS = folder with luau-lsp, luau-compile, globalTypes.d.luau
T=${TOOLS:-/tmp/claude-0/s/791550625914/scratchpad/tools}; cd "$(dirname "$0")/.."; python3 tools/sourcemap.py > /dev/null
F=("$@"); [ $# -eq 0 ] && mapfile -t F < <(find src -name "*.luau"); $T/luau-lsp analyze --definitions=$T/globalTypes.d.luau --sourcemap=sourcemap.json --no-strict-dm-types "${F[@]}" 2>&1 | grep -v "^\[INFO\]\|^\[WARN\] client does\|^$" ; for f in "${F[@]}"; do $T/luau-compile --null "$f" > /dev/null || echo "does not compile: $f"; done; echo "checked ${#F[@]} files"
