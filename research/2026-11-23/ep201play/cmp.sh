#!/bin/zsh
# cmp.sh <id> [anchor chore] [oracle_events options]: exe oracle/<id> against port/<id> (lines, chores, voices) with
# tool/oracle_events.dart; the anchor defaults to the exe's first env_ chore.
source ${0:A:h}/../../../tools/toolchain/env.sh
E=$MCSM_DATA/evidence/ep201play; S=${SLICE:-$MCSM_DATA/converted/s2/slices/ep201}
id=$1; anchor=${2:-}; shift; [[ $# -gt 0 ]] && shift
X=$E/oracle/$id/vm/ep201play_$id/events.jsonl
[[ -z $anchor ]] && anchor=$(grep '"chore_start"' $X | grep -o '"file":"env_[^"]*' | head -1 | cut -d'"' -f4)
cd ${0:A:h}/../../../packages/mcsm_game || exit 1
timeout 600 dart run tool/oracle_events.dart $X $E/port/$id/events.jsonl $S --anchor=$anchor "$@" 2>&1 | grep -v "^Running build hooks" > $E/port/$id.cmp.txt
echo "anchor $anchor"; grep -E "^(chore_start|line_start|voice_start|scene_open|DIFF|SAME)" $E/port/$id.cmp.txt
