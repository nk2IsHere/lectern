#!/bin/bash
# put.sh <files...> : copy files to C:\mcsm\oracle in the VM
scp -q "$@" home-workstation:/mnt/storagelinux/mcsm/oracle/up/ && ssh -n home-workstation 'cd /mnt/storagelinux/mcsm/oracle/up && scp -q -P 2222 * mcsm@127.0.0.1:C:/mcsm/oracle/ && rm -f *' 2>&1 | grep -v -e 'WARNING: connection' -e post-quantum -e 'may be vulnerable' -e 'may need to be upgraded' -e pq.html
