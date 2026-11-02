#!/bin/bash
# start.sh : wine-oracle-s2.sh start on the workstation (see wine-oracle-s2.sh's header).
D=$(cd "$(dirname "$0")" && pwd)
. "$D/_s2.sh"
ws "$WO start"
