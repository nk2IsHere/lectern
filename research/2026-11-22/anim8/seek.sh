#!/bin/zsh
# seek.sh <out dir> <EP number> <debug button> <segment>…: a debug start of Minecraft<EP> (seek_run.txt) with one
# segment per argument "<chore>@<T0>:<t1>,<t2>,…" (or "<agent>/<substring>@…", see seg()): the game runs on at 1/30 s until <chore>'s controller passes T0,
# then pauses and captures every frame into f<n> while stepping at 1/30 s and landing a frame on each chore time
# t1, t2, … in turn (a "+n" steps n frames at 1/30 s, past the chore's end too), then resumes for the next segment. KEYS, EXTRA_EVERY and DRIVE as in
# research/2026-11-21/ep205b/run_exe.sh; run from the worktree root inside winelock.sh --s2 <name>.
# Example: seek.sh $MCSM_DATA/evidence/anim8/oracle/x41 203 "Prison Cell Xara" env_prisonCellXara_cs_separated_1.chore@16.5:16.899,16.8996,16.9666
OUT=$1; EPN=$2; BUTTON=$3; shift 3
mkdir -p $OUT research/2026-11-22/anim8/gen
GEN=research/2026-11-22/anim8/gen/$(basename $OUT).txt
VMD=anim8_$(basename $OUT)
seg() {
  local chore=${1%@*} rest=${1#*@} n=$2
  local t0=${rest%%:*} times=${rest#*:}
  local e w
  if [[ $chore == */* ]]; then
    # agent/substring: the time of the agent's first controller whose chore name holds the substring (a master
    # cut's own controller, which ControllerFind does not name), by seek_ct.lua's S2A8_CT in EXTRA_EVERY.
    e="S2A8_CT('${chore%%/*}', '${chore#*/}')"; w="S2A8_CT(\"${chore%%/*}\", \"${chore#*/}\")"
  else
    e="(function() local c = ControllerFind('$chore') return c and ControllerGetTime(c) end)()"
    w="(function() local c = ControllerFind(\"$chore\") return c and ControllerGetTime(c) end)()"
  fi
  print -r -- "wait '($w or -1) >= $t0' \${WAITS}"
  print -r -- "pause"
  print -r -- "capture C:/mcsm/oracle/harness/$VMD/f$n 1 - \"return GetFrameNumber(), $e or -1\""
  for t in ${(s:,:)times}; do
    if [[ $t == +* ]]; then print -r -- "step ${t#+} 0.033333335"
    else print -r -- "seek \"$e\" $t 0.033333335"; fi
  done
  print -r -- "capture-stop"
  print -r -- "capture-flush"
  print -r -- "resume 0.033333335"
}
{
  while IFS= read -r l; do
    if [[ $l == "# SEGMENTS" ]]; then
      i=1; for s in "$@"; do seg $s $i; i=$((i + 1)); done
    else
      print -r -- "$l"
    fi
  done < research/2026-11-22/anim8/seek_run.txt
} > $GEN
RD=$([[ $EPN == 203 ]] && echo 2026-11-20/ep203 || ([[ $EPN == 205 ]] && echo 2026-11-21/ep205b || echo 2026-11-21/ep204))
WAITS=${WAITS:-3000} EP=Minecraft$EPN TIMEOUT=${TIMEOUT:-3600} \
  SCRIPT=../../2026-11-22/anim8/gen/$(basename $OUT).txt DRIVE=${DRIVE:-$MCSM_DATA/evidence/ep202x/drive/ep202.json} \
  research/$RD/run_exe.sh $PWD $OUT $VMD "$BUTTON" 0 1
