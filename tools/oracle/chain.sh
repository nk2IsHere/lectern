#!/bin/bash
# chain.sh <agent ptr> "<input>" [extra seconds] : attach cdb, log every frame the agent's node chain up to the
# root (per node: global q/t at +0x3c/+0x4c, valid when +0x18 bit 0; local q/t at +0x1c/+0x2c; parent at +0x64)
# while the input plays, detach, fetch chain.log. Globals of hidden nodes go stale; locals are always the pose.
# ctl.cdb is swapped in one step (ReplaceFile, as run.sh): a plain copy can leave it missing when the per-frame
# breakpoint runs it, and cdb then stops at its prompt with the game frozen.
# EXTRA=<file.cdb> adds its lines (more breakpoints) before the script resumes the game; vm/cpname.cdb names
# each Lua ChorePlay's chore (the resolved handle's symbol, crc64 of the file name) with the frame number.
# AGENT2=<agent ptr> also logs that agent's node global each frame (a G line).
# DT=<seconds> also sets the fixed frame dt (as dt.sh) when cdb attaches; dt.sh 0 clears it.
. "$(dirname "$0")/_vm.sh"
D=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
dtcmd=""; [ -n "$DT" ] && dtcmd="ed 0xdd3d00 $(python3 -c "import struct,sys; print(struct.pack('>f', float(sys.argv[1])).hex())" "$DT")\n"
printf ".logopen C:\\\\mcsm\\\\oracle\\\\chain.log\n${dtcmd}" > $t/chain.cdb
[ -n "$EXTRA" ] && cat "$EXTRA" >> $t/chain.cdb
printf 'r $t11=%s\n' "${AGENT2:-0}" >> $t/chain.cdb
printf 'r $t10=%s\nr $t15=0\nbp0 user32!PeekMessageW ".if (dwo(0xdd3ce8) == @$t15) { gc } .else { r $t15=dwo(0xdd3ce8); $$>< C:\\\\mcsm\\\\oracle\\\\ctl.cdb }"\n.echo ARMED\ng\n' "$1" >> $t/chain.cdb
"$D/put.sh" $t/chain.cdb; rm -rf $t
"$D/vm.sh" "'C:\mcsm\oracle\chain.cdb' | Set-Content C:\mcsm\oracle\cdbscript.txt; Remove-Item C:\mcsm\oracle\chain.log -EA SilentlyContinue; schtasks /run /tn oracle-cdb | Out-Null; Start-Sleep 5; Copy-Item C:\mcsm\oracle\ctl_chain.cdb C:\mcsm\oracle\ctl.tmp -Force; for(\$i=0;\$i -lt 40;\$i++){ try { [IO.File]::Replace('C:\mcsm\oracle\ctl.tmp','C:\mcsm\oracle\ctl.cdb',[NullString]::Value); break } catch { Start-Sleep -m 50 } }; Get-Content C:\mcsm\oracle\cdb.out -Tail 1"
"$D/do.sh" "$2"
sleep ${3:-0}
"$D/vm.sh" "Copy-Item C:\mcsm\oracle\ctl_stop.cdb C:\mcsm\oracle\ctl.tmp -Force; for(\$i=0;\$i -lt 40;\$i++){ try { [IO.File]::Replace('C:\mcsm\oracle\ctl.tmp','C:\mcsm\oracle\ctl.cdb',[NullString]::Value); break } catch { Start-Sleep -m 50 } }; Start-Sleep 8; Get-Content C:\mcsm\oracle\cdb.out -Tail 1"
ssh -n home-workstation "scp -q -P $P mcsm@127.0.0.1:C:/mcsm/oracle/chain.log $W/chain.log" 2>/dev/null
scp -q home-workstation:$W/chain.log "${OUT:-.}/"
