#!/bin/bash
# A film of the fighter with its sound, as the player sees and hears it.
#
#   tools/preview_film/film.sh transformation <out.mp4> [fps, 30] [width, 960]      the 9 seconds, then 4.5 s of hovering stance
#   tools/preview_film/film.sh demo <out.mp4> [fps, 30] [width, 960]                stance, slow move, run, sideways, back, jump, two series of blows
#   tools/preview_film/film.sh kong <out.mp4> [fps, 30] [width, 960]                Kong Gun: from behind, from the side, slowed down, after three blows, on a wall
#
# The real scripts play on mocks (dump.luau; what the player does is in stories.luau), Blender draws what they say (render.py) and
# mix.py plays the sounds that they asked for. Flat colours: this shows the movement, the framing and the composition, not the light of
# Roblox (no bloom, no red rim, no refraction of the glass). The dolls are moved by this tool, not by the server.
# Needs lune, python with bpy, numpy, scipy and Pillow, and ffmpeg.
# Can be set: JOBS (4 processes of CORES=1 thread), SAMPLES (5 per pixel), FROM and TO (seconds), SHEET=<out.png> (contact sheet too, 4 pictures
#   per second), EACH (1: only one picture out of EACH is drawn, for a quick look at the sheet; no film then), WORK=<folder> (keeps the pictures
#   there, and goes on where it stopped; empty it when a script has changed), CRF (19), PING (0.03 s there and back, demo),
#   YAW (25: the player's own camera around him, 0 = right behind), PITCH (-15), ZOOM (12.5) for the transformation (kong: added to it, 0),
#   SLOW (-6 dB: the sound of the slowed piece of kong, -99 = silent), QUALITY (3), SEED, TOOLS (folder of lune), PYTHON, FIGHTER_BLEND,
#   FIGHTER_SKELETON, FX_BLEND (the shapes of the effects, third argument of assets/build/fx_meshes.py), ANYWAY=1 (film even if a part of the
#   scripts fails).
set -e
[ -n "$2" ] || { sed -n '2,18p' "$0"; exit 1; }
FILM=$1 OUT=$(realpath -m "$2") FPS=${3:-30} WIDTH=$((${4:-960} / 2 * 2))
HEIGHT=$((WIDTH * 9 / 32 * 2)) JOBS=${JOBS:-4}
[ -z "$SHEET" ] || SHEET=$(realpath -m "$SHEET")
cd "$(dirname "$0")/../.."
S=/tmp/claude-0/s/791550625914/scratchpad
PY=${PYTHON:-$S/venv/bin/python}
if [ -z "$FX_BLEND" ]; then # the last one that was built
	FX_BLEND=$(ls -t "$S/work/fx/fx.blend" "$S/work/kg/effects/fx.blend" 2>/dev/null | head -1)
	[ -z "$FX_BLEND" ] || export FX_BLEND
fi
if [ -n "$WORK" ]; then
	T=$(realpath -m "$WORK")
	mkdir -p "$T"
	trap 'kill $(jobs -p) 2>/dev/null || true' EXIT
else
	T=$(mktemp -d -p "$([ -d "$S/work" ] && echo "$S/work" || echo "${TMPDIR:-/tmp}")")
	trap 'kill $(jobs -p) 2>/dev/null || true; rm -rf "$T"' EXIT
fi

"${TOOLS:-$S/tools}/lune" run tools/preview_film/dump.luau "$T/dump.json" "$FILM" "$FPS" ${FROM:-0} $TO
"$PY" -B tools/preview_film/mix.py "$T/dump.json" assets/audio/fighter_sounds.ogg "$T/sound.wav"
for i in $(seq 0 $((JOBS - 1))); do
	"$PY" -B -W ignore tools/preview_film/render.py "$T/dump.json" "$T/pictures" "$WIDTH" "$HEIGHT" "$i/$JOBS" >"$T/log$i" 2>&1 &
	pids[i]=$!
done
for i in "${!pids[@]}"; do
	wait "${pids[$i]}" || { grep -v "^Fra:\|Saved:\|^$" "$T/log$i" | tail -20; exit 1; }
done

if [ "${EACH:-1}" = 1 ]; then
	ffmpeg -v error -y -framerate "$FPS" -i "$T/pictures/%05d.png" -i "$T/sound.wav" -c:v libx264 -preset slow -crf "${CRF:-19}" -pix_fmt yuv420p \
		-c:a aac -b:a 192k -movflags +faststart -shortest "$OUT"
	ls -l "$OUT"
fi
if [ -n "$SHEET" ]; then # about 4 pictures per second, 6 per line, each with its time
	"$PY" -B tools/preview_film/sheet.py "$T/pictures" "$SHEET" "$FPS" "${FROM:-0}" 4
fi
