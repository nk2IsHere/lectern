#!/bin/bash
# stop.sh : wine-oracle.sh stop on the workstation (see wine-oracle.sh's header).
D=$(cd "$(dirname "$0")" && pwd)
. "$D/_wine.sh"
ws "$WO stop"
