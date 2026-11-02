#!/bin/bash
# status.sh : wine-oracle-s2.sh status on the workstation (see wine-oracle-s2.sh's header).
D=$(cd "$(dirname "$0")" && pwd)
. "$D/_s2.sh"
ws "$WO status"
