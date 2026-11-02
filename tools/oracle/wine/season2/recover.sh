#!/bin/bash
# recover.sh : wine-oracle-s2.sh recover on the workstation (see wine-oracle-s2.sh's header).
D=$(cd "$(dirname "$0")" && pwd)
. "$D/_s2.sh"
ws "$WO recover"
