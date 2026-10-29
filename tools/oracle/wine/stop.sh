#!/bin/bash
# stop.sh : wine-oracle.sh stop on the workstation (see wine-oracle.sh's header);
# MCSM_WINE_INSTANCE=1-3 picks the instance (default 1).
D=$(cd "$(dirname "$0")" && pwd)
. "$D/_wine.sh"
ws "$WO stop"
