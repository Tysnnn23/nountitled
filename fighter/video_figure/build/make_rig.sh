#!/bin/bash
# Rebuilds the Roblox file from nothing: make_rig.sh <work folder> <out folder>     (PYTHON = interpreter that has bpy, numpy, scipy, scikit-image, numba, pillow)
set -e
W=$(realpath -m "$1"); O=$(realpath -m "$2"); B=$(cd "$(dirname "$0")" && pwd); PY=${PYTHON:-python3}; mkdir -p $W/mesh $W/tex $W/light "$O"; export PY B O VF_CACHE=$W/mesh VF_TEX=$W/tex
run() { xargs -P "$1" -I{} bash -c 'set -- {}; s=$1; shift; "$PY" -W ignore "$B/$s.py" "$@" > /dev/null'; }
echo "1/6 volumes";   printf '%s\n' "body torso" "body armR" "body armL" "body legR legL" "head head" "head hair" "head eyes teeth tongue" "wear sash rope hat" "wear shorts" "wear fur" "wear jacket" | run 4
echo "2/6 drawings";  printf '%s\n' "paint torso" "paint armR" "paint armL" "paint head" "paint jacket" "paint shorts legR legL" "paint fur sash rope" "paint eyes teeth tongue hair hat band" | run 3
echo "3/6 left arm in two volumes"; cp $W/mesh/*.npz $W/light/; cp $W/mesh/armL.npz $W/light/armL_drawn.npz; export VF_CACHE=$W/light; "$PY" -W ignore $B/body.py armL_parts > /dev/null
echo "4/6 light meshes"; export CORES=2; printf '%s\n' torso head armR armL jacket shorts legR legL fur sash hair rope hat band "eyes teeth tongue" | sed "s|^|rig_video $O |" | run 3
echo "5/6 skin before the coating, then skeleton and export"; printf '%s\n' "torso legR legL" "armR armL" | sed "s|^|bare $O |" | run 2
"$PY" -W ignore $B/rig_video.py "$O" > /dev/null
echo "6/6 check"; "$PY" -W ignore $B/check.py "$O" report 2>&1 | grep -v "Info:\|POSE\|FBX"; VF_CACHE=$W/mesh "$PY" -W ignore $B/match.py "$O" $W/match 2>&1 | grep silhouette
