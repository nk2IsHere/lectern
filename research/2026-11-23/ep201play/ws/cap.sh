#!/bin/bash
# cap.sh <tag> <mirror> <route> <times>: the mirror's player replays a debug run's route on the shared Ep201 slice and
# captures <times> (comma list, 1280x720, stepped at 1/30 s as the route) into runs/<tag>/cap; bounded by TIMEOUT.
W=$MCSM_WS_ROOT/agents/ep201play; tag=$1; m=$2; route=$3; at=$4
R=$W/runs/cap-$tag; rm -rf $R; mkdir -p $R
B=$W/data/work/$m/apps/mcsm_player/build/linux/x64/release/bundle/mcsm_player
docker ps --format '{{.Names}}' | grep -q '^mcsm-win' && echo "a Windows VM runs" && exit 3
env MCSM_DATA=$W/data FLUTTER_VK_CACHE_DIR=$W/vkcache WAYLAND_DISPLAY=mcsm-ep201play-0 GDK_BACKEND=wayland \
  XDG_RUNTIME_DIR=/run/user/1000 MCSM_BACKGROUND=1 MCSM_CAPTURE_DT=0.033333335 \
  timeout ${TIMEOUT:-1800} $B --slice=$MCSM_WS_ROOT/shared/slices/ep201 --route=$route --capture=$R/cap \
  --at=$at --size=1280x720 --background=on --saves=off > $R/stdout.log 2> $R/stderr.log
echo "cap $tag exit $? $(ls $R/cap 2>/dev/null | wc -l) files"
