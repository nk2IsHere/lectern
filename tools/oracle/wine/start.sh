#!/bin/bash
# start.sh : wine-oracle.sh start on the workstation (see wine-oracle.sh's header);
# MCSM_WINE_INSTANCE=1-3 picks the instance (default 1).
D=$(cd "$(dirname "$0")" && pwd)
. "$D/_wine.sh"
ws "$WO start"
