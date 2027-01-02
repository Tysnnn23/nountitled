#!/bin/bash
# Look at the body of the fighter without Roblox: plays the real scripts on a mock model and draws the real mesh.
#
#   tools/preview/preview.sh sheet <scene> <out.png> [options of render.py]     e.g. --view "-30,6;90,2" --frames ::8 --cols 9 --cell 220
#   tools/preview/preview.sh movie <scene> <out.mp4> [options of render.py]     e.g. --view "-25,5" --cell 540
#
# Scenes: all (the 9 seconds, idle, walk, run, jump), transformation, avatar, idle, walk, run, strafe, back, jump, strikes, strikes_run, stance,
#         kong_gun, kong_gun_run, kong_gun_hit (also hit2 to hit4), kong_gun_stop, kong_gun_wall11, wall9, wall7, wall5, wall3.
# Needs lune, python with bpy and Pillow, and ffmpeg for a movie.
# Can be set: TOOLS (folder of lune), PYTHON, FIGHTER_BLEND, FIGHTER_SKELETON, FPS (30), IMPORT (plain or turned), JOBS (2), CORES per job (2).
set -e
cd "$(dirname "$0")/../.."
S=/tmp/claude-0/s/791550625914/scratchpad
LUNE=${TOOLS:-$S/tools}/lune
PY=${PYTHON:-$S/venv/bin/python}
MODE=$1 SCENE=$2 OUT=$3
[ -n "$OUT" ] || { sed -n '2,11p' "$0"; exit 1; }
shift 3

[ -d "$S/work/anim" ] && export TMPDIR=${TMPDIR:-$S/work/anim}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
quiet() { grep -v "^Fra:\|Saved:\|Time:\|^$\|Read blend" || true; }

"$LUNE" run tools/preview/dump.luau "$SCENE" "$T/dump.json" "${FPS:-30}" "${IMPORT:-plain}"
if [ "$MODE" = movie ]; then
	N=${JOBS:-2}
	for i in $(seq 0 $((N - 1))); do
		"$PY" -B -W ignore tools/preview/render.py "$T/dump.json" "$T/pictures" --movie --part "$i/$N" --cell 540 "$@" 2>&1 | quiet &
	done
	wait
	ffmpeg -v error -y -framerate "${FPS:-30}" -i "$T/pictures/%05d_0.png" -pix_fmt yuv420p -crf 20 "$OUT"
	echo "$OUT"
else
	"$PY" -B -W ignore tools/preview/render.py "$T/dump.json" "$OUT" "$@" 2>&1 | quiet
fi
