#!/bin/bash
# Look at the effects without Roblox:  tools/preview_fx/preview.sh <out.png> "<times>" [quality] [camera x,y,z] [cols] [width] [look at y] [fov]
#   e.g. preview.sh /tmp/a.png "1.05 1.3 3.8 6 7.6 8.1 8.5 9 11" 3 -7,9,-27 3 480
# Variables: TOOLS (lune), PYTHON (with bpy), FIGHTER_BLEND, FIGHTER_SKELETON, FX_BLEND (third argument of fx_meshes.py), BARE=1 without imported assets, SEED.
set -e; cd "$(dirname "$0")/../.."; S=/tmp/claude-0/s/791550625914/scratchpad; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
${TOOLS:-$S/tools}/lune run tools/preview_fx/dump.luau $T/d.json "$2" ${3:-3} ${4:--7,9,-27}
${PYTHON:-$S/venv/bin/python} -W ignore tools/preview_fx/render.py $T/d.json "$1" ${5:-3} ${6:-480} ${7:-5} ${8:-45} 2>&1 | grep -v "^Fra:\|Saved:\|Time:\|^$\|Read blend"
