#!/bin/zsh
# play.sh [mcsm_player args…]: mirrors the repo to the APFS toolchain image
# (attaching it if needed), builds the release player there and plays the
# treehouse slice in real time. Extra args pass through, e.g.
#   --choice=1@19             pick "Chicken-sized zombies" at 19 s
#   --look=pbr                flutter_scene's default materials
#   --audio=off               silent
#   --capture=<dir> --at=5,12 write frames + events.jsonl (+ audio.wav) instead
#   --glow=off                without S1's glow pass
#   --camera=<ex,ey,ez>:<tx,ty,tz>:<fovY°>  a debug view (Telltale frame)
set -e
export PATH=/Volumes/mcsm-toolchain/flutter/bin:$PATH PUB_CACHE=/Volumes/mcsm-toolchain/pub-cache
app=$(${0:A:h}/sync.sh)
(cd $app && flutter build macos --release > /dev/null)
exec $app/build/macos/Build/Products/Release/mcsm_player.app/Contents/MacOS/mcsm_player \
  --slice=/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse "$@"
