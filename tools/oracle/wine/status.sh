#!/bin/bash
# status.sh : wine-oracle.sh status on the workstation (see wine-oracle.sh's header).
D=$(cd "$(dirname "$0")" && pwd)
. "$D/_wine.sh"
ws "$WO status"
