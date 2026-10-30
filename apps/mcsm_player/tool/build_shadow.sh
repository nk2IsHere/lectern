#!/bin/zsh
# build_shadow.sh <mirror root>: builds the snapshot shadow (apps/mcsm_shadow
# bin/snapshot_shadow.dart, state snapshots spec R5) with its native assets
# into <mirror root>/snapshot-shadow/bundle and prints its executable. The
# player runs it beside a real-time run to write the run's snapshots
# (MCSM_SNAPSHOT_SHADOW). Rebuilt only when a Dart file of the mirror's
# packages is newer than it.
set -e
root=${1:?mirror root}
out=$root/snapshot-shadow
exe=$out/bundle/bin/snapshot_shadow
if [[ ! -x $exe || -n $(find $root/packages $root/apps/mcsm_shadow -name '*.dart' -newer $exe -print -quit) ]]; then
  (cd $root/apps/mcsm_shadow && dart pub get > /dev/null && dart build cli -t bin/snapshot_shadow.dart -o $out > /dev/null)
fi
echo $exe
