#!/bin/bash
# stop.sh : wine-oracle-s2.sh stop on the workstation (see wine-oracle-s2.sh's header).
D=$(cd "$(dirname "$0")" && pwd)
. "$D/_s2.sh"
ws "$WO stop"
