#!/bin/bash
# start.sh : wine-oracle.sh start on the workstation (see wine-oracle.sh's header).
D=$(cd "$(dirname "$0")" && pwd)
. "$D/_wine.sh"
ws "$WO start"
