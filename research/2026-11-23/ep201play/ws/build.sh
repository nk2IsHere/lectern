#!/bin/bash
# build.sh <src dir> <mirror> (on the workstation, MCSM_WS_ROOT set): the Linux release player of <src dir> (a git archive under this folder) built in the
# mcsm-linux-player container on the engine in data/engine/linux-x64, into data/work/<mirror> (kept: incremental).
W=$MCSM_WS_ROOT/agents/ep201play; S=$1; M=$2
timeout 5400 docker run --rm -i -v $MCSM_WS_ROOT:$MCSM_WS_ROOT \
  -e HOME=$W/home -e TAR_OPTIONS=--no-same-owner -e MCSM_LOCAL_ENGINE=auto -e MCSM_SYNC_WORK=$W/data/work/$M \
  -e MCSM_DATA=$W/data -e MCSM_FLUTTER=$MCSM_WS_ROOT/engine/sdk -e PUB_CACHE_MCSM=$W/pub-cache \
  -w $W/$S --name "mcsm-ep201play-build-$M" mcsm-linux-player \
  bash -c "bash apps/mcsm_player/tool/linux/play.sh --build-only" > $W/build-$M.log 2>&1
echo "build $M exit $?"; tail -3 $W/build-$M.log
