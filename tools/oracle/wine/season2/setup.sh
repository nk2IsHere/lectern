#!/bin/bash
# setup.sh : wine-oracle-s2.sh setup on the workstation (see wine-oracle-s2.sh's header).
D=$(cd "$(dirname "$0")" && pwd)
. "$D/_s2.sh"
ws "mkdir -p $WD/bin"
scp -q "$D/wine-oracle-s2.sh" "home-workstation:$WD/bin/"
ws "$WO setup"
