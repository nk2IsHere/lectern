#!/bin/bash
# recover.sh : wine-oracle.sh recover on the workstation (see wine-oracle.sh's header);
# MCSM_WINE_INSTANCE=1-3 picks the instance (default 1).
D=$(cd "$(dirname "$0")" && pwd)
. "$D/_wine.sh"
ws "$WO recover"
