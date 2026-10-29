#!/bin/bash
# recover.sh : wine-oracle.sh recover on the workstation (see wine-oracle.sh's header).
D=$(cd "$(dirname "$0")" && pwd)
. "$D/_wine.sh"
ws "$WO recover"
