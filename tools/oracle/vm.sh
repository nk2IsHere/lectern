#!/bin/bash
# vm.sh '<powershell command>' : run in the Windows VM via the workstation
. "$(dirname "$0")/_vm.sh"
enc=$(printf "\$ProgressPreference='SilentlyContinue'; %s" "$1" | iconv -f UTF-8 -t UTF-16LE | base64 | tr -d '\n')
ssh -n -o BatchMode=yes home-workstation "ssh -n -o BatchMode=yes -p $P mcsm@127.0.0.1 powershell -NoProfile -NonInteractive -EncodedCommand $enc" 2>&1 | grep -v -e 'WARNING: connection' -e post-quantum -e 'may be vulnerable' -e 'may need to be upgraded' -e pq.html -e '^#< CLIXML' -e '^<Objs'
