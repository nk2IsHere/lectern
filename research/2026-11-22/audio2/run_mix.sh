#!/bin/zsh
# Renders an audio session (route_audio.dart's) through S2's FMOD 1.09.04 in
# the render oracle (research/2026-11-03/s2e1) with the given banks and fetches
# the WAV: banks, session and voices go up, the render runs, the banks and
# inputs come down again (the workstation's disk is small).
# Under winelock.sh --s2:
#   [RENDER_ARGS=--realtime] run_mix.sh <worktree> <session.jsonl> <slice> <out dir> <name> <bank>...
set -eu
W=$1; SESSION=$2; SLICE=$3; OUT=$4; NAME=$5; shift 5
banks=("Master Bank" "Master Bank.strings" "$@")
cd $W
export MCSM_AGENT=audio2
F=research/2026-11-03/s2e1/fmod109.sh
. tools/toolchain/private_env.sh
O=$MCSM_WS_ROOT/agents/winecle-s2/prefix/drive_c/mcsm/fmod109
T=$(mktemp -d)
trap "rm -rf $T" EXIT
cp $SESSION $T/session.jsonl
$F deploy
$F bank $banks
scp -q research/2026-11-03/s2c3/render_session109.py $MCSM_WS_HOST:$O/
voices=($(grep -o '"voice": *"[^"]*"' $T/session.jsonl | sort -u | sed 's/"voice": *"//; s/"$//'))
$F in $T/session.jsonl ${voices/#/$SLICE/audio/voice/}
$F run render_session109.py $NAME session.jsonl ${banks/%/.bank} ${RENDER_ARGS:-}
$F pull $OUT
$F unbank $banks
ssh -o BatchMode=yes $MCSM_WS_HOST "rm -f $O/in/*"
