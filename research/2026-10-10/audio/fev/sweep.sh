#!/bin/bash
S=/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad
cd /Users/nk2/Desktop/mcsm
$S/mcsm ls s1 2>/dev/null | grep -i '\.bank$' | grep -v '^Master Bank' > $S/fev/banklist.txt
python3 -I research/2026-10-10/audio/fev_events.py --strings $S/audio/master.strings.bank --out $S/fev/out "$S/audio/master.bank" "$S/audio/master.strings.bank" > $S/fev/sweep.log 2>&1
while IFS= read -r name; do
  echo "### $name" >> $S/fev/sweep.log
  $S/mcsm cat s1 "$name" > "$S/audio/$name" 2>>$S/fev/sweep.log || echo "EXTRACT FAIL $name" >> $S/fev/sweep.log
  python3 -I research/2026-10-10/audio/fev_events.py --strings $S/audio/master.strings.bank --out $S/fev/out "$S/audio/$name" "$S/audio/master.bank" >> $S/fev/sweep.log 2>&1
  rm -f "$S/audio/$name"
done < $S/fev/banklist.txt
echo SWEEP DONE >> $S/fev/sweep.log
