#!/bin/bash
# status.sh : wine-oracle.sh status on the workstation (see wine-oracle.sh's header);
# MCSM_WINE_INSTANCE=1-3 picks the instance (default 1).
D=$(cd "$(dirname "$0")" && pwd)
. "$D/_wine.sh"
ws "$WO status"
