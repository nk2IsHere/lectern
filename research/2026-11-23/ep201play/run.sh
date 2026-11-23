#!/bin/zsh
# run.sh <port|exe> <id>: a run of runs.txt with its drive (mkdrive.py: Ep202's drive with the drive/ files).
# port: debug_run's AOT bundle on the workstation (ws_setup.sh), its outputs fetched to port/<id>;
# exe: Minecraft2.exe's debug start under the S2 Wine lock (research/2026-11-21/ep201b/run_exe.sh), to oracle/<id>.
set -u
E=$MCSM_DATA/evidence/ep201play; T=$(cd ${0:A:h}/../../.. && pwd)
. ${0:A:h}/../../../tools/toolchain/private_env.sh
WS=$MCSM_WS_HOST; R=$MCSM_WS_ROOT; A=$R/agents/ep201play; c=$(cat $E/ws_commit.txt)
side=$1; id=$2
line=$(grep "^$id|" $E/runs.txt) || { echo "no run $id"; exit 2; }
IFS='|' read -r rid button script stop bcmd files keys max <<< "$line"
inj=(); for f in ${=files}; do inj+=($E/drive/$f); done
python3 $T/research/2026-11-21/ep201b/mkdrive.py $E/drive/$id.json $inj || exit 1
cmd="${bcmd:+$bcmd; }$keys"
if [[ $side == port ]]; then
  scp -q $E/drive/$id.json $WS:$A/runs/$id.drive.json || exit 1
  q=(--script=$script --fixed-idles --drive=$A/runs/$id.drive.json --window=1280x720 --cursor=0.5,0.5 --choose=0 --max=$max --out=$A/runs/$id)
  [[ -n $stop ]] && q+=(--stop=$stop --stop-frames=60) || q+=(--end)
  [[ -n $cmd ]] && q+=("--command=$cmd")
  qs=$(printf '%q ' $R/shared/slices/ep201 $q)
  ssh -o BatchMode=yes $WS "cd $A && rm -rf runs/$id && timeout $((max * 3 + 600)) ./indocker.sh $id \"$A/bin-$c/bundle/bin/debug_run $qs\" > runs/$id.out 2>&1; echo exit \$? >> runs/$id.out"
  rm -rf $E/port/$id; mkdir -p $E/port/$id
  rsync -a $WS:$A/runs/$id/ $E/port/$id/; scp -q $WS:$A/runs/$id.out $E/port/$id.out
  echo "$id port $(tail -2 $E/port/$id.out | tr '\n' ' ')"
else
  fr=$(python3 -c "import json; print(int(max(json.loads(l).get('t', 0) for l in open('$E/port/$id/events.jsonl')) * 30) + 600)" 2>/dev/null || echo $((max * 30)))
  rm -rf $E/oracle/$id; mkdir -p $E/oracle
  cd $T
  KEYS="$keys" DRIVE=$E/drive/$id.json TIMEOUT=$((fr / 8 + 900)) timeout $((fr / 8 + 1800)) \
    ${WINELOCK:?the S2 Wine lock script} --s2 ep201play research/2026-11-21/ep201b/run_exe.sh $T $E/oracle/$id ep201play_$id "$button" $fr ${EVERY:-300} > $E/oracle/$id.log 2>&1
  echo "$id exe exit $? $(ls $E/oracle/$id/vm/*/f 2>/dev/null | wc -l) frames"
fi
