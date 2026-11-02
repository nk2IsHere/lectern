#!/bin/bash
# put.sh <files...> : copy files to C:\mcsm\oracle in the VM
. "$(dirname "$0")/_vm.sh"
# cdb scripts name exe addresses as {{name}}: expanded from the exe data file.
D=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
files=()
for f in "$@"; do
  if [[ $f == *.cdb ]]; then
    python3 "$D/exe_names.py" GameApp.exe "$f" > "$t/$(basename "$f")" || exit 1
    files+=("$t/$(basename "$f")")
  else
    files+=("$f")
  fi
done
scp -q "${files[@]}" $H:$W/up/ && ssh -n $H "cd $W/up && scp -q -P $P * $U@127.0.0.1:C:/mcsm/oracle/ && rm -f *" 2>&1 | grep -v -e 'WARNING: connection' -e post-quantum -e 'may be vulnerable' -e 'may need to be upgraded' -e pq.html
