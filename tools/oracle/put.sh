#!/bin/bash
# put.sh <files...> : copy files to C:\mcsm\oracle in the VM
. "$(dirname "$0")/_vm.sh"
scp -q "$@" home-workstation:$W/up/ && ssh -n home-workstation "cd $W/up && scp -q -P $P * mcsm@127.0.0.1:C:/mcsm/oracle/ && rm -f *" 2>&1 | grep -v -e 'WARNING: connection' -e post-quantum -e 'may be vulnerable' -e 'may need to be upgraded' -e pq.html
