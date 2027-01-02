#!/bin/bash
# The film of the whole transformation, as the local player sees it: avatar, body, effects, his camera, and the sound.
#
#   tools/preview_film/film.sh <out.mp4> [fps, 24] [width, 854]          0 to 9 s, then 2.5 s of idle, 16:9
#
# The real scripts play on mocks (dump.luau) and Blender draws what they say (render.py). Flat colours: this shows the
# movement, the framing and the composition, not the light of Roblox (no bloom, no red rim, no refraction of the glass).
# Needs lune, python with bpy and Pillow, and ffmpeg. About 4 minutes on 4 free cores at 24 images of 854x480.
# Can be set: JOBS (4 processes), SAMPLES (5 per pixel), FROM and TO (seconds), SHEET=<out.png> (contact sheet too),
#   YAW (25: the player's own camera around him, 0 = right behind), PITCH (-15), ZOOM (12.5), QUALITY (3), SEED,
#   TOOLS (folder of lune), PYTHON, FIGHTER_BLEND, FIGHTER_SKELETON, FX_BLEND, ANYWAY=1 (film even if a part of the scripts fails).
set -e
[ -n "$1" ] || { sed -n '2,12p' "$0"; exit 1; }
OUT=$(realpath -m "$1") FPS=${2:-24} WIDTH=$((${3:-854} / 2 * 2))
HEIGHT=$((WIDTH * 9 / 32 * 2)) FROM=${FROM:-0} TO=${TO:-11.5} JOBS=${JOBS:-4}
cd "$(dirname "$0")/../.."
S=/tmp/claude-0/s/791550625914/scratchpad
T=$(mktemp -d -p "$([ -d "$S/work/review" ] && echo "$S/work/review" || echo "${TMPDIR:-/tmp}")")
trap 'kill $(jobs -p) 2>/dev/null || true; rm -rf "$T"' EXIT

"${TOOLS:-$S/tools}/lune" run tools/preview_film/dump.luau "$T/dump.json" "$FPS" "$FROM" "$TO" | tee "$T/dump.txt"
[ -s "$T/dump.json" ] || exit 1
for i in $(seq 0 $((JOBS - 1))); do
	"${PYTHON:-$S/venv/bin/python}" -B -W ignore tools/preview_film/render.py "$T/dump.json" "$T/pictures" "$WIDTH" "$HEIGHT" "$i/$JOBS" >"$T/log$i" 2>&1 &
	pids[i]=$!
done
for i in "${!pids[@]}"; do
	wait "${pids[$i]}" || { grep -v "^Fra:\|Saved:\|^$" "$T/log$i" | tail -20; exit 1; }
done

# The sound starts when the real script starts it.
DELAY=$(sed -n 's/.*sound at \([-0-9.e]*\) s.*/\1/p' "$T/dump.txt")
SHIFT=$(awk "BEGIN { d = ${DELAY:-0} - $FROM; print (d < 0 ? \"-ss \" (-d) : \"-itsoffset \" d) }")
ffmpeg -v error -y -framerate "$FPS" -i "$T/pictures/%05d.png" $SHIFT -i assets/audio/transformation_A.ogg \
	-map 0:v -map 1:a -c:v libx264 -pix_fmt yuv420p -crf 18 -c:a aac -b:a 192k -movflags +faststart -t "$(awk "BEGIN { print $TO - $FROM }")" "$OUT"
if [ -n "$SHEET" ]; then # 4 pictures per second, 6 per line
	STEP=$(((FPS + 3) / 4)) COUNT=$(ls "$T/pictures" | grep -c "^[0-9]*.png")
	ffmpeg -v error -y -framerate "$FPS" -i "$T/pictures/%05d.png" -fps_mode vfr -frames:v 1 \
		-vf "select='not(mod(n,$STEP))',scale=384:-2,tile=6x$(((COUNT + 6 * STEP - 1) / (6 * STEP)))" "$SHEET"
fi
echo "$OUT"
