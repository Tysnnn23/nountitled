#!/bin/bash
# Look at the effects without Roblox:  tools/preview_fx/preview.sh <out.png> "<times>" [quality] [camera] [cols] [width]
#   e.g. preview.sh /tmp/a.png "1.05 1.3 3.8 6 7.6 8.1 8.5 9 11" 3 player 3 480
#   A time can also be "2:0.16" (0.16 s after the start of hit 2 of the basic attack, with an enemy who takes it) or "r0.2" (0.2 s after the revert).
#   or "k0.3" (0.3 s after the start of a Kong Gun against an enemy; "w0.3" against a wall, "a0.3" against nobody; "k5:0.8", "w5:0.8": at 5 studs from him).
#   e.g. preview.sh /tmp/b.png "1:0.14 1:0.18 1:0.25 4:0.28 4:0.32 4:0.4"        RUN=32 preview.sh /tmp/c.png "10 10.3 10.6" 3 -16,7,6
# camera: player (what the transformed player sees), left (the same from his other shoulder) or x,y,z (looks at the chest, FOV=45).
# Variables: TOOLS (lune), PYTHON (with bpy), FIGHTER_BLEND, FIGHTER_SKELETON, FX_BLEND (third argument of fx_meshes.py), BARE=1 without imported assets, SEED,
#   RUN (studs per second, forward, once transformed), FPS (60: of the game), FOV (45: of a fixed camera), LOOK (0,5,0: what it looks at).
set -e; cd "$(dirname "$0")/../.."; S=/tmp/claude-0/s/791550625914/scratchpad; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
${TOOLS:-$S/tools}/lune run tools/preview_fx/dump.luau $T/d.json "$2" ${3:-3} ${4:-player}
${PYTHON:-$S/venv/bin/python} -B -W ignore tools/preview_fx/render.py $T/d.json "$1" ${5:-3} ${6:-480} 2>&1 | grep -v "^Fra:\|Saved:\|Time:\|^$\|Read blend"
