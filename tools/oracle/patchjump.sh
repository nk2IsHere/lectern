#!/bin/bash
# patchjump.sh <from crc> <to crc>: in the VM's running game, every dialog jump to <from> (hit followed by 00000001`00000001) is patched to <to>, through a non-invasive cdb.
O=$(cd "$(dirname "$0")" && pwd)
from=$1; to=$2
CDB='C:\Program Files (x86)\Windows Kits\10\Debuggers\x86\cdb.exe'
hits=$($O/vm.sh "\$id=(Get-Process GameApp).Id; & '$CDB' -pv -p \$id -c 's -q 0x1000000 L?0x30000000 0x${from}; qd' 2>&1 | Select-String '^[0-9a-f]{8} ' | % { \$_.Line.Substring(0,8) }")
echo "hits: $hits"
cmds=""
for h in $hits; do cmds="$cmds dq $h+8 L1;"; done
nexts=$($O/vm.sh "\$id=(Get-Process GameApp).Id; & '$CDB' -pv -p \$id -c '$cmds qd' 2>&1 | Select-String '^[0-9a-f]{8}  [0-9a-f]{8}.[0-9a-f]{8}' | % { \$_.Line }")
echo "$nexts"
patch=""
while read -r a q; do q=${q%$'\r'};
  [[ "$q" == "00000001\`00000001" ]] || continue
  h=$(printf '%08x' $((0x$a - 8)))
  patch="$patch eq $h 0x${to};"
done <<< "$nexts"
echo "patch: $patch"
[[ -n "$patch" ]] && $O/vm.sh "\$id=(Get-Process GameApp).Id; & '$CDB' -pv -p \$id -c '$patch qd' 2>&1 | Select-Object -Last 3"
