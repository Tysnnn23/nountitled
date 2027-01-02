#!/bin/bash
# Rebuilds the game rig from nothing: make_rig.sh <work folder> <out folder>     (PYTHON = interpreter that has bpy, numpy, scipy, scikit-image, numba, pillow)
set -e
W=$(realpath -m "$1"); O=$(realpath -m "$2"); B=$(cd "$(dirname "$0")" && pwd); PY=${PYTHON:-python3}; mkdir -p $W/video $W/new $W/stand $W/tex $W/stand_tex "$O"; export PY B O
run() { xargs -P "$1" -I{} bash -c 'set -- {}; s=$1; shift; "$PY" -W ignore "$B/$s.py" "$@" > /dev/null'; }
echo "1/5 video pose";   printf '%s\n' "body torso" "body armR" "head head" "head hair" "head eyes teeth tongue" "wear sash rope hat" | VF_CACHE=$W/video run 4
echo "2/5 its drawings"; printf '%s\n' "paint torso" "paint head" "paint eyes teeth tongue hair hat band" | VF_CACHE=$W/video VF_TEX=$W/tex run 2
echo "3/5 standing parts"; export VF_POSE=stand; cp $W/video/armR.npz $W/new/
printf '%s\n' "body armL" "body legR" "body legL" "wear shorts" "wear fur" "wear jacket" "wear sash rope" | FINE=0 VF_CACHE=$W/new run 4
printf '%s\n' "paint armL" "paint armR" "paint jacket" "paint shorts" "paint legR legL fur sash rope" | VF_CACHE=$W/new VF_TEX=$W/stand_tex run 2
echo "4/5 assembly"; export VF_CACHE=$W/stand VF_TEX=$W/stand_tex CORES=2; "$PY" -W ignore $B/stand.py $W/video $W/new $W/tex > /dev/null
printf '%s\n' torso head armR armL jacket shorts legR legL fur sash hair rope hat band "eyes teeth tongue" | sed "s|^|rig $O |" | run 3
"$PY" -W ignore $B/rig.py "$O" > /dev/null
echo "5/5 check"; "$PY" -W ignore $B/check.py "$O" report 2>&1 | grep -v "Info:\|POSE\|FBX"
