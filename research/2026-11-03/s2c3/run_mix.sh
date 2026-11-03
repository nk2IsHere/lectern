#!/bin/zsh
# Renders an audio session (route_audio.dart's) through S2's FMOD 1.09.04 in
# the render oracle (research/2026-11-03/s2e1) and fetches the WAV: the
# treasure room's banks, the session and its voices go up, the render runs,
# the banks come down again (the workstation's disk is small).
# Under winelock.sh (an S1 instance or --s2):
#   run_mix.sh <worktree> <session.jsonl> <slice> <out dir> [name]
set -eu
W=$1; SESSION=$2; SLICE=$3; OUT=$4; NAME=${5:-s2c3mix}
cd $W
export MCSM_AGENT=s2c3
F=research/2026-11-03/s2e1/fmod109.sh
. tools/toolchain/private_env.sh
O=$MCSM_WS_ROOT/agents/winecle-s2/prefix/drive_c/mcsm/fmod109
T=$(mktemp -d)
trap "rm -rf $T" EXIT
sed 's/\.mp3"/.ogg"/g' $SESSION > $T/session.jsonl
banks=("Master Bank" "Master Bank.strings" 201 "201 Music" Common)
$F deploy
$F bank $banks
scp -q research/2026-11-03/s2c3/render_session109.py $MCSM_WS_HOST:$O/
voices=($(grep -o '"voice":"[^"]*"' $T/session.jsonl | sort -u | sed 's/"voice":"//; s/"$//'))
$F in $T/session.jsonl ${voices/#/$SLICE/audio/voice/}
$F run render_session109.py $NAME session.jsonl "Master Bank.bank" "Master Bank.strings.bank" 201.bank "201 Music.bank" Common.bank
$F pull $OUT
$F unbank $banks
ssh -o BatchMode=yes $MCSM_WS_HOST "rm -f $O/in/*"
